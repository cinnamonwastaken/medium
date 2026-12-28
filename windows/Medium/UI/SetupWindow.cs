using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Threading;
using static Medium.Text;

namespace Medium;

/// <summary>The installer: Medium-Setup.exe opened by hand. Words on the left, on the right Medium's disc, with the progress as a ring around it.</summary>
public sealed class SetupWindow : Window
{
    public enum State { Ready, Works, Done, Failed }
    private const double Big = 292, Ring = 336;
    private readonly string? old;
    private readonly StackPanel words = new() { Width = 330, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(52, 0, 0, 0) };
    private readonly RotateTransform turn = new();
    private readonly Way around = new() { Width = Ring, Height = Ring };
    private bool desktop = true;
    private State state;
    private double real, shown, speed = 5;
    private Tap? first;
    private readonly Control? close;

    public SetupWindow(string? old)
    {
        this.old = old;
        Title = L("Medium installieren", "Install Medium"); Width = MinWidth = MaxWidth = 800; Height = MinHeight = MaxHeight = 480; CanResize = false; WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = new SolidColorBrush(Color.FromRgb(13, 12, 19)); FontFamily = Kit.Body; Foreground = Brushes.White;
        ExtendClientAreaToDecorationsHint = true; ExtendClientAreaChromeHints = ExtendClientAreaChromeHints.NoChrome; ExtendClientAreaTitleBarHeightHint = -1;
        Clock.AskWindows(); Clock.Window = this;
        using (var icon = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("medium.ico")) if (icon is not null && OperatingSystem.IsWindows()) Icon = new WindowIcon(icon);

        static RadialGradientBrush Glow(byte r, byte g, byte b, byte a) => new() { GradientStops = { new(Color.FromArgb(a, r, g, b), 0), new(Color.FromArgb((byte)(a / 3), r, g, b), 0.5), new(Color.FromArgb(0, r, g, b), 1) } };
        static Border Light(Color c, byte a, double size, double x, double y) => new() { Width = size, Height = size, Background = Glow(c.R, c.G, c.B, a), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new(x, y, -900, -900), IsHitTestVisible = false };
        var disc = TurningDisc.Picture(Big); disc.RenderTransform = turn; disc.Margin = new(-80);
        var right = new Panel { Width = Ring, Height = Ring, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center, Margin = new(0, 0, 44, 0), IsHitTestVisible = false, Children = { disc, around } };
        close = Kit.IconButton("xmark", L("Schließen", "Close"), Close, size: 36); close.HorizontalAlignment = HorizontalAlignment.Right; close.VerticalAlignment = VerticalAlignment.Top; close.Margin = new(0, 12, 12, 0);
        Content = new Panel { ClipToBounds = true, Children = { Light(Color.FromRgb(120, 96, 255), 120, 760, 300, -260), Light(Color.FromRgb(70, 170, 255), 70, 620, 420, 130), Light(Color.FromRgb(255, 120, 180), 46, 560, -240, 220), right, words, close } };

        PointerPressed += (_, e) => { if (e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) BeginMoveDrag(e); };
        KeyDown += (_, e) => { if (e.Key == Key.Escape && state != State.Works) Close(); else if (e.Key is Key.Enter or Key.Space) first?.Push(); };
        Closing += (_, e) => e.Cancel = state == State.Works;
        Opened += (_, _) => Clock.Run(Step);
        Turn(State.Ready);
    }

    /// <summary>`at`: only for pictures.</summary>
    public void Turn(State to, double? at = null)
    {
        state = to; words.Children.Clear(); first = null; if (close is not null) close.IsVisible = to != State.Works;
        if (at is { } a) { real = a; shown = a; }
        if (to == State.Done) real = shown = 1;
        around.At = to is State.Works or State.Done ? shown : 0;
        void Title(string s) => words.Children.Add(Kit.Title(s, 38).With(t => t.TextWrapping = TextWrapping.Wrap));
        void Say(string s) => words.Children.Add(Kit.T(s, 15.5, FontWeight.Normal, 0.78, true).With(t => { t.LineHeight = 23; t.Margin = new(0, 12, 0, 0); }));
        void Press(string name, Action act) { first = Kit.Button(name, null, Look.White, act, 16); first.Height = 50; first.MinWidth = 190; first.HorizontalAlignment = HorizontalAlignment.Left; first.Margin = new(0, 26, 0, 0); words.Children.Add(first); }
        void Small(string s) => words.Children.Add(Kit.T(s, 12.5, FontWeight.Normal, 0.55, true).With(t => t.Margin = new(0, 16, 0, 0)));
        switch (to)
        {
            case State.Ready when old is not null && Short(old) == Short(Updates.Current):
                Title(L("Medium ist schon da", "Medium is already here"));
                Say(L("Du kannst dieselbe Version noch einmal installieren, falls etwas nicht stimmt.", "You can install the same version again if something is wrong with it."));
                Press(L("Noch einmal installieren", "Install Again"), Work);
                break;
            case State.Ready when old is not null:
                Title(L("Medium aktualisieren", "Update Medium"));
                Say(L($"Von Version {Short(old)} auf {Short(Updates.Current)}. Deine Spiele und Einstellungen bleiben.", $"From version {Short(old)} to {Short(Updates.Current)}. Your games and settings stay."));
                Press(L("Aktualisieren", "Update"), Work);
                break;
            case State.Ready:
                Title(L("Medium installieren", "Install Medium"));
                Say(L("Alle deine Spiele an einem Ort, egal aus welchem Shop.", "All your games in one place, whichever store they come from."));
                words.Children.Add(Panels.Card(null, Panels.Toggle(L("Symbol auf dem Desktop", "Icon on the desktop"), desktop, on => desktop = on)).With(c => c.Margin = new(0, 24, 0, 0)));
                Press(L("Installieren", "Install"), Work); first!.Margin = new(0, 18, 0, 0);
                Small(L($"Version {Short(Updates.Current)}. Kostenlos, ohne Administratorrechte.", $"Version {Short(Updates.Current)}. Free, no administrator needed."));
                break;
            case State.Works:
                Title(L("Gleich fertig", "Almost there"));
                Say(L("Medium bekommt seinen Platz auf diesem PC.", "Medium is getting its place on this PC."));
                break;
            case State.Done:
                Title(old is null ? L("Medium ist da", "Medium is ready") : L("Medium ist aktuell", "Medium is up to date"));
                Say(Open() ? L("Das alte Medium ist noch offen. Schließ es, dann öffnet sich hier das neue.", "The old Medium is still open. Close it, then open the new one here.")
                    : old is null ? L("Du findest es im Startmenü.", "You’ll find it in the Start menu.") : L("Es geht weiter, wo du aufgehört hast.", "It goes on where you left off."));
                Press(L("Medium öffnen", "Open Medium"), () => { if (Setup.Start([])) Close(); else Turn(State.Failed); });
                break;
            default:
                Title(L("Das ging nicht", "That didn’t work"));
                Say(L("Windows hat es nicht zugelassen. Oft hilft es, Medium zu schließen und es noch einmal zu versuchen.", "Windows did not allow it. Closing Medium and trying again often helps."));
                Press(L("Noch einmal", "Try Again"), Work);
                break;
        }
        words.Appear(0.35, 12);
    }
    private static string Short(string v) => string.Join('.', v.Split('.').Take(3));
    /// <summary>Another Medium has its window open.</summary>
    private static bool Open()
    {
        if (!OperatingSystem.IsWindows()) return false;
        try { if (!Mutex.TryOpenExisting("Local\\MediumLauncher", out var one)) return false; one.Dispose(); return true; } catch (UnauthorizedAccessException) { return true; }
    }

    private async void Work()
    {
        if (state == State.Works) return;
        real = shown = 0; Turn(State.Works);
        // A press may take a moment to be seen; a copy on a quick disk is over before that.
        var (from, icon) = (Environment.ProcessPath, desktop);
        var well = from is not null && await Task.Run(() => { try { return Setup.Install(from, icon, p => Dispatcher.UIThread.Post(() => real = Math.Max(real, p * 0.98))); } catch (Exception e) { Log.Write("setup", e.ToString()); return false; } });
        if (well) { real = 1; while (Clock.Moves && shown < 0.999) await Task.Delay(30); }
        Turn(well ? State.Done : State.Failed);
    }

    /// <summary>The disc turns slowly, and quicker while something happens. The ring follows what is really done, but never jumps.</summary>
    private bool Step(double dt)
    {
        if (!IsVisible) return false;
        if (Clock.Moves)
        {
            speed += ((state == State.Works ? 260 : state == State.Failed ? 0 : 7) - speed) * Math.Min(1, dt * 2.2);
            turn.Angle = state is State.Works || speed > 9 || state is State.Ready or State.Failed ? (turn.Angle + speed * dt) % 360 : turn.Angle + (Upright(turn.Angle) - turn.Angle) * Math.Min(1, dt * 3);
        }
        if (state == State.Works) { shown = Clock.Moves ? Math.Min(real, shown + dt * 0.75) : real; around.At = shown; }
        return true;
    }
    /// <summary>In the end the play sign points to the right again.</summary>
    private static double Upright(double angle) => angle > 180 ? 360 : 0;

    private sealed class Way : Control
    {
        private double at;
        public double At { set { if (Math.Abs(at - value) < 0.0005) return; at = value; InvalidateVisual(); } }
        public override void Render(DrawingContext c)
        {
            if (at <= 0) return;
            double m = Bounds.Width / 2, r = m - 3;
            c.DrawEllipse(null, new Pen(Kit.White(0.14), 4), new(m, m), r, r);
            var pen = new Pen(Brushes.White, 4, lineCap: PenLineCap.Round);
            if (at >= 0.999) { c.DrawEllipse(null, pen, new(m, m), r, r); return; }
            var g = new StreamGeometry(); var end = at * 2 * Math.PI - Math.PI / 2;
            using (var p = g.Open()) { p.BeginFigure(new(m, m - r), false); p.ArcTo(new(m + r * Math.Cos(end), m + r * Math.Sin(end)), new(r, r), 0, at > 0.5, SweepDirection.Clockwise); p.EndFigure(false); }
            c.DrawGeometry(null, pen, g);
        }
    }
}

/// <summary>Medium's own disc, which turns slowly on the right of the first page of the introduction.</summary>
public sealed class TurningDisc : Panel
{
    private readonly RotateTransform turn = new(); private readonly Image disc; private bool runs;
    public TurningDisc() { IsHitTestVisible = false; ClipToBounds = true; disc = Picture(100); disc.RenderTransform = turn; Children.Add(disc); }
    /// <summary>The picture has room around the disc: 660 of its 1024 units are the disc.</summary>
    public static Image Picture(double size)
    {
        using var s = AssetLoader.Open(new Uri("avares://Medium/Assets/disc.png"));
        var i = new Image { Source = new Bitmap(s), Width = size * 1024 / 660, Height = size * 1024 / 660, RenderTransformOrigin = RelativePoint.Center };
        RenderOptions.SetBitmapInterpolationMode(i, BitmapInterpolationMode.HighQuality);
        return i;
    }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        if (runs || !Clock.Moves) return;
        runs = true; Clock.Run(dt => { turn.Angle = (turn.Angle + 7 * dt) % 360; return runs = Clock.Moves && TopLevel.GetTopLevel(this) is not null; });
    }
    protected override Size ArrangeOverride(Size s)
    {
        double size = Math.Min(360, Math.Min(s.Height * 0.5, s.Width * 0.3)), all = size * 1024 / 660, x = Math.Min(s.Width - 56, s.Width / 2 + 450) - size / 2;
        if (Math.Abs(disc.Width - all) > 0.5) { disc.Width = disc.Height = all; disc.Measure(new(all, all)); }
        disc.Arrange(new(x - all / 2, (s.Height - all) / 2, all, all));
        return s;
    }
}
