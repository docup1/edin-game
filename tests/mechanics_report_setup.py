"""Create isolated games for the illustrated browser mechanics report."""
import json
import os
from pathlib import Path
import urllib.request
import uuid

base = os.environ["MECHANICS_GATEWAY_URL"]
cases = json.loads(Path("tests/fixtures/mechanic_cases.json").read_text())
users = ["report-" + str(uuid.uuid4()) for _ in range(4)]


def request(path, user, body=None):
    req = urllib.request.Request(
        base + path, data=None if body is None else json.dumps(body).encode(),
        headers={"Cookie": "probe_user=" + user, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=20) as response:
        data = response.read()
        return json.loads(data) if data else None


for case in cases:
    game = request("/api/games", users[0], {"max_players": 4, "password": None})["data"]["game_id"]
    for user in users[1:]:
        request(f"/api/games/{game}/join", user, {"password": None})
    request(f"/api/games/{game}/start", users[0], {})
    case["game"] = game

Path(os.environ["MECHANICS_REPORT_FILE"]).write_text(
    json.dumps({"users": users, "cases": cases}, ensure_ascii=False)
)
print(json.dumps([{"game": c["game"], "code": c["code"], "card": c["card"]} for c in cases]))
