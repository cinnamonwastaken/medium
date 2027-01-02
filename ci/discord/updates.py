"""Posts what is new into mac-updates, windows-updates and android-updates, each version once. From 1.14.0 on a post
pings the role of its device (Mac, Windows, Android); older ones are posted silently.

    python3 -I ci/discord/updates.py        shows what would be posted
    python3 -I ci/discord/updates.py go     posts it

Run it after a release: only versions that are published on GitHub count. From 1.12.0 on changelog.json says itself what
belongs where (`only`, `phone`); for older ones it stands below.
"""
import json, pathlib, re, subprocess, sys, time, urllib.error, urllib.request
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from card import card
ROOT, GUILD, REPO = pathlib.Path(__file__).resolve().parents[2], '1587133220174962820', 'cinnamonwastaken/medium'
NOT = {'mac': ('Told about sales on Windows', 'On the phone:', 'Riot and many', 'No more dead end', 'Medium moves in on Windows', 'Small things on Windows', 'Medium for Android'),
       'windows': ('Covers stay sharp on the Mac', 'On the phone:', 'More Mac games', 'Games in step with your display', 'Medium for Android')}
PHONE = {   # the Android app has a number of its own: which came with which release, and what was new in it
    '1.0.3': ('0.3.0', [('The first Medium for Android', 'Start games on your computer from the sofa, use the phone as a controller, look at library, shop, wishlist and friends, and play Windows games on the phone itself.')]),
    '1.0.4': ('0.5.1', [('Your own games on the phone', 'Sign in to Steam and download your games onto it. Games that need a running Steam do not start there.'), ('Updates inside Medium', 'Medium looks for new versions itself and installs them when you say so.')]),
    '1.2.0': ('0.6.0', [('DirectX 12', 'Built in through vkd3d-proton.')]),
    '1.4.0': ('0.7.0', None), '1.9.0': ('0.8.0', ('Report a problem', 'A clearer question', 'On the phone:')), '1.11.0': ('0.9.0', None), '1.12.0': ('0.10.0', None), '1.14.0': ('0.11.0', None), '1.15.1': ('0.13.0', ('Choose how you play', 'Reports say more', 'Screen recordings')), '1.17.1': ('0.14.0', None), '1.17.3': ('0.16.0', ('Videos in games', 'Controllers in more games', 'A mouse you can see', 'Black windows')), '1.18.0': ('0.17.0', None)}

def items(v, where):
    out = [i for i in v['items'] if i.get('only', where) == where]
    if where != 'android': return [i['en'] for i in out if not i['en'][0].startswith(NOT[where])]
    own = PHONE.get(v['version'], (None, None))[1]
    if isinstance(own, list): return own
    return [i['en'] for i in out if i.get('phone', True) and (own is None or i['en'][0].startswith(own))]

def posts(where, out):
    gradle = re.search(r'versionName = "([\d.]+)"', (ROOT / 'android/app/build.gradle.kts').read_text())[1]
    for v in reversed(json.loads((ROOT / 'changelog.json').read_text())['versions']):
        n = v['version']; tag = 'v1.0.0-test1' if n == '1.0.0' else 'v' + n
        if tag not in out or where == 'android' and n not in PHONE and tuple(map(int, n.split('.'))) < (1, 14, 0): continue
        new = items(v, where)
        if not new: continue
        name = f"Medium {n} for {'the Mac' if where == 'mac' else 'Windows'}" if where != 'android' else f'Medium {PHONE.get(n, (gradle,))[0]} for Android'
        d = time.strptime(v['date'], '%Y-%m-%d')
        lines = '\n'.join(f"- **{re.sub('^On the phone: (.)', lambda m: m[1].upper(), a).rstrip('.')}.** {b}" for a, b in new)
        yield name, tuple(map(int, n.split('.'))) >= (1, 14, 0), f"## {name}\n-# {d.tm_mday} {time.strftime('%B %Y', d)}\n{lines}\n[Download](<https://github.com/{REPO}/releases/tag/{tag}>)"

def main():
    out = {r['tagName'] for r in json.loads(subprocess.run(['gh', 'release', 'list', '-R', REPO, '-L', '200', '--json', 'tagName,isDraft'], capture_output=True, text=True, check=True).stdout) if not r['isDraft']}
    key = subprocess.run(['security', 'find-generic-password', '-a', 'medium', '-s', 'medium-discord-bot', '-w'], capture_output=True, text=True).stdout.strip()
    def call(method, path, body=None):
        q = urllib.request.Request('https://discord.com/api/v10' + path, method=method, data=None if body is None else json.dumps(body).encode(),
                                   headers={'Authorization': 'Bot ' + key, 'Content-Type': 'application/json', 'User-Agent': 'DiscordBot (https://discord.com, 1.0)'})
        try:
            with urllib.request.urlopen(q, timeout=20) as r: return json.loads(r.read() or b'{}')
        except urllib.error.HTTPError as e: sys.exit(f'HTTP {e.code} {method} {path}')
    roles = {r['name']: r['id'] for r in call('GET', f'/guilds/{GUILD}/roles')}
    rooms = {c['name']: c for c in call('GET', f'/guilds/{GUILD}/channels')}; go = sys.argv[1:] == ['go']
    for where, device in (('mac', 'Mac'), ('windows', 'Windows'), ('android', 'Android')):
        room = f'{where}-updates'
        if room not in rooms and go:
            rooms[room] = call('POST', f'/guilds/{GUILD}/channels', {'name': room, 'type': 0, 'parent_id': rooms['announcements']['parent_id'], 'topic': f'What is new in Medium for {device}, version by version.', 'permission_overwrites': rooms['welcome']['permission_overwrites']})
        have = {m['embeds'][0].get('title') if m['embeds'] else m['content'].split('\n')[0][3:] for m in call('GET', f"/channels/{rooms[room]['id']}/messages?limit=100")} if room in rooms else set()
        n = 0
        for name, ping, text in posts(where, out):
            if name in have: continue
            if ping: text += f'\n-# <@&{roles[device]}>'
            assert len(text) <= 2000, name; n += 1
            if go: call('POST', f"/channels/{rooms[room]['id']}/messages", card({'content': text, 'flags': 0 if ping else 4096, 'allowed_mentions': {'roles': [roles[device]] if ping else []}})); time.sleep(1.2)
            elif where == 'android' or n in (3, 14): print(text, '\n')
        print(room, n, 'posted' if go else 'to post')

if __name__ == '__main__': main()
