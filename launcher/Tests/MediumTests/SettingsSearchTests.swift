import Foundation
import Testing
@testable import Medium

@MainActor struct SettingsSearchTests {
    /// Reads the pages' own code: every row with a fixed title is found, and nothing is found that no longer stands there.
    @Test func knowsEveryRow() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/Medium").standardized
        var there: Set<String> = []
        for f in ["Views/SettingsPages", "App/Accessible", "Views/CrashReportViews", "Views/UpdateViews"] {
            let text = try String(contentsOf: folder.appending(path: f + ".swift"), encoding: .utf8)
            for m in text.matches(of: /Settings(?:Row|Toggle|Choice|Link|Picker)\(title: (?:L\()?"([^"\\]+)"/) { there.insert(String(m.1)) }
        }
        #expect(there.count > 50)
        let source = try String(contentsOf: folder.appending(path: "Model/SettingsSearch.swift"), encoding: .utf8)
        let known = Set(source.matches(of: /r\(\.\w+, L\("([^"]+)"\)/).map { String($0.1) })
        #expect(there.subtracting(known).subtracting(SettingsSearch.passing).sorted() == [])
        let everywhere = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "Views"), includingPropertiesForKeys: nil).map { try String(contentsOf: $0, encoding: .utf8) }.joined()
            + String(contentsOf: folder.appending(path: "App/Accessible.swift"), encoding: .utf8)
        #expect(known.filter { !everywhere.contains("title: L(\"\($0)\")") }.sorted() == [])
    }

    @Test func findsByTitleAndOtherWords() {
        let all = SettingsSearch.all(nil), index = SearchIndex(all.map { .init(item: $0, title: $0.title, also: $0.also) })
        #expect(Set(all.map(\.id)).count == all.count)
        func first(_ t: String) -> [SettingEntry] { index.find(SearchName(t), limit: 12) }
        #expect(first("fps").contains { $0.row == L("Bildrate begrenzen") })
        #expect(first("sound").first?.page == .look)
        #expect(first("language").first?.page == .general)
        #expect(first("qqqqzz").isEmpty)
    }
}
