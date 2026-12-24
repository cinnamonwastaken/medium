import SwiftUI

/// Which rows the start page shows, and in which order.
struct HomeOrderSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        SheetFrame(L("Startseite anordnen"), subtitle: L("Zieh die Reihen an ihren Platz."), width: 460) {
            VStack(alignment: .leading, spacing: 8) {
                List {
                    ForEach($store.homeOrder.entries) { $e in
                        HStack(spacing: 14) {
                            Icon("line.3.horizontal").foregroundStyle(.white).accessibilityHidden(true)
                            Text(e.section.title).font(.ui(15, .semibold)).opacity(e.shown ? 1 : 0.5)
                            Spacer()
                            Toggle(e.section.title, isOn: $e.shown).toggleStyle(PlainSwitchStyle())
                        }
                        .frame(height: 38)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets())
                        .accessibilityAction(named: Text("Nach oben")) { shift(e.section, -1) }
                        .accessibilityAction(named: Text("Nach unten")) { shift(e.section, 1) }
                    }
                    .onMove { store.homeOrder.entries.move(fromOffsets: $0, toOffset: $1); Haptics.snap() }
                }
                .listStyle(.plain).scrollContentBackground(.hidden).scrollDisabled(true)
                .environment(\.defaultMinListRowHeight, 38)
                .frame(height: CGFloat(store.homeOrder.entries.count) * 38 + 12)
                .padding(.horizontal, -9)   // the list's own margin
            }
        } footer: {
            Button("Zurücksetzen") { withAnimation(.smooth(duration: 0.3)) { store.homeOrder = HomeOrder() } }
                .buttonStyle(SoftButtonStyle()).disabled(store.homeOrder == HomeOrder())
            Button("Fertig") { dismiss() }.buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
        }
    }

    private func shift(_ s: HomeSection, _ by: Int) {
        guard let i = store.homeOrder.entries.firstIndex(where: { $0.section == s }), store.homeOrder.entries.indices.contains(i + by) else { return }
        store.homeOrder.entries.swapAt(i, i + by)
    }
}
