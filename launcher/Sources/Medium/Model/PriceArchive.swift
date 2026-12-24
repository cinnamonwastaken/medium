import Foundation

/// The lowest price a game ever had, from CheapShark's open archive (dollars, all the shops it watches).
/// Only the game's Steam number is sent.
struct LowestPrice: Equatable, Sendable {
    var dollars: Double
    var regular: Double
    var date: Date
    /// Today's cheapest offer, through CheapShark: using its links is the one condition of its free archive.
    var offer: URL?

    /// 0…1 of the regular price: comparable in every currency.
    var share: Double { regular > 0 ? min(dollars / regular, 1) : 1 }

    enum Verdict: Equatable { case best, good, wait, rare }

    /// `now` = today's part of the regular price.
    func verdict(now: Double) -> Verdict {
        if share > 0.85 { return now < share + 0.03 && now < 1 ? .best : .rare }
        if now <= share + 0.05 { return .best }
        return now <= 0.5 || now - share <= 0.15 ? .good : .wait
    }

    /// `id` comes percent-encoded from CheapShark; anything else is not a deal.
    static func link(_ id: String) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "%-._~".contains($0)) }) else { return nil }
        return URL(string: "https://www.cheapshark.com/redirect?dealID=\(id)")
    }

    static func parse(_ data: Data) -> LowestPrice? {
        guard let r = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let low = r["cheapestPriceEver"] as? [String: Any],
              let price = (low["price"] as? String).flatMap(Double.init), let at = low["date"] as? Double, at > 0 else { return nil }
        // Steam's own regular price where it is listed, else the highest.
        let deals = r["deals"] as? [[String: Any]] ?? []
        func retail(_ d: [String: Any]) -> Double? { (d["retailPrice"] as? String).flatMap(Double.init) }
        guard let full = deals.first(where: { $0["storeID"] as? String == "1" }).flatMap(retail) ?? deals.compactMap(retail).max(), full > 0 else { return nil }
        let cheapest = deals.compactMap { d in (d["price"] as? String).flatMap(Double.init).map { (price: $0, id: d["dealID"] as? String) } }.min { $0.price < $1.price }
        return .init(dollars: price, regular: full, date: Date(timeIntervalSince1970: at), offer: cheapest?.id.flatMap(link))
    }
}

@MainActor enum PriceArchive {
    private static var known: [Int: LowestPrice] = [:]

    static func lowest(_ appID: Int) async -> LowestPrice? {
        if let k = known[appID] { return k }
        guard let list = await get("steamAppID=\(appID)"), let games = try? JSONSerialization.jsonObject(with: list) as? [[String: Any]],
              let id = games.first(where: { $0["steamAppID"] as? String == String(appID) })?["gameID"] as? String, Int(id) != nil,
              let data = await get("id=\(id)"), let low = LowestPrice.parse(data) else { return nil }
        known[appID] = low
        return low
    }

    private static func get(_ query: String) async -> Data? {
        guard let url = URL(string: "https://www.cheapshark.com/api/1.0/games?\(query)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("MediumGameLauncher/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, r) = try? await SteamWebAPI.privateSession.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
