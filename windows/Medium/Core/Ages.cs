using System.Collections.Concurrent;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using static Medium.Text;

namespace Medium;

/// <summary>From which age a game is fit, as the official boards say it. Steam passes their rating on. The same rules as in Medium Mini (Family.swift).</summary>
public sealed partial record AgeRating
{
    /// <summary>null: nobody rated it.</summary>
    public int? Age { get; init; }
    public string[] Reasons { get; init; } = [];
    /// <summary>"USK", "PEGI", "ESRB" and so on; "default": worked out by Steam from the developer's answers.</summary>
    public string? Board { get; init; }
    /// <summary>Raised to 18 by Medium, because Steam reports content for adults.</summary>
    public bool Raised { get; init; }
    public DateTime At { get; init; }

    [JsonIgnore] public string Title => Age is { } a ? L($"Ab {a} Jahren", $"Ages {a} and Up") : L("Ohne Altersangabe", "No Age Rating");

    /// <summary>Boards word their reasons in their own language and many ways; a few plain ones cover them.</summary>
    public IReadOnlyList<(string Title, string Text)> Why()
    {
        var all = string.Join(" ", Reasons).ToLowerInvariant();
        bool Has(params string[] parts) => parts.Any(p => all.Contains(p, StringComparison.Ordinal));
        var found = new List<(string, string)>();
        if (Has("drastisch", "explicit viol", "intense viol", "gore")) found.Add((L("Drastische Gewalt", "Graphic violence"), L("Kämpfe und Verletzungen werden deutlich gezeigt.", "Fights and injuries are shown in detail.")));
        else if (Has("gewalt", "violence", "blood")) found.Add((L("Gewalt", "Violence"), L("Es wird gekämpft, oder Figuren werden verletzt.", "There is fighting, or characters get hurt.")));
        if (Has("horror", "ängstig", "dark atm", "fear")) found.Add((L("Gruselig", "Scary"), L("Manche Stellen können Angst machen.", "Some parts can be frightening.")));
        if (Has("sex", "nud")) found.Add((L("Sexuelle Inhalte", "Sexual content"), L("Es geht um Themen für Erwachsene.", "It deals with topics for adults.")));
        if (Has("sprache", "schimpf", "language")) found.Add((L("Schimpfwörter", "Bad language"), L("Figuren fluchen oder beleidigen sich.", "Characters swear or insult each other.")));
        if (Has("alkohol", "drogen", "tabak", "alcohol", "drug", "tobacco")) found.Add((L("Alkohol und Drogen", "Alcohol and drugs"), L("Sie kommen im Spiel vor.", "They appear in the game.")));
        if (Has("krieg")) found.Add((L("Krieg", "War"), L("Das Spiel zeigt Krieg oder spielt mitten darin.", "The game shows war or is set in the middle of one.")));
        if (Has("belast", "burden", "stressful")) found.Add((L("Belastende Themen", "Distressing topics"), L("Die Geschichte kann traurig machen.", "The story can be upsetting.")));
        if (Has("gambl", "glücks", "zufällige")) found.Add((L("Glücksspiel", "Gambling"), L("Der Zufall entscheidet, was man für echtes oder gespieltes Geld bekommt.", "Chance decides what you get for real or play money.")));
        if (Has("kauf", "käufe", "purchas")) found.Add((L("Käufe im Spiel", "In-game purchases"), L("Im Spiel lässt sich echtes Geld ausgeben.", "You can spend real money inside the game.")));
        if (Has("chat", "users interact")) found.Add((L("Chats mit Fremden", "Chats with strangers"), L("Andere Spieler können dir schreiben oder mit dir reden.", "Other players can write to you or talk to you.")));
        if (Has("druck", "pressure")) found.Add((L("Drängt zum Weiterspielen", "Pressure to keep playing"), L("Das Spiel belohnt es, oft und lange zu spielen.", "The game rewards playing often and for a long time.")));
        return found;
    }

    /// <summary>How the age came about.</summary>
    [JsonIgnore] public string How => Raised ? L("Steam meldet bei diesem Spiel Inhalte für Erwachsene. Medium zeigt deshalb immer 18, auch wenn eine Stelle es niedriger einstuft.", "Steam reports content for adults in this game. Medium therefore always shows 18, even if a board rates it lower.")
        : Board?.ToUpperInvariant() switch
        {
            "USK" => L("Die Einstufung kommt von der USK. Sie stuft Spiele in Deutschland nach Alter ein.", "The rating comes from the USK, which rates games by age in Germany."),
            "PEGI" => L("Die Einstufung kommt von PEGI. Danach richten sich viele Länder in Europa.", "The rating comes from PEGI, which many countries in Europe follow."),
            "ESRB" => L("Die Einstufung kommt vom ESRB. Danach richten sich die USA und Kanada.", "The rating comes from the ESRB, which the USA and Canada follow."),
            "DEFAULT" or null => L("Der Entwickler hat bei Steam Fragen zum Inhalt beantwortet, zum Beispiel zu Gewalt und Sprache. Daraus ergibt sich das Alter.", "The developer answered questions on Steam about the content, such as violence and language. The age follows from those answers."),
            _ => L($"Die Einstufung kommt von {Board}.", $"The rating comes from {Board}.")
        };

    [GeneratedRegex(@"\d+")] private static partial Regex Digits();
    /// <summary>Steam's word for a rating → years. Numbers stand for themselves; the American letters are from the ESRB.</summary>
    public static int? Years(string? s) => s?.ToLowerInvariant() switch
    {
        null => null, "ec" => 3, "e" => 6, "e10" => 10, "t" => 13, "m" => 17, "ao" or "rp18" => 18, "u" or "g" => 0, "pg" => 8,
        var other => int.TryParse(Digits().Match(other).Value, out var n) && n <= 21 ? n : null
    };

    public static Dictionary<int, AgeRating>? Parse(JsonNode? root, DateTime now)
    {
        if (root.At("response") is not JsonObject response) return null;
        var found = new Dictionary<int, AgeRating>();
        foreach (var i in response.At("store_items").List())
        {
            if (i.At("appid").Int() is not { } id) continue;
            var g = i.At("game_rating");
            var age = Years(g.At("rating").Str());
            // Sexual content and gore keep a game for adults, whatever an old rating says.
            var adult = i.At("content_descriptorids").List().Any(d => d.Int() is 3 or 4);
            // The picture's folder names the board.
            var parts = (g.At("image_url").Str() ?? "").Split('/', StringSplitOptions.RemoveEmptyEntries);
            found[(int)id] = new AgeRating
            {
                Age = adult ? 18 : age, Raised = adult && age != 18, At = now, Board = !adult && age is null ? null : parts.Length > 1 ? parts[^2] : "default",
                Reasons = [.. g.At("descriptors").List().SelectMany(d => (d.Str() ?? "").Split(';', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries))]
            };
        }
        return found;
    }
}

/// <summary>The ratings of the user's games, kept for a month.</summary>
public static class Ages
{
    private static string File => Paths.File("ages.json");
    private static readonly ConcurrentDictionary<int, AgeRating> known = new(Paths.Load<Dictionary<int, AgeRating>>(File) ?? []);
    private static bool asking;
    private static DateTime quiet;
    /// <summary>News, on the window's thread.</summary>
    public static event Action? Changed;

    /// <summary>null: unknown or not rated.</summary>
    public static AgeRating? Of(Game? g) => g?.SteamId is { } id && known.TryGetValue(id, out var r) && r.Age is not null ? r : null;

    private static Task writing = Task.CompletedTask;
    public static async void Need(IEnumerable<Game> games)
    {
        if (asking || DateTime.UtcNow < quiet) return;
        var open = games.Select(g => g.SteamId).OfType<int>().Distinct().Where(i => !known.TryGetValue(i, out var r) || DateTime.UtcNow - r.At > TimeSpan.FromDays(r.Age is null ? 7 : 30)).ToArray();
        if (open.Length == 0) return;
        asking = true;
        try
        {
            foreach (var part in open.Chunk(50))
            {
                // No answer: asked again later, not with every step.
                if (await Load(part) is not { } found) { quiet = DateTime.UtcNow.AddMinutes(2); break; }
                foreach (var (id, r) in found) known[id] = r;
                Changed?.Invoke();
            }
            var all = known.ToDictionary();
            // One after the other, so that an older list never lands last.
            writing = writing.ContinueWith(_ => Paths.Save(File, all), TaskScheduler.Default);
        }
        catch (Exception e) { Log.Write("ages", e.GetType().Name); quiet = DateTime.UtcNow.AddMinutes(2); }
        finally { asking = false; }
    }

    /// <summary>The user's own country first; Germany rates nearly everything, so it fills the gaps.</summary>
    private static async Task<Dictionary<int, AgeRating>?> Load(int[] ids)
    {
        if (await Ask(ids, Web.Country).ConfigureAwait(false) is not { } found) return null;
        var open = ids.Where(i => found.GetValueOrDefault(i)?.Age is null).ToArray();
        if (open.Length > 0 && Web.Country != "DE" && await Ask(open, "DE").ConfigureAwait(false) is { } more)
            foreach (var (id, r) in more) if (r.Age is not null) found[id] = r;
        foreach (var i in ids) found.TryAdd(i, new AgeRating { At = DateTime.UtcNow });
        return found;
    }
    private static async Task<Dictionary<int, AgeRating>?> Ask(int[] ids, string country)
    {
        var root = await Web.Json(Web.Query("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/",
            ("input_json", $"{{\"ids\":[{string.Join(",", ids.Select(i => $"{{\"appid\":{i}}}"))}],\"context\":{{\"language\":\"{Steam}\",\"country_code\":\"{country}\",\"steam_realm\":1}},\"data_request\":{{\"include_ratings\":true,\"include_basic_info\":true}}}}"))).ConfigureAwait(false);
        // Steam also says "not now" with an empty answer.
        return root.At("response", "store_items") is JsonArray ? AgeRating.Parse(root, DateTime.UtcNow) : null;
    }
}
