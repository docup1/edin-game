(() => {
  const worlds = ['rainbow', 'candy', 'space', 'sea', 'forest', 'ice'];
  let world;
  try {
    world = sessionStorage.getItem('edin-session-world');
    if (!worlds.includes(world)) {
      world = worlds[Math.floor(Math.random() * worlds.length)];
      sessionStorage.setItem('edin-session-world', world);
    }
  } catch {
    world = worlds[Math.floor(Math.random() * worlds.length)];
  }
  document.documentElement.dataset.world = world;
  try {
    const preferences = JSON.parse(localStorage.getItem('edin-game-preferences') || '{}');
    document.documentElement.toggleAttribute('data-world-off', preferences.backgrounds === false);
    document.documentElement.toggleAttribute('data-pref-motion', preferences.motion === true);
    document.documentElement.toggleAttribute('data-pref-dark', preferences.dark === true);
  } catch {
    // Use the default appearance when storage is unavailable.
  }
})();
