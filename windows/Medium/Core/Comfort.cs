using static Medium.Text;

namespace Medium;

/// <summary>"Fits my life" and "Speaks my language": what the developer told Steam, and only what is true. The same rules stand in
/// launcher/Sources/Medium/Model/Comfort.swift.</summary>
public static class Comfort
{
    /// <summary>Steam's feature numbers, in the order they are shown; the first three can be filtered by.</summary>
    public static readonly (int Id, string German, string English)[] Features =
    [
        (79, "Jederzeit speichern", "Save anytime"), (74, "Keine schnellen Reaktionen nötig", "No quick reactions needed"), (67, "Kamerawackeln abschaltbar", "Camera shake can be turned off"),
        (78, "Schwierigkeit einstellbar", "Adjustable difficulty"), (64, "Textgröße einstellbar", "Adjustable text size"), (65, "Untertitel einstellbar", "Subtitle options"),
        (66, "Andere Farben wählbar", "Color alternatives"), (71, "Vorgelesene Menüs", "Narrated menus"), (75, "Nur mit der Tastatur spielbar", "Playable with keyboard only"),
        (76, "Nur mit der Maus spielbar", "Playable with mouse only")
    ];
    public const int Main = 3;
    public static string Title(int feature) => Features.First(f => f.Id == feature) is var f ? L(f.German, f.English) : "";
    /// <summary>What Steam says about a game, in the order shown.</summary>
    public static List<int> Of(IReadOnlyCollection<int>? ids) => [.. Features.Select(f => f.Id).Where(i => ids?.Contains(i) == true)];

    // MARK: Language

    /// <summary>Steam's numbers for languages (`elanguage`), each with its code and its name in both of Medium's languages.</summary>
    public static readonly (int Id, string Code, string German, string English)[] Languages =
    [
        (0, "en", "Englisch", "English"), (1, "de", "Deutsch", "German"), (2, "fr", "Französisch", "French"), (3, "it", "Italienisch", "Italian"), (4, "ko", "Koreanisch", "Korean"),
        (5, "es", "Spanisch", "Spanish"), (6, "zh-Hans", "Chinesisch (vereinfacht)", "Simplified Chinese"), (7, "zh-Hant", "Chinesisch (traditionell)", "Traditional Chinese"),
        (8, "ru", "Russisch", "Russian"), (9, "th", "Thai", "Thai"), (10, "ja", "Japanisch", "Japanese"), (11, "pt-PT", "Portugiesisch", "Portuguese"), (12, "pl", "Polnisch", "Polish"),
        (13, "da", "Dänisch", "Danish"), (14, "nl", "Niederländisch", "Dutch"), (15, "fi", "Finnisch", "Finnish"), (16, "nb", "Norwegisch", "Norwegian"), (17, "sv", "Schwedisch", "Swedish"),
        (18, "hu", "Ungarisch", "Hungarian"), (19, "cs", "Tschechisch", "Czech"), (20, "ro", "Rumänisch", "Romanian"), (21, "tr", "Türkisch", "Turkish"),
        (22, "pt-BR", "Portugiesisch (Brasilien)", "Brazilian Portuguese"), (23, "bg", "Bulgarisch", "Bulgarian"), (24, "el", "Griechisch", "Greek"), (25, "ar", "Arabisch", "Arabic"),
        (26, "uk", "Ukrainisch", "Ukrainian"), (27, "es-419", "Spanisch (Lateinamerika)", "Latin American Spanish"), (28, "vi", "Vietnamesisch", "Vietnamese")
    ];
    public static string Name(int language) => Languages.FirstOrDefault(l => l.Id == language) is { Code: not null } l ? L(l.German, l.English) : L("Englisch", "English");

    /// <summary>"de-CH" → 1. Unknown ones are English.</summary>
    public static int Number(string code)
    {
        var parts = code.Replace('_', '-').Split('-', StringSplitOptions.RemoveEmptyEntries);
        var first = parts.Length > 0 ? parts[0].ToLowerInvariant() : "en";
        var rest = parts.Skip(1).ToList();
        return first switch
        {
            "zh" => rest.Contains("Hant") || !rest.Contains("Hans") && rest.Any(r => r is "TW" or "HK" or "MO") ? 7 : 6,
            "pt" => rest.Contains("PT") ? 11 : 22,
            "es" => rest.Count == 0 || rest.Contains("ES") ? 5 : 27,
            "no" or "nn" => 16,
            _ => Languages.FirstOrDefault(l => l.Code == first) is { Code: not null } l ? l.Id : 0
        };
    }
    /// <summary>The one chosen in Settings, else Medium's language, or Windows' where Medium only speaks English.</summary>
    public static int Own(int? chosen, string medium, string system) =>
        chosen is { } n && Languages.Any(l => l.Id == n) ? n : Number(medium is "de" or "en" ? medium : system);
    public static int OwnLanguage => Own(Settings.Now.GameLanguage, Settings.Now.Language, System.Globalization.CultureInfo.InstalledUICulture.Name);

    public sealed record Speech(bool Voices, bool Subtitles, bool Menus) { public bool Any => Voices || Subtitles || Menus; }
    /// <summary>null when Steam gave no list.</summary>
    public static Speech? Spoken(GameFacts? f, int language) => f?.Menus is not { } menus ? null
        : new(f.Voiced?.Contains(language) == true, f.Subbed?.Contains(language) == true, menus.Contains(language));
    /// <summary>Every language Steam lists for the game, by name.</summary>
    public static List<int> Listed(GameFacts f) => [.. (f.Menus ?? []).Concat(f.Subbed ?? []).Concat(f.Voiced ?? []).Distinct().Where(i => Languages.Any(l => l.Id == i)).OrderBy(Name, StringComparer.CurrentCultureIgnoreCase)];

    public static string Words(Speech s)
    {
        if (!s.Voices && !s.Subtitles) return L("nur Menüs", "menus only");
        var parts = new[] { s.Voices ? L("Sprachausgabe", "voices") : null, s.Subtitles ? L("Untertitel", "subtitles") : null, s.Menus ? L("Menüs", "menus") : null }.OfType<string>().ToList();
        return parts.Count switch { 1 => parts[0], 2 => L($"{parts[0]} und {parts[1]}", $"{parts[0]} and {parts[1]}"), _ => L($"{parts[0]}, {parts[1]} und {parts[2]}", $"{parts[0]}, {parts[1]}, and {parts[2]}") };
    }
    /// <summary>"Deutsch: Sprachausgabe, Untertitel und Menüs"</summary>
    public static string Line(Speech s, int language) => s.Any ? $"{Name(language)}: {Words(s)}" : L($"Nicht auf {Name(language)}", $"Not in {Name(language)}");

    public enum Tongue { Off, Any, Voices }
    /// <summary>For the shop and the library: every chosen feature must hold (bit n = the nth feature), and the language.
    /// A game Steam says nothing about is left out as soon as something is asked for.</summary>
    public static bool Lets(GameFacts? f, int features, Tongue tongue, int language)
    {
        if (features == 0 && tongue == Tongue.Off) return true;
        if (f is null) return false;
        for (var i = 0; i < Main; i++) if ((features & 1 << i) != 0 && f.Features?.Contains(Features[i].Id) != true) return false;
        if (tongue == Tongue.Off) return true;
        return Spoken(f, language) is { } s && (tongue == Tongue.Voices ? s.Voices : s.Any);
    }
}

/// <summary>What Steam says a game offers. Nulls: Steam gave no list.</summary>
public sealed record GameFacts(int[]? Features = null, int[]? Menus = null, int[]? Voiced = null, int[]? Subbed = null, bool Free = false, long At = 0)
{
    public static GameFacts Of(ShopItem i) => new(i.Features, i.Menus, i.Voiced, i.Subbed, i.Free);
}

/// <summary>The facts of the user's own games, kept so that the library can be filtered without asking each time.</summary>
public sealed class FactStore(string file)
{
    public static FactStore Now { get; } = new(Paths.File("facts.json"));
    private readonly Dictionary<int, GameFacts> known = Paths.Load<Dictionary<int, GameFacts>>(file) ?? [];
    public GameFacts? this[int app] { get { lock (known) return known.GetValueOrDefault(app); } }
    public void Keep(IEnumerable<ShopItem> items, DateTime now)
    {
        lock (known)
        {
            foreach (var i in items) known[i.Id] = GameFacts.Of(i) with { At = new DateTimeOffset(now).ToUnixTimeSeconds() };
            Paths.Save(file, known);
        }
    }
    /// <summary>Asks for what is missing or a month old. false: Steam did not answer.</summary>
    public async Task<bool> Learn(IEnumerable<int> apps)
    {
        var old = DateTimeOffset.UtcNow.AddDays(-30).ToUnixTimeSeconds();
        var ask = apps.Distinct().Where(a => this[a] is not { } f || f.At < old).ToArray();
        foreach (var part in ask.Chunk(50))
        {
            if (await SteamShop.Items(part).ConfigureAwait(false) is not { } found) return false;
            // What Steam does not list is not asked for again at once.
            Keep(found.Concat(part.Except(found.Select(i => i.Id)).Select(i => new ShopItem { Id = i, Name = "" })), DateTime.Now);
        }
        return true;
    }
}
