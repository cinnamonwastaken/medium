using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.VisualTree;
using QRCoder;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>The name on black, with one short sound. A key or a click ends it at once.</summary>
public sealed class Opening : Panel
{
    private readonly TaskCompletionSource over = new();
    private readonly Border dark = new() { Background = Brushes.Black };
    private readonly Word word;
    public Opening(OpeningStyle style)
    {
        Background = Brushes.Transparent;
        word = new Word(style);
        Children.Add(dark); Children.Add(word);
        PointerPressed += (_, e) => { e.Handled = true; Skip(); };
    }
    public void Skip() => over.TrySetResult();
    public Word Word => word;
    /// <summary>Until the name has stood for a while and `ready` is there, or somebody does not want to wait.</summary>
    public async Task Play(Task ready)
    {
        await Task.WhenAny(over.Task, Task.Delay(300));
        Sound.Opening(); word.Come();
        await Task.WhenAny(over.Task, Task.Delay(Clock.Moves ? 2200 : 900));
        await Task.WhenAny(over.Task, ready, Task.Delay(1500));
    }
    /// <summary>Every letter in its place: from here the first page takes the word over.</summary>
    public Task Stand()
    {
        var there = new TaskCompletionSource();
        word.Hurry(() => there.TrySetResult());
        return Task.WhenAny(there.Task, Task.Delay(600));
    }
    /// <summary>It fades above the pages, which can already be used.</summary>
    public void Leave(Action gone)
    {
        IsHitTestVisible = false; word.Leave(); double t = 0;
        Clock.Run(dt => { t = Math.Min(1, t + dt / 0.4); dark.Opacity = 1 - t * t * (3 - 2 * t); if (t < 1) return true; gone(); return false; });
    }
}

/// <summary>How far each part of a start is, from the seconds since Play (on the Mac: LaunchPose in LaunchView.swift).</summary>
public readonly record struct LaunchPose(double T)
{
    /// <summary>From here on the game's picture opens: it waits until that is there.</summary>
    public const double Opens = 1.4, Ends = 2.35;
    private double Part(double from, double time) => Math.Clamp((T - from) / time, 0, 1);
    private static double Soft(double x) => x * x * x * (x * (6 * x - 15) + 10);
    private static double Out(double x) => 1 - Math.Pow(1 - x, 4);
    public double Dark => Soft(Part(0, 0.5));
    /// <summary>From the page to the middle, with a little lift on the way.</summary>
    public double Way => Out(Part(0, 0.62));
    public double Lift => Math.Sin(Math.PI * Math.Pow(Part(0, 0.62), 0.7));
    /// <summary>The disc goes into its case.</summary>
    public double In => Soft(Part(0.5, 0.62));
    /// <summary>The case takes it: a small push, and light runs over the front.</summary>
    public double Push => Math.Sin(Math.PI * Part(1.08, 0.34)) * (1 - 0.35 * Part(1.08, 0.34));
    public double Light => Part(1.1, 0.55);
    public double Open => Soft(Part(Opens, 0.85));
    public double Gone => Part(Opens + 0.06, 0.34);
    public double Words => Out(Part(Opens + 0.4, 0.55));
}

/// <summary>The moment between Play and the game: the case comes to the middle, its disc goes in, and the game's picture opens out of it until the game is there.</summary>
public sealed class LaunchView : Panel
{
    private bool left;
    private readonly Action<LaunchView> gone;
    /// <summary>It begins to go: what it took from the page is there again behind it.</summary>
    private readonly Action leaves;
    private readonly Game game;
    private readonly Handover? from;
    private readonly Border dark = new() { Background = new SolidColorBrush(Color.FromRgb(10, 9, 14)), Opacity = 0 };
    private readonly Image art = new() { Stretch = Stretch.UniformToFill, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, IsVisible = false, RenderTransformOrigin = RelativePoint.Center };
    private readonly Border floor = new() { IsHitTestVisible = false, Opacity = 0, Background = Backdrop.Down((Color.FromArgb(0, 0, 0, 0), 0), (Color.FromArgb(40, 0, 0, 0), 0.45), (Color.FromArgb(225, 0, 0, 0), 1)) };
    private readonly LaunchCase stage;
    private readonly StackPanel words;
    private readonly TextBlock line;
    private readonly Image logo = new() { MaxHeight = 120, MaxWidth = 420, Stretch = Stretch.Uniform, IsVisible = false };
    private double t, waited, drift, turn;
    private bool ready;

    public void Leave() { if (left) return; left = true; IsHitTestVisible = false; Launcher.Now.Changed -= Look; leaves(); Clock.Glide(0.4, t => Opacity = 1 - t, () => gone(this)); }
    public LaunchView(Game g, Handover? from, Action<LaunchView> gone, Action leaves)
    {
        (game, this.from, this.gone, this.leaves) = (g, from, gone, leaves);
        ClipToBounds = true; Background = Brushes.Transparent;   // clicks land here from the first moment
        stage = new(g, this, from?.DiscOut != false);
        var title = Kit.Title(g.Name, 42).With(n => { n.TextWrapping = TextWrapping.Wrap; n.MaxLines = 2; n.TextAlignment = TextAlignment.Center; n.HorizontalAlignment = HorizontalAlignment.Center; n.MaxWidth = 760; });
        line = Kit.T(g.Store is Store.Steam or Store.Epic ? L($"{g.Store.Title()} startet das Spiel …", $"{g.Store.Title()} is starting the game…") : L("Wird gestartet …", "Starting…"), 15, FontWeight.Medium, 0.85);
        line.VerticalAlignment = VerticalAlignment.Center;
        words = Kit.Col(18, new Panel { Children = { title, logo } }, Kit.Row(12, CaseDesign.ShowsDisc(g) ? new LaunchDisc(g, this) : null, line).With(r => r.HorizontalAlignment = HorizontalAlignment.Center));
        words.VerticalAlignment = VerticalAlignment.Bottom; words.HorizontalAlignment = HorizontalAlignment.Center; words.Opacity = 0; words.IsHitTestVisible = false;
        Children.Add(dark); Children.Add(art); Children.Add(floor); Children.Add(stage); Children.Add(words);
        SizeChanged += (_, _) => { words.Margin = new(40, 0, 40, Math.Max(Bounds.Height * 0.09, 44)); Pose(); };
        PointerPressed += (_, e) => { e.Handled = true; Leave(); };
        Launcher.Now.Changed += Look;
        if (!Clock.Moves) { t = LaunchPose.Opens; stage.IsVisible = false; Clock.Run(dt => { Opacity = Math.Min(1, Opacity + dt / 0.3); return Opacity < 1 && !left; }); Opacity = 0; }
        _ = Art(); _ = Logo(title); _ = Wait();
        Clock.Run(Tick); Pose();
    }
    private async Task Wait() { await Task.Delay(45_000); Leave(); }   // Steam asks something, or the PC is slow: what is behind it matters more now
    private async void Look()
    {
        var now = Launcher.Now;
        if (now.Running?.Id != game.Id) { Leave(); return; }
        if (now.Starting || left) return;
        line.Text = L("Läuft", "Running");
        await Task.Delay(900); Leave();
    }
    private async Task Art()
    {
        try { if (await Task.Run(async () => await Pictures.First(await Pictures.Hero(game), 1920) is { } f ? Taken(f.Picture) : null) is { } b) { art.Source = b; art.IsVisible = true; Pose(); } }
        catch (Exception e) when (e is IOException or HttpRequestException or TaskCanceledException) { Log.Write("launch", e.Message); }
        ready = true;
        static Avalonia.Media.Imaging.Bitmap Taken(SKBitmap p) { using (p) return Pictures.ToAvalonia(p); }
    }
    private async Task Logo(TextBlock title)
    {
        if (game.SteamId is not { } id || game.Cover is not null || await Pictures.Load($"logo {id}", () => Task.FromResult(new[] { SteamArt.Logo(id) }), 840) is not { } b) return;
        logo.Source = b; logo.IsVisible = true; title.Opacity = 0; title.FontSize = 1; title.LineHeight = 1;   // the logo is the name
    }
    private bool Tick(double dt)
    {
        if (left && Opacity <= 0.01 || !this.IsAttachedToVisualTree() && t > 0.2) return false;
        // The picture is still on its way: the closed case waits a moment for it.
        if (t < LaunchPose.Opens && t + dt >= LaunchPose.Opens && !ready && waited < 1.5) { waited += dt; t = LaunchPose.Opens - 1e-6; } else t += dt;
        turn = (turn - 40 * dt) % 360;
        if (t > LaunchPose.Opens) drift = Math.Min(1, drift + dt / 9);
        Pose();
        return t < LaunchPose.Ends || drift < 1 && Clock.Moves && !Sheet.Slow;
    }
    /// <summary>Where the case stands: from the page to the middle.</summary>
    internal Rect Front(LaunchPose p)
    {
        double h = Math.Min(Bounds.Height * 0.46, 420), w = h * 2 / 3; var middle = new Point(Bounds.Width / 2, Bounds.Height * 0.46);
        double way = from is null ? 1 : p.Way, scale = 1 + 0.05 * p.Lift - 0.035 * p.Push + 0.1 * p.Gone;
        if (from is { } f) { middle = new(f.Front.Center.X + (middle.X - f.Front.Center.X) * way, f.Front.Center.Y + (middle.Y - f.Front.Center.Y) * way); h = f.Front.Height + (h - f.Front.Height) * way; w = h * 2 / 3; }
        w *= scale; h *= scale;
        return new(middle.X - w / 2, middle.Y - h / 2, w, h);
    }
    private void Pose()
    {
        if (Bounds.Width < 1) return;
        var p = new LaunchPose(t);
        dark.Opacity = p.Dark; floor.Opacity = p.Open; words.Opacity = p.Words;
        words.RenderTransform = new TranslateTransform(0, 22 * (1 - p.Words));
        art.Width = Bounds.Width; art.Height = Bounds.Height;
        // The picture opens out of the case, a little larger at first, and drifts on while the game loads.
        var o = p.Open; var size = 1.14 - 0.09 * o - 0.05 * (1 - Math.Pow(1 - drift, 2)); var f = Front(new(LaunchPose.Opens));
        art.RenderTransform = new ScaleTransform(size, size); art.Opacity = Math.Min(1, o * 12);
        if (o < 1)
        {
            double x = f.X * (1 - o), y = f.Y * (1 - o), r = f.Right + (Bounds.Width - f.Right) * o, b = f.Bottom + (Bounds.Height - f.Bottom) * o, cx = Bounds.Width / 2, cy = Bounds.Height / 2;
            // The cut is made in the picture's own measure, before it grows.
            art.Clip = new RectangleGeometry(new Rect(new Point((x - cx) / size + cx, (y - cy) / size + cy), new Point((r - cx) / size + cx, (b - cy) / size + cy)), 14 * (1 - o), 14 * (1 - o));
        }
        else art.Clip = null;
        stage.IsVisible = p.Gone < 1 && Clock.Moves;
        if (stage.IsVisible) stage.Show(p, turn);
    }
}
internal sealed class LaunchCase : Control
{
    private readonly Game game;
    private readonly LaunchView view;
    private readonly bool disc;
    private LaunchPose pose;
    private double turn;
    public LaunchCase(Game g, LaunchView view, bool disc) { game = g; this.view = view; this.disc = disc; IsHitTestVisible = false; _ = Cases.Load(g); if (CaseDesign.ShowsDisc(g)) _ = Cases.LoadDisc(g); }
    public void Show(LaunchPose p, double angle) { pose = p; turn = angle; InvalidateVisual(); }
    public override void Render(DrawingContext context)
    {
        var f = view.Front(pose); double w = f.Width; var d = CaseDesign.Of(game);
        var place = Sheet.Tilt(f.Center.X, f.Center.Y, 1, 0, f.Height * 3.2);
        var items = new List<Sheet.Item>();
        if (disc && pose.In < 1 && CaseDesign.ShowsDisc(game) && Cases.Disc(game) is { } print) items.AddRange(Sheet.Disc(print, place, w, 0.5, 1 - pose.In, turn - 260 * pose.In, style: d.Disc));
        var picture = Cases.Ready(game) ?? Cases.Preview(game) ?? Cases.Empty;
        items.AddRange(Sheet.Case(picture, place, f.Height, d, at: pose.Light * 2 - 1, glint: 0.9 * Math.Sin(Math.PI * pose.Light)));
        using (context.PushOpacity(1 - pose.Gone)) context.Custom(new Sheet(new Rect(-800, -500, Bounds.Width + 1600, Bounds.Height + 1000), items));
    }
}
/// <summary>The game's disc, small beside the words: it turns while the game loads.</summary>
internal sealed class LaunchDisc : Control
{
    private readonly Game game;
    private double turn, speed;
    public LaunchDisc(Game g, LaunchView view)
    {
        game = g; Width = Height = 30; IsHitTestVisible = false; VerticalAlignment = VerticalAlignment.Center;
        // It picks up speed like a drive.
        Clock.Run(dt => { if (view.Opacity <= 0.01 && speed > 0) return false; speed = Math.Min(420, speed + 110 * dt); turn = (turn + speed * dt) % 360; InvalidateVisual(); return Clock.Moves && !Sheet.Slow; });
    }
    public override void Render(DrawingContext context)
    {
        if (Cases.Disc(game) is { } print) context.Custom(new Sheet(new Rect(-4, -4, 38, 38), [.. Sheet.Disc(print, Sheet.Tilt(15, 15, 1, 0, 400), 30 / 0.94, 0, 1, turn, style: CaseDesign.Of(game).Disc)]));
    }
}

/// <summary>A pop-up in the colours of the game behind it.</summary>
public class Dialog : Panel
{
    public Tap? FirstTap { get; private set; }
    protected TextBlock? Heading { get; private set; }
    /// <summary>What the pop-up was made with.</summary>
    protected Control? Inside { get; private set; }
    /// <summary>What was chosen before it opened.</summary>
    public Tap? Before { get; set; }
    private Border? card;
    /// <summary>Where it comes from, seen from the window's middle: what was pressed to open it.</summary>
    public Vector From { get; set; }
    /// <summary>It is there at once and does not fade in.</summary>
    protected bool Solid { get; set; }
    /// <summary>Drops the rest of a double click that opened it, or that turned one of its pages.</summary>
    protected StepGuard Guard { get; } = new();
    public void Fade(double t)
    {
        if (Solid) return;
        Opacity = t;
        if (card is not null) card.RenderTransform = new MatrixTransform(new Matrix(0.94 + 0.06 * t, 0, 0, 0.94 + 0.06 * t, From.X * 0.14 * (1 - t), From.Y * 0.14 * (1 - t)));
    }
    /// <summary>A click beside the card.</summary>
    protected virtual void Beside() => Close();
    /// <summary>What closing would lose, asked each time; null: nothing. Esc, a controller's B and a click beside the card then ask first.</summary>
    protected Func<(string Title, string Text)?>? Loses { get; set; }
    private bool meant;
    internal virtual (string Title, string Text)? Lost => closing ? null : Loses?.Invoke();
    /// <summary>Closes it without a question.</summary>
    protected void Leave() { meant = true; Close(); }
    private bool closing;
    public Dialog(string? title, Control content, params (string Name, Action? Do)[] buttons) : this(title, content, 440, buttons) { }
    public Dialog(string? title, Control content, double width, params (string Name, Action? Do)[] buttons)
    {
        Background = new SolidColorBrush(Color.FromArgb(150, 0, 0, 0));
        AddHandler(PointerPressedEvent, (_, e) => { if (!Guard.Click(e.ClickCount)) e.Handled = true; }, Avalonia.Interactivity.RoutingStrategies.Tunnel);
        Inside = content;
        var c = MainWindow.Now.Tint;
        Color Mix(double k) => Color.FromRgb((byte)(c.R * k + 14), (byte)(c.G * k + 13), (byte)(c.B * k + 18));
        var row = Kit.Row(10); row.HorizontalAlignment = HorizontalAlignment.Right;
        foreach (var (name, act) in buttons.Reverse())   // the white one stands on the right, where Medium's eye goes last
        {
            var first = name == buttons[0].Name;
            var white = first && name != L("Abbrechen", "Cancel");   // a way out on its own is no invitation
            var t = Kit.Button(name, null, white ? Look.White : Look.Soft, () => { Close(); act?.Invoke(); }, white ? 13 : 13.5);
            if (first) { FirstTap = t; t.Height = 38; } else t.Height = 38;
            row.Children.Add(t);
        }
        // What does not fit a small window scrolls; the buttons always stay in sight. The rim is for what grows below the mouse.
        var inner = new Border { Padding = new(14), Child = content };
        var long_ = new Scroller(inner) { Margin = new(-14), InCard = true };
        // Title and buttons keep their own height, the middle gets what is left.
        var body = new Grid { RowDefinitions = new("Auto,*,Auto") };
        void Stand(Control what, int at) { Grid.SetRow(what, at); body.Children.Add(what); }
        if (title is not null) { Stand(Heading = Kit.Title(title, 24).With(t => t.TextWrapping = TextWrapping.Wrap), 0); long_.Margin = new(-14, 4, -14, -14); }
        Stand(long_, 1);
        void Below(Control answers) { long_.Margin = new(-14, long_.Margin.Top, -14, 4); Stand(answers.Margin(0, 6, 0, 0), 2); }
        if (buttons.Length > 0) Below(row);
        // A content that ends in its own row of buttons ("What fits today?") keeps that row in sight too.
        AttachedToVisualTree += (_, _) =>
        {
            if (buttons.Length > 0 || content is not Panel p || p.Children.LastOrDefault() is not StackPanel { Orientation: Orientation.Horizontal, HorizontalAlignment: HorizontalAlignment.Right } own) return;
            p.Children.Remove(own); Below(own);
        };
        var box = new Border
        {
            Width = width, CornerRadius = new(22), Padding = new(28, 26), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Child = body, RenderTransformOrigin = RelativePoint.Center,
            Background = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(1, 1, RelativeUnit.Relative), GradientStops = { new(Mix(0.62), 0), new(Mix(0.3), 1) } },
            BoxShadow = new BoxShadows(new BoxShadow { Blur = 60, OffsetY = 20, Color = Color.FromArgb(140, 0, 0, 0) })
        };
        // Never wider than the window, also when that gets smaller while it is open.
        SizeChanged += (_, e) => box.MaxWidth = Math.Max(280, e.NewSize.Width - 32);
        box.PointerPressed += (_, e) => e.Handled = true;
        PointerPressed += (_, e) =>
        {
            e.Handled = true;
            // The strip at the top still moves the window.
            var w = MainWindow.Now;
            if (e.GetPosition(w).Y < 40 && !w.BigPicture) { if (e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) w.BeginMoveDrag(e); return; }
            Beside();
        };
        Children.Add(box); card = box;
        SizeChanged += (_, _) => { if (Bounds.Height >= 50) box.MaxHeight = Bounds.Height - 32; };
        Clock.Glide(0.22, t => { if (!closing) Fade(t); });
        FirstTap ??= content.GetSelfAndVisualDescendants().OfType<Tap>().FirstOrDefault();
    }
    protected void SetFirst(Tap t) => FirstTap = t;
    public virtual void Close()
    {
        if (closing) return;
        if (!meant && Loses?.Invoke() is { } q)
        {
            MainWindow.Now.Show(new Dialog(q.Title, Kit.T(q.Text, 14.5, FontWeight.Normal, 0.8, true), (L("Weitermachen", "Keep Going"), null), (L("Verwerfen", "Discard"), Leave)));
            return;
        }
        closing = true;
        IsHitTestVisible = false;
        MainWindow.Now.Gone(this);
    }

    /// <summary>A short list of things to do.</summary>
    public static Dialog Menu(string title, IEnumerable<(string Icon, string Name, Action Do)> items)
    {
        var col = Kit.Col(2);
        var d = new Dialog(title, col, 360);
        foreach (var (icon, name, act) in items)
        {
            var t = new Tap(Kit.Row(13, new Icon(icon, 19), Kit.T(name, 14.5, FontWeight.SemiBold)).With(r => r.VerticalAlignment = VerticalAlignment.Center), Look.Bare, () => { d.Close(); act(); }) { Height = 42, Corner = 12, Inset = new(12, 0) };
            col.Margin = new(-12, 0, -12, -6);
            col.Children.Add(t);
            if (d.FirstTap is null) d.SetFirst(t);
        }
        return d;
    }
}

/// <summary>Screenshots, as large as the window lets them be.</summary>
public sealed class Gallery : Dialog
{
    private readonly (string Small, string Full)[] shots;
    private readonly Image image = new() { Stretch = Stretch.Uniform, Margin = new(70, 60) };
    private readonly TextBlock count = Kit.T("", 13, FontWeight.SemiBold, 0.7);
    private int at;
    public Gallery((string, string)[] shots, int at) : base(null, new Panel())
    {
        this.shots = shots; this.at = at;
        Children.Clear();
        Background = new SolidColorBrush(Color.FromArgb(235, 6, 6, 9));
        count.HorizontalAlignment = HorizontalAlignment.Center; count.VerticalAlignment = VerticalAlignment.Bottom; count.Margin = new(0, 0, 0, 24);
        var steer = new Tap(image, Look.Picture, Close) { LeavesWhite = true, Steers = w => { if (w == Way.Left) Turn(-1); else if (w == Way.Right) Turn(1); return true; }, Cursor = Cursor.Default };
        SetFirst(steer);
        Children.Add(steer);
        foreach (var (icon, side, by) in new[] { ("chevron.left", HorizontalAlignment.Left, -1), ("chevron.right", HorizontalAlignment.Right, 1) })
            Children.Add(Kit.IconButton(icon, by < 0 ? L("Vorheriges", "Previous") : L("Nächstes", "Next"), () => Turn(by), Look.Soft, 44).With(t => { t.HorizontalAlignment = side; t.Margin = new(16); t.KeyStop = false; }));
        Children.Add(count);
        Turn(0);
    }
    private async void Turn(int by)
    {
        at = (at + by + shots.Length) % shots.Length;
        var mine = at;
        count.Text = $"{at + 1} / {shots.Length}";
        if (Pictures.Ready("a 260 " + shots[at].Small) is { } small) image.Source = small;
        if (await Pictures.Load("shot " + shots[at].Full, () => Task.FromResult(new[] { shots[mine].Full }), 1920) is { } b && mine == at) image.Source = b;
    }
}

/// <summary>Steam's QR code. The user scans it with Steam's own app; nothing is typed here.</summary>
public sealed class SteamSignIn : Dialog
{
    private readonly Border code;
    private readonly TextBlock state;
    private bool open = true;
    public SteamSignIn() : this(new Border { Width = 232, Height = 232, CornerRadius = new(18), Background = Kit.White(0.1), HorizontalAlignment = HorizontalAlignment.Center }, Kit.T(L("Code wird geholt …", "Getting the code…"), 13.5, FontWeight.Medium, 0.75, true)) { }
    private SteamSignIn(Border code, TextBlock state) : base(L("Mit Steam verbinden", "Connect to Steam"), Kit.Col(18, Steps(), code, state), 420, (L("Abbrechen", "Cancel"), null))
    {
        this.code = code; this.state = state; state.TextAlignment = TextAlignment.Center; state.HorizontalAlignment = HorizontalAlignment.Center;
        _ = Run();
    }
    private static Control Steps() => Kit.T(L("Öffne Steam auf deinem Handy, tippe auf das Schild (Steam Guard) und scanne den Code. Medium bekommt dein Passwort nie zu sehen.", "Open Steam on your phone, tap the shield (Steam Guard) and scan the code. Medium never sees your password."), 13.5, FontWeight.Normal, 0.85, true);
    public Action? Closed { get; init; }
    public override void Close() { if (!open) return; open = false; base.Close(); Closed?.Invoke(); }

    private void Draw(string text) => Draw(code, text);
    public static void Draw(Border code, string text)
    {
        using var made = QRCodeGenerator.GenerateQrCode(text, QRCodeGenerator.ECCLevel.M);
        var m = made.ModuleMatrix;
        const double side = 232;
        var step = side / m.Count;
        var g = new GeometryGroup { FillRule = FillRule.NonZero };
        for (var y = 0; y < m.Count; y++) for (var x = 0; x < m.Count; x++) if (m[y][x]) g.Children.Add(new RectangleGeometry(new Rect(x * step, y * step, step + 0.3, step + 0.3)));
        code.Background = Brushes.White; code.ClipToBounds = true;
        code.Child = new Avalonia.Controls.Shapes.Path { Data = g, Fill = Brushes.Black, Width = side, Height = side };
    }

    private async Task Run()
    {
        while (open)
        {
            var (s, failed) = await SteamAccount.Begin();
            if (!open) return;
            if (s is null)
            {
                state.Text = failed == SteamAccount.State.Offline ? L("Steam ist gerade nicht erreichbar. Medium versucht es weiter.", "Steam cannot be reached right now. Medium keeps trying.") : L("Steam hat abgelehnt. Medium versucht es gleich noch einmal.", "Steam refused. Medium will try again in a moment.");
                await Task.Delay(8000); continue;
            }
            Draw(s.Challenge);
            state.Text = L("Warte auf dein Handy …", "Waiting for your phone…");
            while (open)
            {
                await Task.Delay(TimeSpan.FromSeconds(Math.Clamp(s.Interval, 2, 10)));
                if (!open) return;
                var (now, fresh, client) = await SteamAccount.Poll(s);
                if (!open) { if (now == SteamAccount.State.Approved) SteamAccount.SignOut(); return; }   // cancelled while the phone said yes
                if (now == SteamAccount.State.NewCode) { Draw(fresh!); if (client is { Length: > 0 }) s = s with { Client = client }; }
                if (now == SteamAccount.State.Scanned) state.Text = L("Gescannt. Bestätige die Anmeldung auf dem Handy.", "Scanned. Confirm the sign-in on your phone.");
                if (now == SteamAccount.State.Approved)
                {
                    state.Text = L("Verbunden. Deine Spiele kommen …", "Connected. Your games are coming…");
                    Settings.Save();
                    await Library.Now.Refresh(true);
                    if (open) Close();
                    return;
                }
                if (now == SteamAccount.State.NotKept)
                {
                    // The phone's yes is used up: another code would end the same way.
                    state.Text = L("Medium kann die Anmeldung nicht speichern. Ist sein Ordner schreibgeschützt oder der Datenträger voll?", "Medium cannot save the sign-in. Is its folder write-protected, or the drive full?");
                    return;
                }
                if (now is SteamAccount.State.Expired or SteamAccount.State.Refused) break;   // a new code
            }
        }
    }
}


public static class Pick
{
    public static async Task<string?> File(string title, string kind, params string[] patterns)
    {
        var f = await MainWindow.Now.StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions { Title = title, AllowMultiple = false, FileTypeFilter = [new FilePickerFileType(kind) { Patterns = patterns }] });
        return f.FirstOrDefault()?.TryGetLocalPath();
    }
    /// <summary>Where to put a new file.</summary>
    public static Task<IStorageFile?> Place(string name, string kind, string ending) => MainWindow.Now.StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions { SuggestedFileName = name, DefaultExtension = ending, FileTypeChoices = [new FilePickerFileType(kind) { Patterns = ["*" + ending] }] });
    public static async void Program()
    {
        if (await File(L("Welches Programm startet das Spiel?", "Which program starts the game?"), L("Programme", "Programs"), "*.exe", "*.lnk") is { } path) Add(path);
    }
    public static void Add(string path)
    {
        try { MainWindow.Now.Open(Library.Now.Add(path)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MainWindow.Now.Say(L("Das hat nicht geklappt", "That did not work"), L("Windows verweigert den Zugriff auf diese Datei.", "Windows denies access to this file.")); Log.Write("add", e.Message); }
    }
    /// <summary>The user's own picture behind everything; Medium keeps a copy, not larger than it is ever shown.</summary>
    public static async void Backdrop()
    {
        if (await File(L("Eigenes Bild", "Your own picture"), L("Bilder", "Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp") is not { } path) return;
        try
        {
            var copy = Path.Combine(Paths.Covers, "backdrop-" + Guid.NewGuid().ToString("N") + ".jpg");
            await Task.Run(() =>
            {
                using var whole = SkiaSharp.SKBitmap.Decode(path) ?? throw new IOException(L("Das Bild konnte nicht gelesen werden.", "The picture could not be read."));
                var k = Math.Min(1, 2600.0 / Math.Max(whole.Width, whole.Height));
                using var fits = k < 1 ? whole.Resize(new SkiaSharp.SKImageInfo((int)(whole.Width * k), (int)(whole.Height * k)), SkiaSharp.SKFilterQuality.High) : whole.Copy();
                using var image = SkiaSharp.SKImage.FromBitmap(fits); using var data = image.Encode(SkiaSharp.SKEncodedImageFormat.Jpeg, 88);
                Directory.CreateDirectory(Paths.Covers); System.IO.File.WriteAllBytes(copy, data.ToArray());
            });
            var old = Settings.Now.OwnBackdrop;
            Settings.Now.OwnBackdrop = copy; Settings.Now.Backdrop = BackdropStyle.Own; Settings.Save();
            if (Path.GetDirectoryName(old) == Paths.Covers && Path.GetFileName(old).StartsWith("backdrop-")) System.IO.File.Delete(old);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MainWindow.Now.Say(L("Das hat nicht geklappt", "That did not work"), e.Message); }
    }
    /// <summary>The cover becomes Medium's own copy; the picture itself may move or go.</summary>
    public static void Cover(Game g, string? path)
    {
        try
        {
            var copy = path is null ? null : Path.Combine(Paths.Covers, Guid.NewGuid().ToString("N") + Path.GetExtension(path));
            if (copy is not null) { Directory.CreateDirectory(Paths.Covers); System.IO.File.Copy(path!, copy); }
            Library.Now.SetCover(g, copy);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MainWindow.Now.Say(L("Das hat nicht geklappt", "That did not work"), e.Message); }
    }
}
