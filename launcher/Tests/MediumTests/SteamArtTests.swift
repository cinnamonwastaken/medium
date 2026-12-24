import Testing
import Foundation
@testable import Medium

@Test func steamArtAnswerIsReadPerGame() throws {
    let json = #"""
    {"response":{"store_items":[
      {"id":10,"appid":10,"success":1,"assets":{"asset_url_format":"steam/apps/10/${FILENAME}?t=1","library_hero":"h/library_hero.jpg","header":"header.jpg","library_capsule":"p.jpg","small_capsule":"s.jpg"}},
      {"id":20,"appid":0,"success":15}]}}
    """#
    let r = try #require(SteamArt.parse(Data(json.utf8)))
    #expect(r[10]?.hero == "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/10/h/library_hero.jpg?t=1")
    #expect(r[10]?.portrait?.contains("p.jpg") == true && r[10]?.capsule?.contains("s.jpg") == true)
    #expect(r[20] == nil)
    #expect(SteamArt.parse(Data("offline".utf8)) == nil)
}
