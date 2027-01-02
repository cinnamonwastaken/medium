using System.Collections.Concurrent;
using System.Reflection;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Animation;
using Avalonia.Animation.Easings;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.VisualTree;

namespace Medium;

/// <summary>One beat for everything that moves. It rests when nothing does, so a still window costs nothing.</summary>
public static partial class Clock
{
    private static readonly List<Func<double, bool>> live = [];
    private static bool asked;
    private static TimeSpan last;
    public static TopLevel? Window { get; set; }
#if DEBUG
    /// <summary>For pictures of a movement: time stands still, except for these seconds.</summary>
    public static double? Held { get; set; }
#endif
    /// <summary>Movement the user wants to see.</summary>
    public static bool Moves => Settings.Now.Motion && !Still;
    /// <summary>"Animation effects" is off in Windows.</summary>
    public static bool Still { get; private set; }
    public static void AskWindows() { if (OperatingSystem.IsWindows() && SystemParametersInfo(0x1042, 0, out var on, 0)) Still = on == 0; }
    [System.Runtime.InteropServices.LibraryImport("user32.dll", EntryPoint = "SystemParametersInfoW")] [return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)]
    private static partial bool SystemParametersInfo(uint what, uint number, out int value, uint change);

    /// <summary>Calls `step` with the seconds since the last picture until it answers false.</summary>
    public static void Run(Func<double, bool> step)
    {
        if (!live.Contains(step)) live.Add(step);
        if (!asked) { last = TimeSpan.Zero; Ask(); }
    }
    private static void Ask() { asked = Window is not null; Window?.RequestAnimationFrame(Beat); }
    private static void Beat(TimeSpan now)
    {
        var dt = last == TimeSpan.Zero ? 1 / 60.0 : Math.Clamp((now - last).TotalSeconds, 0, 0.05);
        last = now;
#if DEBUG
        Shots.Beat();
        if (Held is { } h) { dt = Math.Min(h, 1 / 75.0); Held = h - dt; }
#endif
        foreach (var s in live.ToArray())
        {
            bool more;
            // One broken movement must not stop all the others for good.
            try { more = s(dt); } catch (Exception e) { Log.Write("clock", e.ToString()); more = false; }
            if (!more) live.Remove(s);
        }
        if (live.Count > 0) Ask(); else asked = false;
    }

    /// <summary>One way from 0 to 1; without movement it is there at once.</summary>
    public static void Glide(double seconds, Action<double> show, Action? done = null)
    {
        if (!Moves) { show(1); done?.Invoke(); return; }
        double t = 0;
        show(0);
        Run(dt => { t = Math.Min(1, t + dt / seconds); show(1 - Math.Pow(1 - t, 3)); if (t < 1) return true; done?.Invoke(); return false; });
    }

    /// <summary>One step of a critically damped spring, exact for any length of a frame.</summary>
    public static void Spring(ref double x, ref double v, double to, double w, double dt)
    {
        double e = x - to, c = v + w * e, decay = Math.Exp(-w * dt);
        x = to + (e + c * dt) * decay;
        v = (v - w * c * dt) * decay;
    }
}

public static class Kit
{
    public static readonly FontFamily Body = new("avares://Medium/Assets/Fonts#Medium Text"), Display = new("avares://Medium/Assets/Fonts#Medium Display");
    public static IBrush White(double a) => new SolidColorBrush(Colors.White, a);
    public static readonly IBrush Clear = Brushes.Transparent;

    public static TextBlock T(string text, double size = 14, FontWeight weight = FontWeight.Medium, double opacity = 1, bool wrap = false, int lines = 0) => new()
    {
        Text = text, FontSize = size * Settings.Now.TextSize, FontWeight = weight, Opacity = opacity, FontFamily = size >= 24 ? Display : Body,
        TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap, TextTrimming = TextTrimming.CharacterEllipsis, MaxLines = lines, VerticalAlignment = VerticalAlignment.Center,
        LineHeight = wrap ? size * 1.5 * Settings.Now.TextSize : double.NaN
    };
    public static TextBlock Title(string text, double size = 30) => T(text, size, FontWeight.Bold);

    public static StackPanel Row(double gap, params Control?[] all) => Stack(Orientation.Horizontal, gap, all);
    public static StackPanel Col(double gap, params Control?[] all) => Stack(Orientation.Vertical, gap, all);
    private static StackPanel Stack(Orientation o, double gap, Control?[] all)
    {
        var s = new StackPanel { Orientation = o, Spacing = gap };
        foreach (var c in all) if (c is not null) s.Children.Add(c);
        return s;
    }
    /// <summary>Words left, a control right.</summary>
    public static Control Line(string title, string? detail, Control right) => LineOf(title, detail is null ? null : T(detail, 12.5, FontWeight.Normal, 0.62, true), right);
    /// <summary>`detail` may change its words later.</summary>
    public static Control LineOf(string title, TextBlock? detail, Control right, Func<Control, Control>? around = null, string? found = null)
    {
        var g = new TwoSides { MinHeight = 46, Title = title, Detail = found ?? detail?.Text };
        if (detail is not null)   // an empty line takes no room
        {
            void Fit() => detail.IsVisible = detail.Text is { Length: > 0 };
            Fit(); detail.PropertyChanged += (_, e) => { if (e.Property == TextBlock.TextProperty) Fit(); };
        }
        Control name = T(title, 15); var words = Col(3, around?.Invoke(name) ?? name, detail);
        words.VerticalAlignment = VerticalAlignment.Center; words.Margin = new(0, 0, 24, 0);
        right.VerticalAlignment = VerticalAlignment.Center; right.HorizontalAlignment = HorizontalAlignment.Right;
        g.Children.Add(words); g.Children.Add(right);
        return g;
    }
    /// <summary>New content comes up softly instead of standing there at once.</summary>
    public static T Appear<T>(this T c, double seconds = 0.32, double way = 16) where T : Control
    {
        if (!Clock.Moves) return c;
        var move = new TranslateTransform(0, way); c.RenderTransform = move;
        Clock.Glide(seconds, t => { c.Opacity = t; move.Y = way * (1 - t); }, () => { if (c.RenderTransform == move) c.RenderTransform = null; });
        return c;
    }
    public static T With<T>(this T c, Action<T> change) { change(c); return c; }
    public static T Margin<T>(this T c, double left, double top = 0, double right = 0, double bottom = 0) where T : Layoutable { c.Margin = new(left, top, right, bottom); return c; }

    /// <summary>A picture that fades in once it is there. Rounded, always filled.</summary>
    public static Border Art(Game g, bool wide, double width, double height, double corner = 10)
    {
        var image = new Image { Stretch = Stretch.UniformToFill, Opacity = 0, IsHitTestVisible = false, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        RenderOptions.SetBitmapInterpolationMode(image, BitmapInterpolationMode.HighQuality);
        var name = T(g.Name, 14, FontWeight.Bold, 0.8, true, 5).With(t => { t.TextAlignment = TextAlignment.Center; t.Margin = new(12); });
        var box = new Border { Width = width, Height = height, CornerRadius = new(corner), ClipToBounds = true, Background = White(0.08), Child = new Panel { Children = { name, image } } };
        Show(image, name, $"{(wide ? "w" : "p")} {width} {g.SteamId} {g.Cover} {g.Poster} {g.Wide}", () => wide ? Pictures.Wide(g) : Both(), (int)Math.Ceiling(width * Fine));
        return box;
        // Games without a portrait picture show the wide one.
        async Task<string[]> Both() => [.. await Pictures.Portrait(g).ConfigureAwait(false), .. await Pictures.Wide(g).ConfigureAwait(false)];
    }
    public static Border Art(string? address, double width, double height, double corner = 10)
    {
        var image = new Image { Stretch = Stretch.UniformToFill, Opacity = 0, IsHitTestVisible = false };
        RenderOptions.SetBitmapInterpolationMode(image, BitmapInterpolationMode.HighQuality);
        if (address is not null) Show(image, null, $"a {width} {address}", () => Task.FromResult(new[] { address }), (int)Math.Ceiling(width * Fine));
        return new Border { Width = width, Height = height, CornerRadius = new(corner), ClipToBounds = true, Background = White(0.08), Child = image };
    }
    private static void Show(Image image, Control? name, string key, Func<Task<string[]>> addresses, int width) => _ = new Held(image, name, $"{width} {key}", addresses, width);
    /// <summary>How many pixels a picture needs for each point: as many as the finest screen has. Twice as many on every screen was four times the memory.</summary>
    private static double Fine => Math.Clamp(MainWindow.Now is { } w && w.Screens.All is { Count: > 0 } all ? all.Max(s => s.Scaling) : 2, 1.1, 2);

    /// <summary>A picture in a page: there while it is near what can be seen, given back when it is far. The shop alone has some two hundred.</summary>
    private sealed class Held
    {
        private readonly Image image; private readonly Control? name; private readonly string key; private readonly Func<Task<string[]>> addresses; private readonly int width;
        private Scroller? page, shelf;
        private bool wanted, here;
        public Held(Image image, Control? name, string key, Func<Task<string[]>> addresses, int width)
        {
            (this.image, this.name, this.key, this.addresses, this.width) = (image, name, key, addresses, width);
            if (Pictures.Ready(key) is { } hit) { wanted = true; Put(hit, false); }
            image.AttachedToVisualTree += (_, _) => { Leave(); foreach (var s in image.GetVisualAncestors().OfType<Scroller>()) if (s.Sideways) shelf ??= s; else page ??= s; if (page is not null) page.Moved += Look; if (shelf is not null) shelf.Moved += Look; Soon(); };
            image.DetachedFromVisualTree += (_, _) => Leave();
        }
        private void Leave() { if (page is not null) page.Moved -= Look; if (shelf is not null) shelf.Moved -= Look; page = shelf = null; }
        /// <summary>Where it stands is only known once everything around it has its place.</summary>
        private void Soon() => Avalonia.Threading.Dispatcher.UIThread.Post(Look, Avalonia.Threading.DispatcherPriority.Loaded);
        private void Look()
        {
            if (image.Parent is not Visual box) return;
            double far = 0;   // in screens
            foreach (var s in new[] { page, shelf })
            {
                if (s is null) continue;
                var room = s.Sideways ? s.Bounds.Width : s.Bounds.Height;
                if (room < 10 || box.TranslatePoint(default, s) is not { } at) continue;
                var (from, size) = s.Sideways ? (at.X, box.Bounds.Width) : (at.Y, box.Bounds.Height);
                far = Math.Max(far, Math.Max(-(from + size), from - room) / room);
            }
            if (far < 1) { if (!wanted) { wanted = true; Load(); } }
            else if (far > 1.8 && wanted) { wanted = here = false; image.Source = null; image.Opacity = 0; if (name is not null) name.IsVisible = true; }
        }
        private async void Load()
        {
            if (Pictures.Ready(key) is { } hit) { Put(hit, false); return; }
            var b = await Pictures.Load(key, addresses, width);
            if (!wanted || here) return;
            if (b is null) { wanted = false; return; }
            Put(b, true);
        }
        private void Put(Bitmap b, bool fades)
        {
            here = true; image.Source = b;
            if (!fades) { image.Opacity = 1; if (name is not null) name.IsVisible = false; return; }
            Clock.Glide(0.25, t => { if (here) image.Opacity = t; }, () => { if (here && name is not null) name.IsVisible = false; });
        }
    }

    /// <summary>A button whose words can turn over into others.</summary>
    public static Tap Worded(string text, string icon, Look look, Action press, double size = 14) => Button(text, icon, look, press, size, true);
    public static Tap Button(string? text, string? icon, Look look, Action press, double size = 14, bool worded = false)
    {
        var big = look == Look.White;
        var row = Row(big ? 10 : 8, icon is null ? null : new Icon(icon, size * 1.3), text is null ? null : T(text, size, big ? FontWeight.Bold : FontWeight.SemiBold));
        row.HorizontalAlignment = HorizontalAlignment.Center; row.VerticalAlignment = VerticalAlignment.Center;
        var round = text is null;
        return new Tap(worded ? new Wording(row) : row, look, press)
        {
            Height = size * (big ? 3.3 : 2.6), MinWidth = size * (big ? 3.3 : 2.6), Corner = 100, Inset = round ? new(0) : new(size * (big ? 1.7 : 1.15), 0), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center
        };
    }
    public static Tap IconButton(string icon, string tip, Action press, Look look = Look.Soft, double size = 38)
    {
        var t = new Tap(new Icon(icon, size * 0.5) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }, look, press) { Width = size, Height = size, Corner = 100, VerticalAlignment = VerticalAlignment.Center };
        ToolTip.SetTip(t, tip); ToolTip.SetShowDelay(t, 600);
        Avalonia.Automation.AutomationProperties.SetName(t, tip);
        return t;
    }

    /// <summary>A text field without a frame, in Medium's letters.</summary>
    public static TextBox Field(string hint, double size)
    {
        var f = new TextBox { Watermark = hint, FontSize = size, FontWeight = FontWeight.SemiBold, FontFamily = Body, BorderThickness = new(0), Background = Brushes.Transparent, Foreground = Brushes.White, CaretBrush = Brushes.White, VerticalContentAlignment = VerticalAlignment.Center, Padding = new(0), MinHeight = size * 1.7 };
        foreach (var key in new[] { "TextControlBackgroundPointerOver", "TextControlBackgroundFocused", "TextControlBackgroundDisabled", "TextControlBorderBrushDisabled", "TextControlBorderBrushFocused", "TextControlBorderBrushPointerOver" }) f.Resources[key] = Brushes.Transparent;
        f.Resources["TextControlForegroundFocused"] = f.Resources["TextControlForegroundPointerOver"] = Brushes.White;
        f.Resources["TextControlPlaceholderForegroundFocused"] = f.Resources["TextControlPlaceholderForegroundPointerOver"] = f.Resources["TextControlPlaceholderForeground"] = White(0.45);
        return f;
    }

    /// <summary>One of a few choices, side by side.</summary>
    public static Border Choice<V>(IReadOnlyList<(V Value, string Name)> all, V now, Action<V> choose)
    {
        var row = new WrapPanel();
        foreach (var (value, name) in all)
        {
            var t = new Tap(T(name, 13, FontWeight.SemiBold).With(x => x.HorizontalAlignment = HorizontalAlignment.Center), Look.Bare, null) { Height = 30, Corner = 8, Inset = new(13, 0), On = Equals(value, now) };
            t.Press = () => { foreach (var o in row.Children.OfType<Tap>()) o.On = o == t; choose(value); };
            row.Children.Add(t);
        }
        return new Border { Background = White(0.07), CornerRadius = new(10), Padding = new(3), Child = row, HorizontalAlignment = HorizontalAlignment.Left };
    }

    public static Tap Switch(bool on, Action<bool> change)
    {
        var knob = new Border { Width = 20, Height = 20, CornerRadius = new(10), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center, Margin = new(3, 0) };
        var track = new Border { Width = 46, Height = 26, CornerRadius = new(13), Child = knob };
        double x = on ? 20 : 0;
        void Paint(double p) { knob.RenderTransform = new TranslateTransform(p, 0); track.Background = White(0.18 + 0.82 * p / 20); knob.Background = p > 10 ? Brushes.Black : Brushes.White; }
        Paint(x);
        var t = new Tap(track, Look.Bare, null) { Corner = 16, Inset = new(4) };
        t.Press = () => { on = !on; double from = x, to = on ? 20 : 0; Clock.Glide(0.2, k => { x = from + (to - from) * k; Paint(x); }); change(on); };
        t.KeepsColors = true;
        return t;
    }
}

/// <summary>Words left and a control right; without the room for both, the control goes below.</summary>
public sealed class TwoSides : Panel
{
    /// <summary>Its words, for the search in the settings.</summary>
    public string Title { get; init; } = "";
    public string? Detail { get; init; }
    /// <summary>Lights the line up, 0 to 1: the search went here.</summary>
    public double Lit
    {
        set
        {
            if (Children.Count < 3) Children.Add(new Border { CornerRadius = new(14), Background = Kit.White(0.16), ZIndex = -1, IsHitTestVisible = false });
            Children[2].Opacity = value;
        }
    }
    private bool stacked;
    protected override Size MeasureOverride(Size s)
    {
        Control words = Children[0], right = Children[1];
        right.Measure(new(s.Width, double.PositiveInfinity));
        words.Measure(Size.Infinity);
        // A long explanation may wrap; a title should not be cut.
        stacked = Math.Min(words.DesiredSize.Width, 190) + right.DesiredSize.Width > s.Width;
        words.Measure(new(stacked ? s.Width : Math.Max(0, s.Width - right.DesiredSize.Width), double.PositiveInfinity));
        return stacked ? new(s.Width, words.DesiredSize.Height + 8 + right.DesiredSize.Height) : new(s.Width, Math.Max(words.DesiredSize.Height, right.DesiredSize.Height));
    }
    protected override Size ArrangeOverride(Size s)
    {
        Control words = Children[0], right = Children[1];
        double w = right.DesiredSize.Width, h = right.DesiredSize.Height;
        if (stacked) { words.Arrange(new(0, 0, s.Width, words.DesiredSize.Height)); right.Arrange(new(0, s.Height - h, w, h)); }
        else { words.Arrange(new(0, 0, s.Width - w, s.Height)); right.Arrange(new(s.Width - w, (s.Height - h) / 2, w, h)); }
        if (Children.Count > 2) Children[2].Arrange(new Rect(s).Inflate(new Thickness(14, 0)));
        return s;
    }
}

/// <summary>Phosphor's thin icons (MIT). They take the colour of the text around them.</summary>
public sealed partial class Icon : Control
{
    private static readonly ConcurrentDictionary<string, Geometry?> known = new();
    [GeneratedRegex(" d=\"([^\"]+)\"")] private static partial Regex Way();
    private Geometry? shape;
    public Icon(string name, double size = 18) { Width = Height = size; Name = name; }
    public new string Name { set { shape = known.GetOrAdd(value, Read); InvalidateVisual(); } }
    public static bool Exists(string name) => Assembly.GetExecutingAssembly().GetManifestResourceInfo("icon." + name) is not null;

    private static Geometry? Read(string name)
    {
        using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon." + name);
        if (s is null) return null;
        var text = new StreamReader(s).ReadToEnd();
        var paths = Way().Matches(text).Select(m => m.Groups[1].Value).ToList();
        if (name == "pause.fill") paths = ["M66,40h28a14,14,0,0,1,14,14v148a14,14,0,0,1,-14,14h-28a14,14,0,0,1,-14,-14v-148a14,14,0,0,1,14,-14zM162,40h28a14,14,0,0,1,14,14v148a14,14,0,0,1,-14,14h-28a14,14,0,0,1,-14,-14v-148a14,14,0,0,1,14,-14z"];
        return Geometry.Parse("F1 " + string.Join(" ", paths));
    }
    static Icon() => AffectsRender<Icon>(TextElement.ForegroundProperty);
    public override void Render(DrawingContext c)
    {
        if (shape is null) return;
        using (c.PushTransform(Matrix.CreateScale(Bounds.Width / 256, Bounds.Height / 256))) c.DrawGeometry(TextElement.GetForeground(this) ?? Brushes.White, null, shape);
    }
}

public enum Look { White, Soft, Bare, Picture, Pill }

/// <summary>
/// Everything that can be pressed. Chosen with keys or a controller, a white panel slides under it and its words turn
/// black; white buttons and pictures grow instead. No outlines anywhere, and never two white things at once.
/// </summary>
public class Tap : Panel
{
    private readonly Border plate = new() { IsHitTestVisible = false };
    private readonly Border body = new();
    private bool hover, down, chosen, on;
    public Look Look { get; }
    public Action? Press { get; set; }
    /// <summary>Takes an arrow key for itself.</summary>
    public Func<Way, bool>? Steers { get; set; }
    /// <summary>The page's white button stays the one that Enter presses.</summary>
    public bool LeavesWhite { get; set; }
    public bool KeyStop { get; set; } = true;
    public bool KeepsColors { get; set; }
    /// <summary>Asked before a click is taken, with how many clicks it is in a row.</summary>
    public Func<int, bool>? May { get; set; }
    /// <summary>What was pressed last: a pop-up comes from there.</summary>
    public static (Tap? Tap, long At) Latest { get; private set; }
    /// <summary>A short press-in, also for keys.</summary>
    public void Dip()
    {
        if (!Clock.Moves) return;
        dips = true; Paint(); double t = 0;
        Clock.Run(dt => { if ((t += dt) < 0.09) return true; dips = false; Paint(); return false; });
    }
    private bool dips;
    public void Push() { Latest = (this, Environment.TickCount64); Press?.Invoke(); }
    public Game? Game { get; set; }
    /// <summary>The part that counts for the arrow keys, if it is not the whole control.</summary>
    public Func<Rect>? Spot { get; set; }
    public double Corner { set => plate.CornerRadius = new(value); }
    public Thickness Inset { set => body.Padding = value; }
    public bool On { get => on; set { on = value; Paint(); } }
    public bool Chosen { get => chosen; set { chosen = value; Paint(); } }

    public Tap(Control content, Look look, Action? press)
    {
        Look = look; Press = press;
        Background = Brushes.Transparent;
        Cursor = new Cursor(StandardCursorType.Hand);
        body.Child = content;
        Children.Add(plate); Children.Add(body);
        plate.Transitions = [new BrushTransition { Property = Border.BackgroundProperty, Duration = TimeSpan.FromMilliseconds(140) }];
        // Words change their colour with the plate: at once, they stood white on white for a moment.
        body.Transitions = [new BrushTransition { Property = TextElement.ForegroundProperty, Duration = TimeSpan.FromMilliseconds(140) }];
        RenderTransformOrigin = RelativePoint.Center;
        if (look is Look.Picture or Look.White or Look.Pill) { RenderTransform = Avalonia.Media.Transformation.TransformOperations.Parse("scale(1)"); Transitions = [new TransformOperationsTransition { Property = RenderTransformProperty, Duration = TimeSpan.FromMilliseconds(180), Easing = new CubicEaseOut() }]; }
        Focusable = false;
        Paint();
    }
    public Control Content => body.Child!;

    protected override Avalonia.Automation.Peers.AutomationPeer OnCreateAutomationPeer() => new Peer(this);
    /// <summary>What screen readers see: a button with a name.</summary>
    private sealed class Peer(Tap t) : Avalonia.Automation.Peers.ControlAutomationPeer(t), Avalonia.Automation.Provider.IInvokeProvider
    {
        protected override Avalonia.Automation.Peers.AutomationControlType GetAutomationControlTypeCore() => Avalonia.Automation.Peers.AutomationControlType.Button;
        protected override bool IsControlElementCore() => true;
        protected override bool IsContentElementCore() => true;
        protected override string? GetNameCore() => Avalonia.Automation.AutomationProperties.GetName(t) ?? t.Game?.Name ?? string.Join(", ", t.GetVisualDescendants().OfType<TextBlock>().Select(b => b.Text));
        public void Invoke() => t.Push();
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); KeyCursor.Changed += Paint; Paint(); }
    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e) { base.OnDetachedFromVisualTree(e); KeyCursor.Changed -= Paint; hover = down = false; if (chosen) KeyCursor.Lost(this); }
    protected override void OnPointerEntered(PointerEventArgs e) { base.OnPointerEntered(e); hover = true; Paint(); }
    protected override void OnPointerExited(PointerEventArgs e) { base.OnPointerExited(e); hover = down = false; Paint(); }
    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (Game is { } g && Steers is null && e.GetCurrentPoint(this).Properties.IsRightButtonPressed) { e.Handled = true; GameMenu.Show(g); return; }
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed || Press is null) return;
        if (May?.Invoke(e.ClickCount) == false) { e.Handled = true; return; }
        down = true; e.Handled = true; Paint();
    }
    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (!down) return;
        down = false; Paint(); e.Handled = true;
        if (new Rect(Bounds.Size).Contains(e.GetPosition(this))) Push();
    }

    /// <summary>Under the mouse or the keys.</summary>
    public bool Lit { get; private set; }
    public event Action? LitChanged;
    public void Paint()
    {
        var bright = hover && !KeyCursor.Active;
        if ((bright || chosen) != Lit) { Lit = !Lit; LitChanged?.Invoke(); }
        var (fill, ink) = Look switch
        {
            Look.White when KeyCursor.Active && !chosen && KeyCursor.Current is { LeavesWhite: false } => (0.16, false),
            Look.White => (down ? 0.85 : 1, true),
            Look.Picture => (0, false),
            Look.Pill => (on ? down ? 0.85 : 1 : down ? 0.3 : bright || chosen ? 0.24 : 0.12, on),
            _ when chosen => (1, true),
            Look.Soft => (down ? 0.3 : bright ? 0.22 : on ? 0.28 : 0.13, false),
            _ => (down ? 0.2 : on ? 0.2 : bright ? 0.11 : 0, false)
        };
        // Every step of the arrow keys paints all buttons, hidden pages too: a new brush or size starts a transition, so only a real change sets one.
        var next = KeepsColors && chosen ? 0.28 : fill;
        if (next != shade) plate.Background = Kit.White(shade = next);
        TextElement.SetForeground(body, ink && !KeepsColors ? Brushes.Black : Brushes.White);
        if (Look is Look.Picture && Steers is null) Grow(chosen ? 1.07 : bright ? 1.03 : 1);
        if (Look is Look.White or Look.Pill) Grow((chosen ? 1.06 : 1) * (Look is Look.Pill && (down || dips) ? 0.965 : 1));
        if (Look is Look.Pill) ZIndex = chosen ? 1 : 0;
        // Not the covers of Home: they fill the page, and in front they would take every click meant for the buttons below them.
        if (Look is Look.Picture && Steers is null) ZIndex = chosen || bright ? 1 : 0;
    }
    private double shade = double.NaN, size;
    private ITransform? sized;
    private void Grow(double s)
    {
        if (s == size && RenderTransform == sized) return;
        size = s;
        RenderTransform = sized = Avalonia.Media.Transformation.TransformOperations.Parse(FormattableString.Invariant($"scale({s})"));
    }

    /// <summary>The panel comes over from the control chosen before.</summary>
    public void SlideFrom(Tap other)
    {
        if (Look is Look.Picture or Look.White or Look.Pill || other.Look is Look.Picture or Look.Pill || Bounds.Width < 1 || other.TranslatePoint(default, this) is not { } way) return;
        if (Math.Abs(way.X) > 420 || Math.Abs(way.Y) > 260) return;
        double sx = other.Bounds.Width / Bounds.Width, sy = other.Bounds.Height / Bounds.Height;
        plate.RenderTransformOrigin = RelativePoint.TopLeft;
        Clock.Glide(0.17, t => plate.RenderTransform = t >= 1 ? null : new MatrixTransform(new Matrix(sx + (1 - sx) * t, 0, 0, sy + (1 - sy) * t, way.X * (1 - t), way.Y * (1 - t))));
    }
}

/// <summary>A game's name on one line. One that does not fit ends in "…"; while its button is lit it glides to its end and back.</summary>
public sealed class GlidingName : Panel
{
    private const double Rest = 0.45, Speed = 42, End = 1.3, Back = 0.45, Pause = 1.6;
    private readonly TextBlock still, whole;
    private Tap? tap;
    private double t, over;
    public GlidingName(string text, double size, FontWeight weight, double opacity, double width)
    {
        Width = width; ClipToBounds = true;
        still = Kit.T(text, size, weight, opacity); still.Width = width;
        whole = Kit.T(text, size, weight, opacity); whole.TextTrimming = TextTrimming.None; whole.IsVisible = false;
        var free = new Canvas { Children = { whole } };   // a canvas lets the name be as wide as it is
        Children.Add(still); Children.Add(free);
    }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); tap = this.FindAncestorOfType<Tap>(); if (tap is not null) tap.LitChanged += Look; }
    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e) { base.OnDetachedFromVisualTree(e); if (tap is not null) tap.LitChanged -= Look; tap = null; Stop(); }
    private void Look()
    {
        if (tap is not { Lit: true } || !Clock.Moves) { Stop(); return; }
        whole.IsVisible = true; whole.Measure(Size.Infinity); over = whole.DesiredSize.Width - Width; whole.IsVisible = false;
        if (over < 1) return;
        t = 0; Clock.Run(Step);
    }
    private void Stop() { t = -1; whole.IsVisible = false; still.Opacity = whole.Opacity; }
    private bool Step(double dt)
    {
        if (t < 0 || tap is not { Lit: true }) { Stop(); return false; }
        t += dt;
        whole.IsVisible = t > Rest; still.Opacity = whole.IsVisible ? 0 : whole.Opacity;
        whole.RenderTransform = new TranslateTransform(-over * At(t, over), 0);
        return true;
    }
    /// <summary>0 = its beginning, 1 = its end.</summary>
    internal static double At(double t, double over)
    {
        double go = Math.Max(0.6, over / Speed), round = go + End + Back + Pause;
        if (t < Rest) return 0;
        t = (t - Rest) % round;
        return t < go ? Soft(t / go) : t < go + End ? 1 : t < go + End + Back ? 1 - Soft((t - go - End) / Back) : 0;
    }
    private static double Soft(double x) => x * x * (3 - 2 * x);
}

public enum Way { Left, Right, Up, Down }

/// <summary>Arrow keys, WASD and controllers choose whatever lies in their direction.</summary>
public static class KeyCursor
{
    public static Tap? Current { get; private set; }
    /// <summary>Keys are in use; the mouse ends that.</summary>
    public static bool Active { get; private set; }
    public static event Action? Changed;
    /// <summary>Areas from the front to the back: the page, then the bar. A pop-up stands alone.</summary>
    public static Func<IReadOnlyList<Visual>> Areas { get; set; } = () => [];
    public static Func<Tap?> First { get; set; } = () => null;
    /// <summary>Nothing lies that way: the page may know a place.</summary>
    public static Action<Way> Nowhere { get; set; } = _ => { };
    private static double? column;
    /// <summary>What was chosen last.</summary>
    public static Tap? Was => was.TryGetTarget(out var t) ? t : null;
    private static readonly WeakReference<Tap> was = new(null!);

    public static void Lost(Tap t) { if (Current == t) { t.Chosen = false; Current = null; Changed?.Invoke(); } }
    public static void Mouse() { if (!Active) return; Active = false; Choose(null, false); }

    public static void Choose(Tap? t, bool slide = true)
    {
        if (t is not null) Active = true;
        if (t == Current) { Changed?.Invoke(); return; }
        var old = Current;
        if (old is not null) was.SetTarget(old);
        Current = t;
        if (old is not null) old.Chosen = false;
        if (t is not null) { t.Chosen = true; if (old is not null && slide) t.SlideFrom(old); Bring(t); }
        Changed?.Invoke();
    }

    private static IEnumerable<(Tap Tap, Rect At)> In(Visual area, Visual top) => area.GetVisualDescendants().OfType<Tap>()
        .Where(t => t.KeyStop && t.IsEffectivelyVisible && t.IsEffectivelyEnabled && t.Bounds.Width > 0)
        .Select(t => (t, Place(t, top) ?? default)).Where(t => t.Item2.Width > 0);
    /// <summary>In the window's own measure, also when Big Picture enlarges everything.</summary>
    private static Rect? Place(Tap t, Visual top) => t.TransformToVisual(top) is { } m ? (t.Spot?.Invoke() ?? new Rect(t.Bounds.Size)).TransformToAABB(m) : null;

    public static void Move(Way way)
    {
        var areas = Areas();
        if (areas.Count == 0 || TopLevel.GetTopLevel(areas[0]) is not { } top) return;
        Active = true;
        if (Current is null || !Current.IsEffectivelyVisible)
        {
            var first = First() ?? areas.SelectMany(a => In(a, top).Where(t => t.At.Y >= 0 && t.At.Bottom <= top.Bounds.Height).OrderBy(t => t.At.Y).ThenBy(t => t.At.X)).Select(t => t.Tap).FirstOrDefault();
            Choose(first);
            if (first?.Steers is null) return;   // the covers take the very first press already
        }
        if (Current is not { } now) return;
        if (now.Steers?.Invoke(way) == true) { Changed?.Invoke(); return; }
        if (Place(now, top) is not { } from) return;
        var home = areas.Select((a, i) => (a, i)).FirstOrDefault(a => a.a.IsVisualAncestorOf(now)).i;
        var upright = way is Way.Up or Way.Down;
        if (!upright) column = null; else column ??= from.Center.X;
        for (var n = 0; n < areas.Count; n++)
        {
            var i = n == 0 ? home : n <= home ? n - 1 : n;
            if (n > 0 && !upright) break;
            var all = In(areas[i], top).Where(t => t.Tap != now).Where(t => !upright || t.At.Right > 8 && t.At.X < top.Bounds.Width - 8);
            if (n > 0) all = all.Where(t => t.At.Bottom > 0 && t.At.Y < top.Bounds.Height);   // only what can be seen
            var best = Best(from, way, all, upright ? column!.Value : from.Center.Y);
            if (best is not null) { Choose(best); return; }
        }
        Nowhere(way);
    }

    /// <summary>The nearest one that way. What lies straight ahead beats what is near but off to the side.</summary>
    public static T? Best<T>(Rect from, Way way, IEnumerable<(T Tap, Rect At)> all, double line) where T : class
    {
        T? best = null; var least = double.MaxValue;
        foreach (var (t, r) in all)
        {
            var (ahead, gap, aside, off) = way switch
            {
                Way.Right => (r.Center.X - from.Center.X, r.X - from.Right, Apart(r.Y, r.Bottom, from.Y, from.Bottom), Math.Abs(r.Center.Y - line)),
                Way.Left => (from.Center.X - r.Center.X, from.X - r.Right, Apart(r.Y, r.Bottom, from.Y, from.Bottom), Math.Abs(r.Center.Y - line)),
                Way.Down => (r.Center.Y - from.Center.Y, r.Y - from.Bottom, Apart(r.X, r.Right, line, line), Math.Abs(r.Center.X - line)),
                _ => (from.Center.Y - r.Center.Y, from.Y - r.Bottom, Apart(r.X, r.Right, line, line), Math.Abs(r.Center.X - line))
            };
            if (ahead < 4 || gap < -Math.Min(24, (way is Way.Left or Way.Right ? r.Width : r.Height) / 2)) continue;
            if (way is Way.Left or Way.Right && aside > 6) continue;
            var score = Math.Max(gap, 0) + aside * 0.6 + off * 0.05;
            if (score < least) { least = score; best = t; }
        }
        return best;
    }
    private static double Apart(double a, double b, double c, double d) => Math.Max(0, Math.Max(c - b, a - d));

    /// <summary>Scrolls every list around it until it stands in sight with room to spare.</summary>
    private static void Bring(Tap t)
    {
        foreach (var s in t.GetVisualAncestors().OfType<Scroller>())
        {
            if (s.Content is not Visual inner || t.TranslatePoint(default, inner) is not { } p) continue;
            if (s.Sideways) s.Go(p.X - 70 < s.Aim ? p.X - 70 : p.X + t.Bounds.Width + 70 > s.Aim + s.Viewport.Width ? p.X + t.Bounds.Width + 70 - s.Viewport.Width : s.Aim);
            else s.Go(p.Y - 130 < s.Aim ? p.Y - 130 : p.Y + t.Bounds.Height + 90 > s.Aim + s.Viewport.Height ? p.Y + t.Bounds.Height + 90 - s.Viewport.Height : s.Aim);
        }
    }
}

/// <summary>A list that glides, with the wheel as well as with keys.</summary>
public sealed class Scroller : ScrollViewer
{
    protected override Type StyleKeyOverride => typeof(ScrollViewer);
    public bool Sideways { get; }
    /// <summary>It went on by some way, or has another size: pictures come and go by it.</summary>
    public event Action? Moved;
    private double noticed;
    /// <summary>Where it is going.</summary>
    public double Aim { get; private set; }
    private bool gliding;
    private double Here { get => Sideways ? Offset.X : Offset.Y; set => Offset = Sideways ? Offset.WithX(value) : Offset.WithY(value); }
    private double Most => Math.Max(0, Sideways ? Extent.Width - Viewport.Width : Extent.Height - Viewport.Height);

    public Scroller(Control content, bool sideways = false)
    {
        Sideways = sideways; Content = content;
        HorizontalScrollBarVisibility = sideways ? ScrollBarVisibility.Hidden : ScrollBarVisibility.Disabled;
        VerticalScrollBarVisibility = sideways ? ScrollBarVisibility.Disabled : ScrollBarVisibility.Hidden;
        AddHandler(PointerWheelChangedEvent, Wheel, RoutingStrategies.Tunnel);
        ScrollChanged += (_, _) => { if (!gliding) Aim = Here; Melt(); if (Math.Abs(Here - noticed) > 120) { noticed = Here; Moved?.Invoke(); } };
        SizeChanged += (_, _) => Moved?.Invoke();
        if (!sideways) SizeChanged += (_, _) => Melt();
    }
    /// <summary>In a pop-up there is no bar to stay clear of: it fades at an end only while something goes on there, and the first and the last line stand clear.</summary>
    public bool InCard { get; init; }
    /// <summary>Fades at the bottom too, for a page that ends above something.</summary>
    public bool FootFades { get; init; }
    /// <summary>true: the wheel is not for this list right now.</summary>
    public Func<PointerWheelEventArgs, bool>? Leaves { get; set; }
    private void MeltInCard()
    {
        double Step(double more) => Math.Clamp(Math.Round(more / 6) * 6, 0, 36);
        double above = Step(Offset.Y), below = Step(Most - Offset.Y);
        if (above + below < 1 || Bounds.Height < 100) { OpacityMask = null; ends = default; return; }
        var now = (above, below, Bounds.Height);
        if (OpacityMask is not null && now == ends) return;
        ends = now;
        OpacityMask = Backdrop.Down((above > 0 ? Colors.Transparent : Colors.Black, 0), (Colors.Black, above / Bounds.Height), (Colors.Black, 1 - below / Bounds.Height), (below > 0 ? Colors.Transparent : Colors.Black, 1));
    }
    private (double, double, double) ends;
    /// <summary>What scrolls up fades away before it reaches the bar's words.</summary>
    private void Melt()
    {
        if (Sideways) return;
        if (InCard) { MeltInCard(); return; }
        var foot = (FootFades || MainWindow.Now?.BigPicture == true) && Offset.Y < Most - 2;
        if (Offset.Y < 2 && !foot || Bounds.Height < 200) { OpacityMask = null; return; }
        var now = (Offset.Y < 2, foot, Bounds.Height);
        if (OpacityMask is not null && now == melted) return;   // the same again: no new layer for every step
        melted = now;
        double from = 44 / Bounds.Height, to = 84 / Bounds.Height, end = 1 - 50 / Bounds.Height;
        var top = Offset.Y < 2 ? Colors.Black : Colors.Transparent;
        OpacityMask = Backdrop.Down((top, 0), (top, from), (Colors.Black, to), (Colors.Black, end), (foot ? Colors.Transparent : Colors.Black, 1));
    }
    private (bool, bool, double) melted;
    private void Wheel(object? sender, PointerWheelEventArgs e)
    {
        if (Leaves?.Invoke(e) == true) return;
        var shift = e.KeyModifiers.HasFlag(KeyModifiers.Shift);
        var (x, y) = shift ? (e.Delta.Y, 0) : (e.Delta.X, e.Delta.Y);
        if (Sideways ? Math.Abs(x) <= Math.Abs(y) : Math.Abs(y) < Math.Abs(x)) return;
        // The covers in a page and shelves take sideways movement; the page takes the rest.
        Go(Aim - (Sideways ? x : y) * 120);
        e.Handled = true;
    }
    public void Go(double to)
    {
        Aim = Math.Clamp(to, 0, Most);
        if (!Clock.Moves) { Here = Aim; return; }
        if (gliding) return;
        gliding = true;
        Clock.Run(dt =>
        {
            Aim = Math.Clamp(Aim, 0, Most);
            var left = Aim - Here;
            if (Math.Abs(left) < 0.6 || !this.IsAttachedToVisualTree()) { Here = Aim; gliding = false; return false; }
            Here += left * (1 - Math.Exp(-14 * dt));
            return true;
        });
    }
    public void Jump(double to) { Aim = to; Here = to; }
}

/// <summary>A row of pictures under a heading. It fades out at the sides and shows arrows to the mouse.</summary>
public sealed class Shelf : Panel
{
    public Shelf(string title, IEnumerable<Control> items, double gap = 18, Tap? more = null, double side = 48)
    {
        var row = Kit.Row(gap); row.Margin = new(side, 15, side, 16);
        // What can be seen comes at once, the rest a few at a time when nothing moves.
        var rest = items.GetEnumerator();
        bool More(int many) { while (many-- > 0) { if (!rest.MoveNext()) return false; rest.Current.VerticalAlignment = VerticalAlignment.Top; row.Children.Add(rest.Current); } return true; }
        if (More(8)) _ = Fill();
        async Task Fill()
        {
            do { await Task.Delay(30); await MainWindow.Now.Calm(); } while (More(2));
            if (this.FindAncestorOfType<Page>() is { IsVisible: false } page) MainWindow.Now.Settle(page);
        }
        var list = new Scroller(row, true) { ClipToBounds = true };
        var head = Kit.Row(14, Kit.T(title, 19, FontWeight.Bold), more); head.Margin = new(side, 0, side, 0);
        Tap Arrow(string icon, HorizontalAlignment at, int way)
        {
            var t = Kit.IconButton(icon, way < 0 ? Text.L("Zurück", "Back") : Text.L("Weiter", "More"), () => list.Go(list.Aim + way * list.Viewport.Width * 0.8), Look.Soft, 40);
            t.HorizontalAlignment = at; t.Margin = new(12, 0); t.KeyStop = false; t.Opacity = 0; t.IsHitTestVisible = false;
            t.Transitions = [new DoubleTransition { Property = OpacityProperty, Duration = TimeSpan.FromMilliseconds(150) }];
            return t;
        }
        Tap left = Arrow("chevron.left", HorizontalAlignment.Left, -1), right = Arrow("chevron.right", HorizontalAlignment.Right, 1);
        var area = new Panel { Children = { list, left, right } };
        void Arrows()
        {
            var most = list.Extent.Width - list.Viewport.Width;
            foreach (var (t, yes) in new[] { (left, list.Offset.X > 4), (right, list.Offset.X < most - 4) }) { var v = yes && area.IsPointerOver; t.Opacity = v ? 1 : 0; t.IsHitTestVisible = v; }
            list.OpacityMask = Fade(list.Offset.X > 4, list.Offset.X < most - 4);
        }
        area.PointerEntered += (_, _) => Arrows(); area.PointerExited += (_, _) => Arrows(); list.ScrollChanged += (_, _) => Arrows();
        Children.Add(Kit.Col(0, head, area));
    }
    private static IBrush? Fade(bool left, bool right) => !left && !right ? null : new LinearGradientBrush
    {
        StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(1, 0, RelativeUnit.Relative),
        GradientStops = { new(left ? Colors.Transparent : Colors.Black, 0), new(Colors.Black, 0.05), new(Colors.Black, 0.95), new(right ? Colors.Transparent : Colors.Black, 1) }
    };
}
