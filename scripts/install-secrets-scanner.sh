#!/bin/bash
# ApeGuard GitHub Action — installer of the scanner for the secrets layer
# ApeGuard runs Betterleaks, or Gitleaks in 2.2.0 and older. Without it nothing
# is checked, so any problem here fails the action.
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/.apeguard}"
APEGUARD="${APEGUARD_BIN:-apeguard}"

# `apeguard version` lists the scanners that this version can use
scanners="$("$APEGUARD" version)"
case "$scanners" in
  *Betterleaks*) NAME="Betterleaks" ;;
  *) NAME="Gitleaks" ;;
esac

# To update: change the version and all four checksums together. They are in
# checksums.txt (Betterleaks) or gitleaks_<version>_checksums.txt of the release.
case "$NAME-$(uname -s)-$(uname -m)" in
  Betterleaks-Linux-x86_64)
    PLATFORM="linux_x64"
    SHA256="08300905d9c526a19712779ba05084a734ed9fdcc633da72a8ec4a708a6ba2ac" ;;
  Betterleaks-Linux-aarch64 | Betterleaks-Linux-arm64)
    PLATFORM="linux_arm64"
    SHA256="8790663ed57553f56aa8b750773c745fc900a5bf88055a224317fea37f096927" ;;
  Betterleaks-Darwin-x86_64)
    PLATFORM="darwin_x64"
    SHA256="3a6dd8b2ccef0d6afedb5cffa32b5fcdafd19dda249f4df6a7366ab3f3c364a4" ;;
  Betterleaks-Darwin-arm64)
    PLATFORM="darwin_arm64"
    SHA256="66b4ee570aeb0a8183503c89f39c5f619a526756ddc07ceaf67e7903754b7fce" ;;
  Gitleaks-Linux-x86_64)
    PLATFORM="linux_x64"
    SHA256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" ;;
  Gitleaks-Linux-aarch64 | Gitleaks-Linux-arm64)
    PLATFORM="linux_arm64"
    SHA256="e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080" ;;
  Gitleaks-Darwin-x86_64)
    PLATFORM="darwin_x64"
    SHA256="dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709" ;;
  Gitleaks-Darwin-arm64)
    PLATFORM="darwin_arm64"
    SHA256="b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5" ;;
  *)
    echo "::error::${NAME} can't be installed on $(uname -s) $(uname -m)."
    exit 1 ;;
esac
case "$NAME" in
  Betterleaks) VERSION="2.0.3"; tool="betterleaks" ;;
  *) VERSION="8.30.1"; tool="gitleaks" ;;
esac

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
archive="$work/scanner.tar.gz"
url="https://github.com/${tool}/${tool}/releases/download/v${VERSION}/${tool}_${VERSION}_${PLATFORM}.tar.gz"

curl -sSfL --retry 3 -o "$archive" "$url" || {
  echo "::error::Could not download ${NAME} from ${url}"
  exit 1
}

# sha256sum on Linux, shasum on macOS
if command -v sha256sum >/dev/null; then
  actual="$(sha256sum "$archive")"
else
  actual="$(shasum -a 256 "$archive")"
fi
if [ "${actual%% *}" != "$SHA256" ]; then
  echo "::error::The ${NAME} download doesn't match its checksum."
  exit 1
fi

mkdir -p "$INSTALL_DIR"
tar -xzf "$archive" -C "$INSTALL_DIR" "$tool"
echo "✅ ${NAME} $("$INSTALL_DIR/$tool" version) installed"
echo "$INSTALL_DIR" >> "$GITHUB_PATH"
