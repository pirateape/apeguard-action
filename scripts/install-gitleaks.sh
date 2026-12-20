#!/bin/bash
# ApeGuard GitHub Action — Gitleaks installer
# ApeGuard runs Gitleaks for the secrets layer. Without it nothing is checked,
# so any problem here fails the action.
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/.apeguard}"

# To update: change the version and all four checksums together. They are in
# gitleaks_<version>_checksums.txt of the Gitleaks release.
VERSION="8.30.1"
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)
    PLATFORM="linux_x64"
    SHA256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" ;;
  Linux-aarch64 | Linux-arm64)
    PLATFORM="linux_arm64"
    SHA256="e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080" ;;
  Darwin-x86_64)
    PLATFORM="darwin_x64"
    SHA256="dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709" ;;
  Darwin-arm64)
    PLATFORM="darwin_arm64"
    SHA256="b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5" ;;
  *)
    echo "::error::Gitleaks can't be installed on $(uname -s) $(uname -m)."
    exit 1 ;;
esac

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
archive="$work/gitleaks.tar.gz"
url="https://github.com/gitleaks/gitleaks/releases/download/v${VERSION}/gitleaks_${VERSION}_${PLATFORM}.tar.gz"

curl -sSfL --retry 3 -o "$archive" "$url" || {
  echo "::error::Could not download Gitleaks from ${url}"
  exit 1
}

# sha256sum on Linux, shasum on macOS
if command -v sha256sum >/dev/null; then
  actual="$(sha256sum "$archive")"
else
  actual="$(shasum -a 256 "$archive")"
fi
if [ "${actual%% *}" != "$SHA256" ]; then
  echo "::error::The Gitleaks download doesn't match its checksum."
  exit 1
fi

mkdir -p "$INSTALL_DIR"
tar -xzf "$archive" -C "$INSTALL_DIR" gitleaks
echo "✅ Gitleaks $("$INSTALL_DIR/gitleaks" version) installed"
echo "$INSTALL_DIR" >> "$GITHUB_PATH"
