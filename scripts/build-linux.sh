#!/usr/bin/env bash
# Builds OpenUU Linux native binary (X11 & Wayland) and packages .deb + portable .tar.gz.
# When invoked on macOS with OrbStack installed, automatically delegates to the local Linux VM.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "1.12.1")"

# Detect optional prerelease suffix (e.g. `exp.1` -> `RELEASE_VERSION=0.10.5-exp.1`, Debian `0.10.5~exp.1`)
PRE_TAG="$(sed -n 's/.*PRERELEASE_TAG:.*= *"\([^"]*\)".*/\1/p' "$ROOT_DIR/crates/openuu-linux/src/bridge.rs" 2>/dev/null | head -n 1 || true)"
if [ -z "${RELEASE_VERSION:-}" ]; then
  if [ -n "$PRE_TAG" ]; then
    RELEASE_VERSION="${APP_VERSION}-${PRE_TAG}"
  else
    RELEASE_VERSION="${APP_VERSION}"
  fi
fi
RELEASE_VERSION="${RELEASE_VERSION#v}"
DEB_VERSION="${RELEASE_VERSION/-/\~}"

if [ "$(uname -s)" = "Darwin" ]; then
  ORB_VM="${OPENUU_LINUX_ORB_VM:-openuu-ubuntu}"
  if command -v orb >/dev/null 2>&1 && orb list 2>/dev/null | awk '{print $1}' | grep -qx "$ORB_VM"; then
    echo "==> macOS detected: delegating Linux build to OrbStack VM '$ORB_VM' (v${RELEASE_VERSION})..."
    exec orb -m "$ORB_VM" bash -lc "cd '$ROOT_DIR' && RELEASE_VERSION='$RELEASE_VERSION' ./scripts/build-linux.sh"
  else
    echo "ERROR: build-linux.sh must run on Linux (or macOS with OrbStack VM '$ORB_VM')." >&2
    exit 1
  fi
fi

if [ -f "$HOME/.cargo/env" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
fi

HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  x86_64|amd64)
    DEB_ARCH="amd64"
    PORTABLE_ARCH="x86_64"
    ;;
  aarch64|arm64)
    DEB_ARCH="arm64"
    PORTABLE_ARCH="arm64"
    ;;
  *)
    echo "ERROR: Unsupported Linux architecture: $HOST_ARCH" >&2
    exit 1
    ;;
esac

TARGET_DIR="${CARGO_TARGET_DIR:-/var/tmp/openuu-linux-target}"
OUT_DIR="$ROOT_DIR/build/linux"
mkdir -p "$OUT_DIR"

echo "==> 1/3 Building openuu-linux v${RELEASE_VERSION} (${DEB_ARCH}) in release mode..."
CARGO_TARGET_DIR="$TARGET_DIR" cargo build \
  --manifest-path "$ROOT_DIR/crates/openuu-linux/Cargo.toml" \
  --release \
  --bin openuu

BIN_PATH="$TARGET_DIR/release/openuu"
if [ ! -f "$BIN_PATH" ]; then
  echo "ERROR: Expected binary not found at $BIN_PATH" >&2
  exit 1
fi
strip "$BIN_PATH" 2>/dev/null || true

echo "==> 2/3 Packaging Debian/Ubuntu/Mint installer (.deb, Debian version ${DEB_VERSION})..."
PKG_STAGE="$(mktemp -d)"
trap 'rm -rf "$PKG_STAGE"' EXIT

mkdir -p \
  "$PKG_STAGE/DEBIAN" \
  "$PKG_STAGE/usr/bin" \
  "$PKG_STAGE/usr/share/applications" \
  "$PKG_STAGE/usr/share/icons/hicolor/256x256/apps" \
  "$PKG_STAGE/usr/share/openuu/gnome-extension/openuu-bridge@openuu.org"

cp "$BIN_PATH" "$PKG_STAGE/usr/bin/openuu"
chmod 0755 "$PKG_STAGE/usr/bin/openuu"

cp "$ROOT_DIR/apps/linux/openuu.desktop" "$PKG_STAGE/usr/share/applications/openuu.desktop"
chmod 0644 "$PKG_STAGE/usr/share/applications/openuu.desktop"

if [ -f "$ROOT_DIR/apps/macos/Resources/AppIcon.png" ]; then
  cp "$ROOT_DIR/apps/macos/Resources/AppIcon.png" "$PKG_STAGE/usr/share/icons/hicolor/256x256/apps/openuu.png"
elif [ -f "$ROOT_DIR/apps/windows/OpenUUApp/Resources/AppIcon.png" ]; then
  cp "$ROOT_DIR/apps/windows/OpenUUApp/Resources/AppIcon.png" "$PKG_STAGE/usr/share/icons/hicolor/256x256/apps/openuu.png"
fi

cp "$ROOT_DIR/apps/linux/gnome-extension/metadata.json" \
   "$PKG_STAGE/usr/share/openuu/gnome-extension/openuu-bridge@openuu.org/metadata.json"
cp "$ROOT_DIR/apps/linux/gnome-extension/extension.js" \
   "$PKG_STAGE/usr/share/openuu/gnome-extension/openuu-bridge@openuu.org/extension.js"

INSTALLED_KB="$(du -sk "$PKG_STAGE/usr" | awk '{print $1}')"

cat > "$PKG_STAGE/DEBIAN/control" << EOF
Package: openuu
Version: ${DEB_VERSION}
Section: net
Priority: optional
Architecture: ${DEB_ARCH}
Installed-Size: ${INSTALLED_KB}
Depends: libc6, libdbus-1-3, libgtk-4-1, libadwaita-1-0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good, gstreamer1.0-libav, libpulse0, libx11-6, libxcomposite1, libxdamage1, libxfixes3, libxtst6, libxrandr2
Recommends: gstreamer1.0-plugins-bad, gstreamer1.0-plugins-ugly, gstreamer1.0-pipewire, gstreamer1.0-gtk4, xdg-desktop-portal
Maintainer: OpenUU Contributors <https://github.com/onekb/OpenUU>
Homepage: https://openuu.1kb.ren
Description: Low-latency P2P single-window and full-desktop remote control
 OpenUU provides P2P QUIC/WebRTC single-application window and full-screen
 remote control across Linux (X11 & Wayland), macOS, Windows, iOS, and Android.
EOF

DEB_OUT="$OUT_DIR/OpenUU-v${RELEASE_VERSION}-Linux-${DEB_ARCH}.deb"
dpkg-deb --root-owner-group --build "$PKG_STAGE" "$DEB_OUT"
cp -f "$DEB_OUT" "$OUT_DIR/OpenUU-Linux-${DEB_ARCH}.deb"

echo "==> 3/3 Packaging portable archive (.tar.gz)..."
TAR_OUT="$OUT_DIR/OpenUU-v${RELEASE_VERSION}-Linux-${PORTABLE_ARCH}.tar.gz"
tar -C "$PKG_STAGE/usr" -czf "$TAR_OUT" bin share
cp -f "$TAR_OUT" "$OUT_DIR/OpenUU-Linux-${PORTABLE_ARCH}.tar.gz"

echo "==> Done! Linux artifacts:"
ls -lh "$DEB_OUT" "$TAR_OUT"
