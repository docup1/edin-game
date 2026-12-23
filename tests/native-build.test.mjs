import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (file) => readFile(new URL('../' + file, import.meta.url), 'utf8');
const build = await read('ops/build-native.sh');
const up = await read('ops/compose-up.sh');
const make = await read('Makefile');
const compose = await read('docker-compose.yml');

test('builds are performed on the host for the selected Linux architecture', () => {
  assert.match(make, /^up: init build/m);
  assert.match(build, /GOOS=linux GOARCH="\$arch" CGO_ENABLED=0/);
  assert.match(build, /supportedArchitectures:/);
  assert.match(build, /npm run build/);
  assert.doesNotMatch(build, /docker (?:build|compose build)/);
  assert.doesNotMatch(compose, /^    build:/m);
});

test('startup retains volumes and applies migrations before starting the app', () => {
  assert.ok(up.indexOf('bash ops/apply-migrations.sh') < up.indexOf('--force-recreate'));
  assert.doesNotMatch(up, /down\s+-v|volume rm|rm -v/);
  assert.match(compose, /zitadel_pgdata:\/var\/lib\/postgresql\/data/);
});
