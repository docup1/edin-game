const worlds = ['rainbow', 'candy', 'space', 'sea', 'forest', 'ice'];

// Mix the shared game ID so consecutive parties don't follow a fixed rotation.
export function gameLandscape(gameId) {
  let seed = gameId ^ Math.floor(gameId / 2 ** 32);
  seed = Math.imul(seed ^ (seed >>> 16), 0x7feb352d);
  seed = Math.imul(seed ^ (seed >>> 15), 0x846ca68b);
  return worlds[((seed ^ (seed >>> 16)) >>> 0) % worlds.length];
}
