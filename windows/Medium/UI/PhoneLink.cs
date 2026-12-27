using System.Text.Json.Nodes;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using static Medium.Text;

namespace Medium;

/// <summary>What paired phones see and may do. Lives on the window's thread; only the controller's packets take the short way.</summary>
public sealed class PhoneLink
{
    public static PhoneLink Now { get; } = new();
    private readonly PhoneServer server = new();
    private readonly Dictionary<string, PhoneServer.Link> links = [];
    private readonly Dictionary<string, string> told = [];
    private readonly DispatcherTimer follow = new() { Interval = TimeSpan.FromSeconds(1) };
    private byte[]? offered;
    private int round;

    public List<Phone> Phones { get; private set; } = [];
    public string? Offer { get; private set; }
    /// <summary>The port is taken by another program.</summary>
    public bool Blocked { get; private set; }
    public event Action? Changed;
    public event Action<Phone>? Paired;
    public bool IsConnected(Phone p) => links.ContainsKey(p.Id);

    private PhoneLink()
    {
        server.Message += (l, m) => Dispatcher.UIThread.Post(() => Take(l, m));
        server.Closed += l => Dispatcher.UIThread.Post(() => Closed(l));
        server.Paired += p => Dispatcher.UIThread.Post(() => { Phones.RemoveAll(o => o.Id == p.Id); Phones.Add(p); offered = null; Offer = null; Save(); Renew(); Paired?.Invoke(p); });
        server.Pad += Buttons;
        follow.Tick += (_, _) => Follow();
        retry.Tick += (_, _) => Retry();
    }

    /// <summary>Medium listens only when a phone is paired or a code is on the screen.</summary>
    public void Start()
    {
        if (Secrets.Read("phones") is { } text)
            try { Phones = PhoneServer.Usable(System.Text.Json.JsonSerializer.Deserialize<List<Phone>>(text) ?? []); } catch (System.Text.Json.JsonException) { }
        Renew();
    }
    public void Stop() { follow.Stop(); retry.Stop(); server.Stop(); lock (pads) { players.Clear(); holder = null; Unplug(); } }
    private void Save() => Secrets.Write("phones", Phones.Count == 0 ? null : System.Text.Json.JsonSerializer.Serialize(Phones));
    private void Renew()
    {
        server.Know(Phones, offered);
        if (Phones.Count > 0 || offered is not null) Blocked = !server.Start(); else { Blocked = false; server.Stop(); }
        // The port may be free again in a moment.
        if (Blocked) retry.Start(); else retry.Stop();
        Changed?.Invoke();
    }
    /// <summary>One for all tries: each call used to begin a chain of its own.</summary>
    private readonly DispatcherTimer retry = new() { Interval = TimeSpan.FromSeconds(3) };
    private void Retry() { if (server.Start()) Renew(); }
    public void BeginPairing() { offered = System.Security.Cryptography.RandomNumberGenerator.GetBytes(32); Offer = Wire.Link(Wire.Addresses(), Environment.MachineName, Me, offered); Renew(); }
    /// <summary>The network may come or change while the code is on the screen.</summary>
    public void LookAgain()
    {
        if (offered is null) return;
        var link = Wire.Link(Wire.Addresses(), Environment.MachineName, Me, offered);
        if (link != Offer) { Offer = link; Changed?.Invoke(); }
    }
    public void EndPairing() { offered = null; Offer = null; Renew(); }
    public void Forget(Phone p) { Phones.RemoveAll(o => o.Id == p.Id); Save(); Renew(); }
    /// <summary>Tells this PC from another one of the same name; says nothing about it.</summary>
    private static string Me { get { var s = Settings.Now; if (s.PhoneId == "") { s.PhoneId = Guid.NewGuid().ToString("N"); Settings.Save(false); } return s.PhoneId; } }

    private void Closed(PhoneServer.Link l)
    {
        Hold(l, false);
        if (links.GetValueOrDefault(l.Phone.Id) != l) return;
        links.Remove(l.Phone.Id); told.Remove(l.Phone.Id); told.Remove("lib" + l.Phone.Id);
        if (links.Count == 0) follow.Stop();
        Changed?.Invoke();
    }

    // MARK: Messages

    private static JsonObject Note(string s) => new() { ["t"] = "note", ["text"] = s };
    private async void Take(PhoneServer.Link l, JsonNode m)
    {
        var lib = Library.Now; var window = MainWindow.Now;
        Game? Meant() => m.At("id").Str() is { } id ? lib[id] : null;
        switch (m.At("t").Str())
        {
            case "hello":
                // Back on a new connection: the old one must not keep the controller, or its last buttons stay pressed.
                if (links.GetValueOrDefault(l.Phone.Id) is { } old && old != l) Hold(old, false);
                links[l.Phone.Id] = l; told.Remove(l.Phone.Id); round = 0; follow.Start(); Follow(); Changed?.Invoke(); break;
            case "library": server.Post(l, Games()); break;
            case "wishes":
                var steam = await SteamAccount.Wishes();
                server.Post(l, new JsonObject { ["t"] = "wishes", ["apps"] = new JsonArray([.. lib.Mine.Wishes.Concat(steam ?? []).Distinct().Where(i => !lib.Has(i)).Take(200).Select(i => (JsonNode)i)]) }); break;
            case "friends":
                var friends = await SteamAccount.Friends();
                server.Post(l, new JsonObject
                {
                    ["t"] = "friends", ["note"] = SteamAccount.SignedIn ? "" : "signin",
                    ["list"] = new JsonArray([.. (friends ?? []).Select(f => (JsonNode)new JsonObject { ["id"] = f.Id, ["name"] = f.Name, ["state"] = f.State, ["avatar"] = f.Avatar, ["game"] = f.Game, ["app"] = f.App, ["seen"] = f.Seen })])
                }); break;
            case "achievements" when m.At("app").Int() is { } app:
                var all = await SteamShop.Achievements((int)app) ?? [];   // without an answer the phone would wait for good
                server.Post(l, new JsonObject
                {
                    ["t"] = "achievements", ["app"] = app,
                    ["list"] = new JsonArray([.. all.Select(a => (JsonNode)new JsonObject { ["name"] = a.Name, ["detail"] = a.Detail, ["icon"] = a.Icon ?? "", ["share"] = a.Share, ["done"] = a.Unlocked, ["at"] = a.When is { } w ? new DateTimeOffset(w).ToUnixTimeSeconds() : 0 })])
                }); break;
            case "play" when Meant() is { } g: window.Play(g); if (!g.Installed) server.Post(l, Note("confirm")); break;
            case "install" when Meant() is { } g: server.Post(l, Note(Launcher.Install(g) ? "confirm" : "nostore")); break;
            case "files" when Meant() is { } g:
                if ((g.Store >= Store.Minecraft ? null /* these need their launcher */ : g.Store == Store.Own ? g.Exe is { } own ? PhoneFiles.RootOf(own) : null : g.Folder) is not { } root || await Task.Run(() => PhoneFiles.Read(root, g.Exe)) is not { } files) { server.Post(l, Note("files")); break; }
                l.Files = files;
                server.Post(l, new JsonObject
                {
                    ["t"] = "files", ["exe"] = files.Exe, ["args"] = g.Store is Store.Own or Store.Gog ? g.Arguments ?? "" : "",
                    ["list"] = new JsonArray([.. files.List.Select(f => (JsonNode)new JsonArray(f.Path, f.Size, f.Date))])
                }); break;
            case "stop": await Launcher.Now.Quit(); break;
            case "pad": Hold(l, m.At("on").Yes()); break;
        }
    }

    // MARK: Lists

    private static JsonObject Games() => new()
    {
        ["t"] = "library",
        ["games"] = new JsonArray([.. Library.Now.Games.Select(g =>
        {
            var o = new JsonObject { ["id"] = g.Id, ["name"] = g.Name, ["min"] = g.Minutes, ["inst"] = g.Installed, ["fav"] = Library.Now.IsFavorite(g), ["lock"] = false };
            if (g.SteamId is { } a) o["app"] = a;
            if (g.LastPlayed is { } d) o["last"] = new DateTimeOffset(d).ToUnixTimeSeconds();
            return (JsonNode)o;
        })])
    };
    private static JsonObject Status()
    {
        var o = new JsonObject
        {
            ["t"] = "state", ["setup"] = false,
            ["downloads"] = new JsonArray([.. Library.Now.Games.Where(g => g is { Installed: false, Progress: not null }).Select(g => (JsonNode)new JsonObject { ["app"] = g.SteamId ?? 0, ["name"] = g.Name, ["title"] = L("Wird geladen", "Downloading"), ["part"] = g.Progress, ["speed"] = 0, ["paused"] = false })])
        };
        if (Launcher.Now is { Running: { } r } now)
        {
            var g = new JsonObject { ["id"] = r.Id, ["name"] = r.Name, ["paused"] = false, ["starting"] = now.Starting };
            if (r.SteamId is { } a) g["app"] = a;
            o["running"] = g;
        }
        return o;
    }
    /// <summary>Tells the phones what changed, once a second at most.</summary>
    private void Follow()
    {
        Tell("", Status());
        if (round % 5 == 0) Tell("lib", Games());
        if (round++ % 5 == 4 && Library.Now.Games.Where(g => g is { Installed: false, Progress: not null }).ToList() is { Count: > 0 } waiting) _ = Rescan(waiting, round % 30 == 0);
        void Tell(string kind, JsonObject o)
        {
            var text = o.ToJsonString();
            foreach (var (id, l) in links) if (told.GetValueOrDefault(kind + id) != text) { told[kind + id] = text; server.Post(l, o); }
        }
    }

    private string written = "";
    /// <summary>While a game is played, the stores are read again only when Steam has written about a download, else every half minute.</summary>
    private async Task Rescan(List<Game> waiting, bool due)
    {
        var manifests = waiting.Where(g => g is { Store: Store.Steam, Folder: not null }).Select(g => Path.GetFullPath(Path.Combine(g.Folder!, "..", "..", $"appmanifest_{g.SteamId}.acf"))).ToList();
        var now = await Task.Run(() => string.Join(' ', manifests.Select(f => File.GetLastWriteTimeUtc(f).Ticks)));
        if (Launcher.Now is { Running: not null, Starting: false } && now == written && !due) return;
        written = now;
        await Library.Now.Refresh();
    }

    // MARK: Controller

    private readonly object pads = new();
    private VirtualPad? pad;
    private PhoneServer.Link? holder;
    private PadState last;
    /// <summary>The phones whose controller is switched on, the newest last.</summary>
    private readonly List<PhoneServer.Link> players = [];
    /// <summary>Of several phones the one that took the controller last has it; when it lets go, the one before has it again.</summary>
    private void Hold(PhoneServer.Link l, bool on)
    {
        lock (pads)
        {
            if (!players.Remove(l) && !on) return;
            if (on) players.Add(l);
            var next = players.LastOrDefault();
            if (next == holder && !on) return;
            holder = next; last = default;
            if (next is null) Unplug();
            else if (OperatingSystem.IsWindows())
            {
                if (pad is null && on && (pad = VirtualPad.Plug()) is { } p) p.Felt += Feel;
                pad?.Set(default);   // nothing the other phone held stays pressed
            }
        }
        MainWindow.Now.Pad.Phone(holder is not null && pad is null ? default(PadState) : null);
        if (on && pad is null) server.Post(l, Note("driver"));
    }
    private void Unplug() { if (OperatingSystem.IsWindows()) pad?.Dispose(); pad = null; }
    private void Feel(byte heavy, byte light) { if (holder is { } l) server.Post(l, new JsonObject { ["t"] = "rumble", ["l"] = heavy * 257, ["r"] = light * 257 }); }
    /// <summary>On the network's thread: a game gets the buttons without waiting for the window.</summary>
    private void Buttons(PhoneServer.Link l, PadState s)
    {
        bool own, home;
        lock (pads)
        {
            if (l != holder) return;
            home = (s.Buttons & ~last.Buttons & PadState.Guide) != 0; last = s; own = pad is null;
            if (OperatingSystem.IsWindows()) pad?.Set(s);
        }
        if (own) Dispatcher.UIThread.Post(() => { if (l == holder) MainWindow.Now.Pad.Phone(s); }, DispatcherPriority.Input);
        // The button in the middle brings Medium back, unless a game runs.
        if (home) Dispatcher.UIThread.Post(() => { if (Launcher.Now.Running is null) MainWindow.Now.ComeForward(); });
    }
}

/// <summary>The code a phone scans to belong to this PC.</summary>
public sealed class PhonePairing : Dialog
{
    private readonly TextBlock state;
    private readonly Border code;
    private bool open = true;
    private string? drawn;
    private readonly DispatcherTimer again = new() { Interval = TimeSpan.FromSeconds(2) };
    public PhonePairing() : this(new Border { Width = 232, Height = 232, CornerRadius = new(18), Background = Kit.White(0.1), HorizontalAlignment = HorizontalAlignment.Center }, Kit.T(L("Warte auf dein Handy …", "Waiting for your phone…"), 13.5, FontWeight.Medium, 0.75, true)) { }
    private PhonePairing(Border code, TextBlock state) : base(L("Handy verbinden", "Connect a phone"), Kit.Col(18,
        Kit.T(L("Installiere die Medium-App auf deinem Android-Handy und richte dann seine Kamera auf den Code. Kopiert sie ihn nur, füge ihn in der App ein. Beide müssen im selben WLAN sein. Fragt Windows, ob Medium ins Netzwerk darf, erlaube es für private Netzwerke.",
            "Install the Medium app on your Android phone, then point its camera at the code. If it only copies the code, paste it in the app. Both have to be in the same Wi-Fi. If Windows asks whether Medium may use the network, allow it for private networks."), 13.5, FontWeight.Normal, 0.85, true), code, state), 420, (L("Abbrechen", "Cancel"), null))
    {
        this.code = code; this.state = state; state.TextAlignment = TextAlignment.Center; state.HorizontalAlignment = HorizontalAlignment.Center;
        PhoneLink.Now.BeginPairing(); PhoneLink.Now.Paired += Done; PhoneLink.Now.Changed += Look;
        again.Tick += (_, _) => PhoneLink.Now.LookAgain(); again.Start();
        Look();
    }
    private void Look()
    {
        if (PhoneLink.Now.Offer is not { } offer) return;
        if (PhoneLink.Now.Blocked) state.Text = L("Ein anderes Programm benutzt den Anschluss 47630. Beende es und versuch es noch einmal.", "Another program uses port 47630. Close it and try again.");
        else if (Wire.Addresses().Count == 0) state.Text = L("Dieser PC ist in keinem Netzwerk.", "This PC is not in a network.");
        else { state.Text = L("Warte auf dein Handy …", "Waiting for your phone…"); if (drawn != offer) { drawn = offer; SteamSignIn.Draw(code, offer); } }
    }
    private async void Done(Phone p) { code.IsVisible = false; state.Text = L($"{p.Name} ist verbunden.", $"{p.Name} is connected."); await Task.Delay(1600); Close(); }
    public override void Close() { if (!open) return; open = false; again.Stop(); PhoneLink.Now.Paired -= Done; PhoneLink.Now.Changed -= Look; PhoneLink.Now.EndPairing(); base.Close(); }
}
