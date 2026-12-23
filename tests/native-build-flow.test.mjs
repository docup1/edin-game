import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmod, copyFile, mkdir, mkdtemp, readFile, readlink, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';

test('native build publishes complete releases and retains the previous one on failure', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'edin-native-test-'));
  const put = async (name, data, executable = false) => {
    const file = path.join(root, name);
    await mkdir(path.dirname(file), { recursive: true });
    await writeFile(file, data);
    if (executable) await chmod(file, 0o755);
  };
  try {
    await mkdir(path.join(root, 'ops'));
    await copyFile(new URL('../ops/build-native.sh', import.meta.url), path.join(root, 'ops/build-native.sh'));
    await put('frontend/package.json', '{}');
    await put('frontend/package-lock.json', '{}');
    await put('auth-ui/package.json', '{}');
    await put('auth-ui/pnpm-lock.yaml', '{}');
    await put('auth-ui/pnpm-workspace.yaml', '{}');
    await put('auth-ui/app.ts', 'version one');
    await put('bin/node', '#!/bin/sh\n[ "$1" != "--version" ] || echo v24.0.0\n', true);
    await put('bin/go', `#!/bin/sh
if [ "$1" = version ] && [ "$2" = -m ]; then
  echo 'GOOS=linux GOARCH=arm64 github.com/docup1/caddy-reactive-sql github.com/greenpau/caddy-security'
else
  echo 'go version go1.26 darwin/arm64'
fi
`, true);
    await put('bin/xcaddy', `#!/bin/sh
while [ "$#" -gt 0 ]; do
  if [ "$1" = --output ]; then shift; echo caddy > "$1"; chmod +x "$1"; exit 0; fi
  shift
done
exit 1
`, true);
    await put('bin/npm', `#!/bin/sh
if [ "$1" = ci ]; then mkdir -p node_modules/.bin; touch node_modules/.bin/vite; chmod +x node_modules/.bin/vite; fi
if [ "$1" = run ]; then mkdir -p dist; echo frontend > dist/index.html; fi
`, true);
    await put('bin/npx', `#!/bin/sh
case "$*" in
  *"install --prod"*) mkdir -p node_modules; echo runtime > node_modules/marker ;;
  *"install "*) mkdir -p node_modules/.bin; touch node_modules/.bin/react-router; chmod +x node_modules/.bin/react-router ;;
  *"build") [ "\${FAIL_AUTH:-0}" != 1 ] || exit 9
    mkdir -p build/server; echo auth > build/server/index.js ;;
esac
`, true);
    const run = (extra = {}) => spawnSync('bash', ['ops/build-native.sh'], {
      cwd: root, encoding: 'utf8',
      env: { ...process.env, PATH: path.join(root, 'bin') + ':' + process.env.PATH, TARGETARCH: 'arm64', ...extra },
    });
    let result = run();
    assert.equal(result.status, 0, result.stderr + result.stdout);
    const current = path.join(root, '.build/linux-arm64/current');
    const first = await readlink(current);
    assert.equal(await readFile(path.join(current, 'frontend/index.html'), 'utf8'), 'frontend\n');
    assert.equal(await readFile(path.join(current, 'auth/node_modules/marker'), 'utf8'), 'runtime\n');
    result = run();
    assert.match(result.stdout, /Using cached native build/);
    await put('auth-ui/app.ts', 'version two');
    result = run({ FAIL_AUTH: '1' });
    assert.notEqual(result.status, 0);
    assert.equal(await readlink(current), first);
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
