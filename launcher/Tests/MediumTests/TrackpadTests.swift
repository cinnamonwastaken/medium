import Foundation
import Testing
@testable import Medium

private func game(_ name: String = "G", engine: GameEngine = .other, _ mode: TrackpadMode = TrackpadMode(preset: .auto)) -> Game {
    var g = Game(name: name, exePath: "/x/My-Game.exe", bottleID: UUID())
    g.analysis = ExeAnalysis(exe: g.exePath, graphics: [.d3d11], engine: engine)
    g.trackpad = mode
    return g
}

private func details(_ text: String, _ genres: String...) -> SteamStoreDetails {
    SteamStoreDetails(shortDescription: text, developers: [], releaseDate: nil, windowsRequirements: "", categories: [], genres: genres, nativeMac: false)
}

@Test func trackpadModeReadsOldAndOddFiles() throws {
    func read(_ s: String) throws -> TrackpadMode { try JSONDecoder().decode(TrackpadMode.self, from: Data(s.utf8)) }
    #expect(try read("{}") == TrackpadMode())
    #expect(try read(#"{"preset":"hologram","speed":"fast","look":"sideways","extra":1}"#) == TrackpadMode())
    let m = TrackpadMode(preset: .camera, look: .move, speed: 1.5, keys: ["left": 3])
    #expect(try JSONDecoder().decode(TrackpadMode.self, from: JSONEncoder().encode(m)) == m)
    #expect(try read(#"{"preset":"camera","speed":900,"keys":{"left":4000}}"#).layout?.text.contains("speed=4.00\n") == true)
}

@Test func trackpadFileHasEveryKey() {
    #expect(TrackpadMode(preset: .camera).layout?.text == """
    look=hold
    speed=1.00
    smooth=1
    wheel=steps
    pinch=wheel
    threefinger=off
    leftkey=58
    rightkey=17
    middlekey=

    """)
    #expect(TrackpadMode(preset: .strategy).layout?.text.contains("threefinger=middle\nleftkey=\n") == true)
    #expect(TrackpadMode().layout == nil)
}

@Test func aKeyDoesOneThing() {
    var m = TrackpadMode(preset: .shooter)
    m.setKey(17, for: .left)
    #expect(m.layout?.keys == [.left: 17])
    m.setKey(nil, for: .left)
    #expect(m.layout?.keys.isEmpty == true)
}

@Test func suggestionsFitTheGame() {
    func pick(_ g: Game, _ d: SteamStoreDetails?) -> TrackpadMode.Preset { g.trackpad.resolved(for: g, details: d).preset }
    #expect(pick(game(), details("A fast first-person shooter.", "Action")) == .shooter)
    #expect(pick(game(), details("Ein Ego-Shooter in der Zukunft.", "Action", "Indie")) == .shooter)
    #expect(pick(game(), details("A third-person shooter with friends.", "Action")) == .camera)
    #expect(pick(game(), details("A top-down shooter.", "Action", "Indie")) == .pointer)
    #expect(pick(game(), details("Ein episches Abenteuer.", "Rollenspiel")) == .camera)
    #expect(pick(game(), details("Build an empire.", "Strategy")) == .strategy)
    #expect(pick(game(), details("Baue eine Stadt.", "Simulationen", "Strategie")) == .strategy)
    #expect(pick(game(), details("A roguelike deckbuilder.", "Strategy", "Indie")) == .pointer)
    #expect(pick(game(engine: .unreal), nil) == .camera)
    #expect(pick(game(engine: .source), nil) == .shooter)
    #expect(pick(game(), nil) == .pointer)
    // A chosen layout and the user's changes stay.
    #expect(pick(game(engine: .source, TrackpadMode(preset: .camera)), nil) == .camera)
    #expect(game(engine: .source, TrackpadMode(preset: .auto, speed: 2)).trackpad.resolved(for: game(engine: .source), details: nil).speed == 2)
}

@Test func trackpadFileComesAndGoes() async throws {
    let bottle = Bottle(name: "t")
    defer { try? FileManager.default.removeItem(at: bottle.prefixURL) }
    let url = TrackpadMode.file(for: "My-Game.exe", in: bottle)
    #expect(url.path.hasSuffix("/drive_c/medium/trackpad/my-game.exe.conf"))
    await TrackpadMode(preset: .pointer).writeAndWait(for: "My-Game.exe", in: bottle)
    #expect(try String(contentsOf: url, encoding: .utf8) == TrackpadMode(preset: .pointer).layout?.text)
    await TrackpadMode().writeAndWait(for: "My-Game.exe", in: bottle)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}
