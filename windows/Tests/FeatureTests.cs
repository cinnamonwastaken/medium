using System.Text;
using System.Text.Json.Nodes;

namespace Medium.Tests;

/// <summary>Made-up Steam-shaped answers and famous games only.</summary>
public class SeriesTests
{
    private static ShopItem Game(int id, string name, string maker = "Maker", int year = 2010, int type = 0, string? franchise = null, bool soon = false) =>
        new() { Id = id, Name = name, Makers = [maker], Type = type, Franchise = franchise, Soon = soon, Released = new DateTime(year, 1, 1) };

    [Fact] public void Stem_leaves_out_numbers_editions_and_subtitles()
    {
        Assert.Equal("Portal", Series.Stem("Portal 2"));
        Assert.Equal("The Witcher", Series.Stem("The Witcher 3: Wild Hunt"));
        Assert.Equal("The Witcher", Series.Stem("The Witcher: Enhanced Edition Director's Cut"));
        Assert.Equal("BioShock", Series.Stem("BioShock™ Remastered"));
        Assert.Equal("Civilization", Series.Stem("Civilization VI – Deluxe Edition"));
        Assert.Null(Series.Stem("War 2")); Assert.Null(Series.Stem("Dead"));
    }
    [Fact] public void Franchise_names_are_compared_without_filler() => Assert.Equal(Series.Franchise("The Witcher"), Series.Franchise("THE WITCHER franchise"));
    [Fact] public void Portal_has_two_parts_without_strangers()
    {
        var list = Series.Members(Game(620, "Portal 2", "Valve", 2011),
            [Game(400, "Portal", "Valve", 2007), Game(1, "Portal Knights", "Keen", 2017), Game(2, "Bridge Constructor Portal", "Other", 2017), Game(3, "Portal Demo", "Valve", type: 1), Game(4, "Portal Soundtrack", "Valve", type: 11)], _ => false);
        Assert.Equal([400, 620], list.Select(i => i.Id));
    }
    [Fact] public void The_Witcher_stands_in_order_and_a_guest_appearance_does_not_count()
    {
        var list = Series.Members(Game(292030, "The Witcher 3: Wild Hunt", "CDPR", 2015, franchise: "The Witcher"),
            [Game(20920, "The Witcher 2: Assassins of Kings Enhanced Edition", "CDPR", 2011), Game(20900, "The Witcher: Enhanced Edition Director's Cut", "CDPR", 2008),
             Game(544750, "SOULCALIBUR VI", "Bandai", 2018, franchise: "SOULCALIBUR"), Game(5, "The Witcher 4", "CDPR", 2000, franchise: "The Witcher Series", soon: true)], _ => false);
        Assert.Equal([20900, 20920, 292030, 5], list.Select(i => i.Id));
    }
    [Fact] public void Of_two_editions_the_owned_one_stays_else_the_newest()
    {
        ShopItem old = Game(7, "BioShock", year: 2007), fresh = Game(8, "BioShock Remastered", year: 2016), two = Game(9, "BioShock 2", year: 2010);
        Assert.Equal([9, 8], Series.Members(two, [old, fresh], _ => false).Select(i => i.Id));
        Assert.Equal([7, 9], Series.Members(two, [old, fresh], id => id == 7).Select(i => i.Id));
    }
    [Fact] public void Next_is_the_first_unplayed_after_the_last_played_one()
    {
        Assert.Equal(3, Series.Next([1, 2, 3], i => i == 2));
        Assert.Null(Series.Next([1, 2, 3], _ => false)); Assert.Null(Series.Next([1, 2, 3], i => i == 3));
    }
}

public class StoreFactsTests
{
    [Fact] public void Reads_features_languages_series_demo_and_first_release()
    {
        var item = Assert.Single(SteamShop.Parse(JsonNode.Parse("""
        {"response":{"store_items":[{"appid":620,"name":"Portal 2","categories":{"feature_categoryids":[79,67,2]},
          "supported_languages":[{"supported":true,"full_audio":true,"subtitles":true},{"elanguage":1,"supported":true,"subtitles":true}],
          "basic_info":{"franchises":[7,{"name":"Portal"}],"developers":[{"name":"Valve"}],"publishers":[{"name":"Valve"}]},
          "related_items":{"demos":[{"appid":5},{"appid":5}]},"release":{"steam_release_date":1300000000,"original_release_date":1200000000}}]}}
        """)));
        Assert.Equal([79, 67], Comfort.Of(item.Features));
        Assert.Equal([0, 1], item.Menus!); Assert.Equal([0], item.Voiced!); Assert.Equal([0, 1], item.Subbed!);
        Assert.Equal("Portal", item.Franchise); Assert.Equal(["Valve"], item.Makers); Assert.Equal([5], item.Demos);
        Assert.Equal(2008, item.First!.Value.Year);
    }
    [Fact] public void Without_lists_nothing_is_claimed()
    {
        var item = Assert.Single(SteamShop.Parse(JsonNode.Parse("""{"response":{"store_items":[{"appid":1,"name":"X"}]}}""")));
        Assert.Null(item.Features); Assert.Null(item.Menus);
        Assert.Null(Comfort.Spoken(GameFacts.Of(item), 1));
    }
    [Fact] public void Language_line_says_only_what_Steam_lists()
    {
        Text.Use("en");
        var f = new GameFacts(Menus: [0, 1, 2], Voiced: [0], Subbed: [0, 1]);
        Assert.Equal("English: voices, subtitles, and menus", Comfort.Line(Comfort.Spoken(f, 0)!, 0));
        Assert.Equal("German: subtitles and menus", Comfort.Line(Comfort.Spoken(f, 1)!, 1));
        Assert.Equal("French: menus only", Comfort.Line(Comfort.Spoken(f, 2)!, 2));
        Assert.Equal("Not in Italian", Comfort.Line(Comfort.Spoken(f, 3)!, 3));
        Text.Use("de");
        Assert.Equal("Deutsch: Untertitel und Menüs", Comfort.Line(Comfort.Spoken(f, 1)!, 1));
        Text.Use("");
    }
    [Fact] public void Own_language_follows_the_choice_then_Medium_then_Windows()
    {
        Assert.Equal(10, Comfort.Own(10, "de", "fr-FR")); Assert.Equal(1, Comfort.Own(null, "de", "fr-FR"));
        Assert.Equal(2, Comfort.Own(null, "", "fr-FR")); Assert.Equal(22, Comfort.Own(null, "", "pt-BR")); Assert.Equal(7, Comfort.Own(null, "", "zh-TW"));
    }
    [Fact] public void Filters_need_every_feature_and_leave_out_unknown_games()
    {
        var f = new GameFacts(Features: [79, 74], Menus: [1], Voiced: [], Subbed: []);
        Assert.True(Comfort.Lets(null, 0, Comfort.Tongue.Off, 1)); Assert.False(Comfort.Lets(null, 1, Comfort.Tongue.Off, 1));
        Assert.True(Comfort.Lets(f, 3, Comfort.Tongue.Any, 1)); Assert.False(Comfort.Lets(f, 4, Comfort.Tongue.Off, 1)); Assert.False(Comfort.Lets(f, 0, Comfort.Tongue.Voices, 1));
        var q = new ShopQuery(Comfort: 1);
        Assert.True(q.Filters); Assert.False(q.Lets(new ShopItem { Id = 1, Name = "X" })); Assert.True(q.Lets(new ShopItem { Id = 1, Name = "X", Features = [79] }));
    }
}

public class RefundTests
{
    private static readonly DateTime now = new(2027, 3, 1, 12, 0, 0);
    [Fact] public void The_first_list_is_old_and_later_games_get_the_day()
    {
        var first = Refund.Note(null, [1, 2], now)!;
        Assert.All(first.Values, v => Assert.Equal(0, v));
        var next = Refund.Note(first, [1, 2, 3], now)!;
        Assert.Equal(0, next[1]); Assert.Equal(new DateTimeOffset(now).ToUnixTimeSeconds(), next[3]);
        Assert.Null(Refund.Note(null, [], now));
    }
    [Fact] public void The_clock_ends_with_either_limit()
    {
        var seen = new DateTimeOffset(now).ToUnixTimeSeconds();
        var c = Refund.Of(seen, 40, now.AddDays(1))!;
        Assert.Equal(80, c.Left); Assert.Equal(now.AddDays(14), c.Until); Assert.False(c.Urgent);
        Assert.True(Refund.Of(seen, 91, now.AddDays(1))!.Urgent); Assert.True(Refund.Of(seen, 0, now.AddDays(12.5))!.Urgent);
        Assert.Null(Refund.Of(seen, 120, now)); Assert.Null(Refund.Of(seen, 0, now.AddDays(14))); Assert.Null(Refund.Of(0, 0, now)); Assert.Null(Refund.Of(null, 0, now));
    }
}

public class ClockFileTests : InFolder
{
    [Fact] public void Only_own_paid_Steam_games_have_a_clock_and_another_account_starts_anew()
    {
        var path = Path.Combine(Dir, "seen.json"); var now = DateTime.Now;
        var clock = new RefundClock(path);
        clock.Saw("a", [1], now); clock.Saw("a", [1, 2], now);
        var game = new Game { Id = "steam:2", Name = "Portal", Store = Store.Steam, SteamId = 2, Owned = true };
        var paid = new ShopItem { Id = 2, Name = "Portal", Price = new Price("9,99 €", 999, null, 0, null) };
        var again = new RefundClock(path);
        Assert.NotNull(again.For(game, paid, now));
        Assert.Null(again.For(game with { Shared = true }, paid, now)); Assert.Null(again.For(game, paid with { Free = true }, now));
        Assert.Null(again.For(game with { Store = Store.Epic }, paid, now)); Assert.Null(again.For(game with { SteamId = 1 }, paid, now));
        again.Saw("b", [1, 2], now);
        Assert.Null(again.For(game, paid, now));
    }
}

public class AlmostDoneTests
{
    private static AlmostDone.Record R(int got, int total) => new(got, total, null, DateTime.Now, 100);
    [Fact] public void Sixty_percent_with_something_missing_most_complete_first()
    {
        var records = new Dictionary<int, AlmostDone.Record> { [1] = R(6, 10), [2] = R(9, 10), [3] = R(5, 10), [4] = R(10, 10), [5] = R(0, 0), [6] = R(90, 100), [7] = R(9, 10) };
        Assert.Equal([2, 7, 6, 1], AlmostDone.List(records, _ => true).Select(e => e.App));
        Assert.Equal([1], AlmostDone.List(records, id => id == 1).Select(e => e.App));
        Assert.Equal(AlmostDone.Most, AlmostDone.List(Enumerable.Range(1, 30).ToDictionary(i => i, _ => R(9, 10)), _ => true).Count);
    }
    [Fact] public void The_easiest_missing_one_has_the_largest_share_and_a_hidden_one_keeps_its_secret()
    {
        var r = AlmostDone.Read([new("Done", "", null, 90, true, DateTime.Now), new("Rare", "a", null, 2, false, null), new("Common", "secret words", null, 40, false, null, true)], 5, DateTime.Now);
        Assert.Equal((1, 3), (r.Unlocked, r.Total));
        Assert.Equal("Common", r.Easiest!.Name); Assert.True(r.Easiest.Hidden); Assert.Equal("", r.Easiest.Detail);
    }
    [Fact] public void At_most_forty_a_day_the_most_played_first()
    {
        var now = DateTime.Now;
        var played = Enumerable.Range(1, 60).Select(i => (i, i)).ToList();
        var due = AlmostDone.Due(played, new Dictionary<int, AlmostDone.Record>(), 0, now);
        Assert.Equal(40, due.Count); Assert.Equal(60, due[0]);
        Assert.Empty(AlmostDone.Due(played, new Dictionary<int, AlmostDone.Record>(), 40, now));
        var known = new Dictionary<int, AlmostDone.Record> { [1] = R(1, 2) with { Fetched = now, Minutes = 1 }, [2] = R(1, 2) with { Fetched = now.AddDays(-1), Minutes = 1 }, [3] = R(1, 2) with { Fetched = now.AddDays(-31), Minutes = 3 } };
        Assert.Equal([3, 2], AlmostDone.Due([(1, 1), (2, 2), (3, 3)], known, 0, now));
    }
}

public class SecondChanceTests
{
    private static readonly DateTime now = new(2027, 1, 2);
    [Fact] public void Hardly_played_long_ago_liked_and_not_sent_away()
    {
        Assert.True(SecondChance.Eligible(0, null, false, false, 75, now));
        Assert.False(SecondChance.Eligible(90, null, false, false, 90, now)); Assert.False(SecondChance.Eligible(10, now.AddDays(-59), false, false, 90, now));
        Assert.False(SecondChance.Eligible(10, null, true, false, 90, now)); Assert.False(SecondChance.Eligible(10, null, false, true, 90, now)); Assert.False(SecondChance.Eligible(10, null, false, false, 74, now));
    }
    [Fact] public void The_choice_stays_for_the_week()
    {
        Assert.Equal(202653, SecondChance.Week(now));
        var first = SecondChance.Choose(new(), [(1, "a"), (2, "b")], 202653);
        Assert.Equal(1, first.App);
        Assert.Equal(1, SecondChance.Choose(first, [(2, "b"), (1, "a")], 202653).App);
        var other = SecondChance.Choose(first with { App = null, Skipped = [1] }, [(1, "a"), (2, "b")], 202653);
        Assert.Equal(2, other.App);
        Assert.Equal(1, SecondChance.Choose(other, [(1, "a"), (2, "b")], 202701).App);
        Assert.Null(SecondChance.Choose(new(), [], 202653).App);
    }
}

public class RecapTests
{
    [Fact] public void Only_long_rounds_without_a_crash()
    {
        Assert.True(Recap.Due(TimeSpan.FromMinutes(5), null)); Assert.True(Recap.Due(TimeSpan.FromMinutes(5), 1));
        Assert.False(Recap.Due(TimeSpan.FromMinutes(4.9), 0)); Assert.False(Recap.Due(TimeSpan.FromHours(1), unchecked((int)0xC0000005)));
    }
    [Fact] public void Only_achievements_of_this_round_newest_first()
    {
        var start = new DateTime(2027, 1, 1, 20, 0, 0, 500);
        var list = new Achievement[] { new("old", "", null, 1, true, start.AddHours(-1)), new("first", "", null, 1, true, start.AddMilliseconds(-500)), new("later", "", null, 1, true, start.AddMinutes(3)), new("locked", "", null, 1, false, null) };
        Assert.Equal(["later", "first"], Recap.Unlocked(list, start).Select(a => a.Name));
        var card = new Recap("g", start, start, TimeSpan.FromMinutes(6));
        Assert.False(card.Stale(start.AddHours(12))); Assert.True(card.Stale(start.AddHours(13)));
    }
}

public class StageTests : InFolder
{
    [Fact] public void Stages_are_optional_and_unknown_words_survive()
    {
        var old = Path.Combine(Dir, "old.json"); File.WriteAllText(old, """{"Favorites":["steam:620"]}""");
        Assert.Empty(Paths.Load<Library.Notes>(old)!.Stages);
        var path = Path.Combine(Dir, "library.json");
        var notes = new Library.Notes(); notes.Stages["steam:1"] = "abandoned"; notes.Stages["steam:2"] = Stage.Later.Word();
        Paths.Save(path, notes);
        var back = Paths.Load<Library.Notes>(path)!;
        Assert.Equal("abandoned", back.Stages["steam:1"]); Assert.Null(Stages.Of(back.Stages["steam:1"])); Assert.Equal(Stage.Later, Stages.Of(back.Stages["steam:2"]));
        Library.Forget(back, "steam:2"); Assert.False(back.Stages.ContainsKey("steam:2"));
    }
    [Fact] public void Tonight_never_offers_what_is_finished_and_prefers_what_is_begun()
    {
        Game G(string id) => new() { Id = id, Name = id, Store = Store.Own, Installed = true, Minutes = 10 };
        var stage = new Dictionary<string, Stage> { ["a"] = Stage.Finished, ["c"] = Stage.Playing };
        var list = Picks.Tonight([G("a"), G("b"), G("c")], new Dictionary<int, ShopItem>(), Mood.Any, Pace.Any, 1, DateTime.Now, g => stage.TryGetValue(g.Id, out var s) ? s : null);
        Assert.Equal(["c", "b"], list.Select(g => g.Id));
    }
}

public class ReportedBugTests : InFolder
{
    [Fact] public async Task An_answer_that_another_country_overtook_is_asked_again()
    {
        int version = 0, asks = 0;
        var answer = await Offers.Unchanged(() => { asks++; if (asks == 1) version++; return Task.FromResult(asks); }, () => version);
        Assert.Equal(2, answer);
    }
    [Fact] public async Task Nothing_is_cut_off_before_the_new_content_is_written()
    {
        var path = Put("a.medium", "the old and longer content");
        await using (var to = new FileStream(path, FileMode.Open)) await Paths.Overwrite(to, Encoding.UTF8.GetBytes("new"));
        Assert.Equal("new", File.ReadAllText(path));
        using var broken = new Failing(Encoding.UTF8.GetBytes("keep me"));
        await Assert.ThrowsAsync<IOException>(() => Paths.Overwrite(broken, [1]));
        Assert.Equal(7, broken.Length);
    }
    private sealed class Failing : MemoryStream
    {
        public Failing(byte[] old) : base() { base.Write(old, 0, old.Length); }
        public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken stop = default) => throw new IOException("full");
    }
    [Fact] public async Task Numbers_from_the_phone_are_not_cut_to_fit()
    {
        Put("g.exe", "abc");
        var files = new PhoneFiles(Dir, [("g.exe", 3, 0)], "g.exe");
        Assert.Equal("abc"u8.ToArray(), await files.Piece(0, 0, 3));
        Assert.Null(await files.Piece(1L << 32, 0, 3)); Assert.Null(await files.Piece(0, 0, (1L << 32) + 3)); Assert.Null(await files.Piece(0, 0, -1));
    }
}

public class AddOnTests
{
    [Fact]
    public void Soundtracks_come_last_and_other_things_stay_out()
    {
        ShopItem Item(int id, int type) => new() { Id = id, Name = $"Thing {id}", Type = type };
        Assert.Equal([2, 4, 1], AddOns.Order([Item(1, 11), Item(2, 4), Item(3, 0), Item(4, 4)]).Select(i => i.Id));
    }
}
