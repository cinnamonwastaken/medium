#!/usr/bin/env python3
"""Turns CREDITS.md into the page both editions carry along: ci/credits-page.py <out.html>. Knows only the Markdown used there."""
import html, pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
REPO = "https://github.com/cinnamonwastaken/medium/blob/main/"

def inline(t):
    t = html.escape(t, quote=False)
    t = re.sub(r"`([^`]+)`", r"<code>\1</code>", t)
    t = re.sub(r"\[((?:[^\[\]]|<code>.*?</code>)+)\]\(([^)]+)\)", lambda m: f'<a href="{m[2] if m[2].startswith("https:") else REPO + m[2]}">{m[1]}</a>', t)
    return re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", t)

out, block, rows = [], [], []
def flush():
    if block: out.append(f"<p>{inline(' '.join(block))}</p>"); block.clear()
    if rows:
        cells = [[inline(c.strip()) for c in r.strip("|").split("|")] for r in rows if not re.fullmatch(r"[|\-: ]+", r)]
        head, *rest = cells
        out.append("<table><tr>" + "".join(f"<th>{c}</th>" for c in head) + "</tr>" + "".join("<tr>" + "".join(f"<td>{c}</td>" for c in r) + "</tr>" for r in rest) + "</table>"); rows.clear()

for line in (ROOT / "CREDITS.md").read_text(encoding="utf-8").splitlines():
    line = re.sub(r"^> ?", "", line)
    if re.match(r"\[!\w+\]", line): continue
    if m := re.match(r"(#+) (.+)", line): flush(); out.append(f"<h{len(m[1])}>{inline(m[2])}</h{len(m[1])}>")
    elif line.startswith("|"):
        if block: flush()
        rows.append(line)
    elif not line.strip(): flush()
    else: block.append(line)
flush()
STYLE = """body{background:#17141f;color:#e9e6f0;font:16px/1.55 "Bricolage Grotesque",-apple-system,"Segoe UI",sans-serif;max-width:1000px;margin:0 auto;padding:56px 28px 90px}
h1{font-size:44px;margin:0 0 12px}h2{font-size:26px;margin:52px 0 8px}h3{font-size:18px;margin:32px 0 8px}p{max-width:760px;color:#c9c4d6}a{color:#fff;text-underline-offset:3px}
table{border-collapse:separate;border-spacing:0 4px;width:100%;margin:14px 0}th{text-align:left;font-size:13px;color:#9d97ad;padding:4px 14px;font-weight:600}
td{background:#231f2e;padding:10px 14px;vertical-align:top}td:first-child{border-radius:10px 0 0 10px}td:last-child{border-radius:0 10px 10px 0}code{font:14px ui-monospace,Consolas,monospace}"""
pathlib.Path(sys.argv[1]).write_text(f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Medium: Credits</title><style>{STYLE}</style><body>' + "\n".join(out) + "</body></html>", encoding="utf-8")
