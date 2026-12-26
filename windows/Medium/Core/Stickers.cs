using System.Collections.Concurrent;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using SkiaSharp;
using static Medium.Text;

namespace Medium;

/// <summary>
/// One sticker on a case. X and Y: its middle on the front, in thousandths from the top left. Size: how wide, in thousandths of the case.
/// Turn: degrees, clockwise. Its text is the same in both editions (Model/Stickers.swift): change both together.
/// </summary>
public readonly record struct Sticker
{
    public const int Most = 20, Least = 100, Largest = 1000;
    /// <summary>One of Medium's own (stickers.json), or "own-" and the name of the user's picture.</summary>
    public string Kind { get; init; }
    public int X { get; init; }
    public int Y { get; init; }
    public int Size { get; init; }
    public int Turn { get; init; }
    public bool IsOwn => Kind.StartsWith("own-", StringComparison.Ordinal);
    public Sticker(string kind, int x, int y, int size = 300, int turn = 0)
    {
        Kind = kind; X = Math.Clamp(x, 0, 1000); Y = Math.Clamp(y, 0, 1000); Size = Math.Clamp(size, Least, Largest);
        Turn = (int)Math.Round(turn - 360 * Math.Round(turn / 360.0, MidpointRounding.AwayFromZero));
    }

    public static string Text(IEnumerable<Sticker> all) => string.Join(';', all.Select(s => FormattableString.Invariant($"{s.Kind}:{s.X},{s.Y},{s.Size},{s.Turn}")));
    /// <summary>Leaves out what it does not know. own: also the user's own pictures; those of a stranger mean nothing here.</summary>
    public static List<Sticker> Read(string? text, bool own = true)
    {
        var all = new List<Sticker>();
        if (text is null) return all;
        foreach (var one in (text.Length > 4000 ? text[..4000] : text).Split(';', StringSplitOptions.RemoveEmptyEntries).Take(Most))
        {
            var p = one.Split(':', StringSplitOptions.RemoveEmptyEntries);
            if (p.Length != 2) continue;
            var n = p[1].Split(',', StringSplitOptions.RemoveEmptyEntries).Select(t => int.TryParse(t, System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var v) && Math.Abs((long)v) <= 100_000 ? v : (int?)null).ToList();
            if (n.Count != 4 || n.Contains(null) || !(StickerBook.Known(p[0]) || own && StickerBook.IsOwn(p[0]))) continue;
            all.Add(new(p[0], n[0]!.Value, n[1]!.Value, n[2]!.Value, n[3]!.Value));
        }
        return all;
    }
    /// <summary>The one sticker a design brings along, as one that can be moved.</summary>
    public static Sticker? From(CaseSticker s) => s == CaseSticker.None ? null : new(s.ToString().ToLowerInvariant(), 839, 893, 220, 11);

    /// <summary>What the user has put on this case. null: nothing of its own; an empty list: not even the sticker all others have.</summary>
    public static IReadOnlyList<Sticker>? Of(Game g) => Settings.Now.Stickers.TryGetValue(g.Id, out var t) ? Read(t) : null;
    /// <summary>What is seen on this case: its own, else those for all games. As text, null: only what the design brings along.</summary>
    public static string? Shown(Game g)
    {
        var s = Settings.Now;
        if (s.Stickers.TryGetValue(g.Id, out var mine)) return mine;
        return CaseDesign.HasOwn(g) && CaseDesign.Of(g).Sticker != CaseSticker.None ? null : s.CommonStickers;
    }
    public static IReadOnlyList<Sticker>? On(Game g) => Shown(g) is { } t ? Read(t) : null;
    public static void Set(Game g, IReadOnlyList<Sticker>? all)
    {
        // A new table instead of a changed one: pictures are drawn on other threads and look in here meanwhile.
        var s = Settings.Now; var next = new Dictionary<string, string>(s.Stickers);
        if (all is null) next.Remove(g.Id); else next[g.Id] = Text(all);
        s.Stickers = next; Settings.Save();
    }
    /// <summary>The user has thrown one of the own pictures away: it comes off every case.</summary>
    public static void Peel(string kind)
    {
        var s = Settings.Now;
        string Less(string text) => Text(Read(text).Where(t => t.Kind != kind));
        s.Stickers = s.Stickers.ToDictionary(p => p.Key, p => Less(p.Value)); s.LookStickers = s.LookStickers.ToDictionary(p => p.Key, p => Less(p.Value));
        if (s.CommonStickers is { } c) s.CommonStickers = Less(c);
        Settings.Save();
    }
}

/// <summary>Where stickers come from: Medium's own and the user's pictures.</summary>
public static class StickerBook
{
    public sealed record Part([property: JsonPropertyName("d")] string D, [property: JsonPropertyName("c")] string C);
    public sealed record One([property: JsonPropertyName("id")] string Id, [property: JsonPropertyName("de")] string De, [property: JsonPropertyName("en")] string En, [property: JsonPropertyName("parts")] List<Part> Parts) { [JsonIgnore] public string Title => L(De, En); }
    public static IReadOnlyList<One> All => all.Value;
    private static readonly Lazy<IReadOnlyList<One>> all = new(() => { using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("stickers.json"); return s is null ? [] : JsonSerializer.Deserialize<List<One>>(s) ?? []; });
    private static readonly Lazy<Dictionary<string, One>> byId = new(() => All.ToDictionary(k => k.Id));
    public static bool Known(string id) => byId.Value.ContainsKey(id);
    public static string Title(string kind) => byId.Value.TryGetValue(kind, out var k) ? k.Title : L("Eigenes Bild", "Your own picture");

    public static string Folder => Path.Combine(Paths.Home, "Stickers");
    public static bool IsOwn(string kind) => kind.Length == 20 && kind.StartsWith("own-", StringComparison.Ordinal) && kind[4..].All(char.IsAsciiHexDigitLower);
    private static string FileOf(string kind) => Path.Combine(Folder, kind[4..] + ".png");
    /// <summary>The newest first.</summary>
    public static List<string> Own()
    {
        try { return [.. new DirectoryInfo(Folder).GetFiles("*.png").OrderByDescending(f => f.CreationTimeUtc).Select(f => "own-" + Path.GetFileNameWithoutExtension(f.Name)).Where(IsOwn)]; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; }
    }

    private static IOException Unreadable => new(L("Das Bild konnte nicht gelesen werden.", "The picture could not be read."));
    /// <summary>Medium keeps a small copy, drawn anew: nothing a camera wrote into the file comes along.</summary>
    public static string Add(string path)
    {
        using var turned = Upright(path);
        var part = Filled(turned); var k = Math.Min(1f, 480f / Math.Max(part.Width, part.Height));
        using var small = SKSurface.Create(new SKImageInfo(Math.Max(1, (int)(part.Width * k)), Math.Max(1, (int)(part.Height * k)), SKColorType.Rgba8888, SKAlphaType.Premul)) ?? throw Unreadable;
        using (var p = new SKPaint { FilterQuality = SKFilterQuality.High }) small.Canvas.DrawBitmap(turned, part, new SKRect(0, 0, small.Canvas.DeviceClipBounds.Width, small.Canvas.DeviceClipBounds.Height), p);
        using var image = small.Snapshot(); using var data = image.Encode(SKEncodedImageFormat.Png, 100);
        var bytes = data.ToArray(); var kind = "own-" + Convert.ToHexString(SHA256.HashData(bytes))[..16].ToLowerInvariant();
        Directory.CreateDirectory(Folder); File.WriteAllBytes(FileOf(kind), bytes);
        return kind;
    }
    public static void Remove(string kind)
    {
        if (!IsOwn(kind)) return;
        try { File.Delete(FileOf(kind)); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("stickers", e.Message); }
        drawn.TryRemove(kind, out _);
    }
    /// <summary>As the camera held it.</summary>
    private static SKBitmap Upright(string path)
    {
        using var stream = File.OpenRead(path); using var codec = SKCodec.Create(stream) ?? throw Unreadable;
        if ((long)codec.Info.Width * codec.Info.Height > 120_000_000) throw Unreadable;
        using var raw = SKBitmap.Decode(codec) ?? throw Unreadable;
        int w = raw.Width, h = raw.Height; var o = codec.EncodedOrigin; var lies = o is SKEncodedOrigin.LeftTop or SKEncodedOrigin.RightTop or SKEncodedOrigin.RightBottom or SKEncodedOrigin.LeftBottom;
        var k = Math.Min(1f, 1400f / Math.Max(w, h));
        var made = new SKBitmap(new SKImageInfo(Math.Max(1, (int)((lies ? h : w) * k)), Math.Max(1, (int)((lies ? w : h) * k)), SKColorType.Rgba8888, SKAlphaType.Premul));
        using var c = new SKCanvas(made); using var p = new SKPaint { FilterQuality = SKFilterQuality.High };
        c.Clear(); c.Scale(k);
        SKMatrix way = o switch
        {
            SKEncodedOrigin.TopRight => new SKMatrix(-1, 0, w, 0, 1, 0, 0, 0, 1), SKEncodedOrigin.BottomRight => new(-1, 0, w, 0, -1, h, 0, 0, 1), SKEncodedOrigin.BottomLeft => new(1, 0, 0, 0, -1, h, 0, 0, 1),
            SKEncodedOrigin.LeftTop => new(0, 1, 0, 1, 0, 0, 0, 0, 1), SKEncodedOrigin.RightTop => new(0, -1, h, 1, 0, 0, 0, 0, 1), SKEncodedOrigin.RightBottom => new(0, -1, h, -1, 0, w, 0, 0, 1), SKEncodedOrigin.LeftBottom => new(0, 1, 0, -1, 0, w, 0, 0, 1),
            _ => SKMatrix.Identity
        };
        c.Concat(ref way);
        c.DrawBitmap(raw, 0, 0, p);
        return made;
    }
    /// <summary>Without empty edges.</summary>
    private static SKRectI Filled(SKBitmap b)
    {
        int x0 = b.Width, x1 = -1, y0 = b.Height, y1 = -1; var row = b.RowBytes; var all = b.GetPixelSpan();
        for (var y = 0; y < b.Height; y++) for (var x = 0; x < b.Width; x++) if (all[y * row + x * 4 + 3] > 12) { x0 = Math.Min(x0, x); x1 = Math.Max(x1, x); y0 = Math.Min(y0, y); y1 = Math.Max(y1, y); }
        return x1 < x0 ? new(0, 0, b.Width, b.Height) : new(x0, y0, x1 + 1, y1 + 1);
    }
    /// <summary>A cut-out picture keeps its shape, a photo gets round corners.</summary>
    private static bool IsClear(SKBitmap b)
    {
        var none = 0; var all = b.GetPixelSpan();
        for (var y = 0; y < b.Height; y++) for (var x = 0; x < b.Width; x++) if (all[y * b.RowBytes + x * 4 + 3] < 128) none++;
        return none > b.Width * b.Height / 50;
    }

    private static readonly ConcurrentDictionary<string, SKImage> drawn = new();
    /// <summary>Cut out with a white rim, as stickers are. A square, the same for a sticker's whole life. null: a picture that is gone.</summary>
    public static SKImage? Picture(string kind)
    {
        if (drawn.TryGetValue(kind, out var hit)) return hit;
        const int side = 512; var info = new SKImageInfo(side, side, SKColorType.Rgba8888, SKAlphaType.Premul);
        using var bare = SKSurface.Create(info); var b = bare.Canvas; b.Clear();
        if (byId.Value.TryGetValue(kind, out var k))
        {
            b.Translate(side * 0.07f, side * 0.07f); b.Scale(side * 0.86f / 256);
            foreach (var part in k.Parts)
            {
                using var shape = SKPath.ParseSvgPathData(part.D); if (shape is null) continue;
                shape.FillType = SKPathFillType.EvenOdd;
                using var p = new SKPaint { Color = SKColor.Parse(part.C), IsAntialias = true }; b.DrawPath(shape, p);
            }
        }
        else
        {
            if (!IsOwn(kind) || !File.Exists(FileOf(kind))) return null;
            using var loaded = SKBitmap.Decode(FileOf(kind)); if (loaded is null) return null;
            using var i = loaded.ColorType == SKColorType.Rgba8888 ? loaded.Copy() : loaded.Copy(SKColorType.Rgba8888);
            var f = side * 0.86f / Math.Max(i.Width, i.Height); var r = SKRect.Create((side - i.Width * f) / 2, (side - i.Height * f) / 2, i.Width * f, i.Height * f);
            if (!IsClear(i)) { var round = Math.Min(r.Width, r.Height) * 0.1f; using var shape = new SKRoundRect(r, round); b.ClipRoundRect(shape, SKClipOperation.Intersect, true); }
            using var p = new SKPaint { FilterQuality = SKFilterQuality.High, IsAntialias = true }; b.DrawBitmap(i, r, p);
        }
        using var face = bare.Snapshot(); using var all = SKSurface.Create(info); var c = all.Canvas; c.Clear();
        using (var white = new SKPaint { ColorFilter = SKColorFilter.CreateBlendMode(SKColors.White, SKBlendMode.SrcIn), IsAntialias = true })
            foreach (var r in new[] { 26f, 14f }) for (var n = 0; n < 32; n++) { var a = n / 32f * 2 * MathF.PI; c.DrawImage(face, MathF.Cos(a) * r, MathF.Sin(a) * r, white); }
        c.DrawImage(face, 0, 0);
        return drawn.GetOrAdd(kind, all.Snapshot());
    }
}
