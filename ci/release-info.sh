#!/usr/bin/env bash
# medium-update.json for a release: what Medium's own update looks at.   ci/release-info.sh ["notes in English" "notes in German"]
# Without notes it takes those of the newest version in changelog.json.
# Reads versions from the sources and sizes and checksums from build/dist. Upload it together with the packages.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 -I - "$ROOT" "${1:-$("$ROOT/ci/changelog.py" en)}" "${2:-$("$ROOT/ci/changelog.py" de)}" "$("$ROOT/ci/changelog.py" news)" <<'PY'
import hashlib, json, os, re, sys
root, en, de, news = sys.argv[1:]; dist = os.path.join(root, "build/dist")
read = lambda p: open(os.path.join(root, p), encoding="utf-8").read()
one = lambda pattern, text: re.search(pattern, text).group(1)
app = read("ci/build-app.sh")
plist = lambda key: one(rf"<key>{key}</key><string>([\d.]+)</string>", app)
gradle = read("android/app/build.gradle.kts")
def part(name, **more):
    p = os.path.join(dist, name); data = open(p, "rb").read()
    return {**more, "file": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}
out = {"format": 1, "notes": {"en": en, "de": de}, "news": json.loads(news),
       "mac": part("Medium.dmg", version=plist("CFBundleShortVersionString"), minimum=plist("LSMinimumSystemVersion")),
       "windows": part("Medium-Windows.zip", version=one(r"<Version>([\d.]+)</Version>", read("windows/Medium/Medium.csproj"))),
       "android": part("Medium-Android.apk", version=one(r'versionName = "([\d.]+)"', gradle), code=int(one(r"versionCode = (\d+)", gradle)))}
assert out["mac"]["version"] == out["windows"]["version"], "Mac and Windows have different versions"
open(os.path.join(dist, "medium-update.json"), "w", encoding="utf-8").write(json.dumps(out, ensure_ascii=False, indent=1) + "\n")
print(json.dumps(out, ensure_ascii=False, indent=1))
PY
