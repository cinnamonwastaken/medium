import Foundation

/// Where a visit to Steam's shop stands, read from the page's address alone: Medium never looks into the page and changes nothing in it.
/// The same rules stand in windows/Medium/Core/ShopStep.cs.
enum ShopStep: Int, CaseIterable, Comparable {
    case shop, cart, payment, done
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .shop: L("Shop")
        case .cart: L("Warenkorb")
        case .payment: L("Bezahlen")
        case .done: L("Fertig")
        }
    }

    /// A window that a page opened, as PayPal does: a purchase never steps back because of it.
    static func above(_ url: URL?, was: ShopStep) -> ShopStep { max(was, at(url, was: was)) }

    /// `was`: the step before. Signing in and help belong to whatever they interrupt, PayPal and banks to the payment.
    static func at(_ url: URL?, was: ShopStep) -> ShopStep {
        guard was != .done, let url, let host = url.host()?.lowercased() else { return was }
        let first = url.path().split(separator: "/").first.map(String.init) ?? ""
        switch host {
        case "store.steampowered.com":
            if first == "cart" { return .cart }
            return first == "login" || first == "join" ? was : .shop
        case "checkout.steampowered.com": return .payment
        case "steamcommunity.com": return .shop
        case _ where host.hasSuffix(".steampowered.com"): return was
        default: return was == .shop ? .shop : .payment
        }
    }
}
