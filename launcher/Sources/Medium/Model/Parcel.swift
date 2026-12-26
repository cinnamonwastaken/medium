import Foundation

/// What one person with Medium gives to another: a game, a collection, a look, or a case made for a friend's game.
/// It travels as a link or a small file in any chat. The link holds everything behind its #, which no browser sends to the page's server. Both editions read the same text
/// (windows/Medium/Core/Parcel.cs), so change both together. What arrives comes from a stranger: read with limits, never trusted.
struct Parcel: Equatable, Sendable, Identifiable {
    enum Kind: String, Sendable { case game, list, look, gift }
    struct Item: Hashable, Codable, Sendable {
        /// Steam's number, where the game has one.
        var id: Int?
        var name: String
    }
    var id: String { code }

    var kind: Kind
    /// Of a collection or a look.
    var title = ""
    var from = ""
    var note = ""
    var games: [Item] = []
    var design: CaseDesign?
    var shelf: Shelf?
    /// On a case made for a friend; never the user's own pictures, they are too large for a link.
    var stickers: [Sticker]?
    /// The paper it comes in; nil: from a Medium that did not ask.
    var wrapping: Wrapping?

    static let prefix = "MEDIUM1-"
    static let mostGames = 200, longNote = 240, longName = 40, longGame = 100
    static let mostText = 40_000
    private static let mostBytes = 200_000
    /// Shows the sleeve and hands it to Medium (docs/open).
    static let page = "https://cinnamonwastaken.github.io/medium/open/"

    private struct Wire: Codable {
        var kind: String
        var title: String?, from: String?, note: String?, design: String?, shelf: String?, stickers: String?
        /// The paper, and what sticks on it.
        var wrap: String?, on: String?
        var games: [Item]?
    }

    var code: String {
        func some(_ s: String, _ most: Int) -> String? { let t = Self.clean(s, most); return t.isEmpty ? nil : t }
        let w = Wire(kind: kind.rawValue, title: some(title, Self.longName), from: some(from, Self.longName), note: some(note, Self.longNote), design: design?.code, shelf: shelf?.code, stickers: stickers.map { Sticker.text($0.filter { !$0.isOwn }) },
                     wrap: wrapping?.code, on: wrapping.flatMap { w in let on = w.stickers.filter { !$0.isOwn }; return on.isEmpty ? nil : Sticker.text(on) },
                     games: games.isEmpty ? nil : games.prefix(Self.mostGames).map { Item(id: $0.id, name: Self.clean($0.name, Self.longGame)) })
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let plain = try? e.encode(w), let small = try? (plain as NSData).compressed(using: .zlib) as Data else { return "" }
        return Self.prefix + small.base64EncodedString().replacing("=", with: "").replacing("+", with: "-").replacing("/", with: "_")   // the kind that is safe in a link
    }

    enum Trouble: Error { case nothing, broken }

    /// Finds the code anywhere in what was pasted, a whole chat message too.
    static func read(_ text: String) throws(Trouble) -> Parcel {
        guard text.utf8.count <= mostText else { throw .nothing }
        guard let start = text.range(of: prefix)?.upperBound else {
            // The short code of a single design is a look as well.
            if let d = text.split(whereSeparator: \.isWhitespace).lazy.compactMap({ CaseDesign(code: String($0)) }).first { return Parcel(kind: .look, design: d) }
            throw .nothing
        }
        var code = String(text[start...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "+/-_".contains($0)) }).replacing("-", with: "+").replacing("_", with: "/")
        code += String(repeating: "=", count: (4 - code.count % 4) % 4)
        guard let small = Data(base64Encoded: code), let plain = try? (small as NSData).decompressed(using: .zlib) as Data, plain.count <= mostBytes,
              let w = try? JSONDecoder().decode(Wire.self, from: plain), let kind = Kind(rawValue: w.kind) else { throw .broken }
        var p = Parcel(kind: kind, title: clean(w.title, longName), from: clean(w.from, longName), note: clean(w.note, longNote))
        var seen: Set<Item> = []
        p.games = (w.games ?? []).prefix(mostGames).compactMap { g in
            let g = Item(id: g.id.flatMap { (1...Int(Int32.max)).contains($0) ? $0 : nil }, name: clean(g.name, longGame))
            return g.name.isEmpty || !seen.insert(g).inserted ? nil : g
        }
        p.design = w.design.flatMap(CaseDesign.init(code:)); p.shelf = w.shelf.flatMap(Shelf.init(code:))
        if kind == .gift { p.stickers = w.stickers.map { Sticker.read($0, own: false) } }
        p.wrapping = w.wrap.flatMap { Wrapping(code: $0, stickers: w.on ?? "") }
        let whole = switch kind {
        case .game: p.games.count == 1
        case .list: !p.games.isEmpty && !p.title.isEmpty
        case .look: p.design != nil
        case .gift: p.games.count == 1 && p.design != nil
        }
        guard whole else { throw .broken }
        return p
    }

    /// One line without anything that could turn or hide text.
    static func clean(_ s: String?, _ most: Int) -> String {
        let plain = String(String.UnicodeScalarView((s ?? "").unicodeScalars.map { u in
            switch u.properties.generalCategory { case .control, .lineSeparator, .paragraphSeparator: " "; default: u }
        }.filter { !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) }))
        return String(plain.split(separator: " ").joined(separator: " ").prefix(most)).trimmingCharacters(in: .whitespaces)
    }

    /// What goes into the chat: a line for people, then the link.
    @MainActor private var line: String {
        let who = Self.clean(from, Self.longName), what: String = switch kind {
        case .game: L("Ein Spiel für dich: \(games.first?.name ?? "")")
        case .list: L("Eine Sammlung für dich: \(title)")
        case .look: L("Ein Look für dein Medium: \(title)")
        case .gift: L("Ein Geschenk für dich.")
        }
        return what + (who.isEmpty ? "" : " – \(who)")
    }
    /// Browsers on Windows hand no longer links to a program, and chats cut them.
    var fitsLink: Bool { code.count <= 1800 }
    @MainActor var message: String { "\(line)\n\(Self.page)#\(code)" }
    @MainActor var text: String { "\(line)\n\(code)\n" }
    /// Without anything a file system minds.
    var fileName: String {
        let name = title.isEmpty ? games.first?.name ?? "" : title
        let plain = Self.clean(String(name.map { $0.isLetter || $0.isNumber || " -_'’&".contains($0) ? $0 : " " }), 60)
        return (kind == .gift || plain.isEmpty ? "Medium" : plain) + ".medium"
    }
    /// To drag into a chat.
    @MainActor func file() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "Medium-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appending(path: fileName)
        try Data(text.utf8).write(to: f)
        return f
    }
}

extension LibraryStore {
    /// The game as the user has it.
    func mine(_ i: Parcel.Item) -> CatalogEntry? {
        if let id = i.id {
            if let g = games.first(where: { $0.steamAppID == id }) { return entry(g) }
            return steamApp(id).map { entry($0) }
        }
        return (games.first { $0.name.compare(i.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }).map { entry($0) }
    }
    /// The same, or one to look at.
    func entry(_ i: Parcel.Item) -> CatalogEntry {
        if let e = mine(i) { return e }
        var e = CatalogEntry(SteamApp(appID: i.id ?? 0, name: i.name), detail: "", installed: false)
        e.owned = false
        if i.id == nil { e.appID = nil; e.id = "p\(i.name)" }
        return e
    }

    /// Makes the collection from what the user has; the rest goes on the wish list if they want that.
    func take(list p: Parcel, wishes: Bool) -> GameCollection.ID {
        let names = Set(collections.map(\.name))
        let name = LookTheme.free(p.title) { names.contains($0) }
        var c = GameCollection(name: name)
        for i in p.games {
            guard let e = mine(i) else { continue }
            if let g = game(of: e) { c.gameIDs.insert(g.id) } else { c.keys.insert(e.playKey) }
        }
        collections.append(c); save()
        if wishes { for id in p.games.filter({ mine($0) == nil }).compactMap(\.id).reversed() where !shop.isWished(id) { shop.toggleWish(id) } }
        return c.id
    }
}

extension CatalogEntry { var parcelItem: Parcel.Item { Parcel.Item(id: appID, name: name) } }
