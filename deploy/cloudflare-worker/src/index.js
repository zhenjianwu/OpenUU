/**
 * OpenUU 9-Digit Device Code Directory Worker (Cloudflare Workers + D1 Serverless SQLite)
 * Hardened with Zero-Knowledge Anti-Enumeration (`X-OpenUU-Pin-Proof`),
 * 256-bit `endpoint_id` Trusted-Peer Lookup, and D1 Per-IP Brute-Force Rate Limiting.
 */

import { handleIssueReportRoute } from "./issue-report.js";

const MAX_TICKET_LEN = 8192;
const MAX_CLOCK_SKEW_MS = 10 * 60 * 1000; // 10 minutes
const HEARTBEAT_WRITE_MIN_INTERVAL_MS = 14 * 60 * 1000; // 14 minutes (throttle unchanged 5m heartbeats -> write every ~15m)
const ONLINE_TTL_MS = 30 * 60 * 1000;     // 30 minutes (covers ~15m D1 write cadence + up to 2 dropped 5m heartbeats)
const STALE_EVICT_MS = 30 * 24 * 3600 * 1000; // 30 days
const MAX_BATCH_ITEMS = 32;

const MAX_CODE_PIN_FAILURES = 5;          // Per target 9-digit code: 5 wrong PINs -> 5m PIN freeze (returns identical 401!)
const MAX_IP_RESOLVE_FAILURES = 20;       // Per client IP (CGNAT-friendly): 20 failed lookups -> 5m IP 429 lockout
const FAIL_WINDOW_MS = 5 * 60 * 1000;     // 5 minutes
const LOCKOUT_MS = 5 * 60 * 1000;         // 5 minutes

const UNIFIED_ERR_MSG = "设备代码不存在或访问密码错误";
const RATE_LIMIT_MSG = "尝试次数过多，请稍后再试";

let schemaInitialized = false;

async function ensureSchema(db) {
  if (schemaInitialized) return;
  await db.batch([
    db.prepare(`
      CREATE TABLE IF NOT EXISTS devices (
        device_code TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        device_name TEXT NOT NULL,
        endpoint_id TEXT NOT NULL,
        pubkey_hex TEXT NOT NULL,
        pin_proof_hex TEXT NOT NULL DEFAULT '',
        ticket TEXT NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    `),
    db.prepare(`
      CREATE INDEX IF NOT EXISTS idx_devices_pubkey ON devices(pubkey_hex)
    `),
    db.prepare(`
      CREATE INDEX IF NOT EXISTS idx_devices_endpoint ON devices(endpoint_id)
    `),
    db.prepare(`
      CREATE TABLE IF NOT EXISTS rate_limits (
        ip_hash TEXT PRIMARY KEY,
        fail_count INTEGER NOT NULL,
        window_start_ms INTEGER NOT NULL,
        locked_until_ms INTEGER NOT NULL
      )
    `),
    db.prepare(`
      CREATE TABLE IF NOT EXISTS client_version_seen (
        client_hash TEXT PRIMARY KEY,
        platform TEXT NOT NULL,
        version TEXT NOT NULL,
        channel TEXT NOT NULL,
        first_seen_ms INTEGER NOT NULL,
        last_seen_ms INTEGER NOT NULL,
        hits INTEGER NOT NULL DEFAULT 1
      )
    `),
    db.prepare(`
      DROP INDEX IF EXISTS idx_cvs_last_seen
    `),
  ]);
  // In-place migration for existing D1 deployments created before `pin_proof_hex`
  try {
    await db.prepare("ALTER TABLE devices ADD COLUMN pin_proof_hex TEXT NOT NULL DEFAULT ''").run();
  } catch {
    // Column already exists
  }
  schemaInitialized = true;
}

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "GET, HEAD, POST, OPTIONS",
      "access-control-allow-headers": "content-type, x-openuu-pin-proof, range",
    },
  });
}

function unifiedAuthErrorResponse() {
  return jsonResponse(
    {
      found: false,
      device_code: "",
      device_id: "",
      device_name: "",
      endpoint_id: "",
      ticket: "",
      updated_at_ms: 0,
      online: false,
      error: "invalid_code_or_pin",
      message: UNIFIED_ERR_MSG,
    },
    401
  );
}

function rateLimitedResponse() {
  return jsonResponse(
    {
      found: false,
      device_code: "",
      device_id: "",
      device_name: "",
      endpoint_id: "",
      ticket: "",
      updated_at_ms: 0,
      online: false,
      error: "rate_limited",
      message: RATE_LIMIT_MSG,
    },
    429
  );
}

function normalizeCode(raw) {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim();
  if (!/^[0-9\s-]+$/.test(trimmed)) return "";
  return trimmed.replace(/[^0-9]/g, "");
}

function normalizeHex64(raw) {
  if (typeof raw !== "string") return "";
  const clean = raw.trim().toLowerCase();
  return /^[0-9a-f]{64}$/.test(clean) ? clean : "";
}

function hexToBytes(hex) {
  if (typeof hex !== "string") return null;
  const clean = hex.trim().toLowerCase();
  if (clean.length === 0 || clean.length % 2 !== 0 || !/^[0-9a-f]+$/.test(clean)) {
    return null;
  }
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToHex(bytes) {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function timingSafeEqualStr(a, b) {
  const enc = new TextEncoder();
  const ba = enc.encode(a);
  const bb = enc.encode(b);
  if (ba.byteLength !== bb.byteLength || ba.byteLength === 0) {
    return false;
  }
  return crypto.subtle.timingSafeEqual(ba, bb);
}

async function hashClientIp(request) {
  const ip =
    request.headers.get("CF-Connecting-IP") ||
    request.headers.get("X-Forwarded-For") ||
    "unknown";
  const data = new TextEncoder().encode(`openuu-ip-rl-v1:${ip}`);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return bytesToHex(new Uint8Array(digest));
}

async function isKeyLockedOut(db, rlKey, now) {
  const row = await db
    .prepare("SELECT locked_until_ms FROM rate_limits WHERE ip_hash = ?")
    .bind(rlKey)
    .first();
  return Boolean(row && Number(row.locked_until_ms) > now);
}

async function recordKeyFailures(db, rlKey, delta, threshold, now) {
  if (delta <= 0) return false;
  const row = await db
    .prepare("SELECT fail_count, window_start_ms, locked_until_ms FROM rate_limits WHERE ip_hash = ?")
    .bind(rlKey)
    .first();

  let count = delta;
  let winStart = now;
  if (row && now - Number(row.window_start_ms) <= FAIL_WINDOW_MS) {
    count = Number(row.fail_count) + delta;
    winStart = Number(row.window_start_ms);
  }
  const prevLocked = row ? Number(row.locked_until_ms) : 0;
  const lockedUntil = count >= threshold ? Math.max(prevLocked, now + LOCKOUT_MS) : prevLocked;

  await db
    .prepare(`
      INSERT INTO rate_limits (ip_hash, fail_count, window_start_ms, locked_until_ms)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(ip_hash) DO UPDATE SET
        fail_count = excluded.fail_count,
        window_start_ms = excluded.window_start_ms,
        locked_until_ms = excluded.locked_until_ms
    `)
    .bind(rlKey, count, winStart, lockedUntil)
    .run();

  return lockedUntil > now;
}

async function clearKeyFailures(db, rlKey) {
  await db.prepare("DELETE FROM rate_limits WHERE ip_hash = ?").bind(rlKey).run();
}

export async function deriveDeviceCode(pubkeyBytes) {
  const prefix = new TextEncoder().encode("openuu-device-code-v1:");
  const combined = new Uint8Array(prefix.length + pubkeyBytes.length);
  combined.set(prefix, 0);
  combined.set(pubkeyBytes, prefix.length);
  const digest = await crypto.subtle.digest("SHA-256", combined);
  const view = new DataView(digest);
  const num = view.getBigUint64(0, false);
  return 100_000_000n + (num % 900_000_000n);
}

async function verifyEd25519Signature(pubkeyBytes, sigBytes, messageStr) {
  try {
    const key = await crypto.subtle.importKey(
      "raw",
      pubkeyBytes,
      { name: "Ed25519" },
      false,
      ["verify"]
    );
    const msgBytes = new TextEncoder().encode(messageStr);
    return await crypto.subtle.verify("Ed25519", key, sigBytes, msgBytes);
  } catch {
    return false;
  }
}

async function handleHealth(env) {
  await ensureSchema(env.DB);
  return jsonResponse({
    status: "ok",
    service: "openuu-coord-cloudflare",
  });
}

async function handleRegister(request, env) {
  await ensureSchema(env.DB);

  let req;
  try {
    req = await request.json();
  } catch {
    return jsonResponse({ ok: false, assigned_code: "", message: "invalid JSON body" }, 400);
  }

  const normCode = normalizeCode(req.device_code);
  if (normCode.length !== 9) {
    return jsonResponse({ ok: false, assigned_code: "", message: "device_code must be 9 digits" }, 400);
  }

  const ticket = typeof req.ticket === "string" ? req.ticket : "";
  if (!ticket || ticket.length > MAX_TICKET_LEN) {
    return jsonResponse({ ok: false, assigned_code: "", message: "invalid ticket length" }, 400);
  }

  const now = Date.now();
  const ts = Number(req.timestamp_ms ?? 0);
  if (!Number.isFinite(ts) || Math.abs(now - ts) > MAX_CLOCK_SKEW_MS) {
    return jsonResponse({ ok: false, assigned_code: "", message: "timestamp out of 10-minute window" }, 401);
  }

  const pubkeyBytes = hexToBytes(req.pubkey_hex);
  if (!pubkeyBytes || pubkeyBytes.length !== 32) {
    return jsonResponse({ ok: false, assigned_code: "", message: "Ed25519 pubkey must be 32 bytes" }, 400);
  }

  const sigBytes = hexToBytes(req.signature_hex);
  if (!sigBytes || sigBytes.length !== 64) {
    return jsonResponse({ ok: false, assigned_code: "", message: "Ed25519 signature must be 64 bytes" }, 400);
  }

  const endpointId = String(req.endpoint_id ?? "");
  const pinProofHex = normalizeHex64(req.pin_proof_hex);
  const msgV2 = `openuu-coord-v2:${normCode}:${endpointId}:${ticket}:${ts}:${pinProofHex}`;
  const msgV1 = `openuu-coord-v1:${normCode}:${endpointId}:${ticket}:${ts}`;

  const valid =
    (pinProofHex && (await verifyEd25519Signature(pubkeyBytes, sigBytes, msgV2))) ||
    (await verifyEd25519Signature(pubkeyBytes, sigBytes, msgV1));
  if (!valid) {
    return jsonResponse({ ok: false, assigned_code: "", message: "Ed25519 signature verification failed" }, 401);
  }

  const canonicalPk = bytesToHex(pubkeyBytes);
  const deviceId = String(req.device_id ?? "").slice(0, 128);
  const deviceName = String(req.device_name ?? "OpenUU-Mac").slice(0, 128);

  const ownedRow = await env.DB.prepare(
    "SELECT device_code, device_id, device_name, endpoint_id, pubkey_hex, pin_proof_hex, ticket, updated_at_ms FROM devices WHERE pubkey_hex = ? LIMIT 1"
  )
    .bind(canonicalPk)
    .first();

  let finalCode = null;
  let existingRow = null;

  if (ownedRow?.device_code) {
    finalCode = String(ownedRow.device_code);
    existingRow = ownedRow;
  } else {
    const baseCodeNum = await deriveDeviceCode(pubkeyBytes);
    for (let offset = 0n; offset < 64n; offset++) {
      const num = 100_000_000n + ((baseCodeNum - 100_000_000n + offset) % 900_000_000n);
      const cand = num.toString().padStart(9, "0");
      const existing = await env.DB.prepare(
        "SELECT device_code, device_id, device_name, endpoint_id, pubkey_hex, pin_proof_hex, ticket, updated_at_ms FROM devices WHERE device_code = ?"
      )
        .bind(cand)
        .first();

      if (
        !existing ||
        existing.pubkey_hex === canonicalPk ||
        now - Number(existing.updated_at_ms) > STALE_EVICT_MS
      ) {
        finalCode = cand;
        existingRow = existing || null;
        break;
      }
    }
  }

  if (!finalCode) {
    return jsonResponse(
      { ok: false, assigned_code: "", message: "unable to allocate collision-free 9-digit code" },
      409
    );
  }

  if (existingRow && existingRow.pubkey_hex === canonicalPk) {
    const prevUpdatedAt = Number(existingRow.updated_at_ms ?? 0);
    const sameEndpoint = String(existingRow.endpoint_id ?? "") === endpointId;
    const payloadUnchanged =
      sameEndpoint &&
      String(existingRow.device_id ?? "") === deviceId &&
      String(existingRow.device_name ?? "") === deviceName &&
      String(existingRow.pin_proof_hex ?? "") === pinProofHex &&
      String(existingRow.ticket ?? "") === ticket;

    if (payloadUnchanged) {
      if (now >= prevUpdatedAt && now - prevUpdatedAt < HEARTBEAT_WRITE_MIN_INTERVAL_MS) {
        return jsonResponse({
          ok: true,
          assigned_code: finalCode,
          message: "registered",
        });
      }
      // Touch zero indexed columns so D1 bills 1 row_written instead of 3.
      await env.DB.prepare("UPDATE devices SET updated_at_ms = ? WHERE device_code = ?")
        .bind(now, finalCode)
        .run();
    } else if (sameEndpoint) {
      // Touch zero indexed columns (device_code / pubkey_hex / endpoint_id) so D1 bills 1 row_written instead of 3.
      await env.DB.prepare(`
        UPDATE devices
        SET device_id = ?, device_name = ?, pin_proof_hex = ?, ticket = ?, updated_at_ms = ?
        WHERE device_code = ?
      `)
        .bind(deviceId, deviceName, pinProofHex, ticket, now, finalCode)
        .run();
    } else {
      await env.DB.prepare(`
        UPDATE devices
        SET device_id = ?, device_name = ?, endpoint_id = ?, pin_proof_hex = ?, ticket = ?, updated_at_ms = ?
        WHERE device_code = ?
      `)
        .bind(deviceId, deviceName, endpointId, pinProofHex, ticket, now, finalCode)
        .run();
    }
  } else {
    await env.DB.prepare(`
      INSERT INTO devices (device_code, device_id, device_name, endpoint_id, pubkey_hex, pin_proof_hex, ticket, updated_at_ms)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(device_code) DO UPDATE SET
        device_id = excluded.device_id,
        device_name = excluded.device_name,
        endpoint_id = excluded.endpoint_id,
        pubkey_hex = excluded.pubkey_hex,
        pin_proof_hex = excluded.pin_proof_hex,
        ticket = excluded.ticket,
        updated_at_ms = excluded.updated_at_ms
    `)
      .bind(finalCode, deviceId, deviceName, endpointId, canonicalPk, pinProofHex, ticket, now)
      .run();
  }

  return jsonResponse({
    ok: true,
    assigned_code: finalCode,
    message: "registered",
  });
}

async function handleResolve(request, rawCode, env) {
  await ensureSchema(env.DB);
  const now = Date.now();
  const ipKey = `ip:${await hashClientIp(request)}`;

  if (await isKeyLockedOut(env.DB, ipKey, now)) {
    return rateLimitedResponse();
  }

  const code = normalizeCode(rawCode);
  const providedProof = normalizeHex64(request.headers.get("X-OpenUU-Pin-Proof") || "");

  if (code.length !== 9 || !providedProof) {
    const ipLocked = await recordKeyFailures(env.DB, ipKey, 1, MAX_IP_RESOLVE_FAILURES, now);
    return ipLocked ? rateLimitedResponse() : unifiedAuthErrorResponse();
  }

  const codeKey = `code:${code}`;
  const codeRlRow = await env.DB.prepare(
    "SELECT locked_until_ms FROM rate_limits WHERE ip_hash = ?"
  )
    .bind(codeKey)
    .first();
  const codePinFrozen = Boolean(codeRlRow && Number(codeRlRow.locked_until_ms) > now);

  const rec = await env.DB.prepare(
    "SELECT device_code, device_id, device_name, endpoint_id, pin_proof_hex, ticket, updated_at_ms FROM devices WHERE device_code = ?"
  )
    .bind(code)
    .first();

  const storedProof = normalizeHex64(rec?.pin_proof_hex || "");
  const updatedAt = Number(rec?.updated_at_ms ?? 0);
  const isOnline = Boolean(rec && now - updatedAt <= ONLINE_TTL_MS);
  // If remote Host is on an older build without `pin_proof_hex` (`!storedProof`), allow resolve and verify PIN during QUIC Hello!
  const proofMatches = Boolean(
    !codePinFrozen && rec && (!storedProof || timingSafeEqualStr(storedProof, providedProof))
  );

  // Zero-oracle guarantee: identical 401 response whether code doesn't exist, is offline, PIN is wrong, or code PIN is frozen!
  if (!rec || !isOnline || !proofMatches) {
    if (rec && !proofMatches) {
      await recordKeyFailures(env.DB, codeKey, 1, MAX_CODE_PIN_FAILURES, now);
    }
    const ipLocked = await recordKeyFailures(env.DB, ipKey, 1, MAX_IP_RESOLVE_FAILURES, now);
    return ipLocked ? rateLimitedResponse() : unifiedAuthErrorResponse();
  }

  if (codeRlRow) {
    await clearKeyFailures(env.DB, codeKey);
  }
  return jsonResponse({
    found: true,
    device_code: String(rec.device_code),
    device_id: String(rec.device_id),
    device_name: String(rec.device_name),
    endpoint_id: String(rec.endpoint_id),
    ticket: String(rec.ticket),
    updated_at_ms: updatedAt,
    online: true,
  });
}

async function handleResolveEndpoint(request, rawEndpointId, env) {
  await ensureSchema(env.DB);
  const now = Date.now();
  const ipKey = `ip:${await hashClientIp(request)}`;

  if (await isKeyLockedOut(env.DB, ipKey, now)) {
    return rateLimitedResponse();
  }

  // `endpoint_id` is a 256-bit Ed25519 public key (64 hex chars -> 2^256 space, un-enumerable)
  const epId = normalizeHex64(rawEndpointId);
  if (!epId) {
    return unifiedAuthErrorResponse();
  }

  const rec = await env.DB.prepare(
    "SELECT device_code, device_id, device_name, endpoint_id, ticket, updated_at_ms FROM devices WHERE endpoint_id = ? LIMIT 1"
  )
    .bind(epId)
    .first();

  const updatedAt = Number(rec?.updated_at_ms ?? 0);
  if (!rec || now - updatedAt > ONLINE_TTL_MS) {
    return unifiedAuthErrorResponse();
  }

  return jsonResponse({
    found: true,
    device_code: String(rec.device_code),
    device_id: String(rec.device_id),
    device_name: String(rec.device_name),
    endpoint_id: String(rec.endpoint_id),
    ticket: String(rec.ticket),
    updated_at_ms: updatedAt,
    online: true,
  });
}

async function handleResolveBatch(request, env) {
  await ensureSchema(env.DB);
  const now = Date.now();
  const ipKey = `ip:${await hashClientIp(request)}`;

  if (await isKeyLockedOut(env.DB, ipKey, now)) {
    return rateLimitedResponse();
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ items: [] }, 400);
  }

  const rawQueries = Array.isArray(body?.queries) ? body.queries.slice(0, MAX_BATCH_ITEMS) : [];
  if (rawQueries.length === 0) {
    return jsonResponse({ items: [] });
  }

  const epIds = [];
  const codePairs = []; // { qid, code, proof }
  for (const q of rawQueries) {
    const qid = String(q?.id ?? "");
    const ep = normalizeHex64(q?.endpoint_id ?? "");
    const code = normalizeCode(q?.device_code ?? "");
    const proof = normalizeHex64(q?.pin_proof_hex ?? "");
    if (ep && !epIds.includes(ep)) {
      epIds.push(ep);
    } else if (code.length === 9 && proof) {
      codePairs.push({ qid, code, proof });
    }
  }

  const byEndpoint = new Map();
  if (epIds.length > 0) {
    const ph = epIds.map(() => "?").join(", ");
    const { results } = await env.DB.prepare(
      `SELECT device_code, device_id, device_name, endpoint_id, updated_at_ms FROM devices WHERE endpoint_id IN (${ph})`
    )
      .bind(...epIds)
      .all();
    for (const r of results || []) {
      byEndpoint.set(String(r.endpoint_id).toLowerCase(), r);
    }
  }

  const byCode = new Map();
  if (codePairs.length > 0) {
    const uniqueCodes = [...new Set(codePairs.map((p) => p.code))];
    const ph = uniqueCodes.map(() => "?").join(", ");
    const { results } = await env.DB.prepare(
      `SELECT device_code, device_id, device_name, endpoint_id, pin_proof_hex, updated_at_ms FROM devices WHERE device_code IN (${ph})`
    )
      .bind(...uniqueCodes)
      .all();
    for (const r of results || []) {
      byCode.set(String(r.device_code), r);
    }
  }

  let authFailures = 0;
  const items = [];
  for (const q of rawQueries) {
    const qid = String(q?.id ?? "");
    const ep = normalizeHex64(q?.endpoint_id ?? "");
    const code = normalizeCode(q?.device_code ?? "");
    const proof = normalizeHex64(q?.pin_proof_hex ?? "");

    if (ep) {
      const r = byEndpoint.get(ep);
      const updatedAt = Number(r?.updated_at_ms ?? 0);
      const online = Boolean(r && now - updatedAt <= ONLINE_TTL_MS);
      items.push({
        id: qid,
        found: online,
        online,
        device_name: online ? String(r.device_name) : "",
        device_id: online ? String(r.device_id) : "",
      });
      continue;
    }

    if (code.length === 9 && proof) {
      const r = byCode.get(code);
      const storedProof = normalizeHex64(r?.pin_proof_hex || "");
      if (r && storedProof && timingSafeEqualStr(storedProof, proof)) {
        const updatedAt = Number(r.updated_at_ms ?? 0);
        const online = now - updatedAt <= ONLINE_TTL_MS;
        items.push({
          id: qid,
          found: online,
          online,
          device_name: online ? String(r.device_name) : "",
          device_id: online ? String(r.device_id) : "",
        });
        continue;
      }
      // Only penalize PIN brute-force against an existing registered device;
      // non-existent codes return the exact same `{ found: false, online: false }` with zero oracle leak!
      if (r) {
        authFailures += 1;
      }
    }

    items.push({
      id: qid,
      found: false,
      online: false,
      device_name: "",
      device_id: "",
    });
  }

  if (authFailures > 0) {
    const locked = await recordKeyFailures(env.DB, ipKey, authFailures, MAX_IP_RESOLVE_FAILURES, now);
    if (locked) {
      return rateLimitedResponse();
    }
  }

  return jsonResponse({ items });
}

function parseSemverParts(raw) {
  if (typeof raw !== "string") return null;
  let clean = raw.trim().replace(/^[vV]+/, "");
  const plusIdx = clean.indexOf("+");
  if (plusIdx >= 0) clean = clean.slice(0, plusIdx);
  const dashIdx = clean.indexOf("-");
  const coreStr = dashIdx >= 0 ? clean.slice(0, dashIdx) : clean;
  const preStr = dashIdx >= 0 ? clean.slice(dashIdx + 1) : "";
  const nums = coreStr.split(".");
  if (nums.length === 0) return null;
  const maj = Number.parseInt(nums[0], 10);
  const min = nums.length > 1 ? Number.parseInt(nums[1], 10) : 0;
  const pat = nums.length > 2 ? Number.parseInt(nums[2], 10) : 0;
  if (!Number.isFinite(maj) || !Number.isFinite(min) || !Number.isFinite(pat)) return null;
  const pre = preStr ? preStr.split(".").filter(Boolean) : [];
  return { maj, min, pat, pre };
}

function compareSemver(aRaw, bRaw) {
  const a = parseSemverParts(aRaw);
  const b = parseSemverParts(bRaw);
  if (!a && !b) return 0;
  if (!a) return -1;
  if (!b) return 1;
  if (a.maj !== b.maj) return a.maj - b.maj;
  if (a.min !== b.min) return a.min - b.min;
  if (a.pat !== b.pat) return a.pat - b.pat;
  // SemVer 2.0.0: release without prerelease > release with prerelease
  if (a.pre.length === 0 && b.pre.length === 0) return 0;
  if (a.pre.length === 0) return 1;
  if (b.pre.length === 0) return -1;
  const len = Math.max(a.pre.length, b.pre.length);
  for (let i = 0; i < len; i++) {
    if (i >= a.pre.length) return -1;
    if (i >= b.pre.length) return 1;
    const ai = a.pre[i];
    const bi = b.pre[i];
    if (ai === bi) continue;
    const aNum = /^\d+$/.test(ai);
    const bNum = /^\d+$/.test(bi);
    if (aNum && bNum) return Number(ai) - Number(bi);
    if (aNum) return -1;
    if (bNum) return 1;
    return ai < bi ? -1 : 1;
  }
  return 0;
}

const SAFE_TAG_RE = /^v?\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/;
const SAFE_ASSET_RE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,199}$/;

function parseReleaseAssetPath(subpath) {
  const parts = subpath.split("/").filter(Boolean);
  if (parts.length !== 2) return null;
  let tag, name;
  try {
    tag = decodeURIComponent(parts[0]);
    name = decodeURIComponent(parts[1]);
  } catch {
    return null;
  }
  if (!SAFE_TAG_RE.test(tag) || !SAFE_ASSET_RE.test(name) || name.includes("..")) {
    return null;
  }
  return { tag, name };
}

function guessAssetContentType(name) {
  const lower = name.toLowerCase();
  if (lower.endsWith(".dmg")) return "application/x-apple-diskimage";
  if (lower.endsWith(".exe")) return "application/vnd.microsoft.portable-executable";
  if (lower.endsWith(".msi")) return "application/x-msi";
  if (lower.endsWith(".zip")) return "application/zip";
  if (lower.endsWith(".apk")) return "application/vnd.android.package-archive";
  if (lower.endsWith(".txt")) return "text/plain; charset=utf-8";
  return "application/octet-stream";
}

function applyDownloadHeaders(headers, name, mirrorId) {
  if (!headers.has("content-type")) {
    headers.set("content-type", guessAssetContentType(name));
  }
  headers.set("content-disposition", `attachment; filename="${name}"`);
  headers.set("cache-control", "public, max-age=31536000, immutable");
  headers.set("accept-ranges", "bytes");
  headers.set("access-control-allow-origin", "*");
  headers.set("access-control-allow-methods", "GET, HEAD, OPTIONS");
  headers.set("access-control-allow-headers", "range, if-none-match, if-modified-since");
  headers.set(
    "access-control-expose-headers",
    "content-length, content-range, accept-ranges, etag, x-openuu-mirror"
  );
  headers.set("x-openuu-mirror", mirrorId);
}

async function handleDownloadProxy(request, subpath) {
  const parsed = parseReleaseAssetPath(subpath);
  if (!parsed) {
    return jsonResponse({ error: "invalid_release_asset_path" }, 400);
  }
  const { tag, name } = parsed;
  const ghUrl = `https://github.com/onekb/OpenUU/releases/download/${encodeURIComponent(tag)}/${encodeURIComponent(name)}`;

  const reqHeaders = new Headers({
    "User-Agent": "OpenUU-Coord-Worker/1.12.1",
  });
  for (const h of ["range", "if-none-match", "if-modified-since"]) {
    const val = request.headers.get(h);
    if (val) reqHeaders.set(h, val);
  }

  let upstream;
  try {
    upstream = await fetch(ghUrl, {
      method: request.method === "HEAD" ? "HEAD" : "GET",
      headers: reqHeaders,
      redirect: "follow",
      cf: {
        cacheEverything: true,
        cacheTtlByStatus: {
          "200-299": 2592000,
          "404": 60,
        },
      },
    });
  } catch (e) {
    return jsonResponse({ error: `proxy_fetch_failed: ${String(e?.message || e)}` }, 502);
  }

  if (upstream.status === 404) {
    return jsonResponse({ error: "asset_not_found" }, 404);
  }
  if (!upstream.ok && upstream.status !== 206 && upstream.status !== 304) {
    return jsonResponse({ error: `github_upstream_${upstream.status}` }, 502);
  }

  const outHeaders = new Headers();
  for (const h of [
    "content-type",
    "content-length",
    "content-range",
    "accept-ranges",
    "etag",
    "last-modified",
  ]) {
    const val = upstream.headers.get(h);
    if (val) outHeaders.set(h, val);
  }
  applyDownloadHeaders(outHeaders, name, "cf_proxy");

  return new Response(request.method === "HEAD" ? null : upstream.body, {
    status: upstream.status,
    headers: outHeaders,
  });
}

async function handleR2Download(request, subpath, env, ctx) {
  if (!env.RELEASES_R2) {
    return jsonResponse({ error: "r2_not_configured" }, 503);
  }
  const parsed = parseReleaseAssetPath(subpath);
  if (!parsed) {
    return jsonResponse({ error: "invalid_release_asset_path" }, 400);
  }
  const { tag, name } = parsed;
  const key = `${tag}/${name}`;

  if (request.method === "HEAD") {
    const head = await env.RELEASES_R2.head(key);
    if (!head) {
      return jsonResponse({ error: "asset_not_found_in_r2" }, 404);
    }
    const headers = new Headers();
    head.writeHttpMetadata(headers);
    headers.set("content-length", String(head.size));
    if (head.httpEtag) headers.set("etag", head.httpEtag);
    applyDownloadHeaders(headers, name, "r2");
    return new Response(null, { status: 200, headers });
  }

  const hasRange = request.headers.has("range");
  const cache = caches.default;
  const cacheKey = new Request(request.url, { method: "GET" });

  if (!hasRange) {
    const cached = await cache.match(cacheKey);
    if (cached) return cached;
  }

  const obj = await env.RELEASES_R2.get(
    key,
    hasRange ? { range: request.headers } : undefined
  );
  if (!obj) {
    return jsonResponse({ error: "asset_not_found_in_r2" }, 404);
  }

  const headers = new Headers();
  obj.writeHttpMetadata(headers);
  if (obj.httpEtag) headers.set("etag", obj.httpEtag);

  let status = 200;
  if (hasRange && obj.range) {
    let offset = 0;
    let length = obj.size;
    if (typeof obj.range.suffix === "number") {
      length = Math.min(obj.size, obj.range.suffix);
      offset = obj.size - length;
    } else {
      offset = obj.range.offset ?? 0;
      length = obj.range.length ?? Math.max(0, obj.size - offset);
    }
    const end = Math.max(offset, offset + length - 1);
    headers.set("content-range", `bytes ${offset}-${end}/${obj.size}`);
    headers.set("content-length", String(length));
    status = 206;
  } else {
    headers.set("content-length", String(obj.size));
  }

  applyDownloadHeaders(headers, name, "r2");
  const resp = new Response(obj.body, { status, headers });

  if (!hasRange && status === 200 && obj.size <= 128 * 1024 * 1024 && ctx?.waitUntil) {
    ctx.waitUntil(cache.put(cacheKey, resp.clone()));
  }

  return resp;
}

const COMMUNITY_CONFIG_R2_KEY = "community/config.json";
const COMMUNITY_ASSETS_R2_PREFIX = "community/assets/";
const COMMUNITY_DEFAULT_REFRESH_SEC = 1800; // 30 minutes (relative per-client countdown)
const SAFE_COMMUNITY_ASSET_SEGMENT_RE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/;

const DEFAULT_COMMUNITY_CONFIG = {
  schema_version: 1,
  refresh_interval_sec: COMMUNITY_DEFAULT_REFRESH_SEC,
  updated_at: "2026-12-09T00:00:00Z",
  locales: {
    "zh-Hans": {
      group_chat: {
        enabled: true,
        entry_title: "加入群聊",
        entry_subtitle: "OpenUU 1群（微信）",
        entry_image_path: "",
        modal_title: "加入 OpenUU 官方交流群",
        modal_subtitle: "使用交流、问题反馈与新版本抢先体验",
        tabs: [
          {
            id: "wechat",
            label: "微信群",
            title: "OpenUU 1群",
            description: "使用微信扫描下方二维码加入交流群。",
            image_path: "wechat-group.png",
            copy_label: "",
            copy_value: "",
            action_label: "",
            action_url: "",
          },
        ],
      },
      announcements: {
        enabled: true,
        entry_title: "公告",
        entry_image_path: "",
        items: [
          {
            id: "2026-12-09-community-rules-zh",
            title: "OpenUU 官方社群正式启用及群规说明",
            summary: "官方交流群现已开放，加群前请阅读并遵守社群规则。",
            body: "### OpenUU 官方社群正式启用\n\n欢迎点击左下角「加入群聊」加入 OpenUU 官方交流群！为了维护良好、高效的交流氛围，请大家务必遵守以下群规：\n\n#### 欢迎讨论\n- **OpenUU 相关**：使用交流、功能建议、Bug 反馈与新版本体验\n- **AI 相关**：AI 工具、开发实践与前沿技术分享\n\n#### 禁止内容\n- 禁止骂人、人身攻击或引战\n- 禁止讨论时政话题\n- 禁止刷屏、无意义灌水或乱发广告\n- 禁止讨论代理工具（🪜）等敏感内容\n- 严禁一切黄、赌、毒及其他违法违规内容\n\n#### 提问小贴士\n> 开发者个人精力有限，遇到问题前请先**自行使用 AI 或搜索排查**；若仍未解决，欢迎带上系统版本、报错信息或复现步骤在群里反馈，这样能更快帮你定位。\n\n*注：违反群规者经多次提醒仍不改正的，将被请出群聊，感谢理解与配合！*",
            image_path: "",
            link_label: "",
            link_url: "",
            published_at: "2026-12-09T01:55:00Z",
            pinned: true,
          },
        ],
      },
    },
    "zh-Hant": {
      group_chat: {
        enabled: true,
        entry_title: "加入群組",
        entry_subtitle: "微信 / WhatsApp 社群",
        entry_image_path: "",
        modal_title: "加入 OpenUU 官方社群",
        modal_subtitle: "使用交流、問題回報與新版本搶先體驗",
        tabs: [
          {
            id: "wechat",
            label: "微信群",
            title: "OpenUU 1群",
            description: "使用微信掃描下方 QR Code 加入交流群。",
            image_path: "wechat-group.png",
            copy_label: "",
            copy_value: "",
            action_label: "",
            action_url: "",
          },
          {
            id: "whatsapp",
            label: "WhatsApp",
            title: "OpenUU GROUP1",
            description: "使用 WhatsApp 掃描下方 QR Code 或點擊按鈕加入群組。",
            image_path: "whatsapp-group.png",
            copy_label: "",
            copy_value: "",
            action_label: "加入 WhatsApp 群組",
            action_url: "https://chat.whatsapp.com/Kk9TbzHTDm49uEUJqeO4ZI",
          },
        ],
      },
      announcements: {
        enabled: true,
        entry_title: "公告",
        entry_image_path: "",
        items: [
          {
            id: "2026-12-09-community-rules-zh-hant",
            title: "OpenUU 官方社群正式啟用與群規說明",
            summary: "官方交流群現已開放，入群前請閱讀並遵守社群規範。",
            body: "### OpenUU 官方社群正式啟用\n\n歡迎點擊左下角「加入群組」加入 OpenUU 官方社群！為了維護良好、高效的交流環境，請大家務必遵守以下規則：\n\n#### 歡迎討論\n- **OpenUU 相關**：使用交流、功能建議、問題回報與新版本體驗\n- **AI 相關**：AI 工具、開發實踐與技術分享\n\n#### 禁止內容\n- 禁止辱罵、人身攻擊或引戰\n- 禁止討論時政話題\n- 禁止洗版、無意義灌水或發佈廣告\n- 禁止討論代理／翻牆工具（🪜）等敏感內容\n- 嚴禁任何黃、賭、毒及其他違法違規內容\n\n#### 發問小提醒\n> 開發者個人精力有限，遇到問題前請先**自行詢問 AI 或搜尋排查**；若仍無法解決，歡迎附上系統版本、錯誤訊息或重現步驟在群內回報，方便更快協助定位。\n\n*註：違反群規者經多次提醒仍未改善，將被請出群組，感謝理解與配合！*",
            image_path: "",
            link_label: "",
            link_url: "",
            published_at: "2026-12-09T01:55:00Z",
            pinned: true,
          },
        ],
      },
    },
    en: {
      group_chat: {
        enabled: true,
        entry_title: "Community",
        entry_subtitle: "OpenUU GROUP1 (WhatsApp)",
        entry_image_path: "",
        modal_title: "Join OpenUU Community",
        modal_subtitle: "Get support, share feedback, and preview upcoming releases",
        tabs: [
          {
            id: "whatsapp",
            label: "WhatsApp",
            title: "OpenUU GROUP1",
            description: "Scan the QR code below with WhatsApp or click the button to join our community group.",
            image_path: "whatsapp-group.png",
            copy_label: "",
            copy_value: "",
            action_label: "Join WhatsApp Group",
            action_url: "https://chat.whatsapp.com/Kk9TbzHTDm49uEUJqeO4ZI",
          },
        ],
      },
      announcements: {
        enabled: true,
        entry_title: "Announcements",
        entry_image_path: "",
        items: [
          {
            id: "2026-12-09-community-rules-en",
            title: "OpenUU Official Community is Now Open — Group Rules",
            summary: "Join our official community group and please follow the community guidelines.",
            body: "### OpenUU Official Community is Now Open\n\nClick **Community** in the bottom-left sidebar to join our official group! To keep the community welcoming and productive, please follow these rules:\n\n#### Welcome Topics\n- **OpenUU**: Usage tips, feature suggestions, bug reports, and release feedback\n- **AI**: AI tools, workflows, and related technical discussions\n\n#### Strictly Prohibited\n- No insults, harassment, or personal attacks\n- No political discussions\n- No spamming, flooding, or unsolicited ads\n- No discussions about VPNs / proxy circumvention tools (🪜) or other sensitive topics\n- Zero tolerance for NSFW/pornography, gambling, drugs, or any illegal content\n\n#### Before Asking a Question\n> Maintainer bandwidth is limited. Please **try asking an AI assistant or searching first** before posting. If you're still stuck, share your OS version, error details, or steps to reproduce so we can help faster.\n\n*Note: Members who repeatedly violate the rules after warnings will be removed from the group. Thank you for your cooperation!*",
            image_path: "",
            link_label: "",
            link_url: "",
            published_at: "2026-12-09T01:55:00Z",
            pinned: true,
          },
        ],
      },
    },
  },
};

function guessCommunityAssetContentType(path) {
  const lower = path.toLowerCase();
  if (lower.endsWith(".png")) return "image/png";
  if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return "image/jpeg";
  if (lower.endsWith(".webp")) return "image/webp";
  if (lower.endsWith(".gif")) return "image/gif";
  if (lower.endsWith(".svg")) return "image/svg+xml";
  if (lower.endsWith(".avif")) return "image/avif";
  if (lower.endsWith(".json")) return "application/json; charset=utf-8";
  return "application/octet-stream";
}

function parseCommunityAssetPath(rawSubpath) {
  const cleaned = String(rawSubpath || "").replace(/^\/+|\/+$/g, "");
  if (!cleaned) return null;
  const segments = cleaned.split("/");
  if (segments.length > 4) return null;
  const decoded = [];
  for (const seg of segments) {
    let part;
    try {
      part = decodeURIComponent(seg);
    } catch {
      return null;
    }
    if (!part || part === "." || part === ".." || !SAFE_COMMUNITY_ASSET_SEGMENT_RE.test(part)) {
      return null;
    }
    decoded.push(part);
  }
  return decoded.join("/");
}

function resolveCommunityAssetUrl(rawUrl, rawPath, origin, r2PublicBase) {
  const direct = typeof rawUrl === "string" ? rawUrl.trim() : "";
  if (direct && (direct.startsWith("https://") || direct.startsWith("http://"))) {
    return direct;
  }
  const rel = parseCommunityAssetPath(typeof rawPath === "string" ? rawPath : direct);
  if (!rel) return null;
  const encPath = rel
    .split("/")
    .map((s) => encodeURIComponent(s))
    .join("/");
  if (r2PublicBase) {
    return `${r2PublicBase}/${COMMUNITY_ASSETS_R2_PREFIX}${encPath}`;
  }
  return `${origin}/v1/assets/${encPath}`;
}

function normalizeLangTag(raw) {
  const clean = String(raw || "").trim().replace(/_/g, "-");
  return clean || "en";
}

function selectLocaleConfig(localesMap, requestedLang) {
  if (!localesMap || typeof localesMap !== "object") {
    return { resolvedLang: "en", localeData: DEFAULT_COMMUNITY_CONFIG.locales.en };
  }
  const keyLookup = new Map();
  for (const k of Object.keys(localesMap)) {
    keyLookup.set(k.toLowerCase(), k);
  }

  const norm = normalizeLangTag(requestedLang).toLowerCase();
  const candidates = [norm];
  if (norm === "zh-cn" || norm === "zh-sg" || norm === "zh") {
    candidates.push("zh-hans");
  } else if (norm === "zh-tw" || norm === "zh-hk" || norm === "zh-mo") {
    candidates.push("zh-hant", "zh-hans");
  } else if (norm.startsWith("zh-hant")) {
    candidates.push("zh-hant", "zh-hans");
  } else if (norm.startsWith("zh")) {
    candidates.push("zh-hans");
  } else if (norm.includes("-")) {
    candidates.push(norm.split("-")[0]);
  }
  candidates.push("en", "default");

  for (const cand of candidates) {
    const matchedKey = keyLookup.get(cand);
    if (matchedKey && localesMap[matchedKey] && typeof localesMap[matchedKey] === "object") {
      return { resolvedLang: matchedKey, localeData: localesMap[matchedKey] };
    }
  }

  const firstKey = Object.keys(localesMap)[0];
  if (firstKey && localesMap[firstKey]) {
    return { resolvedLang: firstKey, localeData: localesMap[firstKey] };
  }
  return { resolvedLang: "en", localeData: DEFAULT_COMMUNITY_CONFIG.locales.en };
}

function sanitizeOptionalString(v) {
  if (typeof v !== "string") return null;
  const trimmed = v.trim();
  return trimmed ? trimmed : null;
}

async function handleCommunityAsset(request, subpath, env, ctx) {
  if (!env.RELEASES_R2) {
    return jsonResponse({ error: "r2_not_configured" }, 503);
  }
  const relPath = parseCommunityAssetPath(subpath);
  if (!relPath) {
    return jsonResponse({ error: "invalid_asset_path" }, 400);
  }
  const key = `${COMMUNITY_ASSETS_R2_PREFIX}${relPath}`;

  const cache = caches.default;
  const cacheKey = new Request(request.url, { method: "GET" });
  if (request.method === "GET") {
    const cached = await cache.match(cacheKey);
    if (cached) return cached;
  }

  if (request.method === "HEAD") {
    const head = await env.RELEASES_R2.head(key);
    if (!head) {
      return jsonResponse({ error: "asset_not_found" }, 404);
    }
    const headers = new Headers();
    head.writeHttpMetadata(headers);
    if (!headers.has("content-type")) {
      headers.set("content-type", guessCommunityAssetContentType(relPath));
    }
    headers.set("content-length", String(head.size));
    if (head.httpEtag) headers.set("etag", head.httpEtag);
    headers.set("cache-control", "public, max-age=3600");
    headers.set("access-control-allow-origin", "*");
    return new Response(null, { status: 200, headers });
  }

  const obj = await env.RELEASES_R2.get(key);
  if (!obj) {
    return jsonResponse({ error: "asset_not_found" }, 404);
  }

  const headers = new Headers();
  obj.writeHttpMetadata(headers);
  if (!headers.has("content-type")) {
    headers.set("content-type", guessCommunityAssetContentType(relPath));
  }
  headers.set("content-length", String(obj.size));
  if (obj.httpEtag) headers.set("etag", obj.httpEtag);
  headers.set("cache-control", "public, max-age=3600");
  headers.set("access-control-allow-origin", "*");
  headers.set("access-control-allow-methods", "GET, HEAD, OPTIONS");

  const resp = new Response(obj.body, { status: 200, headers });
  if (obj.size <= 16 * 1024 * 1024 && ctx?.waitUntil) {
    ctx.waitUntil(cache.put(cacheKey, resp.clone()));
  }
  return resp;
}

async function handleCommunityFeed(request, reqUrl, env, ctx) {
  const requestedLang = normalizeLangTag(reqUrl?.searchParams?.get("lang") || "en");
  const forceRefresh = reqUrl?.searchParams?.get("refresh") === "1";

  const cache = caches.default;
  const cacheKey = new Request(`${reqUrl.origin}/v1/community?lang=${encodeURIComponent(requestedLang.toLowerCase())}`, {
    method: "GET",
  });
  if (!forceRefresh) {
    const cached = await cache.match(cacheKey);
    if (cached) return cached;
  }

  let rawConfig = DEFAULT_COMMUNITY_CONFIG;
  let source = "default";
  if (env?.RELEASES_R2) {
    try {
      const obj = await env.RELEASES_R2.get(COMMUNITY_CONFIG_R2_KEY);
      if (obj) {
        const parsed = await obj.json();
        if (parsed && typeof parsed === "object" && parsed.locales && typeof parsed.locales === "object") {
          rawConfig = parsed;
          source = "r2";
        }
      }
    } catch {
      // Fallback to built-in default config when R2 JSON is missing or malformed
    }
  }

  const isWranglerLocal = reqUrl?.protocol === "http:" && reqUrl?.hostname === "openuu.1kb.ren";
  const origin = isWranglerLocal ? "http://127.0.0.1:8787" : (reqUrl?.origin || "https://openuu.1kb.ren");
  const r2PublicBase = String(env?.R2_PUBLIC_BASE_URL || "").replace(/\/+$/, "");
  const { resolvedLang, localeData } = selectLocaleConfig(rawConfig.locales, requestedLang);

  const rawGroup = localeData?.group_chat && typeof localeData.group_chat === "object" ? localeData.group_chat : {};
  const rawTabs = Array.isArray(rawGroup.tabs) ? rawGroup.tabs : [];
  const tabs = rawTabs
    .filter((t) => t && typeof t === "object")
    .map((t, idx) => ({
      id: sanitizeOptionalString(t.id) || `tab-${idx + 1}`,
      label: sanitizeOptionalString(t.label) || `Tab ${idx + 1}`,
      title: sanitizeOptionalString(t.title) || sanitizeOptionalString(t.label) || "",
      description: sanitizeOptionalString(t.description) || "",
      image_url: resolveCommunityAssetUrl(t.image_url, t.image_path, origin, r2PublicBase),
      copy_label: sanitizeOptionalString(t.copy_label),
      copy_value: sanitizeOptionalString(t.copy_value),
      action_label: sanitizeOptionalString(t.action_label),
      action_url: sanitizeOptionalString(t.action_url),
    }));

  const rawAnn = localeData?.announcements && typeof localeData.announcements === "object" ? localeData.announcements : {};
  const rawItems = Array.isArray(rawAnn.items) ? rawAnn.items : [];
  const items = rawItems
    .filter((a) => a && typeof a === "object" && sanitizeOptionalString(a.id) && sanitizeOptionalString(a.title))
    .map((a) => ({
      id: sanitizeOptionalString(a.id),
      title: sanitizeOptionalString(a.title),
      summary: sanitizeOptionalString(a.summary) || "",
      body: typeof a.body === "string" ? a.body : "",
      image_url: resolveCommunityAssetUrl(a.image_url, a.image_path, origin, r2PublicBase),
      link_label: sanitizeOptionalString(a.link_label),
      link_url: sanitizeOptionalString(a.link_url),
      published_at: sanitizeOptionalString(a.published_at) || "",
      pinned: Boolean(a.pinned),
    }));

  const refreshIntervalSec = Math.max(
    300,
    Number(rawConfig.refresh_interval_sec || COMMUNITY_DEFAULT_REFRESH_SEC) || COMMUNITY_DEFAULT_REFRESH_SEC
  );

  const payload = {
    schema_version: Number(rawConfig.schema_version || 1),
    source,
    requested_lang: requestedLang,
    resolved_lang: resolvedLang,
    refresh_interval_sec: refreshIntervalSec,
    updated_at: sanitizeOptionalString(rawConfig.updated_at) || "",
    group_chat: {
      enabled: rawGroup.enabled !== false && tabs.length > 0,
      entry_title: sanitizeOptionalString(rawGroup.entry_title) || "",
      entry_subtitle: sanitizeOptionalString(rawGroup.entry_subtitle) || "",
      entry_image_url: resolveCommunityAssetUrl(rawGroup.entry_image_url, rawGroup.entry_image_path, origin, r2PublicBase),
      modal_title: sanitizeOptionalString(rawGroup.modal_title) || "",
      modal_subtitle: sanitizeOptionalString(rawGroup.modal_subtitle) || "",
      tabs,
    },
    announcements: {
      enabled: rawAnn.enabled !== false,
      entry_title: sanitizeOptionalString(rawAnn.entry_title) || "",
      entry_image_url: resolveCommunityAssetUrl(rawAnn.entry_image_url, rawAnn.entry_image_path, origin, r2PublicBase),
      items,
    },
  };

  const resp = new Response(JSON.stringify(payload), {
    status: 200,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "public, max-age=60",
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "GET, HEAD, OPTIONS",
    },
  });

  if (!forceRefresh && ctx?.waitUntil) {
    ctx.waitUntil(cache.put(cacheKey, resp.clone()));
  }
  return resp;
}

const VERSION_STATS_RETENTION_MS = 60 * 24 * 3600 * 1000; // 60 days
const VERSION_STATS_CACHE_TTL_SEC = 300; // 5 minutes
const VERSION_STATS_CACHE_URL = "https://cache.openuu.internal/v1/latest-release-stats-bundle-v2";

async function runWithVersionSchema(db, fn) {
  try {
    return await fn();
  } catch (err) {
    if (/no such table/i.test(String(err?.message || err))) {
      await ensureSchema(db);
      return await fn();
    }
    throw err;
  }
}

function parseClientVersionUA(ua) {
  const s = String(ua || "").trim();
  if (!s) return null;
  let m = s.match(/^OpenUU-([A-Za-z0-9_-]{1,20})\/v?([0-9][0-9A-Za-z._-]{0,31})/);
  if (m) {
    const rawPlat = m[1].toLowerCase();
    const platMap = {
      macos: "macOS",
      windows: "Windows",
      android: "Android",
      ios: "iOS",
      harmonyos: "HarmonyOS",
      ohos: "HarmonyOS",
      linux: "Linux",
      web: "Web",
    };
    const platform = platMap[rawPlat] || m[1];
    return { platform, version: m[2] };
  }
  m = s.match(/^OpenUU\/v?([0-9][0-9A-Za-z._-]{0,31})/);
  if (m) {
    return { platform: "Core", version: m[1] };
  }
  return null;
}

async function recordClientVersionSeen(request, channel, env) {
  if (!env?.DB) return;
  const parsed = parseClientVersionUA(request?.headers?.get("User-Agent"));
  if (!parsed) return;
  try {
    const ip =
      request.headers.get("CF-Connecting-IP") ||
      request.headers.get("X-Forwarded-For") ||
      "unknown";
    const data = new TextEncoder().encode(
      `openuu-ver-v1|${ip}|${parsed.platform}|${parsed.version}`
    );
    const digest = await crypto.subtle.digest("SHA-256", data);
    const clientHash = bytesToHex(new Uint8Array(digest)).slice(0, 32);
    const now = Date.now();
    await runWithVersionSchema(env.DB, () =>
      env.DB.prepare(
        `INSERT INTO client_version_seen (client_hash, platform, version, channel, first_seen_ms, last_seen_ms, hits)
         VALUES (?, ?, ?, ?, ?, ?, 1)
         ON CONFLICT(client_hash) DO UPDATE SET
           channel = excluded.channel,
           last_seen_ms = excluded.last_seen_ms,
           hits = hits + 1`
      )
        .bind(clientHash, parsed.platform, parsed.version, channel, now, now)
        .run()
    );

    if (Math.random() < 0.01) {
      await env.DB.prepare("DELETE FROM client_version_seen WHERE last_seen_ms < ?")
        .bind(now - VERSION_STATS_RETENTION_MS)
        .run();
    }
  } catch {
    // Never let analytics interfere with release check responses
  }
}

function buildWindowStatsFromGroupedRows(groupedRows, windowKey, globalTotals, generatedAtMs) {
  const uniqueFieldMap = {
    "24h": "unique_24h",
    "7d": "unique_7d",
    "30d": "unique_30d",
    all: "unique_all",
  };
  const hitsFieldMap = {
    "24h": "hits_24h",
    "7d": "hits_7d",
    "30d": "hits_30d",
    all: "hits_all",
  };
  const uField = uniqueFieldMap[windowKey] || "unique_7d";
  const hField = hitsFieldMap[windowKey] || "hits_7d";

  const byVersionMap = new Map();
  const byPlatformMap = new Map();
  const byChannel = { stable: 0, beta: 0 };
  let windowUnique = 0;
  let windowHits = 0;
  const byPlatformVersion = [];

  for (const r of groupedRows) {
    const unique = Number(r[uField] || 0);
    if (unique <= 0) continue;
    const platform = String(r.platform || "Unknown");
    const version = String(r.version || "unknown");
    const channel = String(r.channel || "stable");
    const hits = Number(r[hField] || 0);
    const lastSeen = Number(r.last_seen_ms || 0);

    windowUnique += unique;
    windowHits += hits;
    if (channel === "beta") byChannel.beta += unique;
    else byChannel.stable += unique;

    let vEntry = byVersionMap.get(version);
    if (!vEntry) {
      vEntry = {
        version,
        unique: 0,
        hits: 0,
        platforms: {},
        channels: { stable: 0, beta: 0 },
        last_seen_ms: 0,
      };
      byVersionMap.set(version, vEntry);
    }
    vEntry.unique += unique;
    vEntry.hits += hits;
    vEntry.platforms[platform] = (vEntry.platforms[platform] || 0) + unique;
    if (channel === "beta") vEntry.channels.beta += unique;
    else vEntry.channels.stable += unique;
    if (lastSeen > vEntry.last_seen_ms) vEntry.last_seen_ms = lastSeen;

    let pEntry = byPlatformMap.get(platform);
    if (!pEntry) {
      pEntry = { platform, unique: 0, hits: 0 };
      byPlatformMap.set(platform, pEntry);
    }
    pEntry.unique += unique;
    pEntry.hits += hits;

    byPlatformVersion.push({ platform, version, channel, unique, hits, last_seen_ms: lastSeen });
  }

  const byVersion = Array.from(byVersionMap.values()).sort(
    (a, b) => b.unique - a.unique || compareSemver(b.version, a.version)
  );
  const byPlatform = Array.from(byPlatformMap.values()).sort((a, b) => b.unique - a.unique);
  byPlatformVersion.sort(
    (a, b) => b.unique - a.unique || compareSemver(b.version, a.version)
  );

  return {
    ok: true,
    window: windowKey,
    generated_at_ms: generatedAtMs,
    totals: {
      window_unique: windowUnique,
      window_hits: windowHits,
      ...globalTotals,
    },
    by_channel: byChannel,
    by_platform: byPlatform,
    by_version: byVersion,
    by_platform_version: byPlatformVersion.slice(0, 60),
  };
}

async function queryVersionStatsBundleFromD1(db) {
  const now = Date.now();
  const c24h = now - 24 * 3600 * 1000;
  const c7d = now - 7 * 24 * 3600 * 1000;
  const c30d = now - 30 * 24 * 3600 * 1000;

  // Single sequential table scan computes global totals + all 4 time windows at once
  const rowsRes = await runWithVersionSchema(db, () =>
    db
      .prepare(
        `SELECT
           platform,
           version,
           channel,
           COUNT(*) AS unique_all,
           COALESCE(SUM(hits), 0) AS hits_all,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN 1 ELSE 0 END), 0) AS unique_24h,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN hits ELSE 0 END), 0) AS hits_24h,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN 1 ELSE 0 END), 0) AS unique_7d,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN hits ELSE 0 END), 0) AS hits_7d,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN 1 ELSE 0 END), 0) AS unique_30d,
           COALESCE(SUM(CASE WHEN last_seen_ms >= ? THEN hits ELSE 0 END), 0) AS hits_30d,
           MIN(first_seen_ms) AS first_seen_ms,
           MAX(last_seen_ms) AS last_seen_ms
         FROM client_version_seen
         GROUP BY platform, version, channel`
      )
      .bind(c24h, c24h, c7d, c7d, c30d, c30d)
      .all()
  );

  const groupedRows = Array.isArray(rowsRes?.results) ? rowsRes.results : [];
  let uniqueAll = 0;
  let unique24h = 0;
  let unique7d = 0;
  let unique30d = 0;
  let hitsAll = 0;
  let sinceMs = null;
  let latestSeenMs = null;

  for (const r of groupedRows) {
    uniqueAll += Number(r.unique_all || 0);
    unique24h += Number(r.unique_24h || 0);
    unique7d += Number(r.unique_7d || 0);
    unique30d += Number(r.unique_30d || 0);
    hitsAll += Number(r.hits_all || 0);
    const fs = Number(r.first_seen_ms || 0);
    const ls = Number(r.last_seen_ms || 0);
    if (fs > 0 && (sinceMs === null || fs < sinceMs)) sinceMs = fs;
    if (ls > 0 && (latestSeenMs === null || ls > latestSeenMs)) latestSeenMs = ls;
  }

  const globalTotals = {
    unique_24h: unique24h,
    unique_7d: unique7d,
    unique_30d: unique30d,
    unique_all: uniqueAll,
    hits_all: hitsAll,
    since_ms: sinceMs,
    latest_seen_ms: latestSeenMs,
  };

  const windows = {
    "24h": buildWindowStatsFromGroupedRows(groupedRows, "24h", globalTotals, now),
    "7d": buildWindowStatsFromGroupedRows(groupedRows, "7d", globalTotals, now),
    "30d": buildWindowStatsFromGroupedRows(groupedRows, "30d", globalTotals, now),
    all: buildWindowStatsFromGroupedRows(groupedRows, "all", globalTotals, now),
  };

  return {
    generated_at_ms: now,
    windows,
  };
}

async function handleLatestReleaseStats(request, reqUrl, env, ctx) {
  const expectedToken = String(env?.OPS_STATS_TOKEN || "").trim();
  if (!expectedToken) {
    return jsonResponse({ error: "stats_not_configured" }, 503);
  }
  const authHeader = String(request.headers.get("Authorization") || "");
  const providedToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
  if (!timingSafeEqualStr(expectedToken, providedToken)) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  if (!env?.DB) {
    return jsonResponse({ error: "db_unavailable" }, 503);
  }

  try {
    const forceRefresh = reqUrl?.searchParams?.get("refresh") === "1";
    const rawWindow = (reqUrl?.searchParams?.get("window") || "7d").trim().toLowerCase();
    const cache = typeof caches !== "undefined" && caches?.default ? caches.default : null;
    const cacheKey = new Request(VERSION_STATS_CACHE_URL, { method: "GET" });

    let bundle = null;
    let fromCache = false;

    if (!forceRefresh && cache) {
      const cachedResp = await cache.match(cacheKey);
      if (cachedResp) {
        try {
          const parsed = await cachedResp.json();
          if (parsed && parsed.windows && typeof parsed.windows === "object") {
            bundle = parsed;
            fromCache = true;
          }
        } catch {
          bundle = null;
        }
      }
    }

    if (!bundle) {
      bundle = await queryVersionStatsBundleFromD1(env.DB);
      fromCache = false;
      if (cache) {
        const cacheResp = new Response(JSON.stringify(bundle), {
          status: 200,
          headers: {
            "content-type": "application/json; charset=utf-8",
            "cache-control": `public, max-age=${VERSION_STATS_CACHE_TTL_SEC}`,
          },
        });
        if (ctx && typeof ctx.waitUntil === "function") {
          ctx.waitUntil(cache.put(cacheKey, cacheResp));
        } else {
          await cache.put(cacheKey, cacheResp);
        }
      }
    }

    let bodyObj;
    if (rawWindow === "multi") {
      bodyObj = {
        ok: true,
        window: "multi",
        cached: fromCache,
        cache_ttl_sec: VERSION_STATS_CACHE_TTL_SEC,
        generated_at_ms: bundle.generated_at_ms,
        windows: bundle.windows,
      };
    } else {
      const validWindows = ["24h", "7d", "30d", "all"];
      const windowKey = validWindows.includes(rawWindow) ? rawWindow : "7d";
      bodyObj = {
        ...bundle.windows[windowKey],
        cached: fromCache,
        cache_ttl_sec: VERSION_STATS_CACHE_TTL_SEC,
      };
    }

    return new Response(JSON.stringify(bodyObj), {
      status: 200,
      headers: {
        "content-type": "application/json; charset=utf-8",
        "cache-control": "no-store",
      },
    });
  } catch (e) {
    return jsonResponse({ error: String(e?.message || e) }, 500);
  }
}

async function handleLatestRelease(request, reqUrl, env, ctx) {
  try {
    const forceRefresh = reqUrl?.searchParams?.get("refresh") === "1";
    const rawChannel = (reqUrl?.searchParams?.get("channel") || "stable").trim().toLowerCase();
    const channel = rawChannel === "beta" || rawChannel === "prerelease" ? "beta" : "stable";
    if (ctx && typeof ctx.waitUntil === "function") {
      ctx.waitUntil(recordClientVersionSeen(request, channel, env));
    }
    const bucket = forceRefresh ? Date.now() : Math.floor(Date.now() / 60000);
    const ghUrl =
      channel === "beta"
        ? `https://api.github.com/repos/onekb/OpenUU/releases?per_page=15&_b=${bucket}`
        : `https://api.github.com/repos/onekb/OpenUU/releases/latest?_b=${bucket}`;
    const upstream = await fetch(ghUrl, {
      headers: {
        Accept: "application/vnd.github+json",
        "User-Agent": "OpenUU-Coord-Worker/1.12.1",
      },
      cf: {
        cacheEverything: !forceRefresh,
        cacheTtl: forceRefresh ? 0 : 60,
      },
    });
    if (!upstream.ok) {
      return jsonResponse({ error: `github_upstream_${upstream.status}` }, 502);
    }
    const payload = await upstream.json();
    let rel = null;
    if (channel === "beta" && Array.isArray(payload)) {
      const candidates = payload.filter((r) => r && !r.draft && typeof r.tag_name === "string" && r.tag_name.trim());
      for (const item of candidates) {
        if (!rel || compareSemver(item.tag_name, rel.tag_name) > 0) {
          rel = item;
        }
      }
      if (!rel) {
        return jsonResponse({ error: "no_release_found" }, 404);
      }
    } else {
      rel = payload;
    }

    const tagName = String(rel.tag_name || "").trim();
    const origin = reqUrl?.origin || "https://openuu.1kb.ren";
    const r2PublicBase = String(env?.R2_PUBLIC_BASE_URL || "").replace(/\/+$/, "");
    const rawAssets = Array.isArray(rel.assets) ? rel.assets : [];

    const assets = await Promise.all(
      rawAssets.map(async (a) => {
        const name = String(a.name || "");
        const githubUrl = String(a.browser_download_url || "");
        const mirrors = [];

        if (tagName && name && SAFE_TAG_RE.test(tagName) && SAFE_ASSET_RE.test(name)) {
          const encTag = encodeURIComponent(tagName);
          const encName = encodeURIComponent(name);
          let hasR2 = false;
          if (env?.RELEASES_R2) {
            try {
              hasR2 = Boolean(await env.RELEASES_R2.head(`${tagName}/${name}`));
            } catch {
              hasR2 = false;
            }
          }
          if (hasR2) {
            mirrors.push({
              id: "r2",
              label: "Cloudflare R2",
              url: r2PublicBase
                ? `${r2PublicBase}/${encTag}/${encName}`
                : `${origin}/v1/r2/${encTag}/${encName}`,
            });
          }
          mirrors.push({
            id: "cf_proxy",
            label: "Cloudflare CDN",
            url: `${origin}/v1/download/${encTag}/${encName}`,
          });
        }

        if (githubUrl) {
          mirrors.push({
            id: "github",
            label: "GitHub",
            url: githubUrl,
          });
        }

        return {
          name,
          size: Number(a.size || 0),
          browser_download_url: mirrors[0]?.url || githubUrl,
          github_download_url: githubUrl,
          download_urls: mirrors,
          digest: a.digest ? String(a.digest) : null,
        };
      })
    );

    return new Response(
      JSON.stringify({
        channel,
        tag_name: tagName,
        name: String(rel.name || ""),
        body: String(rel.body || ""),
        html_url: String(rel.html_url || "https://github.com/onekb/OpenUU/releases/latest"),
        published_at: String(rel.published_at || ""),
        draft: Boolean(rel.draft),
        prerelease: Boolean(rel.prerelease),
        assets,
      }),
      {
        status: 200,
        headers: {
          "content-type": "application/json; charset=utf-8",
          "cache-control": "public, max-age=30",
          "access-control-allow-origin": "*",
        },
      }
    );
  } catch (e) {
    return jsonResponse({ error: String(e?.message || e) }, 502);
  }
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (path === "/v1/issue-report" || path.startsWith("/v1/issue-report/")) {
      return handleIssueReportRoute(request, url, path, env);
    }

    if (request.method === "OPTIONS") {
      return jsonResponse({}, 204);
    }

    if (request.method === "GET" && path === "/health") {
      return handleHealth(env);
    }

    if (request.method === "GET" && path === "/v1/latest-release") {
      return handleLatestRelease(request, url, env, ctx);
    }

    if (request.method === "GET" && path === "/v1/latest-release-stats") {
      return handleLatestReleaseStats(request, url, env, ctx);
    }

    if ((request.method === "GET" || request.method === "HEAD") && path.startsWith("/v1/download/")) {
      return handleDownloadProxy(request, path.slice("/v1/download/".length));
    }

    if ((request.method === "GET" || request.method === "HEAD") && path.startsWith("/v1/r2/")) {
      return handleR2Download(request, path.slice("/v1/r2/".length), env, ctx);
    }

    if (request.method === "GET" && path === "/v1/community") {
      return handleCommunityFeed(request, url, env, ctx);
    }

    if ((request.method === "GET" || request.method === "HEAD") && path.startsWith("/v1/assets/")) {
      return handleCommunityAsset(request, path.slice("/v1/assets/".length), env, ctx);
    }

    if (request.method === "POST" && path === "/v1/register") {
      return handleRegister(request, env);
    }

    if (request.method === "POST" && path === "/v1/resolve-batch") {
      return handleResolveBatch(request, env);
    }

    if (request.method === "GET" && path.startsWith("/v1/resolve-endpoint/")) {
      const epId = decodeURIComponent(path.slice("/v1/resolve-endpoint/".length));
      return handleResolveEndpoint(request, epId, env);
    }

    if (request.method === "GET" && path.startsWith("/v1/resolve/")) {
      const code = decodeURIComponent(path.slice("/v1/resolve/".length));
      return handleResolve(request, code, env);
    }

    if (!path.startsWith("/v1/") && env.ASSETS) {
      return env.ASSETS.fetch(request);
    }

    if (request.method === "GET" && path === "/") {
      return handleHealth(env);
    }

    return jsonResponse({ error: "not found" }, 404);
  },
};
