using System.Collections.Concurrent;
using SkiaSharp;

namespace Medium;

/// <summary>
/// Finished pictures of cases and discs, drawn away from the window's thread. A frame of the covers then only
/// places pictures. The measurements are those of the Mac version (CoverStage.swift), so both look alike.
/// </summary>
public static class Cases
{
    // The picture around a cover of height 1: room for the shadow on all sides; under it, on its own, the reflection. Apart, because a case
    // hides the reflections behind it: they get cut, the shadow does not. Between the two nothing, or one would bleed into the other's edge.
    public const float Margin = 0.1f, Reflection = 0.2f, Gap = 0.006f, Below = 2 * Margin + 1 + 0.03f;
    public const float Width = 2f / 3 + 2 * Margin, Height = Below + Reflection;
    public const int Pixels = 600, Small = 150;

    private static readonly Recently<SKImage> large = new(80 << 20);
    /// <summary>As many previews as are drawn ahead, and no more.</summary>
    public const int Previews = 500;
    private static readonly Recently<SKImage> small = new(56 << 20);
    private static readonly Recently<SKImage> discs = new(24 << 20);
    private static readonly ConcurrentDictionary<string, SKColor?> tints = new();
    private static readonly ConcurrentDictionary<string, Task> busy = new();
    private static SKImage? empty;
    public static SKImage Empty => empty ??= Draw(null, false, null, 300, new(CaseDesign.Common.Style, CaseDesign.Common.Color));

    public static string Key(Game g) => $"{CaseDesign.Of(g).Code} {Art(g)}";
    private static string Art(Game g) => $"{g.SteamId} {g.Cover} {(g.SteamId is null ? g.Id : "")}";
    /// <summary>A disc is the same in every case.</summary>
    private static string DiscKey(Game g) { var d = CaseDesign.Of(g); return $"{d.Disc} {(d.Disc == DiscStyle.Colored ? d.Color : null)} {Art(g)}"; }
    public static SKImage? Ready(Game g) => large[Key(g)];
    public static SKImage? Preview(Game g) => small[Key(g)];
    public static SKImage? Disc(Game g) => discs[DiscKey(g)];
    /// <summary>Cases drawn without a picture, e.g. offline, and when: later they are worth another try.</summary>
    private static readonly ConcurrentDictionary<string, DateTime> bare = new();
    public static bool Wanting(Game g) => Ready(g) is null || bare.TryGetValue("l " + Key(g), out var t) && DateTime.UtcNow - t > TimeSpan.FromMinutes(1);
    public static void Restyle() => empty = null;
    public static void Clear() { small.Clear(); Rest(); bare.Clear(); }
    /// <summary>While a game runs. The previews stay, so no case is empty when Medium comes back.</summary>
    public static void Rest() { large.Clear(); discs.Clear(); empty = null; }

    /// <summary>One job per picture, however many ask for it.</summary>
    private static Task Once(string key, Func<Task> make) => busy.GetOrAdd(key, k => Task.Run(async () => { try { await make().ConfigureAwait(false); } finally { busy.TryRemove(k, out _); } }));

    public static Task Load(Game g, bool preview = false)
    {
        var key = Key(g); var design = CaseDesign.Of(g);
        if (preview ? small[key] is not null : !Wanting(g)) return Task.CompletedTask;
        return Once((preview ? "s " : "l ") + key, async () =>
        {
            var portrait = await Pictures.Portrait(g).ConfigureAwait(false);
            var found = await Pictures.First(portrait.Concat(await Pictures.Wide(g).ConfigureAwait(false)), preview ? 160 : 600).ConfigureAwait(false);
            using var art = found?.Picture;
            var wide = art is not null && art.Width > art.Height * 1.05;
            var made = Draw(art, wide, g.Name, preview ? Small : Pixels, design);
            var mark = (preview ? "s " : "l ") + key;
            if (art is null) bare[mark] = DateTime.UtcNow; else { bare.TryRemove(mark, out _); if (!preview && bare.TryRemove("s " + key, out _)) small.Remove(key); }
            (preview ? small : large).Add(key, made, 4L * made.Width * made.Height);
        });
    }

    public static Task LoadDisc(Game g)
    {
        var key = DiscKey(g); var design = CaseDesign.Of(g);
        if (discs[key] is not null && !(bare.TryGetValue("d " + key, out var t) && DateTime.UtcNow - t > TimeSpan.FromMinutes(1))) return Task.CompletedTask;
        return Once("d " + key, async () =>
        {
            _ = Under(design.Disc); _ = Still(design.Disc);   // drawn here, not on the window's thread when the first disc comes out
            var hero = await Pictures.First(await Pictures.Hero(g).ConfigureAwait(false), 900).ConfigureAwait(false);
            // A cover's own lettering would be cut off by the round edge and the hole: then only its colours count.
            var clean = hero is { } h && h.Picture.Width > h.Picture.Height * 2.2;
            var other = clean ? null : await Pictures.First(await Pictures.Portrait(g).ConfigureAwait(false), 300).ConfigureAwait(false);
            using var one = hero?.Picture; using var two = other?.Picture;
            var art = two ?? one;
            var made = Printed(art, clean, design.Disc, design.Color);
            if (art is null) bare["d " + key] = DateTime.UtcNow; else bare.TryRemove("d " + key, out _);
            discs.Add(key, made, 4L * made.Width * made.Height);
        });
    }

    private static SKColor Grey(float v, float a = 1) => new((byte)(v * 255), (byte)(v * 255), (byte)(v * 255), (byte)(a * 255));
    private static SKPaint Fill(SKColor c) => new() { Color = c, IsAntialias = true };
    private static SKPaint Shade(SKPoint a, SKPoint b, params (float At, float Grey, float Alpha)[] stops) => new()
    {
        IsAntialias = true, Shader = SKShader.CreateLinearGradient(a, b, [.. stops.Select(s => Grey(s.Grey, s.Alpha))], [.. stops.Select(s => s.At)], SKShaderTileMode.Clamp)
    };
    private static readonly SKPaint picture = new() { FilterQuality = SKFilterQuality.High, IsAntialias = true };
    private static SKRect Place(SKRect r, float w, float h, bool fit)
    {
        float sx = r.Width / w, sy = r.Height / h, s = fit ? Math.Min(sx, sy) : Math.Max(sx, sy);
        return SKRect.Create(r.MidX - w * s / 2, r.MidY - h * s / 2, w * s, h * s);
    }

    public static float Corner(CaseStyle s) => s switch { CaseStyle.Console => 14, CaseStyle.Jewel => 7, CaseStyle.Box => 4, CaseStyle.Metal => 10, CaseStyle.Acrylic => 12, _ => 16 };

    public static SKImage Draw(SKBitmap? art, bool wide, string? name, int height, CaseDesign design)
    {
        float h = height, w = MathF.Round(h * 2 / 3), px = h / 330;
        var all = new SKRect(0, 0, w, h);
        using var front = SKSurface.Create(new SKImageInfo((int)w, height, SKColorType.Bgra8888, SKAlphaType.Premul));
        var c = front.Canvas;
        // A blank case waits for its picture: light enough to be seen on any background.
        c.Clear(art is null && name is null ? new SKColor(104, 98, 136) : new SKColor(43, 41, 59));
        if (art is not null)
        {
            if (wide)   // the store's wide picture on a blurred copy of itself
            {
                using var tiny = Tiny(art, 12, 18);
                c.DrawBitmap(tiny, SKRect.Inflate(all, w * 0.06f, h * 0.06f), picture);
                c.DrawBitmap(art, Place(all, art.Width, art.Height, true), picture);
            }
            else c.DrawBitmap(art, Place(all, art.Width, art.Height, false), picture);
        }
        else
        {
            using (var p = Shade(new(0, 0), new(0, h), (0, 1, 0.12f), (1, 0, 0.25f))) c.DrawRect(all, p);
            if (name is not null) Lettering(c, name, all, h * 0.062f);
        }
        using (var plain = front.Snapshot()) Dress(c, design, plain, name, art is null ? null : Tint(art), w, h);
        // The fold where the front opens.
        if (!design.Spine && (design.Style is CaseStyle.Plain or CaseStyle.Console))
            using (var p = Shade(new(0, 0), new(11 * px, 0), (0, 1, 0.3f), (0.5f, 0, 0.3f), (1, 0, 0))) c.DrawRect(new SKRect(0, 0, 11 * px, h), p);
        Shine(c, design, w, h);
        using var flat = front.Snapshot();

        using var page = SKSurface.Create(new SKImageInfo((int)MathF.Ceiling(h * Width), (int)MathF.Ceiling(h * Height), SKColorType.Bgra8888, SKAlphaType.Premul));
        var s = page.Canvas;
        s.Clear();
        var face = SKRect.Create(h * Margin, h * Margin, w, h); var corner = Corner(design.Style) * px;
        using var outline = new SKRoundRect(face, corner);
        // The reflection: the lower end upside down, a little soft and without the case's bright edge. That made it a second case lying underneath.
        var strip = SKRect.Create(face.Left, h * Below, w, h * Reflection);
        var blur = MathF.Max(2, 2.6f * px);
        using (var small = SKSurface.Create(new SKImageInfo(Math.Max(1, (int)(w / blur)), Math.Max(1, (int)(h * Reflection / blur)), SKColorType.Bgra8888, SKAlphaType.Premul)))
        {
            var sc = small.Canvas; sc.Clear(); sc.Scale(1, -1); sc.DrawImage(flat, SKRect.Create(0, -h / blur, (int)(w / blur), h / blur), picture);
            using var floor = small.Snapshot();
            s.SaveLayer(strip, null); s.ClipRect(strip);
            using (var round = new SKRoundRect(SKRect.Create(strip.Left, strip.Top, w, h), corner)) s.ClipRoundRect(round, SKClipOperation.Intersect, true);
            s.DrawImage(floor, strip, picture);
            using (var fade = Shade(new(0, strip.Top), new(0, strip.Bottom), [.. Enumerable.Range(0, 9).Select(k => (k / 8f, 0f, 0.42f * (1 - k / 8f) * (1 - k / 8f)))])) { fade.BlendMode = SKBlendMode.DstIn; s.DrawPaint(fade); }
            s.Restore();
        }
        s.Save(); s.ClipRect(new SKRect(0, 0, h * Width, h * (1 + 2 * Margin)));   // the shadow keeps to its part
        using (var shadow = new SKPaint { Color = SKColors.Black, IsAntialias = true, ImageFilter = SKImageFilter.CreateDropShadow(0, 5 * px, 10 * px, 10 * px, Grey(0, 0.5f)) }) s.DrawRoundRect(outline, shadow);
        s.Restore();
        s.Save(); s.ClipRoundRect(outline, SKClipOperation.Intersect, true);
        s.DrawImage(flat, face, picture);
        // The edge catches light from above and loses it towards the floor.
        using (var edge = Shade(new(0, face.Top), new(0, face.Bottom), (0, 1, 0.36f), (0.25f, 1, 0.16f), (0.7f, 1, 0.07f), (1, 1, 0.03f))) { edge.Style = SKPaintStyle.Stroke; edge.StrokeWidth = 2 * px; s.DrawRoundRect(outline, edge); }
        s.Restore();
        return page.Snapshot();
    }

    private static SKBitmap Tiny(SKBitmap art, int w, int h)
    {
        var tiny = new SKBitmap(new SKImageInfo(w, h, SKColorType.Bgra8888, SKAlphaType.Premul));
        using var few = art.Resize(new SKImageInfo(Math.Max(w, art.Width / 16), Math.Max(h, art.Height / 16)), SKFilterQuality.High) ?? art.Copy();
        using var c = new SKCanvas(tiny);
        using var p = new SKPaint { FilterQuality = SKFilterQuality.Medium };
        c.DrawBitmap(few, Place(new SKRect(0, 0, w, h), few.Width, few.Height, false), p);
        return tiny;
    }

    private static readonly Lazy<SKTypeface> bold = new(() =>
    {
        try { using var s = Avalonia.Platform.AssetLoader.Open(new Uri("avares://Medium/Assets/Fonts/MediumText-Bold.ttf")); return SKTypeface.FromStream(s) ?? SKTypeface.Default; }
        catch (Exception e) when (e is InvalidOperationException or IOException or NullReferenceException) { return SKTypeface.Default; }
    });
    private static void Lettering(SKCanvas c, string name, SKRect r, float size)
    {
        using var p = new SKPaint { Color = SKColors.White, IsAntialias = true, TextSize = size, Typeface = bold.Value, TextAlign = SKTextAlign.Center };
        var lines = new List<string>();
        foreach (var word in name.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            if (lines.Count > 0 && p.MeasureText($"{lines[^1]} {word}") < r.Width * 0.82f) lines[^1] += " " + word; else lines.Add(word);
        if (lines.Count > 7) lines = [.. lines.Take(6), "…"];
        var y = r.MidY - (lines.Count - 1) * size * 0.6f + size * 0.35f;
        foreach (var l in lines)
        {
            var t = l;
            while (p.MeasureText(t) > r.Width * 0.88f && t.Length > 2) t = t[..^2] + "…";
            c.DrawText(t, r.MidX, y, p); y += size * 1.2f;
        }
    }

    private static SKColor Rgb(uint c, float a = 1) => new((byte)(c >> 16), (byte)(c >> 8), (byte)c, (byte)(a * 255));
    /// <summary>The rainbow of a hologram.</summary>
    public static readonly uint[] Rainbow = [0xFF7AA8, 0xFFC46B, 0xF4F58A, 0x7DF0B2, 0x74C8FF, 0xB79BFF, 0xFF7AA8];

    /// <summary>How bright the light runs over a front while its case turns.</summary>
    public static float Glint(CaseDesign d) => d.Finish switch
    {
        CaseFinish.Matte => 0, CaseFinish.Foil => 0.85f, CaseFinish.Gloss => 0.7f,
        _ => d.Style switch { CaseStyle.Plain or CaseStyle.Console => 0.4f, CaseStyle.Jewel or CaseStyle.Acrylic => 0.6f, CaseStyle.Metal => 0.5f, _ => 0.12f }
    };
    /// <summary>That light: a band in the middle of a picture three fronts wide, clear on both sides.</summary>
    public static readonly Lazy<(SKImage White, SKImage Foil)> Lights = new(() =>
    {
        static SKImage Band(bool foil)
        {
            using var s = SKSurface.Create(new SKImageInfo(384, 192, SKColorType.Bgra8888, SKAlphaType.Premul));
            s.Canvas.Clear();
            var at = Enumerable.Range(0, 41).Select(i => i / 40f).ToArray();
            var colors = at.Select(x =>
            {
                var a = MathF.Pow(MathF.Max(0, 1 - MathF.Abs(x - 0.5f) / 0.2f), 1.6f) * (foil ? 0.75f : 0.6f);
                return foil ? Rgb(Rainbow[(int)(Math.Clamp((x - 0.3f) / 0.4f, 0, 0.999f) * (Rainbow.Length - 1))], a) : Grey(1, a);
            }).ToArray();
            using var p = new SKPaint { Shader = SKShader.CreateLinearGradient(new(40, 192), new(344, 102), colors, at, SKShaderTileMode.Clamp) };
            s.Canvas.DrawRect(0, 0, 384, 192, p);
            return s.Snapshot();
        }
        return (Band(false), Band(true));
    });

    private static readonly ConcurrentDictionary<CaseSticker, SKPath?> stickers = new();
    private static SKPath? Shape(CaseSticker sticker) => stickers.GetOrAdd(sticker, k =>
    {
        if (CaseDesign.Look(k) is not { } look) return null;
        using var s = System.Reflection.Assembly.GetExecutingAssembly().GetManifestResourceStream("icon." + look.Icon);
        if (s is null) return null;
        var text = new StreamReader(s).ReadToEnd(); var from = text.IndexOf(" d=\"", StringComparison.Ordinal) + 4;
        var p = SKPath.ParseSvgPathData(text[from..text.IndexOf('"', from)]);
        if (p is not null) p.FillType = SKPathFillType.EvenOdd;
        return p;
    });

    /// <summary>The front of a case; `plain` is the bare art.</summary>
    private static void Dress(SKCanvas c, CaseDesign design, SKImage plain, string? name, SKColor? fromArt, float w, float h)
    {
        var all = new SKRect(0, 0, w, h); var style = design.Style;
        SKColor? chosen = design.Color is { } rgb ? Rgb(rgb) : null; var tint = chosen ?? fromArt ?? new SKColor(64, 77, 107);
        void Box(SKRect r, SKColor col) { using var p = Fill(col); c.DrawRect(r, p); }
        void Light(SKRect r, bool sideways, params (float, float, float)[] stops) { using var p = Shade(new(r.Left, r.Top), sideways ? new(r.Right, r.Top) : new(r.Left, r.Bottom), stops); c.DrawRect(r, p); }
        void Art(SKRect r, float corner = 0, bool line = true)
        {
            using var shape = new SKRoundRect(r, corner);
            c.Save(); c.ClipRoundRect(shape, SKClipOperation.Intersect, true);
            c.DrawImage(plain, Place(r, w, h, false), picture); c.Restore();
            if (!line) return;
            using var edge = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = h * 0.004f, Color = Grey(0, 0.35f), IsAntialias = true };
            c.DrawRoundRect(shape, edge);
        }
        bool boxed = style == CaseStyle.Box, spine = (design.Spine || boxed) && style != CaseStyle.Cartridge;
        var side = spine ? MathF.Round(w * 0.1f) : 0;   // where the front begins, right of the back
        var front = new SKRect(side, 0, w, h);
        switch (style)
        {
            case CaseStyle.Plain or CaseStyle.Box: if (side > 0) Art(front, line: false); break;
            case CaseStyle.Console:   // coloured, see-through plastic with a band on top
            {
                Box(all, tint);
                Light(all, false, (0, 1, 0.3f), (0.12f, 1, 0.05f), (1, 0, 0.3f));
                float band = h * 0.085f, rim = w * 0.035f, left = side + rim * (side > 0 ? 1 : 1.6f);
                front = new(left, band, w - rim, h - rim); Art(front, h * 0.006f);
                Box(SKRect.Create(left, band * 0.5f, w * 0.2f, h * 0.007f), Grey(1, 0.75f));
                Box(SKRect.Create(left + w * 0.23f, band * 0.5f, w * 0.06f, h * 0.007f), Grey(1, 0.4f));
                break;
            }
            case CaseStyle.Jewel:   // hinge on the left, clear plastic all around
            {
                Box(all, chosen ?? Grey(0.1f));
                float hinge = side > 0 ? side : w * 0.085f, edge = w * 0.018f;
                if (side == 0)
                {
                    Light(new SKRect(0, 0, hinge, h), true, (0, 1, 0.22f), (0.35f, 1, 0.02f), (0.7f, 1, 0.14f), (1, 0, 0.5f));
                    for (var k = 0; k < 26; k++) Box(SKRect.Create(hinge * 0.3f, h * (0.03f + 0.0365f * k), hinge * 0.34f, h * 0.012f), Grey(0, 0.45f));
                }
                front = new(hinge, edge, w - edge, h - edge); Art(front);
                Box(SKRect.Create(hinge, 0, h * 0.003f, h), Grey(1, 0.25f));
                using var tab = Fill(Grey(1, 0.3f)); foreach (var y in new[] { 0.19f, 0.73f }) c.DrawOval(SKRect.Create(w - edge * 2.4f, h * y, edge * 2, h * 0.05f), tab);
                break;
            }
            case CaseStyle.Cartridge:   // a module with grooves and a label
            {
                Box(all, chosen ?? Grey(0.56f));
                Light(all, false, (0, 1, 0.3f), (0.05f, 1, 0.08f), (0.9f, 0, 0.12f), (1, 0, 0.35f));
                // Its sides fall away: without that it looked like a sheet of paper.
                Light(all, true, (0, 1, 0.22f), (0.03f, 1, 0.04f), (0.97f, 0, 0.04f), (1, 0, 0.3f));
                for (var k = 0; k < 6; k++)
                {
                    var y = h * 0.019f + h * 0.022f * k;
                    Box(SKRect.Create(w * 0.09f, y, w * 0.82f, h * 0.009f), Grey(0, 0.34f));
                    Box(SKRect.Create(w * 0.09f, y + h * 0.009f, w * 0.82f, h * 0.004f), Grey(1, 0.22f));
                }
                front = new(w * 0.09f, h * 0.17f, w * 0.91f, h * 0.87f);
                using (var p = Fill(Grey(0, 0.28f))) c.DrawRoundRect(SKRect.Inflate(front, w * 0.016f, w * 0.016f), h * 0.022f, h * 0.022f, p);
                Art(front, h * 0.016f);
                using var arrow = new SKPath();   // where it goes in
                arrow.MoveTo(w * 0.46f, h * 0.912f); arrow.LineTo(w * 0.54f, h * 0.912f); arrow.LineTo(w * 0.5f, h * 0.944f); arrow.Close();
                using var dark = Fill(Grey(0, 0.35f)); c.DrawPath(arrow, dark);
                break;
            }
            case CaseStyle.Metal:   // brushed, the art printed on a sunken field
            {
                Box(all, chosen ?? Grey(0.62f));
                Light(all, false, (0, 1, 0.42f), (0.18f, 1, 0.06f), (0.42f, 1, 0.26f), (0.6f, 0, 0.1f), (0.82f, 1, 0.12f), (1, 0, 0.35f));
                uint grain = 7;
                for (var k = 0; k < (int)(h / 2); k++)
                {
                    grain = unchecked(grain * 1_664_525 + 1_013_904_223); var v = grain / (float)uint.MaxValue;
                    Box(SKRect.Create(0, k * 2, w, 1), Grey(v > 0.5f ? 1 : 0, MathF.Abs(v - 0.5f) * 0.16f));
                }
                var rim = w * 0.05f;
                front = new(side + rim * (side > 0 ? 0.6f : 1), rim, w - rim, h - rim);
                using (var p = Fill(Grey(0, 0.5f))) c.DrawRoundRect(SKRect.Inflate(front, h * 0.004f, h * 0.004f), h * 0.014f, h * 0.014f, p);
                Art(front, h * 0.012f);
                break;
            }
            case CaseStyle.Acrylic:   // a thick clear block, the art shining into its edges
            {
                c.DrawImage(plain, SKRect.Inflate(all, w * 0.05f, h * 0.05f), picture);
                if (chosen is { } col) Box(all, col.WithAlpha(153));
                Box(all, Grey(1, 0.3f));
                var rim = w * 0.055f;
                Light(all, false, (0, 1, 0.5f), (0.05f, 1, 0.05f), (0.95f, 1, 0.05f), (1, 0, 0.2f));
                Light(all, true, (0, 1, 0.35f), (0.07f, 1, 0.02f), (0.93f, 1, 0.02f), (1, 1, 0.3f));
                front = new(side + rim * (side > 0 ? 0.6f : 1), rim, w - rim, h - rim);
                Art(front, h * 0.01f);
                break;
            }
        }
        if (spine)
        {
            var r = new SKRect(0, 0, side, h);
            if (boxed || style is CaseStyle.Plain or CaseStyle.Acrylic) Box(r, tint);
            if (boxed) Light(r, true, (0, 0, 0.6f), (1, 0, 0.2f)); else Light(r, true, (0, 0, 0.3f), (0.3f, 1, 0.12f), (0.75f, 0, 0.05f), (1, 0, 0.4f));
            if (name is not null && h > 200)
            {
                // Readable on any colour: dark on light, white on dark; the shading above makes it darker than its colour.
                var bright = (0.3f * tint.Red + 0.59f * tint.Green + 0.11f * tint.Blue) / 255;
                using var p = new SKPaint { Color = bright > (boxed ? 0.82f : 0.66f) ? Grey(0.08f, 0.9f) : Grey(1, 0.92f), IsAntialias = true, TextSize = side * 0.5f, Typeface = bold.Value };
                var text = name;
                while (p.MeasureText(text) > h * 0.9f && text.Length > 2) text = text[..^2] + "…";
                c.Save(); c.Translate(side / 2, h * 0.05f); c.RotateDegrees(90);   // read from the top down
                c.DrawText(text, 0, side * 0.17f, p); c.Restore();
            }
            Box(SKRect.Create(side, 0, h * 0.0035f, h), Grey(boxed ? 0.93f : 1, boxed ? 0.5f : 0.22f));
        }
        if (Shape(design.Sticker) is { } sticker)
        {
            var d = w * 0.26f;
            c.Save(); c.Translate(front.Right - d * 0.62f, front.Bottom - d * 0.62f); c.RotateRadians(0.2f); c.Scale(d * 184 / 256 / 256); c.Translate(-128, -128);
            // Cut out with a white rim, as stickers are.
            using (var rim = new SKPaint { Color = SKColors.White, Style = SKPaintStyle.StrokeAndFill, StrokeWidth = 44, StrokeJoin = SKStrokeJoin.Round, IsAntialias = true, ImageFilter = SKImageFilter.CreateDropShadow(0, 6, 9, 9, Grey(0, 0.45f)) }) c.DrawPath(sticker, rim);
            using (var face = Fill(Rgb(CaseDesign.Look(design.Sticker)!.Value.Color))) c.DrawPath(sticker, face);
            c.Restore();
        }
        if (!boxed && !design.Worn) return;
        uint seed = 11;   // scuffs along the edges, on worn ones scratches too
        float Random() { seed = unchecked(seed * 1_664_525 + 1_013_904_223); return seed / (float)uint.MaxValue; }
        for (var i = 0; i < (design.Worn ? 190 : 70); i++)
        {
            float length = Random() * h * 0.03f + h * 0.004f, thin = Random() * h * (design.Worn ? 0.005f : 0.003f) + h * 0.001f;
            var col = Grey(0.95f, 0.12f + Random() * 0.3f); var edge = (int)(Random() * 3.99f); var at = Random();
            Box(edge switch { 0 => SKRect.Create(at * w, 0, length, thin), 1 => SKRect.Create(at * w, h - thin, length, thin), 2 => SKRect.Create(w - thin, at * h, thin, length), _ => SKRect.Create(boxed ? side - thin : 0, at * h, thin, length) }, col);
        }
        if (!design.Worn) return;
        using (var p = new SKPaint { Style = SKPaintStyle.Stroke, StrokeCap = SKStrokeCap.Round, IsAntialias = true })
            for (var i = 0; i < 16; i++)
            {
                float x = Random() * w, y = Random() * h, a = (Random() - 0.5f) * 1.6f + 0.8f, l = (0.03f + Random() * 0.13f) * h;
                p.Color = Grey(1, 0.05f + Random() * 0.13f); p.StrokeWidth = h * (0.0008f + Random() * 0.0014f);
                using var way = new SKPath(); way.MoveTo(x, y); way.QuadTo(x + MathF.Cos(a + 0.2f) * l / 2, y - MathF.Sin(a + 0.2f) * l / 2, x + MathF.Cos(a) * l, y - MathF.Sin(a) * l); c.DrawPath(way, p);
            }
        Light(all, false, (0, 0.35f, 0.1f), (0.3f, 0.3f, 0), (0.75f, 0.3f, 0), (1, 0.2f, 0.16f));   // dust
    }

    /// <summary>The light that always lies on a front: soft from the top left, without an edge where it ends.</summary>
    private static void Shine(SKCanvas c, CaseDesign d, float w, float h)
    {
        var all = new SKRect(0, 0, w, h);
        void Slant(params (float, float, float)[] stops) { using var p = Shade(new(0, 0), new(w * 0.94f, h * 0.7f), stops); c.DrawRect(all, p); }
        void Soft(float a) => Slant((0, 1, a), (0.15f, 1, a * 0.66f), (0.35f, 1, a * 0.27f), (0.6f, 1, a * 0.05f), (0.8f, 1, 0));
        switch (d.Finish)
        {
            case CaseFinish.Matte: break;
            case CaseFinish.Natural:
                var a = d.Style switch { CaseStyle.Plain or CaseStyle.Console => 0.13f, CaseStyle.Jewel or CaseStyle.Acrylic => 0.24f, CaseStyle.Metal => 0.1f, _ => 0 };
                if (a > 0) Soft(a);
                break;
            case CaseFinish.Gloss:
                Soft(0.2f);
                Slant((0.3f, 1, 0), (0.36f, 1, 0.17f), (0.54f, 1, 0.1f), (0.6f, 1, 0));
                Slant((0.64f, 1, 0), (0.67f, 1, 0.1f), (0.7f, 1, 0.08f), (0.73f, 1, 0));
                break;
            default:
                SKColor[] colors = [.. Rainbow[..^1].Concat(Rainbow).Select(x => Rgb(x, 0.2f))];
                using (var p = new SKPaint { BlendMode = SKBlendMode.Screen, Shader = SKShader.CreateLinearGradient(new(0, 0), new(w, h), colors, [.. colors.Select((_, i) => i / (float)(colors.Length - 1))], SKShaderTileMode.Clamp) }) c.DrawRect(all, p);
                Soft(0.16f);
                break;
        }
    }

    // MARK: Discs

    public const int DiscPixels = 560;
    public const float DiscRoom = 1.16f;   // the shadow's
    private static SKPath Ring(SKRect r)
    {
        var p = new SKPath { FillType = SKPathFillType.EvenOdd };
        p.AddOval(r); p.AddCircle(r.MidX, r.MidY, r.Width * 0.06f);
        return p;
    }

    /// <summary>Only the game's wide art, no name and no logo.</summary>
    public static SKImage Printed(SKBitmap? art, bool clean, DiscStyle style, uint? color = null)
    {
        float d = DiscPixels;
        var r = new SKRect(0, 0, d, d);
        using var surface = SKSurface.Create(new SKImageInfo(DiscPixels, DiscPixels, SKColorType.Bgra8888, SKAlphaType.Premul));
        var c = surface.Canvas; c.Clear();
        var label = SKRect.Inflate(r, -d * 0.31f, -d * 0.31f);
        c.Save();
        using (var ring = Ring(SKRect.Inflate(r, -1, -1))) c.ClipPath(ring, SKClipOperation.Intersect, true);
        if (style == DiscStyle.Vinyl)   // black with fine grooves; the art is the label in the middle
        {
            c.Clear(Grey(0.055f));
            var i = 0;
            for (var x = 0.03f; x < 0.29f; x += 0.0065f, i++)
                using (var p = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 1, IsAntialias = true, Color = Grey(1, i % 9 == 8 ? 0.02f : 0.075f) }) c.DrawOval(SKRect.Inflate(r, -d * x, -d * x), p);
            using var circle = new SKPath(); circle.AddOval(label); c.ClipPath(circle, SKClipOperation.Intersect, true);
        }
        if (style != DiscStyle.Clear) c.DrawColor(style == DiscStyle.Gold ? new SKColor(219, 171, 77) : new SKColor(41, 41, 61));
        if (art is not null)
        {
            using var p = new SKPaint { FilterQuality = SKFilterQuality.High, IsAntialias = true };
            if (style == DiscStyle.Clear) p.Color = Grey(1, 0.5f);
            if (style == DiscStyle.Gold) { p.BlendMode = SKBlendMode.Luminosity; p.Color = Grey(1, 0.6f); }
            if (clean) c.DrawBitmap(art, Place(style == DiscStyle.Vinyl ? label : r, art.Width, art.Height, false), p);
            else { using var tiny = Tiny(art, 9, 9); c.DrawBitmap(tiny, SKRect.Inflate(r, d * 0.08f, d * 0.08f), p); }
        }
        if (style == DiscStyle.Colored)   // no picture, one colour
        {
            c.DrawColor(color is { } own ? Rgb(own) : (art is null ? null : Tint(art)) ?? new SKColor(89, 77, 158));
            using var p = Shade(new(0, 0), new(d, d), (0, 1, 0.16f), (1, 0, 0.22f)); c.DrawRect(r, p);
        }
        if (style == DiscStyle.Holo)   // a rainbow with only a breath of the game's picture
        {
            SKColor[] two = [.. Rainbow[..^1].Concat(Rainbow).Select(x => Rgb(x, 0.62f))];
            using var p = new SKPaint { Shader = SKShader.CreateSweepGradient(new(d / 2, d / 2), two, [.. two.Select((_, i) => i / (float)(two.Length - 1))]) }; c.DrawRect(r, p);
        }
        c.Restore();
        if (style != DiscStyle.Vinyl)   // the bare edge and the ring around the middle that every disc has
        {
            using var p = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = d * 0.012f, IsAntialias = true, Color = Grey(0.9f, 0.5f) };
            c.DrawOval(SKRect.Inflate(r, -d * 0.008f, -d * 0.008f), p);
            p.StrokeWidth = 1.5f; p.Color = Grey(1, 0.35f); c.DrawOval(SKRect.Inflate(r, -d * 0.33f, -d * 0.33f), p);
        }
        return surface.Snapshot();
    }

    private static readonly ConcurrentDictionary<DiscStyle, (SKImage Base, SKImage Sheen)> still = new();
    /// <summary>Shadow below and light above a disc: they stand still while it turns.</summary>
    public static (SKImage Base, SKImage Sheen) Still(DiscStyle style) => still.GetOrAdd(style, s =>
    {
        float d = DiscPixels, side = d * DiscRoom;
        using var below = SKSurface.Create(new SKImageInfo((int)side, (int)side, SKColorType.Bgra8888, SKAlphaType.Premul));
        below.Canvas.Clear();
        using (var ring = Ring(SKRect.Create((side - d) / 2 + 2, (side - d) / 2 + 2, d - 4, d - 4)))
        using (var p = new SKPaint { IsAntialias = true, Color = s == DiscStyle.Clear ? Grey(0.85f, 0.3f) : Grey(0.4f), ImageFilter = SKImageFilter.CreateDropShadow(0, 10, 13, 13, Grey(0, 0.55f)) }) below.Canvas.DrawPath(ring, p);
        using var above = SKSurface.Create(new SKImageInfo(DiscPixels, DiscPixels, SKColorType.Bgra8888, SKAlphaType.Premul));
        var c = above.Canvas; c.Clear();
        using (var ring = Ring(SKRect.Create(1, 1, d - 2, d - 2))) c.ClipPath(ring, SKClipOperation.Intersect, true);
        float[] light = s == DiscStyle.Vinyl ? [0.2f, 0, 0.05f, 0, 0.18f, 0, 0.05f, 0, 0.2f] : [0.45f, 0.03f, 0.18f, 0, 0.4f, 0.03f, 0.2f, 0, 0.45f];
        using (var p = new SKPaint { IsAntialias = true, Shader = SKShader.CreateSweepGradient(new(d / 2, d / 2), [.. light.Select(a => Grey(1, a))], [.. light.Select((_, i) => i / (float)(light.Length - 1))], SKMatrix.CreateRotationDegrees(90, d / 2, d / 2)) }) c.DrawRect(0, 0, d, d, p);
        if (s != DiscStyle.Vinyl)
        {
            using var hub = Fill(Grey(0.92f, 0.75f)); c.DrawCircle(d / 2, d / 2, d * 0.14f, hub);
            using var line = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 2, IsAntialias = true, Color = Grey(1, 0.6f) }; c.DrawCircle(d / 2, d / 2, d * 0.14f, line);
        }
        return (below.Snapshot(), above.Snapshot());
    });

    private static readonly ConcurrentDictionary<DiscStyle, SKImage> under = new();
    /// <summary>The side that is read: a mirror with the colours of light in it. A record has grooves on both sides.</summary>
    public static SKImage Under(DiscStyle style) => under.GetOrAdd(style, s =>
    {
        float d = DiscPixels, m = d / 2;
        using var surface = SKSurface.Create(new SKImageInfo(DiscPixels, DiscPixels, SKColorType.Bgra8888, SKAlphaType.Premul));
        var c = surface.Canvas; c.Clear();
        using (var ring = Ring(SKRect.Create(1, 1, d - 2, d - 2))) c.ClipPath(ring, SKClipOperation.Intersect, true);
        if (s == DiscStyle.Vinyl)
        {
            c.DrawColor(Grey(0.055f));
            using var groove = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 1, IsAntialias = true };
            for (float x = 0.03f; x < 0.32f; x += 0.0065f) { groove.Color = Grey(1, 0.075f); c.DrawCircle(m, m, m - d * x, groove); }
            using var label = Fill(new SKColor(58, 54, 66)); c.DrawCircle(m, m, d * 0.17f, label);
            return surface.Snapshot();
        }
        var (light, dark, alpha) = s switch { DiscStyle.Gold => (new SKColor(250, 218, 140), new SKColor(150, 104, 36), (byte)255), DiscStyle.Clear => (new SKColor(214, 224, 236), new SKColor(120, 134, 156), (byte)150), _ => (new SKColor(228, 231, 238), new SKColor(118, 122, 138), (byte)255) };
        using (var metal = new SKPaint { IsAntialias = true, Shader = SKShader.CreateSweepGradient(new(m, m), [light, dark, light, dark, light, dark, light], [0, 0.13f, 0.27f, 0.5f, 0.63f, 0.8f, 1]), Color = SKColors.White.WithAlpha(alpha) }) c.DrawRect(0, 0, d, d, metal);
        // Light splits into its colours in two bows that face each other.
        SKColor[] bow = [SKColors.Transparent, new(255, 70, 90, 150), new(255, 190, 60, 150), new(90, 235, 130, 140), new(60, 180, 255, 150), new(170, 90, 255, 150), SKColors.Transparent];
        foreach (var turn in new[] { 20f, 200f })
            using (var p = new SKPaint { IsAntialias = true, BlendMode = SKBlendMode.SoftLight, Shader = SKShader.CreateSweepGradient(new(m, m), bow, [0, 0.05f, 0.1f, 0.15f, 0.2f, 0.25f, 0.31f], SKMatrix.CreateRotationDegrees(turn, m, m)) }) { c.DrawRect(0, 0, d, d, p); p.BlendMode = SKBlendMode.SrcOver; p.Color = SKColors.White.WithAlpha(110); c.DrawRect(0, 0, d, d, p); }
        using (var fine = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 0.8f, IsAntialias = true, Color = Grey(1, 0.09f) }) for (var r = d * 0.21f; r < m; r += 4.5f) c.DrawCircle(m, m, r, fine);
        using (var hub = Fill(Grey(0.9f, 0.55f))) c.DrawCircle(m, m, d * 0.17f, hub);
        using (var edge = new SKPaint { Style = SKPaintStyle.Stroke, StrokeWidth = 2, IsAntialias = true, Color = Grey(1, 0.6f) }) { c.DrawCircle(m, m, d * 0.17f, edge); c.DrawCircle(m, m, m - 3, edge); }
        return surface.Snapshot();
    });

    // MARK: Colours

    /// <summary>The most vivid hue that covers a good part of the picture, dark enough for white text; null for grey art.</summary>
    public static SKColor? Tint(SKBitmap art)
    {
        using var few = art.Resize(new SKImageInfo(32, 16, SKColorType.Bgra8888, SKAlphaType.Premul), SKFilterQuality.Medium);
        if (few is null) return null;
        var bins = new (double Weight, double R, double G, double B)[12];
        double total = 0;
        foreach (var p in few.Pixels)
        {
            double r = p.Red / 255.0, g = p.Green / 255.0, b = p.Blue / 255.0, max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b));
            if (max <= 0.2) continue;
            var weight = (max - min) / max * ((max - min) / max) * max;
            if (weight <= 0.02) continue;
            var hue = max == r ? (g - b) / (max - min) : max == g ? 2 + (b - r) / (max - min) : 4 + (r - g) / (max - min);
            var i = Math.Min((int)((hue < 0 ? hue + 6 : hue) / 6 * 12), 11);
            bins[i] = (bins[i].Weight + weight, bins[i].R + r * weight, bins[i].G + g * weight, bins[i].B + b * weight);
            total += weight;
        }
        var best = bins.MaxBy(b => b.Weight);
        if (total <= 4 || best.Weight <= 0) return null;
        new SKColor((byte)(best.R / best.Weight * 255), (byte)(best.G / best.Weight * 255), (byte)(best.B / best.Weight * 255)).ToHsv(out var h, out var s, out var v);
        s = Math.Clamp(s, 50, 85); v = Math.Clamp(v, 55, 68);
        while (v > 35 && Luminance(SKColor.FromHsv(h, s, v)) > 0.2) v -= 2;
        return SKColor.FromHsv(h, s, v);
    }
    public static double Luminance(SKColor c)
    {
        static double L(byte b) { var v = b / 255.0; return v <= 0.04045 ? v / 12.92 : Math.Pow((v + 0.055) / 1.055, 2.4); }
        return 0.2126 * L(c.Red) + 0.7152 * L(c.Green) + 0.0722 * L(c.Blue);
    }

    /// <summary>The soft colours behind the pages. Light spots get darker: white words must stay readable on white art.</summary>
    public static SKBitmap Blurred(SKBitmap art)
    {
        const int w = 120;
        var h = Math.Max(20, art.Height * w / art.Width);
        using var few = art.Resize(new SKImageInfo(w, h, SKColorType.Bgra8888, SKAlphaType.Premul), SKFilterQuality.High) ?? art.Copy();
        var soft = new SKBitmap(new SKImageInfo(w, h, SKColorType.Bgra8888, SKAlphaType.Premul));
        using (var c = new SKCanvas(soft))
        using (var p = new SKPaint { ImageFilter = SKImageFilter.CreateBlur(7, 7, SKShaderTileMode.Clamp) }) { c.Clear(SKColors.Black); c.DrawBitmap(few, 0, 0, p); }
        soft.Pixels = [.. soft.Pixels.Select(p =>
        {
            var light = (0.2126 * p.Red + 0.7152 * p.Green + 0.0722 * p.Blue) / 255;
            if (light <= 0.32) return p;
            var f = (0.32 + (light - 0.32) * 0.2) / light;
            return new SKColor((byte)(p.Red * f), (byte)(p.Green * f), (byte)(p.Blue * f));
        })];
        return soft;
    }
}
