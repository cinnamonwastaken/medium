using Avalonia.Platform.Storage;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Threading;
using Avalonia.VisualTree;
using static Medium.Text;

namespace Medium;

/// <summary>A page fills the window below the bar.</summary>
public abstract class Page : Panel
{
    protected static MainWindow Window => MainWindow.Now;
    /// <summary>Whose colours lie behind the page.</summary>
    public virtual Game? Subject => null;
    public virtual double SceneStrength => 0;
    public virtual string? Tab => null;
    /// <summary>What the arrow keys start with: the first game in sight, unless the page knows better.</summary>
    public virtual Tap? FirstTap => this.GetVisualDescendants().OfType<Tap>().FirstOrDefault(t => t.Game is not null && t.IsEffectivelyVisible);
    /// <summary>What was chosen when the page was left.</summary>
    public Tap? Last { get; set; }
    /// <summary>Which look the page was built with; a setting may have changed it since.</summary>
    public static int Version { get; set; }
    public int Made { get; } = Version;
    /// <summary>The same page, built anew.</summary>
    public virtual Page Fresh() => this;
    /// <summary>An arrow key that found nothing on the page.</summary>
    public virtual void Edge(Way way) { }
    /// <summary>A key while a text field of the page has the keys. true: taken.</summary>
    public virtual bool Typed(Avalonia.Input.Key key) => false;
    /// <summary>Something it was built from has changed: it has to be built anew.</summary>
    public virtual bool Stale => Made != Version;
    public virtual void Came() { }
    public virtual void Left() { }
    /// <summary>true: the page took it for itself.</summary>
    public virtual bool Back() => false;
    public virtual void WindowActive(bool yes) { }
    /// <summary>The game an X or Y on the controller means.</summary>
    public virtual Game? Pointed => KeyCursor.Current?.Game;
}

/// <summary>The bar's places stand in the middle, but always make way for the icons and window buttons on the right.</summary>
file sealed class Bar : Panel
{
    protected override Size MeasureOverride(Size s) { foreach (var c in Children) c.Measure(new(double.PositiveInfinity, s.Height)); return new(double.IsInfinity(s.Width) ? 0 : s.Width, 60); }
    protected override Size ArrangeOverride(Size s)
    {
        double tabs = Children[0].DesiredSize.Width, right = Children[1].DesiredSize.Width;
        var x = Math.Max(8, Math.Min((s.Width - tabs) / 2, s.Width - right - tabs - 14));
        Children[0].Arrange(new(x, 0, tabs, s.Height));
        Children[1].Arrange(new(s.Width - right, 0, right, s.Height));
        // What is playing shows where there is room for it.
        if (Children.Count > 2) { var w = Children[2].DesiredSize.Width; Children[2].Arrange(new(w < x - 10 ? 0 : -5000, 0, w, s.Height)); }
        return s;
    }
}

public sealed class MainWindow : Window
{
    public static MainWindow Now { get; private set; } = null!;
    private readonly Panel stage = new(), pages = new(), over = new(), whole = new(), ghosts = new() { IsHitTestVisible = false }, caption = new() { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
    private readonly LayoutTransformControl zoom = new();
    private readonly Backdrop backdrop = new();
    private readonly Border bar = new(), hints = new();
    private readonly List<Page> way = [];
    private Page? page;
    private HomePage home = null!;
    public Pad Pad { get; } = new();
    public Color Tint => backdrop.Tint;
    public bool BigPicture { get; private set; }
    public Page? Page => page;
    public HomePage Home => home;
    private bool padUsed, declined;
    /// <summary>The user holds a controller rather than the mouse or the keyboard.</summary>
    public bool PadUsed => padUsed;
    /// <summary>Pictures for checking want Big Picture in a window.</summary>
    public bool KeepWindow { get; set; }
    /// <summary>Keys that must be let go before they count again: holding Enter would press what comes next as well.</summary>
    private static readonly Key[] once = [Key.Enter, Key.Space, Key.X, Key.Y, Key.Escape, Key.Back, Key.F5, Key.F11];
    private readonly HashSet<Key> down = [];
    /// <summary>How the user left the window, apart from minimized and Big Picture.</summary>
    private WindowState settled;
    /// <summary>Lies over everything while a controller is used: what is below would show its own mouse pointer.</summary>
    private readonly Panel shield = new() { Background = Brushes.Transparent, Cursor = new Cursor(StandardCursorType.None), IsVisible = false };
    private Point? mouse;

    public MainWindow()
    {
        Now = this;
        Title = "Medium";
        Clock.AskWindows();
        using (var icon = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("medium.ico")) if (icon is not null && OperatingSystem.IsWindows()) Icon = new WindowIcon(icon);
        // The last size may come from a larger screen.
        var spot = Settings.Now is { Left: { } left, Top: { } top } ? new PixelPoint(left, top) : (PixelPoint?)null;
        // The screen it stood on last, if that one is still there.
        var its = spot is { } at ? Screens.All.FirstOrDefault(s => On(at, s.WorkingArea)) : null;
        var most = (its ?? Screens.Primary) is { } main ? main.WorkingArea.Size.ToSize(main.Scaling) : new Size(4000, 3000);
        MinWidth = Math.Min(900, most.Width); MinHeight = Math.Min(600, most.Height);   // small tablets at 150 % have less
        Width = Math.Max(Math.Min(Settings.Now.Width, most.Width), MinWidth); Height = Math.Max(Math.Min(Settings.Now.Height, most.Height), MinHeight);
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        if (its is not null) { WindowStartupLocation = WindowStartupLocation.Manual; Position = Inside(spot!.Value, PixelSize.FromSize(new(Width, Height), its.Scaling), its.WorkingArea); }
        if (Settings.Now.Maximized) WindowState = WindowState.Maximized;
        Background = Brushes.Black;
        FontFamily = Kit.Body; Foreground = Brushes.White;
        ExtendClientAreaToDecorationsHint = true; ExtendClientAreaChromeHints = ExtendClientAreaChromeHints.NoChrome; ExtendClientAreaTitleBarHeightHint = -1;
        Clock.Window = this;

        bar.VerticalAlignment = VerticalAlignment.Top; bar.Height = 60;
        hints.VerticalAlignment = VerticalAlignment.Bottom;
        stage.Children.Add(pages); stage.Children.Add(bar); stage.Children.Add(ghosts); stage.Children.Add(over); stage.Children.Add(hints); stage.Children.Add(caption);
        zoom.Child = stage;
        whole.Children.Add(backdrop); whole.Children.Add(zoom); whole.Children.Add(shield); whole.Children.Add(sweeper);
        Content = whole;

        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, (_, e) => { if (!e.Handled) e.DragEffects = Introduced && e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None; });
        AddHandler(DragDrop.DropEvent, (_, e) => { if (e.Handled || !Introduced) return; e.Handled = true; if ((e.DataTransfer.TryGetFiles() ?? []).Select(f => f.TryGetLocalPath()).OfType<string>().FirstOrDefault(p => Page?.Subject is { } g ? Take(p, g) : Take(p, null)) is null) Log.Write("drop", "nothing for Medium"); });

        KeyCursor.Areas = () => over.Children.LastOrDefault(c => c is Dialog) is { } d ? [d] : page is null ? [] : [page, bar];
        KeyCursor.First = () => over.Children.OfType<Dialog>().LastOrDefault() is { } d ? d.FirstTap : page?.FirstTap;
        KeyCursor.Changed += PaintHints;
        KeyCursor.Nowhere = w => { if (!over.Children.OfType<Dialog>().Any()) page?.Edge(w); };
        AddHandler(KeyDownEvent, (s, e) =>
        {
            // In a text field too: there Enter goes on to the next page, where it would still be held.
            if (once.Contains(e.Key) && !down.Add(e.Key) && (e.Key is Key.Enter or Key.Escape || FocusManager?.GetFocusedElement() is not TextBox)) { e.Handled = true; return; }
            Keys(s, e);
        }, RoutingStrategies.Tunnel);
        AddHandler(KeyUpEvent, (_, e) => down.Remove(e.Key), RoutingStrategies.Tunnel, true);
        AddHandler(PointerMovedEvent, (_, e) =>
        {
            // A resting mouse no longer lights things up when the page moves below it.
            var p = e.GetPosition(this);
            mouse ??= p;   // stays until the way is long enough: slow steps add up
            if (Math.Abs(p.X - mouse.Value.X) <= 2 && Math.Abs(p.Y - mouse.Value.Y) <= 2) return;
            mouse = p; MouseUsed();
        }, RoutingStrategies.Tunnel, true);
        AddHandler(PointerPressedEvent, (_, e) =>
        {
            if (e.GetCurrentPoint(this).Properties.IsXButton1Pressed) { GoBack(); e.Handled = true; return; }
            if (Below(e) is not { } b) return;
            e.Handled = true; e.Pointer.Capture(b);   // the release must arrive there too
            b.RaiseEvent(new PointerPressedEventArgs(b, e.Pointer, this, e.GetPosition(this), e.Timestamp, e.GetCurrentPoint(this).Properties, e.KeyModifiers, e.ClickCount));
        }, RoutingStrategies.Tunnel);
        AddHandler(PointerWheelChangedEvent, (_, e) =>
        {
            if (Below(e) is not { } b) return;
            e.Handled = true;
            b.RaiseEvent(new PointerWheelEventArgs(b, e.Pointer, this, e.GetPosition(this), e.Timestamp, e.GetCurrentPoint(this).Properties, e.KeyModifiers, e.Delta));
        }, RoutingStrategies.Tunnel);

        Pad.Pressed += PadPressed;
        Pad.Moved += w => { padUsed = true; shield.IsVisible = true; KeyCursor.Move(w); Coded(CodeOf(w)); };
        Pad.Scrolled += y => { if (Visuals().OfType<Scroller>().FirstOrDefault(s => !s.Sideways) is { } s) s.Go(s.Aim + y * 26); };
        Pad.Changed += () => { PaintBar(); PaintHints(); if (Pad.Connected && Settings.Now.BigPictureOnPad && !declined && !BigPicture && IsActive && !over.Children.Any(c => c is Opening or Introduction)) SetBigPicture(true); };

        Library.Now.Changed += () => PaintBar();
        Library.Now.NotSaved += () => Avalonia.Threading.Dispatcher.UIThread.Post(() => Say(L("Nicht gespeichert", "Not saved"), L("Medium kann seine Datei mit Favoriten, Wünschen und Sammlungen gerade nicht schreiben. Prüf, ob auf dem Laufwerk noch Platz ist.", "Medium cannot write its file with favourites, wishes and collections right now. Check whether the drive has space left.")));
        global::Medium.Launcher.Now.Changed += GameChanged;
        Settings.Changed += Rebuild;
        Activated += (_, _) => { Clock.AskWindows(); Pad.Front(true); page?.WindowActive(true); if (Library.Now.Loaded) _ = Library.Now.Refresh(); };
        Deactivated += (_, _) => { Sweep(15000); down.Clear(); Pad.Front(false); page?.WindowActive(false); };
        // A download is only seen by looking.
        var look = new DispatcherTimer { Interval = TimeSpan.FromSeconds(5) };
        look.Tick += (_, _) => { if (IsActive && Library.Now.Games.Any(g => g is { Installed: false, Progress: not null })) _ = Library.Now.Refresh(); };
        look.Start();
        Build();
    }
    private void MouseUsed() { KeyCursor.Mouse(); if (padUsed) { padUsed = false; PaintHints(); } shield.IsVisible = false; }
    /// <summary>What a click or the wheel means while the shield still lies above it; null without the shield.</summary>
    private InputElement? Below(PointerEventArgs e)
    {
        if (!shield.IsVisible) return null;
        MouseUsed();
        return this.InputHitTest(e.GetPosition(this)) as InputElement;
    }
    private IEnumerable<Visual> Visuals() => ((Visual?)over.Children.OfType<Dialog>().LastOrDefault() ?? page)?.GetVisualDescendants() ?? [];

    private void Build()
    {
        home = new HomePage();
        way.Clear();
        PaintBar(); PaintHints();
        Turn(home, false);
    }

    /// <summary>A setting that changes how everything looks: the pages are made anew, the user stays where they were.</summary>
    private void Rebuild()
    {
        var open = page;
        var scroll = open?.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(s => !s.Sideways)?.Aim ?? 0;
        var chosen = open is null || KeyCursor.Current is not { } now ? -1 : open.GetVisualDescendants().OfType<Tap>().ToList().IndexOf(now);
        var game = home.Flow.Current?.Id;
        home.Retire(); swap?.Invoke();
        Page.Version++; Cases.Restyle(); Drop();
        home = new HomePage(game);
        backdrop.Again();
        if (open is HomePage or null) way.Clear(); else { way.RemoveAll(p => p is HomePage); way.Insert(0, home); }
        if (open is SettingsPage s) { Turn(new SettingsPage(s.Topic), false); Dispatcher.UIThread.Post(() => page?.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(x => !x.Sideways)?.Jump(scroll), DispatcherPriority.Loaded); if (chosen >= 0) Dispatcher.UIThread.Post(() => { if (page?.GetVisualDescendants().OfType<Tap>().ElementAtOrDefault(chosen) is { } same) KeyCursor.Choose(same, false); }, DispatcherPriority.Loaded); }
        else if (open is HomePage or null) Turn(home, false);
        else if (open.Tab is not null) Turn(Anew(open), false);
        PaintBar(); PaintHints(); _ = Prepare(1500);
    }

    protected override async void OnOpened(EventArgs e)
    {
        base.OnOpened(e);
        Pad.Start(); PhoneLink.Now.Start();
        Pc.Screens = string.Join(" + ", Screens.All.Select(p => $"{p.Bounds.Width} x {p.Bounds.Height} at {p.Scaling * 100:0} %"));
        var s = Settings.Now;
        var style = Openings.Next(s.Opening, s.LastOpening, Clock.Moves);
        if (s.Opening == OpeningStyle.Changing && style != OpeningStyle.Fade) { s.LastOpening = style; Settings.Save(false); }
        var opening = new Opening(style);
        over.Children.Add(opening); caption.IsVisible = false;
        var ready = Library.Now.Refresh(true);
        var ahead = Ahead(opening); _ = Task.WhenAll(ready, ahead).ContinueWith(t => { if (t.IsCompletedSuccessfully) Timing.HomeStands(); }, TaskScheduler.Default);
        await opening.Play(Task.WhenAll(ready, ahead));
        InstallOffer.Come(); ReportQuestion.Come(); TroubleOffer.Come(); global::Medium.Launcher.Now.Follow(); Discord.Follow();
        if (!s.Introduced) await opening.Stand();
        if (!over.Children.Contains(opening)) return;
        Open(opening);
        Boost.Recover();
        if (Settings.Now.SteamHead == SteamHead.Start) Boost.WarmSteam();
        // Skipped, the games may still be on their way: without them there is nothing to prepare.
        await Task.WhenAny(ready, Task.Delay(1500));
        _ = Prepare(700);
        _ = Task.Run(async () => { await Task.Delay(30000); Pictures.Tidy(); });
        Updater.Watch(); Notice.WatchSales(); RecapCard.Follow(); RefundLine.Watch();
    }
    /// <summary>The opening makes way: for the introduction, which takes over its word, or for Home. From now on everything can be used.</summary>
    private void Open(Opening opening)
    {
        over.Children.Remove(opening);
        caption.IsVisible = !BigPicture;
        if (!Settings.Now.Introduced) { Settings.Now.SeenNews = News.All.FirstOrDefault()?.Version ?? ""; Introduce(true); return; }   // everything is new to somebody new
        ghosts.Children.Add(opening); opening.Leave(() => ghosts.Children.Remove(opening));
        if (page == home) home.Flow.Gather();
        PaintHints(); if (Pad.Connected && Settings.Now.BigPictureOnPad && !BigPicture) SetBigPicture(true);
        // Once the covers stand.
        DispatcherTimer.RunOnce(() => { if (!over.Children.Any()) NewsDialog.Come(); }, TimeSpan.FromSeconds(1.2));
    }
    /// <summary>The pop-up that lies in front.</summary>
    public Dialog? Front => over.Children.OfType<Dialog>().LastOrDefault();
#if DEBUG
    /// <summary>For pictures: the opening in one of its ways, and what follows it.</summary>
    public Opening ShowOpening(OpeningStyle style) { var o = new Opening(style); over.Children.Add(o); caption.IsVisible = false; return o; }
    public void EndOpening() { if (over.Children.OfType<Opening>().FirstOrDefault() is { } o) Open(o); }
    public void SkipOpening() { over.Children.Clear(); caption.IsVisible = !BigPicture; _ = Prepare(250); }
#endif

    /// <summary>The questions of the first start; Settings can show them again.</summary>
    public void Introduce() => Introduce(false);
    private void Introduce(bool opened) { if (!over.Children.OfType<Introduction>().Any()) Show(new Introduction(opened)); }

    /// <summary>Enough of the window's top lies on this screen to find it again. A maximised one begins a little outside.</summary>
    public static bool On(PixelPoint at, PixelRect screen) => screen.Contains(new PixelPoint(at.X + 60, at.Y + 20));
    /// <summary>The same place, moved so far that all of it can be seen.</summary>
    public static PixelPoint Inside(PixelPoint at, PixelSize size, PixelRect screen) => new(
        Math.Max(screen.X, Math.Min(at.X, screen.Right - size.Width)), Math.Max(screen.Y, Math.Min(at.Y, screen.Bottom - size.Height)));

    protected override void OnClosing(WindowClosingEventArgs e)
    {
        // Alt+F4 and the taskbar, while a pop-up holds something that would be lost.
        if (e is { CloseReason: WindowCloseReason.WindowClosing, IsProgrammatic: false } && Asks()) e.Cancel = true;
        base.OnClosing(e);
        if (e.Cancel) return;
        Settings.Now.Maximized = settled == WindowState.Maximized;
        if (!BigPicture && WindowState == WindowState.Normal) { Settings.Now.Width = ClientSize.Width; Settings.Now.Height = ClientSize.Height; }
        if (!BigPicture && WindowState is WindowState.Normal or WindowState.Maximized) (Settings.Now.Left, Settings.Now.Top) = (Position.X, Position.Y);
        Settings.Save(false);
        global::Medium.Launcher.Now.Settle();
        PhoneLink.Now.Stop();
        Boost.End();
    }
    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs c)
    {
        base.OnPropertyChanged(c);
        // Maximised, Windows lets the window stick out over the screen's edges.
        if (c.Property == OffScreenMarginProperty) zoom.Margin = OffScreenMargin;
        if (c.Property == WindowStateProperty && !BigPicture && WindowState is WindowState.Normal or WindowState.Maximized) settled = WindowState;
        // Coming back from the taskbar, Windows makes a normal window of it.
        if (c.Property == WindowStateProperty && BigPicture && !KeepWindow && WindowState is WindowState.Normal or WindowState.Maximized) Dispatcher.UIThread.Post(() => { if (BigPicture && !KeepWindow && WindowState is WindowState.Normal or WindowState.Maximized) WindowState = BigPicture ? WindowState.FullScreen : WindowState; });
        if (c.Property == WindowStateProperty) { PaintBar(); if (WindowState == WindowState.Minimized) { page?.WindowActive(false); LieDown(); } else if (lies) { lies = false; _ = Prepare(2500); } }
        if (c.Property == ClientSizeProperty)
        {
            if (BigPicture) Zoom();
            // Windows may change the size again in the middle of a layout: measure once more when it is over.
            Dispatcher.UIThread.Post(() => page?.InvalidateMeasure(), DispatcherPriority.Background);
            if (places.Count > 0) _ = Prepare(700);   // the waiting pages get the new size in a quiet moment, not when they are opened
        }
    }
    public void ComeForward() { if (WindowState == WindowState.Minimized) WindowState = BigPicture ? WindowState.FullScreen : settled; Activate(); }

    private string? arrived;
    /// <summary>A friend's disc came by a link or a file. It waits until nothing else covers Medium; the newest one counts.</summary>
    /// <summary>Nothing lies over the page that a dropped file would disturb.</summary>
    private bool Introduced => Settings.Now.Introduced && over.Children.Count == 0;
    /// <summary>A file dropped onto the window: a program becomes a game, a picture the front of the game whose page is open, a friend's disc is unwrapped.</summary>
    private bool Take(string path, Game? g)
    {
        switch (Path.GetExtension(path).ToLowerInvariant())
        {
            case ".exe" or ".lnk": Pick.Add(path); return true;
            case ".medium": if (Arrivals.TextOf([path]) is { } text) Arrive(text); return true;
            case ".png" or ".jpg" or ".jpeg" or ".webp" when g is { Owned: true }: var d = new Designer(g, side: Designer.Side.Front); Show(d); d.Wear(path); return true;
            default: return false;
        }
    }
    public async void Arrive(string text)
    {
        var waits = arrived is not null; arrived = text;
        if (waits) return;
        while (!Settings.Now.Introduced || starts || over.Children.Any(c => c is Opening or Introduction or LaunchView) || !IsVisible) await Task.Delay(200);
        text = arrived; arrived = null;
        if (over.Children.LastOrDefault() is ParcelDialog or OpenDialog) ((Dialog)over.Children[^1]).Close();
        Show(Parcel.Read(text, out var broken) is { } p ? new ParcelDialog(p) : new OpenDialog(OpenDialog.Words(broken)));
    }

    // MARK: Pages

    public void Go(Page next)
    {
        if (page is not null) way.Add(page);
        if (way.Count > 40) way.RemoveAt(1);
        Turn(next, true);
    }
    public void Open(Game g)
    {
        var from = page is HomePage && g.Id == home.Flow.Current?.Id ? home.Flow.Give(g) : null;
        Go(new GamePage(g, from));
    }
    /// <summary>One of the bar's places: the way back then starts there.</summary>
    public void Place(string name)
    {
        if (page?.Tab == name) { page.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(s => !s.Sideways)?.Go(0); return; }
        way.Clear();
        if (name != "home") way.Add(home);
        var next = name == "home" ? home : PlaceOf(name);
        if (next != home) { next.Last = null; next.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(s => !s.Sideways)?.Jump(0); }
        if (name == "home") home.Flow.Take(null);   // its case may have gone to a page further back
        Turn(next, true);
    }

    // The library, the shop and the wishlist are built once, in a quiet moment, and then only step forward: building one takes longer
    // than a picture may, and it did so exactly while the pages were moving.
    private readonly Dictionary<string, Page> places = [];
    private int preparing;
    private Page PlaceOf(string name)
    {
        if (places.TryGetValue(name, out var p)) { if (!p.Stale) return p; if (p != page) pages.Children.Remove(p); }
        return places[name] = name switch { "library" => new LibraryPage(), "shop" => new ShopPage(), "friends" => new FriendsPage(), _ => new WishPage() };
    }
    /// <summary>Gives the waiting pages away, e.g. their pictures while a game runs.</summary>
    private void Drop() { preparing++; foreach (var p in places.Values) if (p != page) pages.Children.Remove(p); places.Clear(); }
    /// <summary>While the opening's finished word stands still, nobody sees a pause: the pages are built then, not when the covers and the first disc move.</summary>
    private async Task Ahead(Opening opening)
    {
        if (!Settings.Now.Introduced || !Clock.Moves) return;   // the introduction makes everything anew; without movement no pause is seen
        while (!opening.Word.Stands || !Library.Now.Loaded) { await Task.Delay(30); if (!over.Children.Contains(opening)) return; }
        await Prepare(0, opening);
    }
    /// <summary>`cover`: what hides everything. As long as it does, nothing has to wait for a quiet moment.</summary>
    private async Task Prepare(int after, Opening? cover = null)
    {
        var mine = ++preparing;
        bool Hidden() => cover is not null && over.Children.Contains(cover);
        async Task Quietly() { if (!Hidden()) await Calm(); }
        Task Breathe() => Task.Delay(Hidden() ? 20 : 120);
        await Task.Delay(after);
        foreach (var name in new[] { "library", "shop", "wishes", "friends" })
        {
            await Quietly();
            if (mine != preparing || !Library.Now.Loaded || WindowState == WindowState.Minimized) return;
            if (page?.Tab != name) Settle(PlaceOf(name));
            await Breathe();
        }
        // Settings and the chosen game are made anew each time, but the first one of each takes the longest.
        if (!warm)
        {
            warm = true;
            // The covers' first fade makes the graphics driver build what it needs for it: 40 ms, better now than in the first change of pages.
            if (page == home && swap is null) { home.Opacity = 0.99; await Task.Delay(60); if (swap is null) home.Opacity = 1; }
            foreach (var make in new Func<Page?>[] { () => new SettingsPage(), () => home.Flow.Current is { } g ? new GamePage(g, null) : null })
            {
                await Quietly();
                if (make() is not { } p) continue;
                p.Opacity = 0; p.IsHitTestVisible = false; pages.Children.Insert(0, p); UpdateLayout(); pages.Children.Remove(p);
                await Breathe();
            }
        }
        if (cover is not null) return;   // the round after the opening does the rest
        // By now most pictures are there: seen once, they lie on the graphics chip.
        await Task.Delay(2500);
        foreach (var p in places.Values.ToList()) { await Calm(); if (mine != preparing) return; Settle(p); await Task.Delay(120); }
    }
    private bool warm;
    /// <summary>Waits until nothing moves: what comes from the net must not get in the way of the pictures of a movement.</summary>
    /// <summary>Minimized for a while, Medium holds no large pictures. The previews stay, so no case is empty when it comes back.</summary>
    private async void LieDown()
    {
        await Task.Delay(20_000);
        if (WindowState != WindowState.Minimized || lies) return;
        lies = true; Drop(); Pictures.MakeRoom(); Backdrop.Forget(); Sweep(0);
    }
    private bool lies;
    private int sweeps;
    private readonly Sweeper sweeper = new();
    /// <summary>Pictures nobody shows any more are given back in a quiet moment: by itself .NET waits until the memory runs short, and Medium only seemed to grow.</summary>
    private async void Sweep(int after)
    {
        var mine = ++sweeps;
        await Task.Delay(after); await Calm();
        if (mine != sweeps) return;
        await Task.Run(() => { GC.Collect(2, GCCollectionMode.Forced, false); GC.WaitForPendingFinalizers(); GC.Collect(2, GCCollectionMode.Forced, false); });
        if (mine != sweeps) return;
        whole.InvalidateVisual(); sweeper.Sweep();   // everything in sight is drawn once more just before, so none of it is taken away
    }
    public async Task Calm() { for (var n = 0; n < 150 && Clock.Moves && (swap is not null || page == home && home.Flow.Moving); n++) await Task.Delay(30); }
    /// <summary>Measures a waiting page and draws it once, too faint to see and behind the others: nothing is left to do when it opens.</summary>
    public async void Settle(Page p)
    {
        if (p == page || swap is not null || !places.ContainsValue(p)) return;
        if (!pages.Children.Contains(p)) pages.Children.Insert(0, p);
        p.Opacity = 0.005; p.IsHitTestVisible = false; p.IsVisible = true;
        UpdateLayout();
        await Task.Delay(60);
        if (p == page || p == going) return;   // opened meanwhile
        p.IsVisible = false; p.Opacity = 1;
    }
    /// <summary>The page that is on its way out.</summary>
    private Page? going;
    /// <summary>The page stands anew, e.g. because one of its choices is gone.</summary>
    public void Renew() { if (page is { } p) Turn(Anew(p), false); }
    private Page Anew(Page p)
    {
        if (p == home || p.Tab is not { } tab) return p.Fresh();
        if (places.GetValueOrDefault(tab) == p) places.Remove(tab);
        return PlaceOf(tab);
    }
    private Dialog? asking;
    /// <summary>true: something would be lost, and the question is up.</summary>
    private bool Asks()
    {
        if (asking is not null && over.Children.Contains(asking)) return true;
        if (over.Children.OfType<Dialog>().Select(d => d.Lost).LastOrDefault(q => q is not null) is not { } q) return false;
        asking = new Dialog(q.Title, Kit.T(q.Text, 14.5, FontWeight.Normal, 0.8, true), (Text.L("Weitermachen", "Keep Going"), null), (Text.L("Schließen", "Close"), Close));
        Show(asking);
        return true;
    }
    private void Quit() { if (!Asks()) Close(); }
    public bool GoBack()
    {
        if (over.Children.OfType<Dialog>().LastOrDefault() is { } d) { d.Close(); return true; }
        if (page?.Back() == true) return true;
        if (way.Count == 0) return false;
        var last = way[^1]; way.RemoveAt(way.Count - 1);
        var case_ = last == home && page is GamePage { Case: { } shownCase, Subject: { } g } && home.Flow.Current?.Id == g.Id ? shownCase.Give() : null;
        if (last != home && last.Stale) last = Anew(last);
        Turn(last, true, true);
        if (last == home) home.Flow.Take(case_);
        return true;
    }

    /// <summary>The places in the order of the bar: a page comes from the side where its word stands.</summary>
    private static int Order(Page p) => p switch { HomePage => 0, LibraryPage => 1, ShopPage => 2, WishPage => 3, FriendsPage => 4, SearchPage => 5, SettingsPage => 6, _ => 7 };
    /// <summary>Ends the change of pages that is on its way.</summary>
    private Action? swap;

    private void Turn(Page next, bool move, bool back = false)
    {
        var old = page;
        if (old == next) return;
        var from = DateTimeOffset.Now;
        swap?.Invoke();
        page = next;
        if (old is not null) old.Last = KeyCursor.Current is { } c && old.IsVisualAncestorOf(c) ? c : null;
        var keys = KeyCursor.Active;
        KeyCursor.Choose(null);
        if (FocusManager?.GetFocusedElement() is TextBox) FocusManager.ClearFocus();
        // With keys or a controller a page starts with something chosen, and going back finds the same game again.
        if (keys) Dispatcher.UIThread.Post(() => { if (page == next && KeyCursor.Active && KeyCursor.Current is null && !over.Children.OfType<Dialog>().Any()) KeyCursor.Choose(next.Last is { } l && next.IsVisualAncestorOf(l) ? l : next.FirstTap, false); }, DispatcherPriority.Background);
        old?.Left();
        foreach (var gone in pages.Children.OfType<HomePage>().Where(h => h != home && h != old).ToList()) pages.Children.Remove(gone);
        if (!pages.Children.Contains(next)) pages.Children.Add(next);
        next.IsVisible = next.IsHitTestVisible = true;
        next.Came();
        next.WindowActive(IsActive || !IsVisible);
        if (old is not null && move && Clock.Moves && IsVisible) Swap(old, next, back);
        else { if (old is not null) Away(old); next.Opacity = 1; next.RenderTransform = null; }
        PaintBar(); PaintHints(); Behind();
        if (old is not null) Timing.Turned(from, next);
        Sweep(5000);
    }
    private void Away(Page old)
    {
        old.Opacity = 1; old.RenderTransform = null;
        // Home stays as it is behind the others; coming back finds it unchanged.
        if (old == home) { home.IsVisible = false; home.Flow.Active = false; } else if (places.ContainsValue(old)) old.IsVisible = false; else pages.Children.Remove(old);
    }
    /// <summary>Both pages move together: places slide the way they lie in the bar, a game's page rises and sinks again.</summary>
    private void Swap(Page old, Page next, bool back)
    {
        bool rises = next is GamePage && !back, sinks = old is GamePage && next is not GamePage;
        double side = old is GamePage || next is GamePage ? 0 : 110 * Math.Sign(Order(next) - Order(old)), up = rises ? 54 : 0, drop = sinks ? 54 : 0;
        old.IsHitTestVisible = false; next.ZIndex = sinks ? 0 : 1; old.ZIndex = sinks ? 1 : 0;
        TranslateTransform here = new(side, up), there = new();
        next.RenderTransform = here; old.RenderTransform = there; next.Opacity = 0.004;   // at 0 it would not be drawn at all, and a case that travels with it would blink
        double t = 0; var first = 2; var ended = false;
        swap = End; going = old;
        Clock.Run(Step);
        bool Step(double dt)
        {
            if (ended) return false;
            // Building the page takes the first pictures: the way starts after them, so nothing of it is lost.
            if (first-- > 0 || first > -6 && dt > 0.024) return true;
            t = Math.Min(1, t + dt / 0.44);
            double e = 1 - Math.Pow(1 - t, 4), leave = Math.Min(1, t / 0.5), come = Math.Clamp((t - 0.1) / 0.6, 0, 1);
            old.Opacity = 1 - leave * leave * (3 - 2 * leave); next.Opacity = Math.Max(0.004, come * come * (3 - 2 * come));
            here.X = side * (1 - e); here.Y = up * (1 - e);
            there.X = -side * 0.75 * e; there.Y = drop * e;
            if (t < 1) return true;
            End(); return false;
        }
        void End()
        {
            if (ended) return;
            ended = true; swap = null; going = null;
            next.Opacity = 1; next.RenderTransform = null; next.ZIndex = old.ZIndex = 0;
            Away(old);
        }
    }
    /// <summary>The page's game has changed: its colours follow.</summary>
    public void Behind() { if (page is not null) backdrop.Show(page.Subject ?? home.Subject, page.SceneStrength); }

    public void Show(Dialog d)
    {
        d.Before = KeyCursor.Current;
        // Keys belong to what lies in front, not to a text field behind it.
        if (FocusManager?.GetFocusedElement() is TextBox) FocusManager.ClearFocus();
        if (Tap.Latest is ({ } from, var at) && Environment.TickCount64 - at < 400 && from.IsAttachedToVisualTree() && from.TranslatePoint(new(from.Bounds.Width / 2, from.Bounds.Height / 2), stage) is { } p) d.From = p - new Point(stage.Bounds.Width / 2, stage.Bounds.Height / 2);
        over.Children.Add(d); KeyCursor.Choose(KeyCursor.Active ? d.FirstTap : null, false); PaintHints();
    }
    public void Gone(Dialog d)
    {
        over.Children.Remove(d);
        KeyCursor.Choose(KeyCursor.Active ? d.Before is { } b && b.IsAttachedToVisualTree() && b.IsEffectivelyVisible ? b : over.Children.OfType<Dialog>().LastOrDefault()?.FirstTap : null, false);
        PaintHints();
        if (!Clock.Moves) return;
        // What closes fades out, but no longer takes clicks or keys.
        ghosts.Children.Add(d);
        Clock.Glide(0.2, t => d.Fade(1 - t), () => ghosts.Children.Remove(d));
    }
    /// <summary>After the introduction: what waited for it.</summary>
    public void Say() { Rebuild(); if (page == home) home.Flow.Gather(); if (Pad.Connected && Settings.Now.BigPictureOnPad && !declined) SetBigPicture(true); }
    public void Say(string title, string text) => Show(new Dialog(title, Kit.T(text, 14, FontWeight.Normal, 0.85, true), (L("Verstanden", "Got It"), null)));

    // MARK: Playing

    private bool starts;
    /// <summary>A game was asked for and is not on its way yet.</summary>
    public bool Launching => starts;
    /// <summary>Nothing is in the way of a pop-up that nobody asked for.</summary>
    /// <summary>In front and with nothing in the way, also in Big Picture.</summary>
    public bool Free => IsActive && WindowState != WindowState.Minimized && !over.Children.Any() && FocusManager?.GetFocusedElement() is not TextBox;
    public bool Quiet => !BigPicture && IsActive && WindowState != WindowState.Minimized && !over.Children.Any() && FocusManager?.GetFocusedElement() is not TextBox;
    public async void Play(Game g)
    {
        if (starts) return;
        if (!g.Installed && g.Link is not null) { if (!global::Medium.Launcher.Install(g)) Say(L("Das hat nicht geklappt", "That did not work"), L("Der Store dieses Spiels ist auf diesem PC nicht installiert.", "This game's store is not installed on this PC.")); return; }
        if (global::Medium.Launcher.Now.Runs(g)) { _ = global::Medium.Launcher.Now.BringForward(g); return; }
        string? wrong;
        starts = true;
        try { wrong = await global::Medium.Launcher.Now.Play(g); } finally { starts = false; }
        if (wrong is not null && global::Medium.Launcher.Now.Refused)
        {
            Denied(g, wrong);
            return;
        }
        if (wrong is not null) { if (wrong != "") Say(L("Das hat nicht geklappt", "That did not work"), wrong); return; }
        ShowLaunch(g);
    }
    internal void Denied(Game g, string why) => Show(new Dialog(L("Zugriff verweigert", "Access Denied"), Kit.T(why, 14, FontWeight.Normal, 0.85, true),
        (L("Als Administrator starten", "Start as Administrator"), () => { Library.Now.Raise(g, true); Play(g); }), (L("Abbrechen", "Cancel"), null)));
    /// <summary>The case leaves the page for the start and is back when that is over.</summary>
    internal void ShowLaunch(Game g)
    {
        var chosen = KeyCursor.Current;
        KeyCursor.Choose(null);
        var case_ = page is GamePage { Case: { } c } p && p.Subject?.Id == g.Id ? c : null; var flow = page == home ? home.Flow : null;
        var from = case_?.Give() ?? flow?.Give(g);
        over.Children.Add(new LaunchView(g, from, v =>
        {
            over.Children.Remove(v); PaintHints();
            // The keys go on where they were, not at the page's first game.
            if (KeyCursor.Active && KeyCursor.Current is null && chosen is { IsEffectivelyVisible: true } && chosen.GetVisualRoot() is not null) KeyCursor.Choose(chosen, false);
        }, () => { case_?.Return(); if (from is not null) flow?.Take(null); })); PaintHints();
    }
    private void GameChanged()
    {
        PaintBar();
        var l = global::Medium.Launcher.Now;
        if (l.Running is not null && !l.Starting)
        {
            if (Settings.Now.Minimize) { Drop(); Pictures.MakeRoom(); Backdrop.Forget(); WindowState = WindowState.Minimized; }
        }
        else if (l.Running is null && WindowState == WindowState.Minimized && Settings.Now.Minimize) { ComeForward(); _ = Prepare(2500); }
    }

    // MARK: The bar

    private double? marked;
    private bool geared;
    private static string Word(Tap t) => Avalonia.Automation.AutomationProperties.GetName(t) ?? t.GetVisualDescendants().OfType<TextBlock>().FirstOrDefault()?.Text ?? "";
    private void PaintBar()
    {
        var chosen = KeyCursor.Current is { } cur && bar.IsVisualAncestorOf(cur) ? Word(cur) : null;
        var g = new Bar();
        Border? line = null;
        var tabs = Kit.Row(4);
        foreach (var (id, name) in new[] { ("home", L("Übersicht", "Home")), ("library", L("Mediathek", "Library")), ("shop", "Shop"), ("wishes", L("Wunschliste", "Wishlist")), ("friends", L("Freunde", "Friends")) })
        {
            var here = page?.Tab == id;
            var word = Kit.T(name, 14, FontWeight.SemiBold, here ? 1 : 0.72);
            var mark = new Border { Height = 2.5, Width = 18, CornerRadius = new(2), Background = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new(0, 0, 0, -7), IsVisible = here };
            if (here) line = mark;
            var t = new Tap(new Panel { Children = { word, mark } }, Look.Bare, () => Place(id)) { Height = 34, Corner = 17, Inset = new(14, 0), VerticalAlignment = VerticalAlignment.Center };
            // On the white panel the white mark has nothing to say.
            KeyCursor.Changed += Mark; t.DetachedFromVisualTree += (_, _) => KeyCursor.Changed -= Mark;
            void Mark() { mark.IsVisible = here && !t.Chosen; word.Opacity = here || t.Chosen ? 1 : 0.72; }
            tabs.Children.Add(t);
        }
        tabs.VerticalAlignment = VerticalAlignment.Center;
        var icons = Kit.Row(2);
        Tap Add(string icon, string tip, Action press) { var t = Kit.IconButton(icon, tip, press, Look.Bare, 36); icons.Children.Add(t); return t; }
        if (page is not null && page != home)
        {
            icons.Children.Add(Kit.Button(L("Zurück", "Back"), "chevron.left", Look.Bare, () => GoBack(), 13.5));
        }
        if (page is not SearchPage) Add("magnifyingglass", L("Suchen", "Search"), () => Go(new SearchPage()));
        Add(BigPicture ? "arrow.down.right.and.arrow.up.left" : "gamecontroller", BigPicture ? L("Big Picture schließen", "Close Big Picture") : L("Big Picture", "Big Picture"), () => SetBigPicture(!BigPicture));
        Add("flag", L("Problem melden", "Report a Problem"), () => Show(new ProblemDialog(null)));
        // The gear stays where it is in Settings, moved on by a tooth.
        var gear = Add("gearshape", L("Einstellungen", "Settings"), () => { if (page is SettingsPage) page.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(s => !s.Sideways)?.Go(0); else Go(new SettingsPage()); });
        if (page is SettingsPage != geared) { geared = !geared; if (geared) gear.Sign()?.Notch(); }
        icons.HorizontalAlignment = HorizontalAlignment.Right; icons.VerticalAlignment = VerticalAlignment.Center;
        var right = Kit.Row(6, icons);
        if (BigPicture)
        {
            var clock = Kit.T(DateTime.Now.ToString("t", System.Globalization.CultureInfo.CurrentCulture), 14, FontWeight.SemiBold);
            clock.Margin = new(10, 0, 22, 0); right.Children.Add(clock);
            var tick = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
            tick.Tick += (_, _) => { if (!clock.IsAttachedToVisualTree()) { tick.Stop(); return; } clock.Text = DateTime.Now.ToString("t", System.Globalization.CultureInfo.CurrentCulture); };
            tick.Start();
        }
        else right.Children.Add(new Border { Width = 3 * 44 + 8 });   // Windows' buttons stand above everything, pop-ups included
        caption.Children.Clear(); caption.IsVisible = !BigPicture && !over.Children.OfType<Opening>().Any();
        if (!BigPicture) caption.Children.Add(Caption());
        right.HorizontalAlignment = HorizontalAlignment.Right;
        var left = global::Medium.Launcher.Now.Running is { } run ? Kit.Row(9, new Icon("play.fill", 13), Kit.T((global::Medium.Launcher.Now.Starting ? L("Startet: ", "Starting: ") : L("Läuft: ", "Running: ")) + run.Name, 13, FontWeight.SemiBold).With(t => t.MaxWidth = 220)) : null;
        if (left is not null) { left.Margin = new(24, 0, 0, 0); left.VerticalAlignment = VerticalAlignment.Center; g.Children.Add(left); }
        g.Children.Insert(0, tabs); g.Children.Insert(1, right);
        g.Background = Brushes.Transparent;
        g.PointerPressed += (_, e) =>
        {
            if (!e.GetCurrentPoint(g).Properties.IsLeftButtonPressed || BigPicture) return;
            if (e.ClickCount == 2) WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized; else BeginMoveDrag(e);
        };
        bar.Child = g;
        if (line is null) marked = null; else line.LayoutUpdated += Slide;
        if (chosen is not null) Dispatcher.UIThread.Post(() => { if (KeyCursor.Active && KeyCursor.Current is null && g.GetVisualDescendants().OfType<Tap>().FirstOrDefault(t => Word(t) == chosen) is { } same) KeyCursor.Choose(same, false); }, DispatcherPriority.Loaded);
        // The white line glides from the place before to the new one.
        void Slide(object? s, EventArgs e)
        {
            if (line!.Bounds.Width < 1 || line.TranslatePoint(default, g) is not { } at) return;
            line.LayoutUpdated -= Slide;
            var way = (marked ?? at.X) - at.X; marked = at.X;
            if (Math.Abs(way) < 1 || !Clock.Moves) return;
            var move = new TranslateTransform(way, 0); line.RenderTransform = move;
            Clock.Glide(0.38, t => move.X = way * (1 - t));
        }
    }

    /// <summary>Windows' three buttons, in thin lines like Medium's icons.</summary>
    private Control Caption()
    {
        var row = Kit.Row(0);
        void Add(string shape, string name, Action press, bool close = false)
        {
            var line = new Avalonia.Controls.Shapes.Path { Data = Geometry.Parse(shape), Stroke = Brushes.White, StrokeThickness = 1.1, Width = 11, Height = 11, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            var b = new Border { Width = 44, Height = 60, Child = line, Background = Brushes.Transparent };
            b.PointerEntered += (_, _) => b.Background = close ? new SolidColorBrush(Color.FromRgb(196, 43, 28)) : Kit.White(0.12);
            b.PointerExited += (_, _) => b.Background = Brushes.Transparent;
            b.PointerPressed += (_, e) => e.Handled = true;
            b.PointerReleased += (_, e) => { if (e.InitialPressMouseButton == MouseButton.Left && new Rect(b.Bounds.Size).Contains(e.GetPosition(b))) press(); };
            Avalonia.Automation.AutomationProperties.SetName(b, name);
            row.Children.Add(b);
        }
        Add("M0,5.5 L11,5.5", L("Minimieren", "Minimize"), () => WindowState = WindowState.Minimized);
        Add(WindowState == WindowState.Maximized ? "M0.5,2.5 H8.5 V10.5 H0.5 Z M2.5,2.5 V0.5 H10.5 V8.5 H8.5" : "M0.5,0.5 H10.5 V10.5 H0.5 Z", WindowState == WindowState.Maximized ? L("Wiederherstellen", "Restore") : L("Maximieren", "Maximize"), () => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized);
        Add("M0.5,0.5 L10.5,10.5 M10.5,0.5 L0.5,10.5", L("Schließen", "Close"), Quit, true);
        row.Margin = new(8, 0, 0, 0);
        return row;
    }

    // MARK: Big Picture

    public void SetBigPicture(bool on)
    {
        if (on == BigPicture) return;
        BigPicture = on; declined = !on && Pad.Connected;
        WindowState = on ? WindowState.FullScreen : settled;
        Zoom(); PaintBar(); PaintHints();
        Clock.Glide(0.4, t => whole.Opacity = t);
    }
    private void Zoom()
    {
        // As large as it takes to read it from a sofa, but never so large that a page loses its shape.
        var s = BigPicture ? Math.Clamp(Math.Min(ClientSize.Width / 1280, ClientSize.Height / 720), 1, 3) : 1;
        zoom.LayoutTransform = s == 1 ? null : new ScaleTransform(s, s);
    }
    /// <summary>In Big Picture the pages end above the hints, so nothing runs through them.</summary>
    public double Foot => BigPicture ? 58 : 0;

    public void PaintHints()
    {
        pages.Margin = new(0, 0, 0, Foot);
        hints.IsVisible = BigPicture && over.Children.All(c => c is Dialog);
        if (!hints.IsVisible) return;
        var pad = padUsed || Pad.Connected;
        var row = Kit.Row(22); row.HorizontalAlignment = HorizontalAlignment.Center; row.VerticalAlignment = VerticalAlignment.Center;
        void Add(string button, string key, string says, Action act, Action? before = null)
        {
            Border Sign(string name) => new() { Background = Kit.White(0.92), CornerRadius = new(12), MinWidth = 24, Height = 24, Padding = new(8, 0), Child = Kit.T(name, 11.5, FontWeight.Bold).With(t => { t.Foreground = Brushes.Black; t.HorizontalAlignment = HorizontalAlignment.Center; }) };
            // The mouse presses them too. They are no stops for the keys, which have the buttons themselves.
            Tap Press(Control what, string name, Action a)
            {
                var t = new Tap(what, Look.Bare, () => { Again(); a(); }) { KeyStop = false, Corner = 18, Inset = new(8, 6) };
                Avalonia.Automation.AutomationProperties.SetName(t, name); return t;
            }
            var words = Kit.T(says, 13.5, FontWeight.SemiBold, 0.9);
            if (before is not null && pad && button.Split(' ') is [var left, var right]) row.Children.Add(Kit.Row(0, Press(Sign(left), L("Vorige Seite", "Previous page"), before), Press(Kit.Row(8, Sign(right), words), says, act)));
            else row.Children.Add(Press(Kit.Row(8, Sign(pad ? button : key), words), says, act));
        }
        var covers = page is HomePage && KeyCursor.Current is null or { Steers: not null };
        var dialog = over.Children.OfType<Dialog>().Any();
        var pointed = page?.Pointed ?? Left?.Game;
        Add("A", L("Eingabe", "Enter"), covers && !dialog ? home.Verb : L("Auswählen", "Select"), Enter);
        if (!dialog && pointed is not null && page is not GamePage) Add("Y", "Y", L("Zur Spielseite", "Go to Game Page"), () => { if (page?.Pointed is { } g) Open(g); });
        if (!dialog && pointed is { Owned: true } g) Add("X", "X", Library.Now.IsFavorite(g) ? L("Kein Favorit mehr", "Remove from Favorites") : L("Zu Favoriten", "Add to Favorites"), Heart);
        if (dialog || way.Count > 0) Add("B", "Esc", L("Zurück", "Back"), () => GoBack());
        if (!dialog && page?.Tab is not null) Add("LB RB", "Tab", L("Seite wechseln", "Switch page"), () => NextTab(1), () => NextTab(-1));
        Add("☰", "F11", L("Big Picture schließen", "Close Big Picture"), () => SetBigPicture(false));
        hints.Height = Foot; hints.Child = row;
    }

    /// <summary>What the keys were on before the mouse moved, as long as it can still be pressed. Home has its covers for that.</summary>
    private Tap? Left => KeyCursor.Current is null && KeyCursor.Was is { IsEffectivelyVisible: true, IsEffectivelyEnabled: true } was && (page is not HomePage || over.Children.Count > 0) && KeyCursor.Areas().Any(a => a.IsVisualAncestorOf(was)) ? was : null;
    /// <summary>A click on a command below means what was chosen; on its way there the mouse has let go of it.</summary>
    private void Again() { if (Left is { } was) KeyCursor.Choose(was, false); }

    // MARK: Keys and controller

    private void Enter()
    {
        if (KeyCursor.Current is { } t) { t.Push(); return; }
        if (over.Children.OfType<Dialog>().LastOrDefault() is { } d) { d.FirstTap?.Push(); return; }
        if (page?.FirstTap is not { } first) return;
        // What was chosen is gone, or nothing was yet: show what Enter would press before it presses.
        if (KeyCursor.Active || page is not HomePage && first.Look != Look.White) KeyCursor.Choose(first, false); else first.Push();
    }
    private void Heart() { if (page?.Pointed is { } g) { if (g.Owned) Library.Now.Favorite(g); else if (g.SteamId is { } id) Library.Now.Wish(id); PaintHints(); } }
    private void NextTab(int by)
    {
        string[] all = ["home", "library", "shop", "wishes", "friends"];
        var i = Array.IndexOf(all, page?.Tab ?? "home");
        Place(all[(i + by + all.Length) % all.Length]);
    }
    private readonly OldCode code = new();
    /// <summary>Ten keys in an old order, with Home in front. They keep what they do.</summary>
    private bool Coded(CodeKey k)
    {
        if (page != home || over.Children.Count > 0) { code.Forget(); return false; }
        // From the third right key on the covers nod: somebody is on to something.
        if (!code.Take(k)) { if (code.Matched >= 3) home.Flow.Nod(code.Matched); return false; }
        home.Lives(); return true;
    }
    private static CodeKey CodeOf(Way w) => w switch { Way.Left => CodeKey.Left, Way.Right => CodeKey.Right, Way.Up => CodeKey.Up, _ => CodeKey.Down };
    /// <summary>The opening and a starting game cover everything: any key puts them away.</summary>
    private bool Covered()
    {
        if (over.Children.OfType<Opening>().FirstOrDefault() is { } o) { o.Skip(); return true; }
        if (over.Children.OfType<LaunchView>().LastOrDefault() is { } l) { l.Leave(); return true; }
        return false;
    }
    private void PadPressed(PadButton b)
    {
        padUsed = true;
        if (Covered()) return;
        // The last button would start the game and hide what it has just called: here it only does the one thing.
        if (Coded(b switch { PadButton.A => CodeKey.A, PadButton.B => CodeKey.B, _ => CodeKey.Other })) return;
        var dialog = over.Children.OfType<Dialog>().Any();
        switch (b)
        {
            case PadButton.A: Enter(); break;
            case PadButton.B: GoBack(); break;
            case PadButton.X when !dialog: Heart(); break;
            case PadButton.Y when !dialog: if (page is not GamePage && page?.Pointed is { } g) Open(g); break;
            case PadButton.Left when !dialog: NextTab(-1); break;
            case PadButton.Right when !dialog: NextTab(1); break;
            case PadButton.Menu: SetBigPicture(!BigPicture); break;
            case PadButton.View when !dialog && page is not SearchPage: Go(new SearchPage()); break;
        }
    }

    public void Keys(object? sender, KeyEventArgs e)
    {
        if (e.Key == Key.F4 && e.KeyModifiers.HasFlag(KeyModifiers.Alt)) return;
        if (Covered()) { e.Handled = true; return; }
        // Closes the pop-up in front, and nothing else, also while typing in it.
        if (e.Key == Key.W && e.KeyModifiers.HasFlag(KeyModifiers.Control) && !e.KeyModifiers.HasFlag(KeyModifiers.Alt)) { e.Handled = true; Front?.Close(); return; }
        padUsed = false;
        var ctrl = e.KeyModifiers.HasFlag(KeyModifiers.Control);
        var alt = e.KeyModifiers.HasFlag(KeyModifiers.Alt);
        var field = FocusManager?.GetFocusedElement() as TextBox; var typing = field is not null;
        var dialog = over.Children.OfType<Dialog>().Any();
        e.Handled = true;
        if (typing && !dialog && page?.Typed(e.Key) == true) return;
        if (field?.AcceptsReturn == true && e.Key == Key.Down) { e.Handled = false; return; }   // to the next line of the text
        if (typing && e.Key is Key.Down or Key.Escape or Key.Tab && typing)
        {
            FocusManager?.ClearFocus();
            if (e.Key == Key.Escape) GoBack(); else KeyCursor.Move(Way.Down);
            return;
        }
        if (ctrl && e.Key == Key.F) { if (page is not SearchPage && !dialog) Go(new SearchPage()); return; }
        if (ctrl && e.Key == Key.OemComma) { if (page is not SettingsPage && !dialog) Go(new SettingsPage()); return; }
        if (e.Key == Key.F11) { SetBigPicture(!BigPicture); return; }
        if (typing) { e.Handled = false; return; }
        if (alt && e.Key == Key.Left) { GoBack(); return; }
        if (ctrl || alt) { e.Handled = false; return; }
        var coded = e.Key switch { Key.Up => CodeKey.Up, Key.Down => CodeKey.Down, Key.Left => CodeKey.Left, Key.Right => CodeKey.Right, Key.A => CodeKey.A, Key.B => CodeKey.B, _ => CodeKey.Other };
        Press(e);
        Coded(coded);
    }
    private void Press(KeyEventArgs e)
    {
        var dialog = over.Children.OfType<Dialog>().Any();
        switch (e.Key)
        {
            case Key.Left or Key.A: KeyCursor.Move(Way.Left); break;
            case Key.Right or Key.D: KeyCursor.Move(Way.Right); break;
            case Key.Up or Key.W: KeyCursor.Move(Way.Up); break;
            case Key.Down or Key.S: KeyCursor.Move(Way.Down); break;
            case Key.Enter or Key.Space: Enter(); break;
            case Key.Escape or Key.Back or Key.BrowserBack: if (!GoBack() && BigPicture) SetBigPicture(false); break;
            case Key.Tab when !dialog: NextTab(e.KeyModifiers.HasFlag(KeyModifiers.Shift) ? -1 : 1); break;
            case Key.X when !dialog: Heart(); break;
            case Key.Y when !dialog: if (page is not GamePage && page?.Pointed is { } g) Open(g); break;
            case Key.F5: _ = Library.Now.Refresh(true); break;
            default: e.Handled = false; break;
        }
    }
}
