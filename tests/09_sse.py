import json
import os
import threading
import urllib.request

base = os.environ.get('TEST_GATEWAY_URL', 'http://127.0.0.1:18080')


def request(path, user, body=None):
    payload = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(base + path, data=payload, headers={
        'X-Auth-Subject': user, 'Content-Type': 'application/json',
    })
    with urllib.request.urlopen(req, timeout=10) as response:
        return json.load(response)


game = request('/api/games', 'sse-host', {'max_players': 2, 'password': None})['data']['game_id']
request(f'/api/games/{game}/join', 'sse-guest', {'password': None})
received = []
ready = threading.Event()


def listen():
    req = urllib.request.Request(base + f'/api/games/{game}/stream', headers={'X-Auth-Subject': 'sse-guest'})
    with urllib.request.urlopen(req, timeout=10) as response:
        while len(received) < 2:
            line = response.readline()
            if line.startswith(b'data: '):
                received.append(json.loads(line[6:])[0]['data'])
                ready.set()


thread = threading.Thread(target=listen, daemon=True)
thread.start()
assert ready.wait(10), 'initial snapshot not received'
assert not received[0]['started']
request(f'/api/games/{game}/start', 'sse-host', {})
thread.join(10)
assert len(received) == 2 and received[1]['started'], 'start did not invalidate the stream'
players = received[1]['players']
self_id = received[1]['self_player_id']
assert next(player for player in players if player['id_player'] == self_id)['hand'] is not None
assert next(player for player in players if player['id_player'] != self_id)['hand'] is None
