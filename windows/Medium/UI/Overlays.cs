using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.VisualTree;
using QRCoder;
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

/// <summary>A game starts: the disc slides into its case.</summary>
public sealed class LaunchView : Panel
{
    private bool left;
    private readonly Action<LaunchView> gone;
    public void Leave() { if (left) return; left = true; IsHitTestVisible = false; Clock.Glide(0.35, t => Opacity = 1 - t, () => gone(this)); }
    public LaunchView(Game g, Action<LaunchView> gone)
    {
        Background = new SolidColorBrush(Color.FromArgb(249, 10, 9, 14));
        this.gone = gone;
        var case_ = new LaunchCase(g) { HorizontalAlignment = HorizontalAlignment.Center };
        var words = Kit.Title(g.Name, 30); words.HorizontalAlignment = HorizontalAlignment.Center; words.MaxWidth = 700;
        var line = Kit.T(g.Store is Store.Steam or Store.Epic ? L($"{g.Store.Title()} startet das Spiel …", $"{g.Store.Title()} is starting the game…") : L("Wird gestartet …", "Starting…"), 15, FontWeight.Medium, 0.7); line.HorizontalAlignment = HorizontalAlignment.Center;
        Children.Add(Kit.Col(10, case_.Margin(0, 0, 0, 34), words, line).With(c => c.VerticalAlignment = VerticalAlignment.Center));
        PointerPressed += (_, e) => { e.Handled = true; Leave(); };
        Clock.Glide(0.3, t => { if (!left) Opacity = t; });
        _ = Wait();
        async Task Wait() { await Task.Delay(3400); Leave(); }
    }
}
file sealed class LaunchCase : Control
{
    private readonly Game game;
    private double t;
    public LaunchCase(Game g) { game = g; Height = 330; Width = 220; ClipToBounds = false; _ = Cases.Load(g); _ = Cases.LoadDisc(g); Clock.Run(Tick); }
    private bool Tick(double dt) { t += dt; InvalidateVisual(); return t < 2.6; }
    public override void Render(DrawingContext context)
    {
        double k = Clock.Moves ? Math.Clamp((t - 0.45) / 1.15, 0, 1) : 1, hop = Clock.Moves ? Math.Sin(Math.Clamp((t - 1.5) / 0.35, 0, 1) * Math.PI) * 0.03 : 0;
        var place = Sheet.Tilt(Width / 2, Height / 2, 1 + hop, 0, Height * 3.2);
        var items = new List<Sheet.Item>();
        if (k < 1 && CaseDesign.ShowsDisc(game) && Cases.Disc(game) is { } print) items.AddRange(Sheet.Disc(print, place, Width, 0.5, 1 - k, -k * 220, style: CaseDesign.Of(game).Disc));
        var picture = Cases.Ready(game) ?? Cases.Preview(game) ?? Cases.Empty;
        items.AddRange(Sheet.Case(picture, place, Height, CaseDesign.Of(game)));
        context.Custom(new Sheet(new Rect(-800, -500, 1900, 1500), items));
    }
}

/// <summary>A pop-up in the colours of the game behind it.</summary>
public class Dialog : Panel
{
    public Tap? FirstTap { get; private set; }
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
    private bool closing;
    public Dialog(string? title, Control content, params (string Name, Action? Do)[] buttons) : this(title, content, 440, buttons) { }
    public Dialog(string? title, Control content, double width, params (string Name, Action? Do)[] buttons)
    {
        Background = new SolidColorBrush(Color.FromArgb(150, 0, 0, 0));
        AddHandler(PointerPressedEvent, (_, e) => { if (!Guard.Click(e.ClickCount)) e.Handled = true; }, Avalonia.Interactivity.RoutingStrategies.Tunnel);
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
        var long_ = new Scroller(inner) { Margin = new(-14) };
        // Title and buttons keep their own height, the middle gets what is left.
        var body = new Grid { RowDefinitions = new("Auto,*,Auto") };
        void Stand(Control what, int at) { Grid.SetRow(what, at); body.Children.Add(what); }
        if (title is not null) { Stand(Kit.Title(title, 24).With(t => t.TextWrapping = TextWrapping.Wrap), 0); long_.Margin = new(-14, 4, -14, -14); }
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
    public static async void Program()
    {
        if (await File(L("Welches Programm startet das Spiel?", "Which program starts the game?"), L("Programme", "Programs"), "*.exe", "*.lnk") is not { } path) return;
        var g = Library.Now.Add(path);
        MainWindow.Now.Open(g);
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
    public static async void Cover(Game g)
    {
        if (await File(L("Bild für die Hülle", "Picture for the case"), L("Bilder", "Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp") is not { } path) return;
        try
        {
            Directory.CreateDirectory(Paths.Covers);
            var copy = Path.Combine(Paths.Covers, Guid.NewGuid().ToString("N") + Path.GetExtension(path));
            System.IO.File.Copy(path, copy);
            Library.Now.SetCover(g, copy);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MainWindow.Now.Say(L("Das hat nicht geklappt", "That did not work"), e.Message); }
    }
}
