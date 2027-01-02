import AppKit
import UserNotifications

/// Messages of macOS that lead somewhere: a click opens the page they are about.
@MainActor enum Notices {
    enum Goal: Equatable {
        case freeGames, wishes, downloads, friends, game(UUID), steam(Int)

        var text: String {
            switch self {
            case .freeGames: "free"; case .wishes: "wishes"; case .downloads: "downloads"; case .friends: "friends"
            case .game(let id): "game/\(id.uuidString)"; case .steam(let id): "steam/\(id)"
            }
        }
        init?(_ s: String) {
            switch s {
            case "free": self = .freeGames; case "wishes": self = .wishes; case "downloads": self = .downloads; case "friends": self = .friends
            default:
                let p = s.split(separator: "/", maxSplits: 1).map(String.init)
                if p.count == 2, p[0] == "game", let id = UUID(uuidString: p[1]) { self = .game(id) }
                else if p.count == 2, p[0] == "steam", let id = Int(p[1]) { self = .steam(id) } else { return nil }
            }
        }
    }

    weak static var store: LibraryStore?
    weak static var nav: Navigation?
    static var openWindow: (() -> Void)?
    /// A click that started Medium: followed once the window is there.
    private static var waiting: Goal?

    /// Test copies keep quiet.
    private static var speaks: Bool { Bundle.main.bundleIdentifier != nil && ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil }

    static func send(_ id: String, _ title: String, _ text: String, to goal: Goal? = nil) async {
        guard speaks else { return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = text
        if let goal { c.userInfo = ["goal": goal.text] }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    /// macOS asks the user the first time only. False when they said no.
    @discardableResult static func allow() async -> Bool {
        guard speaks else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func ready(_ s: LibraryStore, _ n: Navigation, open: @escaping () -> Void) {
        store = s; nav = n; openWindow = open
        if let w = waiting { waiting = nil; follow(w) }
    }

    static func follow(_ goal: Goal) {
        guard let nav, let store else { waiting = goal; return }
        NSApp.activate()
        openWindow?()
        switch goal {
        case .freeGames: nav.shopPart = .free; nav.go(.shop)
        case .wishes: nav.go(.wishes)
        case .downloads: nav.go(.downloads)
        case .friends: nav.go(.friends)
        case .steam(let id): nav.open(steam: id)
        case .game(let id): if store.games.contains(where: { $0.id == id }) { nav.open(game: id) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var mayQuit = false

    func applicationWillFinishLaunching(_ n: Notification) {
        ArtworkCache.shared.restWhenAway()
        WindowKeys.start()
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
    }

    func application(_ app: NSApplication, open urls: [URL]) { Arrivals.shared.take(urls) }

    /// Without this macOS shows nothing while Medium is in front.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard r.actionIdentifier == UNNotificationDefaultActionIdentifier, let s = r.notification.request.content.userInfo["goal"] as? String else { return }
        await MainActor.run { if let g = Notices.Goal(s) { Notices.follow(g) } }
    }

    func applicationWillTerminate(_ n: Notification) { Updater.shared.leaving(); DiscordStatus.shared.end(); Notices.store?.care.letGo(); Notices.store?.playLog.count(next: nil); Notices.store?.playLog.save() }

    /// With its icon in the menu bar Medium stays when the window closes. Said outright: SwiftUI decided it differently from time to time.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let d = UserDefaults.standard
        return !(d.object(forKey: Preferences.Key.menuBar) == nil ? ProcessInfo.processInfo.environment["MEDIUM_QUIET"] == nil : d.bool(forKey: Preferences.Key.menuBar))
    }

    /// Without Medium nobody counts the time: while a child plays, closing it is up to the parents. Logging out goes on as ever.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = Notices.store else { return .terminateNow }
        let loggingOut = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        if !loggingOut, WindowKeys.asksFirst() { return .terminateCancel }
        let allowed = mayQuit
        mayQuit = false   // one PIN, one try
        guard !allowed, !loggingOut, store.family.isOn, let g = store.games.first(where: { store.isRunning($0.id) || store.launching.contains($0.id) }) else {
            return Leaving.shared.reply(store, silent: loggingOut)
        }
        Notices.openWindow?()
        store.asParent(store.entry(g)) { [weak self] in self?.mayQuit = true; NSApp.terminate(nil) }
        return .terminateCancel
    }
}
