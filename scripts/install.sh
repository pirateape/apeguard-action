#!/bin/bash
# ApeGuard GitHub Action — Binary Installer
# Downloads the appropriate ApeGuard binary for the runner's OS/arch.
set -euo pipefail

VERSION="${APEGUARD_VERSION:-latest}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.apeguard}"

# Detect OS and architecture
OS=$(uname -s | tr '[:upper:]' '[:lower:]')
ARCH=$(uname -m)

case "$OS" in
  linux)
    case "$ARCH" in
      x86_64|amd64) TARGET="x86_64-unknown-linux-gnu" ;;
      aarch64|arm64) TARGET="aarch64-unknown-linux-gnu" ;;
      *) echo "❌ Unsupported architecture: $ARCH on Linux"; exit 1 ;;
    esac
    ;;
  darwin)
    case "$ARCH" in
      x86_64) TARGET="x86_64-apple-darwin" ;;
      arm64)  TARGET="aarch64-apple-darwin" ;;
      *) echo "❌ Unsupported architecture: $ARCH on macOS"; exit 1 ;;
    esac
    ;;
  *)
    echo "❌ Unsupported OS: $OS (ApeGuard supports Linux and macOS runners)"
    exit 1
    ;;
esac

# Determine download URL
if [ "$VERSION" = "latest" ]; then
  BASE_URL="https://github.com/pirateape/ape-guard/releases/latest/download"
else
  BASE_URL="https://github.com/pirateape/ape-guard/releases/download/v${VERSION}"
fi

DOWNLOAD_URL="${BASE_URL}/apeguard-${TARGET}"

# Download the binary and its checksum
echo "::group::📦 Installing ApeGuard"
echo "  Version: ${VERSION}"
echo "  Platform: ${TARGET}"
echo "  Download: ${DOWNLOAD_URL}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for file in apeguard apeguard.sha256; do
  url="${DOWNLOAD_URL}${file#apeguard}"
  curl -sSfL --retry 3 -o "$work/$file" "$url" || {
    echo "::error::Could not download ApeGuard from ${url}"
    if [ "$TARGET" = aarch64-unknown-linux-gnu ]; then
      echo "   ApeGuard 2.1.0 and older have no binary for Linux on ARM. Use an x64 runner for those."
    fi
    echo "   Check version exists at: https://github.com/pirateape/ape-guard/releases"
    exit 1
  }
done

# sha256sum on Linux, shasum on macOS
if command -v sha256sum >/dev/null; then
  actual="$(sha256sum "$work/apeguard")"
else
  actual="$(shasum -a 256 "$work/apeguard")"
fi
# Only the first word counts: the file names differ
read -r expected _ < "$work/apeguard.sha256" || true
if [ "${actual%% *}" != "$expected" ]; then
  echo "::error::The ApeGuard download doesn't match its checksum."
  exit 1
fi

mkdir -p "$INSTALL_DIR"
mv "$work/apeguard" "${INSTALL_DIR}/apeguard"
chmod +x "${INSTALL_DIR}/apeguard"

# Verify installation
"${INSTALL_DIR}/apeguard" version

echo "✅ ApeGuard installed successfully"
echo "::endgroup::"

# Add to PATH for subsequent steps
echo "${INSTALL_DIR}" >> "$GITHUB_PATH"
echo "APEGUARD_BIN=${INSTALL_DIR}/apeguard" >> "$GITHUB_ENV"
