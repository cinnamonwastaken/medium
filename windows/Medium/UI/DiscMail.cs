using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>
/// What a friend sends is a packaged disc: a sealed paper sleeve with a window. Opened, the seal lets go, the flap turns up, the disc comes
/// out, turns over to its printed side, and what it brought takes its place. The Mac edition moves the same way (Views/DiscMail.swift): all
/// of it follows from one time, so change both together.
/// </summary>
/// <param name="Seal">1: closed by the seal.</param>
/// <param name="Flap">1: the flap is down, -1: it stands up.</param>
/// <param name="Rise">How far the disc looks out, 0…1.</param>
/// <param name="Gone">The sleeve has dropped away.</param>
/// <param name="Turn">0: the shiny side is in front, 1: the printed one.</param>
/// <param name="Land">The disc is on its way to its place beside the case.</param>
public readonly record struct MailPose(double Seal, double Flap, double Rise, double Gone, double Turn, double Land)
{
    public const double Opens = 2.1, Closes = 1, Shows = 1.6;
    private static double Ease(double x) { x = Math.Clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    /// <summary>Seconds since "Unwrap".</summary>
    public static MailPose Opening(double t) => new(1 - Ease(t / 0.32), 1 - 2 * Ease((t - 0.2) / 0.42), Ease((t - 0.5) / 0.6), Ease((t - 0.95) / 0.55), Ease((t - 0.95) / 0.65), Ease((t - 1.32) / 0.46));
    /// <summary>The sender's: the disc slips in, the flap comes down, the seal goes on.</summary>
    public static MailPose Closing(double t) => new(Ease((t - 0.72) / 0.28), 2 * Ease((t - 0.36) / 0.38) - 1, 0.9 * (1 - Ease(t / 0.45)), 0, 1, 0);
}

public sealed class DiscMail : Panel
{
    private readonly bool sends;
    private readonly Control? inside;
    private readonly Picture picture;
    private int run;
    public bool IsOpen { get; private set; }

    /// <summary>Sender's side: the disc looks out until `Close`.</summary>
    public DiscMail(Parcel p, double side) : this(p, side, true, null, 0, 0) { }
    /// <summary>Receiver's side: `inside` is what the disc brings; `size` and `x` are the disc's place beside the case, from the middle (0: it fades).</summary>
    public DiscMail(Parcel p, Control inside, double size, double x) : this(p, 232, false, inside, size, x) { }
    private DiscMail(Parcel p, double side, bool sends, Control? inside, double size, double x)
    {
        this.sends = sends; this.inside = inside; HorizontalAlignment = HorizontalAlignment.Center;
        picture = new Picture(p, side, sends, size, x) { IsHitTestVisible = false };
        Children.Add(picture);
        // In front: the disc goes behind its case.
        if (inside is not null) { inside.HorizontalAlignment = HorizontalAlignment.Center; inside.VerticalAlignment = VerticalAlignment.Center; inside.Opacity = 0; inside.IsHitTestVisible = false; inside.RenderTransformOrigin = RelativePoint.Center; Children.Add(inside); }
        Avalonia.Automation.AutomationProperties.SetName(this, L("Eine verpackte Disc", "A packaged disc"));
        if (sends || !Clock.Moves) return;
        double t = 0;
        Clock.Run(dt => { if (IsOpen) return false; t += dt; picture.Lean = t > 9 ? 0 : Math.Sin(t * 3.4) * 1.3 * Math.Min(1, (9 - t) / 1.5); return t <= 9 && (t < 0.5 || this.IsAttachedToVisualTree()); });
    }
    /// <summary>Into the sleeve and sealed, or out again because the words changed.</summary>
    public void Close(bool on)
    {
        var mine = ++run; double t = 0;
        if (!on || !Clock.Moves) { picture.Time = on ? MailPose.Closes : 0; return; }
        Clock.Run(dt => { if (mine != run) return false; picture.Time = t = Math.Min(MailPose.Closes, t + dt); return t < MailPose.Closes; });
    }
    /// <summary>shown: called when it can be seen what it is.</summary>
    public void Open(Action shown)
    {
        if (IsOpen || inside is null) return;
        IsOpen = true; Avalonia.Automation.AutomationProperties.SetName(this, "");
        if (!Clock.Moves) { picture.IsVisible = false; inside.Opacity = 1; inside.IsHitTestVisible = true; shown(); return; }
        double t = 0; var told = false;
        Clock.Run(dt =>
        {
            picture.Time = t += dt;
            var late = Math.Clamp((t - 1.62) / 0.5, 0, 1); var back = 1 + 2.1 * Math.Pow(late - 1, 3) + 1.1 * Math.Pow(late - 1, 2);   // a little too far, then back
            inside.Opacity = Math.Min(1, late * 2.2); inside.RenderTransform = new TransformGroup { Children = { new ScaleTransform(0.92 + 0.08 * back, 0.92 + 0.08 * back), new TranslateTransform(-26 * (1 - back), 0) } };
            if (!told && t > MailPose.Shows) { told = true; shown(); }
            if (t < 2.2) return true;
            picture.IsVisible = false; inside.RenderTransform = null; inside.IsHitTestVisible = true;
            return false;
        });
    }

    private sealed class Picture : Control
    {
        private readonly double side, size, x; private readonly bool sends, bow;
        private Parts? parts; private SKImage? print;
        private double time, lean;
        public double Time { get => time; set { time = value; InvalidateVisual(); } }
        public double Lean { get => lean; set { if (lean == value) return; lean = value; InvalidateVisual(); } }
        public Picture(Parcel p, double side, bool sends, double size, double x)
        {
            (this.side, this.sends, this.size, this.x) = (side, sends, size, x); bow = p.Kind == ParcelKind.Gift; ClipToBounds = false;
            _ = Fill();
            async Task Fill()
            {
                parts = await Task.Run(() => Parts.Of(p.Wrap, bow)); InvalidateVisual();
                var g = p.Games.Count > 0 ? Parcel.Game(p.Games[0]) : MainWindow.Now.Home.Flow.Current;
                if (g is null) return;
                print = await Task.Run(async () =>
                {
                    var wide = await Pictures.First(await Pictures.Hero(g), 700); using var face = wide?.Picture; var d = p.Design ?? CaseDesign.Of(g);
                    return Cases.Printed(face, face is not null && face.Width > face.Height * 2.2, d.Disc, d.Color);
                });
                InvalidateVisual();
            }
        }
        public override void Render(DrawingContext c)
        {
            if (parts is not { } a) return;
            var p = sends ? MailPose.Closing(time) : MailPose.Opening(time); double s = side, k = s / Parts.Side, fall = p.Gone * s * 0.5, top = s * (sends ? 0.03 : 0.1);
            var whole = SKMatrix.CreateRotationDegrees((float)(lean * p.Seal), 0, 0).PostConcat(SKMatrix.CreateTranslation((float)(Bounds.Width / 2), (float)(Bounds.Height / 2)));
            var paper = (float)(1 - Math.Max(0, p.Gone - 0.35) / 0.65); var items = new List<Sheet.Item>();
            // The picture's middle at x, y (from the sleeve's middle).
            void Put(SKImage i, double at, double y, double sx, double sy, float opacity)
            {
                if (opacity < 0.004f || Math.Abs(sx * sy) < 1e-6) return;
                items.Add(new(i, SKMatrix.Concat(whole, new SKMatrix((float)sx, 0, (float)(at - i.Width / 2.0 * sx), 0, (float)sy, (float)(y - i.Height / 2.0 * sy), 0, 0, 1)), opacity));
            }
            void Flap(SKImage i) => items.Add(new(i, SKMatrix.Concat(whole, new SKMatrix((float)k, 0, (float)(-i.Width / 2.0 * k), 0, (float)(k * p.Flap), (float)(top + fall - s / 2), 0, 0, 1)), paper));
            Put(a.Back, 0, top + fall, k, k, paper);
            if (p.Flap < 0) Flap(a.FlapUp);
            Disc();
            Put(a.Front, 0, top + fall, k, k, paper);
            if (p.Flap >= 0) Flap(a.FlapDown);
            var seal = (float)p.Seal * paper;
            if (bow) { Put(a.Band, 0, top + fall - s * 0.26, k * p.Seal, k, paper); Put(a.Bow, 0, top + fall - s * 0.285 - (1 - p.Seal) * 46, k * (1.3 - 0.3 * p.Seal), k * (1.3 - 0.3 * p.Seal), seal); }
            else Put(a.Wax, 0, top + fall - s * 0.26, k * (1.45 - 0.45 * p.Seal), k * (1.45 - 0.45 * p.Seal), seal);
            c.Custom(new Sheet(new(-300, -300, Bounds.Width + 600, Bounds.Height + 600), items));

            void Disc()
            {
                double full = s * 0.9, d = full + (size > 0 ? size - full : 0) * p.Land, angle = Math.PI * (1 - p.Turn);
                var seen = size > 0 || p.Land == 0 ? !sends && time >= MailPose.Opens ? 0f : 1f : (float)(1 - p.Land);
                if (seen < 0.004f) return;
                var place = SKMatrix.Concat(whole, Sheet.Tilt(x * p.Land, (top + s * 0.04 - s * (sends ? 0.4 : 0.27) * p.Rise) * (1 - p.Land), 1, angle, d * 3.6)); var spin = 24 + 60 * (1 - p.Rise) + 90 * (1 - p.Turn);
                var (below, above) = Cases.Still(DiscStyle.Printed); var face = Math.Cos(angle) > 0 ? print : null; var on = face ?? Cases.Under(DiscStyle.Printed);
                SKMatrix On(SKImage i, double wide, double by) => SKMatrix.Concat(place, SKMatrix.Concat(SKMatrix.CreateRotationDegrees((float)by), new SKMatrix((float)(wide / i.Width), 0, (float)(-wide / 2), 0, (float)(wide / i.Height), (float)(-wide / 2), 0, 0, 1)));
                items.Add(new(below, On(below, d * Cases.DiscRoom, 0), seen)); items.Add(new(on, On(on, d, spin), seen));
                if (face is not null) items.Add(new(above, On(above, d, 0), seen));
            }
        }
    }

    /// <summary>The sleeve in ready-made pieces of paper, drawn once.</summary>
    private sealed record Parts(SKImage Back, SKImage Front, SKImage FlapDown, SKImage FlapUp, SKImage Band, SKImage Bow, SKImage Wax)
    {
        public const int Side = 560;
        private static readonly System.Collections.Concurrent.ConcurrentDictionary<(uint, bool), Parts> made = new();
        public static Parts Of(uint paper, bool gift) { if (made.Count > 6) made.Clear(); return made.GetOrAdd((paper, gift), p => Draw(p.Item1, p.Item2)); }

        private static SKImage Paint(double w, double h, Action<SKCanvas> draw)
        {
            using var s = SKSurface.Create(new SKImageInfo((int)w, (int)h, SKColorType.Bgra8888, SKAlphaType.Premul)); s.Canvas.Clear(); draw(s.Canvas); return s.Snapshot();
        }
        private static SKColor Mix(uint c, double white, double black) { byte M(uint v) => (byte)(((v & 255) * (1 - white) + 255 * white) * (1 - black)); return new(M(c >> 16), M(c >> 8), M(c)); }
        private static SKPaint Fade(SKPoint a, SKPoint b, params SKColor[] all) => new() { IsAntialias = true, Shader = SKShader.CreateLinearGradient(a, b, all, SKShaderTileMode.Clamp) };
        private static Parts Draw(uint paper, bool gift)
        {
            const float s = Side, room = 60, h = s * 0.26f;
            // Gold, but not on golden or white paper.
            var gold = paper is 0xE9BD3C or 0xF2F2F0 or 0xE8772E ? 0xC9343Au : 0xE9BD3Cu; var hole = SKRect.Create(s * 0.27f, s * 0.325f, s * 0.46f, s * 0.46f);
            var back = Paint(s + 2 * room, s + 2 * room, c =>
            {
                using var p = new SKPaint { IsAntialias = true, Color = Mix(paper, 0, 0.55), ImageFilter = SKImageFilter.CreateDropShadow(0, 20, 18, 18, SKColors.Black.WithAlpha(110)) };
                c.DrawRoundRect(SKRect.Create(room, room, s, s), s * 0.035f, s * 0.035f, p);
            });
            var front = Paint(s, s, c =>
            {
                using var sheet = new SKPath { FillType = SKPathFillType.EvenOdd }; sheet.AddRoundRect(SKRect.Create(0, 0, s, s), s * 0.035f, s * 0.035f); sheet.AddOval(hole);
                using (var p = Fade(new(0, 0), new(s, s), Mix(paper, 0.1, 0), Mix(paper, 0, 0.32))) c.DrawPath(sheet, p);
                c.Save(); c.ClipPath(sheet, SKClipOperation.Intersect, true);
                if (gift)   // play signs, every other row moved by half
                {
                    using var sign = SKPath.ParseSvgPathData("M-0.0125,-0.016 L0.0155,0 L-0.0125,0.016 Z"); using var ink = new SKPaint { IsAntialias = true, Color = SKColors.White.WithAlpha(48), StrokeWidth = 0.006f, StrokeJoin = SKStrokeJoin.Round, Style = SKPaintStyle.StrokeAndFill };
                    for (var r = 0; r < 11; r++) for (var i = 0; i < 9; i++) { c.Save(); c.Translate((i * 0.13f + (r % 2 == 0 ? 0 : 0.065f)) * s, (r * 0.1f + 0.03f) * s); c.Scale(s); c.RotateDegrees(-18); c.DrawPath(sign, ink); c.Restore(); }
                }
                // Folded in at the sides.
                using var fold = new SKPaint { Color = SKColors.Black.WithAlpha(41) }; foreach (var x in new[] { s * 0.045f, s * 0.955f }) c.DrawRect(x - 1, 0, 2, s, fold);
                c.Restore();
                using var edge = new SKPaint { IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeWidth = 5, Color = SKColors.Black.WithAlpha(71) }; c.DrawOval(SKRect.Inflate(hole, 1, 1), edge);
                using var foil = new SKPaint { IsAntialias = true, Shader = SKShader.CreateLinearGradient(new(hole.Left, hole.Top), new(hole.Right, hole.Bottom), [SKColors.White.WithAlpha(66), SKColors.White.WithAlpha(8), SKColors.White.WithAlpha(0), SKColors.White.WithAlpha(31)], [0.1f, 0.42f, 0.6f, 0.95f], SKShaderTileMode.Clamp) };
                c.DrawOval(hole, foil);
            });
            SKImage Flap(bool up) => Paint(s, h + 24, c =>
            {
                using var f = new SKPath(); f.MoveTo(0, 0); f.LineTo(s, 0); f.LineTo(s * 0.93f, h * 0.86f); f.QuadTo(s * 0.92f, h, s * 0.89f, h); f.LineTo(s * 0.11f, h); f.QuadTo(s * 0.08f, h, s * 0.07f, h * 0.86f); f.Close();
                using var p = up ? Fade(new(0, 0), new(0, h), Mix(paper, 0, 0.4), Mix(paper, 0, 0.25)) : Fade(new(0, 0), new(0, h), Mix(paper, 0.06, 0), Mix(paper, 0.2, 0));
                if (!up) p.ImageFilter = SKImageFilter.CreateDropShadow(0, 6, 6, 6, SKColors.Black.WithAlpha(77));
                c.DrawPath(f, p);
            });
            var band = Paint(s, s * 0.075, c => { using var p = Fade(new(0, 0), new(0, s * 0.075f), Mix(gold, 0, 0.18), Mix(gold, 0, 0), Mix(gold, 0, 0.18)); c.DrawRect(0, 0, s, s * 0.075f, p); });
            var bow = Paint(s * 0.44, s * 0.28, c =>
            {
                c.Scale(s * 0.44f / 104);
                using var loop = SKPath.ParseSvgPathData("M52,27.7 C37.4,1.3 6.2,-7.9 2.1,19.8 C0,51.5 35.4,47.5 52,27.7 Z"); using var tails = SKPath.ParseSvgPathData("M52,27.7 L27,66 36.4,59.4 43.7,66 Z M52,27.7 L77,66 67.6,59.4 60.3,66 Z");
                using var dark = new SKPaint { IsAntialias = true, Color = Mix(gold, 0, 0.22) }; c.DrawPath(tails, dark);
                using var light = Fade(new(2, 0), new(52, 0), Mix(gold, 0.15, 0), Mix(gold, 0, 0), Mix(gold, 0, 0.3)); c.DrawPath(loop, light); c.Save(); c.Translate(104, 0); c.Scale(-1, 1); c.DrawPath(loop, light); c.Restore();
                using var knot = new SKPaint { IsAntialias = true, Color = Mix(gold, 0.12, 0) }; c.DrawRoundRect(SKRect.Create(43, 17, 18, 21), 6, 6, knot);
            });
            // Wax with Medium's triangle pressed into it.
            var wax = Paint(s * 0.21, s * 0.21, c =>
            {
                float w = s * 0.17f, m = s * 0.105f; using var rim = new SKPath();
                for (var i = 0; i < 72; i++) { var (sin, cos) = Math.SinCos(i / 72.0 * 2 * Math.PI); var r = w * (0.48 + 0.018 * Math.Sin(i / 8.0 * 2 * Math.PI)); var q = new SKPoint((float)(m + r * cos), (float)(m + r * sin)); if (i == 0) rim.MoveTo(q); else rim.LineTo(q); }
                rim.Close();
                using (var p = Fade(new(m - w / 2, m - w / 2), new(m + w / 2, m + w / 2), Mix(gold, 0.22, 0), Mix(gold, 0, 0.24))) { p.ImageFilter = SKImageFilter.CreateDropShadow(0, 4, 5, 5, SKColors.Black.WithAlpha(90)); c.DrawPath(rim, p); }
                using (var p = Fade(new(m - w / 2, m - w / 2), new(m + w / 2, m + w / 2), Mix(gold, 0, 0.16), Mix(gold, 0.1, 0))) c.DrawCircle(m, m, w * 0.37f, p);
                using var play = new SKPath(); play.MoveTo(m - w * 0.09f, m - w * 0.16f); play.LineTo(m + w * 0.18f, m); play.LineTo(m - w * 0.09f, m + w * 0.16f); play.Close();
                using var deep = new SKPaint { IsAntialias = true, Color = Mix(gold, 0, 0.42) }; c.DrawPath(play, deep);
            });
            return new(back, front, Flap(false), Flap(true), band, bow, wax);
        }
    }
}
