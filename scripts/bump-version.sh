#!/usr/bin/env bash
# Synchronizes OpenUU's semantic version & integer build number across Cargo, macOS, Windows, Android, iOS, and Web.
# Usage: ./scripts/bump-version.sh <semver> [build_number]
# Example: ./scripts/bump-version.sh 0.7.0 7

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="$ROOT_DIR/VERSION"

NEW_VER="${1:-}"
if [ -z "$NEW_VER" ]; then
  if [ -f "$VERSION_FILE" ]; then
    NEW_VER="$(tr -d '[:space:]' < "$VERSION_FILE")"
  else
    echo "Usage: $0 <X.Y.Z> [build_number]" >&2
    exit 1
  fi
fi

# Strip optional leading 'v'
NEW_VER="${NEW_VER#v}"
if ! [[ "$NEW_VER" =~ ^([0-9]+\.[0-9]+\.[0-9]+)(-([0-9A-Za-z.-]+))?$ ]]; then
  echo "ERROR: Version '$NEW_VER' must be X.Y.Z or X.Y.Z-prerelease (e.g. 0.9.3 or 0.9.3-exp.1)" >&2
  exit 1
fi

CORE_VER="${BASH_REMATCH[1]}"
PRE_TAG="${BASH_REMATCH[3]:-}"
FULL_VER="${NEW_VER}"

IFS='.' read -r V_MAJOR V_MINOR V_PATCH <<< "$CORE_VER"
if [ "$V_PATCH" -gt 0 ] && [ $(( V_PATCH % 2 )) -eq 0 ]; then
  NEXT_ODD=$(( V_PATCH + 1 ))
  echo "ERROR: Patch version '$CORE_VER' must be 0 (initial MINOR/MAJOR release) or an odd number (e.g. ${V_MAJOR}.${V_MINOR}.${NEXT_ODD}). Non-zero even patch versions are disallowed by OpenUU release policy (see AGENTS.md)." >&2
  exit 1
fi
DEFAULT_BUILD=$(( V_MAJOR * 10000 + V_MINOR * 100 + V_PATCH ))
BUILD_NUM="${2:-$DEFAULT_BUILD}"

echo "==> Syncing OpenUU version -> v${FULL_VER} (core ${CORE_VER}, prerelease '${PRE_TAG}', build ${BUILD_NUM})"
printf '%s\n' "$CORE_VER" > "$VERSION_FILE"

PY_BIN="python3"
if ! command -v "$PY_BIN" >/dev/null 2>&1 || ! "$PY_BIN" -c "import sys" >/dev/null 2>&1; then
  PY_BIN="python"
fi

"$PY_BIN" - "$ROOT_DIR" "$CORE_VER" "$BUILD_NUM" "$PRE_TAG" "$FULL_VER" << 'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
ver = sys.argv[2]
build = sys.argv[3]
pre_tag = sys.argv[4]
full_ver = sys.argv[5]

def replace_in(rel_path: str, replacements: list[tuple[str, str]]) -> None:
    p = root / rel_path
    if not p.exists():
        return
    txt = p.read_text(encoding="utf-8")
    orig = txt
    for pat, repl in replacements:
        txt = re.sub(pat, repl, txt, flags=re.MULTILINE)
    if txt != orig:
        p.write_text(txt, encoding="utf-8")
        print(f"    updated {rel_path}")

# 1. Cargo workspace & standalone Linux workspace (+ lockfile local package entries for --locked builds)
replace_in("Cargo.toml", [
    (r'(^\[workspace\.package\][\s\S]*?^version\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
])
replace_in("crates/openuu-linux/Cargo.toml", [
    (r'(^name\s*=\s*"openuu-linux"\s*^version\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
])
for lock_rel in ["Cargo.lock", "crates/openuu-linux/Cargo.lock"]:
    replace_in(lock_rel, [
        (
            r'(^\[\[package\]\]\nname\s*=\s*"openuu-(?:core|cli|coord|relay|web|linux)"\nversion\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")',
            rf'\g<1>{ver}\2',
        ),
    ])
replace_in("crates/openuu-linux/src/bridge.rs", [
    (r'(pub\s+const\s+PRERELEASE_TAG:\s*&\'static\s+str\s*=\s*")[^"]*(";)', rf'\g<1>{pre_tag}\2'),
])
replace_in("scripts/build-linux.sh", [
    (r'^APP_VERSION="\$\(tr -d \x27\[:space:\]\x27 < "\$ROOT_DIR/VERSION" 2>/dev/null \|\| echo "[^"]*"\)"', f'APP_VERSION="$(tr -d \'[:space:]\' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "{ver}")"'),
])

# 2. macOS script & AppUpdater fallback
replace_in("scripts/build-macos.sh", [
    (r'^APP_VERSION="\$\(tr -d \x27\[:space:\]\x27 < "\$ROOT_DIR/VERSION" 2>/dev/null \|\| echo "[^"]*"\)"', f'APP_VERSION="$(tr -d \'[:space:]\' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "{ver}")"'),
    (r'(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+(</string>)', rf'\g<1>${{APP_VERSION}}\2'),
    (r'(<key>CFBundleVersion</key>\s*<string>)[^<]+(</string>)', rf'\g<1>${{APP_BUILD}}\2'),
    (r'^APP_BUILD="[^"]*"', f'APP_BUILD="{build}"'),
])
replace_in("apps/macos/Sources/OpenUUApp/Shared/AppUpdater.swift", [
    (r'(static\s+let\s+fallback\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
    (r'(static\s+let\s+prereleaseTag\s*=\s*")[^"]*(")', rf'\g<1>{pre_tag}\2'),
])

# 3. Windows csproj, manifest, XAML, AppUpdater, Inno Setup, and scripts
replace_in("apps/windows/OpenUUApp/OpenUUApp.csproj", [
    (r'(<Version>)[0-9]+\.[0-9]+\.[0-9]+(</Version>)', rf'\g<1>{ver}\2'),
])
replace_in("apps/windows/OpenUUApp/app.manifest", [
    (r'(assemblyIdentity\s+version=")[0-9]+\.[0-9]+\.[0-9]+\.0(")', rf'\g<1>{ver}.0\2'),
])
replace_in("apps/windows/OpenUUApp/Shared/AppUpdater.cs", [
    (r'(public\s+const\s+string\s+Fallback\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
    (r'(public\s+const\s+string\s+PrereleaseTag\s*=\s*")[^"]*(")', rf'\g<1>{pre_tag}\2'),
])
replace_in("apps/windows/OpenUUApp/Views/MainWindow.xaml", [
    (r'(x:Name="SidebarVersionText"\s+Text=")v[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>v{ver}\2'),
    (r'(x:Name="SettingsCurrentVerText"\s+Text="当前客户端版本：)v[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>v{ver}\2'),
])
replace_in("apps/windows/installer/OpenUU.iss", [
    (r'(#define\s+MyAppVersion\s+")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
])
replace_in("scripts/build-windows.ps1", [
    (r'(\$appVersion\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
    (r'OpenUU-Windows-v[0-9]+\.[0-9]+\.[0-9]+', f'OpenUU-Windows-v{ver}'),
])
replace_in("scripts/verify-windows-e2e.ps1", [
    (r'OpenUU-Windows-v[0-9]+\.[0-9]+\.[0-9]+', f'OpenUU-Windows-v{ver}'),
])

# 4. Android Gradle & AppUpdater fallback
replace_in("apps/android/app/build.gradle.kts", [
    (r'(versionCode\s*=\s*)[0-9]+', rf'\g<1>{build}'),
    (r'(versionName\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
])
replace_in("apps/android/app/src/main/java/ren/onekb/openuu/AppUpdater.kt", [
    (r'(BuildConfig\.VERSION_NAME\.ifBlank\s*\{\s*")[0-9]+\.[0-9]+\.[0-9]+("\s*\})', rf'\g<1>{ver}\2'),
    (r'(const\s+val\s+PRERELEASE_TAG\s*=\s*")[^"]*(")', rf'\g<1>{pre_tag}\2'),
])

# 5. iOS Info.plist, MobileAppUpdater & generate_xcodeproj.py
replace_in("apps/ios/Info.plist", [
    (r'(<key>CFBundleShortVersionString</key>\s*<string>)[0-9]+\.[0-9]+\.[0-9]+(</string>)', rf'\g<1>{ver}\2'),
    (r'(<key>CFBundleVersion</key>\s*<string>)[0-9]+(</string>)', rf'\g<1>{build}\2'),
])
replace_in("apps/ios/Sources/MobileAppUpdater.swift", [
    (r'(static\s+let\s+fallback\s*=\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
    (r'(static\s+let\s+prereleaseTag\s*=\s*")[^"]*(")', rf'\g<1>{pre_tag}\2'),
])
replace_in("apps/ios/generate_xcodeproj.py", [
    (r'(CURRENT_PROJECT_VERSION\s*=\s*)[0-9]+(;)', rf'\g<1>{build}\2'),
    (r'(MARKETING_VERSION\s*=\s*)[0-9]+\.[0-9]+\.[0-9]+(;)', rf'\g<1>{ver}\2'),
])

# 5b. HarmonyOS NEXT app metadata and displayed version
replace_in("apps/ohos/AppScope/app.json5", [
    (r'("versionCode"\s*:\s*)[0-9]+', rf'\g<1>{build}'),
    (r'("versionName"\s*:\s*")[0-9]+\.[0-9]+\.[0-9]+(")', rf'\g<1>{ver}\2'),
])
for ohos_rel in [
    "apps/ohos/entry/src/main/ets/pages/Index.ets",
    "apps/ohos/entry/src/main/ets/service/SessionStore.ets",
]:
    replace_in(ohos_rel, [
        (r"(coreVersion:\s*string\s*=\s*')[0-9]+\.[0-9]+\.[0-9]+(')", rf'\g<1>{ver}\2'),
        (r'(OpenUU for HarmonyOS · v)[0-9]+\.[0-9]+\.[0-9]+( \(Core v)', rf'\g<1>{ver}\2'),
    ])
replace_in("apps/ohos/entry/src/main/ets/service/NativeBridge.ets", [
    (r"(RawNative\.getCoreVersion\(\)\s*:\s*')[0-9]+\.[0-9]+\.[0-9]+(')", rf'\g<1>{ver}\2'),
    (r"(clean\.length\s*>\s*0\s*\?\s*clean\s*:\s*')[0-9]+\.[0-9]+\.[0-9]+(')", rf'\g<1>{ver}\2'),
])

# 6. Cloudflare Worker Landing Page fallback version & download links (Stable releases only)
if not pre_tag:
    replace_in("deploy/cloudflare-worker/public/index.html", [
        (r'(<b data-ver>)v[0-9]+\.[0-9]+\.[0-9]+(</b>)', rf'\g<1>v{ver}\2'),
        (r'(<span data-ver>)v[0-9]+\.[0-9]+\.[0-9]+(</span>)', rf'\g<1>v{ver}\2'),
        (r'releases/download/v[0-9]+\.[0-9]+\.[0-9]+/OpenUU-v[0-9]+\.[0-9]+\.[0-9]+-', f'releases/download/v{ver}/OpenUU-v{ver}-'),
        (r'/v1/r2/v[0-9]+\.[0-9]+\.[0-9]+/OpenUU-v[0-9]+\.[0-9]+\.[0-9]+-HarmonyOS-', f'/v1/r2/v{ver}/OpenUU-v{ver}-HarmonyOS-'),
        (r'download="OpenUU-v[0-9]+\.[0-9]+\.[0-9]+-HarmonyOS-', f'download="OpenUU-v{ver}-HarmonyOS-'),
        (r'(<code>)v[0-9]+\.[0-9]+\.[0-9]+( · arm64 · [0-9]+ MB</code>)', rf'\g<1>v{ver}\2'),
    ])
    replace_in("deploy/cloudflare-worker/public/i18n.js", [
        (r'v[0-9]+\.[0-9]+\.[0-9]+/OpenUU-v[0-9]+\.[0-9]+\.[0-9]+-HarmonyOS-', f'v{ver}/OpenUU-v{ver}-HarmonyOS-'),
        (r'OpenUU-v[0-9]+\.[0-9]+\.[0-9]+-HarmonyOS-', f'OpenUU-v{ver}-HarmonyOS-'),
    ])
    replace_in("deploy/cloudflare-worker/public/app.js", [
        (r'Fallback to v[0-9]+\.[0-9]+\.[0-9]+ built-in URLs', f'Fallback to v{ver} built-in URLs'),
    ])
replace_in("deploy/cloudflare-worker/src/index.js", [
    (r'OpenUU-Coord-Worker/[0-9]+\.[0-9]+\.[0-9]+', f'OpenUU-Coord-Worker/{ver}'),
])

# 7. Browser Web Client version badge, Service Worker cache & module query strings
for web_rel in [
    "deploy/cloudflare-worker/public/web/index.html",
    "deploy/cloudflare-worker/public/web/popup.html",
    "deploy/cloudflare-worker/public/web/app.js",
    "deploy/cloudflare-worker/public/web/transport.js",
]:
    replace_in(web_rel, [
        (r'(<span class="ver-num">)v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(</span>)', rf'\g<1>v{full_ver}\2'),
        (r'(\?v=)[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?', rf'\g<1>{full_ver}'),
    ])
replace_in("deploy/cloudflare-worker/public/web/i18n.js", [
    (r'(expBadge:\s*")v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(")', rf'\g<1>v{full_ver}\2'),
])
replace_in("deploy/cloudflare-worker/public/web/sw.js", [
    (r'(CACHE_NAME\s*=\s*"openuu-web-)v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(")', rf'\g<1>v{full_ver}\2'),
])
PY

if [ -f "$ROOT_DIR/apps/ios/generate_xcodeproj.py" ]; then
  "$PY_BIN" "$ROOT_DIR/apps/ios/generate_xcodeproj.py" >/dev/null
  echo "    regenerated apps/ios/OpenUUMobile.xcodeproj"
fi

echo "==> Version sync complete: v${FULL_VER} (build ${BUILD_NUM})"
