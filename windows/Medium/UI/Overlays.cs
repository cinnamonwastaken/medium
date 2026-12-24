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

/// <summary>The name on black, with one short sound. A key or a click skips it.</summary>
public sealed class Opening : Panel
{
    private readonly TaskCompletionSource over = new();
    private readonly TextBlock name = Kit.T("Medium", 84, FontWeight.Bold);
    private readonly BlurEffect blur = new() { Radius = 14 };
    public Opening()
    {
        Background = Brushes.Black;
        name.FontSize = 84; name.Opacity = 0; name.HorizontalAlignment = HorizontalAlignment.Center; name.RenderTransformOrigin = RelativePoint.Center;
        Children.Add(name);
        PointerPressed += (_, e) => { e.Handled = true; Skip(); };
    }
    public void Skip() => over.TrySetResult();
    public async Task Play()
    {
        await Task.WhenAny(over.Task, Task.Delay(300));
        Sound.Opening();
        name.Effect = blur;
        Clock.Glide(1.1, t => { name.Opacity = t; blur.Radius = 14 * (1 - t); name.RenderTransform = new ScaleTransform(1.06 - 0.06 * t, 1.06 - 0.06 * t); }, () => name.Effect = null);
        await Task.WhenAny(over.Task, Task.Delay(Clock.Moves ? 2200 : 900));
        var done = new TaskCompletionSource();
        Clock.Glide(0.4, t => Opacity = 1 - t, () => done.TrySetResult());
        await Task.WhenAny(done.Task, Task.Delay(900));
    }
}

/// <summary>A game starts: the disc slides into its case.</summary>
public sealed class LaunchView : Panel
{
    private bool left;
    public LaunchView(Game g, Action<LaunchView> gone)
    {
        Background = new SolidColorBrush(Color.FromArgb(249, 10, 9, 14));
        var case_ = new LaunchCase(g) { HorizontalAlignment = HorizontalAlignment.Center };
        var words = Kit.Title(g.Name, 30); words.HorizontalAlignment = HorizontalAlignment.Center; words.MaxWidth = 700;
        var line = Kit.T(g.Store is Store.Steam or Store.Epic ? L($"{g.Store.Title()} startet das Spiel …", $"{g.Store.Title()} is starting the game…") : L("Wird gestartet …", "Starting…"), 15, FontWeight.Medium, 0.7); line.HorizontalAlignment = HorizontalAlignment.Center;
        Children.Add(Kit.Col(10, case_.Margin(0, 0, 0, 34), words, line).With(c => c.VerticalAlignment = VerticalAlignment.Center));
        PointerPressed += (_, e) => { e.Handled = true; Leave(); };
        Clock.Glide(0.3, t => Opacity = t);
        void Leave() { if (left) return; left = true; Clock.Glide(0.35, t => Opacity = 1 - t, () => gone(this)); }
        _ = Wait();
        async Task Wait() { await Task.Delay(3400); Leave(); }
    }
}
file sealed class LaunchCase : Control
{
    private readonly Game game;
    private double t;
    public LaunchCase(Game g) { game = g; Height = 330; Width = 220; ClipToBounds = false; _ = Cases.Load(g); _ = Cases.LoadDisc(g); Clock.Run(Tick); }
    private bool Tick(double dt) { t += dt; InvalidateVisual(); return t < 2.2; }
    public override void Render(DrawingContext context)
    {
        double k = Clock.Moves ? Math.Clamp((t - 0.35) / 0.8, 0, 1) : 1, slide = 0.5 * (1 - k * k * (3 - 2 * k)), hop = Clock.Moves ? Math.Sin(Math.Clamp((t - 1.1) / 0.35, 0, 1) * Math.PI) * 0.03 : 0;
        var place = Sheet.Tilt(Width / 2, Height / 2, 1 + hop, 0, Height * 3.2);
        var items = new List<Sheet.Item>();
        if (slide > 0 && Settings.Now.Case != CaseStyle.Cartridge && Cases.Disc(game) is { } print) items.AddRange(Sheet.Disc(print, SkiaSharp.SKMatrix.Concat(place, SkiaSharp.SKMatrix.CreateTranslation((float)(slide * Width), 0)), Width * 0.94, -k * 220));
        var picture = Cases.Ready(game) ?? Cases.Preview(game) ?? Cases.Empty;
        items.Add(new(picture, SkiaSharp.SKMatrix.Concat(place, Sheet.Cover(picture, Height))));
        context.Custom(new Sheet(new Rect(-800, -500, 1900, 1500), items));
    }
}

/// <summary>A pop-up in the colours of the game behind it.</summary>
public class Dialog : Panel
{
    public Tap? FirstTap { get; private set; }
    private bool closing;
    public Dialog(string? title, Control content, params (string Name, Action? Do)[] buttons) : this(title, content, 440, buttons) { }
    public Dialog(string? title, Control content, double width, params (string Name, Action? Do)[] buttons)
    {
        Background = new SolidColorBrush(Color.FromArgb(150, 0, 0, 0));
        var c = MainWindow.Now.Tint;
        Color Mix(double k) => Color.FromRgb((byte)(c.R * k + 14), (byte)(c.G * k + 13), (byte)(c.B * k + 18));
        var row = Kit.Row(10); row.HorizontalAlignment = HorizontalAlignment.Right;
        foreach (var (name, act) in buttons.Reverse())   // the white one stands on the right, where Medium's eye goes last
        {
            var first = name == buttons[0].Name;
            var t = Kit.Button(name, null, first ? Look.White : Look.Soft, () => { Close(); act?.Invoke(); }, first ? 13 : 13.5);
            if (first) { FirstTap = t; t.Height = 38; } else t.Height = 38;
            row.Children.Add(t);
        }
        var body = Kit.Col(18, title is null ? null : Kit.Title(title, 24).With(t => t.TextWrapping = TextWrapping.Wrap), content, buttons.Length > 0 ? row.Margin(0, 6, 0, 0) : null);
        var box = new Border
        {
            Width = width, CornerRadius = new(22), Padding = new(28, 26), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Child = body, RenderTransformOrigin = RelativePoint.Center,
            Background = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(1, 1, RelativeUnit.Relative), GradientStops = { new(Mix(0.62), 0), new(Mix(0.3), 1) } },
            BoxShadow = new BoxShadows(new BoxShadow { Blur = 60, OffsetY = 20, Color = Color.FromArgb(140, 0, 0, 0) })
        };
        box.PointerPressed += (_, e) => e.Handled = true;
        PointerPressed += (_, e) => { e.Handled = true; Close(); };
        Children.Add(box);
        Clock.Glide(0.22, t => { Opacity = t; box.RenderTransform = new ScaleTransform(0.96 + 0.04 * t, 0.96 + 0.04 * t); });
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
        if (Pictures.Ready("a 520 " + shots[at].Small) is { } small) image.Source = small;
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
    private SteamSignIn(Border code, TextBlock state) : base(L("Mit Steam verbinden", "Connect Steam"), Kit.Col(18, Steps(), code, state), 420, (L("Abbrechen", "Cancel"), null))
    {
        this.code = code; this.state = state; state.TextAlignment = TextAlignment.Center; state.HorizontalAlignment = HorizontalAlignment.Center;
        _ = Run();
    }
    private static Control Steps() => Kit.T(L("Öffne Steam auf deinem Handy, tippe auf das Schild (Steam Guard) und scanne den Code. Medium bekommt dein Passwort nie zu sehen.", "Open Steam on your phone, tap the shield (Steam Guard) and scan the code. Medium never sees your password."), 13.5, FontWeight.Normal, 0.85, true);
    public override void Close() { open = false; base.Close(); }

    private void Draw(string text)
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
                var (now, fresh) = await SteamAccount.Poll(s);
                if (now == SteamAccount.State.NewCode) Draw(fresh!);
                if (now == SteamAccount.State.Scanned) state.Text = L("Gescannt. Bestätige die Anmeldung auf dem Handy.", "Scanned. Confirm the sign-in on your phone.");
                if (now == SteamAccount.State.Approved)
                {
                    state.Text = L("Verbunden. Deine Spiele kommen …", "Connected. Your games are coming…");
                    Settings.Save();
                    await Library.Now.Refresh(true);
                    if (open) Close();
                    return;
                }
                if (now is SteamAccount.State.Expired or SteamAccount.State.Refused) break;   // a new code
            }
        }
    }
}

/// <summary>The first start: what Medium found, and two things to do.</summary>
public sealed class Welcome : Dialog
{
    public Welcome() : base(L("Willkommen bei Medium", "Welcome to Medium"), Found(), 500, (L("Los geht’s", "Let’s go"), Done), (L("Mit Steam verbinden", "Connect Steam"), () => { Done(); MainWindow.Now.Show(new SteamSignIn()); })) { }
    private static void Done() { Settings.Now.Welcomed = true; Settings.Save(false); }
    public override void Close() { Done(); base.Close(); }
    private static Control Found()
    {
        var lib = Library.Now;
        var col = Kit.Col(4, Kit.T(L("Alle deine Spiele an einem Ort. Gefunden auf diesem PC:", "All your games in one place. Found on this PC:"), 14.5, FontWeight.Normal, 0.85, true).Margin(0, 0, 0, 12));
        foreach (var s in new[] { Store.Steam, Store.Epic, Store.Gog, Store.Itch })
        {
            var n = lib.Games.Count(g => g.Store == s && g.Installed);
            var row = new Grid { ColumnDefinitions = new("*,Auto"), Height = 34, Opacity = n > 0 ? 1 : 0.5 };
            var count = Kit.T(n > 0 ? n == 1 ? L("1 Spiel", "1 game") : L($"{n} Spiele", $"{n} games") : L("Nichts gefunden", "Nothing found"), 14.5, FontWeight.SemiBold); Grid.SetColumn(count, 1);
            row.Children.Add(Kit.T(s.Title(), 14.5, FontWeight.SemiBold)); row.Children.Add(count);
            col.Children.Add(row);
        }
        col.Children.Add(Kit.T(L("Verbindest du Steam, siehst du auch Spiele, die gerade nicht installiert sind. Andere Programme kannst du später selbst hinzufügen.", "Connect Steam to also see games that are not installed right now. You can add other programs yourself later."), 13, FontWeight.Normal, 0.65, true).Margin(0, 12));
        return col;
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
    public static async void Cover(Game g)
    {
        if (await File(L("Bild für die Hülle", "Picture for the case"), L("Bilder", "Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp") is not { } path) return;
        try
        {
            Directory.CreateDirectory(Paths.Covers);
            var copy = Path.Combine(Paths.Covers, Guid.NewGuid().ToString("N") + Path.GetExtension(path));
            System.IO.File.Copy(path, copy);
            Library.Now.Mine.Covers[g.Id] = copy; Library.Now.SaveNotes(); await Library.Now.Refresh();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { MainWindow.Now.Say(L("Das hat nicht geklappt", "That did not work"), e.Message); }
    }
}
