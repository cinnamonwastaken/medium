import Foundation
import Testing
@testable import Medium

@Test func statsCountEveryGameOnceAndPreferSteamsTimes() {
    let now = Date.now, bottle = UUID()
    func game(_ name: String, app: Int? = nil, played: Date? = nil) -> Game {
        var g = Game(name: name, exePath: "/\(name).exe", bottleID: bottle)
        g.steamAppID = app; g.lastPlayed = played
        return g
    }
    func session(_ seconds: Double) -> PlaySession {
        PlaySession(date: now, seconds: seconds, averageFPS: 60, onePercentLow: 50, stutters: 0, curve: [], settings: nil)
    }
    let known = game("Known", app: 1), own = game("Own", played: now), new = game("New")
    let steam = [SteamApp(appID: 1, name: "Known", playtimeMinutes: 600), SteamApp(appID: 2, name: "Unplayed")]
    let s = PlayStats(games: [known, own, new], steam: steam, sessions: [known.id: [session(600)], own.id: [session(7200)]])
    #expect(s.minutes == 720)
    #expect(s.played.map(\.entry.name) == ["Known", "Own"])
    #expect(s.unplayed.map(\.name) == ["New", "Unplayed"])
    #expect(s.shares.map(\.store) == [.steam, nil])
}

/// An account that hides its playtime says nothing about which games were never started.
@Test func hiddenPlaytimeIsNotUnplayed() {
    #expect(PlayStats(games: [], steam: [SteamApp(appID: 1, name: "A")], sessions: [:]).unplayed.isEmpty)
}
