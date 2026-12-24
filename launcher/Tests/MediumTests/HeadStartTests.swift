import Foundation
import Testing
@testable import Medium

@Suite(.serialized) struct HeadStartTests {
    /// The old switch keeps its meaning, and a choice made since goes before it.
    @Test func oldSwitchStaysOn() {
        let d = UserDefaults.standard, keys = [Preferences.Key.steamReady, Preferences.Key.steamHead], old = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { d.set(v, forKey: k) } }
        keys.forEach { d.removeObject(forKey: $0) }
        #expect(Preferences.steamHead == .page)
        d.set(true, forKey: Preferences.Key.steamReady)
        #expect(Preferences.steamHead == .always)
        d.set("never", forKey: Preferences.Key.steamHead)
        #expect(Preferences.steamHead == .never)
    }

    /// Needs Wine and a bottle of its own: MEDIUM_WINE_BOTTLE=<id> with CFFIXED_USER_HOME set to a test home.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEDIUM_WINE_BOTTLE"] != nil))
    func servicesDoNotBlockAndEnd() async throws {
        var b = Bottle(name: "t")
        b.id = try #require(UUID(uuidString: ProcessInfo.processInfo.environment["MEDIUM_WINE_BOTTLE"]!))
        func wine(_ url: URL, _ args: [String]) throws -> Process {
            let p = Process(); p.executableURL = url; p.arguments = args
            p.environment = ProcessInfo.processInfo.environment.merging(RosettaRuntime.environment(b)) { $1 }
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); return p
        }
        try wine(RosettaRuntime.wineserver, ["-p60"]).waitUntilExit()
        try wine(RosettaRuntime.wine, ["cmd", "/c", "exit"]).waitUntilExit()
        let waiting = WindowsProcess.all(in: b)
        #expect(!waiting.isEmpty && waiting.allSatisfy(\.isService))
        let busy = try wine(RosettaRuntime.wine, ["ping", "-n", "30", "127.0.0.1"])
        try await Task.sleep(for: .seconds(2))
        #expect(!RosettaRuntime.endWaiting(in: b)); #expect(busy.isRunning)   // in use: nothing ends
        busy.terminate()
        try await Task.sleep(for: .seconds(2))
        #expect(RosettaRuntime.endWaiting(in: b)); #expect(WindowsProcess.all(in: b).isEmpty)
        #expect(!RosettaRuntime.showsWindow(in: b))
    }
}
