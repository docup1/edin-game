// Read-only check of the game service and its database through the internal gateway.
const response = await fetch('http://127.0.0.1:8080/api/games?has_slot=0', {
  headers: { 'X-Auth-Subject': 'edin-readiness-probe' },
  signal: AbortSignal.timeout(10000),
});
if (!response.ok) throw new Error(`Game API returned HTTP ${response.status}`);
const result = await response.json();
if (!Array.isArray(result.items)) throw new Error('Game API returned an invalid game list');
console.log('Game API and database read passed');
