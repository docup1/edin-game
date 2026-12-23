#!/usr/bin/env bash
set -euo pipefail
arch="${1:-amd64}"
case "$arch" in
  amd64) checksum=cc1ee303923d27044316b0ecb7d506ffc564f52dd8f969c71646357dbad3837b ;;
  arm64) checksum=1ca47384b3107f2fe6460be6b07216a6fbd1438b87625af6cdfe24cd8b34fd3b ;;
  *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac
mkdir -p .build/tools
target=".build/tools/atlas-$arch"
curl --fail --location --retry 3 "https://release.ariga.io/atlas/atlas-linux-$arch-v1.4.0" -o "$target.tmp"
if command -v sha256sum >/dev/null; then
  actual=$(sha256sum "$target.tmp" | awk '{print $1}')
else
  actual=$(shasum -a 256 "$target.tmp" | awk '{print $1}')
fi
[[ "$actual" == "$checksum" ]] || { echo 'Atlas checksum mismatch' >&2; exit 1; }
chmod 755 "$target.tmp"
mv "$target.tmp" "$target"
