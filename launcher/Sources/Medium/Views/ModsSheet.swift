import SwiftUI
import UniformTypeIdentifiers

/// Mods of one game: drop a file, switch it on or off.
struct ModsSheet: View {
    @Environment(LibraryStore.self) private var store
    var game: Game
    @State private var mods: [GameMod] = []
    @State private var busy = false
    @State private var problem: String?
    @State private var over = false
    @State private var choosing = false

    var body: some View {
        let running = store.isRunning(game.id)
        SheetFrame("Mods", subtitle: game.name, width: 560, height: 440, showsFooter: mods.contains(where: \.isOn)) {
            VStack(alignment: .leading, spacing: 22) {
                Button { choosing = true } label: {
                    VStack(spacing: 8) {
                        Icon("tray.and.arrow.down").font(.system(size: 26))
                        Text("Mod hierher ziehen").font(.ui(16, .semibold))
                        Text("Ordner, ZIP, 7z, RAR oder einzelne Dateien").font(.ui(13)).foregroundStyle(QuietStyle())
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 26)
                    .background(.white.opacity(over ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle()).keyStop(corner: 18)
                }
                .buttonStyle(.plain)
                .overlay { if busy { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(14) } }
                if let problem { Callout(text: problem, symbol: "exclamationmark.triangle", tint: .orange) }
                if running { Text("Beende das Spiel, um Mods zu ändern.").font(.ui(14)).foregroundStyle(QuietStyle()) }
                if !mods.isEmpty { VStack(spacing: 6) { ForEach(mods) { row($0) } } }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nimm Mods nur von Seiten, denen du vertraust: Sie laufen wie jedes andere Programm.")
                    if store.playsOnline(game) { Text("In Online-Spielen können Mods zu einer Sperre führen.") }
                }
                .font(.ui(13)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
            }
            .disabled(busy || running)
            .dropDestination(for: URL.self) { urls, _ in guard !busy, !running else { return false }; add(urls); return true } isTargeted: { over = $0 }
        } footer: {
            Button("Alle ausschalten") { let updated = store.isUpdatedSinceMods(game); change { f, list in for i in list.indices where list[i].isOn { try f.turnOff(list[i], updated: updated); list[i].isOn = false } } }
                .buttonStyle(SoftButtonStyle()).disabled(busy || running).help("Das Spiel ist danach wieder wie vorher")
        }
        .modifier(ModPick(isPresented: $choosing, add: add))
        .task { if let f = found() { mods = f.read() } }
    }

    /// The game's folder, with a list that can be read; else says why not.
    private func found() -> ModFolder? {
        guard let f = store.modFolder(game) else { problem = L("Medium findet den Spielordner nicht."); return nil }
        guard !f.isDamaged else { problem = L("Die Liste der Mods ist beschädigt. Medium ändert deshalb nichts."); return nil }
        return f
    }

    private func row(_ m: GameMod) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.ui(15, .semibold))
                Text(m.place.isEmpty ? L("Im Spielordner") : m.place).font(.ui(13)).foregroundStyle(QuietStyle()).truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            ArtCircleButton(title: L("In den Papierkorb"), systemImage: "trash") { let updated = store.isUpdatedSinceMods(game); change { f, list in try f.remove(m, updated: updated); list.removeAll { $0.id == m.id } } }
            Toggle(m.name, isOn: Binding { m.isOn } set: { on in
                let updated = store.isUpdatedSinceMods(game)
                change { f, list in
                    guard let i = list.firstIndex(where: { $0.id == m.id }) else { return }
                    if on { try f.turnOn(m, others: list) } else { try f.turnOff(m, updated: updated) }
                    list[i].isOn = on; list[i].comesBack = nil
                }
            })
            .toggleStyle(PlainSwitchStyle())
        }
        .padding(.vertical, 6)
    }

    private func add(_ urls: [URL]) {
        change { f, list in
            for u in urls {
                let open = u.startAccessingSecurityScopedResource()
                defer { if open { u.stopAccessingSecurityScopedResource() } }
                var m = try f.add(u)
                list.insert(m, at: 0)
                try f.save(list)   // the copy is there, whatever comes next
                try f.turnOn(m, others: list); m.isOn = true; list[0] = m
            }
        }
    }

    /// One change at a time, away from the main thread; the list is saved even when something went wrong half way.
    private func change(_ work: @escaping @Sendable (ModFolder, inout [GameMod]) throws -> Void) {
        guard let f = found() else { return }
        let before = f.read()   // the folder may have been away when the sheet opened
        busy = true; problem = nil
        Task {
            let (list, error) = await Task.detached {
                var list = before
                do { try work(f, &list); try f.save(list); return (list, nil as String?) }
                catch { try? f.save(list); return (list, error.localizedDescription) }
            }.value
            await store.updateLoaders(game, f, before: before, after: list)
            withAnimation(.smooth(duration: 0.25)) { mods = list }
            problem = error; busy = false
        }
    }
}

/// Several at once with the mouse; one at a time from the sofa.
private struct ModPick: ViewModifier {
    @Binding var isPresented: Bool
    var add: ([URL]) -> Void
    func body(content: Content) -> some View {
        if Couch.shared.on, ControllerMonitor.hasPad {
            content.picksFile(isPresented: $isPresented, kinds: ["zip", "7z", "rar", "pak", "dll", "asi", "ini"], folders: true, title: L("Mod hinzufügen")) { add([$0]) }
        } else {
            content.fileImporter(isPresented: $isPresented, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { r in if case .success(let u) = r { add(u) } }
        }
    }
}
