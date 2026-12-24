import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { mechanics, getMechanic } from '../frontend/src/core/mechanics/catalog.mjs';

const schema = readFileSync(new URL('../db/schema.sql', import.meta.url), 'utf8');
const seed = readFileSync(new URL('../db/data/00_mechanics.sql', import.meta.url), 'utf8');
const enumBody = schema.match(/CREATE TYPE (?:public\.)?mechanic_name_enum AS ENUM\s*\(([^)]+)\)/)[1];
const enumCodes = [...enumBody.matchAll(/'([A-Z_]+)'/g)].map((match) => match[1]);
const seedCodes = [...seed.matchAll(/\('([A-Z_]+)'\s*,\s*'(?:active|passive)'\)/g)].map((match) => match[1]);

test('catalog covers the SQL enum and seed exactly', () => {
  assert.equal(mechanics.length, 21);
  const codes = mechanics.map((entry) => entry.code).sort();
  assert.equal(new Set(codes).size, 21);
  assert.deepEqual(codes, enumCodes.sort());
  assert.deepEqual(codes, seedCodes.sort());
});

test('each mechanic has a unique color icon, Russian name, rule and example', () => {
  assert.equal(new Set(mechanics.map(({ icon }) => icon)).size, 21);
  for (const mechanic of mechanics) {
    for (const field of ['code', 'icon', 'name', 'rule', 'example']) {
      assert.ok(mechanic[field]?.trim(), mechanic.code + ': ' + field);
    }
    assert.match(mechanic.name, /[А-Яа-яЁё]/);
    assert.equal(getMechanic(mechanic.code), mechanic);
    assert.match(readFileSync(new URL('../frontend/public/icons/openmoji/' + mechanic.icon + '.svg', import.meta.url), 'utf8'), /<svg/);
  }
  assert.equal(getMechanic('UNKNOWN'), undefined);
});
