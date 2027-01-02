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
    public IReadOnlyList<string> Keys(string root, string key) => [.. All.Keys.Where(k => k.StartsWith($@"{root}\{key}\")).Select(k => k[(root.Length + key.Length + 2)..].Split('\\')[0]).Distinct()];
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
    [Fact] public void Hoyoplay_games_come_from_every_number_and_only_when_they_are_there()
    {
        var exe = Put("Genshin Impact game/GenshinImpact.exe", "x"); var r = new FakeRegistry(); const string hyp = @"HKCU\Software\Cognosphere\HYP\";
        r.All[hyp + @"1_0\hk4e_global"] = new() { ["GameInstallPath"] = Path.GetDirectoryName(exe)! };
        r.All[hyp + @"1_2\hk4e_global"] = new() { ["GameInstallPath"] = Path.GetDirectoryName(exe)! };
        r.All[hyp + @"1_0\nap_global"] = new() { ["GameInstallPath"] = Dir };   // not loaded yet
        r.All[hyp + @"1_0\unknown"] = new() { ["GameInstallPath"] = Dir };
        var g = Assert.Single(Scan(r).Hoyo());
        Assert.Equal(("hoyo:hk4e_global", "Genshin Impact", exe), (g.Id, g.Name, g.Exe));
    }
    [Fact] public void Minecraft_from_the_store_starts_by_the_name_in_its_manifest()
    {
        Put("mc/AppxManifest.xml", """<Package xmlns="http://x"><Applications><Application Id="Minecraft" Executable="a.exe"/></Applications></Package>"""); var r = new FakeRegistry();
        const string all = @"HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages\";
        r.All[all + "Microsoft.4297127D64EC6_2.1.0.0_x64__8wekyb3d8bbwe"] = new() { ["PackageRootFolder"] = Path.Combine(Dir, "mc") };
        r.All[all + "Microsoft.Other_1.0.0.0_x64__8wekyb3d8bbwe"] = new() { ["PackageRootFolder"] = Dir };
        var g = Assert.Single(Scan(r).Minecraft());
        Assert.Equal(@"shell:AppsFolder\Microsoft.4297127D64EC6_8wekyb3d8bbwe!Minecraft", g.Link); Assert.Null(StoreScan.AppOf("<a")); Assert.Null(StoreScan.AppOf("""<P><Application Id="a b&quot;"/></P>"""));
    }
    private const string Listed = @"HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\";
    [Fact] public void Riot_games_start_through_the_client()
    {
        var client = Put("Riot Client/RiotClientServices.exe", "x"); Put("League of Legends/LeagueClient.exe", "x");
        Put("riot/RiotClientInstalls.json", $$"""{"rc_default":"{{client}}","rc_live":"/gone/x.exe"}""");
        Put("riot/Metadata/league_of_legends.live/league_of_legends.live.product_settings.yaml", $"product_install_full_path: \"{Dir}/League of Legends\"\nproduct_install_root: \"{Dir}\"\nshortcut_name: \"League of Legends.lnk\"\n");
        Put("riot/Metadata/new_game.pbe/new_game.pbe.product_settings.yaml", $"product_install_full_path: '{Dir}/League of Legends'\nshortcut_name: New Game.lnk\n");
        Put("riot/Metadata/valorant.live/valorant.live.product_settings.yaml", "product_install_full_path: \"/gone\"\n");
        var games = new StoreScan(new FakeRegistry(), "/gone", Dir, Dir, Path.Combine(Dir, "riot")).Riot();
        Assert.Equal(["League of Legends", "New Game (PBE)"], games.Select(g => g.Name).Order());
        var lol = games.Single(g => g.Id == "riot:league_of_legends.live");
        Assert.Equal((client, "--launch-product=league_of_legends --launch-patchline=live"), (lol.Exe, lol.Arguments));
        Assert.True(Launcher.Through(lol)); Assert.False(Launcher.ByFile(lol));   // the client stays open: it must not count as the game
        Put("riot/RiotClientInstalls.json", "{"); Assert.Empty(new StoreScan(new FakeRegistry(), "/gone", Dir, Dir, Path.Combine(Dir, "riot")).Riot());
    }
    [Theory] [InlineData("wow", "WoW")] [InlineData("wow_classic_era", "WoWC")] [InlineData("hs_beta", "WTCG")] [InlineData("Fenris", "Fen")] [InlineData("s1", "S1")] [InlineData("w1r", "W1R")] [InlineData("unknown", null)]
    public void Battlenet_words_for_games(string uid, string? code) => Assert.Equal(code, StoreScan.CodeOf(uid));
    [Fact] public void Battlenet_games_come_from_the_list_of_programs()
    {
        var client = Put("Battle.net/Battle.net.exe", "x"); Put("Diablo IV/Diablo IV Launcher.exe", "x"); var r = new FakeRegistry();
        r.All[Listed + "Battle.net"] = new() { ["DisplayName"] = "Battle.net", ["InstallLocation"] = Path.GetDirectoryName(client)!, ["UninstallString"] = "\"C:\\ProgramData\\Battle.net\\Agent\\Blizzard Uninstaller.exe\" --lang=enUS --uid=battle.net --displayname=\"Battle.net\"" };
        r.All[Listed + "Diablo IV"] = new() { ["DisplayName"] = "Diablo IV", ["InstallLocation"] = Path.Combine(Dir, "Diablo IV"), ["UninstallString"] = "\"C:\\ProgramData\\Battle.net\\Agent\\Blizzard Uninstaller.exe\" --lang=enUS --uid=fenris --displayname=\"Diablo IV\"" };
        r.All[Listed + "Gone"] = new() { ["DisplayName"] = "Gone", ["InstallLocation"] = "/gone", ["UninstallString"] = "Blizzard Uninstaller.exe --uid=osi" };
        var g = Assert.Single(Scan(r).BattleNet());
        Assert.Equal(("battlenet:fenris", client, "--exec=\"launch Fen\""), (g.Id, g.Exe, g.Arguments));
    }
    [Fact] public void Ubisoft_amazon_and_rockstar_are_read()
    {
        foreach (var f in new[] { "Far Cry", "Indie", "RDR2", "Launcher" }) Directory.CreateDirectory(Path.Combine(Dir, f));
        var client = Put("Launcher/Launcher.exe", "x"); var r = new FakeRegistry();
        r.All[@"HKLM\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs\274"] = new() { ["InstallDir"] = Dir + "/Far Cry/" };
        r.All[Listed + "Uplay Install 274"] = new() { ["DisplayName"] = "Far Cry® 9" };
        r.All[Listed + "AmazonGames/Indie"] = new() { ["DisplayName"] = "Indie", ["InstallLocation"] = Path.Combine(Dir, "Indie"), ["UninstallString"] = "\"C:\\x\\Amazon Game Remover.exe\" -m Game -p 11-ab" };
        r.All[Listed + "Rockstar Games Launcher"] = new() { ["DisplayName"] = "Rockstar Games Launcher", ["InstallLocation"] = Path.Combine(Dir, "Launcher"), ["UninstallString"] = "uninstall.exe" };
        r.All[Listed + "{x}"] = new() { ["DisplayName"] = "Red Dead Redemption 2", ["InstallLocation"] = Path.Combine(Dir, "RDR2"), ["UninstallString"] = "\"C:\\x\\Launcher.exe\" -enableFullMode -uninstall=rdr2" };
        var s = Scan(r);
        var u = Assert.Single(s.Ubisoft()); Assert.Equal(("Far Cry 9", "uplay://launch/274/0"), (u.Name, u.Link));
        var a = Assert.Single(s.Amazon()); Assert.Equal("amazon-games://play/11-ab", a.Link);
        Assert.True(Opener.Allowed(u.Link!) && Opener.Allowed(a.Link!));
        var d = Assert.Single(s.Rockstar()); Assert.Equal(("rockstar:rdr2", client, $"-launchTitleInFolder \"{Path.Combine(Dir, "RDR2")}\""), (d.Id, d.Exe, d.Arguments));
    }
    [Fact] public void Ea_games_start_with_the_program_in_their_note()
    {
        const string note = """<game><contentIDs><contentID>1026023</contentID></contentIDs><runtime><launcher uid="1"><filePath>[HKEY_LOCAL_MACHINE\SOFTWARE\EA Games\BF\Install Dir]trial.exe</filePath><trial>1</trial></launcher><launcher uid="2"><filePath>[HKEY_LOCAL_MACHINE\SOFTWARE\EA Games\BF\Install Dir]bf.exe</filePath><trial>0</trial></launcher></runtime></game>""";
        Put("BF/__Installer/installerdata.xml", note); Put("Sims/__Installer/installerdata.xml", note.Replace("1026023", "77").Replace("bf.exe", "..\\..\\evil.exe"));
        var exe = Put("BF/bf.exe", "x"); var r = new FakeRegistry();
        foreach (var n in new[] { "BF", "Sims" }) r.All[@"HKLM\SOFTWARE\WOW6432Node\EA Games\" + n] = new() { ["Install Dir"] = Path.Combine(Dir, n) };
        var games = Scan(r).Ea();
        Assert.Equal(exe, games.Single(g => g.Id == "ea:1026023").Exe);
        Assert.Equal((null, "origin2://game/launch?offerIds=77"), (games.Single(g => g.Id == "ea:77").Exe, games.Single(g => g.Id == "ea:77").Link));   // never a program outside its folder
        Assert.Equal((null, null), StoreScan.OfInstaller("<a"));
    }
    [Fact] public void Xbox_games_start_by_name_also_when_their_file_was_picked()
    {
        const string all = @"HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages\"; var r = new FakeRegistry();
        Put("sot/AppxManifest.xml", """<Package xmlns="http://x"><Applications><Application Id="Game"/></Applications></Package>""");
        Put("sot/MicrosoftGame.config", """<Game><Identity Name="Studio.CaveGame"/><ExecutableList><Executable Name="Bin/Cave.exe"/></ExecutableList><ShellVisuals DefaultDisplayName="ms-resource:x"/></Game>"""); var exe = Put("sot/Bin/Cave.exe", "x");
        Put("calc/AppxManifest.xml", "<Package/>");
        r.All[all + "Studio.CaveGame_1.0.0.0_x64__abc123"] = new() { ["PackageRootFolder"] = Path.Combine(Dir, "sot") };
        r.All[all + "Some.Calculator_1.0.0.0_x64__abc123"] = new() { ["PackageRootFolder"] = Path.Combine(Dir, "calc") };
        var g = Assert.Single(Scan(r).Xbox());
        Assert.Equal(("Cave Game", @"shell:AppsFolder\Studio.CaveGame_abc123!Game"), (g.Name, g.Link));
        Assert.Equal(g.Link, Scan(r).AppOfFile(exe)); Assert.Null(Scan(r).AppOfFile(Put("plain/a.exe", "x")));
        Assert.Equal("Cave.exe", StoreScan.GameProgram(Path.Combine(Dir, "sot")));
    }
    [Fact] public void Games_with_their_own_launcher_and_nothing_twice()
    {
        var exe = Put("Roblox/RobloxPlayerBeta.exe", "x"); Put("osu/osu!.exe", "x"); Put("steamapps/common/Warframe/Warframe.exe", "x"); var r = new FakeRegistry(); const string mine = @"HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\";
        r.All[mine + "roblox-player"] = new() { ["DisplayName"] = "Roblox Player for me", ["DisplayIcon"] = exe + ",0" };
        r.All[mine + "osu"] = new() { ["DisplayName"] = "osu!", ["InstallLocation"] = Path.Combine(Dir, "osu") };
        r.All[mine + "w"] = new() { ["DisplayName"] = "Warframe", ["InstallLocation"] = Path.Combine(Dir, "steamapps/common/Warframe") };
        r.All[mine + "o"] = new() { ["DisplayName"] = "Warframes Wiki", ["InstallLocation"] = Path.Combine(Dir, "osu") };
        var games = new StoreScan(r, "/gone", "/gone", "/gone", "/gone").All();
        Assert.Equal(["Roblox", "osu!"], games.Select(g => g.Name).Order(StringComparer.Ordinal));
        Assert.Equal(("roblox:player", exe), (games.Single(g => g.Store == Store.Roblox).Id, games.Single(g => g.Store == Store.Roblox).Exe));
        Assert.True(Launcher.ByFile(games[0]));
        Assert.False(StoreScan.OfItsOwn("/")); Assert.False(StoreScan.OfItsOwn("relative"));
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
    [Fact] public void Old_shortcuts_get_their_program_and_keep_their_notes()
    {
        List<Library.Own> own = [new() { Id = "own:a", Name = "Mine", Exe = "a.lnk" }, new() { Id = "own:b", Name = "Lost", Exe = "b.lnk" }];
        var behind = new Dictionary<string, (string, string, string?)> { ["a.lnk"] = ("game.exe", "-x", "dir"), ["b.lnk"] = ("b.lnk", "", null) };
        Assert.True(Library.Follow(own, behind));
        Assert.Equal(("own:a", "Mine", "game.exe", "-x", "dir"), (own[0].Id, own[0].Name, own[0].Exe, own[0].Arguments, own[0].Work));
        Assert.Equal("b.lnk", own[1].Exe);
        Assert.False(Library.Follow(own, behind));
    }
    [Fact] public void The_same_program_with_other_arguments_is_another_game()
    {
        List<Library.Own> own = [new() { Id = "own:a", Exe = @"C:\emu.exe", Arguments = "one.rom" }];
        Assert.Equal("own:a", Library.Same(own, @"c:\EMU.exe", "one.rom")?.Id);
        Assert.Equal("own:a", Library.Same(own, @"C:\emu.exe", "")?.Id);
        Assert.Null(Library.Same(own, @"C:\emu.exe", "two.rom"));
    }
    [Fact] public void A_removed_program_leaves_nothing_behind()
    {
        var n = new Library.Notes { Own = [new() { Id = "own:a" }, new() { Id = "own:b" }], Favorites = ["own:a", "own:b"], Hidden = ["own:a"], Raised = ["own:a"], Covers = { ["own:a"] = "x" }, Collections = [new() { Name = "c", Games = ["own:a", "own:b"] }] };
        Library.Forget(n, "own:a");
        Assert.Equal("own:b", Assert.Single(n.Own).Id);
        Assert.Equal(["own:b"], n.Favorites); Assert.Equal(["own:b"], n.Collections[0].Games);
        Assert.Empty(n.Hidden); Assert.Empty(n.Raised); Assert.Empty(n.Covers);
    }
    [Fact] public void An_own_program_that_is_gone_counts_as_not_installed() => Assert.False(Assert.Single(Library.Merge([], [], new() { Own = [new() { Id = "own:a", Name = "x", Exe = "/gone.exe" }] })).Installed);
    [Theory] [InlineData("Pok\u00C3\u00A9 Game\u00C2\u00AE", "Poké Game")] [InlineData("Café Zoë", "Café Zoë")] [InlineData("Über™", "Über")] [InlineData("Ори", "Ори")]
    public void Names_in_the_wrong_alphabet_are_mended(string name, string right) => Assert.Equal(right, Library.Mended(name));
    [Fact] public async Task A_missing_program_says_so_instead_of_starting()
    {
        Text.Use("en");
        Assert.Contains("gone", await new Launcher().Play(new Game { Id = "own:a", Name = "x", Store = Store.Own, Exe = "/gone.exe" }));
    }
}

public class TasteTests
{
    private static ShopItem Item(int id, int[] tags, int[]? players = null) => new() { Id = id, Name = $"g{id}", Tags = tags, Weights = [.. tags.Select((_, i) => 1000.0 - 100 * i)], Players = players ?? [2], Positive = 90, Reviews = 5000 };

    [Fact] public void Games_that_fit_come_first_and_others_not_at_all()
    {
        var t = new Taste { Genres = [Genre.Puzzle] };
        var all = Picks.Choose([Item(1, [19]), Item(2, [19, 5537]), Item(3, [1664, 5537])], t, 1);
        Assert.Equal([3, 2], all.Select(p => p.Item.Id));
    }
    [Fact] public void Who_plays_with_friends_gets_games_for_friends()
    {
        var t = new Taste { Genres = [Genre.Action], Company = Company.Friends };
        Assert.Equal(2, Picks.Choose([Item(1, [19], [2]), Item(2, [19], [2, 9])], t, 1)[0].Item.Id);
    }
    [Fact] public void Without_answers_nothing_is_suggested() => Assert.Null(Picks.Score(Item(1, [19]), new Taste(), 1));
    [Fact] public void Tonight_prefers_what_fits_the_mood_and_can_start()
    {
        Game G(int id, bool here) => new() { Id = $"steam:{id}", Name = "x", Store = Store.Steam, SteamId = id, Installed = here, Minutes = 60 };
        var facts = new Dictionary<int, ShopItem> { [1] = Item(1, [1654]), [2] = Item(2, [4026]), [3] = Item(3, [1654]) };
        for (var seed = 0; seed < 20; seed++) Assert.Equal("steam:1", Picks.Tonight([G(3, false), G(2, true), G(1, true)], facts, Mood.Relaxed, Pace.Any, seed, new(2026, 1, 1))[0].Id);
        Assert.Empty(Picks.Tonight([], facts, Mood.Any, Pace.Any, 1, new(2026, 1, 1)));
    }
    [Fact] public void Reads_words_with_their_weight_and_ways_to_play()
    {
        var i = Assert.Single(SteamShop.Parse(JsonNode.Parse("""{"response":{"store_items":[{"appid":620,"name":"P","tags":[{"tagid":2,"weight":50},{"tagid":1,"weight":100}],"categories":{"supported_player_categoryids":[2,9]}}]}}""")!));
        Assert.Equal([1, 2], i.Tags); Assert.Equal(0.5, Picks.Share(i, 2)); Assert.Equal([2, 9], i.Players);
    }
    [Fact] public void Every_answer_has_a_name_and_words_on_Steam()
    {
        foreach (var g in Enum.GetValues<Genre>()) { Assert.NotEmpty(g.Title()); Assert.NotEmpty(g.Reason()); Assert.NotEmpty(g.Tags()); }
        var ids = TasteWords.Groups.SelectMany(g => g.Tags).Select(t => t.Id).ToList(); Assert.Equal(ids.Count, ids.Distinct().Count());
    }
}

public class PriceTests
{
    [Fact] public void Reads_the_lowest_price()
    {
        var p = LowestPrice.Parse(JsonNode.Parse("""{"cheapestPriceEver":{"price":"5.00","date":1700000000},"deals":[{"storeID":"7","dealID":"b%2B","price":"9","retailPrice":"30"},{"storeID":"1","dealID":"a","price":"12","retailPrice":"20"}]}"""))!;
        Assert.Equal(0.25, p.Share); Assert.EndsWith("dealID=b%2B", p.Offer);
        Assert.Equal(LowestPrice.Verdict.Best, p.Say(0.25)); Assert.Equal(LowestPrice.Verdict.Good, p.Say(0.4)); Assert.Equal(LowestPrice.Verdict.Wait, p.Say(1));
    }
    [Theory] [InlineData("[]")] [InlineData("{}")] [InlineData("""{"cheapestPriceEver":{"price":"1","date":0}}""")] [InlineData("""{"cheapestPriceEver":{"price":"1","date":1700000000},"deals":[]}""")]
    public void Odd_answers_are_no_price(string s) => Assert.Null(LowestPrice.Parse(JsonNode.Parse(s)));
    [Fact] public void A_strange_offer_is_not_opened() => Assert.Null(LowestPrice.Parse(JsonNode.Parse("""{"cheapestPriceEver":{"price":"1","date":1700000000},"deals":[{"storeID":"1","dealID":"x&y=1","price":"1","retailPrice":"2"}]}"""))!.Offer);
}

public class PlayLogTests : InFolder
{
    [Fact] public void Counts_days_and_survives_a_restart()
    {
        var file = Path.Combine(Dir, "playtime.json"); var today = new DateTime(2026, 5, 10, 20, 0, 0);
        var log = new PlayLog(file); log.Add("a", TimeSpan.FromMinutes(30), today); log.Add("b", TimeSpan.FromMinutes(15), today); log.Add("a", TimeSpan.FromMinutes(60), today.AddDays(-6)); log.Add("a", TimeSpan.FromMinutes(60), today.AddDays(-7));
        var week = new PlayLog(file).Week(today);
        Assert.Equal([60, 0, 0, 0, 0, 0, 45], week.Select(d => d.Minutes));
    }
}

public class BoostTests : InFolder
{
    [Fact] public void Games_with_protection_are_left_alone()
    {
        Assert.False(Boost.Guarded(Dir)); Put("game/bin/EasyAntiCheat/x.dll", ""); Assert.True(Boost.Guarded(Dir)); Assert.False(Boost.Guarded(null));
    }
    [Theory] [InlineData("bin/GameGuard/x.des")] [InlineData("XIGNCODE/x.xem")] [InlineData("bin/x3.xem")]
    public void GameGuard_and_XIGNCODE_count_as_protection(string file) { Put(file, ""); Assert.True(Boost.Guarded(Dir)); }
    [Fact] public void Medium_stands_up_while_it_starts_something()
    {
        Assert.Equal(7, Boost.Plainly(() => 7));
        if (!OperatingSystem.IsWindows()) return;
        using var me = System.Diagnostics.Process.GetCurrentProcess(); var before = me.PriorityClass;
        try
        {
            Boost.Begin();
            Assert.Equal(System.Diagnostics.ProcessPriorityClass.Normal, Boost.Plainly(() => { me.Refresh(); return me.PriorityClass; }));
            me.Refresh(); Assert.Equal(System.Diagnostics.ProcessPriorityClass.BelowNormal, me.PriorityClass);
        }
        finally { Boost.End(); me.PriorityClass = before; }
    }
    [Theory] [InlineData(false, System.Diagnostics.ProcessPriorityClass.AboveNormal)] [InlineData(true, System.Diagnostics.ProcessPriorityClass.Normal)]
    public void A_running_game_goes_first_until_it_ends(bool guarded, System.Diagnostics.ProcessPriorityClass wanted)
    {
        if (!OperatingSystem.IsWindows()) return;
        if (guarded) Put("BattlEye/BEService.exe", "");
        using var me = System.Diagnostics.Process.GetCurrentProcess(); var before = me.PriorityClass;
        using var game = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("ping", "-n 30 127.0.0.1") { CreateNoWindow = true, UseShellExecute = false })!;
        try
        {
            game.PriorityClass = System.Diagnostics.ProcessPriorityClass.Normal;
            Boost.Begin(); me.Refresh(); Assert.Equal(System.Diagnostics.ProcessPriorityClass.BelowNormal, me.PriorityClass);
            Boost.Lift(new Game { Id = "x", Name = "x", Folder = Dir }, [game.Id, 999_999]);
            game.Refresh(); Assert.Equal(wanted, game.PriorityClass);
            Boost.End(); me.Refresh(); Assert.Equal(System.Diagnostics.ProcessPriorityClass.Normal, me.PriorityClass);
            game.Refresh(); Assert.Equal(System.Diagnostics.ProcessPriorityClass.Normal, game.PriorityClass);
        }
        finally { Boost.End(); game.Kill(); me.PriorityClass = before; }
    }
    [Fact] public void Windows_tells_its_power_plan() { if (OperatingSystem.IsWindows()) Assert.NotNull(Boost.Plan()); }
}

public class OpenerTests
{
    [Fact] public void Of_Windows_settings_only_game_mode_opens() { Assert.True(Opener.Allowed(Opener.GameMode)); Assert.False(Opener.Allowed("ms-settings:privacy")); }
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
    [Fact] public void With_nothing_unlocked_the_pictures_are_grey()
    {
        var all = J("""{"response":{"achievements":[{"internal_key":1,"localized_name":"One","icon":"c","icon_gray":"d"}]}}""");
        Assert.EndsWith("/d", Assert.Single(SteamShop.ParseAchievements(all, J("""{"response":{}}"""), 620)).Icon);
        // Without an answer about the user there is nothing to tell apart.
        Assert.EndsWith("/c", Assert.Single(SteamShop.ParseAchievements(all, null, 620)).Icon);
    }
    [Fact] public void News_lose_their_markup()
    {
        var n = SteamShop.ParseNews(J("""{"appnews":{"newsitems":[{"gid":"1","title":" Patch ","date":1700000000,"contents":"[h1]Hi[/h1] [img]{STEAM_CLAN_IMAGE}/x.png[/img][b]there[/b] &amp; all","tags":["patchnotes"]}]}}"""), 5)!;
        Assert.Equal("Hi there & all", n[0].Text); Assert.True(n[0].Patch);
    }
    [Fact] public void Dollars_in_the_money_of_a_country()
    {
        Text.Use("de"); Assert.All(PriceRegion.Currencies.Keys, c => Assert.False(PriceRegion.Name(c) == c)); Assert.Equal("Österreich", PriceRegion.Name("AT")); Text.Use("en"); Assert.Equal("Austria", PriceRegion.Name("AT"));
        var r = Rates.Parse("<Cube currency='USD' rate='1.25'/><Cube currency='GBP' rate='0.8'/><Cube currency='X' rate='1'/>")!;
        Assert.Equal(2, r.Count); Assert.Equal(0.8, Rates.PerDollar("EUR", r)!.Value, 6); Assert.Equal(0.64, Rates.PerDollar("GBP", r)!.Value, 6); Assert.Null(Rates.PerDollar("UAH", r)); Assert.Null(Rates.Parse("<html>"));
        Assert.Equal("$10.00", PriceRegion.Money(10, "UAH", null)); Assert.Equal("≈ 8,00\u00a0€", PriceRegion.Money(10, "EUR", 0.8)); Assert.Equal("$10.00", PriceRegion.Money(10, "USD", 1)); Assert.Equal("≈ £6.40", PriceRegion.Money(10, "GBP", 0.64).Replace(',', '.'));
        Assert.Equal("EUR", PriceRegion.Currencies["SE"]); Assert.Equal("PLN", PriceRegion.Currencies["PL"]); Assert.Equal(PriceRegion.Currencies.Count, PriceRegion.Choices.Count());
    }
    [Fact] public void CheapShark_gifts_are_new_and_open_through_its_link()
    {
        string D(string store, string name, string price, long at, string id = "a%2B1") => $$"""{"storeID":"{{store}}","title":"{{name}}","gameID":"{{name}}","dealID":"{{id}}","salePrice":"{{price}}","normalPrice":"9.99","steamAppID":null,"lastChange":{{at}},"thumb":"http://x/a.jpg"}""";
        var now = DateTimeOffset.FromUnixTimeSeconds(2_000_000).UtcDateTime;
        var all = Offers.ParseShark(J($"[{D("25", "gift", "0.00", 1_900_000)},{D("25", "always", "0.00", 1_000_000)},{D("7", "sale", "2.00", 1_900_000)},{D("3", "other", "0.00", 1_900_000)},{D("7", "bad", "0.00", 1_900_000, "x&y")}]"), now)!;
        var g = Assert.Single(all);
        Assert.Equal("gift", g.Name); Assert.Equal("$9.99", g.Before); Assert.Null(g.Wide);
        Assert.Equal("https://www.cheapshark.com/redirect?dealID=a%2B1", g.Link);
        // CheapShark numbers the game, not the store's copy of it.
        Assert.Equal([Store.Epic, Store.Gog], Offers.ParseShark(J($"[{D("25", "both", "0.00", 1_900_000)},{D("7", "both", "0.00", 1_900_000)}]"), now)!.Select(o => o.Store));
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
    [Fact] public void Tickets_only_go_to_Steam()
    {
        var r = SteamAccount.Refreshed(JsonNode.Parse("""{"success":true,"login_url":"https://store.steampowered.com/login/settoken","steamID":"7","nonce":"n","auth":"a","x":"y"}"""));
        Assert.Equal("https://store.steampowered.com/login/settoken", r!.Value.Address); Assert.Equal(3, r.Value.Form.Count);
        Assert.Null(SteamAccount.Refreshed(JsonNode.Parse("""{"success":true,"login_url":"https://steampowered.com.evil.example/x","nonce":"n"}""")));
        Assert.Null(SteamAccount.Refreshed(JsonNode.Parse("""{"success":false,"error":15}""")));
        var all = JsonNode.Parse("""{"steamID":"7","transfer_info":[{"url":"https://evil.example/login/settoken","params":{"nonce":"e","auth":"e"}},{"url":"https://steamcommunity.com/login/settoken","params":{"nonce":"c","auth":"c"}},{"url":"https://store.steampowered.com/login/settoken","params":{"nonce":"s","auth":"t"}}]}""");
        Assert.Equal(("7", "s", "t"), SteamAccount.SignedInAt(all, "https://store.steampowered.com/") is { } s ? (s.Form["steamID"], s.Form["nonce"], s.Form["auth"]) : default);
        Assert.Equal("c", SteamAccount.SignedInAt(all, "https://steamcommunity.com/")!.Value.Form["nonce"]); Assert.Null(SteamAccount.SignedInAt(JsonNode.Parse("""{"success":false}"""), "https://steamcommunity.com/"));
    }
    [Fact] public void A_sale_is_told_once()
    {
        static ShopItem I(int id, long cents, int off) => new() { Id = id, Name = $"G{id}", Price = new($"{cents}", cents, null, off, null) };
        var told = new Dictionary<int, long>();
        Assert.Equal([1], Sales.News([I(1, 500, 50), I(2, 1000, 0)], told).Select(i => i.Id));
        Assert.Empty(Sales.News([I(1, 500, 50)], told)); Assert.Single(Sales.News([I(1, 400, 60)], told));
        Assert.Empty(Sales.News([I(1, 1000, 0)], told)); Assert.Single(Sales.News([I(1, 500, 50)], told));   // over, then again
        Assert.Contains("50", Sales.Words([I(1, 500, 50)]).Text); Assert.Contains("2", Sales.Words([I(1, 500, 50), I(2, 5, 9)]).Title);
    }
    [Fact] public void Family_games_are_only_what_others_lend()
    {
        Assert.Equal("12345", SteamAccount.ParseFamily(JsonNode.Parse("""{"response":{"family_groupid":"12345"}}"""))); Assert.Null(SteamAccount.ParseFamily(JsonNode.Parse("""{"response":{"family_groupid":"0"}}""")));
        var g = Assert.Single(SteamAccount.ParseFamilyGames(JsonNode.Parse("""{"response":{"apps":[{"appid":620,"owner_steamids":["2"],"name":"Portal 2","app_type":1},{"appid":5,"owner_steamids":["2"],"name":"No","exclude_reason":3},{"appid":6,"owner_steamids":["1","2"],"name":"Mine"},{"appid":7,"owner_steamids":["2"],"name":"Tool","app_type":4}]}}"""), "1")!);
        Assert.Equal((620, true, true), (g.SteamId, g.Shared, g.Owned));
        // Installed as well: it stays one game and is still marked as lent.
        var one = Assert.Single(Library.Merge([g with { Shared = false, Installed = true }], [g], new())); Assert.True(one is { Installed: true, Shared: true });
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

public class PadChoiceTests
{
    [Fact] public void The_controller_in_use_counts()
    {
        Assert.Null(Pad.Choose([false, false, false, false], new bool[4], 0));
        Assert.Equal(1, Pad.Choose([true, true, false, false], [false, true, false, false], 0));
        Assert.Equal(1, Pad.Choose([true, true, false, false], new bool[4], 1));
        Assert.Equal(0, Pad.Choose([true, false, false, false], new bool[4], 1));
    }
    [Fact] public void A_page_that_fails_does_not_get_the_same_press_again()
    {
        var p = new Pad(); var times = 0; p.Pressed += _ => { times++; throw new InvalidOperationException(); };
        Assert.Throws<InvalidOperationException>(() => p.Take(0x1000, 0, 0, 0, new(2026, 1, 1))); p.Take(0x1000, 0, 0, 0, new(2026, 1, 1));
        Assert.Equal(1, times);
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
        Assert.Equal("{ damaged", File.ReadAllText(Assert.Single(Directory.GetFiles(Dir, "library.json.*.bad")))); Assert.Equal(["a"], Paths.Load<Library.Notes>(p)!.Favorites);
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
        Assert.Equal(TimeSpan.FromMinutes(1), Offers.Keep(new([], [], Dollars: true)));
    }
}

public class PictureTests
{
    [Theory] [InlineData(CaseStyle.Plain)] [InlineData(CaseStyle.Console)] [InlineData(CaseStyle.Jewel)] [InlineData(CaseStyle.Box)] [InlineData(CaseStyle.Cartridge)] [InlineData(CaseStyle.Metal)] [InlineData(CaseStyle.Acrylic)]
    public void Every_case_draws_with_and_without_art(CaseStyle style)
    {
        using var art = new SKBitmap(600, 900); art.Erase(SKColors.OrangeRed);
        using var a = Cases.Draw(art, false, "Game", 600, new(style, 0x2F6BDE, CaseFinish.Foil, true, CaseSticker.Star, true)); using var b = Cases.Draw(null, false, "A very long name that has to be broken somewhere, or it runs out", 150, new(style));
        Assert.True(a.Width >= 400 && b.Height > 150);
    }
    [Theory] [InlineData(DiscStyle.Vinyl)] [InlineData(DiscStyle.Gold)] [InlineData(DiscStyle.Clear)]
    public void A_disc_has_two_sides(DiscStyle style) { var u = Cases.Under(style); Assert.Equal(u.Width, u.Height); Assert.Same(u, Cases.Under(style)); }
    /// <summary>Made by the Mac edition (ParcelTests.swift): a game, a collection, a look and a gift.</summary>
    private static readonly string[] fromTheMac =
    [
        "MEDIUM1-q1ZKK8rPVbJS8s1MVNJRSk/MTS1WsoquVspMUbIyMzLQUcoDCgHlA/KLShJzFIyUamN1lLIz84DSYNVATXn5JSAVLonFCrmlxcUlCimlCsUFmak5qXmKCh/m961TeNQw7/CSw9sO73nUMEepFgA",
        "MEDIUM1-q1ZKK8rPVbJS8s1MVNJRSk/MTS1WsoquVspMUbIyMzLQUcoDCgHlA/KLShJzFIyUanWqYWKumXkKqZnpqXmpxQrBBZmpOUq1sTpK2Zl5QL1KOZnFJUATSzJLckBq3Q7vKVKoKk/NVKoFAA",
        "MEDIUM1-DYyxDsJQCAB/pWGW4U0aVwcn/YeXQl9JEUwh6aD+u4yX3N0HiEOGwRUeDV+cXbGd26XdcKhHoHm8xRgj+47GBw5XghNsYlSRum9FsbIuhZG728BDiHHRnpWJak1IYi4vJZXLu9dk+k7PPq8Jvz8",
        "MEDIUM1-FYyxCgIxEER/5Zz6FswVKunEwurAXiwC2QvBZCPZiMVx/26unHnzZoVnjUFgMRvK3FwiczYXc6OQiipJ0U8UJm2ukvCPQkkeI5Za8i5F10NwmRX2uSJ62NN0HCG96vxRar8cJmyvEe8oHSPEpXVJStsX15RYh/u38QHbHw"
    ];
    [Fact] public void Parcels_of_the_mac_can_be_read()
    {
        var all = fromTheMac.Select(x => { var p = Parcel.Read("Schau mal:\n" + x + "\nBis später", out var broken); Assert.False(broken); return p!; }).ToArray();
        Assert.Equal((ParcelKind.Game, "Mia", "Das musst du spielen! 🎮 „äöü“", new ParcelItem(620, "Portal 2")), (all[0].Kind, all[0].From, all[0].Note, all[0].Games.Single()));
        Assert.Equal((ParcelKind.List, "Für zwei"), (all[1].Kind, all[1].Title)); Assert.Equal([new(620, "Portal 2"), new(null, "Ein eigenes Spiel")], all[1].Games);
        var gold = CaseDesign.Read("M1-metal-17181C-gloss-nospine-star-new-gold");
        Assert.Equal((ParcelKind.Look, "Gold | Nacht", gold, new ShelfLook(ShelfFloor.Strong, ShelfSpacing.Wide, ShelfLean.Flat, ShelfSpin.Still, false)), (all[2].Kind, all[2].Title, all[2].Design, all[2].Shelf));
        Assert.Equal((ParcelKind.Gift, "Alles Gute!", gold), (all[3].Kind, all[3].Note, all[3].Design));
        Assert.All(all, p =>
        {
            var back = Parcel.Read(p.Message, out _)!; Assert.Equal(p with { Games = [] }, back with { Games = p.Games.Count == 0 ? back.Games : [] }, (a, b) => a.Kind == b.Kind && a.Title == b.Title && a.From == b.From && a.Note == b.Note && a.Design == b.Design && a.Shelf == b.Shelf);
            Assert.Equal(p.Games, back.Games); Assert.Null(Parcel.Read(p.Code[..^9], out var broken)); Assert.True(broken);
        });
        if (Environment.GetEnvironmentVariable("PARCELS") is { } file) File.WriteAllLines(file, all.Select(p => p.Code));
    }
    [Fact] public async Task Discs_travel_as_links_and_files()
    {
        var p = new Parcel(ParcelKind.Game) { From = "Mia", Note = string.Concat(Enumerable.Range(0, 40).Select(n => (char)(0x3040 + n * 7))), Games = [new(620, "Portal 2: \"Zwei\"/2")] };
        // Nothing in a link that a browser or a chat would change.
        Assert.Matches("^MEDIUM1-[A-Za-z0-9_-]+$", p.Code); Assert.True(p.FitsLink); Assert.EndsWith(Parcel.Page + "#" + p.Code, p.Message);
        Assert.Equal("Portal 2 Zwei 2.medium", p.FileName);
        Assert.Equal(p.Note, Parcel.Read(Arrivals.TextOf(["medium://open/" + p.Code + "/"])!, out _)!.Note);
        Assert.Equal(p.Note, Parcel.Read(p.Message, out _)!.Note);
        Assert.Null(Arrivals.TextOf([])); Assert.Null(Arrivals.TextOf(["--after", "12"])); Assert.Null(Arrivals.TextOf(["medium://pair/x"]));
        var f = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".medium"); File.WriteAllText(f, p.FileText);
        try { Assert.Equal(p.Note, Parcel.Read(Arrivals.TextOf([f])!, out _)!.Note); } finally { File.Delete(f); }
        Assert.Null(Parcel.Read(Arrivals.TextOf([f])!, out _));   // gone: nothing in it, but it is told
        // From one Medium to the other.
        using var way = new MemoryStream(); await Arrivals.Send(way, p.Message, default); way.Position = 0; Assert.Equal(p.Message, await Arrivals.Receive(way, default));
        using var bare = new MemoryStream(); await Arrivals.Send(bare, null, default); bare.Position = 0; Assert.Null(await Arrivals.Receive(bare, default));
        // A big collection only fits a file.
        Assert.False(new Parcel(ParcelKind.List) { Title = "x", Games = [.. Enumerable.Range(1, 200).Select(n => new ParcelItem(n * 7919, "Spiel " + n * 104729 % 9973))] }.FitsLink);
    }

    [Fact] public void Gifts_carry_their_stickers()
    {
        var p = new Parcel(ParcelKind.Gift) { Design = CaseDesign.Read("M1-metal-17181C-gloss-nospine-star-new-gold"), Stickers = Sticker.Read("trophy:300,250,320,-12;own-0123456789abcdef:1,2,300,0"), Games = [new(620, "Portal 2")] };
        Assert.Equal(["trophy"], Parcel.Read(p.Code, out _)!.Stickers!.Select(s => s.Kind));   // own pictures stay where they are
        Assert.Empty(Parcel.Read((p with { Stickers = [] }).Code, out _)!.Stickers!);
    }

    /// <summary>The same code stands in ParcelTests.swift.</summary>
    [Fact] public void Packages_keep_their_paper()
    {
        var p = Parcel.Read("MEDIUM1-FY69CsIwFEZfJdw5kfw0EtPJ4uDiLCIOscY2SBNJo0VK393b8XA-Ps4MrxAfYKFzgwcKz5wGpFNwCDEVj3BJH9K7ryclkZJ_pPRh3KCesnujPgt2aPR-17Deu1xGdk8T2hTRta5YoTU1SlOpOGVC1l1njebUSE4l51Twus1pitZsOVW4EShFhQ9r0gj2OkPAQiEqrXACcS21cHQPtMtt-QM", out _)!; var w = p.Wrapping!;
        Assert.Equal("W1-DB5A9B-hearts-bow", w.Code); Assert.Equal(["cat", "gg", "crown"], w.Stickers.Select(s => s.Kind)); Assert.Same(w, p.Paper);
        // The user's own pictures stay where they are.
        var back = Parcel.Read((p with { Wrapping = w with { Stickers = [.. w.Stickers, new("own-0123456789abcdef", 1, 2)] } }).Code, out _)!.Wrapping!;
        Assert.Equal(w.Code, back.Code); Assert.Equal(w.Stickers, back.Stickers);
        foreach (var bad in new[] { null, "", "W1-DB5A9B-hearts", "W1-DB5A9B-lava-bow", "W1-XYZXYZ-dots-bow", "W2-DB5A9B-dots-bow", "W1-DB5A9B-dots-maybe" }) Assert.Null(Wrapping.Read(bad));
        foreach (var c in Wrapping.Colors) foreach (var q in Enum.GetValues<PaperPattern>()) Assert.Equal(new Wrapping(c, q, true).Code, Wrapping.Read(new Wrapping(c, q, true).Code)!.Code);
        // Older ones say nothing about their paper.
        var old = new Parcel(ParcelKind.Game) { Games = [new(620, "Portal 2")] }; Assert.Null(Parcel.Read(old.Code, out _)!.Wrapping); Assert.Equal((PaperPattern.Plain, false), (old.Paper.Pattern, old.Paper.Bow));
        Assert.Equal("W1-2F6BDE-play-bow", new Parcel(ParcelKind.Gift) { Design = new(CaseStyle.Metal, 0x2F6BDE) }.Paper.Code);
        Assert.Equal(new MailPose(1, 0, 0, 0, 0), MailPose.Opening(0)); Assert.Equal(new MailPose(0, 1, 1, 1, 1), MailPose.Opening(MailPose.Opens));
    }

    [Fact] public void Parcels_from_strangers_are_read_with_care()
    {
        foreach (var bad in new[] { null, "", "Hallo", "MEDIUM2-abc" }) { Assert.Null(Parcel.Read(bad, out var broken)); Assert.False(broken); }
        foreach (var bad in new[] { "MEDIUM1-", "MEDIUM1-????", "MEDIUM1-AAAA" }) { Assert.Null(Parcel.Read(bad, out var broken)); Assert.True(broken); }
        var much = new Parcel(ParcelKind.List) { Title = new('t', 500), From = "a\u202Eb\nc", Note = new('n', 9000), Games = [.. Enumerable.Range(0, 900).Select(i => new ParcelItem(i == 0 ? -5 : i, $"Spiel {i}"))] };
        var p = Parcel.Read(much.Code, out _)!;
        Assert.Equal((Parcel.LongName, "ab c", Parcel.LongNote, Parcel.MostGames, (int?)null), (p.Title.Length, p.From, p.Note.Length, p.Games.Count, p.Games[0].Id));
        Assert.Null(Parcel.Read(new Parcel(ParcelKind.Gift) { Games = [new(620, "Portal 2")] }.Code, out var half)); Assert.True(half);
        Assert.Equal(CaseStyle.Metal, Parcel.Read("Hier: M1-metal-17181C-gloss-nospine-star-new-gold", out _)!.Design!.Style);
    }
    [Fact] public void Names_of_looks_stay_free() { Assert.Equal("A", LookTheme.Free("A", _ => false)); Assert.Equal("A 3", LookTheme.Free("A", n => n is "A" or "A 2")); }
    [Fact] public void Every_sticker_has_its_picture() => Assert.All(Enum.GetValues<CaseSticker>().Where(s => s != CaseSticker.None), s => Assert.True(Icon.Exists(CaseDesign.Look(s)!.Value.Icon)));
    [Fact] public void Stickers_for_all_games_show_where_a_case_has_none()
    {
        var s = Settings.Now; var g = new Game { Id = "test:stickers", Name = "A" }; var was = (s.CommonStickers, s.Stickers, s.Designs);
        try
        {
            s.CommonStickers = "star:0,500,300,0"; Assert.Equal(0, Sticker.On(g)!.Single().X);
            s.Stickers = new() { [g.Id] = "" }; Assert.Empty(Sticker.On(g)!);   // peeled off on purpose
            s.Stickers = []; s.Designs = new() { [g.Id] = "M1-metal-17181C-gloss-nospine-star-new-gold" }; Assert.Null(Sticker.On(g));   // its design brings one along
        }
        finally { (s.CommonStickers, s.Stickers, s.Designs) = was; }
    }
    [Fact] public void Games_started_in_Steam_are_seen()
    {
        var r = new FakeRegistry(); r.All[@"HKCU\Software\Valve\Steam"] = new() { ["RunningAppID"] = "10" }; r.All[@"HKCU\Software\Valve\Steam\Apps\20"] = new() { ["Running"] = "1" }; r.All[@"HKCU\Software\Valve\Steam\Apps\30"] = new() { ["Running"] = "0" };
        Assert.Equal([10, 20], Launcher.Open(r, [10, 20, 30, 40]).Order());
    }
    [Fact] public void Designs_travel_as_text()
    {
        const string code = "M1-metal-17181C-gloss-nospine-star-new-gold";   // the same one as in the Mac's tests
        var d = CaseDesign.Read(" " + code.ToLowerInvariant() + "\n")!;
        Assert.Equal(new CaseDesign(CaseStyle.Metal, 0x17181C, CaseFinish.Gloss, false, CaseSticker.Star, false, DiscStyle.Gold), d); Assert.Equal(code, d.Code);
        Assert.All(new[] { "", "M1", "M2-metal-17181C-gloss-nospine-star-new-gold", "M1-metal-17181-gloss-nospine-star-new-gold", "M1-1-17181C-gloss-nospine-star-new-gold", "M1-metal-+7181C-gloss-nospine-star-new-gold" }, c => Assert.Null(CaseDesign.Read(c)));
        for (var i = 0; i < 50; i++) { var n = d.Surprise(); Assert.NotEqual(d, n); Assert.Equal(n, CaseDesign.Read(n.Code)); }
        var t = LookTheme.Read(code + "|off-wide-flat-still-nodisc|A | B")!;
        Assert.Equal("A | B", t.Title); Assert.Equal(new ShelfLook(ShelfFloor.Off, ShelfSpacing.Wide, ShelfLean.Flat, ShelfSpin.Still, false), t.Shelf); Assert.Equal(t, LookTheme.Read(t.Line)); Assert.Null(LookTheme.Read("M1|x|y"));
        Assert.Null(ShelfLook.Read("nodisc")); Assert.Equal(new ShelfLook(), ShelfLook.Read(new ShelfLook().Code));
    }
    [Fact] public void The_news_are_those_of_this_version()
    {
        var all = News.All; Assert.Equal(Updates.Current, all[0].Version);
        Assert.All(all.SelectMany(n => n.Items), i => { Assert.True(Icon.Exists(i.Icon), i.Icon); Assert.NotEqual("", i.Title + i.Text); });
        Assert.Single(News.Since(all, "")); Assert.Empty(News.Since(all, all[0].Version)); Assert.Equal("1.0.4", News.Since(all, "1.0.3")[^1].Version);
    }
    [Fact] public void A_cover_hides_the_reflection_behind_it()
    {
        var front = Sheet.Tilt(500, 300, 1, 0, 1400); var side = Sheet.Tilt(650, 300, 0.84, 52 * Math.PI / 180, 1400);
        var (from, to) = Sheet.Seen(side, front, true, 300, 0);
        Assert.Equal(650, side.MapPoint((float)from, 0).X, 1); Assert.True(to > 1000);   // the cut lies on the front one's edge
    }
    [Fact] public void A_disc_shows_its_back_on_the_way_and_its_picture_at_the_end()
    {
        using var s = SKSurface.Create(new SKImageInfo(8, 8)); using var print = s.Snapshot(); var place = Sheet.Tilt(500, 300, 1, 0, 1400);
        bool Front(double p) => Sheet.Disc(print, place, 300, 0.5, p, 0).Any(i => i.Picture == print);
        Assert.False(Front(0.05)); Assert.False(Front(0.35)); Assert.True(Front(0.7)); Assert.True(Front(1));
        Assert.Equal(3, Sheet.Disc(print, place, 300, 0.5, 1, 0).Count());   // at rest nothing glints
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

public class AgeTests
{
    [Theory]
    [InlineData("16", 16)] [InlineData("e10", 10)] [InlineData("m", 17)] [InlineData("0", 0)] [InlineData("usk12", 12)] [InlineData("rp", null)] [InlineData("99", null)] [InlineData(null, null)]
    public void Reads_the_words_of_the_boards(string? word, int? years) => Assert.Equal(years, AgeRating.Years(word));

    [Fact] public void Reads_ratings_of_Steam()
    {
        var a = AgeRating.Parse(JsonNode.Parse("""{"response":{"store_items":[{"appid":1,"game_rating":{"rating":"16","descriptors":["Gewalt; In-Game Käufe (+zufällige Objekte); Chats"]}},{"appid":2},{"appid":3,"game_rating":{"rating":"12"},"content_descriptorids":[3]},{"appid":7,"game_rating":{"rating":"12","image_url":"public/shared/images/game_ratings/USK/12.png"}}]}}"""), DateTime.UtcNow)!;
        Assert.Equal(16, a[1].Age); Assert.Equal(3, a[1].Reasons.Length); Assert.Equal(4, a[1].Why().Count); Assert.Equal("default", a[1].Board);
        Assert.Null(a[2].Age); Assert.Null(a[2].Board);
        Assert.True(a[3].Raised); Assert.Equal(18, a[3].Age);
        Assert.Equal("USK", a[7].Board); Assert.False(a[7].Raised);
        Assert.Null(AgeRating.Parse(null, DateTime.UtcNow));
    }
    [Theory] [InlineData(0, 3)] [InlineData(6, 6)] [InlineData(10, 10)] [InlineData(12, 12)] [InlineData(13, 12)] [InlineData(17, 16)] [InlineData(18, 18)] [InlineData(21, 18)]
    public void Every_age_has_its_seal(int age, int group)
    {
        Assert.Equal(group, Seal.Group(age));
        Assert.All(Seal.Radii(group), r => Assert.InRange(r, 0.6, 1.001));   // never larger than its place
    }
    [Fact] public void A_rating_survives_the_disk()
    {
        var one = new Dictionary<int, AgeRating> { [5] = new() { Age = 16, Reasons = ["Gewalt"], Board = "USK", At = new(2026, 12, 24, 0, 0, 0, DateTimeKind.Utc) } };
        var back = System.Text.Json.JsonSerializer.Deserialize<Dictionary<int, AgeRating>>(System.Text.Json.JsonSerializer.Serialize(one, Json.Options), Json.Options)!;
        Assert.Equal(16, back[5].Age); Assert.Equal("USK", back[5].Board); Assert.Equal(["Gewalt"], back[5].Reasons);
    }
}

public class TurningTests
{
    [Fact] public void Letters_turn_one_after_the_other_from_the_side_of_the_movement()
    {
        double P(double t, int i, int way) => Turning.Part(t, i, 10, way, 0.15, 0.34);
        Assert.True(P(0.1, 0, 1) > P(0.1, 9, 1)); Assert.True(P(0.1, 9, -1) > P(0.1, 0, -1));
        Assert.All(Enumerable.Range(0, 10), i => { Assert.Equal(0, P(0, i, 1)); Assert.Equal(1, P(0.4901, i, 1), 6); });
        Assert.Equal(1, Turning.Part(9, 0, 1, 1, 0.15, 0.34));   // a single letter
    }
    [Fact] public void One_number_leaves_before_the_next_one_comes()
    {
        var s = new Seal(42);
        s.Show(16, 0); Assert.Equal((16, 1.0), s.Face);
        s.Show(18, 1); s.Step(0.05);
        Assert.Equal(16, s.Face.Number); Assert.InRange(s.Face.Facing, 0.5, 0.6);
        s.Show(6, 1); s.Step(0.02);   // flicked on: the old number goes on leaving instead of standing there again
        Assert.Equal(16, s.Face.Number); Assert.InRange(s.Face.Facing, 0.3, 0.4);
        s.Step(0.05); Assert.Equal((6, 0.0), s.Face);
        s.Step(0.3); Assert.Equal((6, 1.0), s.Face);
        s.Show(null, 1); s.Step(0.05); Assert.Equal(6, s.Face.Number);
    }
}

public class PhoneTests
{
    [Fact] public async Task GivesOnlyTheGamesFolder()
    {
        Assert.Null(PhoneFiles.RootOf(@"C:\Users\x\Downloads\setup.exe")); Assert.Null(PhoneFiles.RootOf(@"C:\Users\x\a.exe")); Assert.Null(PhoneFiles.RootOf(@"D:\a.exe"));
        Assert.Null(PhoneFiles.RootOf(@"C:\Windows\notepad.exe")); Assert.Null(PhoneFiles.RootOf(@"C:\Program Files\a.exe")); Assert.Null(PhoneFiles.RootOf(@"D:\Games\a.exe")); Assert.Null(PhoneFiles.RootOf(@"C:\Users\x\OneDrive\a.exe"));
        var dir = Directory.CreateTempSubdirectory("files").FullName;
        try
        {
            Directory.CreateDirectory(Path.Combine(dir, "Data")); File.WriteAllText(Path.Combine(dir, "Data", "a.txt"), "hello"); File.WriteAllText(Path.Combine(dir, "g.exe"), "MZ");
            var f = PhoneFiles.Read(dir, Path.Combine(dir, "g.exe"))!;
            Assert.Equal("g.exe", f.Exe); Assert.Equal(["Data/a.txt", "g.exe"], f.List.Select(x => x.Path).Order());
            var n = f.List.FindIndex(x => x.Path == "Data/a.txt");
            Assert.Equal(new DateTimeOffset(File.GetLastWriteTimeUtc(Path.Combine(dir, "Data", "a.txt"))).ToUnixTimeSeconds(), f.List[n].Date);
            Assert.Equal("ell"u8.ToArray(), await f.Piece(n, 1, 3)); Assert.Equal("o"u8.ToArray(), await f.Piece(n, 4, 1)); Assert.Empty((await f.Piece(n, 4, 100))!); Assert.Null(await f.Piece(9, 0, 1)); Assert.Null(await f.Piece(n, 0, 2 << 20));
        }
        finally { Directory.Delete(dir, true); }
    }

    private static readonly byte[] secret = [.. Enumerable.Range(0, 32).Select(i => (byte)i)], salt = [.. Enumerable.Range(100, 32).Select(i => (byte)i)];

    /// <summary>The same numbers as in the Mac's and the phone's tests: all three have to understand each other.</summary>
    [Fact] public void The_phone_and_the_Mac_seal_the_same_way()
    {
        var k = Wire.Key(secret, salt, "medium c2s");
        var d = Wire.Seal("hello"u8, k, 258);
        Assert.Equal("0d9b76c99dac35b0044a40a2a13e7749e6ec77a3da", Convert.ToHexStringLower(d));
        Assert.Equal("hello"u8.ToArray(), Wire.Open(d, k, 258));
        Assert.Null(Wire.Open(d, k, 259)); d[0] ^= 1; Assert.Null(Wire.Open(d, k, 258)); Assert.Null(Wire.Open([1, 2], k, 0));
    }
    [Fact] public void A_controller_survives_the_way()
    {
        var s = new PadState(0x1408, 7, 255, -32768, 32767, 1, -1); var b = new byte[12]; s.Write(b);
        Assert.Equal(s, PadState.Read(b));
        // Size, number, then the state: what the driver expects.
        var r = VirtualPadReport(3, s); Assert.Equal([20, 0, 0, 0, 3, 0, 0, 0], r[..8]); Assert.Equal(b, r[8..]);
    }
#pragma warning disable CA1416   // only bytes, no driver
    private static byte[] VirtualPadReport(int n, PadState s) => VirtualPad.Report(n, s);
    [Fact] public void The_driver_is_asked_with_its_own_numbers() { Assert.Equal(0x2AA004u, VirtualPad.Code(0x801)); Assert.Equal(0x2AE804u, VirtualPad.Code(0xA01, true)); Assert.Equal(0x2AA808u, VirtualPad.Code(0xA02)); }
#pragma warning restore CA1416

    /// <summary>A phone made of a few lines.</summary>
    private sealed class Fake : IDisposable
    {
        private readonly System.Net.Sockets.TcpClient c = new(); private readonly System.Net.Sockets.UdpClient u = new();
        private readonly int port; private byte[] c2s = [], s2c = [], udp = [], tag = []; private ulong sent, got;
        public Fake(int port) { this.port = port; c.Connect("127.0.0.1", port); c.ReceiveTimeout = 4000; }
        private void Out(byte[] d) { var h = new byte[4]; System.Buffers.Binary.BinaryPrimitives.WriteUInt32BigEndian(h, (uint)d.Length); c.GetStream().Write([.. h, .. d]); }
        private byte[]? In() { try { var h = new byte[4]; c.GetStream().ReadExactly(h); var d = new byte[System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(h)]; c.GetStream().ReadExactly(d); return d; } catch (IOException) { return null; } }
        public System.Text.Json.Nodes.JsonNode? Greet(byte[] key, bool pair, string id = "phone-0001")
        {
            var n = new byte[16]; Random.Shared.NextBytes(n);
            Out(System.Text.Encoding.UTF8.GetBytes($$"""{"v":1,"i":"{{id}}","n":"{{Convert.ToBase64String(n)}}","pair":{{(pair ? "true" : "false")}}}"""));
            if (Json.Parse(In()).At("n").Str() is not { } m) return null;
            byte[] both = [.. n, .. Convert.FromBase64String(m)];
            c2s = Wire.Key(key, both, "medium c2s"); s2c = Wire.Key(key, both, "medium s2c"); udp = Wire.Key(key, both, "medium udp");
            Say("""{"t":"hello","name":"Test"}""");
            var w = Hear(); tag = Convert.FromBase64String(w.At("tag").Str() ?? ""); return w;
        }
        public void Say(string s) => Out(Wire.Seal(System.Text.Encoding.UTF8.GetBytes(s), c2s, sent++));
        public System.Text.Json.Nodes.JsonNode? Hear() => In() is { } d ? Json.Parse(Wire.Open(d, s2c, got++)) : null;
        public void Press(ushort buttons, ulong n, bool spoil = false)
        {
            var b = new byte[14]; new PadState(buttons, 0, 0, 0, 0, 0, 0).Write(b); var d = Wire.Seal(b, udp, n); if (spoil) d[3] ^= 1;
            var no = new byte[8]; System.Buffers.Binary.BinaryPrimitives.WriteUInt64BigEndian(no, n);
            u.Send([1, .. tag, .. no, .. d], "127.0.0.1", port);
        }
        public byte[] Find(byte[] key) { var n = new byte[16]; u.Client.ReceiveTimeout = 2000; u.Send([2, .. n, .. Wire.Sign(key, "find", n)], "127.0.0.1", port); System.Net.IPEndPoint? from = null; return u.Receive(ref from); }
        public void Dispose() { c.Dispose(); u.Dispose(); }
    }

    [Fact] public async Task A_phone_pairs_once_and_comes_back_with_its_own_key()
    {
        var s = new PhoneServer(0); Phone? paired = null; var pads = new System.Collections.Concurrent.ConcurrentQueue<ushort>();
        s.Paired += p => paired = p; s.Pad += (_, p) => pads.Enqueue(p.Buttons); s.Message += (l, m) => { if (m.At("t").Str() == "library") s.Post(l, new System.Text.Json.Nodes.JsonObject { ["t"] = "library" }); };
        s.Know([], secret); Assert.True(s.Start());
        try
        {
            using (var wrong = new Fake(s.Bound)) Assert.Null(wrong.Greet(salt, true));   // another key gets nothing
            Assert.Null(paired);
            byte[] key;
            using (var a = new Fake(s.Bound)) { var w = a.Greet(secret, true); key = Convert.FromBase64String(w.At("key").Str()!); Assert.Equal("windows", w.At("platform").Str()); a.Say("""{"t":"library"}"""); Assert.Equal("library", a.Hear().At("t").Str()); }
            using (var again = new Fake(s.Bound)) Assert.Null(again.Greet(secret, true, "phone-0002"));   // the picture has done its work
            Assert.Equal(key, paired!.Key); Assert.Equal("Test", paired.Name);
            using var b = new Fake(s.Bound);
            Assert.Null(b.Greet(key, false).At("key"));
            Assert.Equal((byte[])[3, .. Wire.Sign(key, "here", new byte[16])], b.Find(key));
            b.Press(0x1000, 5); await Task.Delay(60); b.Press(0x2000, 5); b.Press(0x4000, 4); b.Press(0x8000, 6, true); await Task.Delay(900);
            Assert.Equal([0x1000, 0], pads.ToArray());   // repeated, old and changed ones are dropped; silence lets go
        }
        finally { s.Stop(); }
    }
    [Fact] public void A_damaged_list_of_phones_is_cleaned()
    {
        var p = new Phone("a", "A", [1], DateTime.UtcNow);
        Assert.Equal([p], PhoneServer.Usable([p, p with { Name = "again" }, null, p with { Id = null! }]));
    }
    [Fact] public void Silent_lines_do_not_keep_a_phone_out()
    {
        var s = new PhoneServer(0); s.Know([], secret); Assert.True(s.Start());
        var silent = new List<System.Net.Sockets.TcpClient>();
        try
        {
            for (var i = 0; i < 20; i++) silent.Add(new("127.0.0.1", s.Bound));
            using var a = new Fake(s.Bound); Assert.Equal("windows", a.Greet(secret, true).At("platform").Str());
        }
        finally { foreach (var c in silent) c.Dispose(); s.Stop(); }
    }
    [Fact] public void Friends_come_in_the_order_people_look_for_them()
    {
        var f = SteamAccount.ParseFriends(Json.Parse("""{"response":{"accounts":[{"public_data":{"steamid":"1","persona_name":"A","sha_digest_avatar":"AQIDBAUGBwgJCgsMDQ4PEBESExQ="},"private_data":{"persona_state":1,"game_id":"1145360","game_extra_info":"Hades"}},{"public_data":{"steamid":"2","persona_name":"B"},"private_data":{"persona_state":0,"last_seen_online":99}},{"public_data":{"steamid":"3"}}]}}"""u8.ToArray()));
        Assert.Equal([0, 3], f.Select(x => x.State)); Assert.Equal(1145360, f[0].App); Assert.Equal(99, f[1].Seen);
        Assert.Equal("https://avatars.fastly.steamstatic.com/0102030405060708090a0b0c0d0e0f1011121314_full.jpg", f[0].Avatar);
    }
}

public class ReportTests
{
    // Owner's wish: whoever pressed "Allow All" is asked again as soon as reports hold more, not when they change a switch.
    [Fact]
    public void Allow_all_is_asked_again_when_reports_hold_more()
    {
        var s = new Settings { CrashReports = true, ReportProblems = true, ReportNames = true, ReportSpeed = true, ReportNumbered = true, ReportMore = true, ReportWords = Reports.Words - 1 };
        Assert.False(s.ReportsAnswered);
        s.ReportWords = Reports.Words; Assert.True(s.ReportsAnswered);
        s.ReportNames = false; Assert.True(s.ReportsAnswered);
    }
    /// <summary>Reports hold something new? Then raise `Reports.Words`, so that everybody is asked again, and change this line with it.</summary>
    [Fact]
    public void More_in_reports_means_asking_again() =>
        Assert.Equal("6 kind store code app steam about gpu driver cpu ram free used after screens power discord", $"{Reports.Words} {string.Join(' ', Reports.Tags)}");
    /// <summary>The example in the question shows nothing that could not leave, and says it all.</summary>
    [Fact]
    public void The_example_is_a_true_one()
    {
        var d = Reports.Example(false, false, false, false); var shown = string.Join("\n", d.Lines().Select(l => l.Text));
        Assert.All(d.Tags, t => { Assert.Contains(t.Key, Reports.Tags); Assert.Contains(t.Value, shown); });
        Assert.Contains("steam", d.Tags.Keys); Assert.DoesNotContain("steam", Reports.Example(true, true, false, false).Tags.Keys);
        Assert.DoesNotContain("used", Reports.Example(true, false, true, false).Tags.Keys); Assert.Equal("", Reports.Example(true, false, false, false).Number);
    }

    [Theory] [InlineData(@"Could not find file 'C:\Users\Ann\it's.txt'.", "Could not find file <text>.")] [InlineData("open failed: /home/ann/My Game/save.dat", "open failed: <path>")]
    [InlineData("GET https://example.com/a?id=5 failed", "GET <link> failed")] [InlineData("mail ann@example.com, id 76561198000000000", "mail <address> id <number>")]
    [InlineData("Index 7 out of range", "Index 7 out of range")] [InlineData("Ann was here", "<name> was here")] [InlineData(null, null)]
    public void Reports_name_nobody(string? from, string? to) => Assert.Equal(to, Reports.Clean(from, "ann"));
    [Fact] public void Own_reports_carry_only_what_is_listed()
    {
        var steam = new Game { Id = "steam:1229490", Name = "ULTRAKILL", Store = Store.Steam, SteamId = 1229490 };
        Assert.Equal("ULTRAKILL", Reports.About(steam, true, null)["app"]); Assert.False(Reports.About(steam, false, null).ContainsKey("app"));
        Assert.False(Reports.About(new Game { Id = "own:1", Name = "Ann's Game", Store = Store.Own }, true, -1073741819).ContainsKey("app"));
        Assert.Equal("0xC0000005", Reports.About(null, false, -1073741819)["code"]);
        var e = new Sentry.SentryEvent { Message = "A game could not be started", ServerName = "ann-pc" };
        foreach (var (k, v) in Reports.About(steam, true, null)) e.SetTag(k, v);
        e.SetTag("other", "x"); e.Contexts["medium"] = new Dictionary<string, object> { ["error"] = "x" }; e.Contexts["place"] = "home";
        Assert.NotNull(Reports.Strip(e)); Assert.Null(e.ServerName); Assert.Equal("1229490", e.Tags["steam"]); Assert.False(e.Tags.ContainsKey("other"));
        Assert.True(e.Contexts.ContainsKey("medium")); Assert.False(e.Contexts.ContainsKey("place")); Assert.NotNull(e.Message);
        var foreign = new Sentry.SentryEvent { Message = "Ann" }; Reports.Strip(foreign); Assert.Null(foreign.Message);
    }
    [Fact] public void The_new_parts_need_a_yes_of_their_own()
    {
        var e = new Sentry.SentryEvent(); e.User = new() { Id = "sentrys-own" }; Reports.Strip(e); Reports.Add(e, null, false);
        Assert.Null(e.User.Id); Assert.Empty(e.Tags); Assert.False(e.Contexts.ContainsKey("medium"));
        Reports.Add(e, "n-1", true);
        Assert.Equal("n-1", e.User.Id); Assert.Null(e.User.IpAddress); Assert.Contains("free", e.Tags.Keys); Assert.Contains("ram", e.Tags.Keys); Assert.True(e.Contexts.ContainsKey("medium"));
    }
    private sealed class Cards : IRegistry
    {
        public string? Text(string root, string key, string name) => (key[^4..], name) switch
        {
            ("0000", "DriverDesc") => "NVIDIA GeForce RTX 3060 Ti", ("0000", "DriverVersion") => "32.0.15.7283", ("0000", "MatchingDeviceId") => @"PCI\VEN_10DE",
            ("0001", "DriverDesc") => "Some Virtual Display", ("0001", "MatchingDeviceId") => @"root\virtual", _ => null,
        };
        public IReadOnlyList<string> Keys(string root, string key) => ["0000", "0001", "Properties"];
    }
    [Fact] public void The_graphics_chip_is_named_without_virtual_ones()
    {
        var t = Pc.Read(new Cards());
        Assert.Equal("NVIDIA GeForce RTX 3060 Ti", t["gpu"]); Assert.Equal("32.0.15.7283", t["driver"]);
        Assert.Equal(["under 5 GB", "5 to 20 GB", "over 100 GB"], new[] { 4_900_000_000, 5_000_000_000, 900_000_000_000 }.Select(Pc.Free));
    }
    [Fact] public void The_question_shows_everything_that_leaves()
    {
        var game = new Game { Id = "steam:1", Name = "Portal 2", Store = Store.Steam, SteamId = 620 };
        var d = new Draft("A game ended right away", game, Reports.About(game, true, -1073741819), new() { ["error"] = "Broken" }, []).Full();
        var shown = string.Join("\n", d.Lines().Select(l => l.Text));
        foreach (var (k, v) in d.Tags) if (k != "kind") Assert.Contains(v, shown);
        foreach (var v in d.More.Values) Assert.Contains(v is string[] all ? string.Join("\n", all) : (string)v, shown);
    }
    [Fact] public void A_crash_keeps_places_without_folders()
    {
        Exception e; try { Broken(); return; } catch (InvalidOperationException x) { e = x; }
        var at = Reports.Places(e).ToList();
        Assert.Contains("Broken", at[0]); Assert.All(at, l => Assert.DoesNotContain("/", l));
    }
    private static void Broken() => throw new InvalidOperationException("x");
}

public class SetupTests : InFolder
{
    [Theory] [InlineData(true, false, "1.6.0", "1.6.0", Setup.Way.Stay)] [InlineData(false, false, null, "1.6.0", Setup.Way.Stay)] [InlineData(false, true, null, "1.6.0", Setup.Way.Install)]
    [InlineData(false, false, "1.7.0.0", "1.6.0", Setup.Way.HandOver)] [InlineData(false, false, "1.6.0.0", "1.6.0", Setup.Way.HandOver)] [InlineData(false, false, "1.6.0.0", "1.7.0", Setup.Way.Install)]
    [InlineData(false, true, "1.7.0.0", "1.6.0", Setup.Way.HandOver)] [InlineData(false, true, "1.6.0.0", "1.6.0", Setup.Way.Install)]
    public void An_old_exe_hands_over(bool here, bool setup, string? there, string mine, Setup.Way way) => Assert.Equal(way, Setup.Choose(here, setup, there, mine));
    [Fact] public void Its_own_name_says_what_it_does()
    {
        Assert.True(Setup.IsSetup("/x/Medium-Setup (1).exe")); Assert.False(Setup.IsSetup("/setup/Medium.exe"));
        Assert.True(Setup.IsBelow("/tmp/a/Medium.exe", "/tmp/")); Assert.False(Setup.IsBelow("/tmpa/Medium.exe", "/tmp"));
    }
    [Fact] public void Goes_into_its_place_and_keeps_the_one_before()
    {
        string from = Path.Combine(Dir, "a.exe"), to = Path.Combine(Dir, "in", "Medium.exe");
        File.WriteAllText(from, "1"); Assert.True(Setup.Place(from, to)); File.WriteAllText(from, "2"); Assert.True(Setup.Place(from, to));
        Assert.Equal("2", File.ReadAllText(to)); Assert.Equal("1", File.ReadAllText(Updates.Beside(to, "old"))); Assert.False(File.Exists(Updates.Beside(to, "new")));
        var told = new List<double>(); File.WriteAllBytes(from, new byte[2_500_000]); Assert.True(Setup.Place(from, to, told.Add)); Assert.Equal(3, told.Count); Assert.Equal(1, told[^1]); Assert.Equal(told.Order(), told); File.WriteAllText(to, "2");
        Assert.False(Setup.Place(Path.Combine(Dir, "none.exe"), to)); Assert.Equal("2", File.ReadAllText(to));
    }
}

public class UpdateTests : InFolder
{
    private const string Sha = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    private static byte[] Json(string version = "1.0.4", string file = "Medium-Windows.zip", string size = "10", string sha = Sha, int format = 1) =>
        Encoding.UTF8.GetBytes($"{{\"format\":{format},\"notes\":{{\"en\":\"New\",\"de\":\"Neu\"}},\"windows\":{{\"version\":\"{version}\",\"file\":\"{file}\",\"size\":{size},\"sha256\":\"{sha}\"}}}}");

    [Theory] [InlineData("1.0.10", "1.0.9", true)] [InlineData("1.1", "1.0.9", true)] [InlineData("2.0.0", "1.9.9", true)] [InlineData("1.0.3", "1.0.3", false)] [InlineData("1.0.3.0", "1.0.3", false)]
    [InlineData("1.0.2", "1.0.3", false)] [InlineData("v2", "1.0.3", false)] [InlineData("1.-1", "1.0.3", false)] [InlineData("", "1.0.3", false)] [InlineData("9.9.9.9.9", "1.0.3", false)] [InlineData(null, "1.0.3", false)]
    public void Compares_versions_as_numbers(string? offered, string than, bool newer) => Assert.Equal(newer, Updates.Newer(offered, than));

    [Fact] public void Looks_once_a_day_at_most()
    {
        var now = new DateTime(2026, 12, 26, 12, 0, 0, DateTimeKind.Utc);
        Assert.True(Updates.Due(null, now));
        Assert.False(Updates.Due(now.AddHours(-23), now));
        Assert.True(Updates.Due(now.AddHours(-24), now));
        Assert.True(Updates.Due(now.AddHours(-1), now, 1)); Assert.False(Updates.Due(now.AddMinutes(-50), now, 1));
        Assert.True(Updates.Asks("1.2.0", "", "", null, now)); Assert.False(Updates.Asks("1.2.0", "1.2.0", "", null, now));
        Assert.False(Updates.Asks("1.2.0", "", "1.2.0", now.AddHours(-2), now)); Assert.True(Updates.Asks("1.2.0", "", "1.2.0", now.AddHours(-25), now)); Assert.True(Updates.Asks("1.3.0", "", "1.2.0", now, now));
        Assert.False(Updates.Due(now.AddHours(2), now));   // the clock was set back a little
        Assert.True(Updates.Due(now.AddDays(40), now));    // and far: not stopped for good
    }

    [Fact] public void Reads_the_release_file()
    {
        var r = Updates.Parse(Json())!;
        Assert.Equal(("1.0.4", 10L, Sha, "New", "Neu"), (r.Version, r.Size, r.Sha256, r.NotesEn, r.NotesDe));
        Assert.NotNull(Updates.Parse([0xEF, 0xBB, 0xBF, .. Json()]));
    }
    [Fact] public void Refuses_damaged_large_or_strange_release_files()
    {
        foreach (var bad in new[] { Json(format: 2), Json(file: "Medium.dmg"), Json(file: "../Medium-Windows.zip"), Json(file: "https://evil.example/Medium-Windows.zip"), Json(size: "0"), Json(size: "-5"), Json(size: "2000000000"),
            Json(size: "\"many\""), Json(sha: "abc"), Json(sha: new string('g', 64)), Json(version: "latest"), Json()[..40], "[1,2]"u8.ToArray(), "{}"u8.ToArray(), "<html>"u8.ToArray(),
            "{\"format\":1,\"format\":1}"u8.ToArray(), [.. Json(), .. new byte[70_000].Select(_ => (byte)' ')] })
            Assert.Null(Updates.Parse(bad));
        Assert.Null(Updates.Parse(null));
    }

    [Theory] [InlineData("https://github.com/a", true)] [InlineData("https://release-assets.githubusercontent.com/a?x=1", true)] [InlineData("http://github.com/a", false)] [InlineData("https://github.com.evil.example/a", false)]
    [InlineData("https://evilgithubusercontent.com/a", false)] [InlineData("https://githubusercontent.com/a", false)] [InlineData("https://me@github.com/a", false)] [InlineData("https://github.com:444/a", false)]
    public void Trusts_only_GitHub(string address, bool trusted) => Assert.Equal(trusted, Updates.Trusted(new Uri(address)));

    private sealed class Server(Func<Uri, HttpResponseMessage> answer) : HttpMessageHandler
    {
        public List<HttpRequestMessage> Asked { get; } = [];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken stop) { Asked.Add(request); return Task.FromResult(answer(request.RequestUri!)); }
    }
    private static HttpResponseMessage Ok(byte[] body) => new(System.Net.HttpStatusCode.OK) { Content = new ByteArrayContent(body) };
    private static HttpResponseMessage To(string where) { var r = new HttpResponseMessage(System.Net.HttpStatusCode.Found); r.Headers.Location = new Uri(where); return r; }

    [Fact] public async Task Follows_GitHub_and_nobody_else_and_says_nothing_about_the_PC()
    {
        var good = new Server(u => u.Host == "github.com" ? To("https://objects.githubusercontent.com/x") : Ok(Json()));
        Assert.Equal("1.0.4", (await Updates.Look(Updates.Client(good)))!.Value.Release.Version);
        Assert.Equal(Updates.Project + "medium-update.json", good.Asked[0].RequestUri!.ToString());
        Assert.All(good.Asked, q => Assert.Equal(["User-Agent: Medium"], q.Headers.Select(h => $"{h.Key}: {string.Join(" ", h.Value)}")));
        var away = new Server(u => u.Host == "github.com" ? To("https://evil.example/x") : Ok(Json()));
        Assert.Null(await Updates.Look(Updates.Client(away)));
        Assert.Single(away.Asked);
        Assert.Null(await Updates.Look(Updates.Client(new Server(_ => To("https://github.com/again")))));
        Assert.Null(await Updates.Look(Updates.Client(new Server(_ => new(System.Net.HttpStatusCode.NotFound)))));
        Assert.Null(await Updates.Look(Updates.Client(new Server(_ => Ok(new byte[100_000])))));
        Assert.Null(await Updates.Look(Updates.Client(new Server(_ => throw new HttpRequestException("no network")))));
    }

    [Fact] public async Task Keeps_a_download_only_with_the_right_size_and_checksum()
    {
        var body = Encoding.UTF8.GetBytes("the package");
        var release = new Release("1.0.4", body.Length, Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(body)), "", "");
        var path = Path.Combine(Dir, "u", "Medium-Windows.zip");
        var server = Updates.Client(new Server(_ => Ok(body)));
        var part = 0.0;
        Assert.True(await Updates.Download(release, path, p => part = p, default, server));
        Assert.Equal((1.0, "the package"), (part, File.ReadAllText(path)));
        foreach (var bad in new[] { release with { Sha256 = Sha }, release with { Size = 5 }, release with { Size = 500 } })
        {
            Assert.False(await Updates.Download(bad, path, _ => { }, default, server));
            Assert.False(File.Exists(path));
        }
        Assert.False(await Updates.Download(release, path, _ => { }, new CancellationToken(true), server));
        Assert.False(File.Exists(path));
    }

    private string Zip(params string[] names)
    {
        var path = Path.Combine(Dir, Guid.NewGuid().ToString("N") + ".zip");
        using var zip = ZipFile.Open(path, ZipArchiveMode.Create);
        foreach (var n in names) { var e = zip.CreateEntry(n); if (!n.EndsWith('/')) { using var w = new StreamWriter(e.Open()); w.Write(n); } }
        return path;
    }
    [Fact] public void Unpacks_only_the_expected_files()
    {
        const string f = "Medium for Windows/";
        var into = Path.Combine(Dir, "out");
        var exe = Updates.Unpack(Zip(f, f + "Medium.exe", f + "Licenses.txt", f + "extra.dll"), into);
        Assert.Equal(Path.Combine(into, "Medium.exe"), exe);
        Assert.Equal(["Licenses.txt", "Medium.exe"], Directory.GetFiles(into).Select(Path.GetFileName).Order());
        foreach (var bad in new[] { Zip(f + "Licenses.txt"), Zip("Medium.exe"), Zip(f + "Medium.exe", f + "../evil.exe"), Zip(f + "Medium.exe", "/evil.exe"), Zip(f + "Medium.exe", f + "a/b.txt"),
            Zip(f + "Medium.exe", f + "a\\b.txt"), Zip(f + "Medium.exe", f + "medium.EXE"), Zip(f + "Medium.exe", f + ".."), Put("broken.zip", "not a zip") })
            Assert.Null(Updates.Unpack(bad, Path.Combine(Dir, "bad")));
        Assert.False(File.Exists(Path.Combine(Dir, "evil.exe")));
    }

    [Fact] public void Takes_only_a_64_bit_Windows_program_of_the_promised_version()
    {
        // Medium's own library carries the same kind of version resource; only the processor in its header differs.
        var data = File.ReadAllBytes(typeof(Updates).Assembly.Location);
        var path = Path.Combine(Dir, "p.exe");
        File.WriteAllBytes(path, data);
        Assert.False(Updates.IsProgram(path, Updates.Current));
        var pe = BitConverter.ToInt32(data, 0x3C);
        data[pe + 4] = 0x64; data[pe + 5] = 0x86;
        File.WriteAllBytes(path, data);
        Assert.True(Updates.IsProgram(path, Updates.Current));
        Assert.False(Updates.IsProgram(path, "99.0.0"));
        Assert.False(Updates.IsProgram(Put("text.exe", "MZ but nothing else"), Updates.Current));
        Assert.False(Updates.IsProgram(Path.Combine(Dir, "gone.exe"), Updates.Current));
    }

    private (string Exe, string Fresh) Two() => (Put("app/Medium.exe", "old"), Put("new/Medium.exe", "new"));
    private string[] Beside() => [.. Directory.GetFiles(Path.Combine(Dir, "app")).Select(f => $"{Path.GetFileName(f)}={File.ReadAllText(f)}").Order(StringComparer.Ordinal)];

    [Fact] public void Swaps_the_exe_and_tidies_at_the_next_start()
    {
        var (exe, fresh) = Two();
        Put("app/Medium.old.exe", "older");
        Assert.Equal(Swapped.Done, Updates.Swap(exe, fresh, () => true));
        Assert.Equal(["Medium.exe=new", "Medium.old.exe=old"], Beside());
        Assert.True(Updates.Tidy(exe, Path.Combine(Dir, "none"), DateTime.UtcNow));
        Assert.Equal(["Medium.exe=new"], Beside());
    }
    [Theory] [InlineData(1, Swapped.NotWritable)] [InlineData(2, Swapped.Failed)] [InlineData(0, Swapped.Failed)]
    public void Puts_the_old_one_back_when_something_fails(int failing, Swapped expected)
    {
        var (exe, fresh) = Two();
        var n = 0;
        var result = Updates.Swap(exe, fresh, () => failing != 0, (a, b) => { if (++n == failing) throw new IOException("held"); File.Move(a, b); });
        Assert.Equal(expected, result);
        Assert.Equal(["Medium.exe=old"], Beside());
    }
    [Fact] public void A_start_that_throws_nothing_but_fails_leaves_the_version_in_use_even_if_putting_back_stumbles()
    {
        var (exe, fresh) = Two();
        var n = 0;
        Assert.Equal(Swapped.Failed, Updates.Swap(exe, fresh, () => false, (a, b) => { if (++n is 3 or 4) throw new IOException("scanner"); File.Move(a, b); }));
        Assert.Equal(["Medium.exe=old"], Beside());
    }
    [Fact] public void A_folder_that_cannot_be_written_changes_nothing()
    {
        var (exe, fresh) = Two();
        Directory.CreateDirectory(Updates.Beside(exe, "new"));   // the copy beside the exe cannot be made
        Assert.Equal(Swapped.NotWritable, Updates.Swap(exe, fresh, () => true));
        Assert.Equal("old", File.ReadAllText(exe));
    }
    [Fact] public void Replaces_only_texts_that_are_already_there()
    {
        var (exe, _) = Two();
        Put("app/Licenses.txt", "old"); Put("new/Licenses.txt", "new"); Put("new/Credits.html", "new");
        Updates.Texts(Path.Combine(Dir, "new"), exe);
        Assert.Equal(["Licenses.txt=new", "Medium.exe=old"], Beside());
    }
}

public class MotionTests
{
    [Fact] public void A_page_takes_next_only_after_it_has_stood_for_a_moment()
    {
        var g = new StepGuard(); g.Shown(10);
        Assert.False(g.Next(10)); Assert.False(g.Next(10.59)); Assert.True(g.Next(10.61));
        g.Shown(12.5);   // still coming in
        Assert.False(g.Next(12.4)); Assert.False(g.Next(13)); Assert.True(g.Next(13.2));
    }
    [Fact] public void The_second_click_of_a_double_click_never_counts()
    {
        var g = new StepGuard(); g.Shown(0);
        Assert.False(g.Next(5, 2)); Assert.False(g.Next(5, 3)); Assert.True(g.Next(5, 1));
        Assert.False(g.Click(2)); Assert.False(g.Click(3));   // it began before the page was there
        Assert.True(g.Click(1)); Assert.True(g.Click(2));     // these belong to the page
        g.Shown(6); Assert.False(g.Click(2));
    }
    [Fact] public void Changing_brings_another_opening_each_time()
    {
        var last = OpeningStyle.Rise; var seen = new List<OpeningStyle>();
        for (var n = 0; n < 4; n++) seen.Add(last = Openings.Next(OpeningStyle.Changing, last, true));
        Assert.Equal([OpeningStyle.Focus, OpeningStyle.Turn, OpeningStyle.Rise, OpeningStyle.Focus], seen);
        Assert.Equal(OpeningStyle.Turn, Openings.Next(OpeningStyle.Turn, OpeningStyle.Turn, true));
        Assert.Equal(OpeningStyle.Fade, Openings.Next(OpeningStyle.Rise, OpeningStyle.Focus, false));
        Assert.Equal(OpeningStyle.Focus, Openings.Next(OpeningStyle.Changing, OpeningStyle.Fade, true));
    }
    [Theory] [InlineData(OpeningStyle.Focus)] [InlineData(OpeningStyle.Turn)] [InlineData(OpeningStyle.Rise)] [InlineData(OpeningStyle.Fade)]
    public void Letters_arrive_in_order_without_bouncing(OpeningStyle s)
    {
        for (var t = 0.0; t < 2; t += 0.01)
            for (var i = 0; i < 6; i++)
            {
                var p = Openings.Part(s, t, i);
                Assert.InRange(p, 0, 1.02);
                if (i > 0 && p < 0.9) Assert.True(Openings.Part(s, t, i - 1) >= p);
            }
        Assert.InRange(Openings.Part(s, Openings.Whole(s, 6), 5), 0.995, 1.005);
        Assert.True(0.3 + Openings.Whole(s, 6) < 2.4);
    }
    [Fact] public void The_old_code_needs_its_order_and_nothing_between()
    {
        CodeKey[] right = [CodeKey.Up, CodeKey.Up, CodeKey.Down, CodeKey.Down, CodeKey.Left, CodeKey.Right, CodeKey.Left, CodeKey.Right, CodeKey.B, CodeKey.A];
        int Hits(IEnumerable<CodeKey> keys) { var c = new OldCode(); return keys.Count(c.Take); }
        Assert.Equal(1, Hits(right)); Assert.Equal(1, Hits([CodeKey.A, CodeKey.Up, .. right])); Assert.Equal(2, Hits([.. right, .. right]));
        Assert.Equal(0, Hits([.. right[..9], CodeKey.Other, CodeKey.A])); Assert.Equal(0, Hits([.. right[..8], CodeKey.A, CodeKey.B]));
    }
    [Fact] public void Covers_gather_from_the_middle_and_turn_exactly_once()
    {
        Assert.Equal(1, CoverFlow.GatherPart(0, 0)); Assert.True(CoverFlow.GatherPart(0.2, 1) > CoverFlow.GatherPart(0.2, -3)); Assert.Equal(1, CoverFlow.GatherPart(0.5, 20), 6);
        Assert.Equal(0, CoverFlow.WhirlPart(0.2, 0)); Assert.True(CoverFlow.WhirlPart(0.8, 0) > CoverFlow.WhirlPart(0.8, 4)); Assert.Equal(1, CoverFlow.WhirlPart(1.75, 30), 6);
    }
}
public class NewTogetherTests
{
    private static System.Text.Json.Nodes.JsonNode? J(string t) => System.Text.Json.Nodes.JsonNode.Parse(t);
    [Fact] public void Stickers_have_one_text_on_both_editions()
    {
        const string text = "trophy:300,250,320,-12;star:720,820,260,15";
        var all = Sticker.Read(text); Assert.Equal(2, all.Count); Assert.Equal(new Sticker("trophy", 300, 250, 320, -12), all[0]); Assert.Equal(text, Sticker.Text(all));
        Assert.Equal(new Sticker("star", 1000, 0, 1000, 10), Sticker.Read("star:9000,-4,5000,370")[0]);
        Assert.Empty(Sticker.Read("star:1,2,3;nonsense:1,2,300,0;star:a,b,c,d;:1,2,3,4;star:1,2,300,99999999999")); Assert.Empty(Sticker.Read(null));
        Assert.Equal(Sticker.Most, Sticker.Read(string.Join(';', Enumerable.Repeat("star:1,2,300,0", 50))).Count);
        Assert.Single(Sticker.Read("own-0123456789abcdef:1,2,300,0")); Assert.Empty(Sticker.Read("own-0123456789abcdef:1,2,300,0", own: false)); Assert.Empty(Sticker.Read("own-../../0123456789:1,2,300,0"));
        Assert.Null(Sticker.From(CaseSticker.None)); foreach (var k in Enum.GetValues<CaseSticker>().Where(k => k != CaseSticker.None)) Assert.True(StickerBook.Known(Sticker.From(k)!.Value.Kind));
    }
    [Fact] public void Steam_window_titles_are_read_in_every_language()
    {
        string? Of(string t) => Hush.Title(System.Text.Encoding.UTF8.GetBytes(t));
        Assert.Equal("Launching…", Of("{\"a\":\"b\",\"GameAction_LaunchingDialog_Title\":\"Launching…\",\"c\":1}"));
        Assert.Equal("Wird gestartet\u00A0…", Of("\"GameAction_LaunchingDialog_Title\":\"Wird gestartet\\u00a0…\""));
        Assert.Equal("a \"b\" \\", Of("\"GameAction_LaunchingDialog_Title\":\"a \\\"b\\\" \\\\\",\"x\":\"y\""));
        foreach (var bad in new[] { "", "\"GameAction_LaunchingDialog_Title\":", "\"GameAction_LaunchingDialog_Title\":\"open", "\"GameAction_LaunchingDialog_Title\":\"\"", "\"GameAction_LaunchingDialog_Title\":12" }) Assert.Null(Of(bad));
    }
    [Fact] public void Friends_games_are_read_and_shared_ones_found()
    {
        var games = SteamAccount.ParseGames(J("{\"response\":{\"games\":[{\"appid\":620,\"name\":\"Portal 2\",\"playtime_forever\":60},{\"appid\":0},{\"appid\":70,\"playtime_forever\":600,\"playtime_2weeks\":5}]}}"))!;
        Assert.Equal([70, 620], games.Select(g => g.Id)); Assert.Equal("App 70", games[0].Name); Assert.Equal(5, games[0].Recent);
        Assert.Null(SteamAccount.ParseGames(J("{\"response\":{}}"))); Assert.Null(SteamAccount.ParseGames(null));
        Game G(int id, int minutes) => new() { Id = $"steam:{id}", Name = $"G{id}", Store = Store.Steam, SteamId = id, Owned = true, Minutes = minutes };
        var both = SteamAccount.Shared([G(620, 5000), G(70, 10), G(1, 1)], games);
        Assert.Equal([620, 70], both.Select(g => g.Game.SteamId!.Value)); Assert.Equal((5000, 60), (both[0].Mine, both[0].Theirs));
        Assert.Equal([620, 70], SteamAccount.Shared([G(620, 5), G(70, 0) with { Shared = true }], games).Select(g => g.Game.SteamId!.Value));   // lent by the family
    }
    [Theory]
    [InlineData(@"C:\XboxGames\Minecraft Launcher\Content\Minecraft.exe", true)]
    [InlineData(@"D:\XboxGames\Minecraft for Windows\Content\Minecraft.Windows.exe", true)]
    [InlineData(@"C:\Users\a\AppData\Local\Packages\Microsoft.4297127D64EC6_8wekyb3d8bbwe\LocalCache\Local\runtime\java-runtime-delta\windows-x64\java-runtime-delta\bin\javaw.exe", true)]
    [InlineData(@"C:\Program Files\WindowsApps\Microsoft.4297127D64EC6_1.1.1.0_x64__8wekyb3d8bbwe\Minecraft.exe", true)]
    [InlineData(@"C:\Users\a\AppData\Roaming\.minecraft\runtime\jre\bin\javaw.exe", true)]
    [InlineData(@"C:\Program Files\Java\bin\javaw.exe", false)]
    [InlineData(@"C:\Games\NotMinecraft.exe", false)]
    public void Minecraft_is_known_wherever_Windows_runs_it_from(string path, bool yes) => Assert.Equal(yes, Launcher.Craft(path, null));
    [Fact] public void Achievements_of_two_stand_side_by_side()
    {
        var all = J("{\"response\":{\"achievements\":[" + string.Join(',', Enumerable.Range(1, 4).Select(n => $"{{\"internal_key\":{n},\"localized_name\":\"A{n}\",\"localized_desc\":\"d\",\"hidden\":{(n == 2 ? "true" : "false")}}}")) + "]}}");
        System.Text.Json.Nodes.JsonNode? Has(params int[] keys) => J("{\"response\":{\"achievements\":[" + string.Join(',', keys.Select(k => $"{{\"internal_key\":{k},\"unlocked\":true}}")) + "]}}");
        var c = SteamShop.ParseCompared(all, Has(1, 3), Has(2, 3), 620);
        Assert.Equal(4, c.Length); Assert.Equal(["A1", "A2"], c[..2].Select(a => a.Item.Name).Order()); Assert.Equal("A3", c[2].Item.Name); Assert.Equal("A4", c[3].Item.Name);
        Assert.NotEqual("d", c.First(a => a.Item.Name == "A2").Item.Detail);   // a secret stays one
    }
    [Fact] public void Last_seen_is_said_in_words()
    {
        var now = new DateTime(2026, 12, 26, 20, 0, 0); var said = new[] { 1, 30, 70, 300, 60 * 24, 60 * 24 * 5, 60 * 24 * 200 }.Select(m => Text.Last(now.AddMinutes(-m), now)).ToList();
        Assert.Equal(said.Count, said.Distinct().Count()); Assert.Contains("30", said[1]); Assert.Contains("5", said[3]); Assert.Contains("5", said[5]);
    }
    [Fact] public void A_disc_keeps_turning_and_comes_to_rest()
    {
        var d = new DiscSpin(300); Assert.Equal("4x", d.Step); d.Advance(1); Assert.InRange(d.PerMinute, 230, 299);
        for (var i = 0; i < 6000 && !d.Rests; i++) d.Advance(1 / 60.0); Assert.True(d.Rests); Assert.Null(d.Step);
        for (var i = 0; i < 200; i++) d.Push(0.1, 0.016); Assert.True(d.TooFast);
        Assert.Equal(0.1, DiscSpin.Way(Math.PI * 0.9, -Math.PI * 0.9), 6);
        var taps = new QuickTaps(); Assert.Equal([false, false, true, false], new[] { 0, 0.9, 1.8, 2.0 }.Select(taps.Tap)); var slow = new QuickTaps(); Assert.DoesNotContain(true, Enumerable.Range(0, 9).Select(n => slow.Tap(n * 1.4)));
    }

    /// <summary>The arrows beside the covers came and went on the way to the button (seen on a real PC).</summary>
    [Fact] public void Arrows_show_only_on_the_side_the_mouse_is_on()
    {
        static int At(double x, double y) => HomePage.ArrowAt(x, y, 1000, 80, 400);
        Assert.Equal((-1, 1, 0), (At(100, 200), At(900, 200), At(500, 200)));
        foreach (var x in new[] { 10.0, 500, 990 }) foreach (var y in new[] { 20.0, 500, 700 }) Assert.Equal(0, At(x, y));
        Assert.Equal((0, 0), (At(-5, 200), At(1005, 200)));
    }

    /// <summary>A report somebody wrote was called "Somebody reports a problem", its words were hard to find.</summary>
    [Fact] public void A_written_report_shows_its_words_first()
    {
        Assert.Equal("Report: page not big enough", Reports.Heading("other", null, " page not\n big enough "));
        Assert.Equal("Report (Stutters, Hades): after an hour", Reports.Heading("stutter", "Hades", "after an hour"));
        Assert.Equal("Report (Looks wrong): blurry", Reports.Heading("look", null, "blurry"));
        Assert.Equal("Report (Idea): a bigger shelf", Reports.Heading("idea", null, "a bigger shelf")); Assert.True(Reports.Opinion("good")); Assert.False(Reports.Opinion("look"));
        Assert.Equal("Report (Sound): nothing written", Reports.Heading("sound", null, ""));
        var words = string.Join(" ", Enumerable.Repeat("word", 40)); var s = Reports.Heading("other", null, words);
        Assert.True(s.Split('\n')[0] is { Length: < 110 } first && first.EndsWith('…')); Assert.EndsWith("\n\n" + words, s);
        var e = new SentryEvent { Message = "Report: x", SentryThreads = [new SentryThread { Id = 1 }] }; e.SetTag("kind", "byhand");
        var sent = Reports.Strip(e)!; Assert.Empty(sent.SentryThreads ?? []); Assert.Equal("Report: x", sent.Message?.Message);
        var other = new SentryEvent { SentryThreads = [new SentryThread { Id = 1 }] }; other.SetTag("kind", "problem"); Assert.Single(Reports.Strip(other)!.SentryThreads!);
    }
}

public class DiscordStatusTests
{
    private static async Task<(Discord.Code Code, JsonNode? Body)?> Next(Stream s)
    {
        using var stop = new CancellationTokenSource(5000);
        try { return await Discord.Read(s, stop.Token) is { } m ? (m.Code, JsonNode.Parse(m.Body)) : null; } catch (Exception e) when (e is IOException or OperationCanceledException) { return null; }
    }
    private static Task Say(Stream s, Discord.Code c, string text) => s.WriteAsync(Discord.Pack(c, Encoding.UTF8.GetBytes(text))).AsTask();

    [Fact] public async Task Messages_keep_their_form()
    {
        Assert.Equal(new byte[] { 1, 0, 0, 0, 2, 0, 0, 0, 0x7B, 0x7D }, Discord.Pack(Discord.Code.Frame, "{}"u8.ToArray()));
        Assert.Null(await Discord.Read(new MemoryStream([9, 0, 0, 0, 0, 0, 0, 0]), default)); Assert.Null(await Discord.Read(new MemoryStream([1, 0, 0, 0, 255, 255, 255, 127]), default));
        Assert.Equal(128, Discord.Line(new string('a', 200)).Length); Assert.Equal(2, Discord.Line("N").Length); Assert.Equal("Celeste", Discord.Line("Celeste"));
    }

    [Fact] public async Task Shows_the_game_and_takes_it_away_again()
    {
        var name = "medium-" + Guid.NewGuid().ToString("N")[..8];
        await using var s = new System.IO.Pipes.NamedPipeServerStream(name, System.IO.Pipes.PipeDirection.InOut, 1, System.IO.Pipes.PipeTransmissionMode.Byte, System.IO.Pipes.PipeOptions.Asynchronous | System.IO.Pipes.PipeOptions.CurrentUserOnly);
        var line = new DiscordLine("42", n => name + (n == 0 ? "" : $"-{n}"), 200);
        line.Show(new("Celeste", DateTimeOffset.FromUnixTimeSeconds(1_700_000_000), "https://example.com/a.jpg"));
        await s.WaitForConnectionAsync(new CancellationTokenSource(5000).Token);
        var hello = await Next(s); Assert.Equal(Discord.Code.Hello, hello?.Code); Assert.Equal("42", (string?)hello?.Body?["client_id"]);
        await Say(s, Discord.Code.Frame, """{"cmd":"DISPATCH","evt":"READY"}""");
        var m = (await Next(s))?.Body; var a = m?["args"]?["activity"];
        Assert.Equal("SET_ACTIVITY", (string?)m?["cmd"]); Assert.Equal(Environment.ProcessId, (int?)m?["args"]?["pid"]);
        Assert.Equal("Celeste", (string?)a?["details"]); Assert.Equal(1_700_000_000_000, (long?)a?["timestamps"]?["start"]); Assert.Equal("https://example.com/a.jpg", (string?)a?["assets"]?["large_image"]);
        // Nothing else goes along.
        Assert.Equal(new[] { "assets", "details", "instance", "status_display_type", "timestamps", "type" }, a!.AsObject().Select(k => k.Key).Order());
        await Say(s, Discord.Code.Ping, "{}"); Assert.Equal(Discord.Code.Pong, (await Next(s))?.Code);
        line.Show(new("Hades", DateTimeOffset.Now, null)); Assert.Equal("Hades", (string?)(await Next(s))?.Body?["args"]?["activity"]?["details"]);
        line.Show(null); Assert.Null(await Next(s));   // the line is closed: Discord takes the status away
    }

    [Fact] public void News_come_as_a_list()
    {
        var r = Updates.Parse(Encoding.UTF8.GetBytes("""{"format":1,"news":[{"icon":"flag","en":["A","One."],"de":["B","Eins."],"in":["mac","windows","android"]},{"icon":"star","en":["Mac","x"],"de":["Mac","x"],"in":["mac"]},{"icon":"../x","en":["C","y"],"de":["D","z"]},{"icon":"bolt","en":["only one"],"de":["E","z"]}],"windows":{"version":"9.0.0","file":"Medium-Windows.zip","size":5,"sha256":"SUM"}}""".Replace("SUM", new string('a', 64))))!;
        Assert.Equal(["flag", "../x"], r.News.Take(2).Select(n => n.Icon)); Assert.DoesNotContain(r.News, n => n.Title == "Mac");
    }
}

public class SettingsSearchTests
{
    [Fact] public void No_means_no_to_every_kind_of_report()
    {
        var c = new ReportChoice().All(); Assert.False(c.None);
        c.Nothing(); Assert.True(c.None);
    }
    private static readonly SettingsPage.Entry[] all = [new("look", "Look", "Background", null), new("general", "General", "Language", "Takes effect at once."), new("speed", "Performance", "Windows Game Mode", "On. Windows uses it for games by itself."), new("play", "Playing", "Phone", "With the app: start games.")];
    [Fact] public void A_title_comes_before_a_sentence() => Assert.Equal(["Windows Game Mode", "Phone"], SettingsPage.Find(all, "gam").Select(e => e.Title));
    [Fact] public void Finds_several_words_in_any_order() => Assert.Equal("Windows Game Mode", Assert.Single(SettingsPage.Find(all, "mode win")).Title);
    [Fact] public void Finds_nothing_for_blanks_and_nonsense() { Assert.Empty(SettingsPage.Find(all, "  ")); Assert.Empty(SettingsPage.Find(all, "qqq")); }
}

public class TimingTests
{
    private static readonly DateTimeOffset now = DateTimeOffset.UtcNow;
    private static readonly Dictionary<string, string> pc = new() { ["cpu"] = "Ryzen", ["ram"] = "32 GB", ["gpu"] = "RTX", ["used"] = "1" };
    /// <summary>Only what Medium measured itself leaves, and only with a yes.</summary>
    [Fact] public void Says_what_took_long_and_nothing_else()
    {
        var t = Timing.Make("Start a game", now.AddSeconds(-9), now, true, ("Prepare", now.AddSeconds(-9), now.AddSeconds(-8)), ("Store", now.AddSeconds(-8), now));
        t.SetTag("app", "Hades"); t.Contexts["medium"] = "x"; t.Contexts["device"] = "x";
        var s = Reports.Strip(t, pc, "n")!;
        Assert.Equal(["cpu", "gpu", "kind", "ram"], s.Tags.Keys.Order()); Assert.Equal("n", s.User.Id); Assert.Equal(2, s.Spans.Count);
        Assert.DoesNotContain("medium", s.Contexts.Keys); Assert.DoesNotContain("device", s.Contexts.Keys);
        Assert.Null(Reports.Strip(t, null, null));
        Assert.Null(Reports.Strip(Timing.Make("Start a game", now.AddSeconds(-1), now, true, ("Hades", now, now.AddSeconds(1))), pc, null));
        Assert.Contains("times", Reports.Example(false, false, false, false, true).More.Keys); Assert.All(Reports.Example(false, false, false, false, true).Tags.Keys, k => Assert.Contains(k, new[] { "cpu", "gpu", "ram" }));
    }
}

public class WorkshopTests
{
    private const string Answer = """
    {"response":{"total":61,"publishedfiledetails":[
     {"result":1,"publishedfileid":"123","title":"Better Boats","file_description":"[h1]Boats[/h1]\r\n[list][*]One[*]Two[/list][url=https://x.y]Link[/url][img]https://a.b/c.png[/img]","preview_url":"https://images.steamusercontent.com/ugc/1/A/","subscriptions":1200,"file_size":"2048","time_updated":1700000000,"tags":[{"tag":"boat","display_name":"Boat"}],"vote_data":{"votes_up":90,"votes_down":10},"num_children":2},
     {"result":1,"publishedfileid":"124","title":"Adults","content_descriptorids":[3]},
     {"result":9,"publishedfileid":"125","title":"Gone"},{"result":1,"publishedfileid":"x/../y","title":"Odd"}]}}
    """;
    [Fact] public void Reads_items()
    {
        var (items, total) = Workshop.Parse(Json.Parse(Encoding.UTF8.GetBytes(Answer)));
        var i = Assert.Single(items);
        Assert.Equal(61, total); Assert.Equal(("Better Boats", 1200L, 2048L, 90, true), (i.Title, i.Subscribers, i.Bytes, i.Liked, i.NeedsOthers));
        Assert.Equal("Boats\n• One\n• Two\nLink", i.Words); Assert.Equal(["Boat"], i.Tags);
        Assert.StartsWith("https://images.steamusercontent.com/ugc/1/A/?imw=640", i.Picture);
        // What the user has can always be ended.
        Assert.Equal(["123", "124"], Workshop.Parse(Json.Parse(Encoding.UTF8.GetBytes(Answer)), true).Items.Select(x => x.Id));
        Assert.Empty(Workshop.Parse(null).Items);
    }
    [Theory, InlineData("https://evil.example/steamusercontent.com/a.png"), InlineData("http://images.steamusercontent.com/a"), InlineData(null)]
    public void Pictures_only_from_Steam(string? address) => Assert.Null(Workshop.Picture(address));
}

public class ShopStepTests
{
    // The same list stands in launcher/Tests/MediumTests/ShopStepTests.swift.
    [Theory]
    [InlineData("https://store.steampowered.com/app/620/", ShopStep.Shop, ShopStep.Shop)] [InlineData("https://store.steampowered.com/cart/", ShopStep.Shop, ShopStep.Cart)] [InlineData("https://store.steampowered.com/login/?redir=cart", ShopStep.Cart, ShopStep.Cart)]
    [InlineData("https://checkout.steampowered.com/checkout/?purchasetype=self", ShopStep.Cart, ShopStep.Payment)] [InlineData("https://checkout.steampowered.com/login/?checkout=1", ShopStep.Cart, ShopStep.Payment)] [InlineData("https://www.paypal.com/checkoutnow", ShopStep.Payment, ShopStep.Payment)]
    [InlineData("https://bank.example/3ds", ShopStep.Payment, ShopStep.Payment)] [InlineData("https://help.steampowered.com/", ShopStep.Payment, ShopStep.Payment)] [InlineData("https://studio.example/", ShopStep.Shop, ShopStep.Shop)] [InlineData("https://store.steampowered.com/", ShopStep.Payment, ShopStep.Shop)]
    [InlineData("https://store.steampowered.com.evil.example/cart", ShopStep.Shop, ShopStep.Shop)] [InlineData("https://store.steampowered.com/", ShopStep.Done, ShopStep.Done)]
    public void Steps_come_from_the_address(string address, ShopStep was, ShopStep now) => Assert.Equal(now, ShopSteps.At(address, was));
    [Theory] [InlineData("https://www.paypal.com/", true)] [InlineData("http://store.steampowered.com/", false)] [InlineData("steam://install/620", false)] [InlineData("file:///C:/Windows/notepad.exe", false)] [InlineData("javascript:alert(1)", false)] [InlineData("ms-settings:", false)]
    public void Only_secure_pages_open(string address, bool may) => Assert.Equal(may, ShopWeb.Allowed(address));
    [Fact] public void Without_an_engine_the_browser_takes_over() { if (!OperatingSystem.IsWindows()) Assert.False(ShopWeb.Available); }
}

public class SmallThingsTests
{
    [Theory]
    [InlineData("ultrakil", "ULTRAKILL", Fit.Prefix), InlineData("ultrakyll", "ULTRAKILL", Fit.Fuzzy), InlineData("gta", "Grand Theft Auto V", Fit.Initials), InlineData("gta 5", "Grand Theft Auto V", Fit.Initials)]
    [InlineData("portal 2", "Portal II", Fit.Exact), InlineData("left4dead", "Left 4 Dead 2", Fit.Prefix), InlineData("gotter", "Götter", Fit.Exact), InlineData("goetter", "Götter", Fit.Exact), InlineData("stalker", "S.T.A.L.K.E.R.: Shadow of Chernobyl", Fit.Prefix)]
    public void Search_forgives(string typed, string name, Fit fit) => Assert.Equal(fit, new SearchName(typed).In(new(name)));
    [Fact] public void Search_does_not_find_everything()
    {
        Assert.Null(new SearchName("zelda").In(new("Portal 2"))); Assert.Null(new SearchName("").In(new("Portal 2"))); Assert.Null(new SearchName("...").In(new("Portal 2")));
        Game G(string n) => new() { Id = n, Name = n };
        // A guess only helps while nothing really fits.
        Assert.Equal(["Portal", "Portal 2"], SearchName.Find("portal", [G("Portal 2"), G("Mortal Kombat"), G("Portal")]).Select(g => g.Name));
    }
    [Fact] public void A_window_comes_back_only_to_a_screen_that_is_there()
    {
        var main = new PixelRect(0, 0, 1920, 1080); var second = new PixelRect(1920, 0, 1920, 1080);
        Assert.True(MainWindow.On(new(-8, -8), main)); Assert.True(MainWindow.On(new(2000, 40), second)); Assert.False(MainWindow.On(new(2000, 40), main));
        Assert.Equal(new PixelPoint(680, 280), MainWindow.Inside(new(1500, 900), new(1240, 800), main));
        Assert.Equal(new PixelPoint(0, 0), MainWindow.Inside(new(-8, -8), new(3000, 2000), main));
    }
    [Theory, InlineData(1, 0, false), InlineData(2, 1, true), InlineData(3, 0, true), InlineData(3, 2, false), InlineData(0, 0, false), InlineData(255, 0, false)]
    public void A_controller_is_low_only_on_batteries(int kind, int level, bool low) => Assert.Equal(low, Pad.IsLow(kind, level));

    private static ShopItem Priced(int id, long? cents, int off = 0, int tag = 9, bool free = false) => new() { Id = id, Name = $"g{id}", Tags = [tag], Weights = [10], Shown = true, Free = free, Price = cents is { } c ? new($"{c}", c, null, off, null) : null };
    private static System.Text.Json.Nodes.JsonNode J(string s) => System.Text.Json.Nodes.JsonNode.Parse(s)!;
    [Fact] public void The_shops_filters_and_orders()
    {
        ShopItem[] all = [Priced(1, 1999, 10), Priced(2, 499), Priced(3, null, free: true), Priced(4, 999, 75, 122), Priced(5, null)];
        int[] Ids(ShopQuery q) => [.. q.Sorted(all.Where(q.Lets)).Select(i => i.Id)];
        Assert.Equal([1, 2, 3, 4, 5], Ids(new())); Assert.Equal([3], Ids(new(UpTo: 0))); Assert.Equal([3, 2, 4], Ids(new(UpTo: 10, Order: ShopOrder.Cheapest)));
        Assert.Equal([4, 1], Ids(new(Sale: true, Order: ShopOrder.Discount))); Assert.Equal([4], Ids(new(Tag: 122)));
        Assert.True(new ShopQuery("  ").Empty); Assert.False(new ShopQuery(Tag: 9).Empty);
    }
    [Fact] public void Prices_of_several_stores_stand_in_one_line()
    {
        Deal D(Store s, string name, long cents, string price, int off = 0) => new(s, name, name, null, "https://x", null, price, cents, null, off);
        var m = ShopSearch.Merge([D(Store.Steam, "Portal 2", 999, "9,99 €"), D(Store.Steam, "B", 100, "1,00 €")], [D(Store.Gog, "PORTAL® 2", 499, "≈ 4,99 €", 50)], ShopOrder.Best);
        Assert.Equal(["PORTAL® 2", "B"], m.Select(d => d.Name)); Assert.Equal(Store.Steam, m[0].Also!.Value.Store);
        Assert.Equal(["B", "PORTAL® 2"], ShopSearch.Merge([D(Store.Steam, "B", 100, "1,00 €")], [D(Store.Gog, "PORTAL® 2", 499, "≈ 4,99 €", 50)], ShopOrder.Cheapest).Select(d => d.Name));
        // Dollars without a rate are not compared with euros.
        Assert.Equal(Store.Steam, ShopSearch.Merge([D(Store.Steam, "A", 999, "9,99 €")], [D(Store.Gog, "A", 499, "$4.99")], ShopOrder.Best)[0].Store);
        Assert.Null(ShopSearch.Address(new(UpTo: 10), null)); Assert.Contains("upperPrice=12.50", ShopSearch.Address(new(UpTo: 10), 0.8)); Assert.Contains("title=a%26b", ShopSearch.Address(new("a&b "), null));
        var p = ShopSearch.Parse(J("""[{"storeID":"7","title":"x","gameID":"1","dealID":"a","salePrice":"5.00","normalPrice":"10.00"},{"storeID":"25","title":"x","gameID":"1","dealID":"b","salePrice":"4.00","normalPrice":"10.00"},{"storeID":"25","title":"y","gameID":"2","dealID":"c&d","salePrice":"4.00","normalPrice":"10.00"}]"""), "EUR", 0.5)!;
        var one = Assert.Single(p); Assert.Equal((Store.Epic, 200L, 60, "https://www.cheapshark.com/redirect?dealID=b"), (one.Store, one.Cents, one.Discount, one.Link)); Assert.Null(ShopSearch.Parse(J("{}"), "USD", 1));
    }
    [Fact] public void Windows_a_page_opens()
    {
        Assert.Equal(ShopStep.Payment, ShopSteps.Above("https://store.steampowered.com/legal/", ShopStep.Payment)); Assert.Equal(ShopStep.Payment, ShopSteps.Above("about:blank", ShopStep.Payment)); Assert.Equal(ShopStep.Payment, ShopSteps.Above("https://www.paypal.com/x", ShopStep.Cart));
        Assert.True(ShopWeb.Opens("") && ShopWeb.Opens(null) && ShopWeb.Opens("about:blank") && ShopWeb.Opens("https://www.paypal.com/")); Assert.False(ShopWeb.Opens("http://x.example") || ShopWeb.Opens("file:///c:/x") || ShopWeb.Opens("ms-settings:x"));
    }
    [Fact] public void Names_that_fit_stand_in_front()
    {
        List<Deal> all = [.. new[] { "Sportal", "Bridge Constructor Portal", "Portal® 2" }.Select(n => new Deal(Store.Steam, n, n, null, "https://x", null, "1", 1))];
        Assert.Equal(["Bridge Constructor Portal", "Portal® 2", "Sportal"], ShopSearch.Front(all, "portal").Select(d => d.Name)); Assert.Equal("Portal® 2", ShopSearch.Front(all, "Portal 2")[0].Name); Assert.Equal(all, ShopSearch.Front(all, " "));
    }
    [Fact] public void Rows_for_the_user()
    {
        var picks = Enumerable.Range(1, 4).Select(i => Priced(i, 5999, i == 1 ? 50 : 0)).ToList(); List<ShopItem> kind = [.. Enumerable.Range(3, 10).Select(i => Priced(i, i < 8 ? 500 : 2500, 20))];
        var rows = Picks.Rows(picks, [new("Few", [Priced(20, 100), Priced(21, 100)]), new("Kind", kind)], new(), 10, "Cheap", _ => false);
        Assert.Equal([Text.L("Für dich", "For You"), Text.L("Für dich im Angebot", "For You on Sale"), "Cheap", "Kind"], rows.Select(r => r.Title));
        Assert.Equal(1, rows[1].Items[0].Id); Assert.Equal([20, 21, 5, 6, 7], rows[2].Items.Select(i => i.Id));
        Assert.Empty(Picks.Rows(picks, [], new(), 10, "", _ => true));
    }
    [Fact] public void The_sign_in_for_Steams_pages()
    {
        string T(DateTime end) => "h." + Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes($$"""{"sub":"76561190000000000","exp":{{new DateTimeOffset(end).ToUnixTimeSeconds()}}}""")).TrimEnd('=') + ".s";
        var now = DateTime.UtcNow; var good = ShopWeb.Cookie(T(now.AddHours(1)))!;
        Assert.StartsWith("76561190000000000%7C%7Ch.", good); Assert.True(ShopWeb.Holds("steamLoginSecure", good, now)); Assert.False(ShopWeb.Holds("other", good, now));
        Assert.False(ShopWeb.Holds("steamLoginSecure", ShopWeb.Cookie(T(now.AddMinutes(1)))!, now)); Assert.Null(ShopWeb.Cookie("nonsense"));
    }
    private static string Root { get { var d = new DirectoryInfo(AppContext.BaseDirectory); while (d is not null && !Directory.Exists(Path.Combine(d.FullName, "launcher"))) d = d.Parent; return d!.FullName; } }
    [Fact] public void Help_says_the_same_on_the_Mac()
    {
        var mac = File.ReadAllText(Path.Combine(Root, "launcher/Sources/Medium/Views/HelpViews.swift"));
        Assert.Equal(11, Help.All.Sum(p => p.Answers.Length));
        if (Text.German) Assert.All(Help.All.SelectMany(p => p.Answers), a => { Assert.Contains(a.Ask, mac); Assert.Contains(a.Say, mac); });
        else { var en = File.ReadAllText(Path.Combine(Root, "launcher/Resources/en.lproj/Localizable.strings")); Assert.All(Help.All.SelectMany(p => p.Answers), a => { Assert.Contains(a.Ask, en); Assert.Contains(a.Say, en); }); }
    }
}
