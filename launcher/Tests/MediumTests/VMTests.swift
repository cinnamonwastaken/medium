import Foundation
import Testing
@testable import Medium

@Test func guestPathOnlyInsideBottles() {
    let b = Paths.bottles
    #expect(VMLayout.guestPath(b.appending(path: "ABC/drive_c/Game/game.exe")) == "/mnt/bottles/ABC/drive_c/Game/game.exe")
    #expect(VMLayout.guestPath(b) == "/mnt/bottles")
    #expect(VMLayout.guestPath(URL(filePath: "/Applications/Game.exe")) == nil)
    // A sibling folder whose name only starts like "Bottles" is not inside it.
    #expect(VMLayout.guestPath(URL(filePath: b.path + "Extra/x.exe")) == nil)
}

@Test func wineCommandQuotesAndTranslates() throws {
    let bottle = Bottle(name: "Test")
    let exe = bottle.prefixURL.appending(path: "drive_c/It's a game/game.exe")
    let cmd = try VMManager.wineCommand([exe.path, "-windowed", "a b"], bottle: bottle, cwd: exe.deletingLastPathComponent())
    let prefix = "/mnt/bottles/\(bottle.id.uuidString)"
    #expect(cmd == "MEDIUM_CWD='\(prefix)/drive_c/It'\\''s a game' medium-wine '\(prefix)' '\(prefix)/drive_c/It'\\''s a game/game.exe' '-windowed' 'a b'")
    #expect(throws: VMError.self) { try VMManager.wineCommand(["/Users/x/game.exe"], bottle: bottle) }
    // Windows switches that start with a slash pass through unchanged.
    #expect(try VMManager.wineCommand(["/S", "/silent"], bottle: bottle) == "medium-wine '\(prefix)' '/S' '/silent'")
}
