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
        return new Tap(body, Look.Picture, () => MainWindow.Now.Open(Library.Now[g.Id] ?? g)) { Game = g };
    }
    public static TextBlock Percent(int n) => Kit.T(L($"−{n} %", $"−{n}%"), 12.5, FontWeight.Bold).With(t => t.Foreground = new SolidColorBrush(Color.FromRgb(104, 214, 122)));
    public static TextBlock Old(string price) => Kit.T(price, 12, FontWeight.Medium, 0.5).With(t => t.TextDecorations = TextDecorations.Strikethrough);
}

/// <summary>The games themselves and nothing else: covers with their discs, one name, one white button.</summary>
public sealed class HomePage : Page
{
    public CoverFlow Flow { get; } = new();
    private readonly Tap covers;
    private readonly Panel hero = new();
    private readonly List<Tap> arrows = [];
    private readonly TextBlock name = Kit.Title("", 42), line = Kit.T("", 14.5, FontWeight.Medium, 0.62);
    private readonly StackPanel buttons = Kit.Row(12);
    private Tap? white;
    /// <summary>The game that stood in front before a setting made this page anew.</summary>
    private string? keep;

    public override string Tab => "home";
    public override Game? Subject => Flow.Current;
    public override double SceneStrength => 0.55;
    public override Tap? FirstTap => Flow.Games.Count > 0 ? covers : white;
    public override Game? Pointed => KeyCursor.Current is null || KeyCursor.Current == covers || KeyCursor.Current.Game is null ? Flow.Current : KeyCursor.Current.Game;
    /// <summary>What the white button does right now.</summary>
    public string Verb { get; private set; } = "";

    public HomePage(string? keep = null)
    {
        this.keep = keep;
        covers = new Tap(Flow, Look.Picture, () => white?.Press?.Invoke())
        {
            LeavesWhite = true, Cursor = Avalonia.Input.Cursor.Default,
            Steers = w => { if (w == Way.Left) { Flow.Step(-1); return true; } if (w == Way.Right) { Flow.Step(1); return true; } return false; }
        };
        covers.Spot = () => new Rect(0, Flow.Top, covers.Bounds.Width, Flow.CoverHeight);   // the page is larger: nothing would lie below it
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
        hero.PointerWheelChanged += (_, e) => Flow.Wheel(e);
        Children.Add(hero);
        Library.Now.Changed += Fill;
        Launcher.Now.Changed += Words;
        Fill();
    }
    /// <summary>A setting made this page anew.</summary>
    public void Retire() { Library.Now.Changed -= Fill; Launcher.Now.Changed -= Words; Flow.Active = false; }
    public override void Came() { Flow.Active = true; Flow.Again(); Words(); }

    public override void WindowActive(bool yes) { Flow.WindowActive = yes; if (yes) Flow.Again(); }

    protected override Size MeasureOverride(Size size)
    {
        // Name, line and button need 205; the reflection may run in behind them.
        Flow.Fit(Math.Clamp((size.Height - 205 - 66) * 0.86, 220, 640), 82);
        return base.MeasureOverride(size);
    }

    private void Fill()
    {
        var lib = Library.Now;
        var recent = lib.Recent();
        if (!recent.SequenceEqual(Flow.Games)) { Flow.Show(recent, recent.Any(g => g.Id == keep) ? keep : null); keep = null; }
        Words(); MainWindow.Now.Behind();
    }

    private void Words()
    {
        var chosen = KeyCursor.Current is { } now ? buttons.Children.IndexOf(now) : -1;
        buttons.Children.Clear();
        if (chosen >= 0) Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && buttons.Children.ElementAtOrDefault(chosen) is Tap same) KeyCursor.Choose(same, false); }, Avalonia.Threading.DispatcherPriority.Loaded);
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
            Verb = Library.Now.Loaded ? L("Programm hinzufügen", "Add a Program") : "";
            Hints(); return;
        }
        covers.KeyStop = true;
        foreach (var a in arrows) a.IsVisible = Flow.Games.Count > 1;
        name.Text = g.Name;
        name.FontSize = (g.Name.Length > 34 ? 30 : 42) * Settings.Now.TextSize;
        line.Text = Subline(g);
        white = PlayButton(g, 16);
        Verb = PlayWord(g).Name;
        buttons.Children.Add(white);
        if (Flow.Games.Count > 2) buttons.Children.Add(Kit.IconButton("dice", L("Was passt heute?", "What fits today?"), () => Window.Show(new Tonight()), Look.Soft, 40));
        Hints();
        static void Hints() => Avalonia.Threading.Dispatcher.UIThread.Post(() => MainWindow.Now.PaintHints());
    }
    /// <summary>Only somebody with a mouse needs them.</summary>
    private void Arrows(bool show) { foreach (var a in arrows) a.Opacity = show ? 1 : 0; }

    public static string Subline(Game g)
    {
        if (g.Progress is { } p && !g.Installed) return p > 0 ? L($"Wird geladen, {Percent(p)}", $"Downloading, {Percent(p)}") : L("Wartet auf den Download", "Waiting for the download");
        var parts = new List<string>();
        if (g.LastPlayed is { } t) parts.Add(Ago(t, DateTime.Now));
        if (g.Minutes > 0) parts.Add(Played(g.Minutes));
        return parts.Count > 0 ? string.Join(" · ", parts) : g.Installed ? L("Noch nicht gespielt", "Not played yet") : L("Nicht installiert", "Not installed");
    }
    public static (string Name, string Icon) PlayWord(Game g) => Launcher.Now.Running?.Id == g.Id ? (Launcher.Now.Starting ? L("Startet …", "Starting…") : L("Läuft", "Playing"), "play.fill")
        : g.Installed || g.Link is null ? (L("Spielen", "Play"), "play.fill") : g is { Progress: not null, Store: Store.Steam } ? (L("Bei Steam ansehen", "View in Steam"), "arrow.down.circle") : (L("Installieren", "Install"), "tray.and.arrow.down");
    public static Tap PlayButton(Game g, double size)
    {
        var (word, icon) = PlayWord(g);
        return Kit.Button(word, icon, Look.White, () => { if (g is { Installed: false, Progress: not null, Store: Store.Steam }) Opener.Open("steam://open/downloads"); else MainWindow.Now.Play(g); }, size);
    }
}
