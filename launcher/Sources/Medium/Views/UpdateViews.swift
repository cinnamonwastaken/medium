import SwiftUI

/// "Medium 1.0.4 is here": the notes, the size, and three ways to answer.
struct UpdateSheet: View {
    @Environment(LibraryStore.self) private var store
    @State private var updater = Updater.shared

    var body: some View {
        let release = updater.found
        SheetFrame(L("Medium \(release?.version ?? "") ist da"), subtitle: release?.size.formatted(.byteCount(style: .file)), width: 500) {
            VStack(alignment: .leading, spacing: 16) {
                if let news = release?.news, !news.isEmpty {
                    if news.count > 5 { ScrollView { points(news) }.scrollIndicators(.never).keyScrolls().frame(height: 330) } else { points(news) }
                } else if let text = release?.text, !text.isEmpty {
                    // Long notes scroll: the sheet is as tall as its content.
                    if text.count > 500 || text.filter(\.isNewline).count > 9 {
                        ScrollView { notes(text) }.keyScrolls().frame(height: 220)
                    } else {
                        notes(text)
                    }
                }
                UpdateState(phase: updater.phase)
            }
        } footer: {
            if updater.phase.isBusy {
                if updater.phase != .installing {
                    Button("Abbrechen") { updater.cancel() }.buttonStyle(SoftButtonStyle())
                }
            } else if updater.phase == .installed {
                Button("Neu starten") { Task { await updater.restart() } }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            } else {
                Button("Diese Version überspringen") { updater.skip() }.buttonStyle(SoftButtonStyle())
                Button("Später") { updater.later() }.buttonStyle(SoftButtonStyle())
                Button("Aktualisieren") { updater.update(store) }
                    .buttonStyle(PrimaryCapsuleButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        // The cross or Esc: a running download stops, otherwise it is "Later".
        .onDisappear {
            if updater.phase.isBusy {
                updater.cancel()
                updater.later()
            } else if updater.phase != .installed {
                if case .note = updater.phase { updater.phase = .idle }
                if updater.wantsToOffer() { updater.later() }   // not after "Later" or "Skip": they have answered
            }
        }
    }

    private func points(_ news: [UpdateRelease.Point]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(news, id: \.self) { n in
                HStack(alignment: .top, spacing: 14) {
                    Icon(Icons.image(n.icon) == nil ? "sparkles" : n.icon).font(.system(size: 18, weight: .medium)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.title).font(.ui(15.5, .semibold))
                        Text(n.text).font(.ui(13.5)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func notes(_ text: String) -> some View {
        Text(text).font(.ui(14)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How far an update is, or what stood in its way.
private struct UpdateState: View {
    var phase: Updater.Phase

    var body: some View {
        switch phase {
        case .idle: EmptyView()
        case .downloading(let part): line(part.formatted(.percent.precision(.fractionLength(0))), part)
        case .checking: line(L("Prüfe die Datei …"), nil)
        case .installing: line(L("Installiere …"), nil)
        case .installed: Text("Installiert. Medium muss neu starten.").font(.ui(14, .semibold))
        case .note(let text): Text(text).font(.ui(14, .semibold)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ text: String, _ part: Double?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressBar(fraction: part)
            Text(text).font(.ui(13)).rolls(part).foregroundStyle(QuietStyle())
        }
    }
}

/// Settings → General: the switch, the version, and what was found.
struct UpdateSettings: View {
    @AppStorage(Preferences.Key.lookForUpdates) private var looks = true
    @State private var updater = Updater.shared
    @State private var tells = false
    @State private var turns = 0

    var body: some View {
        SettingsToggle(title: L("Nach Updates suchen"), text: L("Bei jedem Öffnen und jede Stunde. Installiert wird erst, wenn du es willst."), isOn: $looks)
        SettingsRow(title: L("Version \(updater.current)"), text: status, tapped: { turns += Eggs.shared.tapVersion() }, beside: AnyView(SmallDisc(turns: turns))) {
            HStack(spacing: 10) {
                if updater.found != nil {
                    Button("Aktualisieren") { updater.offering = true }.buttonStyle(SoftButtonStyle())
                }
                Button("Jetzt suchen") { Task { await updater.look(byHand: true) } }
                    .buttonStyle(SoftButtonStyle()).disabled(updater.looking || updater.phase.isBusy || updater.phase == .installed)
            }
        }
        SettingsRow(title: L("Neuigkeiten"), text: L("Was mit jeder Version dazugekommen ist.")) { Button("Ansehen") { tells = true }.buttonStyle(SoftButtonStyle()) }
            .sheet(isPresented: $tells) { ChangelogSheet() }
    }

    private var status: String? {
        if updater.looking { return L("Suche nach Updates …") }
        return updater.answer ?? updater.found.map { L("Medium \($0.version) ist da") }
    }
}

/// What came with each version, newest first.
struct ChangelogList: View {
    var versions: [Changelog.Version]
    var names = true

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            ForEach(versions) { v in
                VStack(alignment: .leading, spacing: 18) {
                    if names { Text(verbatim: "Medium \(v.version)").font(.ui(19, .bold)) }
                    ForEach(v.items, id: \.self) { i in
                        HStack(alignment: .top, spacing: 16) {
                            Icon(i.icon).font(.system(size: 19, weight: .medium)).foregroundStyle(.white).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(i.title).font(.ui(16, .semibold))
                                Text(i.text).font(.ui(14)).foregroundStyle(QuietStyle()).fixedSize(horizontal: false, vertical: true)
                                if i.isThanks {
                                    Label("Danke an alle, die das gemeldet haben.", icon: "heart").font(.ui(13.5, .semibold)).foregroundStyle(.white).padding(.top, 6)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: 470, alignment: .leading)
    }
}

struct ChangelogSheet: View {
    var body: some View {
        SheetFrame(L("Neuigkeiten"), width: 560, height: 560) {
            ScrollView { ChangelogList(versions: Changelog.shared.versions).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never).keyScrolls()
        }
    }
}
