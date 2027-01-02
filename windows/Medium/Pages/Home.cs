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
        var body = Kit.Col(9, art, new GlidingName(g.Name, 13, FontWeight.SemiBold, 0.9, width));
        if (!g.Installed && g.Owned) art.Opacity = 0.62;
        return new Tap(body, Look.Picture, () => MainWindow.Now.Open(Library.Now[g.Id] ?? g)) { Game = g };
    }
    public static Tap Wide(ShopItem i, double width = 268)
    {
        var g = Library.Now.Steam(i.Id) ?? i.Game with { Wide = i.Header };
        var price = Kit.Row(8, Kit.T(g.Owned ? L("In deiner Mediathek", "In your library") : i.PriceText, 12.5, FontWeight.SemiBold, 0.75));
        if (!g.Owned && i.Price is { Discount: > 0 } p) { price.Children.Insert(0, Percent(p.Discount)); if (p.Before is not null) price.Children.Add(Old(p.Before)); }
        var body = Kit.Col(7, Kit.Art(g, true, width, width * 215 / 460, 12), new GlidingName(i.Name, 13.5, FontWeight.SemiBold, 1, width), price);
        body.Spacing = 5; price.Height = 20;
        return new Tap(body, Look.Picture, () => MainWindow.Now.Open(Library.Now[g.Id] ?? g)) { Game = g };
    }
    /// <summary>A search result with its store. Steam's open inside Medium, the others through CheapShark's link.</summary>
    public static Tap Priced(Deal d, double width = 268)
    {
        var g = d.Store != Store.Steam || d.SteamId is not { } id ? null : Library.Now.Steam(id) ?? new Game { Id = $"steam:{id}", Name = d.Name, Store = Store.Steam, SteamId = id, Owned = false, Link = $"steam://rungameid/{id}", Wide = d.Wide };
        var owned = d.SteamId is { } n && Library.Now.Has(n);
        var price = Kit.Row(8, owned || d.Discount == 0 ? null : Percent(d.Discount), Kit.T(owned ? L("In deiner Mediathek", "In your library") : d.Price, 12.5, FontWeight.SemiBold, 0.75), owned || d.Before is null ? null : Old(d.Before)); price.Height = 20;
        var where = Kit.T(d.Also is { } also && !owned ? $"{d.Store.Title()} · {also.Store.Title()} {also.Price}" : d.Store.Title(), 12, FontWeight.Medium, 0.5).With(t => t.MaxWidth = width);
        var body = Kit.Col(5, g is not null ? Kit.Art(g, true, width, width * 215 / 460, 12) : Kit.Art(d.Wide, width, width * 215 / 460, 12), new GlidingName(d.Name, 13.5, FontWeight.SemiBold, 1, width), price, where);
        return new Tap(body, Look.Picture, () => { if (g is not null) MainWindow.Now.Open(Library.Now[g.Id] ?? g); else Opener.Open(d.Link); }) { Game = g };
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
    private readonly StackPanel below = Kit.Col(30);
    private readonly Scroller page;
    private string rows = "";
    private bool here;
    private Control? words;
    private readonly List<Tap> arrows = [];
    private readonly Turning name = new(42, FontWeight.Bold), line = new(14.5, FontWeight.Medium, 0.62);
    /// <summary>The white button stands exactly below the middle of the name; the age left of it, the dice right.</summary>
    private readonly Around buttons = new(14);
    private readonly Seal seal = new(42);
    private readonly Tap age, dice;
    private Tap? white;
    private string? whiteSays;
    private int stood = -1;
    /// <summary>The game that stood in front before a setting made this page anew.</summary>
    private string? keep;

    public override string Tab => "home";
    public override Game? Subject => Flow.Current;
    public override double SceneStrength => 0.55;
    /// <summary>The download that the chosen game's button shows, and the game whose download has just ended.</summary>
    private Ring? ring; private string? loads, done;
    public override Tap? FirstTap => Flow.Games.Count > 0 ? covers : white;
    public override Game? Pointed => KeyCursor.Current is null || KeyCursor.Current == covers || KeyCursor.Current.Game is null ? Flow.Current : KeyCursor.Current.Game;
    /// <summary>What the white button does right now.</summary>
    public string Verb { get; private set; } = "";

    public HomePage(string? keep = null)
    {
        this.keep = keep;
        covers = new Tap(Flow, Look.Picture, () => white?.Push())
        {
            LeavesWhite = true, Cursor = Avalonia.Input.Cursor.Default,
            Steers = w => { if (w == Way.Left) { Flow.Step(-1); return true; } if (w == Way.Right) { Flow.Step(1); return true; } return false; }
        };
        covers.Spot = () => new Rect(0, Flow.Top, covers.Bounds.Width, Flow.CoverHeight);   // the page is larger: nothing would lie below it
        Flow.Open = MainWindow.Now.Open;
        Flow.Chose = _ => { Words(); MainWindow.Now.Behind(); };
        age = new Tap(seal, Look.Bare, () => { if (Flow.Current is { } g && Ages.Of(g) is { } r) Window.Show(Why(g, r)); }) { Corner = 100, Inset = new(4), KeepsColors = true, VerticalAlignment = VerticalAlignment.Center };
        ToolTip.SetShowDelay(age, 600);
        dice = Kit.IconButton("dice", L("Was passt heute?", "What Fits Today?"), () => { dice!.Sign()?.Tumble(); Window.Show(new Tonight()); }, Look.Soft, 42).Margin(4, 0, 4, 0);   // as wide as the age on the other side
        hero.Children.Add(covers);
        hero.Children.Add(Kit.Col(5, name, line, buttons.Margin(0, 14, 0, 0)).With(c => { c.VerticalAlignment = VerticalAlignment.Bottom; c.Margin = new(40, 0, 40, 46); words = c; }));
        foreach (var (icon, side, by) in new[] { ("chevron.left", HorizontalAlignment.Left, -1), ("chevron.right", HorizontalAlignment.Right, 1) })
            hero.Children.Add(Kit.IconButton(icon, by < 0 ? L("Vorheriges", "Previous") : L("Nächstes", "Next"), () => Flow.Step(by), Look.Soft, 40).With(t => { t.HorizontalAlignment = side; t.Margin = new(16, 0, 16, 60); t.KeyStop = false; t.ZIndex = 3; t.Opacity = 0; t.IsHitTestVisible = false; t.Transitions = [new Avalonia.Animation.DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(260) }]; arrows.Add(t); }));
        hero.Background = Brushes.Transparent;
        hero.PointerMoved += (_, e) => { var p = e.GetPosition(Flow); Arrows(ArrowAt(p.X, p.Y, Flow.Bounds.Width, Flow.Top, Flow.CoverHeight)); }; hero.PointerExited += (_, _) => Arrows(0);
        hero.PointerWheelChanged += (_, e) => Flow.Wheel(e);
        page = new Scroller(Kit.Col(0, hero, below));
        // Over the covers the wheel moves the covers, as always; anywhere else it goes down to the rows.
        page.Leaves = e => { if (below.Children.Count == 0) return true; var at = e.GetPosition(Flow); return page.Aim < 1 && at.Y >= Flow.Top && at.Y <= Flow.Top + Flow.CoverHeight; };
        Children.Add(page);
        SecondStore.Now.Changed += Rows; AlmostStore.Now.Changed += Rows;
        Library.Now.Changed += Fill;
        Launcher.Now.Changed += Words; Launcher.Now.Seen += Words; Ages.Changed += Words;
        Fill();
    }
    /// <summary>A setting made this page anew.</summary>
    public void Retire() { SecondStore.Now.Changed -= Rows; AlmostStore.Now.Changed -= Rows; Library.Now.Changed -= Fill; Launcher.Now.Changed -= Words; Launcher.Now.Seen -= Words; Ages.Changed -= Words; Flow.Active = false; }
    /// <summary>Two seconds of an old joke.</summary>
    public void Lives()
    {
        if (Flow.Current is null) return;
        joke = true; name.Show(L("30 Extraleben", "30 extra lives"), 1); Flow.Whirl(); double t = 0;
        Clock.Run(dt => { if (!joke) return false; if ((t += dt) < 2) return true; Enough(); return false; });
    }
    private bool joke;
    private void Enough() { joke = false; if (Flow.Current is { } g) name.Show(g.Name, 1); }
    public override bool Back() { if (!joke) return false; Enough(); return true; }

    public override void Came() { here = true; Flow.Active = true; Flow.Again(); Words(); Rows(); Ask(); }
    public override void Left() => here = false;
    /// <summary>Steam is asked in the background; a row comes when it answers.</summary>
    private void Ask() { if (!here || !Library.Now.Loaded) return; _ = SecondStore.Now.Look(); _ = AlmostStore.Now.Fetch(); }
    private void Rows()
    {
        var mark = HomeRows.Mark();
        if (mark == rows) return;
        rows = mark; below.Children.Clear(); below.Children.AddRange(HomeRows.Build());
        below.Margin = new(0, 8, 0, below.Children.Count > 0 ? 50 : 0);
        if (below.Children.Count == 0) page.Jump(0);
        InvalidateMeasure();
    }

    public override void WindowActive(bool yes) { Flow.WindowActive = yes; if (yes) Flow.Again(); }

    public static double CoverRoom(Size size) => Math.Clamp(Math.Min((size.Height - 205 - 66) * 0.86, size.Width * 0.5), 150, 780);
    protected override Size MeasureOverride(Size size)
    {
        // Name, line and button need 205; the reflection may run in behind them.
        // On big windows the covers stop growing: what is left over goes above them, between them and the name, and below the button.
        // With rows below, the first one's title looks in from the edge.
        var first = below.Children.Count > 0 ? size.WithHeight(Math.Max(420, size.Height - 40)) : size;
        if (!double.IsInfinity(first.Height) && !(Math.Abs(hero.Height - first.Height) <= 0.5)) hero.Height = first.Height;
        double room = first.Height - 205 - 66, high = CoverRoom(first);
        var spare = Math.Max(0, room - high / 0.86);
        Flow.Fit(high, 82 + spare * 0.4);
        words!.Margin = new(40, 0, 40, 46 + Math.Floor(spare * 0.4));
        return base.MeasureOverride(size);
    }

    private void Fill()
    {
        var lib = Library.Now;
        var recent = lib.Recent();
        if (!recent.SequenceEqual(Flow.Games)) { Flow.Show(recent, recent.Any(g => g.Id == keep) ? keep : null); keep = null; Ages.Need(recent); }
        Words(); MainWindow.Now.Behind(); Rows(); Ask();
    }

    private void Words()
    {
        // The covers' own direction: the next game comes from the right.
        var way = stood < 0 || !Flow.Active ? 0 : Math.Sign(Flow.Index - stood);
        stood = Flow.Current is null ? -1 : Flow.Index;
        if (Flow.Current is not { } g)
        {
            covers.KeyStop = false; Flow.InvalidateVisual();
            name.Show(Library.Now.Loaded ? L("Noch keine Spiele", "No Games Yet") : "", 0);
            line.Show(Library.Now.Loaded ? L("Medium findet Spiele von Steam, Epic Games, GOG und itch.io von selbst.", "Medium finds games from Steam, Epic Games, GOG and itch.io by itself.") : "", 0);
            buttons.Children.Clear(); buttons.Main = null; whiteSays = null;
            if (Library.Now.Loaded)
            {
                buttons.Children.Add(white = Kit.Button(L("Programm hinzufügen", "Add a Program"), "plus", Look.White, Pick.Program, 15));
                if (!SteamAccount.SignedIn) buttons.Children.Add(Kit.Button(L("Mit Steam verbinden", "Connect to Steam"), "person", Look.Soft, () => Window.Show(new SteamSignIn())));
            }
            foreach (var a in arrows) a.IsVisible = false;
            Verb = Library.Now.Loaded ? L("Programm hinzufügen", "Add a Program") : "";
            Hints(); return;
        }
        covers.KeyStop = true;
        foreach (var a in arrows) a.IsVisible = Flow.Games.Count > 1;
        // The same game with news changes its words in place.
        if (way != 0) { joke = false; done = null; }
        if (!joke) name.Show(g.Name, way);
        line.Show(Subline(g), way);
        Verb = PlayWord(g).Name;
        var ended = loads == g.Id && g is { Installed: true, Progress: null };
        loads = g is { Installed: false, Progress: not null } ? g.Id : null;
        if (ended && ring is not null) Finish(g, ring);
        else if (loads is not null && ring is not null) ring.Part = g.Progress ?? 0;
        // The button stays the same one while it says the same: nothing is built for a step.
        if (whiteSays != Verb && done is null)
        {
            ring = null;
            var fresh = PlayButton(() => Flow.Current, g, 16, r => ring = r);
            // From cover to cover it stays the same button: only its words turn over.
            if (whiteSays is not null && white?.Content is Wording w && fresh.Content is Wording next) { var words = next.Now; next.Children.Clear(); w.Show(words, way == 0 ? 1 : way); }
            else { buttons.Children.Clear(); buttons.Children.Add(age); buttons.Children.Add(fresh); buttons.Children.Add(dice); buttons.Main = white = fresh; }
            whiteSays = Verb;
        }
        dice.IsVisible = Flow.Games.Count > 2;
        var rating = Ages.Of(g);
        seal.Show(rating?.Age, way);
        age.KeyStop = age.IsHitTestVisible = rating is not null;
        if (rating is null && KeyCursor.Current == age) KeyCursor.Choose(white, false);
        ToolTip.SetTip(age, rating?.Title); Avalonia.Automation.AutomationProperties.SetName(age, rating?.Title ?? "");
        Hints();
        static void Hints() => Avalonia.Threading.Dispatcher.UIThread.Post(() => MainWindow.Now.PaintHints());
    }
    /// <summary>The ring closes and becomes a tick, and a moment later the button says "Play". Pressed before, it already plays.</summary>
    private void Finish(Game g, Ring shown)
    {
        done = g.Id; shown.Finish(); double t = 0;
        Clock.Run(dt => { if (done != g.Id) return false; if ((t += dt) < 1.5) return true; done = null; Words(); return false; });
    }
    /// <summary>How a game got its age, and why.</summary>
    private static Dialog Why(Game g, AgeRating r)
    {
        var sign = new Seal(92); sign.Show(r.Age, 0);
        var how = Kit.T(r.How, 14, FontWeight.Normal, 0.85, true).With(t => { t.Width = 330; });
        var col = Kit.Col(16, Kit.T(g.Name, 14, FontWeight.Medium, 0.7), Kit.Row(22, sign, how));
        var why = r.Why();
        col.Children.Add(Kit.T(L("Warum dieses Alter?", "Why This Age?"), 16, FontWeight.Bold).Margin(0, 6, 0, 0));
        if (why.Count == 0) col.Children.Add(Kit.T(r.Age == 0 ? L("Es kommt nichts vor, was für jüngere Kinder ein Problem wäre.", "Nothing in it would be a problem for younger children.") : L("Steam gibt für dieses Spiel keine Gründe weiter.", "Steam passes on no reasons for this game."), 14, FontWeight.Normal, 0.85, true));
        foreach (var (title, text) in why.Take(6)) col.Children.Add(Kit.Col(1, Kit.T(title, 14.5, FontWeight.SemiBold), Kit.T(text, 13, FontWeight.Normal, 0.7, true)));
        return new Dialog(r.Title, col, 500, (L("Verstanden", "Got It"), null));
    }
    /// <summary>Only somebody with a mouse needs them, and only the one on the side the mouse goes to: on the way to the button they would come and go.
    /// They wait a moment before they come and stay a moment before they fade: a mouse that only passes by, or touches the edge of the screen, makes nothing blink.</summary>
    private void Arrows(int side)
    {
        if (side == aim) return;
        var mine = ++aims; aim = side;
        Avalonia.Threading.DispatcherTimer.RunOnce(() =>
        {
            if (mine != aims) return;
            for (var i = 0; i < arrows.Count; i++) { var on = side == (i == 0 ? -1 : 1); arrows[i].Opacity = on ? 1 : 0; arrows[i].IsHitTestVisible = on; }
        }, TimeSpan.FromMilliseconds(side == 0 ? 600 : 120));
    }
    private int aim, aims;
    /// <summary>For the test tool: "left right" as 0 or 1.</summary>
    public string ArrowsShown => string.Join(" ", arrows.Select(a => a.Opacity > 0.5 ? 1 : 0));
    /// <summary>-1 left, 1 right, 0 none: the outer fifth of the page, as high as the covers. The same rule stands in the Mac's CoverFlow.swift.</summary>
    public static int ArrowAt(double x, double y, double width, double top, double height) => y < top || y > top + height || x < 0 || x > width ? 0 : x < width * 0.2 ? -1 : x > width * 0.8 ? 1 : 0;

    public static string Subline(Game g)
    {
        if (g.Progress is { } p && !g.Installed) return p > 0 ? L($"Wird geladen, {Percent(p)}", $"Downloading, {Percent(p)}") : L("Wartet auf den Download", "Waiting for the download");
        var parts = new List<string>();
        if (g.LastPlayed is { } t) parts.Add(Ago(t, DateTime.Now));
        if (g.Minutes > 0) parts.Add(Played(g.Minutes));
        if (g.Shared) parts.Add(L("Aus deiner Steam-Familie", "From your Steam family"));
        return parts.Count > 0 ? string.Join(" · ", parts) : g.Installed ? L("Noch nicht gespielt", "Not played yet") : L("Nicht installiert", "Not installed");
    }
    public static (string Name, string Icon) PlayWord(Game g) => Launcher.Now is { Starting: true, Running: { } r } && r.Id == g.Id ? (L("Startet …", "Starting…"), "play.fill") : Launcher.Now.Runs(g) ? (L("Läuft", "Running"), "play.fill")
        : g.Installed || g.Link is null ? (L("Spielen", "Play"), "play.fill") : g is { Progress: not null, Store: Store.Steam } ? (L("Download ansehen", "View Download"), "arrow.down.circle") : (L("Installieren", "Install"), "tray.and.arrow.down");
    public static Tap PlayButton(Game g, double size) => PlayButton(() => g, g, size);
    /// <summary>`which`: the game that counts when it is pressed.</summary>
    private static Tap PlayButton(Func<Game?> which, Game now, double size, Action<Ring>? loads = null)
    {
        var (word, icon) = PlayWord(now);
        Tap? t = null;
        t = Kit.Worded(word, icon, Look.White, () => { if (which() is not { } g) return; if (g is { Installed: false, Progress: not null, Store: Store.Steam }) Opener.Open("steam://open/downloads"); else { if (g.Installed) t?.Sign()?.Nudge(); MainWindow.Now.Play(g); } }, size);
        // A download shows how far it is where its icon stood.
        if (loads is not null && now is { Installed: false, Progress: { } part } && t.Content is Wording { Now: StackPanel row } && row.Children[0] is Icon) { var ring = new Ring(size * 1.3, part); row.Children[0] = ring; loads(ring); }
        return t;
    }
}
