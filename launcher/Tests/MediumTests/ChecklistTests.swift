import Foundation
import Testing
@testable import Medium

/// The round "Fix everything": small rules behind downloads, wishes, friends and marks.
struct ChecklistTests {
    @Test @MainActor func noticeGoalsSurvive() {
        let id = UUID()
        for g in [Notices.Goal.freeGames, .wishes, .downloads, .friends, .game(id), .steam(620)] { #expect(Notices.Goal(g.text) == g) }
        #expect(Notices.Goal("game/nonsense") == nil && Notices.Goal("") == nil)
    }

    @Test func targetWaitsForItsDiscount() {
        func item(_ cents: Int, _ discount: Int) -> ShopItem {
            var f = GameFacts(appID: 1); f.name = "X"
            return ShopItem(facts: f, price: .init(text: "\(cents)", cents: cents, before: nil, discount: discount, ends: nil))
        }
        var seen: [Int: Shop.Seen] = [:]
        let few = Shop.sales([item(700, 30)], &seen, targets: [1: 50]), enough = Shop.sales([item(500, 50)], &seen, targets: [1: 50])
        let again = Shop.sales([item(500, 50)], &seen, targets: [1: 50])
        #expect(few.isEmpty && enough.count == 1 && again.isEmpty)
    }

    @Test func friendsAreToldOnce() {
        func f(_ id: String, _ game: String?) -> SteamFriend { SteamFriend(id: id, name: id, avatar: nil, presence: game == nil ? .online : .playing, game: game, gameID: nil, lastSeen: nil) }
        let now = [f("a", "Hades"), f("b", "Portal"), f("c", nil)]
        #expect(FriendWatch.news(nil, now, watched: ["a"]).isEmpty)   // the first look tells nothing
        #expect(FriendWatch.news([:], now, watched: ["a", "c"]).map(\.id) == ["a"])
        #expect(FriendWatch.news(["a": "Hades"], now, watched: ["a"]).isEmpty)
        #expect(FriendWatch.news(["a": "Portal"], now, watched: ["a"]).count == 1)
    }

    @Test func oldFilesStillOpen() throws {
        let c = try JSONDecoder().decode(GameCollection.self, from: Data(#"{"id":"\#(UUID().uuidString)","name":"C","gameIDs":[]}"#.utf8))
        #expect(c.keys.isEmpty && c.count == 0)
        let old = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(#"{"games":[],"bottles":[],"collections":[]}"#.utf8))
        #expect(old.starred == nil)
        var marked = c; marked.keys = ["steam/620"]
        let snap = LibrarySnapshot(games: [], bottles: [], collections: [marked], starred: ["store/epic/x"])
        let back = try JSONDecoder().decode(LibrarySnapshot.self, from: JSONEncoder().encode(snap))
        #expect(back.starred == ["store/epic/x"] && back.collections.first?.keys == ["steam/620"])
        var t = Taste(); t.unwanted = [5]
        #expect(try JSONDecoder().decode(Taste.self, from: JSONEncoder().encode(t)).unwanted == [5])
        #expect(try JSONDecoder().decode(Taste.self, from: Data("{}".utf8)).unwanted.isEmpty)
    }

    @Test func gameKeepsItsVersions() throws {
        var g = Game(name: "X", exePath: "/x.exe", bottleID: UUID()); g.modsBuild = "77"
        let back = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(g))
        #expect(back.modsBuild == "77")
    }

    @Test func setupAnswers() {
        #expect([0, 194, 102].allSatisfy { LibraryStore.setupWorked($0) } && !LibraryStore.setupWorked(1))
        #expect(SteamAuth.isOffline(URLError(.notConnectedToInternet)))
    }

    @Test func installerFindsTheGame() {
        let c = URL(filePath: "/none/drive_c")
        let all = ["Games/Foo/unins000.exe", "Games/Foo/helper.exe", "Games/Foo/foo.exe", "Games/Foo/Engine/tool.exe"].map { c.appending(path: $0) }
        #expect(PEReader.likely(all, name: "foo_2.1").map(\.lastPathComponent) == ["foo.exe", "tool.exe"])
    }

    @Test func modsGoInAgainAfterAnUpdate() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: "mods-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        let game = root.appending(path: "game", directoryHint: .isDirectory), drop = root.appending(path: "M", directoryHint: .isDirectory)
        func put(_ t: String, _ u: URL) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(t.utf8).write(to: u) }
        func text() -> String? { try? String(contentsOf: game.appending(path: "a.txt"), encoding: .utf8) }
        try put("v1", game.appending(path: "a.txt")); try put("mod", drop.appending(path: "a.txt"))
        let f = ModFolder(game: game, home: root.appending(path: "home", directoryHint: .isDirectory), exeFolder: "")
        var m = try f.add(drop)
        try f.turnOn(m, others: []); m.isOn = true; try f.save([m])
        #expect(try f.placeAgain() == 0)
        try put("v2", game.appending(path: "a.txt"))
        #expect(try f.placeAgain() == 1)
        #expect(text() == "mod")
        try f.turnOff(m)
        #expect(text() == "v2")   // the new version, not the old one
    }

    @Test func argumentsWithQuotes() {
        #expect(GameLauncher.words(#"-conf "..\My Game\dos box.conf" -c exit"#) == ["-conf", #"..\My Game\dos box.conf"#, "-c", "exit"])
        #expect(GameLauncher.words(#"  -name="A B"  "" \"x"#) == ["-name=A B", "", "\"x"])
        #expect(GameLauncher.words("") == [])
    }

    @Test func steamIsNotItsGames() {
        func p(_ s: String) -> WindowsProcess { WindowsProcess(pid: 1, program: s, prefix: "/b", started: .now) }
        #expect(p(#"C:\Program Files (x86)\Steam\steam.exe"#).isSteam)
        #expect(p(#"C:\Program Files (x86)\Steam\bin\cef\cef.win64\steamwebhelper.exe"#).isSteam)
        #expect(!p(#"C:\Program Files (x86)\Steam\steamapps\common\Portal\hl2.exe"#).isSteam)
        #expect(!p(#"C:\Games\a.exe"#).isSteam)
    }
}
