#!/usr/bin/env python3
"""Writes Medium's app icon in every form it is needed in.

Design: a shiny disc on near-black whose hole is the play sign. Nothing else. The disc is drawn by ci/icon.swift.

  launcher/Resources/AppIcon.icon   source for the Mac (also opens in Xcode's Icon Composer)
  launcher/Resources/AppIcon.icns   fallback for builds without actool
  windows/Medium/Assets/medium.ico  the same picture for Windows
  android/app/src/main/res          foreground, background, one-colour version, notification
  mark.medium.svg                   the disc in one colour, for both icon folders
  build/dist/discord/medium-icon.png  a full square for places that cut the shape themselves

Run from the repo root: python3 ci/make-icon.py
"""
import json
import math
import pathlib
import shutil
import struct
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "launcher" / "Resources"
ICON = RES / "AppIcon.icon"
DROID = ROOT / "android/app/src/main/res"
RADIUS, HIGH, SOFT = 330.0, 250.0, 34.0   # the same as in ci/icon.swift


def mark(size: float, disc: float) -> str:
    """The disc as one path. The hole runs the other way round, so every fill rule leaves it open."""
    m, k = size / 2, disc / RADIUS
    w = HIGH * math.sqrt(3) / 2
    pts = [(-0.4 * w, -HIGH / 2), (-0.4 * w, HIGH / 2), (0.6 * w, 0.0)]   # against the clock
    cut = SOFT / math.tan(math.radians(30))
    at = lambda p: f"{m + p[0] * k:.2f} {m + p[1] * k:.2f}"

    def toward(p, q):
        dx, dy = q[0] - p[0], q[1] - p[1]
        n = math.hypot(dx, dy)
        return (p[0] + dx / n * cut, p[1] + dy / n * cut)

    d = f"M{m:.2f} {m - disc:.2f}A{disc:.2f} {disc:.2f} 0 1 1 {m:.2f} {m + disc:.2f}A{disc:.2f} {disc:.2f} 0 1 1 {m:.2f} {m - disc:.2f}Z"
    for i, v in enumerate(pts):
        d += f"{'L' if i else 'M'}{at(toward(v, pts[i - 1]))}A{SOFT * k:.2f} {SOFT * k:.2f} 0 0 0 {at(toward(v, pts[(i + 1) % 3]))}"
    return d + "Z"


def vector(dp: int, path: str) -> str:
    return (f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{dp}dp" android:height="{dp}dp" android:viewportWidth="{dp}" '
            f'android:viewportHeight="{dp}"><path android:fillColor="#FFFFFFFF" android:pathData="{path}"/></vector>\n')


def ico(pictures: list) -> bytes:
    head, at = struct.pack("<HHH", 0, 1, len(pictures)), 6 + 16 * len(pictures)
    for size, data in pictures:
        head += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), at)
        at += len(data)
    return head + b"".join(data for _, data in pictures)


def main() -> None:
    with tempfile.TemporaryDirectory() as t:
        out = pathlib.Path(t)
        subprocess.run(["swiftc", "-O", str(ROOT / "ci/icon.swift"), "-o", f"{t}/icon"], check=True)
        subprocess.run([f"{t}/icon", t], check=True)
        assets = ICON / "Assets"
        shutil.rmtree(assets, ignore_errors=True)
        assets.mkdir(parents=True)
        shutil.copy(out / "disc.png", assets / "disc.png")
        for p in ("launcher/Resources", "windows/Medium/Assets"): shutil.copy(out / "installer.png", ROOT / p / "disc.png")   # installer and welcome
        (ICON / "icon.json").write_text(json.dumps({
            "fill": {"linear-gradient": ["srgb:0.14118,0.14902,0.18431,1.00000", "srgb:0.04314,0.04706,0.06667,1.00000"]},
            "groups": [{
                "layers": [{"glass": False, "image-name": "disc.png", "name": "Disc", "position": {"scale": 1.12, "translation-in-points": [0, 0]}}],
                "shadow": {"kind": "neutral", "opacity": 0.6},
                "translucency": {"enabled": False, "value": 0.2},
            }],
            "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
        }, indent=2) + "\n")
        subprocess.run(["xcrun", "actool", str(ICON), "--compile", t, "--platform", "macosx", "--minimum-deployment-target", "11.0",
                        "--app-icon", "AppIcon", "--output-partial-info-plist", f"{t}/partial.plist"], check=True, stdout=subprocess.DEVNULL)
        shutil.copy(out / "AppIcon.icns", RES / "AppIcon.icns")
        # Windows gets what macOS drew, in its four sizes.
        pictures = []
        for size in (16, 32, 48, 256):
            subprocess.run(["sips", "-s", "format", "png", "-z", str(size), str(size), str(out / "AppIcon.icns"), "--out", f"{t}/{size}.png"], check=True, stdout=subprocess.DEVNULL)
            pictures.append((size, (out / f"{size}.png").read_bytes()))
        (ROOT / "windows/Medium/Assets/medium.ico").write_bytes(ico(pictures))
        (DROID / "drawable-nodpi").mkdir(exist_ok=True)
        shutil.copy(out / "android.png", DROID / "drawable-nodpi/ic_disc.png")
        (ROOT / "build/dist/discord").mkdir(parents=True, exist_ok=True)
        shutil.copy(out / "square.png", ROOT / "build/dist/discord/medium-icon.png")
    draw = DROID / "drawable"
    (draw / "ic_front.xml").unlink(missing_ok=True)
    (draw / "ic_back.xml").write_text('<shape xmlns:android="http://schemas.android.com/apk/res/android"><gradient android:startColor="#24262F" android:endColor="#0B0C11" android:angle="270"/></shape>\n')
    (draw / "ic_mono.xml").write_text(vector(108, mark(108, 27.8)))
    (draw / "ic_small.xml").write_text(vector(24, mark(24, 10.5)))
    (DROID / "mipmap-anydpi/ic_launcher.xml").write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@drawable/ic_back"/>'
                                                         '<foreground android:drawable="@drawable/ic_disc"/><monochrome android:drawable="@drawable/ic_mono"/></adaptive-icon>\n')
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="currentColor"><path d="{mark(256, 118)}"/></svg>\n'
    for folder in (RES / "Icons", ROOT / "windows/Medium/Assets/Icons"):
        (folder / "mark.medium.svg").write_text(svg)
    print("wrote the icon for Mac, Windows, Android and Discord")


if __name__ == "__main__":
    main()
