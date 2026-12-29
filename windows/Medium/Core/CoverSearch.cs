using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using SkiaSharp;

namespace Medium;

/// <summary>A front that was found on the net.</summary>
public sealed record FoundCover(string Title, string Source, int? SteamId, string? Picture)
{
    public string Id => $"{Source} {SteamId} {Picture}";
}

/// <summary>
/// A front for a game that has none, or a nicer one: Steam and Wikipedia are asked for its name, and only when somebody asks for it.
/// The same rules stand in launcher/Sources/Medium/Model/CoverSearch.swift: change both together.
/// </summary>
public static partial class CoverSearch
{
    private const string Steam = "Steam", Wiki = "Wikipedia";

    /// <summary>Answered: at least one of the two could be reached.</summary>
    public static async Task<(IReadOnlyList<FoundCover> Found, bool Answered)> Find(string name)
    {
        name = name.Trim();
        if (Words(name).Count == 0) return ([], true);
        var shop = Web.Json(Web.Query("https://store.steampowered.com/api/storesearch/", ("term", name), ("l", "english"), ("cc", Web.Country)), 12); var wiki = Articles(name);
        await Task.WhenAll(shop, wiki).ConfigureAwait(false);
        return (Rank([.. ParseShop(shop.Result), .. wiki.Result ?? []], name), shop.Result is not null || wiki.Result is not null);
    }

    // Which ones fit

    private static readonly HashSet<string> small = ["the", "a", "of", "and", "video", "game"];
    public static HashSet<string> Words(string s)
    {
        var plain = new StringBuilder();
        foreach (var ch in s.Replace("'", "").Replace("’", "").Normalize(NormalizationForm.FormD))
            if (CharUnicodeInfo.GetUnicodeCategory(ch) != UnicodeCategory.NonSpacingMark) plain.Append(char.IsLetterOrDigit(ch) ? char.ToLowerInvariant(ch) : ' ');
        return [.. plain.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries).Where(w => !small.Contains(w))];
    }
    /// <summary>How much two names share: 1 is the same, 0 nothing.</summary>
    public static double Likeness(string a, string b)
    {
        HashSet<string> x = Words(a), y = Words(b);
        return x.Count == 0 || y.Count == 0 ? 0 : x.Intersect(y).Count() / (double)x.Union(y).Count();
    }
    /// <summary>The closest names first; what shares next to nothing is left out.</summary>
    public static IReadOnlyList<FoundCover> Rank(IEnumerable<FoundCover> all, string name) =>
        [.. all.DistinctBy(f => f.Id).Select(f => (One: f, Like: Likeness(f.Title, name))).Where(f => f.Like >= 0.25).OrderByDescending(f => f.Like).Take(12).Select(f => f.One)];

    public static IEnumerable<FoundCover> ParseShop(JsonNode? root) => root.At("items").List()
        .Where(i => i.At("id").Int() is not null && i.At("name").Str() is { Length: > 0 } n && !n.Contains("soundtrack", StringComparison.OrdinalIgnoreCase) && (i.At("type").Str() ?? "app") == "app"
            && !i.At("content_descriptorids").List().Any(d => d.Int() == 3))
        .Select(i => new FoundCover(i.At("name").Str()!, Steam, (int)i.At("id").Int()!, null));

    // Wikipedia

    private static Task<JsonNode?> Ask(params (string, string)[] query) => Web.Json(Web.Query("https://en.wikipedia.org/w/api.php", [("action", "query"), ("format", "json"), ("formatversion", "2"), .. query]), 12);
    private static async Task<IReadOnlyList<FoundCover>?> Articles(string name)
    {
        var root = await Ask(("generator", "search"), ("gsrsearch", name + " video game"), ("gsrlimit", "8"), ("gsrnamespace", "0"), ("prop", "pageimages|description"), ("piprop", "thumbnail"), ("pithumbsize", "600"), ("pilicense", "any")).ConfigureAwait(false);
        if (root is null) return null;
        var (found, bare) = Parse(root);
        // Some articles name no picture of their own, but hold the game's logo.
        if (found.Any(f => Likeness(f.Title, name) == 1) || bare.FirstOrDefault(b => Likeness(b, name) == 1) is not { } title) return found;
        var more = await Ask(("titles", title), ("generator", "images"), ("gimlimit", "50"), ("prop", "imageinfo"), ("iiprop", "url|size|mime"), ("iiurlwidth", "600")).ConfigureAwait(false);
        return [.. ParseFiles(more, title), .. found];
    }
    [GeneratedRegex(@" \([^)]*\)$")] private static partial Regex Bracket();
    private static string Plain(string title) => Bracket().Replace(title, "");
    /// <summary>Only Wikimedia's own servers, whatever the answer says.</summary>
    private static string? Address(string? s) => s is not null && Uri.TryCreate(s, UriKind.Absolute, out var u) && u.Scheme == "https" && (u.Host == "wikimedia.org" || u.Host.EndsWith(".wikimedia.org", StringComparison.Ordinal)) ? s : null;
    private static readonly string[] others = ["character", "location", "list", "compan", "develop", "publisher", "museum", "board game", "tournament", "event", "soundtrack", "topics"];
    /// <summary>Articles about games with a picture, and the names of those without one.</summary>
    public static (List<FoundCover> Found, List<string> Bare) Parse(JsonNode? root)
    {
        List<FoundCover> found = []; List<string> bare = [];
        foreach (var p in root.At("query", "pages").List().OrderBy(p => p.At("index").Int() ?? 99))
        {
            if (p.At("title").Str() is not { } title || p.At("description").Str()?.ToLowerInvariant() is not { } what || !what.Contains("game") || title.StartsWith("List of", StringComparison.Ordinal)
                || !what.Contains("developed by") && others.Any(what.Contains)) continue;
            if (Address(p.At("thumbnail", "source").Str()) is { } a && p.At("thumbnail", "width").Int() >= 150) found.Add(new(Plain(title), Wiki, null, a)); else bare.Add(title);
        }
        return (found, bare);
    }
    private static readonly string[] kinds = ["cover", "logo", "box", "key art", "poster"];
    /// <summary>Files of one article: the game's own cover or logo, not the ones of Wikipedia's sister projects.</summary>
    public static IEnumerable<FoundCover> ParseFiles(JsonNode? root, string title)
    {
        var key = Words(Plain(title)).OrderByDescending(w => w.Length).FirstOrDefault() ?? title.ToLowerInvariant();
        return root.At("query", "pages").List().Select(p => (File: p.At("title").Str()?.ToLowerInvariant() ?? "", Info: p.At("imageinfo").List().FirstOrDefault()))
            .Where(p => p.File.Contains(key) && kinds.Any(p.File.Contains) && p.Info.At("mime").Str()?.StartsWith("image/", StringComparison.Ordinal) == true)
            .Select(p => Address(p.Info.At("thumburl").Str())).OfType<string>().Take(3).Select(a => new FoundCover(Plain(title), Wiki, null, a));
    }

    // The picture

    /// <summary>Upright as a front has to be. What is wide, or a logo, gets a background of its own colour.</summary>
    public static async Task<SKBitmap?> Picture(FoundCover f)
    {
        string[] places = f.SteamId is { } id ? [.. await SteamArt.Portrait(id).ConfigureAwait(false), .. await SteamArt.Header(id).ConfigureAwait(false)] : f.Picture is { } p ? [p] : [];
        if (await Pictures.First(places, 1200).ConfigureAwait(false) is not { } got) return null;
        var made = Upright(got.Picture);
        if (made != got.Picture) got.Picture.Dispose();
        return made;
    }
    public static SKBitmap Upright(SKBitmap art)
    {
        var (color, light, clear) = Look(art);
        if (art.Height >= art.Width * 1.2 && !clear) return art;
        const float W = 600, H = 900;
        var made = new SKBitmap(new SKImageInfo((int)W, (int)H, SKColorType.Bgra8888, SKAlphaType.Premul));
        using var c = new SKCanvas(made);
        // A dark logo stands on a light ground, a light one on a dark ground.
        SKColor Shade(double k)
        {
            byte M(double v) => (byte)(Math.Clamp(clear && light < 0.3 ? 1 - (1 - v) * k * 0.55 : v * k + 0.03, 0, 1) * 255);
            return new(M(color[0]), M(color[1]), M(color[2]));
        }
        using var ground = new SKPaint { Shader = SKShader.CreateLinearGradient(new(0, 0), new(0, H), [Shade(0.55), Shade(0.2)], SKShaderTileMode.Clamp) };
        c.DrawRect(0, 0, W, H, ground);
        float k = Math.Min(W * (clear ? 0.8f : 1) / art.Width, H * 0.8f / art.Height), w = art.Width * k, h = art.Height * k;
        using var fine = new SKPaint { IsAntialias = true, FilterQuality = SKFilterQuality.High };
        c.DrawBitmap(art, SKRect.Create((W - w) / 2, (H - h) / 2, w, h), fine);
        return made;
    }
    /// <summary>Its main colour, how light it is, and whether one can look through it.</summary>
    public static (double[] Color, double Light, bool Clear) Look(SKBitmap art)
    {
        const int n = 32;
        using var tiny = new SKBitmap(new SKImageInfo(n, n, SKColorType.Bgra8888, SKAlphaType.Premul)); using (var c = new SKCanvas(tiny)) { using var fine = new SKPaint { FilterQuality = SKFilterQuality.Medium }; c.Clear(); c.DrawBitmap(art, new SKRect(0, 0, n, n), fine); }
        double[] sum = [0, 0, 0]; double weight = 0, light = 0; int seen = 0, holes = 0;
        for (var i = 0; i < n * n; i++)
        {
            var p = tiny.GetPixel(i % n, i / n);
            if (p.Alpha < 128) { holes++; continue; }
            double r = p.Red / 255.0, g = p.Green / 255.0, b = p.Blue / 255.0, v = 0.05 + Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));   // colourful parts count more
            sum[0] += r * v; sum[1] += g * v; sum[2] += b * v; weight += v; light += r * 0.21 + g * 0.72 + b * 0.07; seen++;
        }
        return seen == 0 ? ([0.4, 0.38, 0.55], 0.5, true) : ([.. sum.Select(s => s / weight)], light / seen, holes > n * n / 12);
    }
}
