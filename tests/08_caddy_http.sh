#!/bin/sh
set -eu
base_url=${TEST_GATEWAY_URL:-http://127.0.0.1:18080}
result=$(curl -fsS -H 'X-Auth-Subject: http-test-host' -H 'Content-Type: application/json' \
  -d '{"max_players":2,"password":"test-password"}' "$base_url/api/games")
printf '%s' "$result" | python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["data"]["game_id"] > 0 and v["data"]["is_host"] is True'
game_id=$(printf '%s' "$result" | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["game_id"])')
status=$(curl -sS -o /dev/null -w '%{http_code}' -H 'X-Auth-Subject: http-test-guest' -H 'Content-Type: application/json' \
  -d '{"password":"wrong"}' "$base_url/api/games/$game_id/join")
test "$status" = 403
curl -fsS -H 'X-Auth-Subject: http-test-guest' -H 'Content-Type: application/json' \
  -d '{"password":"test-password"}' "$base_url/api/games/$game_id/join" |
  python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["data"]["player_id"] > 0 and v["data"]["is_host"] is False'
curl -fsS -H 'X-Auth-Subject: http-test-host' -X POST "$base_url/api/games/$game_id/start" |
  python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["data"]["game_id"] > 0'
curl -fsS -H 'X-Auth-Subject: http-test-host' "$base_url/api/games/$game_id" |
  python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["data"]["your_turn"] and v["data"]["turn"] == 1'
status=$(curl -sS -o /dev/null -w '%{http_code}' -H 'X-Auth-Subject: stranger' "$base_url/api/games/$game_id")
test "$status" = 403
curl -fsS -H 'X-Auth-Subject: http-test-host' -H 'Content-Type: application/json' \
  -d '{"turn":1,"request_id":"first"}' "$base_url/api/games/$game_id/event?do=end" >/dev/null
curl -fsS -H 'X-Auth-Subject: http-test-guest' "$base_url/api/games/$game_id" |
  python3 -c 'import json,sys; v=json.load(sys.stdin); assert v["data"]["your_turn"] and v["data"]["turn"] == 2'
curl -fsS -H 'X-Auth-Subject: http-test-host' "$base_url/api/games" |
  python3 -c 'import json,sys; v=json.load(sys.stdin); assert len(v["items"]) >= 1'
