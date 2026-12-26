import Foundation

/// The country whose prices the shop shows, and dollars in its money.
enum PriceRegion {
    static let key = "priceCountry"

    /// Steam's own currency in each country it sells to in one the user knows; Steam bills all others in dollars.
    static let currencies: [String: String] = {
        var out: [String: String] = [:]
        // Steam counts in euros here, also where people pay with something else.
        for c in "AD AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IS IT LI LT LU LV MC MT NL PT RO SE SI SK SM".split(separator: " ") { out[String(c)] = "EUR" }
        for (c, m) in ["GB": "GBP", "CH": "CHF", "PL": "PLN", "NO": "NOK", "UA": "UAH", "US": "USD", "CA": "CAD", "MX": "MXN", "BR": "BRL", "CL": "CLP", "CO": "COP", "PE": "PEN",
                       "CR": "CRC", "UY": "UYU", "AU": "AUD", "NZ": "NZD", "JP": "JPY", "KR": "KRW", "CN": "CNY", "HK": "HKD", "TW": "TWD", "SG": "SGD", "MY": "MYR", "TH": "THB",
                       "ID": "IDR", "PH": "PHP", "VN": "VND", "IN": "INR", "KZ": "KZT", "IL": "ILS", "SA": "SAR", "AE": "AED", "QA": "QAR", "KW": "KWD", "ZA": "ZAR",
                       "TR": "USD", "AR": "USD"] { out[c] = m }
        return out
    }()

    /// The Mac's own country. Regions like "150" (Europe) are no countries.
    static var home: String { Locale.current.region.map(\.identifier).flatMap { $0.count == 2 ? $0 : nil } ?? "US" }
    /// The one the user chose, or the Mac's.
    static var country: String { UserDefaults.standard.string(forKey: key).flatMap { currencies[$0] == nil ? nil : $0 } ?? home }
    static var currency: String { currencies[country] ?? "USD" }

    static func name(_ country: String) -> String { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forRegionCode: country) ?? country }
    static var choices: [String] { currencies.keys.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } }

    /// Written as in the country itself, like Steam's own prices beside it: not in Medium's language.
    private static func style(_ currency: String) -> Locale {
        Locale(identifier: ["EUR": "de_DE", "GBP": "en_GB", "CHF": "de_CH", "PLN": "pl_PL", "NOK": "nb_NO", "UAH": "uk_UA", "BRL": "pt_BR"][currency] ?? "en_US")
    }

    /// "$9.99" as "≈ 9,34 €". Without a rate it stays dollars.
    static func money(dollars v: Double, currency: String = currency, rate: Double? = Rates.perDollar(currency)) -> String {
        guard currency != "USD", let rate else { return v.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) }
        return "≈ " + (v * rate).formatted(.currency(code: currency).locale(style(currency)))
    }
}

/// The European Central Bank's exchange rates, once a day. Nothing about the user goes along.
enum Rates {
    private struct Kept: Codable { var asked: Date; var perEuro: [String: Double] }
    private static let file = Paths.support.appending(path: "rates.json")
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: Kept? = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }

    nonisolated(unsafe) private static var failed = Date.distantPast

    static func perDollar(_ currency: String) -> Double? {
        lock.withLock { kept.flatMap { perDollar(currency, $0.perEuro) } }
    }

    static func perDollar(_ currency: String, _ perEuro: [String: Double]) -> Double? {
        guard let dollar = perEuro["USD"], dollar > 0, let own = currency == "EUR" ? 1 : perEuro[currency] else { return nil }
        return own / dollar
    }

    /// Before prices are shown. The last rates stay when the bank does not answer.
    static func refresh() async {
        guard PriceRegion.currency != "USD", lock.withLock({ (kept?.asked.timeIntervalSinceNow ?? -.infinity) < -12 * 3600 && failed.timeIntervalSinceNow < -600 }) else { return }
        let ask = URLRequest(url: URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!, timeoutInterval: 6)
        guard let (data, r) = try? await SteamWebAPI.privateSession.data(for: ask), (r as? HTTPURLResponse)?.statusCode == 200, let new = parse(data) else {
            // A bank that does not answer is not asked before every search. A search given up says nothing about it.
            if !Task.isCancelled { lock.withLock { failed = .now } }
            return
        }
        let k = Kept(asked: .now, perEuro: new)
        lock.withLock { kept = k }
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(k).write(to: file, options: .atomic)
    }

    static func parse(_ data: Data) -> [String: Double]? {
        var out: [String: Double] = [:]
        for m in String(decoding: data, as: UTF8.self).matches(of: /currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]/) {
            if let v = Double(m.2), v > 0 { out[String(m.1)] = v }
        }
        return out["USD"] == nil ? nil : out
    }
}
