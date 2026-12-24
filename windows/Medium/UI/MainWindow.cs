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
    private readonly Panel stage = new(), pages = new(), over = new(), whole = new();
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
    private bool padUsed;
    /// <summary>How the user left the window, apart from minimized and Big Picture.</summary>
    private WindowState settled;
    /// <summary>Lies over everything while a controller is used: what is below would show its own mouse pointer.</summary>
    private readonly Panel shield = new() { Background = Brushes.Transparent, Cursor = new Cursor(StandardCursorType.None), IsVisible = false };
    private Point? mouse;

    public MainWindow()
    {
        Now = this;
        Title = "Medium";
        using (var icon = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("medium.ico")) if (icon is not null && OperatingSystem.IsWindows()) Icon = new WindowIcon(icon);
        MinWidth = 900; MinHeight = 600;
        Width = Math.Max(Settings.Now.Width, MinWidth); Height = Math.Max(Settings.Now.Height, MinHeight);
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        if (Settings.Now.Maximized) WindowState = WindowState.Maximized;
        Background = Brushes.Black;
        FontFamily = Kit.Body; Foreground = Brushes.White;
        ExtendClientAreaToDecorationsHint = true; ExtendClientAreaChromeHints = ExtendClientAreaChromeHints.NoChrome; ExtendClientAreaTitleBarHeightHint = -1;
        Clock.Window = this;

        bar.VerticalAlignment = VerticalAlignment.Top; bar.Height = 60;
        hints.VerticalAlignment = VerticalAlignment.Bottom; hints.IsHitTestVisible = false;
        stage.Children.Add(pages); stage.Children.Add(bar); stage.Children.Add(hints); stage.Children.Add(over);
        zoom.Child = stage;
        whole.Children.Add(backdrop); whole.Children.Add(zoom); whole.Children.Add(shield);
        Content = whole;

        KeyCursor.Areas = () => over.Children.LastOrDefault(c => c is Dialog) is { } d ? [d] : page is null ? [] : [page, bar];
        KeyCursor.First = () => over.Children.OfType<Dialog>().LastOrDefault() is { } d ? d.FirstTap : page?.FirstTap;
        KeyCursor.Changed += PaintHints;
        AddHandler(KeyDownEvent, Keys, RoutingStrategies.Tunnel);
        AddHandler(PointerMovedEvent, (_, e) =>
        {
            // A resting mouse no longer lights things up when the page moves below it.
            var p = e.GetPosition(this);
            if (mouse is { } m && (Math.Abs(p.X - m.X) > 2 || Math.Abs(p.Y - m.Y) > 2)) { KeyCursor.Mouse(); if (padUsed) { padUsed = false; PaintHints(); } shield.IsVisible = false; }
            mouse = p;
        }, RoutingStrategies.Tunnel, true);
        AddHandler(PointerPressedEvent, (_, e) => { if (e.GetCurrentPoint(this).Properties.IsXButton1Pressed) { GoBack(); e.Handled = true; } }, RoutingStrategies.Tunnel);

        Pad.Pressed += PadPressed;
        Pad.Moved += w => { padUsed = true; shield.IsVisible = true; KeyCursor.Move(w); };
        Pad.Scrolled += y => { if (Visuals().OfType<Scroller>().FirstOrDefault(s => !s.Sideways) is { } s) s.Go(s.Aim + y * 26); };
        Pad.Changed += () => { PaintBar(); PaintHints(); if (Pad.Connected && Settings.Now.BigPictureOnPad && !BigPicture && IsActive) SetBigPicture(true); };

        Library.Now.Changed += () => PaintBar();
        global::Medium.Launcher.Now.Changed += GameChanged;
        Settings.Changed += Rebuild;
        Activated += (_, _) => { Pad.Front(true); page?.WindowActive(true); if (Library.Now.Loaded) _ = Library.Now.Refresh(); };
        Deactivated += (_, _) => { Pad.Front(false); page?.WindowActive(false); };
        Build();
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
        home.Retire();
        home = new HomePage();
        backdrop.Again();
        if (open is HomePage or null) way.Clear(); else { way.RemoveAll(p => p is HomePage); way.Insert(0, home); }
        if (open is SettingsPage s) { Turn(new SettingsPage(s.Topic), false); Dispatcher.UIThread.Post(() => page?.GetVisualDescendants().OfType<Scroller>().FirstOrDefault(x => !x.Sideways)?.Jump(scroll), DispatcherPriority.Loaded); if (chosen >= 0) Dispatcher.UIThread.Post(() => { if (page?.GetVisualDescendants().OfType<Tap>().ElementAtOrDefault(chosen) is { } same) KeyCursor.Choose(same, false); }, DispatcherPriority.Loaded); }
        else if (open is HomePage or null) Turn(home, false);
        PaintBar(); PaintHints();
    }

    protected override async void OnOpened(EventArgs e)
    {
        base.OnOpened(e);
        Pad.Start();
        var opening = new Opening();
        over.Children.Add(opening);
        var ready = Library.Now.Refresh(true);
        await opening.Play();
        await Task.WhenAny(ready, Task.Delay(1500));
        over.Children.Remove(opening);
        if (!Settings.Now.Welcomed) Show(new Welcome());
    }
#if DEBUG
    public void SkipOpening() => over.Children.Clear();
#endif

    protected override void OnClosing(WindowClosingEventArgs e)
    {
        base.OnClosing(e);
        Settings.Now.Maximized = settled == WindowState.Maximized;
        if (!BigPicture && WindowState == WindowState.Normal) { Settings.Now.Width = ClientSize.Width; Settings.Now.Height = ClientSize.Height; }
        Settings.Save(false);
        global::Medium.Launcher.Now.Settle();
    }
    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs c)
    {
        base.OnPropertyChanged(c);
        // Maximised, Windows lets the window stick out over the screen's edges.
        if (c.Property == OffScreenMarginProperty) zoom.Margin = OffScreenMargin;
        if (c.Property == WindowStateProperty && !BigPicture && WindowState is WindowState.Normal or WindowState.Maximized) settled = WindowState;
        if (c.Property == WindowStateProperty) { PaintBar(); if (WindowState == WindowState.Minimized) page?.WindowActive(false); }
        if (c.Property == ClientSizeProperty)
        {
            if (BigPicture) Zoom();
            // Windows may change the size again in the middle of a layout: measure once more when it is over.
            Dispatcher.UIThread.Post(() => page?.InvalidateMeasure(), DispatcherPriority.Background);
        }
    }
    public void ComeForward() { if (WindowState == WindowState.Minimized) WindowState = BigPicture ? WindowState.FullScreen : settled; Activate(); }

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
        Page next = name switch { "library" => new LibraryPage(), "shop" => new ShopPage(), "wishes" => new WishPage(), _ => home };
        if (name == "home") home.Flow.Take(null);   // its case may have gone to a page further back
        Turn(next, true);
    }
    public bool GoBack()
    {
        if (over.Children.OfType<Dialog>().LastOrDefault() is { } d) { d.Close(); return true; }
        if (page?.Back() == true) return true;
        if (way.Count == 0) return false;
        var last = way[^1]; way.RemoveAt(way.Count - 1);
        var case_ = (page as GamePage)?.Case?.Give();
        Turn(last, true);
        if (last == home) home.Flow.Take(case_);
        return true;
    }

    private void Turn(Page next, bool move)
    {
        var old = page;
        if (old == next) return;
        page = next;
        if (old is not null) old.Last = KeyCursor.Current is { } c && old.IsVisualAncestorOf(c) ? c : null;
        var keys = KeyCursor.Active;
        KeyCursor.Choose(null);
        // With keys or a controller a page starts with something chosen, and going back finds the same game again.
        if (keys) Dispatcher.UIThread.Post(() => { if (page == next && KeyCursor.Active && KeyCursor.Current is null && !over.Children.OfType<Dialog>().Any()) KeyCursor.Choose(next.Last is { } l && next.IsVisualAncestorOf(l) ? l : next.FirstTap, false); }, DispatcherPriority.Background);
        if (old is not null) { old.Left(); if (old == home) { home.IsVisible = false; } else pages.Children.Remove(old); }
        foreach (var gone in pages.Children.OfType<HomePage>().Where(h => h != home).ToList()) pages.Children.Remove(gone);
        if (!pages.Children.Contains(next)) pages.Children.Add(next);
        next.IsVisible = true;
        next.Came();
        next.WindowActive(IsActive || !IsVisible);
        // Pages only fade: whatever travels, travels by itself.
        if (move) Clock.Glide(0.22, t => next.Opacity = t); else next.Opacity = 1;
        PaintBar(); PaintHints(); Behind();
    }
    /// <summary>The page's game has changed: its colours follow.</summary>
    public void Behind() { if (page is not null) backdrop.Show(page.Subject ?? home.Subject, page.SceneStrength); }

    public void Show(Dialog d) { over.Children.Add(d); KeyCursor.Choose(KeyCursor.Active ? d.FirstTap : null, false); PaintHints(); }
    public void Gone(Dialog d) { over.Children.Remove(d); KeyCursor.Choose(null); PaintHints(); }
    public void Say(string title, string text) => Show(new Dialog(title, Kit.T(text, 14, FontWeight.Normal, 0.85, true), (L("Verstanden", "Got it"), null)));

    // MARK: Playing

    public void Play(Game g)
    {
        if (global::Medium.Launcher.Now.Running?.Id == g.Id) return;
        if (!g.Installed) { global::Medium.Launcher.Install(g); return; }
        if (global::Medium.Launcher.Now.Play(g) is { } wrong) { if (wrong != "") Say(L("Das hat nicht geklappt", "That did not work"), wrong); return; }
        over.Children.Add(new LaunchView(g, v => over.Children.Remove(v)));
    }
    private void GameChanged()
    {
        PaintBar();
        var l = global::Medium.Launcher.Now;
        if (l.Running is not null && !l.Starting)
        {
            Pictures.MakeRoom();
            if (Settings.Now.Minimize) WindowState = WindowState.Minimized;
        }
        else if (l.Running is null && WindowState == WindowState.Minimized && Settings.Now.Minimize) ComeForward();
    }

    // MARK: The bar

    private void PaintBar()
    {
        var g = new Bar();
        var tabs = Kit.Row(4);
        foreach (var (id, name) in new[] { ("home", L("Start", "Home")), ("library", L("Bibliothek", "Library")), ("shop", "Shop"), ("wishes", L("Wunschliste", "Wishlist")) })
        {
            var here = page?.Tab == id;
            var word = Kit.T(name, 14, FontWeight.SemiBold, here ? 1 : 0.72);
            var mark = new Border { Height = 2.5, Width = 18, CornerRadius = new(2), Background = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new(0, 0, 0, -7), IsVisible = here };
            var t = new Tap(new Panel { Children = { word, mark } }, Look.Bare, () => Place(id)) { Height = 34, Corner = 17, Inset = new(14, 0), VerticalAlignment = VerticalAlignment.Center };
            // On the white panel the white mark has nothing to say.
            KeyCursor.Changed += Mark; t.DetachedFromVisualTree += (_, _) => KeyCursor.Changed -= Mark;
            void Mark() { mark.IsVisible = here && !t.Chosen; word.Opacity = here || t.Chosen ? 1 : 0.72; }
            tabs.Children.Add(t);
        }
        tabs.VerticalAlignment = VerticalAlignment.Center;
        var icons = Kit.Row(2);
        void Add(string icon, string tip, Action press) => icons.Children.Add(Kit.IconButton(icon, tip, press, Look.Bare, 36));
        if (page is not null && page != home)
        {
            icons.Children.Add(Kit.Button(L("Zurück", "Back"), "chevron.left", Look.Bare, () => GoBack(), 13.5));
            Add("house", L("Start", "Home"), () => Place("home"));
        }
        if (page is not SearchPage) Add("magnifyingglass", L("Suchen", "Search"), () => Go(new SearchPage()));
        Add(BigPicture ? "arrow.down.right.and.arrow.up.left" : "gamecontroller", BigPicture ? L("Big Picture schließen", "Close Big Picture") : L("Big Picture", "Big Picture"), () => SetBigPicture(!BigPicture));
        if (page is not SettingsPage) Add("gearshape", L("Einstellungen", "Settings"), () => Go(new SettingsPage()));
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
        else right.Children.Add(Caption());
        right.HorizontalAlignment = HorizontalAlignment.Right;
        var left = global::Medium.Launcher.Now.Running is { } run ? Kit.Row(9, new Icon("play.fill", 13), Kit.T((global::Medium.Launcher.Now.Starting ? L("Startet: ", "Starting: ") : L("Läuft: ", "Playing: ")) + run.Name, 13, FontWeight.SemiBold).With(t => t.MaxWidth = 220)) : null;
        if (left is not null) { left.Margin = new(24, 0, 0, 0); left.VerticalAlignment = VerticalAlignment.Center; g.Children.Add(left); }
        g.Children.Insert(0, tabs); g.Children.Insert(1, right);
        g.Background = Brushes.Transparent;
        g.PointerPressed += (_, e) =>
        {
            if (!e.GetCurrentPoint(g).Properties.IsLeftButtonPressed || BigPicture) return;
            if (e.ClickCount == 2) WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized; else BeginMoveDrag(e);
        };
                bar.Child = g;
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
            b.PointerReleased += (_, e) => { if (new Rect(b.Bounds.Size).Contains(e.GetPosition(b))) press(); };
            Avalonia.Automation.AutomationProperties.SetName(b, name);
            row.Children.Add(b);
        }
        Add("M0,5.5 L11,5.5", L("Minimieren", "Minimize"), () => WindowState = WindowState.Minimized);
        Add(WindowState == WindowState.Maximized ? "M0.5,2.5 H8.5 V10.5 H0.5 Z M2.5,2.5 V0.5 H10.5 V8.5 H8.5" : "M0.5,0.5 H10.5 V10.5 H0.5 Z", L("Maximieren", "Maximize"), () => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized);
        Add("M0.5,0.5 L10.5,10.5 M10.5,0.5 L0.5,10.5", L("Schließen", "Close"), Close, true);
        row.Margin = new(8, 0, 0, 0);
        return row;
    }

    // MARK: Big Picture

    public void SetBigPicture(bool on)
    {
        if (on == BigPicture) return;
        BigPicture = on;
        WindowState = on ? WindowState.FullScreen : settled;
        Zoom(); PaintBar(); PaintHints();
    }
    private void Zoom()
    {
        // As large as it takes to read it from a sofa, but never so large that a page loses its shape.
        var s = BigPicture ? Math.Clamp(Math.Min(ClientSize.Width / 1280, ClientSize.Height / 720), 1, 3) : 1;
        zoom.LayoutTransform = s == 1 ? null : new ScaleTransform(s, s);
    }
    /// <summary>In Big Picture the pages end above the hints, so nothing runs through them.</summary>
    public double Foot => BigPicture ? 58 : 0;

    private void PaintHints()
    {
        pages.Margin = new(0, 0, 0, Foot);
        hints.IsVisible = BigPicture && over.Children.All(c => c is Dialog);
        if (!hints.IsVisible) return;
        var pad = padUsed || Pad.Connected;
        var row = Kit.Row(22); row.HorizontalAlignment = HorizontalAlignment.Center; row.VerticalAlignment = VerticalAlignment.Center;
        void Add(string button, string key, string says)
        {
            var sign = new Border { Background = Kit.White(0.92), CornerRadius = new(12), MinWidth = 24, Height = 24, Padding = new(8, 0), Child = Kit.T(pad ? button : key, 11.5, FontWeight.Bold).With(t => { t.Foreground = Brushes.Black; t.HorizontalAlignment = HorizontalAlignment.Center; }) };
            row.Children.Add(Kit.Row(8, sign, Kit.T(says, 13.5, FontWeight.SemiBold, 0.9)));
        }
        var covers = page is HomePage && KeyCursor.Current is null or { Steers: not null };
        var dialog = over.Children.OfType<Dialog>().Any();
        Add("A", L("Eingabe", "Enter"), covers && !dialog ? home.Verb : L("Auswählen", "Select"));
        if (!dialog && page?.Pointed is not null && page is not GamePage) Add("Y", "Y", L("Zur Spielseite", "Go to Game Page"));
        if (!dialog && page?.Pointed is { Owned: true } g) Add("X", "X", Library.Now.IsFavorite(g) ? L("Kein Favorit mehr", "Remove from Favorites") : L("Zu Favoriten", "Add to Favorites"));
        if (dialog || way.Count > 0) Add("B", "Esc", L("Zurück", "Back"));
        if (!dialog && page?.Tab is not null) Add("LB RB", "Tab", L("Seite wechseln", "Switch page"));
        Add("☰", "F11", L("Big Picture schließen", "Close Big Picture"));
        hints.Height = Foot; hints.Child = row;
    }

    // MARK: Keys and controller

    private void Enter()
    {
        if (KeyCursor.Current is { } t) { t.Press?.Invoke(); return; }
        if (over.Children.OfType<Dialog>().LastOrDefault() is { } d) d.FirstTap?.Press?.Invoke();
        else page?.FirstTap?.Press?.Invoke();
    }
    private void Heart() { if (page?.Pointed is { } g) { if (g.Owned) Library.Now.Favorite(g); else if (g.SteamId is { } id) Library.Now.Wish(id); PaintHints(); } }
    private void NextTab(int by)
    {
        string[] all = ["home", "library", "shop", "wishes"];
        var i = Array.IndexOf(all, page?.Tab ?? "home");
        Place(all[(i + by + all.Length) % all.Length]);
    }
    private void PadPressed(PadButton b)
    {
        padUsed = true;
        if (over.Children.OfType<Opening>().FirstOrDefault() is { } o) { o.Skip(); return; }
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
        if (over.Children.OfType<Opening>().FirstOrDefault() is { } o) { o.Skip(); e.Handled = true; return; }
        var ctrl = e.KeyModifiers.HasFlag(KeyModifiers.Control);
        var alt = e.KeyModifiers.HasFlag(KeyModifiers.Alt);
        var typing = FocusManager?.GetFocusedElement() is TextBox;
        var dialog = over.Children.OfType<Dialog>().Any();
        if (alt && e.Key == Key.F4) return;
        e.Handled = true;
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
