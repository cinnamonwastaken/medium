using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Rendering;
using Avalonia.VisualTree;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>Medium's blank disc, large on dark. It can be flung and spins on; too fast, it slides out. As on the Mac (Eggs.swift).</summary>
public sealed class BlankDisc : Dialog
{
    public BlankDisc() : base(null, new Panel(), 0)
    {
        Children.Clear(); Background = new SolidColorBrush(Color.FromArgb(232, 0, 0, 0));
        var words = Kit.T("", 13, FontWeight.Normal, 0.62); var step = Kit.T("", 13, FontWeight.SemiBold);
        var line = Kit.Row(14, words, step); line.HorizontalAlignment = HorizontalAlignment.Center; line.IsHitTestVisible = false;
        var disc = new Disc(); var all = Kit.Col(38, disc, line); all.VerticalAlignment = VerticalAlignment.Center; all.HorizontalAlignment = HorizontalAlignment.Center; Children.Add(all);
        disc.Told += (n, s) => { words.Text = L($"{n} Umdrehungen pro Minute", $"{n} revolutions per minute"); step.Text = s ?? ""; };
        disc.Leaves += () => line.Opacity = 0; disc.Gone += Close; disc.Tell();
        SizeChanged += (_, _) => disc.Width = disc.Height = Math.Min(Math.Min(Bounds.Width, Bounds.Height) * 0.62, 620);
    }

    /// <summary>Small, beside the version number: it turns with every click, and says so that there is more.</summary>
    public static Tap Small(Control beside, Action big)
    {
        var turn = new RotateTransform(); double at = 0, to = 0; var taps = new QuickTaps();
        var disc = new Image { Source = little.Value, Width = 20, Height = 20, RenderTransform = turn, RenderTransformOrigin = RelativePoint.Center, VerticalAlignment = VerticalAlignment.Center };
        return new Tap(Kit.Row(9, beside, disc), Look.Bare, () =>
        {
            var there = taps.Tap(Environment.TickCount64 / 1000.0); to += 360 * (there ? 3 : Math.Max(1, taps.Count)); var from = at; var goal = to;
            Clock.Glide(1.1, t => { if (goal == to) turn.Angle = at = from + (goal - from) * t; });
            if (there) big();
        }) { KeyStop = false, Corner = 8, Inset = new(8, 3), Margin = new(-8, -3), HorizontalAlignment = HorizontalAlignment.Left };
    }
    private static readonly Lazy<Bitmap> little = new(() =>
    {
        using var s = SKSurface.Create(new SKImageInfo(60, 60, SKColorType.Rgba8888, SKAlphaType.Premul)); s.Canvas.Clear();
        using var ring = Cases.Ring(new SKRect(1, 1, 59, 59)); s.Canvas.ClipPath(ring, SKClipOperation.Intersect, true);
        using var p = new SKPaint { Shader = SKShader.CreateSweepGradient(new(30, 30), [new(235, 235, 240), new(140, 140, 150), new(225, 225, 232), new(150, 150, 160), new(235, 235, 240)]) }; s.Canvas.DrawRect(0, 0, 60, 60, p);
        using var i = s.Snapshot(); using var d = i.Encode(SKEncodedImageFormat.Png, 100); return new Bitmap(new MemoryStream(d.ToArray()));
    });

    /// <summary>Without a game: silver with fine tracks, the name small at the hub.</summary>
    private static readonly Lazy<SKImage> blank = new(() =>
    {
        const int d = 1240; const float m = d / 2f;
        using var s = SKSurface.Create(new SKImageInfo(d, d, SKColorType.Rgba8888, SKAlphaType.Premul)); var c = s.Canvas; c.Clear();
        using (var ring = Cases.Ring(SKRect.Create(1, 1, d - 2, d - 2))) c.ClipPath(ring, SKClipOperation.Intersect, true);
        c.DrawColor(new(153, 153, 153));
        SKColor White(float a) => SKColors.White.WithAlpha((byte)(a * 255)); SKColor Black(float a) => SKColors.Black.WithAlpha((byte)(a * 255));
        // The light in the tracks turns with it, very faint; without it nobody would see it turn.
        using (var p = new SKPaint { IsAntialias = true, Shader = SKShader.CreateSweepGradient(new(m, m), [White(0.16f), White(0), White(0.1f), White(0), White(0.13f), White(0), White(0.16f)], [0, 0.14f, 0.3f, 0.46f, 0.66f, 0.85f, 1]) }) c.DrawRect(0, 0, d, d, p);
        using var line = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 1, IsAntialias = true }; var n = 0;
        for (var x = 0.44f; x < 0.965f; x += 0.0062f) { line.Color = Black(n++ % 13 == 12 ? 0.09f : 0.03f); c.DrawCircle(m, m, m * x, line); }
        line.StrokeWidth = 2; line.Color = Black(0.16f); c.DrawCircle(m, m, m * 0.41f, line); c.DrawCircle(m, m, m * 0.35f, line);
        line.StrokeWidth = d * 0.006f; line.Color = White(0.5f); c.DrawCircle(m, m, m * 0.985f, line);
        using var ink = new SKPaint { Color = new(31, 31, 31, 217), IsAntialias = true, TextSize = d * 0.034f, TextAlign = SKTextAlign.Center, Typeface = Cases.Bold }; c.DrawText("Medium", m, m - d * 0.212f, ink);
        return s.Snapshot();
    });

    private sealed class Disc : Control, ICustomHitTest
    {
        private readonly DiscSpin spin = new();
        private (double Angle, long At)? finger;
        private bool follows, leaving, runs;
        private double size = Clock.Moves ? 1.35 : 1, away, told;
        public event Action<int, string?>? Told;
        public event Action? Leaves, Gone;
        public Disc()
        {
            ClipToBounds = false; Cursor = new Cursor(StandardCursorType.Hand);
            Clock.Glide(0.55, t => { size = 1 + 0.35 * (1 - t); InvalidateVisual(); });   // from the front: it settles on the spindle
        }
        public bool HitTest(Point p) => !leaving && Math.Sqrt(Math.Pow(p.X - Width / 2, 2) + Math.Pow(p.Y - Height / 2, 2)) < Width / 2;
        public void Tell() => Told?.Invoke((int)Math.Round(spin.PerMinute), spin.Step);
        private void Run()
        {
            if (runs) return;
            runs = true;
            Clock.Run(dt =>
            {
                if (!this.IsAttachedToVisualTree()) return runs = false;
                if (finger is { } f) { if (Environment.TickCount64 - f.At > 60) spin.Advance(dt, true); else if (!follows) spin.Advance(dt); } else spin.Advance(dt);
                if ((told += dt) > 0.12 || spin.Rests) { told = 0; if (!leaving) Tell(); }
                // Off the spindle and out to the right, still turning.
                if (spin.TooFast && !leaving) { leaving = true; finger = null; Leaves?.Invoke(); }
                if (leaving && (away += dt) > 0.95) { Gone?.Invoke(); return runs = false; }
                InvalidateVisual();
                return runs = leaving || finger is not null || !spin.Rests;
            });
        }
        private double Angle(PointerEventArgs e) { var p = e.GetPosition(this); return Math.Atan2(p.Y - Height / 2, p.X - Width / 2); }
        protected override void OnPointerPressed(PointerPressedEventArgs e) { base.OnPointerPressed(e); finger = (Angle(e), Environment.TickCount64); follows = false; e.Pointer.Capture(this); e.Handled = true; if (Clock.Moves) Run(); }
        protected override void OnPointerMoved(PointerEventArgs e)
        {
            base.OnPointerMoved(e);
            if (finger is not { } old || leaving) return;
            var a = Angle(e); var turns = DiscSpin.Way(old.Angle, a); var now = Environment.TickCount64; finger = (a, now);
            if (!Clock.Moves) { spin.Turn(turns); InvalidateVisual(); return; }
            follows = spin.Push(turns, (now - old.At) / 1000.0); Run();
        }
        protected override void OnPointerReleased(PointerReleasedEventArgs e) { base.OnPointerReleased(e); finger = null; e.Pointer.Capture(null); e.Handled = true; }
        protected override void OnPointerCaptureLost(PointerCaptureLostEventArgs e) { base.OnPointerCaptureLost(e); finger = null; }
        public override void Render(DrawingContext c)
        {
            if (double.IsNaN(Width) || Width < 10) return;
            var (below, above) = Cases.Still(DiscStyle.Printed); var x = Math.Clamp((away - 0.25) / 0.7, 0, 1); var way = x * x * x * (TopLevel.GetTopLevel(this)?.Bounds.Width ?? 2000);
            SKMatrix On(SKImage i, double side, double by) => SKMatrix.Concat(SKMatrix.CreateTranslation((float)(Width / 2 + way), (float)(Height / 2)), SKMatrix.Concat(SKMatrix.CreateRotationDegrees((float)by), new SKMatrix((float)(side / i.Width), 0, (float)(-side / 2), 0, (float)(side / i.Height), (float)(-side / 2), 0, 0, 1)));
            var d = Width * size;
            c.Custom(new Sheet(new(-Width, -Width, Width * 3 + way * 2, Width * 3), [new(below, On(below, d * Cases.DiscRoom, 0)), new(blank.Value, On(blank.Value, d, spin.Angle * 360)), new(above, On(above, d, 0), 0.55f)]));
        }
    }
}
