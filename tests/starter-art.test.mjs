import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { createHash } from 'node:crypto';

const manifest = JSON.parse(readFileSync(new URL('../frontend/artwork/starter-scenes.json', import.meta.url)));
const directory = new URL('../frontend/public/art/cards/', import.meta.url);

test('every non-unicorn starter card has a distinct WebP illustration and scene', () => {
  assert.deepEqual(manifest.cards.map(({ id }) => id), Array.from({ length: 60 }, (_, i) => i + 41));
  assert.equal(new Set(manifest.cards.map(({ scene }) => scene)).size, 60);
  assert.equal(readdirSync(directory).filter((name) => name.endsWith('.webp')).length, 60);
  const hashes = manifest.cards.map(({ id, name, scene }) => {
    assert.ok(name && scene);
    const data = readFileSync(new URL(id + '.webp', directory));
    assert.equal(data.toString('ascii', 0, 4), 'RIFF');
    assert.equal(data.toString('ascii', 8, 12), 'WEBP');
    return createHash('sha256').update(data).digest('hex');
  });
  assert.equal(new Set(hashes).size, 60);
});
