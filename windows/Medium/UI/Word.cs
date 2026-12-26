using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.TextFormatting;
using Avalonia.VisualTree;

namespace Medium;

/// <summary>The word "Medium", letter by letter. Each letter is a picture of its own that is only moved, never drawn again.</summary>
public sealed class Word : Panel
{
    public const double Letters = 84;
    private const string text = "Medium";
    private sealed class Letter : Control
    {
        public required TextLayout Shape; public double X;
        public BlurEffect? Soft;
        public override void Render(DrawingContext c) => Shape.Draw(c, default);
    }
    private readonly TextLayout whole = Shape(text, Letters);
    private readonly List<Letter> all = [];
    private readonly OpeningStyle style;
    private double t = -1, out_ = -1, pace = 1;
    private bool running;
    private Action? then;

    public static TextLayout Shape(string s, double size) => new(s, new Typeface(Kit.Display, FontStyle.Normal, FontWeight.Bold), size, Brushes.White);

    public Word(OpeningStyle style)
    {
        this.style = style;
        Width = whole.Width; Height = whole.Height; IsHitTestVisible = false;
        HorizontalAlignment = HorizontalAlignment.Center; VerticalAlignment = VerticalAlignment.Center;
        Avalonia.Automation.AutomationProperties.SetName(this, text);
        for (var i = 0; i < text.Length; i++)
        {
            var one = new Letter { Shape = Shape(text[i..(i + 1)], Letters), X = whole.HitTestTextPosition(i).X, Opacity = 0, RenderTransformOrigin = RelativePoint.Center };
            all.Add(one); Children.Add(one);
        }
        // The letters come from below their line; what is still below it is not seen.
        if (style == OpeningStyle.Rise) Clip = new RectangleGeometry(new Rect(-60, -30, Width + 120, whole.Baseline + 31.5));
    }
    protected override Size MeasureOverride(Size s) { foreach (var l in all) l.Measure(Size.Infinity); return new(Width, Height); }
    protected override Size ArrangeOverride(Size s) { foreach (var l in all) l.Arrange(new(l.X, 0, l.Shape.Width, Height)); return s; }

    /// <summary>Every letter stands in its place.</summary>
    public bool Stands => t >= Openings.Whole(style, text.Length);
    public void Come() { if (t < 0) { t = 0; Go(); } }
    /// <summary>What is still on its way arrives at once, but does not jump.</summary>
    public void Hurry(Action done) { pace = 9; then = done; if (t < 0) t = 0; Go(); }
    /// <summary>The letters move a little apart and fade.</summary>
    public void Leave() { if (out_ < 0) { out_ = 0; Go(); } }
    private void Go() { if (!running) { running = true; Clock.Run(Step); } }

    private bool Step(double dt)
    {
        if (t >= 0) t += dt * pace;
        if (out_ >= 0) out_ = Math.Min(1, out_ + dt / 0.3);
        Place();
        var more = t >= 0 && !Stands || out_ is >= 0 and < 1;
        if (more) return true;
        running = false;
        if (Stands && then is { } next) { then = null; next(); }
        return false;
    }
    private void Place()
    {
        var gone = out_ <= 0 ? 0 : out_ * out_ * (3 - 2 * out_);
        for (var i = 0; i < all.Count; i++)
        {
            var l = all[i];
            double p = Openings.Part(style, t, i), left = 1 - p;
            double seen = style switch { OpeningStyle.Rise => p > 0 ? 1 : 0, OpeningStyle.Turn => Math.Min(1, p * 1.6), _ => p };
            l.Opacity = seen * (1 - gone);
            var place = new TransformGroup();
            switch (style)
            {
                case OpeningStyle.Focus:
                    // The blur goes with its last trace, so nothing stays that would have to be drawn softly.
                    if (left > 0.004) { if (l.Soft is null) l.Effect = l.Soft = new BlurEffect(); l.Soft.Radius = 16 * left; } else if (l.Soft is not null) { l.Effect = null; l.Soft = null; }
                    place.Children.Add(new ScaleTransform(1 + 0.08 * left, 1 + 0.08 * left));
                    break;
                case OpeningStyle.Turn when left > 0:
                    place.Children.Add(new Rotate3DTransform { AngleX = -84 * left, Depth = 460 }); place.Children.Add(new TranslateTransform(0, Letters * 0.42 * left));
                    break;
                case OpeningStyle.Rise: place.Children.Add(new TranslateTransform(0, Height * 0.86 * left)); break;
            }
            if (gone > 0) place.Children.Add(new TranslateTransform((i - (all.Count - 1) / 2.0) * 9 * gone, 0));
            l.RenderTransform = place.Children.Count > 0 ? place : null;
        }
    }
}

/// <summary>
/// The first page's headline, "Welcome to Medium". After the opening its last word comes down from the middle of the window,
/// where the opening left it, and the words before it follow.
/// </summary>
public sealed class Welcome : Control
{
    private readonly TextLayout before, name, large;
    private readonly double at;
    private double t = 1;
    /// <summary>What the middle is measured by: the opening stood in the middle of the same area.</summary>
    private readonly Visual? area;
    public const double Glides = 0.75, Follows = 0.5, Words = 0.4;

    public Welcome(string first, Visual? area)
    {
        var size = 38 * Settings.Now.TextSize;
        before = Word.Shape(first, size); name = Word.Shape("Medium", size); large = Word.Shape("Medium", Word.Letters);
        at = Word.Shape(first + "Medium", size).HitTestTextPosition(first.Length).X;
        Height = name.Height; Width = at + name.Width; HorizontalAlignment = HorizontalAlignment.Left; IsHitTestVisible = false;
        Avalonia.Automation.AutomationProperties.SetName(this, first + "Medium");
        if (area is null || !Clock.Moves) return;
        this.area = area; t = 0;
    }
    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        if (t < Follows + Words && area is not null) Clock.Run(dt => { t += dt; InvalidateVisual(); return t < Follows + Words && this.IsAttachedToVisualTree(); });
    }
    public override void Render(DrawingContext c)
    {
        var way = Math.Clamp(t / Glides, 0, 1); way = way * way * way * (way * (6 * way - 15) + 10);
        var words = area is null ? 1 : Math.Clamp((t - Follows) / Words, 0, 1);
        if (words > 0) using (c.PushOpacity(words * (2 - words))) before.Draw(c, new(-10 * (1 - words) * (1 - words), 0));
        if (area is null || way >= 1 || area.TranslatePoint(new(area.Bounds.Width / 2, area.Bounds.Height / 2), this) is not { } middle) { name.Draw(c, new(at, 0)); return; }
        double small = name.Height / large.Height, s = 1 + (small - 1) * way;
        Point goal = new(at + name.Width / 2, name.Height / 2), here = middle + (goal - middle) * way;
        using (c.PushTransform(new Matrix(s, 0, 0, s, here.X, here.Y))) large.Draw(c, new(-large.Width / 2, -large.Height / 2));
    }
}
