import Foundation
import Testing
@testable import Medium

@Suite struct WorkshopTests {
    private func root(_ json: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any] }
    private let answer = """
    {"response":{"total":61,"publishedfiledetails":[
     {"result":1,"publishedfileid":"123","title":"Better Boats","file_description":"[h1]Boats[/h1]\\r\\n[list][*]One[*]Two[/list][url=https://x.y]Link[/url][img]https://a.b/c.png[/img]","preview_url":"https://images.steamusercontent.com/ugc/1/A/","subscriptions":1200,"file_size":"2048","time_updated":1700000000,"tags":[{"tag":"boat","display_name":"Boat"}],"vote_data":{"votes_up":90,"votes_down":10},"num_children":2},
     {"result":1,"publishedfileid":"124","title":"Adults","content_descriptorids":[3]},
     {"result":9,"publishedfileid":"125","title":"Gone"},{"result":1,"publishedfileid":"x/../y","title":"Odd"}]}}
    """
    @Test func readsItems() throws {
        let p = Workshop.parse(root(answer)); #expect(p.total == 61 && p.items.count == 1)
        let i = try #require(p.items.first)
        #expect(i.title == "Better Boats" && i.subscribers == 1200 && i.bytes == 2048 && i.liked == 90 && i.tags == ["Boat"] && i.needsOthers)
        #expect(i.text == "Boats\n• One\n• Two\nLink"); #expect(i.picture?.absoluteString.hasPrefix("https://images.steamusercontent.com/ugc/1/A/?imw=640") == true)
        // What the user has can always be ended.
        #expect(Workshop.parse(root(answer), all: true).items.map(\.id) == ["123", "124"])
        #expect(Workshop.parse([:]).items.isEmpty)
    }
    @Test func picturesOnlyFromSteam() {
        #expect(Workshop.picture("https://evil.example/steamusercontent.com/a.png") == nil && Workshop.picture("http://images.steamusercontent.com/a") == nil && Workshop.picture(nil) == nil)
    }
}
