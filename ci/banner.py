#!/usr/bin/env python3
"""Draws docs/banner.png (README, 2560x1000) and docs/social.png (GitHub's preview, 1280x640) from a 3D scene (ci/banner3d.swift), with the words set by Chrome.
Every picture on it is drawn here: no game art, no logos. Usage: ci/banner.py [folder for the HTML]"""
import math, pathlib, random, subprocess, sys, tempfile
ROOT = pathlib.Path(__file__).resolve().parent.parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
FONT = (ROOT / "launcher/Resources/Fonts/BricolageGrotesque.ttf").as_uri()

def ridge(seed, base, rough, color, step=20):
    r = random.Random(seed); pts = []; y = base
    for x in range(-20, 641, step):
        y += r.uniform(-rough, rough); y += (base - y) * 0.18; pts.append(f"{x},{y:.0f}")
    return f'<polygon points="-20,920 {" ".join(pts)} 640,920" fill="{color}"/>'
def wave(base, amp, length, phase, color):
    pts = " ".join(f"{x},{base + amp * math.sin(x / length + phase):.1f}" for x in range(-10, 621, 10))
    return f'<polygon points="-10,920 {pts} 620,920" fill="{color}"/>'
def sky(i, *stops):
    return f'<defs><linearGradient id="s{i}" x1="0" y1="0" x2="0" y2="1">' + "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops) + f'</linearGradient></defs><rect width="600" height="900" fill="url(#s{i})"/>'
def stars(seed, n, top):
    r = random.Random(seed)
    return "".join(f'<circle cx="{r.uniform(0,600):.0f}" cy="{r.uniform(0,top):.0f}" r="{r.uniform(.8,2.6):.1f}" fill="#fff" opacity="{r.uniform(.3,.9):.2f}"/>' for _ in range(n))

def dunes():
    return sky(1, (0, "#3b1140"), (.38, "#b3324a"), (.62, "#ff8a4c"), (1, "#ffd08a")) + '<circle cx="372" cy="418" r="128" fill="#ffe9b8"/><circle cx="372" cy="418" r="176" fill="#ffd79a" opacity=".22"/>' \
        + ridge(4, 520, 16, "#d9573f") + '<path d="M-20 690 Q170 520 330 640 T640 600 V920 H-20Z" fill="#a8323f"/><path d="M330 640 Q260 760 300 920 H-20 V690 Q170 520 330 640Z" fill="#7c2140"/><path d="M-20 830 Q240 700 640 800 V920 H-20Z" fill="#3f1236"/>' \
        + '<g fill="#2a0c2a"><rect x="432" y="612" width="5" height="34" rx="2"/><circle cx="434" cy="606" r="7"/><path d="M437 616 q34 -8 58 10 q-30 -2 -58 6z" fill="#ffd79a"/></g>'
def sea():
    return sky(2, (0, "#06122e"), (.55, "#0f4c75"), (1, "#1fa3a3")) + stars(2, 90, 420) + '<circle cx="400" cy="190" r="62" fill="#eaf6ff"/><circle cx="426" cy="174" r="55" fill="#0a2145"/>' \
        + wave(560, 14, 60, 0, "#12698a") + '<g transform="translate(420 520) rotate(-5)"><path d="M0 0 L0 -150 L88 -16Z" fill="#f4f7ef"/><path d="M-8 -6 L-8 -120 L-58 -14Z" fill="#ff7a59"/><path d="M-84 0 H104 L78 38 H-54Z" fill="#0b1c33"/></g>' \
        + wave(596, 16, 48, 2, "#0f5676") + wave(666, 20, 66, 4, "#0b3f5e") + wave(760, 22, 80, 1, "#072a45")
def city():
    r = random.Random(9); s = sky(3, (0, "#170a3d"), (.6, "#5b1e8a"), (1, "#ff5aa5"))
    for color, low, high, w in (("#3d1672", 380, 560, 74), ("#26104f", 500, 680, 92), ("#120a2b", 620, 790, 118)):
        x = -10
        while x < 610:
            y = r.uniform(low, high); s += f'<rect x="{x:.0f}" y="{y:.0f}" width="{w-6}" height="900" fill="{color}"/>'
            for wy in range(int(y) + 18, 900, 30):
                for wx in range(int(x) + 12, int(x + w) - 20, 20):
                    if r.random() < .3: s += f'<rect x="{wx}" y="{wy}" width="8" height="12" fill="{r.choice(["#ffd36e","#6ef3ff","#ff8ad0"])}" opacity=".85"/>'
            x += w
    return s + '<path d="M-10 250 L610 90" stroke="#6ef3ff" stroke-width="3" opacity=".7"/><path d="M-10 262 L610 102" stroke="#ff8ad0" stroke-width="2" opacity=".6"/>'
def space():
    return sky(5, (0, "#05060f"), (1, "#1b1440")) + stars(7, 170, 900) + '<defs><radialGradient id="p" cx=".32" cy=".3"><stop stop-color="#ffe0a3"/><stop offset=".55" stop-color="#e0713d"/><stop offset="1" stop-color="#4a1432"/></radialGradient></defs>' \
        '<g transform="rotate(-20 300 430)"><path d="M20 430 a280 62 0 0 1 560 0" fill="none" stroke="#ffd9a0" stroke-width="16" opacity=".5"/><circle cx="300" cy="430" r="166" fill="url(#p)"/><path d="M20 430 a280 62 0 0 0 560 0" fill="none" stroke="#ffd9a0" stroke-width="16"/></g><circle cx="470" cy="730" r="34" fill="#8fa4d8"/><circle cx="482" cy="722" r="34" fill="#0d0f28" opacity=".55"/>'

def art(f): return f'<svg viewBox="0 0 600 900" preserveAspectRatio="xMidYMid slice">{f()}</svg>'

def page(w, h, title, sub, size, left, scene):
    return f'''<!doctype html><meta charset="utf-8"><style>
@font-face{{font-family:B;src:url({FONT});font-weight:200 800}}*{{box-sizing:border-box;margin:0}}
body{{width:{w}px;height:{h}px;overflow:hidden;position:relative;background:#0d0912;font-family:B;color:#fff}}img{{position:absolute;inset:0;width:100%;height:100%}}
.text{{position:absolute;left:{left}px;top:0;height:100%;display:flex;flex-direction:column;justify-content:center}}
h1{{font-size:{size}px;font-weight:800;letter-spacing:-.035em;line-height:1}}p{{font-size:{size*.235:.0f}px;font-weight:500;line-height:1.32;opacity:.82;margin-top:{size*.2:.0f}px}}
</style><img src="{scene.as_uri()}"><div class="text"><h1>{title}</h1><p>{sub}</p></div>'''

def shoot(name, html, w, h, scale, work, out=None):
    f = work / f"{name}.html"; f.write_text(html, encoding="utf-8")
    with tempfile.TemporaryDirectory() as profile:
        subprocess.run([CHROME, "--headless=new", f"--user-data-dir={profile}", "--no-first-run", "--hide-scrollbars", "--allow-file-access-from-files", f"--window-size={w},{h}", f"--force-device-scale-factor={scale}",
                        "--virtual-time-budget=2500", f"--screenshot={out or ROOT/'docs'/(name+'.png')}", f.as_uri()], check=True, capture_output=True, timeout=50)

work = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp()).resolve(); (ROOT / "docs").mkdir(exist_ok=True)
for n, f in (("dunes", dunes), ("sea", sea), ("city", city), ("space", space)):
    shoot(n, f"<!doctype html><style>*{{margin:0}}svg{{width:600px;height:900px;display:block}}</style>{art(f)}", 600, 900, 2, work, work / f"{n}.png")
subprocess.run(["swiftc", "-O", str(ROOT / "ci/banner3d.swift"), "-o", str(work / "banner3d")], check=True)
def scene(name, *view):
    subprocess.run([work / "banner3d", work, work / f"{name}-3d.png", *map(str, view)], check=True); return work / f"{name}-3d.png"
SUB = "All your games in one place.<br>For Mac, PC and Android."
shoot("banner", page(1280, 500, "Medium", SUB, 116, 76, scene("banner", 2560, 1000, 0.15, 12, 1.3)), 1280, 500, 2, work)
shoot("social", page(1280, 640, "Medium", SUB, 104, 64, scene("social", 2560, 1280, 0.75, 14.2, 1.3)), 1280, 640, 1, work)
# Discord lays the round picture over the lower left, so this one has no words.
scene("discord", 1360, 480, 0.75, 11.2, 1.0)
