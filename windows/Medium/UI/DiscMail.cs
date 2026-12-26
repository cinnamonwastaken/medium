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
/// What a friend sends is a packaged disc: a paper sleeve with a round window. Opened, the ribbon lets go, the disc comes out, turns over to its
/// printed side, and what it brought takes its place. The Mac edition moves the same way (Views/DiscMail.swift): all of it follows from one
/// time, so change both together.
/// </summary>
/// <param name="Tied">1: tied up.</param>
/// <param name="Rise">How far the disc looks out, 0…1.</param>
/// <param name="Gone">The sleeve has dropped away.</param>
/// <param name="Turn">0: the shiny side is in front, 1: the printed one.</param>
/// <param name="Land">The disc is on its way to its place beside the case.</param>
public readonly record struct MailPose(double Tied, double Rise, double Gone, double Turn, double Land)
{
    public const double Opens = 1.9, Shows = 1.4;
    private static double Ease(double x) { x = Math.Clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    /// <summary>Seconds since "Unwrap".</summary>
    public static MailPose Opening(double t) => new(1 - Ease(t / 0.32), Ease((t - 0.22) / 0.64), Ease((t - 0.75) / 0.55), Ease((t - 0.75) / 0.65), Ease((t - 1.12) / 0.46));
}

public sealed class DiscMail : Panel
{
    private readonly Control? inside;
    private readonly Picture picture;
    public bool IsOpen { get; private set; }

    /// <summary>Sender's side: a package at rest. Its stickers lie on it as controls and can be moved.</summary>
    public DiscMail(Wrapping w, double side) : this(new Picture(w with { Stickers = [] }, null, side, 0, 0), null) { }
    /// <summary>Receiver's side: `inside` is what the disc brings; `size` and `x` are the disc's place beside the case, from the middle (0: it fades).</summary>
    public DiscMail(Parcel p, Control inside, double size, double x) : this(new Picture(p.Paper, p, 232, size, x), inside)
    {
        // In front: the disc goes behind its case.
        inside.HorizontalAlignment = HorizontalAlignment.Center; inside.VerticalAlignment = VerticalAlignment.Center; inside.Opacity = 0; inside.IsHitTestVisible = false; inside.RenderTransformOrigin = RelativePoint.Center; Children.Add(inside);
        if (!Clock.Moves) return;
        double t = 0;
        Clock.Run(dt => { if (IsOpen) return false; t += dt; picture.Lean = t > 9 ? 0 : Math.Sin(t * 3.4) * 1.3 * Math.Min(1, (9 - t) / 1.5); return t <= 9 && (t < 0.5 || this.IsAttachedToVisualTree()); });
    }
    private DiscMail(Picture picture, Control? inside)
    {
        this.picture = picture; this.inside = inside; HorizontalAlignment = HorizontalAlignment.Center; picture.IsHitTestVisible = false; Children.Add(picture);
        Avalonia.Automation.AutomationProperties.SetName(this, L("Eine verpackte Disc", "A packaged disc"));
    }
    /// <summary>Another paper.</summary>
    public void Wrap(Wrapping w) => picture.Wrap(w with { Stickers = [] });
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
            var late = Math.Clamp((t - 1.42) / 0.5, 0, 1); var back = 1 + 2.1 * Math.Pow(late - 1, 3) + 1.1 * Math.Pow(late - 1, 2);   // a little too far, then back
            inside.Opacity = Math.Min(1, late * 2.2); inside.RenderTransform = new TransformGroup { Children = { new ScaleTransform(0.92 + 0.08 * back, 0.92 + 0.08 * back), new TranslateTransform(-26 * (1 - back), 0) } };
            if (!told && t > MailPose.Shows) { told = true; shown(); }
            if (t < 2) return true;
            picture.IsVisible = false; inside.RenderTransform = null; inside.IsHitTestVisible = true;
            return false;
        });
    }

    private sealed class Picture : Control
    {
        private readonly double side, size, x; private Wrapping paper;
        private Parts? parts; private SKImage? print;
        private double time, lean;
        public double Time { get => time; set { time = value; InvalidateVisual(); } }
        public double Lean { get => lean; set { if (lean == value) return; lean = value; InvalidateVisual(); } }
        public Picture(Wrapping w, Parcel? p, double side, double size, double x)
        {
            (paper, this.side, this.size, this.x) = (w, side, size, x); ClipToBounds = false; Wrap(w);
            if (p is not null) _ = Fill();
            async Task Fill()
            {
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
        public async void Wrap(Wrapping w) { paper = w; var made = await Task.Run(() => Parts.Of(w)); if (paper != w) return; parts = made; InvalidateVisual(); }
        public override void Render(DrawingContext c)
        {
            if (parts is not { } a) return;
            var p = MailPose.Opening(time); double s = side, k = s / Parts.Side, fall = p.Gone * s * 0.5;
            var whole = SKMatrix.CreateRotationDegrees((float)(lean * p.Tied), 0, 0).PostConcat(SKMatrix.CreateTranslation((float)(Bounds.Width / 2), (float)(Bounds.Height / 2)));
            var seen = (float)(1 - Math.Max(0, p.Gone - 0.35) / 0.65); var items = new List<Sheet.Item>();
            // The picture's middle at y (from the sleeve's middle).
            void Put(SKImage i, double y, double sx, double sy, float opacity)
            {
                if (opacity < 0.004f || Math.Abs(sx * sy) < 1e-6) return;
                items.Add(new(i, SKMatrix.Concat(whole, new SKMatrix((float)sx, 0, (float)(-i.Width / 2.0 * sx), 0, (float)sy, (float)(y - i.Height / 2.0 * sy), 0, 0, 1)), opacity));
            }
            Put(a.Back, fall, k, k, seen);
            Disc();
            Put(a.Front, fall, k, k, seen);
            if (a.Band is { } band && a.Bow is { } bow) { Put(band, fall - s * 0.395, k * p.Tied, k, seen); Put(bow, fall - s * 0.387 - (1 - p.Tied) * 46, k * (1.3 - 0.3 * p.Tied), k * (1.3 - 0.3 * p.Tied), (float)p.Tied * seen); }
            if (a.On is { } on) Put(on, fall, k, k, seen);
            c.Custom(new Sheet(new(-300, -300, Bounds.Width + 600, Bounds.Height + 600), items));

            void Disc()
            {
                double full = s * Parts.Disc, d = full + (size > 0 ? size - full : 0) * p.Land, angle = Math.PI * (1 - p.Turn);
                var there = size > 0 || p.Land == 0 ? time >= MailPose.Opens ? 0f : 1f : (float)(1 - p.Land);
                if (there < 0.004f) return;
                var place = SKMatrix.Concat(whole, Sheet.Tilt(x * p.Land, -s * 0.24 * p.Rise * (1 - p.Land), 1, angle, d * 3.6)); var spin = 24 + 60 * (1 - p.Rise) + 90 * (1 - p.Turn);
                var (below, above) = Cases.Still(DiscStyle.Printed); var face = Math.Cos(angle) > 0 ? print : null; var on = face ?? Cases.Under(DiscStyle.Printed);
                SKMatrix On(SKImage i, double wide, double by) => SKMatrix.Concat(place, SKMatrix.Concat(SKMatrix.CreateRotationDegrees((float)by), new SKMatrix((float)(wide / i.Width), 0, (float)(-wide / 2), 0, (float)(wide / i.Height), (float)(-wide / 2), 0, 0, 1)));
                items.Add(new(below, On(below, d * Cases.DiscRoom, 0), there)); items.Add(new(on, On(on, d, spin), there));
                if (face is not null) items.Add(new(above, On(above, d, 0), there));
            }
        }
    }

    /// <summary>Only the paper, to pick a pattern from.</summary>
    public static Avalonia.Media.Imaging.Bitmap Swatch(Wrapping w)
    {
        using var i = Parts.Paint(96, 96, c => { using var r = new SKRoundRect(SKRect.Create(0, 0, 96, 96), 15); c.ClipRoundRect(r, SKClipOperation.Intersect, true); Parts.Paper(c, w, 96, 400); });
        using var d = i.Encode(SKEncodedImageFormat.Png, 100); return new(new MemoryStream(d.ToArray()));
    }

    /// <summary>The sleeve in ready-made pieces, drawn once.</summary>
    private sealed record Parts(SKImage Back, SKImage Front, SKImage? Band, SKImage? Bow, SKImage? On)
    {
        public const int Side = 640;
        /// <summary>Of the sleeve's width. The window is exactly in the middle, as the disc is.</summary>
        public const float Disc = 0.92f, Window = 0.54f, Corner = 0.03f;
        private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, Parts> made = new();
        public static Parts Of(Wrapping w) { if (made.Count > 6) made.Clear(); return made.GetOrAdd(w.Code + Sticker.Text(w.Stickers), _ => Draw(w)); }

        public static SKImage Paint(double w, double h, Action<SKCanvas> draw)
        {
            using var s = SKSurface.Create(new SKImageInfo((int)w, (int)h, SKColorType.Bgra8888, SKAlphaType.Premul)); s.Canvas.Clear(); draw(s.Canvas); return s.Snapshot();
        }
        private static SKColor Mix(uint c, double white, double black) { byte M(uint v) => (byte)(((v & 255) * (1 - white) + 255 * white) * (1 - black)); return new(M(c >> 16), M(c >> 8), M(c)); }
        private static SKPaint Fade(SKPoint a, SKPoint b, params SKColor[] all) => new() { IsAntialias = true, Shader = SKShader.CreateLinearGradient(a, b, all, SKShaderTileMode.Clamp) };
        /// <summary>units: how much of the pattern goes across.</summary>
        public static void Paper(SKCanvas c, Wrapping w, float s, float units)
        {
            using (var p = Fade(new(0, 0), new(s, s), Mix(w.Color, 0.1, 0), Mix(w.Color, 0, 0.28))) c.DrawRect(0, 0, s, s, p);
            if (w.Pattern == PaperPattern.Plain) return;
            var (wide, high, path) = Wrapping.Tile(w.Pattern); using var sign = SKPath.ParseSvgPathData(path);
            using var ink = new SKPaint { IsAntialias = true, Color = (w.IsLight ? SKColors.Black : SKColors.White).WithAlpha((byte)(w.Strength * 255)) };
            c.Save(); c.Scale(s / units);
            for (var y = 0; y < units; y += high) for (var x = 0; x < units; x += wide) { c.Save(); c.Translate(x, y); c.DrawPath(sign, ink); c.Restore(); }
            c.Restore();
        }
        private static Parts Draw(Wrapping w)
        {
            const float s = Side, room = 60; var hole = SKRect.Create(s * (1 - Window) / 2, s * (1 - Window) / 2, s * Window, s * Window);
            var back = Paint(s + 2 * room, s + 2 * room, c =>
            {
                using var p = new SKPaint { IsAntialias = true, Color = Mix(w.Color, 0, 0.55), ImageFilter = SKImageFilter.CreateDropShadow(0, 20, 18, 18, SKColors.Black.WithAlpha(110)) };
                c.DrawRoundRect(SKRect.Create(room + 2, room + 2, s - 4, s - 4), s * Corner, s * Corner, p);
            });
            var front = Paint(s, s, c =>
            {
                using var sheet = new SKPath { FillType = SKPathFillType.EvenOdd }; sheet.AddRoundRect(SKRect.Create(0, 0, s, s), s * Corner, s * Corner); sheet.AddOval(hole);
                c.Save(); c.ClipPath(sheet, SKClipOperation.Intersect, true); Paper(c, w, s, 1000); c.Restore();
                // Behind the window's foil the disc lies a little deeper.
                using (var deep = new SKPaint { IsAntialias = true, Shader = SKShader.CreateRadialGradient(new(s / 2, s / 2), hole.Width / 2, [SKColors.Black.WithAlpha(0), SKColors.Black.WithAlpha(87)], [0.93f, 1], SKShaderTileMode.Clamp) }) c.DrawOval(hole, deep);
                using (var foil = new SKPaint { IsAntialias = true, Shader = SKShader.CreateLinearGradient(new(hole.Left, hole.Top), new(hole.Right, hole.Bottom), [SKColors.White.WithAlpha(61), SKColors.White.WithAlpha(8), SKColors.White.WithAlpha(0), SKColors.White.WithAlpha(31)], [0.1f, 0.42f, 0.6f, 0.95f], SKShaderTileMode.Clamp) }) c.DrawOval(hole, foil);
            });
            // What sticks on it, above the ribbon too.
            var on = w.Stickers.Count == 0 ? null : Paint(s, s, c =>
            {
                foreach (var one in w.Stickers)
                {
                    if (StickerBook.Picture(one.Kind) is not { } i) continue;
                    float d = s * one.Size / 1000, a = one.Turn * MathF.PI / 180, down = s * 0.005f;   // the light comes from above, however it is turned
                    using var p = new SKPaint { FilterQuality = SKFilterQuality.High, IsAntialias = true, ImageFilter = SKImageFilter.CreateDropShadow(MathF.Sin(a) * down, MathF.Cos(a) * down, s * 0.007f, s * 0.007f, SKColors.Black.WithAlpha(115)) };
                    c.Save(); c.Translate(s * one.X / 1000, s * one.Y / 1000); c.RotateDegrees(one.Turn); c.DrawImage(i, SKRect.Create(-d / 2, -d / 2, d, d), p); c.Restore();
                }
            });
            if (!w.Bow) return new(back, front, null, null, on);
            var gold = w.Ribbon;
            var band = Paint(s, s * 0.062, c => { using var p = Fade(new(0, 0), new(0, s * 0.062f), Mix(gold, 0, 0.18), Mix(gold, 0, 0), Mix(gold, 0, 0.18)); c.DrawRect(0, 0, s, s * 0.062f, p); });
            var bow = Paint(s * 0.32, s * 0.204, c =>
            {
                c.Scale(s * 0.32f / 104);
                using var loop = SKPath.ParseSvgPathData("M52,27.7 C37.4,1.3 6.2,-7.9 2.1,19.8 C0,51.5 35.4,47.5 52,27.7 Z"); using var tails = SKPath.ParseSvgPathData("M52,27.7 L27,66 36.4,59.4 43.7,66 Z M52,27.7 L77,66 67.6,59.4 60.3,66 Z");
                using var dark = new SKPaint { IsAntialias = true, Color = Mix(gold, 0, 0.22) }; c.DrawPath(tails, dark);
                using var light = Fade(new(2, 0), new(52, 0), Mix(gold, 0.15, 0), Mix(gold, 0, 0), Mix(gold, 0, 0.3)); c.DrawPath(loop, light); c.Save(); c.Translate(104, 0); c.Scale(-1, 1); c.DrawPath(loop, light); c.Restore();
                using var knot = new SKPaint { IsAntialias = true, Color = Mix(gold, 0.12, 0) }; c.DrawRoundRect(SKRect.Create(43, 17, 18, 21), 6, 6, knot);
            });
            return new(back, front, band, bow, on);
        }
    }
}
