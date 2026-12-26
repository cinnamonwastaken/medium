using System.Globalization;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.TextFormatting;
using Avalonia.VisualTree;

namespace Medium;

/// <summary>Short movements of icons. All of them end by themselves, and without movement none begins.</summary>
public static class Gestures
{
    /// <summary>One movement of a control; `show` gets 0 to 1 and answers with where it stands.</summary>
    public static void Play(this Control c, double seconds, Func<double, ITransform> show)
    {
        if (!Clock.Moves) return;
        c.RenderTransformOrigin = RelativePoint.Center;
        double t = 0; ITransform? mine = null;
        Clock.Run(dt =>
        {
            // Another movement has taken over.
            if (mine is not null && c.RenderTransform != mine) return false;
            t = Math.Min(1, t + dt / seconds);
            c.RenderTransform = mine = t >= 1 ? null : show(t);
            return t < 1;
        });
    }
    private static MatrixTransform At(Matrix m) => new(m);
    /// <summary>A die rolls: two turns with a small hop, slower towards the end.</summary>
    public static void Tumble(this Control c) => c.Play(0.75, t => At(Matrix.CreateRotation(4 * Math.PI * (1 - Math.Pow(1 - t, 3))) * Matrix.CreateTranslation(0, -5 * Math.Sin(Math.PI * Math.Min(1, t * 1.5)) * (t < 0.67 ? 1 : 0))));
    /// <summary>A little smaller, then back like a spring.</summary>
    public static void Beat(this Control c) => c.Play(0.5, t => { var s = 1 - 0.24 * Math.Exp(-5 * t) * Math.Cos(9 * t) * (1 - t); return At(Matrix.CreateScale(s, s)); });
    /// <summary>A sixth of a turn, as a gear moves on by a tooth. It looks the same afterwards.</summary>
    public static void Notch(this Control c) => c.Play(0.45, t => At(Matrix.CreateRotation(-Math.PI / 3 * Math.Pow(1 - t, 3))));
    /// <summary>Three pixels ahead and back.</summary>
    public static void Nudge(this Control c) => c.Play(0.32, t => At(Matrix.CreateTranslation(3 * Math.Sin(Math.PI * t), 0)));
    /// <summary>Arrives with one slow sway around its upper end.</summary>
    public static void Sway(this Control c) => c.Play(1.5, t => At(Matrix.CreateTranslation(0, c.Bounds.Height / 2) * Matrix.CreateRotation(0.2 * Math.Sin(2 * Math.PI * t) * (1 - t) * (1 - t)) * Matrix.CreateTranslation(0, -c.Bounds.Height / 2)));

    public static Icon? Sign(this Tap t) => t.Content.GetSelfAndVisualDescendants().OfType<Icon>().FirstOrDefault() ?? (t.Content as Panel)?.Children.OfType<Icon>().FirstOrDefault();
}

/// <summary>A thin tick that draws itself. It takes the colour of the text around it.</summary>
public sealed class Tick : Control
{
    private double drawn; private bool on;
    static Tick() => AffectsRender<Tick>(TextElement.ForegroundProperty);
    public Tick(double size, bool on) { Width = Height = size; this.on = on; drawn = on ? 1 : 0; IsHitTestVisible = false; }
    public bool On
    {
        set
        {
            if (value == on) return;
            on = value;
            if (!on || !Clock.Moves) { drawn = on ? 1 : 0; InvalidateVisual(); return; }
            drawn = 0;
            Clock.Run(dt => { if (!on) return false; drawn = Math.Min(1, drawn + dt / 0.26); InvalidateVisual(); return drawn < 1; });
        }
    }
    public override void Render(DrawingContext c) => Draw(c, Bounds.Width, 1 - (1 - drawn) * (1 - drawn), TextElement.GetForeground(this) ?? Brushes.White);
    /// <summary>`part` of the tick in a square this wide.</summary>
    public static void Draw(DrawingContext c, double w, double part, IBrush ink)
    {
        if (part <= 0) return;
        Point a = new(0.16 * w, 0.54 * w), b = new(0.4 * w, 0.77 * w), d = new(0.86 * w, 0.27 * w);
        double one = Point.Distance(a, b), two = Point.Distance(b, d), way = part * (one + two);
        var line = new StreamGeometry();
        using (var g = line.Open())
        {
            g.BeginFigure(a, false); g.LineTo(way < one ? a + (b - a) * (way / one) : b);
            if (way > one) g.LineTo(b + (d - b) * ((way - one) / two));
            g.EndFigure(false);
        }
        c.DrawGeometry(null, new Pen(ink, Math.Max(1.2, w * 0.085), null, PenLineCap.Round, PenLineJoin.Round), line);
    }
}

/// <summary>A download in its button: a ring that fills. Finished, it closes and turns into a tick.</summary>
public sealed class Ring : Control
{
    private double part, shown, tick = -1;
    private bool running;
    static Ring() => AffectsRender<Ring>(TextElement.ForegroundProperty);
    public Ring(double size, double part) { Width = Height = size; this.part = shown = part; IsHitTestVisible = false; }
    public double Part { set { if (value == part) return; part = value; Go(); } }
    public void Finish() { part = 1; tick = 0; Go(); }
    private void Go()
    {
        if (!Clock.Moves) { shown = part; if (tick >= 0) tick = 1; InvalidateVisual(); return; }
        if (!running) { running = true; Clock.Run(Step); }
    }
    private bool Step(double dt)
    {
        shown += (part - shown) * (1 - Math.Exp(-9 * dt)); if (Math.Abs(part - shown) < 0.004) shown = part;
        if (tick >= 0 && shown == 1) tick = Math.Min(1, tick + dt / 0.45);
        InvalidateVisual();
        return running = shown != part || tick is >= 0 and < 1;
    }
    public override void Render(DrawingContext c)
    {
        var ink = TextElement.GetForeground(this) ?? Brushes.White; double w = Bounds.Width, r = w * 0.38, thick = Math.Max(1.2, w * 0.075);
        var middle = new Point(w / 2, w / 2);
        var ring = tick < 0 ? 1 : 1 - Math.Clamp(tick / 0.4, 0, 1);
        if (ring > 0)
        {
            using (c.PushOpacity(0.25 * ring)) c.DrawEllipse(null, new Pen(ink, thick), middle, r, r);
            using (c.PushOpacity(ring))
                if (shown >= 0.999) c.DrawEllipse(null, new Pen(ink, thick), middle, r, r);
                else if (shown > 0.002)
                {
                    var arc = new StreamGeometry(); var (sin, cos) = Math.SinCos(2 * Math.PI * shown);
                    using (var g = arc.Open()) { g.BeginFigure(new(w / 2, w / 2 - r), false); g.ArcTo(new(w / 2 + sin * r, w / 2 - cos * r), new(r, r), 0, shown > 0.5, SweepDirection.Clockwise); g.EndFigure(false); }
                    c.DrawGeometry(null, new Pen(ink, thick, null, PenLineCap.Round), arc);
                }
        }
        if (tick > 0.25) Tick.Draw(c, w, (tick - 0.25) / 0.75, ink);
    }
}

/// <summary>A line of words with numbers in it. When it changes, the signs that are different roll over, like a counter.</summary>
public sealed class Rolling : Control
{
    private readonly Typeface face; private readonly double size; private readonly IBrush ink;
    private List<(TextLayout Shape, double X, string Sign)> now = [], before = [];
    private TextLayout? whole;
    private string text = ""; private double t = 1; private bool running, up = true;
    public Rolling(double size, FontWeight weight, double alpha = 1)
    {
        this.size = size * Settings.Now.TextSize; face = new Typeface(size >= 24 ? Kit.Display : Kit.Body, FontStyle.Normal, weight); ink = Kit.White(alpha);
        Height = Math.Ceiling(this.size * 1.4); ClipToBounds = true; IsHitTestVisible = false; HorizontalAlignment = HorizontalAlignment.Left; VerticalAlignment = VerticalAlignment.Center;
    }
    public string Text
    {
        get => text;
        set
        {
            if (value == text) return;
            var first = text == ""; up = Number(value) >= Number(text);
            text = value; Avalonia.Automation.AutomationProperties.SetName(this, value);
            before = now; whole = Shape(value); now = Split(value, whole);
            InvalidateMeasure(); InvalidateVisual();
            t = first || !Clock.Moves || !IsEffectivelyVisible ? 1 : 0;
            if (t < 1 && !running) { running = true; Clock.Run(dt => { t = Math.Min(1, t + dt / 0.38); InvalidateVisual(); return running = t < 1; }); }
        }
    }
    private static double Number(string s) => double.TryParse(new string([.. s.Where(char.IsDigit)]), NumberStyles.None, CultureInfo.InvariantCulture, out var n) ? n : 0;
    private TextLayout Shape(string s) => new(s, face, size, ink);
    private List<(TextLayout, double, string)> Split(string s, TextLayout all)
    {
        var list = new List<(TextLayout, double, string)>();
        for (var e = StringInfo.GetTextElementEnumerator(s); e.MoveNext();) list.Add((Shape(e.GetTextElement()), all.HitTestTextPosition(e.ElementIndex).X, e.GetTextElement()));
        return list;
    }
    protected override Size MeasureOverride(Size s) => new(Math.Ceiling(whole?.Width ?? 0) + 1, Height);
    public override void Render(DrawingContext c)
    {
        if (whole is null) return;
        var top = (Bounds.Height - whole.Height) / 2;
        if (t >= 1) { whole.Draw(c, new(0, top)); return; }
        double e = 1 - Math.Pow(1 - t, 3), far = Bounds.Height * 0.8 * (up ? 1 : -1);
        for (var i = 0; i < Math.Max(now.Count, before.Count); i++)
        {
            var (a, b) = (i < before.Count ? before[i] : default, i < now.Count ? now[i] : default);
            // What stays only moves over when a number beside it got wider.
            if (a.Shape is not null && b.Shape is not null && a.Sign == b.Sign) { b.Shape.Draw(c, new(a.X + (b.X - a.X) * e, top)); continue; }
            if (a.Shape is not null) using (c.PushOpacity(1 - e)) a.Shape.Draw(c, new(a.X, top - far * e));
            if (b.Shape is not null) using (c.PushOpacity(e)) b.Shape.Draw(c, new(b.X, top + far * (1 - e)));
        }
    }
}

/// <summary>A page without anything on it says so with an icon that arrives softly.</summary>
public sealed class Nothing : StackPanel
{
    private readonly Icon icon; private readonly TextBlock words;
    private bool shown;
    public bool Empty => shown;
    public Nothing(string sign)
    {
        Spacing = 16; HorizontalAlignment = HorizontalAlignment.Left; Margin = new(0, 14, 0, 0);
        icon = new Icon(sign, 40) { HorizontalAlignment = HorizontalAlignment.Left, Opacity = 0.75 }; words = Kit.T("", 15, FontWeight.Medium, 0.6, true);
        Children.Add(icon); Children.Add(words);
    }
    /// <summary>`empty`: false while the answer is still on its way.</summary>
    public void Say(string text, bool empty, string? sign = null)
    {
        words.Text = text; if (sign is not null) icon.Name = sign;
        icon.IsVisible = empty;
        if (empty && !shown) { icon.Sway(); if (Clock.Moves) Clock.Glide(0.5, t => icon.Opacity = 0.75 * t); }
        shown = empty;
    }
}
