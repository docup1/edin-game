import { spawn, spawnSync } from 'node:child_process';
import { chmod, chown, mkdir, readFile, writeFile } from 'node:fs/promises';

const runtime = '/opt/edin/runtime';
const ops = '/opt/edin/ops';
const base = { PATH: process.env.PATH, NODE_ENV: 'production' };
const endpoint = process.env.ZITADEL_ENDPOINT;
const publicOrigin = process.env.OIDC_ISSUER ?? 'https://localhost:8443';
const publicHost = new URL(publicOrigin).host;
const children = new Set();
let stopping = false;

function setup(file, extra = {}) {
  const result = spawnSync(process.execPath, [ops + '/' + file], {
    stdio: 'inherit', env: { ...base, ZITADEL_ENDPOINT: endpoint, OIDC_ISSUER: publicOrigin, ZITADEL_PUBLIC_HOST: publicHost,
    SMTP_HOST: process.env.SMTP_HOST, SMTP_USER: process.env.SMTP_USER,
    SMTP_PASSWORD_B64: process.env.SMTP_PASSWORD_B64, SMTP_TLS: process.env.SMTP_TLS,
    SMTP_FROM: process.env.SMTP_FROM, ...extra },
  });
  if (result.error || result.status !== 0) throw result.error ?? new Error(file + ' failed');
}

function stop(code) {
  if (stopping) return;
  stopping = true;
  process.exitCode = code;
  for (const child of children) child.kill('SIGTERM');
  setTimeout(() => {
    for (const child of children) child.kill('SIGKILL');
  }, 8000).unref();
}

function start(name, command, args, options) {
  const child = spawn(command, args, { stdio: 'inherit', ...options });
  children.add(child);
  child.on('error', (error) => { console.error(name, error); stop(1); });
  child.on('exit', (code, signal) => {
    children.delete(child);
    if (!stopping) {
      console.error(name + ' stopped unexpectedly', code ?? signal);
      stop(1);
    }
  });
  return child;
}

for (const signal of ['SIGTERM', 'SIGINT']) process.on(signal, () => stop(0));

try {
  // The combined runtime needs the bootstrap token only during provisioning.
  for (const dir of ['/bootstrap', '/credentials', '/reader-credentials', '/writer-credentials', '/signup']) {
    await chmod(dir, 0o700);
  }
  setup('setup-zitadel.mjs');
  setup('prepare-zitadel-jwks.mjs');
  setup('setup-profile-reader.mjs', { PROFILE_CREDENTIALS_DIR: '/reader-credentials' });
  setup('setup-profile-writer.mjs', {
    PROFILE_CREDENTIALS_DIR: '/writer-credentials', PROFILE_SIGNUP_DIR: '/signup',
  });

  // Give the unprivileged login process access to its own signup key only.
  const authDir = '/run/edin/auth';
  await mkdir('/run/edin', { recursive: true, mode: 0o755 });
  await chmod('/run/edin', 0o755);
  await mkdir(authDir, { recursive: true, mode: 0o700 });
  await chown(authDir, 1001, 1001);
  const signupFile = authDir + '/signup-key';
  await writeFile(signupFile, await readFile('/signup/key'), { mode: 0o600 });
  await chown(signupFile, 1001, 1001);
  const loginToken = (await readFile('/bootstrap/login-client.pat', 'utf8')).trim();
  const clientId = (await readFile('/credentials/client-id', 'utf8')).trim();
  const clientSecret = (await readFile('/credentials/client-secret', 'utf8')).trim();
  if (!loginToken || !clientId || !clientSecret) throw new Error('Missing login credentials');

  start('auth-ui', process.execPath, [runtime + '/auth/build/server/index.js'], {
    cwd: runtime + '/auth', uid: 1001, gid: 1001,
    env: {
      ...base, HOME: '/tmp', PORT: '3000', AUTH_PROVIDER: 'zitadel',
      ZITADEL_API_URL: endpoint,
      ZITADEL_CUSTOM_REQUEST_HEADERS: `Host:${publicHost},x-zitadel-public-host:${publicHost},x-zitadel-public-proto:https`,
      ZITADEL_SERVICE_USER_TOKEN: loginToken,
      PUBLIC_ORIGIN: publicOrigin, SESSION_SECRET: process.env.AUTH_UI_SESSION_SECRET,
      PROFILE_WRITER_URL: 'http://127.0.0.1:3002', PROFILE_SIGNUP_KEY_FILE: signupFile,
      AUTH_EMAIL_DELIVERY_ENABLED: 'true', AUTH_EMAIL_VERIFICATION_REQUIRED: 'true',
      POST_LOGOUT_ALLOWLIST: publicOrigin, DEFAULT_APP_URL: publicOrigin + '/',
    },
  });
  const profileEnv = {
    ...base, ZITADEL_ENDPOINT: endpoint, OIDC_ISSUER: process.env.OIDC_ISSUER,
    GAME_MEMBERS_URL: 'http://127.0.0.1:8080',
  };
  start('profile-reader', process.execPath, ['/opt/edin/profiles/service.mjs'], {
    env: { ...profileEnv, PORT: '3001', PROFILE_CREDENTIALS_DIR: '/reader-credentials' },
  });
  start('profile-writer', process.execPath, ['/opt/edin/profiles/writer.mjs'], {
    env: { ...profileEnv, PORT: '3002', PROFILE_CREDENTIALS_DIR: '/writer-credentials',
      PROFILE_SIGNUP_DIR: '/signup', PROFILE_AVATAR_DIR: '/avatars' },
  });

  for (const url of ['http://127.0.0.1:3000/id/login', 'http://127.0.0.1:3001/health']) {
    let ready = false;
    for (let attempt = 0; attempt < 60 && !stopping; attempt++) {
      try { ready = (await fetch(url, { signal: AbortSignal.timeout(2000) })).ok; } catch {}
      if (ready) break;
      await new Promise((resolve) => setTimeout(resolve, 1000));
    }
    if (!ready) throw new Error('Service did not become ready: ' + url);
  }
  if (!stopping) start('caddy', runtime + '/caddy', ['run', '--config', '/etc/caddy/Caddyfile'], {
    env: { ...process.env, OIDC_CLIENT_ID: clientId, OIDC_CLIENT_SECRET: clientSecret },
  });
} catch (error) {
  console.error(error);
  stop(1);
}
