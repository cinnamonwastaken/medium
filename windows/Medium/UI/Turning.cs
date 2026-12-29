using System.Globalization;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.TextFormatting;

namespace Medium;

/// <summary>
/// One line of text around the middle. When it changes, its letters turn over one after the other, in the direction the covers
/// move. Everything happens inside its own line: nothing ever reaches the covers above or the words below.
/// </summary>
public sealed class Turning : Control
{
    private readonly record struct Letter(TextLayout Shape, double X, double Width);
    /// <summary>One text on its way in, standing, or on its way out.</summary>
    private sealed class Line
    {
        public required TextLayout Whole; public required Letter[] Letters; public required double Width;
        public double In = 9, Out = -1; public int Way = 1;
    }
    private const double Come = 0.34, Go = 0.17, Spread = 0.15, Pause = 0.06;
    private readonly double size; private readonly IBrush ink; private readonly Typeface face;
    private readonly List<Line> leaving = [];
    private Line? now;
    private string text = "";
    private bool running;
    private double built;

    public Turning(double size, FontWeight weight, double alpha = 1)
    {
        this.size = size * Settings.Now.TextSize; ink = Kit.White(alpha); face = new Typeface(size >= 24 ? Kit.Display : Kit.Body, FontStyle.Normal, weight);
        Height = Math.Ceiling(this.size * 1.34); HorizontalAlignment = HorizontalAlignment.Stretch; ClipToBounds = true; IsHitTestVisible = false;
    }
    public string Text => text;

    /// <summary>`way`: 1, the next game comes from the right; -1, the one before from the left; 0, at once.</summary>
    public void Show(string next, int way)
    {
        if (next == text) return;
        text = next; AutomationProperties.SetName(this, next);
        var old = now;
        now = null;
        if (Bounds.Width > 0) Make();
        if (way == 0 || !Clock.Moves || now is null) { leaving.Clear(); InvalidateVisual(); return; }
        if (old is not null)
        {
            // Many games fly past: only the last two still have to leave.
            if (leaving.Count > 1) leaving.RemoveAt(0);
            old.Out = 0; old.Way = way; leaving.Add(old);
        }
        now.In = old is null ? 0 : -Pause; now.Way = way;
        InvalidateVisual();
        if (!running) { running = true; Clock.Run(Tick); }
    }
    private bool Tick(double dt)
    {
        foreach (var l in leaving) l.Out += dt;
        leaving.RemoveAll(l => l.Out > Go + Spread * 0.6);
        if (now is not null) now.In += dt;
        InvalidateVisual();
        return running = leaving.Count > 0 || now is { In: < Come + Spread };
    }

    protected override Size MeasureOverride(Size s) => new(0, Height);
    protected override Size ArrangeOverride(Size s)
    {
        if (Math.Abs(s.Width - built) > 0.5) { built = s.Width; var before = now; Make(); if (now is not null && before is not null) { now.In = before.In; now.Way = before.Way; } InvalidateVisual(); }
        return s;
    }

    private TextLayout Shape(string s, double at) => new(s, face, at, ink);
    private void Make()
    {
        built = Bounds.Width > 0 ? Bounds.Width : built; now = null;
        if (text.Length == 0 || built < 20) return;
        // A long name gets smaller first, and only then loses its end.
        var at = size; var words = text; var whole = Shape(words, at);
        if (whole.Width > built) { at = Math.Max(size * 0.62, size * built / whole.Width * 0.995); whole = Shape(words, at); }
        while (whole.Width > built && words.Length > 2) { words = words[..^Math.Max(2, words.Length / 24)].TrimEnd('…', ' ', '\ud83c', '\ud83d', '\ud83e') + "…"; whole = Shape(words, at); }
        now = new Line { Whole = whole, Letters = Split(words, whole, at), Width = whole.Width };
    }
    private readonly Dictionary<(string, double), TextLayout> shaped = [];
    /// <summary>Each letter where it stands in the word. Scripts whose letters join stay in one piece.</summary>
    private Letter[] Split(string words, TextLayout whole, double at)
    {
        if (words.Any(c => c is >= '\u0590' and < '\u1100')) return [new(whole, 0, whole.Width)];
        var all = new List<Letter>();
        for (var e = StringInfo.GetTextElementEnumerator(words); e.MoveNext();)
        {
            var s = e.GetTextElement();
            if (string.IsNullOrWhiteSpace(s)) continue;
            var r = whole.HitTestTextPosition(e.ElementIndex);
            // The same letters come again in every name: each is shaped once.
            if (!shaped.TryGetValue((s, at), out var one)) { if (shaped.Count > 600) shaped.Clear(); shaped[(s, at)] = one = Shape(s, at); }
            all.Add(new(one, r.X, one.Width));
        }
        return [.. all];
    }

    private static double Smooth(double x) { x = Math.Clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    /// <summary>How far letter `i` of `n` is, `t` seconds after the start: the one that leads goes first.</summary>
    internal static double Part(double t, int i, int n, int way, double spread, double takes) => Math.Clamp((t - spread * (n < 2 ? 0 : (way > 0 ? i : n - 1 - i) / (double)(n - 1))) / takes, 0, 1);

    public override void Render(DrawingContext c)
    {
        foreach (var l in leaving) Draw(c, l);
        if (now is not null) Draw(c, now);
    }
    private void Draw(DrawingContext c, Line l)
    {
        double left = (Bounds.Width - l.Width) / 2, top = (Bounds.Height - l.Whole.Height) / 2;
        if (l.Out < 0 && l.In >= Come + Spread) { l.Whole.Draw(c, new(left, top)); return; }
        double middle = Bounds.Height / 2, far = size * 0.62;
        for (var i = 0; i < l.Letters.Length; i++)
        {
            var one = l.Letters[i];
            double come = 1 - Math.Pow(1 - Part(l.In, i, l.Letters.Length, l.Way, Spread, Come), 3), go = l.Out < 0 ? 0 : Part(l.Out, i, l.Letters.Length, l.Way, Spread * 0.6, Go);
            var seen = Smooth(come * 1.25) * (1 - Smooth(go));
            if (seen < 0.01) continue;
            // It turns around its upright axis like the covers do.
            var angle = ((1 - come) * 1.45 - go * go * 1.45) * l.Way;
            var x = left + one.X + one.Width / 2 + l.Way * far * ((1 - come) - go * go);
            using (c.PushTransform(new Matrix(Math.Cos(angle), Math.Sin(angle) * 0.1, 0, 1, x, middle)))
            using (c.PushOpacity(seen))
                one.Shape.Draw(c, new(-one.Width / 2, top - middle));
        }
    }
}

/// <summary>
/// Icon and word of a button that stays the same one while its words change: they turn over in the covers' direction while it grows or
/// shrinks to them, and what stands beside it moves along. The same as on the Mac (HomeView.swift, MainButton).
/// </summary>
public sealed class Wording : Panel
{
    private const double Takes = 0.34;
    private Control now, before; private double from, t = 9; private int way = 1; private bool running;
    public Wording(Control first) { now = before = first; Children.Add(first); ClipToBounds = false; }
    public Control Now => now;

    /// <summary>`way`: as for the name above it; 0, at once.</summary>
    public void Show(Control next, int way)
    {
        var wide = Width_();
        if (before != now) Children.Remove(before);
        before = now; now = next; this.way = way; Children.Add(next);
        if (way == 0 || !Clock.Moves) { Children.Remove(before); before = now; t = 9; Place(); InvalidateMeasure(); return; }
        from = wide; t = 0; Place(); InvalidateMeasure();
        if (!running) { running = true; Clock.Run(Tick); }
    }
    /// <summary>A button built anew where another one stood: it begins with that one's words, unless they are the same.</summary>
    public void After(Wording? old)
    {
        if (old is null || Says(old.now) == Says(now) || !Clock.Moves) return;
        from = old.now.DesiredSize.Width; before = old.now; old.Children.Clear(); Children.Insert(0, before); way = 1; t = 0; Place(); InvalidateMeasure();
        if (!running) { running = true; Clock.Run(Tick); }
    }
    private static string? Says(Control c) => (c as Panel)?.Children.OfType<TextBlock>().FirstOrDefault()?.Text;
    private bool Tick(double dt)
    {
        t += dt;
        if (t >= Takes) { if (before != now) Children.Remove(before); before = now; t = 9; }
        Place(); InvalidateMeasure();
        return running = t < Takes;
    }
    private static double Smooth(double x) { x = Math.Clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    private double Width_() => t >= Takes ? now.DesiredSize.Width : from + (now.DesiredSize.Width - from) * Smooth(t / Takes);
    /// <summary>The old words are gone before the new ones can be read.</summary>
    private void Place()
    {
        void Put(Control c, double seen, double x) { c.Opacity = seen; c.RenderTransformOrigin = RelativePoint.Center; c.RenderTransform = seen >= 1 ? null : new MatrixTransform(Matrix.CreateScale(0.7 + 0.3 * seen, 1) * Matrix.CreateTranslation(x, 0)); }
        if (before != now) { var g = Smooth(t / 0.11); Put(before, 1 - g, -22 * way * g); }
        var k = t >= Takes ? 1 : 1 - Math.Pow(1 - Math.Clamp((t - 0.07) / (Takes - 0.07), 0, 1), 3); Put(now, k, 22 * way * (1 - k));
    }
    protected override Size MeasureOverride(Size s)
    {
        foreach (var c in Children) c.Measure(Size.Infinity);
        return new(Width_(), Children.Max(c => c.DesiredSize.Height));
    }
    protected override Size ArrangeOverride(Size s)
    {
        foreach (var c in Children) c.Arrange(new((s.Width - c.DesiredSize.Width) / 2, (s.Height - c.DesiredSize.Height) / 2, c.DesiredSize.Width, c.DesiredSize.Height));
        return s;
    }
}

/// <summary>One control stands exactly in the middle, whatever stands beside it. Without it, all of them do together.</summary>
public sealed class Around(double gap) : Panel
{
    public Control? Main { get; set; }
    protected override Size MeasureOverride(Size s)
    {
        foreach (var c in Children) c.Measure(Size.Infinity);
        return new(0, Children.Select(c => c.DesiredSize.Height).DefaultIfEmpty().Max());
    }
    protected override Size ArrangeOverride(Size s)
    {
        var seen = Children.Where(c => c.IsVisible).ToList();
        var main = Main is null ? -1 : seen.IndexOf(Main);
        var x = main < 0 ? (s.Width - seen.Sum(c => c.DesiredSize.Width) - gap * Math.Max(0, seen.Count - 1)) / 2
            : (s.Width - Main!.DesiredSize.Width) / 2 - seen.Take(main).Sum(c => c.DesiredSize.Width + gap);
        foreach (var c in seen) { c.Arrange(new(x, 0, c.DesiredSize.Width, s.Height)); x += c.DesiredSize.Width + gap; }
        return s;
    }
}

/// <summary>
/// The age from which a game is fit, as a seal in the shape and colour of its group: a flower for the youngest, a burst for adults.
/// Medium's own sign, the same as in Medium Mini (JuniorViews.swift): the boards' logos are protected.
/// </summary>
public sealed class Seal : Control
{
    private const int Steps = 120;
    private double[] from = Radii(6), to = Radii(6), shown = Radii(6);
    private (double R, double G, double B) fromInk = Ink(6), toInk = Ink(6);
    private int? age;
    /// <summary>The number that stands on the seal, and how far it faces the front: it turns away, and only then the next one turns in.</summary>
    private int? number;
    private double facing = 1; private bool coming = true;
    private double t = 1, there, way = 1;
    private bool running;

    public Seal(double size) { Width = Height = size; IsHitTestVisible = false; }
    public int? Age => age;

    internal static int Group(int age) => age switch { < 6 => 3, < 10 => 6, < 12 => 10, < 16 => 12, < 18 => 16, _ => 18 };
    /// <summary>Distance from the middle in every direction, 0 is up, 1 is the full size.</summary>
    internal static double[] Radii(int group)
    {
        return [.. Enumerable.Range(0, Steps).Select(i => One(2 * Math.PI * i / Steps))];
        double One(double a) => group switch
        {
            3 => 0.9 + 0.1 * Math.Cos(a * 5), 6 => 0.955 + 0.045 * Math.Cos(a * 9), 10 => Polygon(a, 6, 1.08), 12 => Polygon(a, 4, 1.24, Math.PI / 4), 16 => Polygon(a, 5, 1.15), _ => 0.95 + 0.05 * Math.Cos(a * 14)
        };
        // A polygon with `n` corners, rounded by the circle around it.
        static double Polygon(double a, int n, double size, double turn = 0)
        {
            double part = 2 * Math.PI / n, x = (a + turn) % part, edge = Math.Cos(Math.PI / n) / Math.Cos(x - part / 2);
            return Math.Pow(Math.Pow(edge * size, -14) + 1, -1.0 / 14);
        }
    }
    private static (double, double, double) Ink(int group) => group switch { 3 => (0.55, 0.88, 0.72), 6 => (0.56, 0.8, 0.98), 10 => (0.98, 0.86, 0.5), 12 => (0.99, 0.73, 0.45), 16 => (0.8, 0.7, 0.98), _ => (0.98, 0.53, 0.54) };

    /// <summary>The seal turns into the next one; without an age it makes way.</summary>
    public void Show(int? next, int side)
    {
        if (next == age) return;
        // What is halfway stays where it is and goes on from there.
        from = [.. shown]; fromInk = Mixed(); age = next; way = side == 0 ? 1 : side;
        if (next is { } a) { to = Radii(Group(a)); toInk = Ink(Group(a)); if (there < 0.02) { from = to; fromInk = toInk; number = a; facing = 1; } }
        t = 0;
        if (!Clock.Moves || side == 0) { t = 1; there = next is null ? 0 : 1; number = next ?? number; facing = 1; }
        shown = Mix(); InvalidateVisual();
        if (t < 1 && !running) { running = true; Clock.Run(Tick); }
    }
    private bool Tick(double dt)
    {
        t = Math.Min(1, t + dt / 0.46); there = Math.Clamp(there + (age is null ? -dt : dt) / 0.24, 0, 1);
        Turn(dt);
        shown = Mix(); InvalidateVisual();
        return running = t < 1 || there is > 0 and < 1 || facing < 1;
    }
    private void Turn(double dt)
    {
        // Without an age the number leaves together with its seal.
        if (age is { } a && a != number)
        {
            coming = false; facing -= dt / 0.11;
            if (facing > 0) return;
            number = a; facing = 0; coming = true;
        }
        else facing = Math.Min(1, facing + dt / 0.26);
    }
    internal (int? Number, double Facing) Face => (number, facing);
    internal void Step(double dt) => Tick(dt);
    private double Eased => 1 - Math.Pow(1 - t, 3);
    private double[] Mix() { var e = Eased; return [.. from.Zip(to, (a, b) => a + (b - a) * e)]; }
    private (double R, double G, double B) Mixed() { var e = Eased; return (fromInk.R + (toInk.R - fromInk.R) * e, fromInk.G + (toInk.G - fromInk.G) * e, fromInk.B + (toInk.B - fromInk.B) * e); }

    public override void Render(DrawingContext c)
    {
        if (there <= 0) return;
        double e = Eased, full = Width / 2 * (0.6 + 0.4 * (1 - Math.Pow(1 - there, 3)));
        var spin = (1 - e) * -way * 60 * Math.PI / 180;   // a last piece of a turn, like the disc's
        var shape = new StreamGeometry();
        using (var g = shape.Open())
        {
            for (var i = 0; i < Steps; i++)
            {
                var (sin, cos) = Math.SinCos(2 * Math.PI * i / Steps + spin); var p = new Point(sin * shown[i] * full, -cos * shown[i] * full);
                if (i == 0) g.BeginFigure(p, true); else g.LineTo(p);
            }
            g.EndFigure(true);
        }
        var (r, gr, b) = Mixed();
        static Color Paint(double r, double g, double b, double k) => Color.FromRgb((byte)(255 * Math.Min(1, r * k + (k > 1 ? 0.03 : 0))), (byte)(255 * Math.Min(1, g * k + (k > 1 ? 0.03 : 0))), (byte)(255 * Math.Min(1, b * k + (k > 1 ? 0.03 : 0))));
        var fill = new LinearGradientBrush { StartPoint = new(0, 0, RelativeUnit.Relative), EndPoint = new(0, 1, RelativeUnit.Relative), GradientStops = { new(Paint(r, gr, b, 1.06), 0), new(Paint(r, gr, b, 0.94), 1) } };
        using (c.PushOpacity(there))
        using (c.PushTransform(Matrix.CreateTranslation(Width / 2, Height / 2)))
        {
            c.DrawGeometry(fill, null, shape);
            var ink = new SolidColorBrush(Paint(r * 0.17, gr * 0.15, b * 0.2, 1));   // the same colour, nearly black
            if (number is not { } n) return;
            // Around its upright axis, as the letters of the name do, and centred by what one sees of it.
            var turned = coming ? 1 - Math.Pow(1 - facing, 3) : 1 - Math.Pow(1 - facing, 2);
            var angle = (1 - turned) * 1.5 * (coming ? way : -way);
            var figure = new FormattedText(n.ToString(CultureInfo.InvariantCulture), CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(Kit.Display, FontStyle.Normal, FontWeight.Bold), Width * 0.46, ink).BuildGeometry(default);
            if (figure is null || turned < 0.02) return;
            var box = figure.Bounds;
            using (c.PushTransform(new Matrix(Math.Cos(angle), Math.Sin(angle) * 0.1, 0, 1, Math.Sin(angle) * Width * 0.12, 0)))
            using (c.PushOpacity(Math.Min(1, turned * 1.25)))
            using (c.PushTransform(Matrix.CreateTranslation(-box.Center.X, -box.Center.Y)))
                c.DrawGeometry(ink, null, figure);
        }
    }
}
