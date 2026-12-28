"""Medium's Discord bot, connected all the time: slash commands, answers, levels, moderation and the server's changelog.

    python3 -I ci/discord/bot.py

Runs on the developer's Mac (~/Library/LaunchAgents/app.medium.discord.plist) from a copy in Application Support. Speaks Discord's
gateway with Python's own library. It learns that somebody wrote, then answer.py looks what it was; nothing people write is kept.
"""
import base64, hashlib, json, os, pathlib, random, select, socket, ssl, struct, sys, time, urllib.request
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import answer as A, moderate as M
from card import card
G = A.GUILD
MEMBER = {'type': 6, 'name': 'person', 'description': 'Who', 'required': True}
WHY = {'type': 3, 'name': 'reason', 'description': 'Why', 'max_length': 300}
NUMBER = {'type': 4, 'name': 'number', 'description': 'Which one. Without it: the last', 'min_value': 1}
def cmd(name, text, *options, team=True): return {'name': name, 'type': 1, 'description': text, 'options': list(options), **({'default_member_permissions': str(1 << 40)} if team else {})}
COMMANDS = [
    cmd('ask', 'Ask me a question about Medium', {'type': 3, 'name': 'question', 'description': 'For example: is it free?', 'required': True, 'max_length': 300}, team=False),
    cmd('level', 'Your level, or somebody else’s', {**MEMBER, 'required': False}, team=False), cmd('top', 'Who is most active here', team=False), cmd('help', 'What I can do', team=False),
    cmd('report', 'Tell the team about somebody, nobody else sees it', MEMBER, {**WHY, 'description': 'What happened', 'required': True}, team=False),
    cmd('info', 'Everything about a person', MEMBER),
    cmd('warn', 'Warn somebody', MEMBER, WHY), cmd('warnings', 'Somebody’s warnings', MEMBER), cmd('delwarn', 'Delete one warning', MEMBER, NUMBER), cmd('clearwarns', 'Delete all warnings of a person', MEMBER),
    cmd('note', 'Note something, only the team sees it', MEMBER, {**WHY, 'name': 'text', 'description': 'The note', 'required': True}), cmd('notes', 'The team’s notes on a person', MEMBER), cmd('delnote', 'Delete one note', MEMBER, NUMBER),
    cmd('timeout', 'They can’t write for a while', MEMBER, {'type': 3, 'name': 'time', 'description': '10m, 2h or 3d', 'required': True, 'max_length': 8}, WHY), cmd('deltimeout', 'Remove a timeout', MEMBER),
    cmd('kick', 'Remove somebody, they can come back', MEMBER, WHY), cmd('ban', 'Remove somebody for good', MEMBER, WHY, {'type': 4, 'name': 'clean', 'description': 'Delete their messages too', 'choices': [{'name': 'of the last hour', 'value': 3600}, {'name': 'of the last day', 'value': 86400}, {'name': 'of the last 7 days', 'value': 604800}]}),
    cmd('delban', 'Take a ban back', {'type': 3, 'name': 'id', 'description': 'The person’s ID, see /bans', 'required': True, 'min_length': 17, 'max_length': 21}), cmd('bans', 'Who is banned'),
    cmd('nick', 'Give somebody a nickname', MEMBER, {'type': 3, 'name': 'name', 'description': 'Leave it out to take the nickname away', 'max_length': 32}), cmd('role', 'Give a role, or take it if they have it', MEMBER, {'type': 8, 'name': 'role', 'description': 'Which one', 'required': True}),
    cmd('say', 'I write something here for you', {'type': 3, 'name': 'text', 'description': 'What', 'required': True, 'max_length': 1900}), cmd('raid', 'Pause all invitations', {'type': 4, 'name': 'hours', 'description': '0 ends it', 'required': True, 'min_value': 0, 'max_value': 24}),
    cmd('clear', 'Delete the last messages in this channel', {'type': 4, 'name': 'number', 'description': 'How many', 'required': True, 'min_value': 1, 'max_value': 100}, {**MEMBER, 'required': False, 'description': 'Only this person’s among them'}),
    cmd('slow', 'Seconds between two messages of a person here', {'type': 4, 'name': 'seconds', 'description': '0 ends it', 'required': True, 'min_value': 0, 'max_value': 21600}),
    cmd('lock', 'Only the team can write here'), cmd('unlock', 'Everybody can write here again'), cmd('mod', 'What the team can do with me')]
HELP = '**What I can do**\n`/ask` answers questions about Medium\n`/level` and `/top`: one point for each minute you write in\n`/report` tells the team about somebody, nobody else sees it\nYou can also just mention me with a question.'

class Socket:
    """As much of a web socket as Discord's gateway needs."""
    def __init__(self, host, path):
        self.s = ssl.create_default_context().wrap_socket(socket.create_connection((host, 443), 20), server_hostname=host); self.s.settimeout(30); self.rest = b''
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(f'GET {path} HTTP/1.1\r\nHost: {host}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n'.encode())
        while b'\r\n\r\n' not in self.rest: self.more()
        head, self.rest = self.rest.split(b'\r\n\r\n', 1)
        want = base64.b64encode(hashlib.sha1((key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest())
        if b' 101 ' not in head.split(b'\r\n')[0] or want not in head: raise OSError('no web socket')
    def more(self):
        b = self.s.recv(65536)
        if not b: raise OSError('closed')
        self.rest += b
    def take(self, n):
        while len(self.rest) < n: self.more()
        b, self.rest = self.rest[:n], self.rest[n:]; return b
    def frame(self, op, data):
        n, mask = len(data), os.urandom(4); size = bytes([128 | n]) if n < 126 else b'\xfe' + struct.pack('>H', n) if n < 65536 else b'\xff' + struct.pack('>Q', n)
        self.s.sendall(bytes([128 | op]) + size + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))
    def send(self, op, d): self.frame(1, json.dumps({'op': op, 'd': d}).encode())
    def waits(self, seconds): return bool(self.rest or self.s.pending() or select.select([self.s], [], [], max(seconds, 0))[0])
    def read(self):
        """The next message, or None for a sign of life."""
        whole = b''
        while True:
            a, b = self.take(2); n = b & 127; n = struct.unpack('>H', self.take(2))[0] if n == 126 else struct.unpack('>Q', self.take(8))[0] if n == 127 else n
            if n > 16 << 20: raise OSError('too large')
            data = self.take(n); op = a & 15
            if op == 8: raise OSError(f"closed {struct.unpack('>H', data[:2])[0] if len(data) > 1 else ''}")
            if op == 9: self.frame(10, data)
            if op > 7:
                if not whole: return None
                continue
            whole += data
            if a & 128: return json.loads(whole)

def load(): return json.loads((A.HOME / 'state.json').read_text()) if (A.HOME / 'state.json').exists() else {}
def save(state): p = A.HOME / 'state.new'; p.write_text(json.dumps(state)); os.replace(p, A.HOME / 'state.json')

def reply(i, app, text=None, open_=False, first=True):
    """Answers a slash command: first that it is being done, then what came out. Its address is a secret and never printed."""
    path, method = (f"interactions/{i['id']}/{i['token']}/callback", 'POST') if first else (f"webhooks/{app}/{i['token']}/messages/@original", 'PATCH')
    body = {'type': 5, 'data': {'flags': 0 if open_ else 64}} if first else card({'content': text, 'allowed_mentions': {'parse': []}})
    q = urllib.request.Request('https://discord.com/api/v10/' + path, method=method, data=json.dumps(body).encode(), headers={'Content-Type': 'application/json', 'User-Agent': 'DiscordBot (https://discord.com, 1.0)'})
    try: urllib.request.urlopen(q, timeout=20).close(); return True
    except OSError as e: print('a slash command got no answer', getattr(e, 'code', '')); return False

reported = {}
def command(call, i, app, me):
    if i.get('guild_id') != G or i.get('type') != 2 or 'member' not in i: return
    name, o, user = i['data']['name'], {x['name']: x['value'] for x in i['data'].get('options', [])}, i['member']['user']
    if not reply(i, app, open_=name in ('ask', 'top')): return
    state = load(); points = state.get('points', {}); ids = {c['name']: c['id'] for c in call('GET', f'/guilds/{G}/channels') or []}
    if name == 'help': text = HELP
    elif name == 'ask': e = A.pick(o['question']); text = A.links(e['a'] if e else A.UNKNOWN, ids)
    elif name == 'top': text = A.top_text(points) if points else 'Nobody has written yet.'
    elif name == 'level': who = o.get('person', user['id']); text = A.level_text(points.get(who, 0)) if who == user['id'] else f'<@{who}> is at level **{A.level(points.get(who, 0))}**.'
    elif name == 'report':
        if time.time() - reported.get(user['id'], 0) < 60: text = 'One report a minute, please.'
        else:
            who = o['person']; role = next((x['id'] for x in call('GET', f'/guilds/{G}/roles') or [] if x['name'] == 'Moderator'), '0')
            sent = 'moderators' in ids and call('POST', f"/channels/{ids['moderators']}/messages", {'content': f"<@&{role}> **Report** by <@{user['id']}> about <@{who}> in <#{i['channel_id']}>\n{o['reason'][:300]}", 'flags': 4, 'allowed_mentions': {'roles': [role]}}) is not None
            text = 'Thank you, the team has it. Nobody else sees that you wrote.' if sent else 'That didn’t work. Please write to somebody from the team.'
            if sent: reported[user['id']] = time.time()
    elif name not in M.WORDS or name == 'delban' and not o['id'].isdigit(): text = 'I don’t know that.'
    else:
        who = o.get('person') or o.get('id'); rest = ' '.join(str(o[k]) for k in ('number', 'seconds', 'hours', 'time', 'reason', 'text', 'name', 'role') if k in o)
        room = call('GET', f"/channels/{i['channel_id']}")
        if not room: return reply(i, app, 'I can’t see this channel.', first=False)
        room.setdefault('permission_overwrites', [])
        text = M.run(call, G, {'id': i['id'], 'content': f'<@{me}> {name} ' + (f'<@{who}> ' if who else '') + rest, 'author': user}, room, me, state, ids, private=True, clean=o.get('clean', 0)) or 'That is for the team only.'
        save(state)
        if ', this is warning' in text and call('POST', f"/channels/{room['id']}/messages", {'content': text.replace(M.SENT, ''), 'flags': 4, 'allowed_mentions': {'users': [who]}}) is not None: text = 'Done, it stands in the channel.' + (' They got a DM too.' if 'by DM' in text else '')
    reply(i, app, text, first=False)

def changes(call):
    """Tells server-changelog what is new on the server. Private channels never appear there."""
    rooms, emojis, stickers = call('GET', f'/guilds/{G}/channels'), call('GET', f'/guilds/{G}/emojis'), call('GET', f'/guilds/{G}/stickers')
    if rooms is None or emojis is None or stickers is None: return
    hidden = {c['id'] for c in rooms if any(o['id'] == G and int(o['deny']) & 1024 for o in c['permission_overwrites'])}
    now = {'rooms': {c['id']: c['name'] for c in rooms if c['id'] not in hidden and c.get('parent_id') not in hidden and c['type'] != 4}, 'emojis': {e['id']: e['name'] for e in emojis}, 'stickers': {s['id']: s['name'] for s in stickers}}
    moving = {e['id'] for e in emojis if e.get('animated')}
    state = load(); old = state.get('server'); state['server'] = now; all_ids = {c['id'] for c in rooms}; out = []
    if old == now: return
    if old:
        for k, n in now['rooms'].items():
            if k not in old['rooms']: out.append(f'- New channel: <#{k}>')
            elif old['rooms'][k] != n: out.append(f"- Channel renamed: {old['rooms'][k]} is now <#{k}>")
        out += [f'- Channel removed: {n}' for k, n in old['rooms'].items() if k not in all_ids]
        # a picture that was only replaced has the same name and is no news
        for kind, one, many in (('emojis', 'New emoji', 'New emojis'), ('stickers', 'New sticker', 'New stickers')):
            new = [(k, n) for k, n in now[kind].items() if n not in old[kind].values()]
            if new: out.append(f"- {one if len(new) == 1 else many}: " + (' '.join(f"<{'a' if k in moving else ''}:{n}:{k}>" for k, n in new[:25]) + (f' and {len(new) - 25} more' if len(new) > 25 else '') if kind == 'emojis' else ', '.join(n for _, n in new)))
        room = next((c['id'] for c in rooms if c['name'] == 'server-changelog'), None)
        if out and room and call('POST', f'/channels/{room}/messages', {'content': '\n'.join(out)[:2000], 'flags': 4096, 'allowed_mentions': {'parse': []}}) is None: return
    save(state)

def live(call):
    """One connection, until it breaks."""
    key = A.subprocess.run(['security', 'find-generic-password', '-a', 'medium', '-s', 'medium-discord-bot', '-w'], capture_output=True, text=True, timeout=30).stdout.strip()
    ws = Socket('gateway.discord.gg', '/?v=10&encoding=json'); every, beat, heard, seq, me, app = 41, time.time() + 5, True, None, None, None; look = news = None; last = 0; began = time.time()
    while True:
        due = min(x for x in (beat, look, news) if x is not None)
        if ws.waits(min(due - time.time(), 60)):
            m = ws.read()
            if m is None: continue
            seq = m.get('s') or seq; op, d, t = m['op'], m.get('d'), m.get('t')
            if op == 10:
                every = d['heartbeat_interval'] / 1000; beat = time.time() + every * random.random()
                ws.send(2, {'token': key, 'intents': 1 | 1 << 3 | 1 << 9, 'properties': {'os': 'mac', 'browser': 'medium', 'device': 'medium'}, 'presence': {'since': None, 'afk': False, 'status': 'online', 'activities': [{'name': '/help', 'type': 2}]}})
            elif op == 11: heard = True
            elif op == 1: beat = 0
            elif op in (7, 9): raise OSError('asked to connect anew')
            elif t == 'READY':
                me, app = d['user']['id'], d['application']['id']; print(time.strftime('%d.%m. %H:%M'), 'connected'); look, news = time.time() + 1, time.time() + 4
                state = load(); mark = hashlib.sha256(json.dumps(COMMANDS).encode()).hexdigest()
                if state.get('commands') != mark and call('PUT', f'/applications/{app}/guilds/{G}/commands', COMMANDS) is not None: state['commands'] = mark; save(state); print('commands registered')
            elif t == 'INTERACTION_CREATE': command(call, d, app, me)
            elif t == 'MESSAGE_CREATE' and not d['author'].get('bot'):
                asked = any(u['id'] == me for u in d.get('mentions', [])); at = time.time() + .5 if asked else max(time.time() + 5, last + 30); look = min(look or at, at)
            elif t in ('CHANNEL_CREATE', 'CHANNEL_UPDATE', 'CHANNEL_DELETE', 'GUILD_EMOJIS_UPDATE', 'GUILD_STICKERS_UPDATE'): news = time.time() + 45   # several changes become one post
        now = time.time()
        if now >= beat:
            if not heard or now - beat > every: raise OSError('no answer')      # also after the Mac slept
            heard = False; ws.send(1, seq); beat = now + every
        if look and now >= look: look, last = None, now; A.main(call)
        if news and now >= news: news = None; changes(call)
        sys.stdout.flush()

def main():
    pause = 5
    while True:
        began = time.time()
        try: live(A.connect())
        except (OSError, ValueError, KeyError, struct.error) as e: print(time.strftime('%d.%m. %H:%M'), 'connection over:', type(e).__name__, str(e)[:60])
        pause = 5 if time.time() - began > 300 else min(pause * 2, 300); sys.stdout.flush()
        time.sleep(pause)

if __name__ == '__main__': main()
