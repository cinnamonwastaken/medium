using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using static Medium.Text;

namespace Medium;

/// <summary>Pictures in shelves and grids.</summary>
public static class Tiles
{
    public static Tap Cover(Game g, double width = 150)
    {
        var art = Kit.Art(g, false, width, width * 1.5, 12);
        var body = Kit.Col(9, art, Kit.T(g.Name, 13, FontWeight.SemiBold, 0.9).With(t => { t.Width = width; t.TextTrimming = TextTrimming.CharacterEllipsis; }));
        if (!g.Installed && g.Owned) art.Opacity = 0.62;
        return new Tap(body, Look.Picture, () => MainWindow.Now.Open(Library.Now[g.Id] ?? g)) { Game = g };
    }
    public static Tap Wide(ShopItem i, double width = 268)
    {
        var g = Library.Now.Steam(i.Id) ?? i.Game with { Wide = i.Header };
        var price = Kit.Row(8, Kit.T(g.Owned ? L("In deiner Bibliothek", "In your library") : i.PriceText, 12.5, FontWeight.SemiBold, 0.75));
        if (!g.Owned && i.Price is { Discount: > 0 } p) { price.Children.Insert(0, Percent(p.Discount)); if (p.Before is not null) price.Children.Add(Old(p.Before)); }
        var body = Kit.Col(7, Kit.Art(g, true, width, width * 215 / 460, 12), Kit.T(i.Name, 13.5, FontWeight.SemiBold).With(t => t.Width = width), price);
        body.Spacing = 5; price.Height = 20;
        return new Tap(body, Look.Picture, () => MainWindow.Now.Open(g)) { Game = g };
    }
    public static TextBlock Percent(int n) => Kit.T(L($"−{n} %", $"−{n}%"), 12.5, FontWeight.Bold).With(t => t.Foreground = new SolidColorBrush(Color.FromRgb(104, 214, 122)));
    public static TextBlock Old(string price) => Kit.T(price, 12, FontWeight.Medium, 0.5).With(t => t.TextDecorations = TextDecorations.Strikethrough);
}

/// <summary>The games themselves: covers with their discs, one name, one white button. Shelves follow below.</summary>
public sealed class HomePage : Page
{
    public CoverFlow Flow { get; } = new();
    private readonly Tap covers;
    private readonly Panel hero = new();
    private readonly List<Tap> arrows = [];
    private readonly StackPanel shelves = Kit.Col(30);
    private readonly TextBlock name = Kit.Title("", 42), line = Kit.T("", 14.5, FontWeight.Medium, 0.62);
    private readonly StackPanel buttons = Kit.Row(12);
    private readonly Scroller list;
    private Tap? white;
    private bool shopLoaded;
    private string signature = "";

    public override string Tab => "home";
    public override Game? Subject => Flow.Current;
    public override double SceneStrength => 0.55;
    public override Tap? FirstTap => Flow.Games.Count > 0 ? covers : white;
    public override Game? Pointed => KeyCursor.Current is null || KeyCursor.Current == covers || KeyCursor.Current.Game is null ? Flow.Current : KeyCursor.Current.Game;
    /// <summary>What the white button does right now.</summary>
    public string Verb { get; private set; } = "";

    public HomePage()
    {
        covers = new Tap(Flow, Look.Picture, () => white?.Press?.Invoke())
        {
            LeavesWhite = true, Cursor = Avalonia.Input.Cursor.Default,
            Steers = w => { if (w == Way.Left) { Flow.Step(-1); return true; } if (w == Way.Right) { Flow.Step(1); return true; } return false; }
        };
        Flow.Open = MainWindow.Now.Open;
        Flow.Chose = _ => { Words(); MainWindow.Now.Behind(); };
        name.HorizontalAlignment = line.HorizontalAlignment = buttons.HorizontalAlignment = HorizontalAlignment.Center;
        name.MaxWidth = 900;
        hero.Children.Add(covers);
        hero.Children.Add(Kit.Col(5, name, line, buttons.Margin(0, 14, 0, 0)).With(c => { c.VerticalAlignment = VerticalAlignment.Bottom; c.Margin = new(40, 0, 40, 46); }));
        foreach (var (icon, side, by) in new[] { ("chevron.left", HorizontalAlignment.Left, -1), ("chevron.right", HorizontalAlignment.Right, 1) })
            hero.Children.Add(Kit.IconButton(icon, by < 0 ? L("Vorheriges", "Previous") : L("Nächstes", "Next"), () => Flow.Step(by), Look.Soft, 40).With(t => { t.HorizontalAlignment = side; t.Margin = new(16, 0, 16, 60); t.KeyStop = false; t.ZIndex = 3; t.Opacity = 0; arrows.Add(t); }));
        hero.Background = Brushes.Transparent;
        hero.PointerEntered += (_, _) => Arrows(true); hero.PointerExited += (_, _) => Arrows(false);
        shelves.Margin = new(0, 0, 0, 60);
        list = new Scroller(Kit.Col(0, hero, shelves));
        Children.Add(list);
        Library.Now.Changed += Fill;
        Launcher.Now.Changed += Words;
        Fill();
    }
    /// <summary>A setting made this page anew.</summary>
    public void Retire() { Library.Now.Changed -= Fill; Launcher.Now.Changed -= Words; Flow.Active = false; }
    public override void Came() { Flow.Active = true; Words(); if (!shopLoaded) _ = LoadShop(); }
    public override void Left() { Flow.Active = false; }
    public override void WindowActive(bool yes) { Flow.WindowActive = yes; if (yes) Flow.Wake(); }

    protected override Size MeasureOverride(Size size)
    {
        hero.Height = Math.Max(480, size.Height - 26);
        // Name, line and button need 205; the reflection may run in behind them.
        Flow.Fit(Math.Clamp((hero.Height - 205 - 66) * 0.86, 220, 640), 82);
        return base.MeasureOverride(size);
    }

    private void Fill()
    {
        var lib = Library.Now;
        var recent = lib.Recent();
        if (!recent.SequenceEqual(Flow.Games)) Flow.Show(recent);
        var now = string.Join("|", lib.Games.Select(g => g.Id + g.Installed)) + string.Join("|", lib.Mine.Favorites);
        if (now != signature) { signature = now; Shelves(); }
        Words(); MainWindow.Now.Behind();
    }

    private void Words()
    {
        buttons.Children.Clear();
        if (Flow.Current is not { } g)
        {
            covers.KeyStop = false; Flow.InvalidateVisual();
            name.Text = Library.Now.Loaded ? L("Noch keine Spiele", "No games yet") : "";
            line.Text = Library.Now.Loaded ? L("Medium findet Spiele von Steam, Epic Games, GOG und itch.io von selbst.", "Medium finds games from Steam, Epic Games, GOG and itch.io by itself.") : "";
            if (Library.Now.Loaded)
            {
                buttons.Children.Add(white = Kit.Button(L("Programm hinzufügen", "Add a Program"), "plus", Look.White, Pick.Program, 15));
                if (!SteamAccount.SignedIn) buttons.Children.Add(Kit.Button(L("Mit Steam verbinden", "Connect Steam"), "person", Look.Soft, () => Window.Show(new SteamSignIn())));
            }
            foreach (var a in arrows) a.IsVisible = false;
            return;
        }
        covers.KeyStop = true;
        foreach (var a in arrows) a.IsVisible = Flow.Games.Count > 1;
        name.Text = g.Name;
        name.FontSize = (g.Name.Length > 34 ? 30 : 42) * Settings.Now.TextSize;
        line.Text = Subline(g);
        white = PlayButton(g, 16);
        Verb = PlayWord(g).Name;
        buttons.Children.Add(white);
        if (Flow.Games.Count > 2) buttons.Children.Add(Kit.IconButton("dice", L("Such mir was aus", "Pick for me"), PickOne, Look.Soft, 40));
    }
    /// <summary>Only somebody with a mouse needs them.</summary>
    private void Arrows(bool show) { foreach (var a in arrows) a.Opacity = show ? 1 : 0; }
    private void PickOne()
    {
        var some = Enumerable.Range(0, Flow.Games.Count).Where(i => Flow.Games[i].Installed && Flow.Games[i].Id != Flow.Current?.Id).ToList();
        if (some.Count > 0) Flow.Go(some[System.Random.Shared.Next(some.Count)]);
    }

    public static string Subline(Game g)
    {
        if (g.Progress is { } p && !g.Installed) return p > 0 ? L($"Wird geladen, {p:P0}", $"Downloading, {p:P0}") : L("Wartet auf den Download", "Waiting for the download");
        var parts = new List<string>();
        if (g.LastPlayed is { } t) parts.Add(Ago(t, DateTime.Now));
        if (g.Minutes > 0) parts.Add(Played(g.Minutes));
        return parts.Count > 0 ? string.Join(" · ", parts) : g.Installed ? L("Noch nicht gespielt", "Not played yet") : L("Nicht installiert", "Not installed");
    }
    public static (string Name, string Icon) PlayWord(Game g) => Launcher.Now.Running?.Id == g.Id ? (Launcher.Now.Starting ? L("Startet …", "Starting…") : L("Läuft", "Playing"), "play.fill")
        : g.Installed ? (L("Spielen", "Play"), "play.fill") : g.Progress is not null ? (L("Bei Steam ansehen", "View in Steam"), "arrow.down.circle") : (L("Installieren", "Install"), "tray.and.arrow.down");
    public static Tap PlayButton(Game g, double size)
    {
        var (word, icon) = PlayWord(g);
        return Kit.Button(word, icon, Look.White, () => { if (g is { Installed: false, Progress: not null, Store: Store.Steam }) Opener.Open("steam://open/downloads"); else MainWindow.Now.Play(g); }, size);
    }

    private void Shelves()
    {
        var lib = Library.Now;
        var shop = shelves.Children.OfType<Shelf>().Where(s => s.Tag is "shop").ToList();
        shelves.Children.Clear();
        void Add(string title, IEnumerable<Game> games) { var some = games.Take(24).ToList(); if (some.Count > 0) shelves.Children.Add(new Shelf(title, some.Select(g => Tiles.Cover(g)))); }
        Add(L("Favoriten", "Favorites"), lib.Mine.Favorites.Select(id => lib[id]).OfType<Game>());
        var stores = lib.Games.Where(g => g.Installed).GroupBy(g => g.Store).OrderBy(g => g.Key).ToList();
        if (stores.Count > 1) foreach (var s in stores) Add(s.Key.Title(), s.OrderByDescending(g => g.LastPlayed ?? DateTime.MinValue));
        Add(L("Noch nie gespielt", "Never played"), lib.Games.Where(g => g is { Minutes: 0, LastPlayed: null }).OrderByDescending(g => g.Installed));
        foreach (var s in shop) shelves.Children.Add(s);
    }

    private async Task LoadShop()
    {
        shopLoaded = true;
        var free = Offers.Free();
        // What the user plays most says what they like; only Steam's public tags are used.
        var most = Library.Now.Games.Where(g => g.SteamId is not null && g.Minutes > 0).OrderByDescending(g => g.Minutes).Take(3).ToList();
        foreach (var g in most)
        {
            if (await SteamShop.One(g.SteamId!.Value) is not [{ Tags.Length: > 1 } me] || await SteamShop.Tagged([.. me.Tags.Take(2)]) is not { } like) continue;
            var fresh = like.Where(i => Library.Now.Steam(i.Id) is null && i.Id != g.SteamId).Take(16).ToList();
            if (fresh.Count > 4) shelves.Children.Add(new Shelf(L($"Weil du {g.Name} spielst", $"Because you play {g.Name}"), fresh.Select(i => Tiles.Wide(i))) { Tag = "shop" });
        }
        var gifts = (await free).Now;
        if (gifts.Count > 0) shelves.Children.Add(new Shelf(L("Gerade kostenlos", "Currently Free"), gifts.Select(o => ShopPage.Gift(o))) { Tag = "shop" });
        if (most.Count == 0 && await SteamShop.Of(SteamShop.List.Top) is { } top) shelves.Children.Add(new Shelf(L("Beliebt bei Steam", "Popular on Steam"), top.Take(20).Select(i => Tiles.Wide(i))) { Tag = "shop" });
    }
}
