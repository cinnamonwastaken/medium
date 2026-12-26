using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using static Medium.Text;

namespace Medium;

public enum ParcelKind { Game, List, Look, Gift }
/// <summary>Id: Steam's number, where the game has one.</summary>
public sealed record ParcelItem([property: JsonPropertyName("id")] int? Id, [property: JsonPropertyName("name")] string Name);

/// <summary>
/// What one person with Medium gives to another: a game, a collection, a look, or a case made for a friend's game. It travels as a link
/// or a small file in any chat. The link holds everything behind its #, which no browser sends to the page's server. The text is the Mac edition's (Model/Parcel.swift): change both together.
/// What arrives comes from a stranger: read with limits, never trusted.
/// </summary>
public sealed record Parcel(ParcelKind Kind)
{
    public string Title { get; init; } = "";
    public string From { get; init; } = "";
    public string Note { get; init; } = "";
    public IReadOnlyList<ParcelItem> Games { get; init; } = [];
    public CaseDesign? Design { get; init; }
    public ShelfLook? Shelf { get; init; }
    /// <summary>On a case made for a friend; never the user's own pictures, they are too large for a link.</summary>
    public IReadOnlyList<Sticker>? Stickers { get; init; }
    /// <summary>The paper it comes in; null: from a Medium that did not ask.</summary>
    public Wrapping? Wrapping { get; init; }
    /// <summary>How it arrives. Discs from before 1.3 say nothing about it: their paper follows from the case or the name, a gift has its bow.</summary>
    public Wrapping Paper => Wrapping ?? new(Wrap, Kind == ParcelKind.Gift ? PaperPattern.Play : PaperPattern.Plain, Kind == ParcelKind.Gift);
    /// <summary>The first proposal for a new one.</summary>
    public Wrapping Proposal => Medium.Wrapping.Kept ?? Paper with { Stickers = Medium.Wrapping.Corners(Kind == ParcelKind.Gift ? "heart" : "pad", "star") };

    public const string Prefix = "MEDIUM1-";
    public const int MostGames = 200, LongNote = 240, LongName = 40, LongGame = 100;
    public const int MostText = 40_000;
    private const int MostBytes = 200_000;
    /// <summary>Shows the sleeve and hands it to Medium (docs/open).</summary>
    public const string Page = "https://cinnamonwastaken.github.io/medium/open/";

    private sealed class Wire
    {
        [JsonPropertyName("kind")] public string? Kind { get; set; }
        [JsonPropertyName("title")] public string? Title { get; set; }
        [JsonPropertyName("from")] public string? From { get; set; }
        [JsonPropertyName("note")] public string? Note { get; set; }
        [JsonPropertyName("design")] public string? Design { get; set; }
        [JsonPropertyName("shelf")] public string? Shelf { get; set; }
        [JsonPropertyName("stickers")] public string? Stickers { get; set; }
        /// <summary>The paper, and what sticks on it.</summary>
        [JsonPropertyName("wrap")] public string? Wrap { get; set; }
        [JsonPropertyName("on")] public string? On { get; set; }
        [JsonPropertyName("games")] public List<WireItem?>? Games { get; set; }
    }
    private sealed class WireItem { [JsonPropertyName("id")] public long? Id { get; set; } [JsonPropertyName("name")] public string? Name { get; set; } }
    private static readonly JsonSerializerOptions brief = new() { DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    public string Code
    {
        get
        {
            static string? Some(string s, int most) => Clean(s, most) is { Length: > 0 } t ? t : null;
            var on = Wrapping?.Stickers.Where(s => !s.IsOwn).ToList();
            var w = new Wire { Wrap = Wrapping?.Code, On = on is { Count: > 0 } ? Sticker.Text(on) : null, Kind = Kind.ToString().ToLowerInvariant(), Title = Some(Title, LongName), From = Some(From, LongName), Note = Some(Note, LongNote), Design = Design?.Code, Shelf = Shelf?.Code, Stickers = Stickers is null ? null : Sticker.Text(Stickers.Where(s => !s.IsOwn)),
                Games = Games.Count == 0 ? null : [.. Games.Take(MostGames).Select(g => new WireItem { Id = g.Id, Name = Clean(g.Name, LongGame) })] };
            using var small = new MemoryStream();
            using (var z = new DeflateStream(small, CompressionLevel.SmallestSize, true)) JsonSerializer.Serialize(z, w, brief);
            return Prefix + Convert.ToBase64String(small.ToArray()).TrimEnd('=').Replace('+', '-').Replace('/', '_');   // the kind that is safe in a link
        }
    }

    /// <summary>Finds the code anywhere in what was pasted, a whole chat message too. Broken: there is one, but not all of it.</summary>
    public static Parcel? Read(string? text, out bool broken)
    {
        broken = false;
        if (text is null || text.Length > MostText) return null;
        var at = text.IndexOf(Prefix, StringComparison.Ordinal);
        // The short code of a single design is a look as well.
        if (at < 0) return text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Select(CaseDesign.Read).OfType<CaseDesign>().FirstOrDefault() is { } d ? new(ParcelKind.Look) { Design = d } : null;
        broken = true;
        var code = new string([.. text.Skip(at + Prefix.Length).TakeWhile(c => char.IsAsciiLetterOrDigit(c) || c is '+' or '/' or '-' or '_')]).Replace('-', '+').Replace('_', '/');
        try
        {
            using var z = new DeflateStream(new MemoryStream(Convert.FromBase64String(code + new string('=', (4 - code.Length % 4) % 4))), CompressionMode.Decompress);
            var plain = new byte[MostBytes + 1]; var got = z.ReadAtLeast(plain, plain.Length, false);
            if (got > MostBytes || JsonSerializer.Deserialize<Wire>(plain.AsSpan(0, got)) is not { } w) return null;
            ParcelKind? kind = w.Kind switch { "game" => ParcelKind.Game, "list" => ParcelKind.List, "look" => ParcelKind.Look, "gift" => ParcelKind.Gift, _ => null };
            if (kind is null) return null;
            var p = new Parcel(kind.Value)
            {
                Title = Clean(w.Title, LongName), From = Clean(w.From, LongName), Note = Clean(w.Note, LongNote), Design = CaseDesign.Read(w.Design), Shelf = w.Shelf is null ? null : ShelfLook.Read(w.Shelf), Stickers = kind == ParcelKind.Gift && w.Stickers is not null ? Sticker.Read(w.Stickers, false) : null, Wrapping = Medium.Wrapping.Read(w.Wrap, w.On),
                Games = [.. (w.Games ?? []).Take(MostGames).OfType<WireItem>().Select(g => new ParcelItem(g.Id is > 0 and <= int.MaxValue ? (int)g.Id : null, Clean(g.Name, LongGame))).Where(g => g.Name != "").Distinct()]
            };
            var whole = p.Kind switch { ParcelKind.Game => p.Games.Count == 1, ParcelKind.List => p.Games.Count > 0 && p.Title != "", ParcelKind.Look => p.Design is not null, _ => p.Games.Count == 1 && p.Design is not null };
            if (!whole) return null;
            broken = false; return p;
        }
        catch (Exception e) when (e is FormatException or InvalidDataException or JsonException or IOException) { return null; }
    }

    /// <summary>One line without anything that could turn or hide text.</summary>
    public static string Clean(string? s, int most)
    {
        var plain = new StringBuilder();
        foreach (var r in (s ?? "").EnumerateRunes())
        {
            if (r.Value is >= 0x202A and <= 0x202E or >= 0x2066 and <= 0x2069) continue;
            if (Rune.GetUnicodeCategory(r) is UnicodeCategory.Control or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator) plain.Append(' '); else plain.Append(r.ToString());
        }
        var one = new StringInfo(string.Join(' ', plain.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries)));
        return (one.LengthInTextElements > most ? one.SubstringByTextElements(0, most) : one.String).Trim();
    }

    /// <summary>Browsers on Windows hand no longer links to a program, and chats cut them.</summary>
    public bool FitsLink => Code.Length <= 1800;
    /// <summary>What goes into the chat: a line for people, then the link.</summary>
    public string Message => $"{Line}\n{Page}#{Code}";
    public string FileText => $"{Line}\n{Code}\n";
    /// <summary>Without anything a file system minds.</summary>
    public string FileName
    {
        get
        {
            var name = Title != "" ? Title : Games.Count > 0 ? Games[0].Name : "";
            var plain = Clean(new string([.. name.Select(c => char.IsLetterOrDigit(c) || " -_'’&".Contains(c) ? c : ' ')]), 60);
            return (Kind == ParcelKind.Gift || plain == "" ? "Medium" : plain) + ".medium";
        }
    }
    /// <summary>The paper's colour: the case's own, else one that follows from the name. The same on the Mac and on the web page (docs/open).</summary>
    public uint Wrap
    {
        get
        {
            if (Design?.Color is { } c) return c;
            uint[] some = [0x5B45D6, 0x2F6BDE, 0x1FA3A3, 0x3FA35B, 0xE8772E, 0xC9343A, 0x9A45C9, 0xDB5A9B];
            return some[Encoding.UTF8.GetBytes(Title != "" ? Title : Games.Count > 0 ? Games[0].Name : "").Sum(b => b) % some.Length];
        }
    }
    private string Line
    {
        get
        {
            var name = Games.Count > 0 ? Games[0].Name : ""; var who = Clean(From, LongName);
            var what = Kind switch
            {
                ParcelKind.Game => L($"Ein Spiel für dich: {name}", $"A game for you: {name}"), ParcelKind.List => L($"Eine Sammlung für dich: {Title}", $"A collection for you: {Title}"),
                ParcelKind.Look => L($"Ein Look für dein Medium: {Title}", $"A look for your Medium: {Title}"), _ => L("Ein Geschenk für dich.", "A gift for you.")
            };
            return what + (who == "" ? "" : " – " + who);
        }
    }

    public static ParcelItem Of(Game g) => new(g.SteamId, g.Name);
    /// <summary>The game as the user has it.</summary>
    public static Game? Mine(ParcelItem i) => i.Id is { } id ? Library.Now.Games.FirstOrDefault(g => g.SteamId == id) : Library.Now.Games.FirstOrDefault(g => g.Name.Equals(i.Name, StringComparison.CurrentCultureIgnoreCase));
    /// <summary>The same, or one to look at.</summary>
    public static Game Game(ParcelItem i) => Mine(i) ?? new Game { Id = i.Id is { } id ? $"steam:{id}" : "none", Name = i.Name, SteamId = i.Id, Store = Store.Steam, Owned = false };
}
