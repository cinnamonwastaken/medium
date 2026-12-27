using System.IO.Compression;
using System.Text.Json.Nodes;
using Microsoft.Win32;

namespace Medium;

public enum Store { Steam, Epic, Gog, Itch, Own, Minecraft, Hoyo, Riot, BattleNet, Ubisoft, Ea, Rockstar, Xbox, Amazon, Roblox, Wargaming, Solo }   // new ones at the end: the numbers stand in saved files

public static class StoreNames
{
    public static string Title(this Store s) => s switch
    {
        Store.Steam => "Steam", Store.Epic => "Epic Games", Store.Gog => "GOG", Store.Itch => "itch.io", Store.Minecraft => "Minecraft Launcher", Store.Hoyo => "HoYoPlay",
        Store.Riot => "Riot Games", Store.BattleNet => "Battle.net", Store.Ubisoft => "Ubisoft Connect", Store.Ea => "EA app", Store.Rockstar => "Rockstar Games", Store.Xbox => "Xbox", Store.Amazon => "Amazon Games", Store.Roblox => "Roblox", Store.Wargaming => "Wargaming",
        Store.Solo => Text.L("Eigener Launcher", "Own launcher"), _ => Text.L("Eigene", "Your own")
    };
}

/// <summary>A game Medium found on this PC or in the user's account.</summary>
public sealed record Game
{
    /// <summary>"steam:620", "epic:Fortnite", "own:3f…": stays the same for good.</summary>
    public required string Id { get; init; }
    public required string Name { get; init; }
    public Store Store { get; init; }
    public int? SteamId { get; init; }
    public bool Installed { get; init; }
    /// <summary>0…1 while the store downloads it.</summary>
    public double? Progress { get; init; }
    public string? Folder { get; init; }
    public string? Exe { get; init; }
    public string? Arguments { get; init; }
    public string? WorkingFolder { get; init; }
    /// <summary>The store's own address that starts the game.</summary>
    public string? Link { get; init; }
    public int Minutes { get; init; }
    public DateTime? LastPlayed { get; init; }
    public long Size { get; init; }
    public string? Cover { get; init; }
    public string? Poster { get; init; }
    public string? Wide { get; init; }
    public bool Owned { get; init; } = true;
    /// <summary>Somebody of the Steam family owns it and lends it.</summary>
    public bool Shared { get; init; }
}

/// <summary>Reads one text from the Windows registry; tests bring their own.</summary>
public interface IRegistry
{
    string? Text(string root, string key, string name);
    IReadOnlyList<string> Keys(string root, string key);
}

public sealed class WindowsRegistry : IRegistry
{
    private static RegistryKey? Open(string root, string key) => !OperatingSystem.IsWindows() ? null
        : (root == "HKCU" ? Registry.CurrentUser : Registry.LocalMachine).OpenSubKey(key);
    public string? Text(string root, string key, string name)
    {
        if (!OperatingSystem.IsWindows()) return null;
        try { using var k = Open(root, key); return k?.GetValue(name)?.ToString(); }
        catch (Exception e) when (e is System.Security.SecurityException or IOException or UnauthorizedAccessException) { return null; }
    }
    public IReadOnlyList<string> Keys(string root, string key)
    {
        if (!OperatingSystem.IsWindows()) return [];
        try { using var k = Open(root, key); return k?.GetSubKeyNames() ?? []; }
        catch (Exception e) when (e is System.Security.SecurityException or IOException or UnauthorizedAccessException) { return []; }
    }
}

/// <summary>What the stores' own programs left on this PC. Medium only reads it.</summary>
public sealed partial class StoreScan(IRegistry registry, string? steam = null, string? epic = null, string? itch = null, string? riot = null)
{
    public string? SteamFolder { get; } = Existing(steam ?? Environment.GetEnvironmentVariable("MEDIUM_STEAM")
        ?? registry.Text("HKCU", @"Software\Valve\Steam", "SteamPath") ?? registry.Text("HKLM", @"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"));
    public string? EpicFolder { get; } = Existing(epic ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Epic", "EpicGamesLauncher", "Data", "Manifests"));
    public string? ItchFolder { get; } = Existing(itch ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "itch"));
    private string RiotFolder { get; } = riot ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Riot Games");
    private static string? Existing(string? path) => !string.IsNullOrEmpty(path) && Directory.Exists(path) ? Path.GetFullPath(path) : null;

    private static string? Read(string path)
    {
        // Steam may be writing the file right now.
        try { using var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete); return new StreamReader(f).ReadToEnd(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }
    private static IEnumerable<string> Files(string folder, string pattern)
    {
        try { return Directory.Exists(folder) ? Directory.GetFiles(folder, pattern) : []; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; }
    }
    private static DateTime? Time(long unix) => unix > 0 && unix < 253402300799 ? DateTimeOffset.FromUnixTimeSeconds(unix).LocalDateTime : null;

    public List<Game> All()
    {
        var all = new List<Game>();
        foreach (var part in new Func<List<Game>>[] { Steam, Epic, Gog, Itch, Minecraft, Hoyo, Riot, BattleNet, Ubisoft, Ea, Rockstar, Xbox, Amazon, Alone })
        {
            // One damaged store must not take the others along.
            try { all.AddRange(part()); }
            catch (Exception e) { Log.Write("scan", $"{part.Method.Name}: {e.GetType().Name} {e.Message}"); }
        }
        return Once(all);
    }

    // MARK: Steam

    /// <summary>Tools Steam lists like games.</summary>
    private static readonly HashSet<int> tools = [228980, 1070560, 1391110, 1628350, 1493710, 2180100, 250820];

    public List<Game> Steam()
    {
        if (SteamFolder is null) return [];
        var played = SteamPlayed();
        var folders = new List<string> { SteamFolder };
        if (Read(Path.Combine(SteamFolder, "steamapps", "libraryfolders.vdf")) is { } text && Vdf.Parse(text)["libraryfolders"] is { } list)
            foreach (var f in list.Items.Values)
                if ((f["path"]?.Value ?? f.Value) is { Length: > 0 } p && Directory.Exists(p)) folders.Add(Path.GetFullPath(p));
        var found = new Dictionary<int, Game>();
        foreach (var folder in folders.Distinct(StringComparer.OrdinalIgnoreCase))
            foreach (var file in Files(Path.Combine(folder, "steamapps"), "appmanifest_*.acf"))
            {
                if (Read(file) is not { } manifest || Vdf.Parse(manifest)["AppState"] is not { } app) continue;
                var id = (int)app.Number("appid");
                if (id <= 0 || tools.Contains(id) || app["name"]?.Value is not { Length: > 0 } name) continue;
                // A soundtrack has an entry like a game, but its files lie elsewhere.
                if (app["installdir"]?.Value is { Length: > 0 } dir && Directory.Exists(Path.Combine(folder, "steamapps", "music", dir)) && !Directory.Exists(Path.Combine(folder, "steamapps", "common", dir))) continue;
                var ready = (app.Number("StateFlags") & 4) != 0;
                long done = app.Number("BytesDownloaded"), total = app.Number("BytesToDownload");
                var p = played.GetValueOrDefault(id);
                if (found.TryGetValue(id, out var other) && other.Installed) continue;
                found[id] = new Game
                {
                    Id = $"steam:{id}", Name = name, Store = Store.Steam, SteamId = id, Installed = ready,
                    Progress = !ready || total > 0 && done < total ? total > 0 ? Math.Clamp(done / (double)total, 0, 1) : 0 : null,
                    Folder = app["installdir"]?.Value is { Length: > 0 } d ? Path.Combine(folder, "steamapps", "common", d) : null,
                    Link = $"steam://rungameid/{id}", Size = app.Number("SizeOnDisk"),
                    Minutes = p.Minutes, LastPlayed = p.Last ?? Time(app.Number("LastPlayed"))
                };
            }
        return [.. found.Values];
    }

    /// <summary>The account last signed in to Steam on this PC.</summary>
    public string? SteamUser()
    {
        if (SteamFolder is null || Read(Path.Combine(SteamFolder, "config", "loginusers.vdf")) is not { } text || Vdf.Parse(text)["users"] is not { } users) return null;
        return users.Items.OrderByDescending(u => u.Value.Number("MostRecent")).ThenByDescending(u => u.Value.Number("Timestamp")).Select(u => u.Key).FirstOrDefault(k => ulong.TryParse(k, out _));
    }

    public Dictionary<int, (int Minutes, DateTime? Last)> SteamPlayed()
    {
        var result = new Dictionary<int, (int, DateTime?)>();
        if (SteamFolder is null || SteamUser() is not { } user) return result;
        var account = ulong.Parse(user) & 0xFFFFFFFF;
        if (Read(Path.Combine(SteamFolder, "userdata", account.ToString(), "config", "localconfig.vdf")) is not { } text) return result;
        var root = Vdf.Parse(text);
        foreach (var (key, app) in root.At("UserLocalConfigStore", "Software", "Valve", "Steam", "apps")?.Items ?? [])
            if (int.TryParse(key, out var id)) result[id] = ((int)app.Number("Playtime"), Time(app.Number("LastPlayed")));
        return result;
    }

    // MARK: Epic Games

    public List<Game> Epic()
    {
        var games = new List<Game>();
        if (EpicFolder is null) return games;
        foreach (var file in Files(EpicFolder, "*.item"))
        {
            if (Read(file) is not { } text) continue;
            JsonNode? n;
            try { n = JsonNode.Parse(text); } catch (System.Text.Json.JsonException) { continue; }
            string? S(string k) => n.At(k).Str();
            if (S("AppName") is not { Length: > 0 } app || S("DisplayName") is not { Length: > 0 } name) continue;
            // Add-ons and the engine have entries of their own.
            if (n.At("AppCategories") is JsonArray kinds && !kinds.List().Any(k => k.Str() == "games")) continue;
            if (S("MainGameAppName") is { Length: > 0 } main && main != app) continue;
            var address = S("CatalogNamespace") is { Length: > 0 } space && S("CatalogItemId") is { Length: > 0 } item ? $"{space}:{item}:{app}" : app;
            var folder = S("InstallLocation");
            var exe = folder is not null && S("LaunchExecutable") is { Length: > 0 } e ? Inside(folder, e) : null;
            games.Add(new Game
            {
                Id = "epic:" + app, Name = name, Store = Store.Epic, Installed = !n.At("bIsIncompleteInstall").Yes(), Progress = n.At("bIsIncompleteInstall").Yes() ? 0 : null,
                Folder = folder, Exe = exe, Size = n.At("InstallSize").Int() ?? 0,
                Link = $"com.epicgames.launcher://apps/{Uri.EscapeDataString(address)}?action=launch&silent=true"
            });
        }
        return games;
    }

    // MARK: GOG

    public List<Game> Gog()
    {
        const string root = @"SOFTWARE\WOW6432Node\GOG.com\Games";
        var games = new List<Game>();
        foreach (var id in registry.Keys("HKLM", root))
        {
            string? S(string name) => registry.Text("HKLM", $@"{root}\{id}", name);
            if (S("dependsOn") is { Length: > 0 }) continue;   // an add-on
            if (S("gameName") is not { Length: > 0 } title || S("path") is not { Length: > 0 } folder || S("exe") is not { Length: > 0 } exe) continue;
            games.Add(new Game
            {
                Id = "gog:" + id, Name = title, Store = Store.Gog, Installed = File.Exists(exe), Folder = folder, Exe = exe,
                Arguments = S("launchParam"), WorkingFolder = S("workingDir")
            });
        }
        return games;
    }

    // MARK: itch.io

    public List<Game> Itch()
    {
        var games = new List<Game>();
        if (ItchFolder is null || !Directory.Exists(Path.Combine(ItchFolder, "apps"))) return games;
        foreach (var folder in Directory.GetDirectories(Path.Combine(ItchFolder, "apps")))
        {
            var receipt = Path.Combine(folder, ".itch", "receipt.json.gz");
            if (!File.Exists(receipt)) continue;
            JsonNode? n;
            try { using var z = new GZipStream(File.OpenRead(receipt), CompressionMode.Decompress); n = JsonNode.Parse(z); }
            catch (Exception e) when (e is IOException or InvalidDataException or System.Text.Json.JsonException or UnauthorizedAccessException) { continue; }
            var g = n.At("game");
            if (g.At("title").Str() is not { Length: > 0 } name || g.At("id").Int() is not { } id) continue;
            if (g.At("classification").Str() is { } kind && kind != "game") continue;
            var exe = Program(folder, n.At("files").List().Select(f => f.Str() ?? ""), name);
            games.Add(new Game
            {
                Id = $"itch:{id}", Name = name, Store = Store.Itch, Installed = exe is not null, Folder = folder, Exe = exe
            });
        }
        return games;
    }

    // MARK: Minecraft

    /// <summary>Where Windows notes the Store programs of this user.</summary>
    private const string Packages = @"Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages";
    /// <summary>The start of the Store packages' names. From memory of how Microsoft ships them, not from an official list.</summary>
    private static readonly (string Package, string Id, string Name)[] mine = [("Microsoft.4297127D64EC6_", "java", "Minecraft Launcher"), ("Microsoft.MinecraftUWP_", "bedrock", "Minecraft for Windows")];

    /// <summary>The launcher and the Bedrock edition from the Microsoft Store, or the older launcher that is an ordinary program.</summary>
    public List<Game> Minecraft()
    {
        var games = new List<Game>();
        var all = registry.Keys("HKCU", Packages);
        foreach (var (package, id, name) in mine)
        {
            if (all.Where(k => k.StartsWith(package, StringComparison.OrdinalIgnoreCase) && !k.Contains("_split", StringComparison.OrdinalIgnoreCase)).OrderDescending().FirstOrDefault() is not { } full
                || registry.Text("HKCU", $@"{Packages}\{full}", "PackageRootFolder") is not { Length: > 3 } folder) continue;
            // Name_version_processor__publisher: Windows starts it by name, publisher and the program's own word in its manifest.
            var parts = full.Split('_');
            if (parts.Length < 5 || AppOf(Read(Path.Combine(folder, "AppxManifest.xml"))) is not { } app) continue;
            games.Add(new Game { Id = "minecraft:" + id, Name = name, Store = Store.Minecraft, Installed = true, Folder = folder, Link = $@"shell:AppsFolder\{parts[0]}_{parts[^1]}!{app}" });
        }
        if (games.All(g => g.Id != "minecraft:java"))
            foreach (var root in new[] { Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.ProgramFiles })
                if (Path.Combine(Environment.GetFolderPath(root), "Minecraft Launcher") is var folder && Path.Combine(folder, "MinecraftLauncher.exe") is var exe && Path.IsPathRooted(exe) && File.Exists(exe))
                { games.Add(new Game { Id = "minecraft:java", Name = "Minecraft Launcher", Store = Store.Minecraft, Installed = true, Folder = folder, Exe = exe }); break; }
        return games;
    }
    /// <summary>The first program a Store package names.</summary>
    internal static string? AppOf(string? manifest)
    {
        if (manifest is null) return null;
        try { return System.Xml.Linq.XDocument.Parse(manifest).Descendants().FirstOrDefault(e => e.Name.LocalName == "Application")?.Attribute("Id")?.Value is { Length: > 0 } id && id.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '_' or '-') ? id : null; }
        catch (System.Xml.XmlException) { return null; }
    }

    // MARK: HoYoPlay

    private static readonly (string Kind, string Name, string[] Exes)[] hoyo =
        [("hk4e", "Genshin Impact", ["GenshinImpact.exe", "YuanShen.exe"]), ("hkrpg", "Honkai: Star Rail", ["StarRail.exe"]), ("nap", "Zenless Zone Zero", ["ZenlessZoneZero.exe"]), ("bh3", "Honkai Impact 3rd", ["BH3.exe"])];

    /// <summary>The number below HYP is the launcher's own and changes with it, so every one is looked at.</summary>
    public List<Game> Hoyo()
    {
        var games = new Dictionary<string, Game>();
        foreach (var maker in new[] { @"Software\Cognosphere\HYP", @"Software\miHoYo\HYP" })
            foreach (var number in registry.Keys("HKCU", maker))
                foreach (var key in registry.Keys("HKCU", $@"{maker}\{number}"))
                {
                    if (hoyo.FirstOrDefault(h => key.StartsWith(h.Kind + "_", StringComparison.OrdinalIgnoreCase)) is not { Name: { } name, Exes: var exes }) continue;
                    if (registry.Text("HKCU", $@"{maker}\{number}\{key}", "GameInstallPath") is not { Length: > 3 } folder) continue;
                    if (exes.Select(e => Inside(folder, e)).OfType<string>().FirstOrDefault(File.Exists) is not { } exe) continue;   // removed, or not loaded yet
                    games.TryAdd(key.ToLowerInvariant(), new Game { Id = "hoyo:" + key.ToLowerInvariant(), Name = name, Store = Store.Hoyo, Installed = true, Folder = folder, Exe = exe });
                }
        return [.. games.Values];
    }
    /// <summary>HoYoPlay itself, open at this game: updates and repairs are its business.</summary>
    public static string? HoyoPlay => OperatingSystem.IsWindows() && Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "HoYoPlay", "launcher.exe") is var exe && File.Exists(exe) ? exe : null;

    /// <summary>The program that most likely is the game, out of everything that was unpacked.</summary>
    public static string? Program(string folder, IEnumerable<string> files, string name)
    {
        string[] others = ["unins", "setup", "install", "crash", "redist", "dxweb", "helper", "report", "update", "cefprocess", "notification_helper"];
        var plain = Text.Plain(name);
        // "Crashlands.exe" is no crash reporter when the game is called that.
        bool Named(string f) => Text.Plain(Path.GetFileNameWithoutExtension(f.Replace('\\', '/'))) is { Length: > 4 } p && plain.StartsWith(p, StringComparison.Ordinal);
        return files.Where(f => f.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && (Named(f) || !others.Any(o => Path.GetFileName(f.Replace('\\', '/')).Contains(o, StringComparison.OrdinalIgnoreCase))))
            .Select(f => Inside(folder, f)).OfType<string>().Where(File.Exists)
            .OrderByDescending(f => Text.Plain(Path.GetFileNameWithoutExtension(f)) is var p && p.Length > 2 && (plain.Contains(p) || p.Contains(plain)))
            .ThenBy(f => f.Count(c => c is '/' or '\\')).ThenByDescending(f => new FileInfo(f).Length).FirstOrDefault();
    }

    /// <summary>null when the file would lie outside the folder.</summary>
    public static string? Inside(string folder, string file)
    {
        try
        {
            var root = Path.GetFullPath(folder).TrimEnd('/', '\\') + Path.DirectorySeparatorChar;
            var full = Path.GetFullPath(Path.Combine(root, file.Replace('\\', Path.DirectorySeparatorChar).Replace('/', Path.DirectorySeparatorChar)));
            return full.StartsWith(root, StringComparison.OrdinalIgnoreCase) ? full : null;
        }
        catch (Exception e) when (e is ArgumentException or NotSupportedException or PathTooLongException) { return null; }
    }
}
