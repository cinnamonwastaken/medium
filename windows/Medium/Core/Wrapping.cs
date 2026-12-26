using System.Globalization;
using static Medium.Text;

namespace Medium;

public enum PaperPattern { Plain, Play, Dots, Stripes, Hearts, Sparkles, Checks }

/// <summary>
/// What a disc for a friend is packed in: paper, a pattern, a ribbon and stickers. Its text is the same in both editions
/// (Model/Wrapping.swift) and on the web page (docs/open): change all three together, and never use a word for something else.
/// </summary>
public sealed record Wrapping(uint Color, PaperPattern Pattern = PaperPattern.Plain, bool Bow = false)
{
    public IReadOnlyList<Sticker> Stickers { get; init; } = [];
    public static readonly uint[] Colors = [0x5B45D6, 0x2F6BDE, 0x1FA3A3, 0x3FA35B, 0xE9BD3C, 0xE8772E, 0xC9343A, 0xDB5A9B, 0x9A45C9, 0xF2F2F0, 0x3B3B45];

    public static string Title(PaperPattern p) => p switch
    {
        PaperPattern.Plain => L("Ohne Muster", "No Pattern"), PaperPattern.Play => L("Play-Zeichen", "Play Signs"), PaperPattern.Dots => L("Punkte", "Dots"), PaperPattern.Stripes => L("Streifen", "Stripes"),
        PaperPattern.Hearts => L("Herzen", "Hearts"), PaperPattern.Sparkles => L("Funken", "Sparkles"), _ => L("Karos", "Checks")
    };
    /// <summary>One tile of the pattern on a sleeve that is 1000 wide.</summary>
    public static (int Wide, int High, string Path) Tile(PaperPattern p) => p switch
    {
        PaperPattern.Play => (125, 200, "M11.1,36.6L48.8,44.3L22.9,72.7ZM73.6,136.6L111.3,144.3L85.4,172.7Z"),
        PaperPattern.Dots => (100, 100, "M37,25A12,12 0 1 1 13,25A12,12 0 1 1 37,25ZM87,75A12,12 0 1 1 63,75A12,12 0 1 1 87,75Z"),
        PaperPattern.Stripes => (100, 100, "M0,50L50,0L100,0L0,100ZM100,50L100,100L50,100Z"),
        PaperPattern.Hearts => (125, 200, "M31,70C-3,45 11,22 31,38C51,22 65,45 31,70ZM94,170C60,145 74,122 94,138C114,122 128,145 94,170Z"),
        PaperPattern.Sparkles => (125, 200, "M31,24Q35,46 57,50Q35,54 31,76Q27,54 5,50Q27,46 31,24ZM94,136Q96,148 108,150Q96,152 94,164Q92,152 80,150Q92,148 94,136Z"),
        PaperPattern.Checks => (100, 100, "M0,0L50,0L50,50L0,50ZM50,50L100,50L100,100L50,100Z"),
        _ => (1000, 1000, "")
    };
    /// <summary>Large areas are quieter than small signs.</summary>
    public double Strength => (Pattern is PaperPattern.Stripes or PaperPattern.Checks ? 0.09 : 0.18) * (IsLight ? 0.6 : 1);

    /// <summary>Light paper gets dark signs, golden paper no golden ribbon.</summary>
    public bool IsLight => (Color >> 16 & 255) * 0.3 + (Color >> 8 & 255) * 0.59 + (Color & 255) * 0.11 > 200;
    public uint Ribbon => Color is 0xE9BD3C or 0xF2F2F0 or 0xE8772E ? 0xC9343Au : 0xE9BD3Cu;

    public string Code => $"W1-{Color:X6}-{Pattern.ToString().ToLowerInvariant()}-{(Bow ? "bow" : "nobow")}";
    public static Wrapping? Read(string? code, string? stickers = null)
    {
        var w = (code ?? "").Split('-');
        if (w.Length != 4 || w[0] != "W1" || w[1].Length != 6 || !w[1].All(char.IsAsciiHexDigit) || w[3] is not ("bow" or "nobow")) return null;
        PaperPattern? p = null; foreach (var one in Enum.GetValues<PaperPattern>()) if (one.ToString().ToLowerInvariant() == w[2]) p = one;
        return p is null ? null : new(uint.Parse(w[1], NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture), p.Value, w[3] == "bow") { Stickers = Sticker.Read(stickers, false) };
    }

    public static Wrapping Surprise()
    {
        var kinds = StickerBook.All.Select(k => k.Id).ToArray(); Random.Shared.Shuffle(kinds);
        return new(Colors[Random.Shared.Next(Colors.Length)], (PaperPattern)Random.Shared.Next(7), Random.Shared.Next(2) == 0) { Stickers = Corners([.. kinds.Take(Random.Shared.Next(2, 5))]) };
    }
    /// <summary>Around the window, a little askew.</summary>
    public static List<Sticker> Corners(params string[] kinds)
    {
        (int X, int Y, int Size, int Turn)[] at = [(155, 835, 230, -12), (850, 820, 200, 10), (860, 330, 150, 14), (130, 560, 130, -8)];
        return [.. kinds.Zip(at, (k, a) => new Sticker(k, a.X, a.Y, a.Size, a.Turn))];
    }

    // The last one stays for the next disc
    public void Keep() { Settings.Now.Wrapping = Code; Settings.Now.WrappingStickers = Sticker.Text(Stickers); Settings.Save(); }
    public static Wrapping? Kept => Read(Settings.Now.Wrapping, Settings.Now.WrappingStickers);
}
