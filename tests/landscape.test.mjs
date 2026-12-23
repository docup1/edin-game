import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { gameLandscape } from "../frontend/src/features/game/landscape.mjs";

test("players and reloads get the same landscape independent of other games", () => {
  const games = [1, 25, 100, 4294967309];
  const choices = games.map(gameLandscape);
  assert.deepEqual(games.toReversed().map(gameLandscape).reverse(), choices);
});

test("each of the six landscapes is reachable and shipped as WebP", () => {
  const worlds = new Set(Array.from({ length: 256 }, (_, i) => gameLandscape(i + 1)));
  assert.deepEqual(worlds, new Set(["rainbow", "candy", "space", "sea", "forest", "ice"]));
  for (const world of worlds) {
    const file = new URL("../frontend/public/landscapes/" + world + ".webp", import.meta.url);
    assert.equal(readFileSync(file).toString("ascii", 8, 12), "WEBP");
  }
});
