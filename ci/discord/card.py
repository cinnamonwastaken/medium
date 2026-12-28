"""Everything the bot says is an embed. A name inside an embed pings nobody, so whoever is meant to be pinged stands above it."""
import re
LILAC, AMBER, RED, GREEN = 0xB9A7FF, 0xFFB454, 0xFF5D6C, 0x5EDC9A
SHOWS = ((RED, r'\W*(banned|kicked|report\b|you were (banned|removed))'), (AMBER, r'\W*(warning \d|timeout\*|deleted \d|you got a warning|you can’t write|locked|slow mode|invitations paused|<@\d+>, this is warning)'),
         (GREEN, r'\W*(gg |unbanned|timeout ended|unlocked|deleted (all|warning|note)|invitations open|open again|took )'))

def colour(text): return next((c for c, words in ((GREEN, SHOWS[2][1]), *SHOWS) if re.match(words, text, re.I)), LILAC)

def card(body):
    """The same message with its text as an embed. What has one already, or no text, stays as it is."""
    text = body.get('content')
    if not text or 'embeds' in body: return body
    may = body.get('allowed_mentions', {}); pings = [f'<@{u}>' for u in may.get('users', [])] + [f'<@&{r}>' for r in may.get('roles', [])]
    for p in pings: text = re.sub(rf'(\n-# {re.escape(p)}$|^{re.escape(p)} )', '', text)
    first, _, rest = text.strip().partition('\n'); m = re.fullmatch(r'(?:#{1,3} (.+)|\*\*([^*]+)\*\*)', first.strip()); embed = {'color': colour(text)}
    if m and rest.strip() and '<' not in first and len(first) < 200: embed['title'] = m[1] or m[2]; text = rest
    embed['description'] = text.strip()[:4096]
    out = {**body, 'content': ' '.join(pings), 'embeds': [embed]}
    out['flags'] = body.get('flags', 0) & ~4        # 4 would hide embeds
    return out
