#!/usr/bin/env python3
"""changelog.json is the only list of what is new: both apps show it, updates and GitHub take their words from it.

  ci/changelog.py           checks it (newest entry = the version being built, every icon there) and writes CHANGELOG.md
  ci/changelog.py en|de     the newest version's notes as plain text, for medium-update.json (Medium up to 1.10.0 shows these)
  ci/changelog.py news      the same as a list with icons and one sentence each; "in" names the editions it is for
"""
import json, pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
read = lambda p: (ROOT / p).read_text(encoding="utf-8")
versions = json.loads(read("changelog.json"))["versions"]

if sys.argv[1:] == ["news"]:
    short = lambda t: re.split(r"(?<=\.) (?=[A-ZÄÖÜ])", t)[0]
    print(json.dumps([{"icon": i["icon"], **{l: [i[l][0], short(i[l][1])] for l in ("en", "de")},
                       "in": [i["only"]] if i.get("only") else ["mac", "windows"] + (["android"] if i.get("phone", True) else [])} for i in versions[0]["items"]], ensure_ascii=False))
    sys.exit()

if len(sys.argv) > 1:
    where = {"mac": "Mac: ", "windows": "Windows: ", "android": "Android: "}
    print("\n".join(f"• {where.get(i.get('only'), '')}{i[sys.argv[1]][0]}: {i[sys.argv[1]][1]}" for i in versions[0]["items"]))
    sys.exit()

wrong = []
new = versions[0]["version"]
for name, pattern, path in (("Mac", r"<key>CFBundleShortVersionString</key><string>([\d.]+)<", "ci/build-app.sh"), ("Windows", r"<Version>([\d.]+)<", "windows/Medium/Medium.csproj")):
    v = re.search(pattern, read(path)).group(1)
    if v != new: wrong.append(f"Medium for {name} is {v}, but the newest entry in changelog.json is {new}: write down what is new")
order = [tuple(map(int, v["version"].split("."))) for v in versions]
if order != sorted(set(order), reverse=True): wrong.append("versions are not in order, newest first")
for v in versions:
    if not v["items"]: wrong.append(f"{v['version']} says nothing")
    for i in v["items"]:
        if i.get("only") not in (None, "mac", "windows", "android"): wrong.append(f"{v['version']}: only {i['only']}?")
        for l in ("en", "de"):
            if len(i.get(l, [])) != 2 or not all(i[l]): wrong.append(f"{v['version']}: {l} is missing in {i}")
        for on, d in (("mac", "launcher/Resources/Icons"), ("windows", "windows/Medium/Assets/Icons")):
            if i.get("only") in (None, on) and not (ROOT / d / (i["icon"] + ".svg")).exists(): wrong.append(f"{v['version']}: {d} has no {i['icon']}.svg")
if wrong: sys.exit("changelog.json: " + "\nchangelog.json: ".join(wrong))

text = "# What is new in Medium\n\nWritten by `ci/changelog.py` from `changelog.json`. The Android app counts its versions by itself; its news stand in the releases.\n"
for v in versions:
    text += f"\n## {v['version']} ({v['date']})\n\n"
    text += "".join(f"- **{i['en'][0]}**{ {'mac': ' (Mac)', 'windows': ' (Windows)', 'android': ' (Android)'}.get(i.get('only'), '')}: {i['en'][1]}{' _Thanks to everyone who reported this._' if i.get('reported') else ''}\n" for i in v["items"])
(ROOT / "CHANGELOG.md").write_text(text, encoding="utf-8")
print(f"changelog ok: {new}")
