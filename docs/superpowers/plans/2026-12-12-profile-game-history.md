# Profile Game History Implementation Plan

> **For agentic workers:** Implement this plan after the game-turn-timeout data contract is agreed. Keep the existing in-progress SQL changes intact.

**Goal:** Show the signed-in player's waiting/active matches and completed match history on the existing profile page.

**Architecture:** A same-origin authenticated Caddy endpoint reads the user's memberships and game results from a PostgreSQL function. The profile page loads that response and renders separate active and completed sections using the existing profile styling. Match timestamps come from additive metadata; legacy rows without trustworthy timestamps remain undated.

**Tech Stack:** PostgreSQL 16, Caddy Reactive SQL, React/TypeScript.

**Spec:** User selected active games plus completed games, including waiting rooms; show no date for legacy games and exact dates for newly recorded games.

## Global Constraints

- Do not modify `init.sql`.
- Do not add Go code, another Caddy instance, or a new public port.
- Use the authenticated identity supplied by Caddy; never accept a user ID from the browser.
- Preserve same-origin URLs and the profile's existing back-to-game behavior.
- Keep the API reference in `API.md` and `backend/docs/openapi.yaml` aligned with the endpoint.

## Review Focus

- A user must see only matches connected to their authenticated identity.
- Waiting rooms count as active; canceled rooms and pre-start departures with deleted membership do not appear as played matches.
- Completed results distinguish the current user winning, losing, or being disqualified.
- A disqualified player sees that match as finished for them even while remaining players may still be playing.
- Legacy matches with unknown timestamps display no date rather than a fabricated one.
- A disqualification date remains separate from the overall match completion date; an unknown completion date is not replaced with the start date.

---

### Task 1: Add an authenticated profile-games endpoint

**Files:**
- Create: `db/27_profile_games.sql`
- Create: `backend/api/profile/games.get.caddy`
- Modify: `backend/Caddyfile`
- Modify: `docker-compose.yml`
- Modify: `API.md`
- Modify: `backend/docs/openapi.yaml`

**Interfaces:**
- Add `fn_get_profile_games(p_user_id uuid) RETURNS jsonb` with `{ "active": [...], "completed": [...] }`.
- Active rows include game ID, status, seat counts, and nullable recorded timestamps.
- Completed rows include game ID, result (`win`, `loss`, or `disqualified`), the personal `disqualified_at` when applicable, and nullable match `finished_at`.
- Expose `GET /api/profile/games` through a single Caddy endpoint file using trusted `issuer` and `subject` bindings.

- [x] Build the SQL response from `players`, `games`, winner state, game timestamp metadata, and disqualification state.
- [x] Add the `profile_games` Reactive SQL model and a same-origin, authenticated Caddy route.
- [x] Append the migration to the existing `db-update` sequence after its dependencies.
- [x] Document response examples and authentication in both API references.
- [x] Verify the endpoint returns active waiting/in-progress matches and completed results for one user without leaking other users' matches.

---

### Task 2: Render active and completed sections on the profile

**Files:**
- Modify: `frontend/src/app/Account.tsx`
- Create: `frontend/src/app/ProfileGames.tsx`
- Modify: `frontend/src/core/styles/globals.css`

**Interfaces:**
- `ProfileGames` fetches `GET /api/profile/games` with the existing `apiClient` and credentials.
- Loading, empty, and API error states are visible and do not hide the identity/profile controls.
- Active and completed lists use the response contract from Task 1.

- [x] Add the two sections below the existing account panel, with links to active matches and result/status labels for history.
- [x] Display known timestamps and omit unknown legacy dates.
- [x] Keep identity loading, logout, and `returnTo` navigation behavior unchanged.
- [x] Verify TypeScript and production build; inspect the profile layout at narrow and wide viewport widths.
