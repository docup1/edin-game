"""Play through the game HTTP API using a private test gateway.

The gateway must map X-Auth-Subject to a test identity. Run against an
isolated database, as games created by this script are persisted.
"""
import concurrent.futures
import json
import os
import random
import urllib.error
import urllib.request
import uuid

BASE = os.environ.get("TEST_GATEWAY_URL", "http://127.0.0.1:18080")


def request(path, user, body=None, expected=200):
    req = urllib.request.Request(
        BASE + path,
        data=None if body is None else json.dumps(body).encode(),
        headers={"X-Auth-Subject": user, "Content-Type": "application/json"},
    )
    try:
        response = urllib.request.urlopen(req, timeout=15)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        payload = response.read()
        if response.status != expected:
            raise AssertionError(f"{path}: HTTP {response.status}, expected {expected}: {payload[:300]}")
        return json.loads(payload) if payload else None


def event(game, user, action, turn, card=None, target=None, request_id=None, expected=204, player=None):
    return request(f"/api/games/{game}/event?do={action}", user, {
        "turn": turn, "request_id": request_id or str(uuid.uuid4()),
        "card_id": card, "target_id": target, "player_id": player,
    }, expected)


def play_game(count, seed):
    rng = random.Random(seed)
    users = [f"multiplayer-{uuid.uuid4()}" for _ in range(count)]
    game = request("/api/games", users[0], {"max_players": count, "password": None}, 201)["data"]["game_id"]
    for user in users[1:]:
        request(f"/api/games/{game}/join", user, {"password": None})
    request(f"/api/games/{game}/start", users[0], {})

    def states():
        return [request(f"/api/games/{game}", user)["data"] for user in users]

    initial = states()
    ids = [state["self_player_id"] for state in initial]
    assert len(set(ids)) == count
    # Concurrent retries must apply the same event only once.
    retry_id = str(uuid.uuid4())
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        futures = [pool.submit(event, game, users[0], "end", 1, None, None, retry_id)
                   for _ in range(2)]
        for future in futures:
            future.result()
    event(game, users[0], "play", 1, request_id=retry_id, expected=422)
    event(game, users[0], "end", 1, expected=409)

    stats = {"turns": 0, "plays": 0, "choices": 0, "discards": 0}
    trace = []
    for _ in range(450):
        snapshots = states()
        turn = snapshots[0]["turn"]
        assert all(state["turn"] == turn for state in snapshots)
        assert len({state["current_player_id"] for state in snapshots}) == 1
        stats["turns"] = turn
        for i, state in enumerate(snapshots):
            assert state["self_player_id"] == ids[i]
            for player in state["players"]:
                assert (player["hand"] is not None) == (player["id_player"] == ids[i]), "hand leak"
            choice = state.get("choice")
            if choice and choice["waiting_for"] != ids[i]:
                assert "options" not in choice, "private choice leak"
            if not state["your_turn"]:
                assert not state["available"], "inactive player can play"
        if snapshots[0]["winner_id"] is not None:
            print(f"{count} players: winner {snapshots[0]['winner_id']}, {stats}")
            return
        choice = next((s["choice"] for s in snapshots if s.get("choice") and "options" in s["choice"]), None)
        if choice:
            actor = ids.index(choice["waiting_for"])
            option = rng.choice(choice["options"])
            if choice["kind"] in ("card", "player_card"):
                assert option.get("card") and option["card"]["card_id"] == option["id"]
            trace.append((turn, actor, "choose", choice.get("code"), option["id"]))
            if choice["kind"] == "player":
                event(game, users[actor], "choose", turn, player=option["id"])
            elif choice["kind"] == "player_card":
                event(game, users[actor], "choose", turn, target=option["id"], player=option["owner"])
            else:
                event(game, users[actor], "choose", turn, target=option["id"])
            stats["choices"] += 1
            continue
        actor = ids.index(snapshots[0]["current_player_id"])
        state = snapshots[actor]
        assert state["your_turn"], f"no active player: {trace[-10:]}"
        hand = next(p["hand"] for p in state["players"] if p["id_player"] == ids[actor])
        available = state["available"]
        if available:
            card = rng.choice(available)
            targets = card["targets"]
            target = rng.choice(targets)["id"] if card["needs_target"] and targets else None
            trace.append((turn, actor, "play", card["card_id"], target))
            event(game, users[actor], "play", turn, card["card_id"], target)
            stats["plays"] += 1
        elif len(hand) > 7:
            card = rng.choice(hand)["card_id"]
            trace.append((turn, actor, "discard", card))
            event(game, users[actor], "discard", turn, card)
            stats["discards"] += 1
        else:
            trace.append((turn, actor, "end"))
            event(game, users[actor], "end", turn)
    summary = {
        "state_keys": list(snapshots[0]),
        "deck": snapshots[0].get("deck_count", snapshots[0].get("deck")),
        "discard": len(snapshots[0].get("discard") or []),
        "players": [
            {"id": ids[i], "hand": len(next(p["hand"] for p in s["players"] if p["id_player"] == ids[i])),
             "stable": [c["name"] for p in s["players"] if p["id_player"] == ids[i] for c in p["stable"]]}
            for i, s in enumerate(snapshots)
        ],
    }
    raise AssertionError(f"Game {game} did not finish. State: {summary}. Last events: {trace[-15:]}")


if __name__ == "__main__":
    for player_count in map(int, os.environ.get("MULTIPLAYER_COUNTS", "3,4,5,6").split(",")):
        play_game(player_count, 7200 + player_count)
