"""Medium's Discord bot: answers common questions when somebody mentions it, gives out levels and carries out the team's moderation (moderate.py).

    python3 -I ci/discord/answer.py            one look at what is new (bot.py does that by itself)
    python3 -I ci/discord/answer.py --try "text"   shows the answer, sends nothing

Fixed answers from answers.json only: what people write picks one of them and is never carried out,
stored or passed on. The team's commands are the one exception. Levels count who wrote, once a minute, never what. The bot's token comes from the Mac's Keychain and is never printed.
"""
import json, math, os, pathlib, re, subprocess, sys, time, urllib.error, urllib.parse, urllib.request
HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import moderate
from card import card
GUILD, HOME = '1587133220174962820', pathlib.Path.home() / 'Library/Application Support/Medium Discord'
ALL = json.loads((HERE / 'answers.json').read_text())
MOST = 5                    # answers in one look
AGAIN = 600                 # seconds until the same person gets the same answer again

RANKS = (50, 30, 20, 10, 5)  # levels with a role of their own, "Level 50" and so on

def level(points): return math.isqrt(points)      # a point for each minute with a message: level 5 after 25, 10 after 100, 20 after 400
def rank(points): return next((n for n in RANKS if level(points) >= n), 0)

def asks(text):
    """`level` or `top`, when somebody asks for that instead of a question."""
    w = re.sub(r'<[^>]*>|[^a-z ]', ' ', text.lower()).split()
    if len(w) > 5: return None
    return 'top' if {'top', 'leaderboard', 'ranking'} & set(w) else 'level' if {'level', 'rank', 'xp'} & set(w) else None

def pick(text):
    """The answer whose words fit best, or None."""
    t = ' ' + re.sub(r'<[@#:][^>]*>|https?://\S+', ' ', text.lower().replace('’', "'")) + ' '
    best = max(ALL, key=lambda e: score(e, t))
    return best if score(best, t) else None

def score(entry, t): return sum(len(w) for w in entry['any'] if re.search(r'(?<![a-z0-9])' + re.escape(w), t))

def connect():
    """Questions to Discord, signed with the bot's token."""
    key = subprocess.run(['security', 'find-generic-password', '-a', 'medium', '-s', 'medium-discord-bot', '-w'], capture_output=True, text=True, timeout=30).stdout.strip()
    if not key: sys.exit('no key in the Keychain')
    def call(method, path, body=None, why=None, again=3):
        if method in ('POST', 'PATCH') and re.search(r'/messages(/\d+)?$', path): body = card(body)
        q = urllib.request.Request('https://discord.com/api/v10' + path, method=method, data=None if body is None else json.dumps(body).encode(),
                                   headers={'Authorization': 'Bot ' + key, 'Content-Type': 'application/json', 'User-Agent': 'DiscordBot (https://discord.com, 1.0)', **({'X-Audit-Log-Reason': urllib.parse.quote(why[:200])} if why else {})})
        try:
            with urllib.request.urlopen(q, timeout=20) as r: return json.loads(r.read() or b'{}')
        except urllib.error.HTTPError as e:
            if e.code == 429 and again: time.sleep(min(float(e.headers.get('Retry-After') or 1), 15) + .1); return call(method, path, body, why, again - 1)
            print('HTTP', e.code, method, path)
        except OSError: print('no connection')
    return call

def level_text(p): return f"You are at level **{level(p)}**. {(level(p) + 1) ** 2 - p} more active minutes to level {level(p) + 1}."
def top_text(points):
    best = sorted(points.items(), key=lambda x: -x[1])[:10]
    return '**Most active here**\n' + '\n'.join(f"{i}. <@{u}>: level {level(p)}" for i, (u, p) in enumerate(best, 1))
UNKNOWN = 'I only know the common questions, they are in {faq}. For everything else, ask in {help}: people answer there.'
def links(text, ids): return re.sub(r'\{([a-z-]+)\}', lambda x: f"<#{ids[x[1]]}>" if x[1] in ids else '#' + x[1], text)

def main(call=None):
    call = call or connect()
    channels = call('GET', f'/guilds/{GUILD}/channels')
    if channels is None: return
    private = {c['id'] for c in channels if any(o['id'] == GUILD and int(o['deny']) & 1024 for o in c['permission_overwrites'])}
    ids = {c['name']: c['id'] for c in channels}
    rooms = [c for c in channels if c['type'] == 0] + (call('GET', f'/guilds/{GUILD}/threads/active') or {}).get('threads', [])
    rooms = [c for c in rooms if c['id'] not in private and c.get('parent_id') not in private and c.get('last_message_id')]
    team = [c for c in channels if c['name'] == 'moderators' and c['type'] == 0 and c.get('last_message_id')]     # commands work there too, levels don't
    HOME.mkdir(parents=True, exist_ok=True); file = HOME / 'state.json'
    state = json.loads(file.read_text()) if file.exists() else None
    if state is None:       # the first look only remembers where things stand
        file.write_text(json.dumps({'last': {c['id']: c['last_message_id'] for c in rooms}, 'told': {}, 'since': max(c['last_message_id'] for c in rooms)})); print('ready'); return
    def save(): part = file.with_suffix('.new'); part.write_text(json.dumps(state)); os.replace(part, file)
    now, sent, me = time.time(), 0, None
    points, minutes, before = state.setdefault('points', {}), state.setdefault('minutes', {}), dict(state.get('points', {}))
    told = {k: t for k, t in state['told'].items() if now - t < AGAIN}
    for c in rooms + team:
        last = state['last'].get(c['id'], state['since'])
        if int(c['last_message_id']) <= int(last): continue
        me = me or (call('GET', '/users/@me') or {}).get('id')
        new = call('GET', f"/channels/{c['id']}/messages?limit=50&after={last}")
        if not me or new is None: continue
        for m in sorted(new, key=lambda m: int(m['id'])):
            if m['author'].get('bot') or m['type'] not in (0, 19): continue
            who, minute = m['author']['id'], ((int(m['id']) >> 22) + 1420070400000) // 60000
            if c not in team and minute > minutes.get(who, 0): minutes[who] = minute; points[who] = points.get(who, 0) + 1
            if all(u['id'] != me for u in m['mentions']): continue
            if moderate.read(m['content'], me):
                state['last'][c['id']] = m['id']; save()       # noted first: a command is never carried out twice
                said = moderate.run(call, GUILD, m, c, me, state, ids); save()
                if said: call('POST', f"/channels/{c['id']}/messages", {'content': said, 'flags': 4, 'message_reference': {'message_id': m['id'], 'fail_if_not_exists': False}, 'allowed_mentions': {'users': re.findall(r'^<@(\d+)>, this is warning', said), 'replied_user': True}}); continue
            ask = asks(m['content']); e = None if ask else pick(m['content']); k = f"{who}/{ask or (ALL.index(e) if e else '-')}"
            if k in told or sent >= MOST: continue
            text = links(level_text(points[who]) if ask == 'level' else top_text(points) if ask == 'top' else e['a'] if e else UNKNOWN, ids)
            if call('POST', f"/channels/{c['id']}/messages", {'content': text, 'flags': 4, 'message_reference': {'message_id': m['id'], 'fail_if_not_exists': False}, 'allowed_mentions': {'parse': [], 'replied_user': True}}):
                told[k] = now; sent += 1
        state['last'][c['id']] = c['last_message_id']
    up = [(u, rank(p)) for u, p in points.items() if rank(p) > rank(before.get(u, 0))]
    if up:
        roles = {x['name']: x['id'] for x in call('GET', f'/guilds/{GUILD}/roles') or []}
        for who, n in up:
            role, old = roles.get(f'Level {n}'), roles.get(f'Level {rank(before.get(who, 0))}')
            if not role or call('PUT', f'/guilds/{GUILD}/members/{who}/roles/{role}') is None: points[who] = before.get(who, 0); continue   # tried again with the next message
            if old: call('DELETE', f'/guilds/{GUILD}/members/{who}/roles/{old}')
            if 'chat' in ids: call('POST', f"/channels/{ids['chat']}/messages", {'content': f'GG <@{who}>, you reached level **{n}**!', 'allowed_mentions': {'users': [who]}})
    state['told'] = told; save()
    if sent: print('answered', sent)

if __name__ == '__main__':
    if sys.argv[1:2] == ['--try']:
        for t in sys.argv[2:]: e = pick(t); print(f"{t!r} -> {e['q'] if e else None}")
    else: main()
