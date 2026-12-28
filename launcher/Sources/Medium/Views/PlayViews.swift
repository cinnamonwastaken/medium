import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

/// "How smooth was it": the last session's numbers and its frame rate over time, plus which
/// settings ran smoother once there is something to compare. Sits directly on the page.
struct SmoothnessCard: View {
    @Environment(LibraryStore.self) private var store
    var game: Game
    var sessions: [PlaySession]
    /// nil = the latest.
    @State private var shown: PlaySession.ID?
    /// The chart is built after the page has slid in.
    @State private var settled = false
    @State private var telling = false

    private var session: PlaySession? { sessions.first { $0.id == shown } ?? sessions.last }

    var body: some View {
        if let s = session {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if s.rating == .rough { Icon("exclamationmark.triangle").foregroundStyle(.white).accessibilityHidden(true) }
                    Text(s.rating.title).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 16)
                    when(s).font(.ui(14)).foregroundStyle(QuietStyle())
                }
                .font(.ui(20, .bold))
                HStack(alignment: .top, spacing: 40) {
                    number(L("Durchschnitt"), "\(Int(s.averageFPS.rounded())) FPS", L("Bilder pro Sekunde im Schnitt"))
                    number(L("Langsamste 1 %"), "\(Int(s.onePercentLow.rounded())) FPS",
                           L("Bildrate in den langsamsten Momenten. Je näher am Durchschnitt, desto gleichmäßiger läuft das Spiel."))
                    number(L("Ruckler pro Minute"), s.stuttersPerMinute.formatted(.number.precision(.fractionLength(0...1))),
                           L("Bilder, die deutlich länger brauchten als üblich"))
                }
                if s.curve.count > 1 {
                    if settled { SessionChart(session: s).transition(.opacity) } else { Color.clear.frame(height: SessionChart.height) }
                }
                if let set = s.settings { Text("Gespielt mit: \(set.title)").font(.ui(14)).foregroundStyle(QuietStyle()) }
                if s.rating == .rough, CrashReports.mayAsk {
                    SheetLine()
                    SettingsRow(title: L("Das lief nicht rund"), text: L("Mit einem Bericht lässt sich die Ursache finden.")) {
                        Button("Melden …") { telling = true }.buttonStyle(SoftButtonStyle())
                    }
                    .sheet(isPresented: $telling) { ProblemSheet(game: game, topic: .stutter) }
                }
                if let c = SettingsComparison.from(sessions) {
                    SheetLine()
                    comparison(c)
                }
            }
            .task { try? await Task.sleep(for: .milliseconds(550)); withAnimation(.smooth(duration: 0.2)) { settled = true } }
        }
    }

    @ViewBuilder private func when(_ s: PlaySession) -> some View {
        if sessions.count > 1 {
            MenuChoice(title: L("Spielrunde"), selection: Binding(get: { s.id }, set: { shown = $0 }),
                       choices: sessions.reversed().map { ($0.id, $0.date.formatted(date: .abbreviated, time: .shortened)) })
        } else {
            Text(s.date.formatted(date: .abbreviated, time: .shortened))
        }
    }

    private func number(_ title: String, _ value: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ui(20, .semibold)).monospacedDigit()
            Text(title).font(.ui(13)).foregroundStyle(QuietStyle())
        }
        .help(help)
        .accessibilityElement(children: .combine)
    }

    private func comparison(_ c: SettingsComparison) -> some View {
        let current = SessionSettings(game.profile)
        return SettingsRow(title: L("Am flüssigsten mit: \(c.best.title)"),
                           text: L("\(rate(c.bestStutters)) Ruckler pro Minute, mit „\(c.other.title)“ waren es \(rate(c.otherStutters)).")) {
            if current != c.best {
                Button("Übernehmen") { store.use(c.best, for: game.id) }.buttonStyle(SoftButtonStyle())
            }
        }
    }

    private func rate(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(1))) }
}

/// The frame rate over one session.
private struct SessionChart: View {
    static let height: CGFloat = 150
    var session: PlaySession

    /// Minutes between two points; they are evenly spread over the session.
    private var step: Double { session.seconds / 60 / Double(session.curve.count) }
    private var top: Double { max((session.curve.max() ?? 60) * 1.1, 30) }

    var body: some View {
        Chart {
            ForEach(Array(session.curve.enumerated()), id: \.offset) { i, fps in
                LineMark(x: .value("Minute", Double(i) * step), y: .value("FPS", fps))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .chartYScale(domain: 0...top)
        .chartXScale(domain: 0...max(Double(session.curve.count - 1) * step, step))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(.white.opacity(0.1))
                AxisValueLabel().foregroundStyle(Color.white.opacity(0.6))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { v in
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(m.formatted(.number.precision(.fractionLength(0...1)))) Min.") } }
                    .foregroundStyle(Color.white.opacity(0.6))
            }
        }
        // The pointer only redraws this overlay, never the line.
        .chartOverlay { ChartReadout(proxy: $0, curve: session.curve, step: step) }
        .frame(height: Self.height)
        .accessibilityLabel("Bildrate über die Spielrunde")
    }
}

/// Line, dot and value under the pointer.
private struct ChartReadout: View {
    var proxy: ChartProxy
    var curve: [Double]
    var step: Double
    @State private var index: Int?

    var body: some View {
        GeometryReader { geo in
            if let anchor = proxy.plotFrame {
                let plot = geo[anchor]
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                        guard case .active(let p) = phase, plot.insetBy(dx: -8, dy: -8).contains(p),
                              let minute = proxy.value(atX: p.x - plot.minX, as: Double.self) else { index = nil; return }
                        let i = min(max(Int((minute / step).rounded()), 0), curve.count - 1)
                        if i != index { index = i }
                    }
                    if let index, curve.indices.contains(index),
                       let x = proxy.position(forX: Double(index) * step), let y = proxy.position(forY: curve[index]) {
                        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: plot.height).offset(x: plot.minX + x, y: plot.minY)
                        Circle().fill(.white).frame(width: 7, height: 7).offset(x: plot.minX + x - 3.5, y: plot.minY + y - 3.5)
                        // On the side with more room.
                        let left = x > plot.width / 2
                        Text("\(Int(curve[index])) FPS · Minute \(Int(Double(index) * step) + 1)")
                            .font(.ui(13, .medium)).monospacedDigit().fixedSize()
                            .shadow(color: .black.opacity(0.8), radius: 3)
                            .frame(width: 160, alignment: left ? .trailing : .leading)
                            .offset(x: plot.minX + (left ? x - 168 : x + 8), y: plot.minY)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension PlaySession.Rating {
    var title: String {
        switch self { case .smooth: L("Lief flüssig"); case .okay: L("Lief mit einzelnen Rucklern"); case .rough: L("Lief unruhig") }
    }
}

// MARK: - Why it did not start

struct DiagnosisCallout: View {
    @Environment(LibraryStore.self) private var store
    var gameID: Game.ID
    var diagnosis: Diagnosis
    @State private var choosing = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // Without a fix it is only a statement, e.g. that the log shows nothing.
                Icon(diagnosis.fix == nil ? "info.circle" : "exclamationmark.triangle")
                    .foregroundStyle(diagnosis.fix == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .accessibilityHidden(true)
                Text(diagnosis.text).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            if store.fixing.contains(gameID) {
                ProgressView().controlSize(.small)
            } else if diagnosis.fix == .installRuntime {
                RosettaInstallButton().buttonStyle(SoftButtonStyle())
            } else if let fix = diagnosis.fix {
                Button(fix.title) {
                    if fix == .chooseProgram { choosing = true } else { Task { await store.apply(fix, to: gameID) } }
                }
                .buttonStyle(SoftButtonStyle())
            }
        }
        .font(.ui(14))
        .frame(maxWidth: 760, alignment: .leading)
        .picksFile(isPresented: $choosing, kinds: ["exe"], title: L("Programm auswählen")) { store.relocate(gameID, to: $0) }
    }
}

// MARK: - Controllers

/// Name and battery of every connected controller, one row each (inside a SettingsCard).
struct ControllerList: View {
    private let monitor = ControllerMonitor.shared

    var body: some View {
        Group {
            if monitor.pads.isEmpty {
                Text("Kein Controller verbunden").font(.ui(15)).foregroundStyle(QuietStyle()).inRow()
            }
            ForEach(monitor.pads) { pad in
                SettingsRow(title: pad.name) {
                    if let b = pad.battery {
                        Label(b.formatted(.percent.precision(.fractionLength(0))), icon: pad.batterySymbol)
                            .foregroundStyle(b < 0.15 && !pad.charging ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .monospacedDigit()
                    }
                }
            }
        }
        // The battery level has no notification; read it again when the list shows.
        .onAppear { monitor.refresh() }
    }
}

/// Which button does what in one game.
struct PadMapSheet: View {
    @Binding var map: PadMap
    private var style: PadButton.Style { ControllerMonitor.shared.pads.first?.style ?? .xbox }
    /// Waits for the controller: first the button that is meant, then what it shall do.
    private enum Asking: Equatable { case source, target(PadButton) }
    @State private var asking: Asking?

    var body: some View {
        SheetFrame(L("Tastenbelegung"),
                   subtitle: L("Links die Taste am Controller, rechts was sie im Spiel tut. Gilt für Spiele mit Unterstützung für Xbox-Controller, auch während das Spiel läuft."),
                   width: 520, height: 560) {
            if ControllerMonitor.hasPad { ask }
            SettingsCard {
                ForEach(PadButton.allCases) { b in
                    HStack {
                        Text(b.title(style)).font(.ui(15, map[b] == b ? .regular : .semibold))
                        Spacer(minLength: 16)
                        MenuChoice(title: b.title(style), selection: $map[b], choices: PadButton.allCases.map { ($0, $0.title(style)) })
                    }
                    .frame(height: 42)
                }
            }
        } footer: {
            Button("A/B und X/Y tauschen") { map = .nintendo }.buttonStyle(SoftButtonStyle())
                .help("Für Controller mit Nintendo-Anordnung").disabled(map == .nintendo)
            Button("Zurücksetzen") { map = PadMap() }.buttonStyle(SoftButtonStyle()).disabled(map.isEmpty)
        }
        .onDisappear { PadInput.shared.capture = nil }
        .task(id: asking) {   // nobody is stuck here: after a while it gives up
            guard asking != nil, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
            stop()
        }
    }

    @ViewBuilder private var ask: some View {
        HStack(spacing: 14) {
            switch asking {
            case nil:
                Text("Am schnellsten geht es mit dem Controller selbst.").foregroundStyle(QuietStyle())
                Spacer(minLength: 12)
                Button("Taste drücken", icon: "gamecontroller") { withAnimation(.smooth(duration: 0.2)) { asking = .source }; PadInput.shared.capture = { answer($0) } }.buttonStyle(SoftButtonStyle())
            case .source:
                Text("Drück die Taste, die du ändern willst.").font(.ui(17, .bold))
                Spacer(minLength: 12)
                ProgressView().controlSize(.small)
            case .target(let b):
                Text("\(b.title(style)): Drück jetzt die Taste, die sie sein soll.").font(.ui(17, .bold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                ProgressView().controlSize(.small)
            }
        }
        .frame(minHeight: 40)
    }

    private func answer(_ b: PadButton) {
        Haptics.tick()
        withAnimation(.smooth(duration: 0.2)) {
            if case .target(let from) = asking { map[from] = b; stop() } else { asking = .target(b) }
        }
    }

    private func stop() { asking = nil; PadInput.shared.capture = nil }
}

// MARK: - Collections

struct NewCollectionSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Put into the new collection right away.
    var entry: CatalogEntry?
    var onCreate: (GameCollection.ID) -> Void = { _ in }
    @State private var name = ""
    @State private var rule: CollectionRule?

    private var finalName: String { name.trimmingCharacters(in: .whitespaces).nonEmpty ?? rule?.title ?? "" }

    var body: some View {
        SheetFrame(L("Neue Sammlung"), subtitle: entry == nil ? nil : L("Das Spiel kommt gleich hinein.")) {
            SheetField(title: L("Name")) {
                PlainTextField(title: L("Name"), prompt: rule?.title ?? L("z. B. Mit Freunden"), text: $name, starts: true)
            }
            if entry == nil {
                SheetField(title: L("Inhalt")) {
                    MenuChoice(title: L("Inhalt"), selection: $rule,
                               choices: [(CollectionRule?.none, L("Spiele selbst auswählen"))] + CollectionRule.allCases.map { (Optional($0), $0.title) })
                    Text(rule?.explanation ?? L("Danach wählst du die Spiele aus.")).foregroundStyle(QuietStyle())
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(SoftButtonStyle())
            Button("Erstellen") {
                onCreate(store.addCollection(name: finalName, rule: rule, with: entry))
                dismiss()
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(finalName.isEmpty)
        }
    }
}

/// Context menu: tick the hand-picked collections a game belongs to.
struct CollectionMenu: View {
    @Environment(LibraryStore.self) private var store
    var entry: CatalogEntry
    var onNew: () -> Void

    var body: some View {
        Menu("Sammlungen") {
            ForEach(store.collections.filter { $0.rule == nil }) { c in
                Toggle(c.name, isOn: Binding(get: { store.isIn(entry, c) }, set: { _ in store.toggle(entry, in: c.id) }))
            }
            Divider()
            Button("Neue Sammlung …", action: onNew)
        }
    }
}
