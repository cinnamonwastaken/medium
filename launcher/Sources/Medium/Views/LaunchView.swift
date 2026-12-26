import SwiftUI

/// The moment between Play and the game: the case comes to the middle, its disc slides in, and the game's
/// art opens over the whole window until the game is there. Esc, B or a click put it away; the start goes on.
struct LaunchView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.lessMotion) private var reduceMotion
    var game: Game
    /// Where the case stood when Play was pressed.
    var from: DiscHandover.Disc?
    var close: () -> Void

    @State private var centred = false
    @State private var closed = false
    @State private var open = false
    @State private var face: CGImage?
    @State private var print: CGImage?
    @State private var art: NSImage?
    @State private var logo: NSImage?
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { g in
            let height = min(g.size.height * 0.46, 420), width = height * 2 / 3
            let middle = CGPoint(x: g.size.width / 2, y: g.size.height * 0.46)
            let start = centred ? nil : from?.frame
            ZStack {
                Color.black.opacity(centred || reduceMotion ? 1 : 0)
                if let art {
                    // Opens out of the case.
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: g.size.width, height: g.size.height)
                        .scaleEffect(open || reduceMotion ? 1 : 1.12)
                        .overlay { LinearGradient(colors: [.clear, .black.opacity(0.15), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom) }
                        .mask {
                            RoundedRectangle(cornerRadius: open || reduceMotion ? 0 : 16, style: .continuous)
                                .frame(width: open || reduceMotion ? g.size.width : width, height: open || reduceMotion ? g.size.height : height)
                                .position(open || reduceMotion ? CGPoint(x: g.size.width / 2, y: g.size.height / 2) : middle)
                        }
                        .opacity(open ? 1 : 0)
                }
                if !reduceMotion {
                    CaseFace(image: face, height: height)
                        .background {
                            if let print {
                                CaseDisc(print: print, way: width * DiscHandover.pageSlide, rolls: false, phase: from?.phase ?? 0, isIn: closed, style: Designs.shared.of(store.entry(game)).disc)
                                    .frame(width: width * 0.94, height: width * 0.94)
                            }
                        }
                        .scaleEffect(start.map { $0.width / width } ?? (open ? 1.16 : 1))
                        .position(start.map { CGPoint(x: $0.midX, y: $0.midY) } ?? middle)
                        .opacity(open || (from == nil && !centred) ? 0 : 1)
                }
                VStack(spacing: 18) {
                    if let logo {
                        Image(nsImage: logo).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 420, maxHeight: 130).shadow(color: .black.opacity(0.4), radius: 18)
                    } else {
                        Text(game.name).font(.ui(46, .bold)).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small).tint(.white)
                        Text(note).font(.ui(16)).foregroundStyle(.white.opacity(0.85)).contentTransition(.opacity)
                    }
                    if store.slowStarts.contains(game.id) {
                        HStack(spacing: 12) {
                            if !store.family.isOn { Button("Steam zeigen") { Couch.shared.steamAsks = true; Task { await store.showSteam(for: game.id) }; close() }.buttonStyle(PrimaryCapsuleButtonStyle()) }
                            Button("Start abbrechen") { store.cancelStart(game.id); close() }.buttonStyle(SoftButtonStyle())
                        }
                        .transition(.opacity)
                        if ControllerMonitor.hasPad {
                            HStack(spacing: 26) {
                                if !store.family.isOn { PadHint(key: .confirm, text: L("Steam zeigen")) }
                                PadHint(key: .mark, text: L("Start abbrechen"))
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, 60).padding(.bottom, max(g.size.height * 0.09, 44))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(.smooth(duration: 0.3), value: store.slowStarts)
                .opacity(open ? 1 : 0).offset(y: open || reduceMotion ? 0 : 20)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { close() }
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress { k in
            if k.key == .escape { close(); return .handled }
            return store.slowStarts.contains(game.id) ? .ignored : .handled   // the two buttons take the keys then
        }
        .onExitCommand { close() }
        .onAppear { focused = true; takePad() }
        .onChange(of: store.slowStarts) { takePad() }
        .onDisappear { PadInput.shared.overlay = nil }
        .task { await run() }
        .accessibilityElement(children: store.slowStarts.contains(game.id) ? .contain : .ignore)
        .accessibilityLabel(L("\(game.name) startet"))
        .accessibilityAction(.escape) { close() }
    }

    /// With two buttons on the page: A shows Steam, X gives up, B goes back as always.
    private func takePad() {
        PadInput.shared.overlay = { press in
            if press == .back { close(); return }
            guard store.slowStarts.contains(game.id) else { return }
            if press == .mark { store.cancelStart(game.id); close(); return }
            if press == .confirm, !store.family.isOn { Couch.shared.steamAsks = true; Task { await store.showSteam(for: game.id) }; close() }
        }
    }

    private var note: String {
        if store.isRunning(game.id) { return L("Läuft") }
        if store.steamSettingUp { return L("Steam richtet sich ein. Das dauert beim ersten Mal ein paar Minuten.") }
        if store.slowStarts.contains(game.id) { return L("Steam antwortet noch nicht. Oft wartet dort eine Frage, zum Beispiel zu Spielständen.") }
        return L("Startet …")
    }

    private func run() async {
        let entry = store.entry(game), pictures = CoverPictures.shared
        face = [480, 360, 240].lazy.compactMap { pictures[CoverPictures.key(entry, $0)] }.first ?? pictures.preview(entry)
        print = from?.print
        async let assets = SteamArt.assets(entry.art)
        if !reduceMotion { withAnimation(.smooth(duration: 0.55)) { centred = true } }
        if face == nil { await pictures.load(entry, 480); face = pictures[CoverPictures.key(entry, 480)] }
        let found = await assets, cache = ArtworkCache.shared
        async let big = cache.first(of: found.hero + found.header + found.portrait, .hero)
        async let mark = cache.first(of: found.logo, .logo)
        do {
            if !reduceMotion {
                try await Task.sleep(for: .milliseconds(560))
                closed = true
                try await Task.sleep(for: .milliseconds(430))
                Haptics.thump()
                try await Task.sleep(for: .milliseconds(170))
            }
            art = await big?.image; logo = await mark?.image
            try await Task.sleep(for: .milliseconds(20))   // laid out once before it opens
        } catch { return }
        withAnimation(.smooth(duration: reduceMotion ? 0.3 : 0.75)) { open = true }
    }
}
