using System.IO.Compression;
using System.Text;
using System.Text.Json.Nodes;
using Avalonia;
using SkiaSharp;

[assembly: CollectionBehavior(DisableTestParallelization = true)]

namespace Medium.Tests;

internal static class Start
{
    /// <summary>Before any test: none may touch the real folder of the Medium on this computer.</summary>
    [System.Runtime.CompilerServices.ModuleInitializer] internal static void Home() => Environment.SetEnvironmentVariable("MEDIUM_HOME", Path.Combine(Path.GetTempPath(), "medium-test-home"));
}

/// <summary>A folder of its own for each test, gone afterwards.</summary>
public abstract class InFolder : IDisposable
{
    protected string Dir { get; } = Directory.CreateTempSubdirectory("medium-test-").FullName;
    protected string Put(string path, string text) { var p = Path.Combine(Dir, path); Directory.CreateDirectory(Path.GetDirectoryName(p)!); File.WriteAllText(p, text); return p; }
    public void Dispose() { Directory.Delete(Dir, true); GC.SuppressFinalize(this); }
}

public sealed class FakeRegistry : IRegistry
{
    public Dictionary<string, Dictionary<string, string>> All { get; } = [];
    public string? Text(string root, string key, string name) => All.GetValueOrDefault($@"{root}\{key}")?.GetValueOrDefault(name);
    public IReadOnlyList<string> Keys(string root, string key) => [.. All.Keys.Where(k => k.StartsWith($@"{root}\{key}\")).Select(k => k.Split('\\')[^1])];
}

public class VdfTests
{
    [Fact] public void Reads_nested_blocks_and_escapes()
    {
        var v = Vdf.Parse("// note\n\"Root\"\n{\n \"path\" \"C:\\\\Games\\\\Steam\"\n \"Inner\" { \"n\" \"42\" }\n}");
        Assert.Equal(@"C:\Games\Steam", v["root"]!["path"]!.Value);
        Assert.Equal(42, v.At("Root", "Inner")!.Number("n"));
    }
    [Theory] [InlineData("")] [InlineData("{{{{")] [InlineData("\"a\" {")] [InlineData("\"open")] [InlineData("}}}\"x\" \"y\"")]
    public void Survives_damaged_files(string text) => Assert.NotNull(Vdf.Parse(text));
    [Fact] public void Survives_thousands_of_nested_blocks() => Assert.NotNull(Vdf.Parse(string.Concat(Enumerable.Repeat("\"a\" { ", 20000))));
}

public class SteamScanTests : InFolder
{
    private void Manifest(string folder, int id, string name, int flags, string more = "") => Put($"{folder}/steamapps/appmanifest_{id}.acf", $"\"AppState\" {{ \"appid\" \"{id}\" \"name\" \"{name}\" \"StateFlags\" \"{flags}\" \"installdir\" \"{name}\" \"SizeOnDisk\" \"1000\" {more} }}");

    [Fact] public void Finds_games_in_every_library_with_play_time()
    {
        var second = Path.Combine(Dir, "second").Replace("\\", "\\\\");
        Manifest("steam", 620, "Portal 2", 4); Manifest("second", 504230, "Celeste", 4);
        Put("steam/steamapps/libraryfolders.vdf", $"\"libraryfolders\" {{ \"1\" {{ \"path\" \"{second}\" }} \"2\" {{ \"path\" \"/gone\" }} }}");
        Put("steam/config/loginusers.vdf", "\"users\" { \"76561197960265729\" { \"MostRecent\" \"1\" } \"76561197960265730\" { \"MostRecent\" \"0\" } }");
        Put("steam/userdata/1/config/localconfig.vdf", "\"UserLocalConfigStore\" { \"Software\" { \"valve\" { \"Steam\" { \"apps\" { \"620\" { \"Playtime\" \"90\" \"LastPlayed\" \"1700000000\" } } } } } }");
        var games = new StoreScan(new FakeRegistry(), Path.Combine(Dir, "steam"), Dir, Dir).Steam();
        Assert.Equal(["Celeste", "Portal 2"], games.Select(g => g.Name).Order());
        var portal = games.Single(g => g.SteamId == 620);
        Assert.True(portal.Installed); Assert.Null(portal.Progress);
        Assert.Equal(90, portal.Minutes); Assert.Equal(2023, portal.LastPlayed!.Value.Year);
        Assert.Equal("steam://rungameid/620", portal.Link);
    }
    [Fact] public void Shows_downloads_and_hides_tools()
    {
        Manifest("steam", 10, "Half", 1026, "\"BytesToDownload\" \"200\" \"BytesDownloaded\" \"50\"");
        Manifest("steam", 228980, "Steamworks Common Redistributables", 4);
        var g = Assert.Single(new StoreScan(new FakeRegistry(), Path.Combine(Dir, "steam"), Dir, Dir).Steam());
        Assert.False(g.Installed); Assert.Equal(0.25, g.Progress);
    }
    [Fact] public void Without_any_store_there_is_nothing_and_no_error() => Assert.Empty(new StoreScan(new FakeRegistry(), "/gone", "/gone", "/gone").All());
    [Fact] public void A_damaged_manifest_does_not_hide_the_others()
    {
        Manifest("steam", 620, "Portal 2", 4); Put("steam/steamapps/appmanifest_1.acf", "\"AppState\" { \"appid\"");
        Assert.Single(new StoreScan(new FakeRegistry(), Path.Combine(Dir, "steam"), Dir, Dir).Steam());
    }
}

public class OtherStoreTests : InFolder
{
    private StoreScan Scan(FakeRegistry? r = null) => new(r ?? new FakeRegistry(), "/gone", Dir, Dir);

    [Fact] public void Epic_reads_games_but_no_addons()
    {
        Put("a.item", """{"AppName":"Sugar","DisplayName":"Rocket","CatalogNamespace":"n s","CatalogItemId":"i","InstallLocation":"/x","LaunchExecutable":"Bin/r.exe","AppCategories":["public","games"],"InstallSize":5}""");
        Put("b.item", """{"AppName":"Dlc","DisplayName":"Extra","MainGameAppName":"Sugar","AppCategories":["addons"]}""");
        Put("c.item", "not json");
        var g = Assert.Single(Scan().Epic());
        Assert.Equal("epic:Sugar", g.Id);
        Assert.Equal("com.epicgames.launcher://apps/n%20s%3Ai%3ASugar?action=launch&silent=true", g.Link);
        Assert.True(Opener.Allowed(g.Link!));
    }
    [Fact] public void Gog_reads_the_registry_but_no_addons()
    {
        var exe = Put("w/witcher.exe", "x");
        var r = new FakeRegistry();
        r.All[@"HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\1"] = new() { ["gameName"] = "Witcher", ["path"] = Path.GetDirectoryName(exe)!, ["exe"] = exe, ["launchParam"] = "-a \"b c\"", ["workingDir"] = Dir };
        r.All[@"HKLM\SOFTWARE\WOW6432Node\GOG.com\Games\2"] = new() { ["gameName"] = "Add-on", ["path"] = Dir, ["exe"] = exe, ["dependsOn"] = "1" };
        var g = Assert.Single(Scan(r).Gog());
        Assert.True(g.Installed); Assert.Equal("-a \"b c\"", g.Arguments);
    }
    [Fact] public void Itch_reads_receipts_and_finds_the_program()
    {
        Put("apps/cave/unins000.exe", new string('x', 900)); Put("apps/cave/bin/Cave Story.exe", "x"); Put("apps/cave/tool.exe", new string('x', 500));
        Directory.CreateDirectory(Path.Combine(Dir, "apps/cave/.itch"));
        using (var z = new GZipStream(File.Create(Path.Combine(Dir, "apps/cave/.itch/receipt.json.gz")), CompressionLevel.Fastest))
            z.Write(Encoding.UTF8.GetBytes("""{"game":{"id":7,"title":"Cave Story","classification":"game","coverUrl":"http://unsafe/x.png"},"files":["unins000.exe","tool.exe","bin/Cave Story.exe","../../evil.exe"]}"""));
        Put("apps/broken/.itch/receipt.json.gz", "no gzip");
        var g = Assert.Single(Scan().Itch());
        Assert.EndsWith("Cave Story.exe", g.Exe);
        Assert.Null(g.Wide);   // no picture over an open connection
    }
    [Theory] [InlineData("../x.exe")] [InlineData("..\\..\\x.exe")] [InlineData("a/../../x.exe")]
    public void Files_outside_the_folder_are_refused(string file) => Assert.Null(StoreScan.Inside(Dir, file));
    [Fact] public void Files_inside_the_folder_are_fine() => Assert.Equal(Path.Combine(Dir, "a", "b.exe"), StoreScan.Inside(Dir, "a\\b.exe"));
}

public class LibraryTests : InFolder
{
    private static Game G(string id, int minutes = 0, DateTime? last = null, bool installed = true) => new() { Id = id, Name = id, Store = Store.Steam, Minutes = minutes, LastPlayed = last, Installed = installed };

    [Fact] public void Merges_what_is_installed_with_what_is_owned()
    {
        var all = Library.Merge([G("steam:1", 5)], [G("steam:1", 9, installed: false), G("steam:2", installed: false)], new());
        Assert.Equal(2, all.Count);
        Assert.True(all[0].Installed); Assert.Equal(9, all[0].Minutes); Assert.False(all[1].Installed);
    }
    [Fact] public void Keeps_the_users_notes()
    {
        var exe = Put("mine.exe", "x");
        var notes = new Library.Notes { Hidden = ["steam:1"], Own = [new() { Id = "own:a", Name = "Mine", Exe = exe }], Played = new() { ["own:a"] = new() { Seconds = 125 } }, Twins = new() { ["own:a"] = 620 }, Covers = new() { ["own:a"] = "c.png" } };
        var g = Assert.Single(Library.Merge([G("steam:1")], [], notes));
        Assert.Equal((2, 620, "c.png", true), (g.Minutes, g.SteamId!.Value, g.Cover!, g.Installed));
    }
    [Fact] public void An_own_program_that_is_gone_counts_as_not_installed() => Assert.False(Assert.Single(Library.Merge([], [], new() { Own = [new() { Id = "own:a", Name = "x", Exe = "/gone.exe" }] })).Installed);
    [Fact] public void A_missing_program_says_so_instead_of_starting()
    {
        Text.Use("en");
        Assert.Contains("gone", new Launcher().Play(new Game { Id = "own:a", Name = "x", Store = Store.Own, Exe = "/gone.exe" }));
    }
}

public class OpenerTests
{
    [Theory] [InlineData("https://store.steampowered.com", true)] [InlineData("steam://install/620", true)] [InlineData("file:///C:/Windows/System32/cmd.exe", false)] [InlineData("cmd.exe", false)] [InlineData("ms-msdt:/id", false)] [InlineData("http://example.com", false)] [InlineData("javascript:alert(1)", false)]
    public void Only_known_kinds_of_addresses_are_opened(string address, bool allowed) => Assert.Equal(allowed, Opener.Allowed(address));
}

public class ShopTests
{
    private static JsonNode J(string s) => JsonNode.Parse(s)!;

    [Fact] public void Reads_prices_reviews_and_hides_adult_only()
    {
        var all = SteamShop.Parse(J("""{"response":{"store_items":[{"appid":620,"name":"Portal 2","type":0,"best_purchase_option":{"formatted_final_price":"4,99€","final_price_in_cents":"499","formatted_original_price":"9,99€","discount_pct":50},"reviews":{"summary_filtered":{"percent_positive":98,"review_count":5,"review_score_label":"Great"}},"tagids":[1,2]},{"appid":2,"name":"X","content_descriptorids":[3]},{"appid":3}]}}"""));
        Assert.Equal(2, all.Count);
        Assert.Equal("4,99\u00a0€", all[0].Price!.Text); Assert.Equal(50, all[0].Price!.Discount); Assert.True(all[0].Shown);
        Assert.False(all[1].Shown);
    }
    [Fact] public void Unexpected_answers_are_nothing_instead_of_an_error()
    {
        foreach (var odd in new[] { "{}", "[]", "\"x\"", "5", """{"response":[]}""", """{"response":{"store_items":{"a":1}}}""", """{"data":{"Catalog":null},"products":3,"appnews":[]}""" })
        {
            Assert.Empty(SteamShop.Parse(J(odd))); Assert.Null(SteamShop.ParseNews(J(odd), 1)); Assert.Null(SteamShop.ParseDetails(J(odd)));
            Assert.Empty(Offers.ParseShark(J(odd), DateTime.UtcNow) ?? []); Assert.Null(SteamAccount.ParseOwned(J(odd)));
            Assert.Empty(SteamShop.ParseAchievements(J(odd), null, 1));
        }
    }
    [Fact] public void Own_achievements_come_first()
    {
        var a = SteamShop.ParseAchievements(J("""{"response":{"achievements":[{"localized_name":"Zero","icon":"a","icon_gray":"b","player_percent_unlocked":"90"},{"internal_key":1,"localized_name":"One","hidden":true,"localized_desc":"spoiler","icon":"c","icon_gray":"d","player_percent_unlocked":"95"}]}}"""),
            J("""{"response":{"achievements":[{"unlocked":true,"unlock_time":1700000000}]}}"""), 620);
        Assert.Equal(["Zero", "One"], a.Select(x => x.Name));
        Assert.DoesNotContain("spoiler", a[1].Detail); Assert.EndsWith("/d", a[1].Icon);
    }
    [Fact] public void News_lose_their_markup()
    {
        var n = SteamShop.ParseNews(J("""{"appnews":{"newsitems":[{"gid":"1","title":" Patch ","date":1700000000,"contents":"[h1]Hi[/h1] [img]{STEAM_CLAN_IMAGE}/x.png[/img][b]there[/b] &amp; all","tags":["patchnotes"]}]}}"""), 5)!;
        Assert.Equal("Hi there & all", n[0].Text); Assert.True(n[0].Patch);
    }
    [Fact] public void CheapShark_gifts_are_new_and_open_through_its_link()
    {
        string D(string store, string name, string price, long at, string id = "a%2B1") => $$"""{"storeID":"{{store}}","title":"{{name}}","gameID":"{{name}}","dealID":"{{id}}","salePrice":"{{price}}","normalPrice":"9.99","steamAppID":null,"lastChange":{{at}},"thumb":"http://x/a.jpg"}""";
        var now = DateTimeOffset.FromUnixTimeSeconds(2_000_000).UtcDateTime;
        var all = Offers.ParseShark(J($"[{D("25", "gift", "0.00", 1_900_000)},{D("25", "always", "0.00", 1_000_000)},{D("7", "sale", "2.00", 1_900_000)},{D("3", "other", "0.00", 1_900_000)},{D("7", "bad", "0.00", 1_900_000, "x&y")}]"), now)!;
        var g = Assert.Single(all);
        Assert.Equal("gift", g.Name); Assert.Equal("$9.99", g.Before); Assert.Null(g.Wide);
        Assert.Equal("https://www.cheapshark.com/redirect?dealID=a%2B1", g.Link);
    }
}

public class AccountTests
{
    [Fact] public void Reads_the_claims_of_a_token()
    {
        var body = Convert.ToBase64String(Encoding.UTF8.GetBytes("""{"sub":"76561197960265729","exp":1700000000}""")).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        Assert.Equal("76561197960265729", SteamAccount.Subject($"h.{body}.s")); Assert.Equal(2023, SteamAccount.Expiry($"h.{body}.s").Year);
    }
    [Theory] [InlineData("")] [InlineData("a.b")] [InlineData("a.%%%.c")] public void Bad_tokens_have_no_claims(string t) { Assert.Null(SteamAccount.Subject(t)); Assert.Equal(DateTime.MinValue, SteamAccount.Expiry(t)); }
    [Fact] public void Reads_owned_games()
    {
        var g = Assert.Single(SteamAccount.ParseOwned(JsonNode.Parse("""{"response":{"games":[{"appid":620,"name":"Portal 2","playtime_forever":60,"rtime_last_played":1700000000},{"appid":0,"name":"x"},{"appid":5}]}}"""))!);
        Assert.Equal((60, 2023, false), (g.Minutes, g.LastPlayed!.Value.Year, g.Installed));
    }
}

public class TextTests
{
    [Fact] public void Speaks_german_and_english()
    {
        var now = new DateTime(2026, 5, 10, 12, 0, 0);
        Text.Use("de"); Assert.Contains("Heute", Text.Ago(now, now)); Text.Use("en"); Assert.Contains("today", Text.Ago(now, now));
        Assert.Equal("1.5 GB", Text.Size(3L << 29)); Assert.Equal("portal2", Text.Plain("Portal™ 2!"));
    }
}

public class KeyTests
{
    private static string? Go(Way way, Rect from, double line, params (string, Rect)[] all) => KeyCursor.Best(from, way, all.Select(a => (a.Item1, a.Item2)), line);
    [Fact] public void Arrows_go_to_what_lies_that_way()
    {
        var from = new Rect(100, 100, 50, 50);
        (string, Rect)[] all = [("right", new(160, 100, 50, 50)), ("far", new(400, 100, 50, 50)), ("below", new(100, 200, 50, 50)), ("aside", new(300, 160, 50, 50))];
        Assert.Equal("right", Go(Way.Right, from, 125, all)); Assert.Equal("below", Go(Way.Down, from, 125, all)); Assert.Null(Go(Way.Left, from, 125, all)); Assert.Null(Go(Way.Up, from, 125, all));
    }
    [Fact] public void Down_keeps_its_column() => Assert.Equal("under", Go(Way.Down, new(500, 100, 50, 50), 525, ("first", new(0, 200, 150, 200)), ("under", new(450, 200, 150, 200))));
    [Fact] public void A_spring_arrives_without_swinging_over()
    {
        double x = 0, v = 0;
        for (var i = 0; i < 240; i++) { Clock.Spring(ref x, ref v, 1, 11, 1 / 60.0); Assert.InRange(x, 0, 1.0001); }
        Assert.Equal(1, x, 3);
    }
}

public class PadTests
{
    [Fact] public void Counts_a_held_button_once_and_repeats_a_held_direction()
    {
        var p = new Pad(); var pressed = new List<PadButton>(); var moved = new List<Way>();
        p.Pressed += pressed.Add; p.Moved += moved.Add;
        var t = new DateTime(2026, 1, 1);
        for (var i = 0; i < 40; i++) p.Take(0x1000, 0, 0, 0, t.AddMilliseconds(16 * i));
        Assert.Equal([PadButton.A], pressed);
        for (var i = 0; i < 40; i++) p.Take(0, 30000, 2000, 0, t.AddMilliseconds(16 * i));
        Assert.All(moved, m => Assert.Equal(Way.Right, m)); Assert.InRange(moved.Count, 3, 5);
        p.Take(0, 0, 0, 0, t.AddSeconds(1)); moved.Clear(); p.Take(0, short.MinValue, short.MinValue, 0, t.AddSeconds(2)); p.Take(0, 6000, 6000, 0, t.AddSeconds(2));
        Assert.Single(moved);   // the full way is no overflow, and a worn stick's drift is no movement
    }
}

public class StickTests
{
    private readonly Pad pad = new();
    private readonly List<Way> moved = [];
    private DateTime now = new(2026, 1, 1);
    public StickTests() => pad.Moved += moved.Add;
    private void At(params (int X, int Y)[] all) { foreach (var (x, y) in all) pad.Take(0, (short)x, (short)y, 0, now = now.AddMilliseconds(16)); }

    [Fact] public void A_stick_springing_back_is_one_step() { At((30000, 0), (12000, 0), (-17000, 0), (-9000, 0), (0, 0)); Assert.Equal([Way.Right], moved); }
    [Fact] public void Trembling_at_the_edge_is_one_step() { At((16500, 0), (15500, 0), (16500, 0), (14000, 0), (17000, 0)); Assert.Equal([Way.Right], moved); }
    [Fact] public void A_slanted_push_keeps_its_direction() { At((20000, 19000), (19000, 20000), (20000, 19000)); Assert.Equal([Way.Right], moved); }
    [Fact] public void The_other_way_on_purpose_counts() { At((30000, 0), (0, 0)); now = now.AddMilliseconds(100); At((-30000, 0)); Assert.Equal([Way.Right, Way.Left], moved); }
}

public class KeepingTests : InFolder
{
    [Fact] public void A_damaged_file_is_set_aside_before_it_is_replaced()
    {
        var p = Put("library.json", "{ damaged");
        Assert.Null(Paths.Load<Library.Notes>(p));
        Paths.Save(p, new Library.Notes { Favorites = ["a"] });
        Assert.Equal("{ damaged", File.ReadAllText(p + ".bad")); Assert.Equal(["a"], Paths.Load<Library.Notes>(p)!.Favorites);
    }
    [Fact] public void A_locked_file_is_not_overwritten()
    {
        if (!OperatingSystem.IsWindows()) return;
        var p = Put("library.json", """{"Favorites":["mine"]}""");
        using (File.Open(p, FileMode.Open, FileAccess.Read, FileShare.None)) { Assert.Null(Paths.Load<Library.Notes>(p)); Paths.Save(p, new Library.Notes()); }
        Assert.Equal(["mine"], Paths.Load<Library.Notes>(p)!.Favorites);
    }
    [Fact] public void With_a_store_missing_free_games_are_asked_for_again_soon()
    {
        Assert.Equal(TimeSpan.FromHours(1), Offers.Keep(new([], []))); Assert.Equal(TimeSpan.FromMinutes(1), Offers.Keep(new([], [Store.Epic])));
    }
}

public class PictureTests
{
    [Theory] [InlineData(CaseStyle.Plain)] [InlineData(CaseStyle.Console)] [InlineData(CaseStyle.Jewel)] [InlineData(CaseStyle.Box)] [InlineData(CaseStyle.Cartridge)]
    public void Every_case_draws_with_and_without_art(CaseStyle style)
    {
        using var art = new SKBitmap(600, 900); art.Erase(SKColors.OrangeRed);
        using var a = Cases.Draw(art, false, "Game", 600, style); using var b = Cases.Draw(null, false, "A very long name that has to be broken somewhere, or it runs out", 150, style);
        Assert.True(a.Width >= 400 && b.Height > 150);
    }
    [Fact] public void Tilted_covers_keep_their_middle()
    {
        var m = Sheet.Tilt(500, 300, 0.84, 52 * Math.PI / 180, 1400);
        var c = m.MapPoint(0, 0); Assert.Equal(500, c.X, 1); Assert.Equal(300, c.Y, 1);
        // On the right the outer edge comes forward, as on the Mac.
        float Tall(float x) => m.MapPoint(x, 200).Y - m.MapPoint(x, -200).Y;
        Assert.True(Tall(140) > Tall(-140));
    }
}
