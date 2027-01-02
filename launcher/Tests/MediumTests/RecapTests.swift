import Foundation
import Testing
@testable import Medium

private func achievement(_ id: String, _ at: Date?, unlocked: Bool = true) -> SteamAchievement {
    SteamAchievement(id: id, name: id, detail: "", share: 10, unlocked: at, isUnlocked: unlocked)
}

@Test func recapNeedsFiveMinutesOfPlayWithAKnownStart() {
    #expect(Recap.played(ran: 299) == nil)
    #expect(Recap.played(ran: 300) == 300)
    #expect(Recap.played(ran: .infinity) == nil)
    #expect(Recap.played(ran: 3600, paused: 3400) == nil)
    #expect(Recap.played(ran: 3600, paused: 600) == 3000)
}

@Test func recapIsNeverOlderThanTwelveHours() {
    let end = Date(timeIntervalSince1970: 1_000_000), card = Recap(game: UUID(), ended: end, seconds: 600)
    #expect(!card.isStale(end.addingTimeInterval(12 * 3600)))
    #expect(card.isStale(end.addingTimeInterval(12 * 3600 + 1)))
    #expect(card.isSmall)
    #expect(card.minutes == 10)
}

@Test func recapShowsOnlyThisRoundsAchievementsNewestFirst() {
    let start = Date(timeIntervalSince1970: 1_000_000.7)
    let list = [achievement("before", start.addingTimeInterval(-2)), achievement("sameSecond", Date(timeIntervalSince1970: 1_000_000)),
                achievement("later", start.addingTimeInterval(500)), achievement("locked", nil, unlocked: false), achievement("unknownWhen", nil)]
    #expect(Recap.unlocked(list, since: start).map(\.id) == ["later", "sameSecond"])
}

@Test func recapTakesTheNewestMeasurementOfTheRound() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    func session(_ offset: TimeInterval) -> PlaySession {
        PlaySession(date: start.addingTimeInterval(offset), seconds: 100, averageFPS: 60, onePercentLow: 50, stutters: 0, curve: [], settings: nil)
    }
    #expect(Recap.measured([session(-3600)], since: start) == nil)
    #expect(Recap.measured([session(-3600), session(-30), session(200)], since: start)?.date == start.addingTimeInterval(200))
}

@Test func pausesAddUp() {
    let t = Date(timeIntervalSince1970: 0)
    var p = Pauses()
    p.begin(t); p.begin(t.addingTimeInterval(5)); p.end(t.addingTimeInterval(10))
    #expect(p.length(t.addingTimeInterval(100)) == 10)
    p.begin(t.addingTimeInterval(100))
    #expect(p.length(t.addingTimeInterval(130)) == 40)
}

@Test func pictureFoldersTakeAnyGameName() {
    #expect(GameShots.folderName("Portal 2") == "Portal 2")
    #expect(GameShots.folderName("Half/Life: Alyx") == "Half Life  Alyx")
    #expect(GameShots.folderName("..secret") == "secret")
    #expect(GameShots.folderName("/:.") == "Spiel")
    #expect(GameShots.folderName(String(repeating: "a", count: 200)).count == 80)
}

@Test func invitationIsSteamsLobbyCode() {
    #expect(SteamWebAPI.invitation(app: 620, lobby: "1097752") == "[lobbyinvite appid=620 lobbyid=1097752][/lobbyinvite]")
}

@Test func invitingIsExplainedThreeTimes() {
    #expect(InviteHint.shows(seen: 2, canInvite: true, quickMenu: true, mini: false))
    #expect(!InviteHint.shows(seen: 3, canInvite: true, quickMenu: true, mini: false))
    #expect(!InviteHint.shows(seen: 0, canInvite: false, quickMenu: true, mini: false))
    #expect(!InviteHint.shows(seen: 0, canInvite: true, quickMenu: false, mini: false))
    #expect(!InviteHint.shows(seen: 0, canInvite: true, quickMenu: true, mini: true))
}
