import SwiftUI

/// Is this price a good one? Today's against the lowest ever.
struct PricePart: View {
    @Environment(LibraryStore.self) private var store
    @State private var refused = false
    var appID: Int
    var price: ShopItem.Price
    @State private var low: LowestPrice?

    var body: some View {
        let now = 1 - Double(price.discount) / 100
        VStack(alignment: .leading, spacing: 26) {
            if let low {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        PartTitle(title: title(low.verdict(now: now)))
                        Text("Bestpreis: \(PriceRegion.money(dollars: low.dollars)) im \(low.date.formatted(.dateTime.month(.wide).year())), alle Shops zusammen. Quelle: CheapShark").font(.ui(14)).foregroundStyle(QuietStyle())
                    }
                    PriceScale(best: low.share, now: now, today: price.text)
                    if let offer = low.offer, !store.family.isOn {
                        Button("Günstigstes Angebot auf CheapShark", icon: "arrow.up.forward") { Links.open(offer, "CheapShark") }.buttonStyle(SoftButtonStyle())
                    }
                }
                .transition(.opacity)
            }
            if !store.family.isOn { target }
        }
        .task(id: appID) {
            low = nil
            await Rates.refresh()
            let found = await PriceArchive.lowest(appID)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { low = found }
        }
    }

    private var target: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(refused ? L("macOS lässt Mitteilungen von Medium nicht zu. Du änderst das in den Systemeinstellungen unter Mitteilungen.") : L("Sag mir Bescheid ab")).font(.ui(14)).foregroundStyle(QuietStyle())
            ChoiceChips(selection: Binding { store.shop.targets[appID] ?? 0 } set: { v in
                Haptics.tick()
                store.shop.setTarget(v == 0 ? nil : v, for: appID)
                if v > 0 { Task { refused = !(await Shop.askToTell()) } }
            }, choices: [(0, L("Nie"))] + [25, 33, 50, 75].map { ($0, "−\($0) %") })
        }
    }

    private func title(_ v: LowestPrice.Verdict) -> String {
        switch v {
        case .best: L("So günstig wie nie oder fast nie")
        case .good: L("Guter Preis, war aber schon günstiger")
        case .wait: L("Warten lohnt sich, es war schon deutlich günstiger")
        case .rare: L("Kaum je im Angebot")
        }
    }
}

/// From nothing to the full price: today's above the line, the lowest below it, so the words never meet.
private struct PriceScale: View {
    var best: Double, now: Double
    var today: String

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            Capsule().fill(.white.opacity(0.14)).frame(height: 8).position(x: w / 2, y: 38)
            Capsule().fill(.white.opacity(0.4)).frame(width: max(8, w * now), height: 8).position(x: max(8, w * now) / 2, y: 38)
            mark(L("Heute \(today)"), at: now, w, y: 12)
            mark(L("Bestpreis \(percent(best))"), at: best, w, y: 64)
            Circle().fill(.white).frame(width: 18).position(x: knob(now, w), y: 38)
            Circle().fill(.green).frame(width: 12).position(x: knob(best, w), y: 38)
        }
        .frame(maxWidth: 620).frame(height: 76)
        .accessibilityElement(children: .combine)
    }

    private func knob(_ v: Double, _ w: CGFloat) -> CGFloat { min(max(w * v, 9), w - 9) }
    private func percent(_ v: Double) -> String { "−\(Int(((1 - v) * 100).rounded())) %" }

    private func mark(_ text: String, at v: Double, _ w: CGFloat, y: CGFloat) -> some View {
        let half: CGFloat = 90, x = min(max(w * v, half), max(w - half, half))
        return Text(text).font(.ui(14, .semibold)).monospacedDigit().lineLimit(1)
            .frame(width: half * 2, alignment: w * v < half ? .leading : w * v > w - half ? .trailing : .center).position(x: x, y: y)
    }
}
