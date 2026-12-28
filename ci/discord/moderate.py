"""Moderation for Medium's Discord server: the owner, Developers and Moderators use a slash command or mention the bot with one.

Only what stands in HELP exists. Who may do it is asked from Discord each time, never taken from the text. Nobody can turn it on
the owner, the team or a bot. The person gets a DM with the reason. Each step stands in the private channel mod-log; warnings lie in state.json on the Mac.
"""
import re, time, urllib.parse
TEAM, LATE, MOST = ('Developer', 'Moderator'), 1800, 28 * 86400
HELP = """**What I can do for the team**
**Look:** `/info` everything about a person · `/warnings` · `/notes` · `/bans`
**Warn and note:** `/warn` · `/delwarn` one warning, by its number or the last · `/clearwarns` all · `/note` only the team sees it · `/delnote`
**Act:** `/timeout` like 10m, 2h or 3d (28d at most) · `/deltimeout` · `/kick` · `/ban`, if you like with their last messages · `/delban` with the person's ID
**People:** `/nick` gives a nickname · `/role` gives or takes a harmless role
**Channel:** `/clear` the last messages (100 at most) · `/slow` · `/lock` · `/unlock` · `/say` I write it for you
**Raid:** `/raid` pauses all invitations for some hours, 0 ends it
Everybody has `/report`: it arrives here, and nobody else sees it.
The words also work after my name, for example `@Medium timeout @name 10m calm down`.
Whoever gets a warning, timeout, kick or ban is told by DM, with the reason.
I need the Mac to be awake. If I don't answer, right-click a name or a message: Discord can do it too."""
SENT = ' Told by DM.'
ALSO = {'delban': 'unban', 'deltimeout': 'untimeout', 'removetimeout': 'untimeout', 'forgive': 'delwarn', 'deletewarning': 'delwarn'}
HUSH = ('note', 'notes', 'delnote', 'info', 'bans')         # never shown where everybody reads along
PERSON = ('warn', 'warnings', 'delwarn', 'clearwarns', 'timeout', 'untimeout', 'kick', 'ban', 'unban', 'note', 'notes', 'delnote', 'info', 'nick', 'role')
WORDS = {*PERSON, *ALSO, 'clear', 'slow', 'lock', 'unlock', 'mod', 'bans', 'say', 'raid'}
POWER = 1 << 1 | 1 << 2 | 1 << 3 | 1 << 4 | 1 << 5 | 1 << 13 | 1 << 17 | 1 << 27 | 1 << 28 | 1 << 29 | 1 << 30 | 1 << 40      # kick, ban, admin, manage…: no role with one of these is given out

def read(text, me):
    """(command, person or None, the rest), or None if it is not a command: it has to be the first word after the bot's name."""
    m = re.match(rf'\s*<@!?{me}>\s+([a-z]+)\b(.*)', text, re.S | re.I)
    if not m or m[1].lower() not in WORDS: return None
    who = re.search(r'<@!?(\d{15,21})>|(?<!\d)(\d{17,21})(?!\d)', m[2])
    rest = (m[2][:who.start()] + ' ' + m[2][who.end():]) if who else m[2]
    return m[1].lower(), (who[1] or who[2]) if who else None, ' '.join(rest.split())

def seconds(text):
    """'10m bad words' -> (600, 'bad words')"""
    m = re.match(r'(\d{1,5})\s*(m|h|d)[a-z]*\b\s*(.*)', text, re.I | re.S)
    if not m: return None, text
    return min(int(m[1]) * {'m': 60, 'h': 3600, 'd': 86400}[m[2].lower()], MOST), m[3]

def since(id): return (int(id) >> 22) // 1000 + 1420070400
def listed(notes): return '\n'.join(f"{i}. <t:{w['at']}:d> {w['why'] or 'no reason given'}" for i, w in enumerate(notes, 1) if i > len(notes) - 10)

def run(call, guild, m, channel, me, state, ids, private=False, clean=0):
    """Carries a command out. The answer for the channel, or None if the message is none or its writer is not in the team."""
    cmd = read(m['content'], me)
    if not cmd: return None
    what, who, rest = cmd; what = ALSO.get(what, what); by = m['author']['id']; reason = rest[:300]
    server, roles = call('GET', f'/guilds/{guild}'), call('GET', f'/guilds/{guild}/roles')
    if not server or roles is None: return None
    team = {r['id'] for r in roles if r['name'] in TEAM}
    def trusted(user):
        if user == server['owner_id']: return True
        p = call('GET', f'/guilds/{guild}/members/{user}'); return bool(p and team & set(p['roles']))
    if not trusted(by): return None
    if what == 'mod': return HELP
    if what in HUSH and not (private or any(o['id'] == guild and int(o['deny']) & 1024 for o in channel['permission_overwrites'])): return f'Not where everybody reads along. Use `/{what}`, only you see the answer.'
    if time.time() - ((int(m['id']) >> 22) / 1000 + 1420070400) > LATE: return 'The Mac was asleep and this is over half an hour old, so I left it. Send it again if it still counts.'
    def log(line):
        if 'mod-log' in ids: call('POST', f"/channels/{ids['mod-log']}/messages", {'content': f"{line}\n-# by <@{by}> in <#{channel['id']}>"[:1900], 'allowed_mentions': {'parse': []}})
    def do(method, path, body=None): return call(method, path, body, f"{m['author'].get('username', by)}: {reason or what}") is not None
    def tell(user, text):
        """A DM. None if the person doesn't take any."""
        dm = call('POST', '/users/@me/channels', {'recipient_id': user}); sent = dm and call('POST', f"/channels/{dm['id']}/messages", {'content': text[:1900], 'flags': 4, 'allowed_mentions': {'parse': []}})
        return (dm['id'], sent['id']) if sent else None
    where = f"**{server.get('name', 'Medium')}**"
    NO = 'Discord refused that. My role has to stand above theirs, and I need the right for it.'
    because = f': {reason}' if reason else ''
    if what in PERSON:
        if not who: return f'Who? Like this: `{what} @name`'
        if who == me or what in ('warn', 'timeout', 'kick', 'ban', 'nick') and trusted(who): return 'I don’t do that to the team.'
        seen = call('GET', f'/users/{who}')
        if not seen: return 'I can’t find that person.'
        if seen.get('bot') and what in ('warn', 'timeout', 'kick', 'ban'): return 'That is a bot. Please do that by hand in Discord.'
        notes = state.setdefault('warnings', {}); mine = notes.get(who, [])
        if what == 'warn':
            notes[who] = mine + [{'at': int(time.time()), 'by': by, 'why': reason}]; n = len(notes[who]); log(f'**Warning {n}** for <@{who}>{because}')
            told = tell(who, f'You got a warning on {where}{because}\nThat makes {n}. Please read the rules. If you think this is a mistake, write to the team.')
            return f'<@{who}>, this is warning {n}{because}' + (SENT if told else '')
        if what == 'warnings': return f'<@{who}> has {len(mine)}:\n{listed(mine)}' if mine else f'<@{who}> has no warnings.'
        remarks = state.setdefault('notes', {}); own = remarks.get(who, []); number = re.match(r'\d{1,4}(?!\S)', rest)
        if what in ('delwarn', 'delnote'):
            book, have, word = (notes, mine, 'warning') if what == 'delwarn' else (remarks, own, 'note'); n = int(number[0]) if number else len(have)
            if not 0 < n <= len(have): return f'<@{who}> has no {word}' + (f' {n}.' if have else 's.')
            gone = have[n - 1]; book[who] = have[:n - 1] + have[n:]; log(f"**Deleted {word} {n}** of <@{who}>: {gone['why'] or 'no reason given'}"); return f'Deleted {word} {n}. <@{who}> has {len(have) - 1} left.'
        if what == 'clearwarns':
            if not mine: return f'<@{who}> has no warnings.'
            notes[who] = []; log(f'**Deleted all {len(mine)} warnings** of <@{who}>:\n{listed(mine)}'); return f'Deleted all {len(mine)} warnings of <@{who}>.'
        if what == 'note':
            if not reason: return 'What should I note? Like this: `note @name text`'
            remarks[who] = own + [{'at': int(time.time()), 'by': by, 'why': reason}]; log(f'**Note** on <@{who}>: {reason}'); return f'Noted. Only the team sees it. <@{who}> has {len(own) + 1}.'
        if what == 'notes': return f'<@{who}> has {len(own)}:\n{listed(own)}' if own else f'There are no notes on <@{who}>.'
        if what == 'info':
            p = call('GET', f'/guilds/{guild}/members/{who}'); names = {x['id']: x['name'] for x in roles}; out = [f"**{seen.get('username', who)}** <@{who}> ({who})", f'On Discord since <t:{since(who)}:D>']
            if p:
                if p.get('joined_at'): out.append(f"Here since {p['joined_at'][:10]}")
                out.append('Roles: ' + (', '.join(names[x] for x in p['roles'] if x in names) or 'none'))
                if (p.get('communication_disabled_until') or '')[:19] > time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime()): out.append('Has a timeout at the moment')
            else: out.append('Not on this server')
            out.append(f"Active minutes: {state.get('points', {}).get(who, 0)}")
            for title, have in (('Warnings', mine), ('Notes', own)): out.append(f'{title}: {len(have)}' + ('\n' + listed(have) if have else ''))
            return '\n'.join(out)[:1950]
        if what == 'nick':
            if not do('PATCH', f'/guilds/{guild}/members/{who}', {'nick': rest[:32] or None}): return NO
            log(f'**Nickname** of <@{who}>: {rest[:32] or "taken away"}'); return f'<@{who}> has ' + (f'the nickname {rest[:32]} now.' if rest else 'no nickname any more.')
        if what == 'role':
            want = re.sub(r'\D', '', rest) if re.search(r'\d{17}', rest) else rest.lower(); role = next((x for x in roles if want and want in (x['id'], x['name'].lower())), None)
            if not role: return 'Which role? Like this: `role @name Tester`'
            if role['id'] == guild or role.get('managed') or role['id'] in team or int(role['permissions']) & POWER: return 'I don’t hand out that role, it carries rights. Please do it by hand in Discord.'
            p = call('GET', f'/guilds/{guild}/members/{who}')
            if not p: return 'They are not on this server.'
            has = role['id'] in p['roles']
            if not do('DELETE' if has else 'PUT', f"/guilds/{guild}/members/{who}/roles/{role['id']}"): return NO
            log(f"**Role {role['name']}** {'taken from' if has else 'given to'} <@{who}>"); return f"<@{who}> {'no longer has' if has else 'has'} the role {role['name']}{'' if has else ' now'}."
        if what == 'timeout':
            long, reason = seconds(rest); reason = reason[:300]; because = f': {reason}' if reason else ''
            if not long: return 'For how long? Like this: `timeout @name 10m reason`'
            end = int(time.time()) + long - (5 if long == MOST else 0)
            if not do('PATCH', f'/guilds/{guild}/members/{who}', {'communication_disabled_until': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(end))}): return NO
            log(f'**Timeout** for <@{who}> until <t:{end}:f>{because}'); told = tell(who, f'You can’t write on {where} until <t:{end}:f>{because}'); return f'<@{who}> can write again <t:{end}:R>.' + (SENT if told else ' Their DMs are closed.')
        path, method, word = {'untimeout': (f'members/{who}', 'PATCH', 'Timeout ended'), 'kick': (f'members/{who}', 'DELETE', 'Kicked'), 'ban': (f'bans/{who}', 'PUT', 'Banned'), 'unban': (f'bans/{who}', 'DELETE', 'Unbanned')}[what]
        # told first: after a kick or a ban the bot can no longer reach them. Taken back if Discord refuses.
        told = tell(who, f"You were {'removed' if what == 'kick' else 'banned'} from {where}{because}" + ('\nYou can come back with a new invitation.' if what == 'kick' else '')) if what in ('kick', 'ban') else None
        if not do(method, f'/guilds/{guild}/{path}', {'communication_disabled_until': None} if what == 'untimeout' else {'delete_message_seconds': min(clean, 7 * 86400)} if what == 'ban' else None):
            if told: call('DELETE', f'/channels/{told[0]}/messages/{told[1]}')
            return NO
        log(f'**{word}:** <@{who}> ({who}){because}'); return f'{word}: <@{who}>.' + (SENT if told else ' Their DMs are closed.' if what in ('kick', 'ban') else '')
    if what == 'bans':
        all_ = call('GET', f'/guilds/{guild}/bans?limit=100')
        if all_ is None: return NO
        return 'Nobody is banned.' if not all_ else f'Banned: {len(all_)}\n' + '\n'.join(f"{x['user']['username']} ({x['user']['id']}): {(x.get('reason') or 'no reason given')[:60]}" for x in all_[-15:])
    if what == 'say':
        if not rest: return 'What should I say? Like this: `say Hello everyone`'
        if not do('POST', f"/channels/{channel['id']}/messages", {'content': rest[:1900], 'allowed_mentions': {'parse': []}}): return NO
        log(f'**Said:** {rest[:300]}'); return 'Said.'
    if what == 'raid':
        n = re.match(r'\d+', rest)
        if not n: return 'For how many hours? Like this: `raid 6`, and `raid 0` ends it'
        n = min(int(n[0]), 24); end = int(time.time()) + n * 3600 - (60 if n == 24 else 0); at = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(end)) if n else None
        if not do('PUT', f'/guilds/{guild}/incident-actions', {'invites_disabled_until': at}): return NO
        log(f'**Invitations paused** until <t:{end}:f>' if n else '**Invitations open again**'); return f'Nobody can join until <t:{end}:f>.' if n else 'Invitations work again.'
    if what == 'clear':
        n = re.match(r'\d+', rest); n = min(int(n[0]), 100) if n else 0
        if not n: return 'How many? Like this: `clear 20`'
        old = call('GET', f"/channels/{channel['id']}/messages?limit={n}&before={m['id']}") or []; young = (int((time.time() - 13.9 * 86400) * 1000) - 1420070400000) << 22
        gone = [x['id'] for x in old if int(x['id']) > young and not x.get('pinned') and (not who or x['author']['id'] == who)]
        if not gone: return 'Nothing to delete there. Pinned messages and those older than two weeks stay.'
        ok = do('POST', f"/channels/{channel['id']}/messages/bulk-delete", {'messages': gone}) if len(gone) > 1 else do('DELETE', f"/channels/{channel['id']}/messages/{gone[0]}")
        if not ok: return NO
        log(f'**Deleted {len(gone)}** messages' + (f' of <@{who}>' if who else '')); return f'Deleted: {len(gone)}.'
    if what == 'slow':
        n = re.match(r'\d+', rest)
        if not n: return 'How many seconds? Like this: `slow 30`'
        n = min(int(n[0]), 21600)
        if not do('PATCH', f"/channels/{channel['id']}", {'rate_limit_per_user': n}): return NO
        log(f'**Slow mode:** {n} seconds'); return f'One message every {n} seconds now.' if n else 'Slow mode is off.'
    # lock and unlock: only a lock made here is taken away again, so rules and announcements never open by accident
    locks = state.setdefault('locks', {})
    if channel['type'] != 0: return 'That works in normal channels only.'
    path = f"/channels/{channel['id']}/permissions/{guild}"; was = next((o for o in channel['permission_overwrites'] if o['id'] == guild), {'allow': '0', 'deny': '0'})
    if what == 'lock':
        if channel['id'] in locks or int(was['deny']) & 2048: return 'It is locked already.'
        if not do('PUT', path, {'type': 0, 'allow': str(int(was['allow']) & ~2048), 'deny': str(int(was['deny']) | 2048)}): return NO
        locks[channel['id']] = [was['allow'], was['deny']]; log('**Locked**'); return 'Locked. Only the team can write here until `unlock`.'
    if channel['id'] not in locks: return 'I have not locked this channel.'
    if not do('PUT', path, {'type': 0, 'allow': locks[channel['id']][0], 'deny': locks[channel['id']][1]}): return NO
    del locks[channel['id']]; log('**Unlocked**'); return 'Open again.'
