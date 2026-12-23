import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

test('production environment uses CI secrets and preserves database credentials', async () => {
  const dir = await mkdtemp(path.join(tmpdir(), 'edin-deploy-'));
  const envFile = path.join(dir, '.env');
  const generated = spawnSync('python3', ['ops/generate-app-credentials.py'], { encoding: 'utf8' });
  assert.equal(generated.status, 0);
  const app = JSON.parse(generated.stdout);
  const run = (credentials, password) => spawnSync('python3', ['ops/init-production-env.py', envFile], {
    encoding: 'utf8',
    env: { ...process.env, APP_CREDENTIALS: JSON.stringify(credentials),
      SMTP_CREDENTIALS: JSON.stringify({ user: 'test@example.com', password }) },
  });
  try {
    let result = run(app, 'test-password');
    assert.equal(result.status, 0, result.stderr);
    assert.doesNotMatch(result.stdout, /test-password/);
    assert.equal((await stat(envFile)).mode & 0o777, 0o600);
    const original = await readFile(envFile, 'utf8');
    assert.match(original, /SMTP_USER=test@example.com/);
    result = run(app, 'test-password');
    assert.match(result.stdout, /Keeping existing/);
    result = run({ ...app, POSTGRES_PASSWORD: 'different' }, 'test-password');
    assert.notEqual(result.status, 0);
    assert.equal(await readFile(envFile, 'utf8'), original);
    result = run(app, 'rotated-password');
    assert.equal(result.status, 0, result.stderr);
    assert.notEqual(await readFile(envFile, 'utf8'), original);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('SSH credentials are loaded from a single JSON secret', async () => {
  const dir = await mkdtemp(path.join(tmpdir(), 'edin-ssh-'));
  try {
    const envFile = path.join(dir, 'github-env');
    const result = spawnSync('python3', ['ops/configure-ci-ssh.py'], {
      encoding: 'utf8',
      env: { ...process.env, HOME: dir, GITHUB_ENV: envFile, SSH_CREDENTIALS: JSON.stringify({
        host: 'server.example.com', user: 'deploy',
        private_key: '-----BEGIN OPENSSH PRIVATE KEY-----\ntest\n-----END OPENSSH PRIVATE KEY-----',
        known_hosts: 'server.example.com ssh-ed25519 test',
      }) },
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal((await stat(path.join(dir, '.ssh/edin_deploy'))).mode & 0o777, 0o600);
    assert.match(await readFile(envFile, 'utf8'), /SSH_HOST=server.example.com/);
    assert.equal(result.stdout, '');
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
