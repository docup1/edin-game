# Five-Minute Turn Timeout Implementation Plan

> Исторический план. Планировщик и внутренний POST заменены задачей
> `game_timeouts` в Reactive SQL. Текущая конфигурация описана в README.

> **For agentic workers:** Implement this plan task by task in the current session. Keep the existing in-progress SQL changes intact.

**Goal:** Disqualify a player who does not complete their turn within five minutes, skip them in future turns, and let the remaining player win when only one remains.

**Architecture:** PostgreSQL owns the clock and disqualification state. A small Compose scheduler polls due game IDs and calls a private Caddy route every five seconds; Caddy executes the timeout SQL and invalidates the matching game SSE resource. Game actions also check the deadline transactionally so a late action cannot beat the scheduler. Caddy remains the only application server.

**Tech Stack:** PostgreSQL 16, Caddy Reactive SQL, Docker Compose, React/TypeScript.

**Spec:** User-selected behavior in this conversation: five minutes for the entire turn, measured from turn start; timeout excludes the player from the match; the remaining active player wins if only one remains; legacy games do not receive invented historical dates.

## Global Constraints

- Do not modify `init.sql`.
- Do not add Go code or a second Caddy instance; Caddy remains on the existing single public port and same origin.
- Preserve the existing SQL game API and `EXTRA_ACTION` behavior.
- A card play does not restart the five-minute turn clock; completing a turn starts the next player's clock.
- Keep disqualified player rows for move history and profile results, but remove them from turn rotation and active board effects.
- Before starting this work, inspect current working-tree changes and preserve them.

## Review Focus

- A late action arriving after the deadline must not be accepted even if the scheduler has not run yet.
- Concurrent scheduler and player requests must not disqualify a player whose valid turn action won the row lock before the deadline.
- A timeout must discard the player's cards and prevent their stable from deciding a later win.
- A catalogue edit after a win must not reopen the match or erase its result.
- Looking at a legacy winner must not invent an unknown completion date.
- Disqualified players must be skipped when choosing every later turn, including wraparound.
- A completed game or a game with one remaining player must not be disqualified again.

---

### Task 1: Persist turn clocks and disqualification state

**Files:**
- Create: `db/26_game_turn_timeout.sql`
- Create: `backend/api/system/game-timeouts.post.caddy`
- Modify: `docker-compose.yml`
- Modify: `backend/Caddyfile`
- Modify: `API.md`
- Modify: `backend/docs/openapi.yaml`

**Interfaces:**
- Add `turn_started_at` to `game_turn_action_state`; `turn_number` and `id_player` become the authoritative current-turn state.
- Store the disqualification timestamp and reason in `players`.
- Store `created_at`, `started_at`, `finished_at` and the persisted `winner_id` in `games`.
- Add an internal SQL function `api_process_game_timeouts()` returning the number of players disqualified in that pass.

- [x] Extend the existing game-turn state for a five-minute, server-owned deadline; initialize state when a game starts and give already-running legacy turns a fresh five-minute window at migration time without inventing their historical start date.
- [x] Record game timestamps for new games and new starts; leave existing historical timestamps null.
- [x] Add one `game-turn-scheduler` Compose service using the PostgreSQL image; every five seconds it queries due game IDs and calls the private Caddy timeout route with the existing `CADDY_AUTH_SECRET`. Keep the service private and publish no port.
- [x] Add the private Caddy route that calls `api_process_game_timeouts(game_id)` and declares `invalidate game id input.game_id.id`, so every accepted timeout refreshes connected SSE clients.
- [x] Import the `system` route zone into the internal `:8080` Caddy server; do not proxy it through the public `:8443` site.
- [x] Document timeout/deadline fields and timeout error/status behavior in the public API references.
- [x] Verify the migration applies to the current schema without changing `init.sql`; verify the Compose service is a single instance and joins only the existing private database network.

---

### Task 2: Enforce disqualification atomically in game rules

**Files:**
- Modify: `db/26_game_turn_timeout.sql`
- Modify: `db/24_gateway_game.sql` only if an existing function needs a minimal source-level update; preserve unrelated current changes.
- Modify: `db/20_functions_game.sql` only if the game snapshot needs an additional player status field.

**Interfaces:**
- `api_process_game_timeouts()` locks each due game, records the timeout, discards that player's cards, increments the authoritative turn number, and selects the next non-disqualified player without fabricating a normal move record.
- `api_winner(p_game_id)` returns a persisted winner first, then checks the normal seven-unicorn win condition and the sole remaining active player.
- `api_game_event(...)` checks and processes an expired turn before accepting an action.
- `api_get_game_state(...)` includes `turn_deadline_at`, `disqualified`, and the current winner/status in its existing snapshot.

- [x] Update turn selection, snapshot generation, and action validation to use the persisted active-player state while preserving per-player move numbering and `EXTRA_ACTION`.
- [x] Make timeout processing idempotent and safe under concurrent API actions by locking the game row and recording each disqualification once.
- [x] Move all public and private cards of a disqualified player to discard, exclude them from future turns, and persist a terminal result if one player remains.
- [x] Record `finished_at` once after a normal winning action or a timeout that leaves one active player.
- [x] Verify rule paths for a normal turn, an expired current turn, multiple sequential timeouts, an already-finished game, and exactly one remaining active player.

---

### Task 3: Show the turn deadline and disqualification in the game UI

**Files:**
- Modify: `frontend/src/features/live/LiveTable.tsx`
- Modify: `frontend/src/features/game/view.tsx`
- Modify: `frontend/src/core/api/types.ts`
- Modify: `frontend/src/core/styles/globals.css`

**Interfaces:**
- `Snapshot.turn_deadline_at: string | null` is an ISO timestamp from PostgreSQL.
- `RawPlayer.disqualified: boolean` maps to a status on the existing player model.
- The game view shows a countdown for the current turn and a visible disqualified label for eliminated players.

- [x] Compute the countdown locally from the server timestamp, refresh it once per second, and stop it when the game has a winner.
- [x] Render disqualified players as inactive and prevent their seats from looking like current participants.
- [x] Keep winner presentation consistent when the timeout leaves one active player.
- [x] Verify TypeScript and production build; inspect the existing SSE snapshot shape after a timeout transition.
