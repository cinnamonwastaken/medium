import Foundation
import Observation
#if canImport(SentrySwift)
import SentrySwift
#else
import Sentry
#endif

#if canImport(SentrySwift)
private typealias SentryPlace = SentrySwift.Frame
#else
private typealias SentryPlace = Sentry.Frame
#endif

/// A report that is put together, but not sent: either a yes given before sends it, or the user sees it and decides.
struct ReportDraft: Identifiable, Sendable {
    let id = UUID()
    /// What happened, in the user's language.
    var title: String
    var message: String
    var level: SentryLevel = .error
    var tags: [String: String]
    var more: [String: any Sendable] = [:]
    var group: [String]
    var crash: CrashNote?
    /// The same thing is not asked about twice a day.
    var key: String
    /// Only for the example: the number a report would carry.
    var number: String?

    /// Everything that would leave, line by line: what the question shows.
    var lines: [(name: String, text: String)] {
        let words: [(String, String)] = [
            ("error", L("Meldung")), ("place", L("Stelle im Programm")), ("round", L("Runde")), ("times", L("Zeiten")), ("code", L("Fehlercode")), ("cause", L("Vermutete Ursache")), ("app", L("Spiel")), ("steam", L("Steam-Nummer")), ("graphics", L("Grafik")),
            ("bits", L("Bauart")), ("engine", L("Engine")), ("anticheat", L("Anti-Cheat")), ("play", L("Einstellungen des Spiels")),
            ("log", L("Fehlerzeilen")), ("steps", L("Letzte Schritte")), ("chip", L("Chip")), ("ram", L("Arbeitsspeicher")), ("free", L("Freier Speicherplatz")), ("used", L("Mediums Speicher")), ("after", L("Medium offen seit")), ("hz", L("Bildschirm")), ("screens", L("Bildschirme")),
            ("power", L("Strom")), ("heat", L("Wärme")), ("way", L("Läuft mit")), ("wine", L("Wine und DXMT")), ("settings", L("Einstellungen")), ("discord", L("Nachricht bei Discord")),
        ]
        var out = [(L("Was"), message)]
        if let crash {
            out.append((L("Fehler"), crash.kind))
            out.append((L("Stelle im Programm"), crash.frames.prefix(6).map { "\($0.image) \($0.symbol ?? "+\($0.offset)")" }.joined(separator: "\n")))
        }
        for (key, name) in words {
            if let v = tags[key], !v.isEmpty { out.append((name, key == "hz" ? v + " Hz" : v)) }
            else if let v = more[key] { out.append((name, (v as? [String])?.joined(separator: "\n") ?? "\(v)")) }
        }
        out.append((L("Versionen"), "Medium \(crash?.version ?? CrashReports.version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"))
        out.append((L("Modell"), SystemInfo.sysctlString("hw.model") ?? ""))
        if let n = number ?? (key.isEmpty ? nil : ReportNumber.now) { out.append((L("Zufällige Nummer"), n)) }
        return out
    }
}

/// Tells reports of one Medium from those of others. Rolled only after a yes, made of nothing, gone with a no.
enum ReportNumber {
    private static let key = "reportNumber"
    static var now: String? { ReportKind.number.isOn ? UserDefaults.standard.string(forKey: key) : nil }
    /// Fits to the choice: one is there with a yes, none without.
    static func follow() {
        if !ReportKind.number.isOn { UserDefaults.standard.removeObject(forKey: key) }
        else if UserDefaults.standard.string(forKey: key) == nil { renew() }
    }
    static func renew() { UserDefaults.standard.set(UUID().uuidString.lowercased(), forKey: key) }
}

/// Something went wrong and no yes covers it: the user is asked then and there, and sees what is in the report.
@MainActor @Observable final class ReportOffer {
    static let shared = ReportOffer()
    private(set) var pending: ReportDraft?
    private var since = Date.distantPast

    nonisolated static let off = "reportOffersOff"
    private static let asked = "reportOffersAsked"
    static var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: off) }
        set { UserDefaults.standard.set(!newValue, forKey: off) }
    }

    func offer(_ d: ReportDraft) {
        guard CrashReports.mayAsk, Self.isOn, pending == nil else { return }
        let now = Date.now.timeIntervalSince1970
        var before = (UserDefaults.standard.dictionary(forKey: Self.asked) as? [String: Double] ?? [:]).filter { now - $0.value < 86_400 }
        guard before[d.key] == nil else { return }
        before[d.key] = now
        UserDefaults.standard.set(before, forKey: Self.asked)
        since = .now; pending = d
    }
    /// Half an hour later nobody knows any more what it was about.
    var isStale: Bool { since.timeIntervalSinceNow < -1800 }
    func drop() { pending = nil }
}

/// What macOS wrote down when Medium crashed. Only the kind of error and the places in the code are read;
/// for people who said no to crash reports, so that they can still send this one.
struct CrashNote: Sendable {
    struct Frame: Sendable { var image: String, uuid: String, base: UInt64, offset: UInt64, symbol: String? }
    var kind: String, version: String, frames: [Frame]

    init?(_ text: String, bundle: String) {
        func object(_ s: Substring) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] }
        guard let cut = text.firstIndex(of: "\n"), let head = object(text[..<cut]), head["bundleID"] as? String == bundle,
              let body = object(text[text.index(after: cut)...]), let threads = body["threads"] as? [[String: Any]], let images = body["usedImages"] as? [[String: Any]],
              let n = body["faultingThread"] as? Int, threads.indices.contains(n) else { return nil }
        let e = body["exception"] as? [String: Any]
        kind = [e?["type"], e?["signal"]].compactMap { $0 as? String }.joined(separator: " ")
        version = head["app_version"] as? String ?? "0"
        frames = (threads[n]["frames"] as? [[String: Any]] ?? []).prefix(60).compactMap { f in
            guard let i = f["imageIndex"] as? Int, images.indices.contains(i), let offset = f["imageOffset"] as? UInt64 else { return nil }
            return Frame(image: images[i]["name"] as? String ?? "?", uuid: images[i]["uuid"] as? String ?? "", base: images[i]["base"] as? UInt64 ?? 0, offset: offset, symbol: f["symbol"] as? String)
        }
        guard !frames.isEmpty else { return nil }
    }

    private static let looked = "reportCrashLooked"
    /// A crash since the last look.
    static func fresh() async -> CrashNote? {
        let now = Date.now, last = UserDefaults.standard.object(forKey: looked) as? Date
        UserDefaults.standard.set(now, forKey: looked)
        guard let last else { return nil }
        return await Task.detached {
            let folder = URL.libraryDirectory.appending(path: "Logs/DiagnosticReports")
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let new = files.filter { $0.lastPathComponent.hasPrefix("Medium-") && $0.pathExtension == "ips" }
                .compactMap { f in (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (f, $0) } }
                .filter { $0.1 > last }.sorted { $0.1 > $1.1 }
            for (f, _) in new.prefix(5) {
                if let t = try? String(contentsOf: f, encoding: .utf8), let c = CrashNote(t, bundle: UpdateInstall.identifier) { return c }
            }
            return nil
        }.value
    }

    /// The way Sentry writes a crash: oldest call first, and which file each place lies in, so names can be put to it.
    func fill(_ e: Event) {
        let x = Exception(value: kind, type: "Crash")
        x.stacktrace = SentryStacktrace(frames: frames.reversed().map { f in
            let s = SentryPlace()
            s.package = f.image; s.function = f.symbol; s.imageAddress = "0x" + String(f.base, radix: 16)
            s.instructionAddress = "0x" + String(f.base + f.offset, radix: 16); s.inApp = NSNumber(value: f.image == "Medium")
            return s
        }, registers: [:])
        e.exceptions = [x]
        var seen: Set<String> = []
        e.debugMeta = frames.filter { !$0.uuid.isEmpty && seen.insert($0.uuid).inserted }.map { f in
            let m = DebugMeta()
            m.type = "macho"; m.debugID = f.uuid; m.codeFile = f.image; m.imageAddress = "0x" + String(f.base, radix: 16)
            return m
        }
        e.releaseName = "medium-mac@" + version
    }
}
