"""Create four users and a game through the isolated browser test gateway."""
import json
import os
import urllib.request
import uuid

base = os.environ["MECHANICS_GATEWAY_URL"]
users = ["mech-" + str(uuid.uuid4()) for _ in range(4)]


def request(path, user, body=None):
    req = urllib.request.Request(
        base + path,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Cookie": "probe_user=" + user, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=20) as response:
        payload = response.read()
        return json.loads(payload) if payload else None


game = request("/api/games", users[0], {"max_players": 4, "password": None})["data"]["game_id"]
for user in users[1:]:
    request(f"/api/games/{game}/join", user, {"password": None})
request(f"/api/games/{game}/start", users[0], {})
states = [request(f"/api/games/{game}", user)["data"] for user in users]
active = next(i for i, state in enumerate(states) if state["your_turn"])
fixture = {"game": game, "users": users, "ids": [s["self_player_id"] for s in states], "active": active}
with open(os.environ["MECHANICS_GAME_FILE"], "w", encoding="utf-8") as file:
    json.dump(fixture, file)
print(game, fixture["ids"][active], fixture["ids"][(active + 1) % 4])
