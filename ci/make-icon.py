#!/usr/bin/env python3
"""Writes Medium's app icon as an Icon Composer document and compiles the fallback .icns.

Design: system blue with the automatic gradient, one white rounded play triangle,
optically centred. Nothing else. macOS 26+ renders glass, dark and tinted variants itself.

  launcher/Resources/AppIcon.icon   source (also opens in Xcode's Icon Composer)
  launcher/Resources/AppIcon.icns   fallback for builds without actool

Run from the repo root: python3 ci/make-icon.py
"""
import json
import math
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "launcher" / "Resources"
ICON = RES / "AppIcon.icon"

# Geometry on Icon Composer's 1024 pt canvas.
HEIGHT = 540.0           # left edge of the triangle
RADIUS = 70.0            # corner rounding
OPTICAL = 0.4167         # canvas centre sits between centroid (1/3) and box centre (1/2)


def play_path() -> str:
    width = HEIGHT * math.sqrt(3) / 2
    x0 = 512 - OPTICAL * width
    a, c, b = (x0, 512 - HEIGHT / 2), (x0 + width, 512.0), (x0, 512 + HEIGHT / 2)
    cut = RADIUS / math.tan(math.radians(30))  # 60° corners

    def toward(p, q, k):
        dx, dy = q[0] - p[0], q[1] - p[1]
        n = math.hypot(dx, dy)
        return (p[0] + dx / n * k, p[1] + dy / n * k)

    pts = [a, c, b]
    corners = [(toward(v, pts[i - 1], cut), toward(v, pts[(i + 1) % 3], cut)) for i, v in enumerate(pts)]
    fmt = lambda p: f"{p[0]:.2f} {p[1]:.2f}"
    d = f"M {fmt(corners[0][1])} "
    for start, end in (corners[1], corners[2], corners[0]):
        d += f"L {fmt(start)} A {RADIUS:.0f} {RADIUS:.0f} 0 0 1 {fmt(end)} "
    return d + "Z"


def main() -> None:
    (ICON / "Assets").mkdir(parents=True, exist_ok=True)
    (ICON / "Assets" / "play.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
        f'<path d="{play_path()}" fill="#FFFFFF"/></svg>\n')
    icon = {
        "fill": {"automatic-gradient": "extended-srgb:0.00000,0.53333,1.00000,1.00000"},
        "groups": [{
            "layers": [{"glass": True, "image-name": "play.svg", "name": "Play"}],
            "shadow": {"kind": "neutral", "opacity": 0.45},
            "translucency": {"enabled": True, "value": 0.2},
        }],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    (ICON / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")

    with tempfile.TemporaryDirectory() as out:
        subprocess.run(["xcrun", "actool", str(ICON), "--compile", out, "--platform", "macosx",
                        "--minimum-deployment-target", "11.0", "--app-icon", "AppIcon",
                        "--output-partial-info-plist", f"{out}/partial.plist"],
                       check=True, stdout=subprocess.DEVNULL)
        shutil.copy(f"{out}/AppIcon.icns", RES / "AppIcon.icns")
    print(f"wrote {ICON.relative_to(ROOT)} and {(RES / 'AppIcon.icns').relative_to(ROOT)}")


if __name__ == "__main__":
    main()
