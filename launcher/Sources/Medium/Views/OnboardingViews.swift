import AppKit
import SwiftUI

/// Shows a Steam QR code, waits for approval in the Steam mobile app, then calls `onDone`.
/// Expired codes are replaced silently; only real failures are shown.
struct SteamSignInView: View {
    var onDone: () -> Void
    @State private var url: String?
    @State private var scanned = false
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(url == nil || error != nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.white))
                if let url, error == nil, let img = SteamAuth.qrImage(url, size: 172) {
                    Image(nsImage: img)
                        .interpolation(.none)
                        .blur(radius: scanned ? 6 : 0)
                        .opacity(scanned ? 0.25 : 1)
                        .transition(.opacity)
                        .accessibilityLabel("QR-Code für die Steam-Anmeldung")
                } else if error == nil {
                    ProgressView()
                } else {
                    Image(systemName: "qrcode").font(.system(size: 54)).foregroundStyle(.tertiary)
                }
                if scanned {
                    Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                        .font(.system(size: 46, weight: .medium))
                        .foregroundStyle(.tint)
                        .symbolEffect(.pulse)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 196, height: 196)
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .animation(.smooth(duration: 0.3), value: url)
            .animation(.smooth(duration: 0.3), value: scanned)

            VStack(spacing: 8) {
                if let error {
                    Text(error).foregroundStyle(.secondary)
                    Button("Neuen Code anzeigen") { self.error = nil; attempt += 1 }
                } else if scanned {
                    Text("Bestätige die Anmeldung in der Steam-App.")
                } else {
                    Text("Öffne die Steam-App auf deinem Handy, tippe auf das Schild-Symbol und scanne den Code.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(width: 300, height: 56, alignment: .top)
        }
        .task(id: attempt) { await run() }
    }

    private func run() async {
        url = nil; scanned = false
        do {
            var session = try await SteamAuth.begin()
            url = session.challengeURL
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(session.interval))
                switch try await SteamAuth.poll(session) {
                case .waiting(let s): scanned = s
                case .newCode(let u): session.challengeURL = u; url = u; scanned = false
                case .approved: onDone(); return
                }
            }
        } catch is CancellationError {
        } catch let SteamAuthError.eresult(code) where SteamAuthError.expiredCodes.contains(code) {
            attempt += 1                                   // code timed out: show a fresh one
        } catch let e as URLError where e.code == .notConnectedToInternet {
            error = "Keine Internetverbindung."
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// First-launch welcome: what Medium does, Steam sign-in, the runtime download, a summary.
struct WelcomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("didOnboard") private var didOnboard = false
    @State private var page = 0
    @State private var forward = true
    @State private var signedIn = SteamAuth.isSignedIn

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Group {
                    switch page {
                    case 0: intro
                    case 1: steam
                    case 2: runtime
                    default: ready
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 48)
                .padding(.top, 36)
                .id(page)
                .transition(.push(from: forward ? .trailing : .leading))
            }
            .clipped()

            HStack {
                PageDots(count: 4, current: page)
                Spacer()
                if page > 0 {
                    Button("Zurück") { go(page - 1) }
                }
                if page == 1 && !signedIn {
                    Button("Später") { go(2) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else if page == 2 && store.canDownloadRuntime {
                    Button("Später") { go(3) }
                    Button(store.downloadButtonTitle) { store.downloadRuntime() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(page == 3 ? "Los geht’s" : "Weiter") {
                        if page == 3 { didOnboard = true; dismiss() } else { go(page + 1) }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(20)
        }
        .frame(width: 580, height: 540)
        .task { await store.checkForRuntime() }
    }

    private func go(_ p: Int) {
        forward = p > page
        withAnimation(.smooth(duration: 0.35)) { page = p }
    }

    private var intro: some View {
        VStack(spacing: 30) {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("Willkommen bei Medium").font(.largeTitle.weight(.bold))
                Text("Windows-Spiele auf deinem Mac.").font(.title3).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 20) {
                Feature(symbol: "cpu", title: "Nativ auf Apple Silicon",
                        text: "Ohne Rosetta, mit offenen Bausteinen wie Wine, FEX und DXMT.")
                Feature(symbol: "cloud", title: "Deine Steam-Bibliothek",
                        text: "Per QR-Code anmelden und alle Spiele sofort sehen.")
                Feature(symbol: "gauge.with.dots.needle.67percent", title: "Passend eingestellt, sparsam am Akku",
                        text: "Medium wählt pro Spiel die passenden Einstellungen und spart am Akku Energie.")
            }
            .frame(width: 400)
        }
    }

    private var steam: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Mit Steam verbinden").font(.title.weight(.bold))
                Text("Ohne Passwort: Die Anmeldung bestätigst du in der Steam-App.")
                    .foregroundStyle(.secondary)
            }
            if signedIn {
                Label("Angemeldet als \(UserDefaults.standard.string(forKey: "steamAccount") ?? "Steam-Nutzer")",
                      systemImage: "checkmark.circle.fill")
                    .font(.title3).foregroundStyle(.green)
                    .padding(.top, 40)
            } else {
                SteamSignInView {
                    signedIn = true
                    Task { await store.refreshSteam() }
                    go(2)
                }
            }
        }
    }

    private var runtime: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Laufzeit laden").font(.title.weight(.bold))
                Text("Alles, was Windows-Spiele auf deinem Mac brauchen, in einem Paket.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(spacing: 0) {
                let parts = runtimeParts
                ForEach(Array(parts.enumerated()), id: \.offset) { i, c in
                    HStack(spacing: 10) {
                        Image(systemName: c.symbol).foregroundStyle(.tint).frame(width: 22)
                        Text(c.title)
                        Spacer()
                        Text(c.role).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 9).padding(.horizontal, 14)
                    if i < parts.count - 1 { Divider().padding(.leading, 46) }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(width: 420)
            RuntimePackageStatus(centered: true)
                .frame(width: 420)
            if store.runtimeInstall.isBusy {
                Text("Du kannst schon weitermachen. Der Download läuft im Hintergrund weiter.")
                    .font(.footnote).foregroundStyle(.tertiary)
            }
        }
    }

    /// The pieces this Mac gets: KosmicKrisp from M3, MoltenVK below.
    private var runtimeParts: [RuntimeComponent] {
        let kk = SystemInfo.chip.supportsKosmicKrisp
        return RuntimeComponent.Kind.allCases
            .filter { kk ? $0 != .moltenvk : $0 != .kosmickrisp }
            .map { RuntimeComponent(kind: $0, status: .missing) }
    }

    private var ready: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text(store.runtimeReady ? "Alles bereit" : "Fast geschafft").font(.title.weight(.bold))
                Text("So sieht dein Mac für Medium aus.").foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(summary.enumerated()), id: \.offset) { i, item in
                    HStack(spacing: 10) {
                        Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(item.ok ? .green : .orange)
                        Text(item.title)
                        Spacer()
                        Text(item.value).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10).padding(.horizontal, 14)
                    if i < summary.count - 1 { Divider().padding(.leading, 40) }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(width: 420)
            if !store.runtimeReady && !store.runtimeInstall.isBusy {
                Text("Ohne Laufzeit starten noch keine Spiele. Du findest sie jederzeit unter „Laufzeit“ in der Seitenleiste.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 400)
            }
        }
    }

    private var summary: [(title: String, value: String, ok: Bool)] {
        [
            ("Mac", SystemInfo.chip.brand, (SystemInfo.chip.generation ?? 0) >= 1),
            ("System", SystemInfo.osVersionString, SystemInfo.osVersion.majorVersion >= 27),
            ("Steam", signedIn ? (UserDefaults.standard.string(forKey: "steamAccount") ?? "Angemeldet") : "Nicht verbunden", signedIn),
            ("Laufzeit", store.runtimeReady ? "Bereit" : store.runtimeInstall.isBusy ? "Wird geladen …" : "Fehlt noch", store.runtimeReady),
        ]
    }
}

private struct Feature: View {
    var symbol: String, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PageDots: View {
    var count: Int, current: Int
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: i == current ? 18 : 7, height: 7)
            }
        }
        .animation(.smooth(duration: 0.25), value: current)
        .accessibilityElement()
        .accessibilityLabel("Seite \(current + 1) von \(count)")
    }
}
