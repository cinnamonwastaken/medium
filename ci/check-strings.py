#!/usr/bin/env python3
"""Checks Medium's English translation against the texts in the code (German is the source language).

The Swift compiler lists every localizable text; each must have an entry in en.lproj, no entry may be
left over, and both must use the same placeholders. --unwrapped also lists German-looking literals the
compiler does not treat as localizable (a String that should go through L("…")).
"""
import json, pathlib, plistlib, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "launcher/Sources/Medium"
EN = ROOT / "launcher/Resources/en.lproj/Localizable.strings"
SETUP = ROOT / "vm/guest/setup.sh"      # its step texts are looked up at run time
files = sorted(SRC.rglob("*.swift"))
# Sentry's kit is not at hand here: this holds the few parts that Reports.swift and Timing.swift call.
KIT = """
import Foundation
public enum SentryLevel: Sendable { case info, warning, error, fatal }
public class Breadcrumb { public var message: String?; public init(level: SentryLevel, category: String) {} }
public class SentryMessage { public init(formatted: String) {} }
public class Event { public var message: SentryMessage?; public var tags: [String: String]?; public var context: [String: [String: Any]]?; public var fingerprint: [String]?; public var exceptions: [Exception]?; public var debugMeta: [DebugMeta]?; public var releaseName: String?; public init(level: SentryLevel) {} }
public class Frame { public var package, function, imageAddress, instructionAddress: String?; public var inApp: NSNumber?; public init() {} }
public class SentryStacktrace { public init(frames: [Frame], registers: [String: String]) {} }
public class Exception { public var stacktrace: SentryStacktrace?; public init(value: String?, type: String?) {} }
public class DebugMeta { public var type, debugID, codeFile, imageAddress: String?; public init() {} }
public struct Log { public func info(_ s: String, attributes: [String: Any]) {} }
public enum SentrySDK { public static var isEnabled: Bool { false }; public static var logger: Log { Log() }; public static func addBreadcrumb(_ b: Breadcrumb) {}; public static func capture(event: Event) {}
    public static func startTransaction(transactionContext: TransactionContext, bindToScope: Bool) -> any Span { Clock() } }
public class TransactionContext { public init(name: String, operation: String) {} }
public enum SentrySpanStatus { case ok, internalError }
public protocol Span: AnyObject { var startTimestamp: Date? { get set }; var timestamp: Date? { get set }; func setTag(value: String, key: String); func removeData(key: String)
    func startChild(operation: String, description: String?) -> any Span; func finish(); func finish(status: SentrySpanStatus) }
class Clock: Span { var startTimestamp: Date?; var timestamp: Date?; func setTag(value: String, key: String) {}; func removeData(key: String) {}
    func startChild(operation: String, description: String?) -> any Span { self }; func finish() {}; func finish(status: SentrySpanStatus) {} }
"""
def without_kit():
    """CrashReports.swift up to the part that talks to Sentry, and the few names others use of the rest."""
    head = next(f for f in files if f.name == "CrashReports.swift").read_text().split("/// Sends them.")[0]
    head = head[:head.index("#if canImport")] + head[head.index("#endif") + 6:]
    return head + """enum CrashReports { static var wasAsked: Bool { false }; static var mayAsk: Bool { false }; static var version: String { "" }
        @MainActor static func choose(_ kinds: Set<ReportKind>, answered: Bool = true) {}; @MainActor static func follow() {}; @MainActor static func byHand(_ send: () -> Void) {}
        static func clean(_ text: String?, names: [String] = [], most: Int = 300) -> String? { text } }"""

def extract():
    """key -> [(file, line)] and the set of (file, line) that hold a localizable text."""
    with tempfile.TemporaryDirectory() as tmp:
        stand = pathlib.Path(tmp) / "CrashReports.swift"; stand.write_text(without_kit())
        kit = pathlib.Path(tmp) / "Kit.swift"; kit.write_text(KIT)
        sdk = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
        r = subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-module-name", "Sentry", "-emit-module", "-emit-module-path", tmp + "/Sentry.swiftmodule",
                            "-target", "arm64-apple-macos26.0", "-sdk", sdk, str(kit)], cwd=tmp, capture_output=True, text=True)
        if r.returncode: sys.exit(r.stderr)
        r = subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-parse-as-library", "-module-name", "Medium", "-I", tmp,
                            "-target", "arm64-apple-macos26.0", "-sdk", sdk, "-Onone", "-c", "-suppress-warnings", "-enable-batch-mode", "-j6",
                            "-emit-localized-strings", "-emit-localized-strings-path", tmp,
                            *(str(f) for f in files if f.name != "CrashReports.swift"), str(stand)], cwd=tmp, capture_output=True, text=True)
        if r.returncode: sys.exit(r.stderr)
        keys, lines = {}, set()
        for f in pathlib.Path(tmp).rglob("*.stringsdata"):
            d = json.loads(f.read_text())
            for e in d.get("tables", {}).get("Localizable", []):
                where = (pathlib.Path(d["source"]).name, e["location"]["startingLine"])
                keys.setdefault(e["key"], []).append(where); lines.add(where)
        return keys, lines

def placeholders(s):
    return sorted(re.sub(r"^%\d+\$", "%", p) for p in re.findall(r"%(?:\d+\$)?(?:lld|@|lf|d)", s))

keys, lines = extract()
for text in re.findall(r'^step \d+ "(.*)"', SETUP.read_text(), re.M): keys.setdefault(text, []).append(("setup.sh", 0))
keys = {k: v for k, v in keys.items() if re.search(r"[^\W\d_]", re.sub(r"%(lld|@|lf)", "", k))}

if "--keys" in sys.argv:
    print(json.dumps(sorted(keys), ensure_ascii=False, indent=0)); sys.exit()

if "--unwrapped" in sys.argv:
    german = re.compile(r"[äöüßÄÖÜ„“…]|\b(der|die|das|und|nicht|wird|ist|von|mit|für|Spiel\w*|Fehlt|Bereit|Steam\-\w+|Nativ|"
                        r"Aus|Aktiv|Gut|Nein|Unklar|Startet|Fehler|Hinweis|Laufzeit|Erfolge|Mehr|Status|Zuletzt|Energie|Flasche\w*|"
                        r"Automatisch|Gelockert|Unbekannt|Vorhanden|Beenden|Einrichtung|Installiert)\b")
    for f in files:
        for n, line in enumerate(f.read_text().splitlines(), 1):
            code = re.sub(r"(^|\s)//.*", "", line)
            hits = [s for s in re.findall(r'"((?:[^"\\]|\\.)*)"', code) if german.search(s)]
            if hits and (f.name, n) not in lines: print(f"{f.relative_to(SRC)}:{n}: {line.strip()[:230]}")

# plutil turns the .strings syntax into a plist (and rejects a broken file).
r = subprocess.run(["plutil", "-convert", "xml1", "-o", "-", str(EN)], capture_output=True)
if r.returncode: sys.exit(r.stdout.decode() + r.stderr.decode())
english = plistlib.loads(r.stdout)
missing = sorted(set(keys) - set(english)); unused = sorted(k for k in set(english) - set(keys) if re.search(r"[^\W\d_]", re.sub(r"%(lld|@|lf)", "", k)))   # quotation marks alone count too
wrong = [k for k in keys if k in english and placeholders(k) != placeholders(english[k])]
for name, items in (("missing", missing), ("unused", unused), ("placeholders differ", wrong)):
    for k in items: print(f"{name}: {k!r}", *(keys.get(k, [])[:1]))
if missing or unused or wrong: sys.exit(1)
print(f"strings ok: {len(keys)} texts, all in English")
