import Foundation

/// Patch notes and announcements of a game, from Steam's public news (ISteamNews, no sign-in).
struct SteamNews: Identifiable, Hashable, Sendable {
    enum Block: Hashable, Sendable { case heading(String), text(AttributedString), point(AttributedString), picture(URL) }
    var id: String
    var title: String
    var date: Date
    /// Tagged as patch notes by the developer, not just an announcement.
    var isPatch: Bool
    var blocks: [Block]

    /// The first words, for a list.
    var summary: String {
        for b in blocks {
            switch b {
            case .text(let t), .point(let t):
                let s = String(t.characters)
                if s.count > 12 { return s }
            default: continue
            }
        }
        return ""
    }
    var picture: URL? { blocks.lazy.compactMap { if case .picture(let u) = $0 { u } else { nil } }.first }

    static func load(_ appID: Int) async -> [SteamNews]? {
        guard let url = URL(string: "https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=\(appID)&count=20&maxlength=0&feeds=steam_community_announcements"),
              let (data, resp) = try? await SteamWebAPI.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await Task.detached(priority: .userInitiated) { parse(data) }.value
    }

    static func parse(_ data: Data) -> [SteamNews] {
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((root?["appnews"] as? [String: Any])?["newsitems"] as? [[String: Any]] ?? []).compactMap { i in
            guard let id = i["gid"] as? String, let title = i["title"] as? String, let date = i["date"] as? Double, let body = i["contents"] as? String else { return nil }
            return SteamNews(id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines), date: Date(timeIntervalSince1970: date),
                             isPatch: (i["tags"] as? [String])?.contains("patchnotes") ?? false, blocks: blocks(body))
        }
        .sorted { $0.date > $1.date }
    }

    /// Steam's markup ([h1], [b], [list] …) as plain blocks. Unknown brackets stay text: "[WIP]" is no markup.
    static func blocks(_ source: String) -> [Block] {
        var out: [Block] = [], line = AttributedString(), kind = 0   // 0 text, 1 heading, 2 point
        var bold = 0, italic = 0, link: URL?
        func flush() {
            defer { line = AttributedString(); kind = 0 }
            var s = String(line.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { return }
            while let c = line.characters.first, c.isWhitespace { line.removeSubrange(line.startIndex..<line.index(afterCharacter: line.startIndex)) }
            if kind == 1 { out.append(.heading(s)); return }
            if kind == 0, let c = s.first, "-•*–".contains(c), s.dropFirst().first?.isWhitespace == true {
                s.removeFirst()
                line.removeSubrange(line.startIndex..<line.index(line.startIndex, offsetByCharacters: 1))
                while let c = line.characters.first, c.isWhitespace { line.removeSubrange(line.startIndex..<line.index(afterCharacter: line.startIndex)) }
                kind = 2
            }
            out.append(kind == 2 ? .point(line) : .text(line))
        }
        func add(_ s: Substring) {
            for (n, part) in s.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if n > 0 { let k = kind; flush(); if k == 1 { kind = 1 } }
                guard !part.isEmpty else { continue }
                var a = AttributedString(part)
                var look: InlinePresentationIntent = []
                if bold > 0 { look.insert(.stronglyEmphasized) }
                if italic > 0 { look.insert(.emphasized) }
                if !look.isEmpty { a.inlinePresentationIntent = look }
                if let link { a.link = link; a.underlineStyle = .single }
                line += a
            }
        }
        let text = source.replacing(/\u{02D0}\w+\u{02D0}/, with: "").replacing("\r", with: "")
            .replacing("&quot;", with: "\"").replacing("&#39;", with: "'").replacing("&lt;", with: "<").replacing("&gt;", with: ">").replacing("&amp;", with: "&")
        var at = text.startIndex
        // Between these tags stands an address, not text.
        var silent: (tag: Substring, from: String.Index)?
        for m in text.matches(of: /\[(\/?)(h[1-6]|p|b|i|u|s|strike|list|olist|\*|url|img|previewyoutube|video|spoiler|quote|code|table|tr|td|th|hr|noparse|c|carousel|dynamiclink)((?:=|\s)[^\]]*)?\]/) {
            let closes = !m.output.1.isEmpty, tag = m.output.2, extra = m.output.3 ?? ""
            if let s = silent {
                guard closes, s.tag == tag else { continue }
                if tag == "img" { picture(String(text[s.from..<m.range.lowerBound])) }
                silent = nil; at = m.range.upperBound
                continue
            }
            add(text[at..<m.range.lowerBound])
            at = m.range.upperBound
            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6": flush(); kind = closes ? 0 : 1
            case "*": flush(); kind = closes ? 0 : 2
            case "p":
                // Newer posts put a paragraph into every list item.
                if kind != 2 || !String(line.characters).trimmingCharacters(in: .whitespaces).isEmpty { flush() }
            case "list", "olist", "quote", "table", "tr", "hr", "carousel": flush()
            case "b": bold = max(bold + (closes ? -1 : 1), 0)
            case "i": italic = max(italic + (closes ? -1 : 1), 0)
            case "url": link = closes ? nil : web(extra)
            case "img", "previewyoutube", "video", "dynamiclink":
                guard !closes else { break }
                if tag == "img", let src = extra.firstMatch(of: /src="?([^"\s\]]+)/)?.output.1 { picture(String(src)) }
                silent = (tag, m.range.upperBound)
            default: break
            }
        }
        if silent == nil { add(text[at...]) }
        flush()
        return out

        func picture(_ s: String) {
            let full = s.trimmingCharacters(in: .whitespacesAndNewlines).replacing("{STEAM_CLAN_IMAGE}", with: "https://clan.fastly.steamstatic.com/images")
            if let u = URL(string: full), u.scheme == "https" { flush(); out.append(.picture(u)) }
        }
        func web(_ s: Substring) -> URL? {
            let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "= \""))
            return URL(string: t).flatMap { $0.scheme == "https" ? $0 : nil }
        }
    }
}
