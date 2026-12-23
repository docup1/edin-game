#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
arch=${TARGETARCH:-$(uname -m)}
case "$arch" in
  aarch64|arm64) arch=arm64 ;;
  x86_64|amd64) arch=amd64 ;;
  *) echo "Unsupported Linux target: $arch" >&2; exit 1 ;;
esac
export TARGETARCH="$arch"

# React Router and its build tools require a recent Node release.
if ! node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||a===22&&b>=12?0:1)' 2>/dev/null; then
  if [[ -s "${NVM_DIR:-$HOME/.nvm}/nvm.sh" ]]; then
    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    # shellcheck disable=SC1091
    source "$NVM_DIR/nvm.sh" --no-use
    nvm use 24 >/dev/null
  fi
fi
node -e 'const [a,b]=process.versions.node.split(".").map(Number);if(a<22||a===22&&b<12){console.error("Node >=22.12 is required (Node 24 recommended)");process.exit(1)}'
for tool in npm go; do
  command -v "$tool" >/dev/null || { echo "Missing host tool: $tool" >&2; exit 1; }
done
xcaddy=$(command -v xcaddy || true)
if [[ -z "$xcaddy" && -x "$HOME/go/bin/xcaddy" ]]; then xcaddy="$HOME/go/bin/xcaddy"; fi
[[ -n "$xcaddy" ]] || { echo 'Install xcaddy on the host: go install github.com/caddyserver/xcaddy/cmd/xcaddy@v0.4.7' >&2; exit 1; }

base=".build/linux-$arch"
mkdir -p "$base/releases" .build/cache
# Serialize builds for this target and publish cache files atomically.
lock="$base/.build-lock"
work=""
while ! mkdir "$lock" 2>/dev/null; do
  if [[ -f "$lock/pid" ]]; then
    owner=$(cat "$lock/pid")
    if ! kill -0 "$owner" 2>/dev/null; then
      rm -f "$lock/pid"
      rmdir "$lock" 2>/dev/null || true
      continue
    fi
  fi
  sleep 2
done
echo "$$" > "$lock/pid"
cleanup_build() {
  if [[ -n "$work" ]]; then rm -rf "$work"; fi
  rm -f "$lock/pid"
  rmdir "$lock" 2>/dev/null || true
}
trap cleanup_build EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
valid_caddy() {
  local info
  [[ -x "$1" ]] || return 1
  info=$(go version -m "$1" 2>/dev/null) || return 1
  [[ "$info" == *"GOOS=linux"* && "$info" == *"GOARCH=$arch"* &&
     "$info" == *"github.com/docup1/caddy-reactive-sql"* &&
     "$info" == *"github.com/greenpau/caddy-security"* ]]
}
# Include source files, lockfiles, build settings and tool versions in the cache key.
source_fingerprint() {
  python3 - "$arch" "$(node --version)" "$(go version)" <<'PY'
import hashlib, os, sys
h = hashlib.sha256()
for arg in sys.argv[1:]: h.update(arg.encode() + b'\0')
skip = {'node_modules', 'build', 'dist', '.git', '.react-router', '.cache', 'test-results', 'playwright-report'}
for root in ('frontend', 'auth-ui'):
    for path, dirs, files in os.walk(root):
        dirs[:] = sorted(d for d in dirs if d not in skip)
        for name in sorted(files):
            if name in {'.DS_Store', '.env'}: continue
            file = os.path.join(path, name)
            h.update(file.encode() + b'\0')
            with open(file, 'rb') as f:
                for chunk in iter(lambda: f.read(1024 * 1024), b''): h.update(chunk)
with open('ops/build-native.sh', 'rb') as f: h.update(f.read())
print(h.hexdigest())
PY
}
fingerprint=$(source_fingerprint)
release="$base/releases/$fingerprint"
if [[ ! -f "$release/.complete" ]]; then
  work=$(mktemp -d "$base/releases/.tmp.XXXXXXXX")
  chmod 755 "$work"
  caddy=".build/cache/caddy-2.11.9-$arch-f62a6adb-v1.8.1"
  if ! valid_caddy "$caddy"; then
    echo "Building Caddy for linux/$arch on the host"
    GOMAXPROCS=2 GOFLAGS=-p=2 GOOS=linux GOARCH="$arch" CGO_ENABLED=0 "$xcaddy" build v2.11.9 \
      --with github.com/docup1/caddy-reactive-sql/caddy@f62a6adb4105bf2e1e84112130c0bbaea8128dee \
      --with github.com/greenpau/caddy-security@v1.8.1 --output "$PWD/$work/caddy"
    chmod 755 "$work/caddy"
    valid_caddy "$work/caddy" || { echo 'Caddy build is invalid' >&2; exit 1; }
    cp "$work/caddy" "$caddy.tmp.$$"
    mv -f "$caddy.tmp.$$" "$caddy"
  else
    cp "$caddy" "$work/caddy"
  fi
  echo 'Building frontend on the host'
  lock_hash() {
    python3 - "$@" <<'PY'
import hashlib, sys
h = hashlib.sha256()
for path in sys.argv[1:]:
    with open(path, 'rb') as f: h.update(f.read())
print(h.hexdigest())
PY
  }
  frontend_lock=$(lock_hash frontend/package.json frontend/package-lock.json)
  if [[ ! -x frontend/node_modules/.bin/vite || "$(cat frontend/node_modules/.edin-lock 2>/dev/null || true)" != "$frontend_lock" ]]; then
    (cd frontend && npm ci --no-audit --no-fund)
    echo "$frontend_lock" > frontend/node_modules/.edin-lock
  fi
  (cd frontend && npm run build)
  cp -R frontend/dist "$work/frontend"

  echo 'Building Auth UI on the host'
  pnpm_host() { npx --yes pnpm@12.23.0 "$@"; }
  auth_lock=$(lock_hash auth-ui/package.json auth-ui/pnpm-lock.yaml auth-ui/pnpm-workspace.yaml)
  if [[ ! -x auth-ui/node_modules/.bin/react-router || "$(cat auth-ui/node_modules/.edin-lock 2>/dev/null || true)" != "$auth_lock" ]]; then
    (cd auth-ui && pnpm_host install --frozen-lockfile --trust-lockfile --ignore-scripts)
    echo "$auth_lock" > auth-ui/node_modules/.edin-lock
  fi
  (cd auth-ui && pnpm_host build)
  mkdir -p "$work/auth"
  cp auth-ui/package.json auth-ui/pnpm-lock.yaml auth-ui/pnpm-workspace.yaml "$work/auth/"
  # Install runtime packages on the host for the Linux/musl container target.
  cat >> "$work/auth/pnpm-workspace.yaml" <<ARCH
supportedArchitectures:
  os: [linux]
  cpu: [$arch]
  libc: [musl]
ARCH
  (cd "$work/auth" && pnpm_host install --prod --frozen-lockfile --trust-lockfile --ignore-scripts)
  cp -R auth-ui/build "$work/auth/build"
  if [[ "$(source_fingerprint)" != "$fingerprint" ]]; then
    echo 'Sources changed during the build. Run make again.' >&2
    exit 1
  fi
  touch "$work/.complete"
  mv "$work" "$release"
  work=""
else
  echo "Using cached native build for linux/$arch"
fi
# Atomically select the completed release. Running containers retain their old mount.
python3 - "$base" "$fingerprint" <<'PY'
import os, sys
base, fingerprint = sys.argv[1:]
temp = os.path.join(base, '.current-next')
try: os.unlink(temp)
except FileNotFoundError: pass
os.symlink('releases/' + fingerprint, temp)
os.replace(temp, os.path.join(base, 'current'))
PY
echo "Ready: $base/current"
