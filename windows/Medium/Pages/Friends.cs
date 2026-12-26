using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Medium.Text;
using Friend = Medium.SteamAccount.Friend;

namespace Medium;

/// <summary>Who is online on Steam and what they play (on the Mac: FriendsView.swift).</summary>
public sealed class FriendsPage : Page
{
    private static List<Friend>? all;
    private static bool silent;
#if DEBUG
    private static bool pretends;
#else
    private const bool pretends = false;
#endif
    /// <summary>Another account, or none.</summary>
    public static void Forget() { all = null; silent = false; FriendDialog.Forget(); }

    private readonly StackPanel groups = Kit.Col(34);
    private readonly TextBlock line = Kit.T("", 14, FontWeight.Normal, 0.62);
    private readonly Nothing none = new("person.2");
    private readonly TextBox field = Kit.Field(L("Freund oder Spiel", "Friend or game"), 14);
    private readonly Border search;
    private readonly Tap connect;
    private readonly DispatcherTimer often = new() { Interval = TimeSpan.FromSeconds(75) };
    private string shown = "";
    private bool asking;
    public override string Tab => "friends";

    public FriendsPage()
    {
        search = new Border { Width = 230, Height = 38, CornerRadius = new(12), Padding = new(14, 0), Background = Kit.White(0.1), Child = field, VerticalAlignment = VerticalAlignment.Center, IsVisible = false };
        field.VerticalAlignment = VerticalAlignment.Center;
        field.GotFocus += (_, _) => search.Background = Kit.White(0.17); field.LostFocus += (_, _) => search.Background = Kit.White(0.1);
        field.TextChanged += (_, _) => Fill();
        var from = Kit.Button(L("Von einem Freund …", "From a Friend…"), "tray.and.arrow.down", Look.Soft, () => Window.Show(new OpenDialog()), 13.5);
        ToolTip.SetTip(from, L("Eine Disc auspacken, die dir ein Freund geschickt hat", "Unwrap a disc a friend sent you"));
        var right = Kit.Row(10, search, from); right.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(right, 1);
        var head = new Grid { ColumnDefinitions = new("*,Auto"), Children = { Kit.Col(4, Kit.Title(L("Freunde", "Friends")), line), right } };
        connect = Kit.Button(L("Mit Steam verbinden", "Connect to Steam"), null, Look.White, () => Window.Show(new SteamSignIn())); connect.IsVisible = false;
        Children.Add(new Scroller(Kit.Col(26, head, Kit.Col(20, none, connect), groups).With(c => c.Margin = new(48, 84, 48, 60))));
        often.Tick += (_, _) => { if (Window.IsActive) _ = Ask(); };
        Fill();
    }
    public override Page Fresh() => new FriendsPage();
    public override Tap? FirstTap => connect.IsVisible ? connect : groups.Children.OfType<StackPanel>().SelectMany(g => ((Panel)g.Children[1]).Children.OfType<Tap>()).FirstOrDefault();
    // Fresh while the page is open.
    public override void Came() { Settings.Changed += Again; Library.Now.Changed += Again; often.Start(); Fill(); _ = Ask(); }
    public override void Left() { Settings.Changed -= Again; Library.Now.Changed -= Again; often.Stop(); }
    private void Again() { Fill(); if (all is null) _ = Ask(); }

    private async Task Ask()
    {
        if (asking || !SteamAccount.SignedIn) return;
        asking = true;
        try { var now = await SteamAccount.Friends(); await Window.Calm(); if (!SteamAccount.SignedIn) return; silent = now is null; all = now ?? all; Fill(); } finally { asking = false; }
    }
    private void Fill()
    {
        var on = SteamAccount.SignedIn || pretends; if (!on) all = null;
        var list = all ?? []; var text = (field.Text ?? "").Trim();
        connect.IsVisible = !on;
        search.IsVisible = list.Count > 8 || text != "";
        line.Text = list.Count == 0 ? "" : silent ? L("Steam antwortet gerade nicht.", "Steam is not answering right now.") : L($"{list.Count(f => f.State < 3)} von {list.Count} online", $"{list.Count(f => f.State < 3)} of {list.Count} online");
        var seen = text == "" ? list : [.. list.Where(f => f.Name.Contains(text, StringComparison.CurrentCultureIgnoreCase) || f.Game?.Contains(text, StringComparison.CurrentCultureIgnoreCase) == true)];
        none.IsVisible = !on || seen.Count == 0;
        if (!on) none.Say(L("Verbinde Steam, dann siehst du hier, wer gerade spielt.", "Connect Steam to see here who is playing right now."), true);
        else if (seen.Count == 0) none.Say(text != "" ? L("Niemand gefunden.", "Nobody found.") : all is not null ? L("Hier stehen deine Freunde von Steam.", "Your friends from Steam appear here.") : silent ? L("Steam antwortet gerade nicht.", "Steam is not answering right now.") : L("Wird geladen …", "Loading…"), all is not null || silent);
        var kept = Library.Now.Mine.Friends;
        var says = string.Join("|", seen.Select(f => $"{f.Id} {f.Name} {f.State} {f.Game} {f.Note} {f.Avatar} {kept.Contains(f.Id)}"));
        if (says == shown) return;   // the same as before: nothing to build
        var first = shown == ""; shown = says;
        var chosen = KeyCursor.Current is { Tag: string id } c && groups.Children.OfType<StackPanel>().Any(g => ((Panel)g.Children[1]).Children.Contains(c)) ? id : null;
        groups.Children.Clear();
        Add(L("Favoriten", "Favourites"), seen.Where(f => kept.Contains(f.Id)));
        var rest = seen.Where(f => !kept.Contains(f.Id)).ToList();
        Add(L("Spielen gerade", "Playing Now"), rest.Where(f => f.State == 0));
        Add("Online", rest.Where(f => f.State is 1 or 2));
        Add("Offline", rest.Where(f => f.State > 2));
        if (first && IsVisible) groups.Appear();
        // The list is new, the person with the keys on somebody stays with them.
        if (chosen is not null && groups.Children.OfType<StackPanel>().SelectMany(g => ((Panel)g.Children[1]).Children.OfType<Tap>()).FirstOrDefault(t => (string?)t.Tag == chosen) is { } same) KeyCursor.Choose(same, false);
    }
    private void Add(string title, IEnumerable<Friend> some)
    {
        var list = some.ToList(); if (list.Count == 0) return;
        var row = new WrapPanel { Margin = new(-10, 0, -10, 0) };
        foreach (var f in list) row.Children.Add(Row(f));
        groups.Children.Add(Kit.Col(12, Kit.Row(10, Kit.T(title, 20, FontWeight.Bold), Kit.T($"{list.Count}", 14, FontWeight.Medium, 0.5)), row));
    }
    private static Tap Row(Friend f)
    {
        var words = Kit.Col(2, Kit.T(f.Name, 15, FontWeight.SemiBold), Kit.T(f.Note, 13, FontWeight.Normal, 0.62)); words.VerticalAlignment = VerticalAlignment.Center; words.Width = 196;
        return new Tap(Kit.Row(14, Face(f, 44), words), Look.Bare, () => Window.Show(new FriendDialog(f))) { Tag = f.Id, Corner = 14, Inset = new(10, 8), Margin = new(0, 0, 12, 6) };
    }
    /// <summary>The picture, or the first letter, with a dot for being there.</summary>
    public static Control Face(Friend f, double size)
    {
        var face = Kit.Art(f.Avatar, size, size, size / 2); face.Opacity = f.State > 2 ? 0.6 : 1;
        var all = new Panel { Width = size, Height = size, Children = { face }, VerticalAlignment = VerticalAlignment.Center };
        if (f.Avatar is null) all.Children.Add(Kit.T(System.Globalization.StringInfo.GetNextTextElement(f.Name).ToUpper(Culture), size * 0.42 / Settings.Now.TextSize, FontWeight.Bold, 0.8).With(t => t.HorizontalAlignment = HorizontalAlignment.Center));
        if (f.State <= 2) all.Children.Add(new Border { Width = size * 0.24, Height = size * 0.24, CornerRadius = new(size), Background = new SolidColorBrush(f.State == 0 ? Color.FromRgb(72, 209, 96) : f.State == 1 ? Color.FromRgb(52, 140, 255) : Color.FromRgb(255, 204, 40)), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom, Margin = new(0, 0, 0.5, 0.5) });
        return all;
    }
#if DEBUG
    /// <summary>For pictures: people who do not exist.</summary>
    public static void Pretend(List<Friend> some) { all = some; pretends = true; }
#endif
}

/// <summary>A friend: what they play, what you both have, and how you compare.</summary>
public sealed class FriendDialog : Dialog
{
    private static readonly Dictionary<string, SteamAccount.Profile> known = [];
    private static readonly Dictionary<string, SteamShop.Compared[]> compared = [];
    public static void Forget() { known.Clear(); compared.Clear(); }

    private readonly Friend friend;
    private readonly TextBlock line = Kit.T("", 14, FontWeight.Normal, 0.62);
    private readonly StackPanel body, below;
    private SteamAccount.Profile? profile;
    private bool loaded, every;
    private int page;
    private bool inGame;

    public FriendDialog(Friend f) : this(f, Kit.Col(24), Kit.Row(10)) { }
    private FriendDialog(Friend f, StackPanel body, StackPanel below) : base(f.Name, Kit.Col(20), 700)
    {
        (friend, this.body, this.below) = (f, body, below);
        below.HorizontalAlignment = HorizontalAlignment.Right; body.MinHeight = 330;
        var all = (StackPanel)Inside!; all.Children.Add(line.With(t => t.Margin = new(0, -8, 0, 0))); all.Children.Add(body); all.Children.Add(below);
        loaded = known.TryGetValue(f.Id, out profile);
        Person();
        if (!loaded) _ = Load();
    }
    /// <summary>Escape goes back one step first.</summary>
    public override void Close() { if (inGame) { Person(); return; } base.Close(); }

    private async Task Load()
    {
        profile = await SteamAccount.ProfileOf(friend.Id); loaded = true;
        if (profile is not null) known[friend.Id] = profile;
        if (!inGame) Person(true);
    }
    private void Buttons(params Tap[] some)
    {
        var keys = KeyCursor.Current is { } c && below.Children.Contains(c);
        below.Children.Clear(); foreach (var t in some) { t.Height = 38; below.Children.Add(t); }
        SetFirst(some[^1]); if (keys) KeyCursor.Choose(some[^1], false);
    }
    private void Out(string address) { base.Close(); Opener.Open(address); }

    private void Person(bool soft = false)
    {
        page++; inGame = false; if (Heading is not null) Heading.Text = friend.Name; line.Text = friend.Note;
        body.Children.Clear();
        var games = profile?.Games; var shared = SteamAccount.Shared(Library.Now.Games, games ?? []);
        // Head: the picture and a few numbers.
        var facts = Kit.Row(34); facts.VerticalAlignment = VerticalAlignment.Center;
        void Fact(string value, string title) => facts.Children.Add(Kit.Col(1, Kit.T(value, 24, FontWeight.Bold), Kit.T(title, 13, FontWeight.Normal, 0.62)));
        if (profile?.Level is { } level) Fact($"{level}", "Level");
        if (games is not null) { Fact(games.Count.ToString("N0", Culture), L("Spiele", "Games")); Fact((games.Sum(g => (long)g.Minutes) / 60).ToString("N0", Culture), L("Stunden", "Hours")); }
        if (shared.Count > 0) Fact(shared.Count.ToString("N0", Culture), L("Gemeinsam", "Shared"));
        body.Children.Add(Kit.Row(22, FriendsPage.Face(friend, 84), facts));
        var lib = Library.Now;
        body.Children.Add(Kit.Row(12, Kit.Switch(lib.Mine.Friends.Contains(friend.Id), on => lib.Keep(friend.Id, on)), Kit.T(L("Favorit", "Favourite"), 14, FontWeight.SemiBold)));
        void Quiet(string text) => body.Children.Add(Kit.T(text, 14, FontWeight.Normal, 0.62, true));
        if (!loaded) Quiet(L("Wird geladen …", "Loading…"));
        else if (profile is null) Quiet(L("Steam gibt das Profil gerade nicht heraus.", "Steam does not hand out the profile right now."));
        else if (games is not { Count: > 0 }) Quiet(L($"{friend.Name} zeigt die eigenen Spiele nicht.", $"{friend.Name} does not show their games."));
        else
        {
            var recent = games.Where(g => g.Recent > 0).OrderByDescending(g => g.Recent).ToList();
            var row = Kit.Row(16);
            foreach (var g in (recent.Count > 0 ? recent : games).Take(5))
            {
                var game = Library.Now.Steam(g.Id) ?? new Game { Id = $"steam:{g.Id}", Name = g.Name, SteamId = g.Id, Store = Store.Steam, Owned = false };
                row.Children.Add(new Tap(Kit.Col(8, Kit.Art(game, false, 114, 171, 10), Kit.T(Hours(recent.Count > 0 ? g.Recent : g.Minutes), 13, FontWeight.Normal, 0.62)), Look.Picture, () => { base.Close(); MainWindow.Now.Open(game); }).With(t => { ToolTip.SetTip(t, g.Name); Avalonia.Automation.AutomationProperties.SetName(t, g.Name); }));
            }
            body.Children.Add(Kit.Col(14, Kit.T(recent.Count > 0 ? L("In den letzten zwei Wochen", "In the Last Two Weeks") : L("Am meisten gespielt", "Most Played"), 18, FontWeight.Bold), row));
            if (shared.Count == 0) Quiet(L("Ihr habt noch kein Spiel gemeinsam.", "You have no game in common yet.")); else body.Children.Add(Together(shared));
        }
        if (soft) body.Appear(0.3, 10);
        var talk = Kit.Button(L("Nachricht auf Steam", "Message on Steam"), "arrow.up.forward", Look.Soft, () => Out($"steam://friends/message/{friend.Id}"), 13.5);
        var web = Kit.Button(L("Profil auf Steam", "Profile on Steam"), "arrow.up.forward", Look.Soft, () => Out($"https://steamcommunity.com/profiles/{friend.Id}"), 13.5);
        if (friend.App is { } app) Buttons(web, talk, Kit.Button(L("Spiel ansehen", "View Game"), null, Look.White, () => { base.Close(); MainWindow.Now.Open(Library.Now.Steam((int)app) ?? new Game { Id = $"steam:{app}", Name = friend.Game ?? "", SteamId = (int)app, Store = Store.Steam, Owned = false }); }, 13));
        else Buttons(web, talk);
    }
    private static string Hours(int minutes) => minutes == 0 ? "–" : Played(minutes).Replace(L(" gespielt", " played"), "");

    private Control Together(List<SteamAccount.SharedGame> all)
    {
        var rows = Kit.Col(0);
        TextBlock Side(string text, bool leads, double opacity) => Kit.T(text, 14, leads ? FontWeight.Bold : FontWeight.Normal, opacity).With(t => { t.Width = 92; t.TextAlignment = TextAlignment.Right; });
        var head = new Grid { ColumnDefinitions = new("*,92,14,92,30"), Margin = new(10, 0, 10, 4) };
        void Put(Panel to, Control c, int at) { Grid.SetColumn(c, at); to.Children.Add(c); }
        Put(head, Side(L("Du", "You"), false, 0.62), 1); Put(head, Side(friend.Name, false, 0.62), 3);
        rows.Children.Add(head);
        foreach (var g in every ? all : all.Take(6))
        {
            var row = new Grid { ColumnDefinitions = new("*,92,14,92,30"), Width = 700 - 56 - 20 };
            Put(row, new Grid { ColumnDefinitions = new("88,*"), Children = { Kit.Art(g.Game, true, 74, 35, 6).With(a => a.HorizontalAlignment = HorizontalAlignment.Left), Kit.T(g.Game.Name, 14, FontWeight.SemiBold).With(t => Grid.SetColumn(t, 1)) } }, 0);
            // Whoever played more stands out.
            Put(row, Side(Hours(g.Mine), g.Mine > g.Theirs, g.Mine > g.Theirs ? 1 : 0.6), 1); Put(row, Side(Hours(g.Theirs), g.Theirs > g.Mine, g.Theirs > g.Mine ? 1 : 0.6), 3);
            Put(row, new Icon("chevron.right", 12) { Opacity = 0.6, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center }, 4);
            rows.Children.Add(new Tap(row, Look.Bare, () => Compare(g)) { Corner = 10, Inset = new(10, 7) });
        }
        var title = Kit.T(L("Gemeinsame Spiele", "Shared Games"), 18, FontWeight.Bold);
        if (all.Count <= 6) return Kit.Col(8, title, rows);
        var more = Kit.Button(every ? L("Weniger", "Show Less") : L("Alle anzeigen", "Show All"), null, Look.Bare, () => { every = !every; Person(); }, 13.5); more.HorizontalAlignment = HorizontalAlignment.Right;
        return Kit.Col(8, new Panel { Children = { title, more } }, rows);
    }

    /// <summary>One game, both players: hours, then every achievement with a mark for each.</summary>
    private async void Compare(SteamAccount.SharedGame g)
    {
        var mine = ++page; inGame = true;
        if (Heading is not null) Heading.Text = g.Game.Name; line.Text = L($"Du und {friend.Name}", $"You and {friend.Name}");
        body.Children.Clear();
        const double wide = 380; double most = Math.Max(Math.Max(g.Mine, g.Theirs), 1);
        Control Bar(string name, int minutes)
        {
            var fill = new Border { Background = Brushes.White, CornerRadius = new(4), HorizontalAlignment = HorizontalAlignment.Left, Width = 0, Height = 8 };
            Clock.Glide(Clock.Moves ? 0.6 : 0, t => fill.Width = wide * minutes / most * t);
            return Kit.Row(14, Kit.T(name, 14, FontWeight.SemiBold).With(t => t.Width = 130), new Border { Width = wide, Height = 8, CornerRadius = new(4), Background = Kit.White(0.14), Child = fill, VerticalAlignment = VerticalAlignment.Center }, Kit.T(Hours(minutes), 14).With(t => { t.Width = 92; t.TextAlignment = TextAlignment.Right; }));
        }
        body.Children.Add(Kit.Col(12, Bar(L("Du", "You"), g.Mine), Bar(friend.Name, g.Theirs)));
        var wait = Kit.T(L("Wird geladen …", "Loading…"), 14, FontWeight.Normal, 0.62, true); body.Children.Add(wait);
        Buttons(Kit.Button(friend.Name, "chevron.left", Look.Soft, () => Person(true), 13.5));
        var key = $"{friend.Id} {g.Game.SteamId}";
        if (!compared.TryGetValue(key, out var list) && g.Game.SteamId is { } id && await SteamShop.Compare(id, friend.Id) is { } found) compared[key] = list = found;
        if (mine != page) return;
        if (list is not { Length: > 0 }) { wait.Text = list is null ? L("Steam gibt die Erfolge gerade nicht heraus.", "Steam does not hand out the achievements right now.") : L("Dieses Spiel hat keine Erfolge.", "This game has no achievements."); return; }
        body.Children.Remove(wait);
        Control Mark(bool on) => new Panel { Width = 84, Children = { on ? new Icon("checkmark", 17) { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } : new Border { Width = 5, Height = 5, CornerRadius = new(3), Background = Kit.White(0.28), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } } };
        Control Sum(string name, int n) => Kit.Col(1, Kit.T(name, 13, FontWeight.Normal, 0.62).With(t => t.TextAlignment = TextAlignment.Center), Kit.T($"{n}/{list.Length}", 14, FontWeight.Bold).With(t => t.TextAlignment = TextAlignment.Center)).With(c => c.Width = 84);
        Grid Line(Control left, Control a, Control b) { Grid.SetColumn(a, 1); Grid.SetColumn(b, 2); return new Grid { ColumnDefinitions = new("*,84,84"), Children = { left, a, b } }; }
        var rows = Kit.Col(14, Line(Kit.T(L("Erfolge", "Achievements"), 20, FontWeight.Bold), Sum(L("Du", "You"), list.Count(a => a.Mine)), Sum(friend.Name, list.Count(a => a.Theirs))));
        body.Children.Add(rows);
        foreach (var (a, n) in list.Take(400).Select((a, n) => (a, n)))
        {
            // First what can be seen, then a few at a time.
            if (n >= 12 && n % 8 == 0) { await Task.Delay(16); if (mine != page) return; }
            var words = Kit.Col(2, Kit.T(a.Item.Name, 14, FontWeight.SemiBold), Kit.T(a.Item.Detail, 12.5, FontWeight.Normal, 0.62)); words.VerticalAlignment = VerticalAlignment.Center; words.Width = 380;
            rows.Children.Add(Line(Kit.Row(14, Kit.Art(a.Item.Icon, 46, 46, 9), words), Mark(a.Mine), Mark(a.Theirs)));
        }
    }
#if DEBUG
    public static void Pretend(string id, SteamAccount.Profile p) => known[id] = p;
    public static void Pretend(string id, int game, Achievement[] all) => compared[$"{id} {game}"] = [.. all.Select((a, n) => new SteamShop.Compared(a, n % 3 != 0, n % 4 != 1)).OrderBy(c => c.Mine != c.Theirs ? 0 : c.Mine ? 1 : 2)];
#endif
}
