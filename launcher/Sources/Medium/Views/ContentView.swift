import SwiftUI

struct ContentView: View {
    @Environment(LibraryStore.self) private var store
    @State private var sidebar: SidebarItem? = .allGames
    @State private var gameID: Game.ID?
    @State private var componentID: RuntimeComponent.ID?
    @State private var checkID: SystemCheck.ID?
    @State private var steamAppID: SteamApp.ID?
    @State private var showAddGame = false
    @State private var search = ""
    @AppStorage("didOnboard") private var didOnboard = false
    @State private var showWelcome = false
    @State private var backdrop = WindowBackdrop()

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView(selection: $sidebar)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } content: {
            Group {
                switch sidebar {
                case .runtime:
                    RuntimeListView(selection: $componentID)
                case .systemCheck:
                    SystemCheckListView(selection: $checkID)
                case .steam:
                    SteamListView(search: search, selection: $steamAppID)
                        .searchable(text: $search, placement: .toolbar, prompt: "Steam durchsuchen")
                case let item?:
                    GameListView(item: item, search: search, selection: $gameID, showAddGame: $showAddGame)
                        .searchable(text: $search, placement: .toolbar, prompt: "Spiele durchsuchen")
                case nil:
                    ContentUnavailableView("Nichts ausgewählt", systemImage: "sidebar.left")
                }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        } detail: {
            switch sidebar {
            case .runtime:
                RuntimeDetailView(component: store.runtime.first { $0.id == componentID })
            case .systemCheck:
                SystemCheckDetailView(check: store.checks.first { $0.id == checkID })
            case .steam:
                if let app = store.steamOwned.first(where: { $0.id == steamAppID }) {
                    SteamDetailView(app: app) { id in sidebar = .allGames; gameID = id }
                        .id(app.id)
                } else {
                    ContentUnavailableView("Kein Spiel ausgewählt", systemImage: "gamecontroller",
                                           description: Text("Wähle ein Steam-Spiel, um zu sehen, wie gut es laufen sollte."))
                }
            default:
                if let id = gameID, store.games.contains(where: { $0.id == id }) {
                    GameDetailView(gameID: id)
                } else {
                    ContentUnavailableView("Kein Spiel ausgewählt",
                                           systemImage: "gamecontroller",
                                           description: Text("Wähle links ein Spiel aus oder füge mit ⌘O ein neues hinzu."))
                }
            }
        }
        .background {
            if backdrop.isActive {
                WindowBackdropView(image: backdrop.image).ignoresSafeArea()
            }
        }
        // Window appearance, not an environment override: AppKit re-themes sidebar and toolbar
        // in place instead of rebuilding the split view (which made the columns jump).
        .preferredColorScheme(backdrop.isActive ? .dark : nil)
        // The toolbar floats on the art instead of sitting on its own band.
        .toolbarBackgroundVisibility(backdrop.isActive ? .hidden : .automatic, for: .windowToolbar)
        .environment(backdrop)
        .task { await store.checkForRuntime() }
        .focusedSceneValue(\.selectedGameID, gameID)
        .focusedSceneValue(\.showAddGame, $showAddGame)
        .onAppear { showWelcome = !didOnboard }
        .onChange(of: sidebar) { search = "" }
        .sheet(isPresented: $showWelcome) {
            WelcomeView().interactiveDismissDisabled()
        }
        .sheet(isPresented: $showAddGame) {
            AddGameSheet { newID in gameID = newID }
        }
        .alert("Etwas hat nicht geklappt",
               isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "")
        }
    }
}

extension View {
    /// Lets the window's art backdrop show through a list column; rows fade out at the top
    /// instead of ending at the toolbar's edge.
    @ViewBuilder func artTransparent(_ backdrop: WindowBackdrop) -> some View {
        if backdrop.isActive {
            scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .softEdges(top: 36, bottom: 20)
        } else {
            self
        }
    }

    /// Fades the view out towards its top and bottom edges. The top fade reaches up into the
    /// toolbar area, so content that scrolls there dissolves instead of being cut. A static
    /// mask: composited on the GPU, no cost at rest.
    func softEdges(top: CGFloat, bottom: CGFloat) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: bottom)
            }
            .ignoresSafeArea()
        }
    }
}
