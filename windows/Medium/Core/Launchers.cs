using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Medium;

/// <summary>
/// Launchers beyond the big shops. Medium reads what they left on the PC and starts a game the way its own launcher would.
/// Formats: public descriptions and the MIT-licensed Playnite extensions and game-scanner, see CREDITS.md. Not tried with every real launcher.
/// </summary>
public sealed partial class StoreScan
{
    /// <summary>A program in Windows' own list of installed programs.</summary>
    internal sealed record Listed(string Key, string Name, string Maker, string Folder, string Remove, string Icon);
    private const string Uninstall = @"Microsoft\Windows\CurrentVersion\Uninstall";
    private List<Listed>? listed;
    internal List<Listed> Programs => listed ??= [.. new[] { ("HKLM", @"SOFTWARE\"), ("HKLM", @"SOFTWARE\WOW6432Node\"), ("HKCU", @"Software\") }.SelectMany(r => registry.Keys(r.Item1, r.Item2 + Uninstall).Select(k =>
    {
        string Of(string name) => registry.Text(r.Item1, $@"{r.Item2}{Uninstall}\{k}", name)?.Trim() ?? "";
        // "C:\Game\Game.exe",0
        var icon = Regex.Replace(Of("DisplayIcon"), @",\s*-?\d+$", "").Trim('"', ' ');
        return new Listed(k, Library.Mended(Of("DisplayName")), Of("Publisher"), Local(Of("InstallLocation").Trim('"')), Of("UninstallString"), Local(icon));
    }).Where(p => p.Name.Length > 0))];

    private static string Local(string path) => path.Replace('/', Path.DirectorySeparatorChar);
    internal static bool Within(string path, string folder) => path.Replace('/', '\\').StartsWith(folder.Replace('/', '\\').TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
    /// <summary>A folder that belongs to one game. Everything that runs inside counts as the game, so never a drive or Windows' own folders.</summary>
    internal static bool OfItsOwn(string? folder)
    {
        if (folder is not { Length: > 3 } || !Path.IsPathRooted(folder) || !Directory.Exists(folder)) return false;
        var full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        return Path.GetDirectoryName(full) is not null && !new[] { Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.Windows, Environment.SpecialFolder.UserProfile, Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolder.ApplicationData, Environment.SpecialFolder.CommonApplicationData }
            .Any(s => Path.TrimEndingDirectorySeparator(Environment.GetFolderPath(s)).Equals(full, StringComparison.OrdinalIgnoreCase));
    }

    // MARK: Riot

    private static readonly Dictionary<string, string> riots = new() { ["league_of_legends"] = "League of Legends", ["valorant"] = "VALORANT", ["bacon"] = "Legends of Runeterra", ["lion"] = "2XKO" };

    /// <summary>League of Legends (with Teamfight Tactics), VALORANT and what else the Riot Client installed. The client signs in and starts them.</summary>
    public List<Game> Riot()
    {
        var games = new List<Game>();
        JsonNode? installs;
        try { installs = Read(Path.Combine(RiotFolder, "RiotClientInstalls.json")) is { } text ? JsonNode.Parse(text) : null; } catch (System.Text.Json.JsonException) { return games; }
        if (new[] { "rc_live", "rc_default", "rc_beta" }.Select(k => installs.At(k).Str()).OfType<string>().Select(Local).FirstOrDefault(File.Exists) is not { } client) return games;
        var notes = Path.Combine(RiotFolder, "Metadata");
        if (!Directory.Exists(notes)) return games;
        foreach (var file in Directory.GetDirectories(notes).SelectMany(d => Files(d, "*.product_settings.yaml")))
        {
            // league_of_legends.live.product_settings.yaml: the game and its branch, both go to the client
            if (Regex.Match(Path.GetFileName(file), @"^([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\.product_settings\.yaml$") is not { Success: true } m || Read(file) is not { } yaml) continue;
            var (product, branch) = (m.Groups[1].Value, m.Groups[2].Value);
            string? Of(string key) => Regex.Match(yaml, $@"^{key}:\s*[""']?(.*?)[""']?\s*$", RegexOptions.Multiline) is { Success: true, Groups: var g } && g[1].Value.Length > 0 ? g[1].Value : null;
            if (Of("product_install_full_path") is not { } at || Local(at) is var folder && !OfItsOwn(folder) || Within(client, folder)) continue;
            var name = riots.GetValueOrDefault(product) ?? (Of("shortcut_name") is { } s ? Path.GetFileNameWithoutExtension(s) : product.Replace('_', ' '));
            games.Add(new Game { Id = $"riot:{product}.{branch}", Name = branch == "live" ? name : $"{name} ({branch.ToUpperInvariant()})", Store = Store.Riot, Installed = true, Folder = folder, Exe = client, Arguments = $"--launch-product={product} --launch-patchline={branch}" });
        }
        return games;
    }

    // MARK: Battle.net

    /// <summary>The name Blizzard's uninstaller uses for a game, and the word that starts it. Battle.net minds capitals.</summary>
    private static readonly (string Uid, string Code)[] blizzard =
        [("wow_classic", "WoWC"), ("wow", "WoW"), ("diablo3", "D3"), ("fenris", "Fen"), ("fen", "Fen"), ("osi", "OSI"), ("anbs", "ANBS"), ("d1", "D1"), ("s1", "S1"), ("s2", "S2"), ("hs_beta", "WTCG"), ("heroes", "Hero"), ("prometheus", "Pro"),
         ("w1r", "W1R"), ("w2r", "W2R"), ("w1", "W1"), ("w2", "W2"), ("w3", "W3"), ("gryphon", "GRY"), ("rtro", "RTRO"), ("viper", "VIPR"), ("odin", "ODIN"), ("lazarus", "LAZR"), ("zeus", "ZEUS"), ("fore", "FORE"), ("auks", "AUKS"), ("pinta", "PNTA"),
         ("wlby", "WLBY"), ("aris", "ARIS"), ("scorpio", "SCOR"), ("arkansas", "ARK"), ("libra", "LBRA"), ("aqua", "AQUA")];
    internal static string? CodeOf(string uid) => blizzard.Where(b => uid.Equals(b.Uid, StringComparison.OrdinalIgnoreCase) || uid.StartsWith(b.Uid + "_", StringComparison.OrdinalIgnoreCase)).OrderByDescending(b => b.Uid.Length).Select(b => b.Code).FirstOrDefault();

    public List<Game> BattleNet()
    {
        var games = new Dictionary<string, Game>();
        string Uid(Listed p) => Regex.Match(p.Remove, @"--?uid=([A-Za-z0-9_.]+)", RegexOptions.IgnoreCase).Groups[1].Value;
        var client = Programs.Where(p => Uid(p).Equals("battle.net", StringComparison.OrdinalIgnoreCase) || p.Name == "Battle.net").Select(p => p.Folder)
            .Append(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), "Battle.net")).Where(f => f.Length > 3).Select(f => Path.Combine(f, "Battle.net.exe")).FirstOrDefault(File.Exists);
        foreach (var p in Programs)
        {
            if (Uid(p) is not { Length: > 0 } uid || uid.StartsWith("battle.net", StringComparison.OrdinalIgnoreCase) || uid == "agent" || !p.Remove.Contains("Blizzard", StringComparison.OrdinalIgnoreCase) && !p.Remove.Contains("Battle.net", StringComparison.OrdinalIgnoreCase) || !OfItsOwn(p.Folder)) continue;
            var own = client is null ? Program(p.Folder, Files(p.Folder, "*.exe").Select(Path.GetFileName).OfType<string>(), p.Name) : null;
            if (client is null && own is null) continue;
            games.TryAdd(uid.ToLowerInvariant(), new Game
            {
                Id = "battlenet:" + uid.ToLowerInvariant(), Name = p.Name, Store = Store.BattleNet, Installed = true, Folder = p.Folder, Exe = client ?? own,
                // A game Medium does not know yet: its page in Battle.net, one press away from the start.
                Arguments = client is null ? null : CodeOf(uid) is { } code ? $"--exec=\"launch {code}\"" : "--game=" + uid
            });
        }
        return [.. games.Values];
    }

    // MARK: Ubisoft Connect

    public List<Game> Ubisoft()
    {
        var games = new Dictionary<string, Game>();
        foreach (var key in new[] { @"SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs", @"SOFTWARE\Ubisoft\Launcher\Installs" })
            foreach (var id in registry.Keys("HKLM", key).Where(k => k.All(char.IsAsciiDigit)))
                if (registry.Text("HKLM", $@"{key}\{id}", "InstallDir") is { } at && Path.TrimEndingDirectorySeparator(Local(at)) is var folder && OfItsOwn(folder))
                    games.TryAdd(id, new Game
                    {
                        Id = "ubisoft:" + id, Name = Programs.FirstOrDefault(p => p.Key.Equals("Uplay Install " + id, StringComparison.OrdinalIgnoreCase))?.Name ?? Path.GetFileName(folder),
                        Store = Store.Ubisoft, Installed = true, Folder = folder, Link = $"uplay://launch/{id}/0"
                    });
        return [.. games.Values];
    }

    // MARK: EA

    /// <summary>Every game of the EA app carries a note of its installer. The game's own program asks the EA app by itself.</summary>
    public List<Game> Ea()
    {
        var games = new Dictionary<string, Game>();
        var noted = new[] { @"SOFTWARE\WOW6432Node\EA Games", @"SOFTWARE\EA Games" }.SelectMany(k => registry.Keys("HKLM", k).Select(g => (Name: registry.Text("HKLM", $@"{k}\{g}", "DisplayName") ?? g, Folder: registry.Text("HKLM", $@"{k}\{g}", "Install Dir") ?? "")));
        foreach (var (name, at) in Programs.Select(p => (p.Name, p.Folder)).Concat(noted))
        {
            var folder = Path.TrimEndingDirectorySeparator(Local(at));
            if (!OfItsOwn(folder) || Read(Path.Combine(folder, "__Installer", "installerdata.xml")) is not { } xml) continue;
            var (id, file) = OfInstaller(xml);
            if (id is null || games.ContainsKey(id)) continue;
            var exe = file is not null && Inside(folder, file) is { } f && File.Exists(f) ? f : Program(folder, Files(folder, "*.exe").Select(Path.GetFileName).OfType<string>(), name);
            games[id] = new Game { Id = "ea:" + id, Name = Library.Mended(name), Store = Store.Ea, Installed = true, Folder = folder, Exe = exe, Link = exe is null ? "origin2://game/launch?offerIds=" + Uri.EscapeDataString(id) : null };
        }
        return [.. games.Values];
    }
    /// <summary>The game's number and its program: [HKEY_LOCAL_MACHINE\…\Install Dir]game.exe</summary>
    internal static (string? Id, string? File) OfInstaller(string xml)
    {
        try
        {
            var all = System.Xml.Linq.XDocument.Parse(xml).Descendants().ToList();
            var starts = all.Where(e => e.Name.LocalName == "launcher").Where(e => e.Elements().FirstOrDefault(x => x.Name.LocalName == "trial")?.Value.Trim() != "1").Select(e => e.Elements().FirstOrDefault(x => x.Name.LocalName == "filePath")?.Value.Trim()).OfType<string>().FirstOrDefault(f => f.Length > 0);
            return (all.FirstOrDefault(e => e.Name.LocalName.Equals("contentID", StringComparison.OrdinalIgnoreCase))?.Value.Trim() is { Length: > 0 } id ? id : null, starts?[(starts.LastIndexOf(']') + 1)..].TrimStart('\\', '/'));
        }
        catch (System.Xml.XmlException) { return (null, null); }
    }

    // MARK: Rockstar

    public List<Game> Rockstar()
    {
        var games = new Dictionary<string, Game>();
        var client = Programs.Where(p => p.Name == "Rockstar Games Launcher").Select(p => p.Folder).Append(registry.Text("HKLM", @"SOFTWARE\WOW6432Node\Rockstar Games\Launcher", "InstallFolder") ?? "")
            .Where(f => f.Length > 3).Select(f => Path.Combine(f, "Launcher.exe")).FirstOrDefault(File.Exists);
        if (client is null) return [];
        foreach (var p in Programs)
            if (Regex.Match(p.Remove, @"(?:Launcher|uninstall)\.exe.+uninstall=([A-Za-z0-9_]+)", RegexOptions.IgnoreCase) is { Success: true } m && m.Groups[1].Value is var id && OfItsOwn(p.Folder) && !Within(client, p.Folder))
                games.TryAdd(id, new Game { Id = "rockstar:" + id, Name = p.Name, Store = Store.Rockstar, Installed = true, Folder = p.Folder, Exe = client, Arguments = $"-launchTitleInFolder \"{Path.TrimEndingDirectorySeparator(p.Folder)}\"" });
        return [.. games.Values];
    }

    // MARK: Amazon

    public List<Game> Amazon()
    {
        var games = new Dictionary<string, Game>();
        foreach (var p in Programs)
            if (p.Remove.Contains("Amazon Game Remover.exe", StringComparison.OrdinalIgnoreCase) && Regex.Match(p.Remove, @"-p\s+([A-Za-z0-9.\-]+)") is { Success: true } m && OfItsOwn(p.Folder))
                games.TryAdd(m.Groups[1].Value, new Game { Id = "amazon:" + m.Groups[1].Value, Name = p.Name, Store = Store.Amazon, Installed = true, Folder = p.Folder, Link = "amazon-games://play/" + m.Groups[1].Value });
        return [.. games.Values];
    }

    // MARK: Xbox and the Microsoft Store

    /// <summary>Games among the Store's programs carry a MicrosoftGame.config. Windows starts them by name, their files themselves are locked.</summary>
    public List<Game> Xbox()
    {
        var games = new List<Game>();
        var all = registry.Keys("HKCU", Packages).Where(k => !k.Contains("_split", StringComparison.OrdinalIgnoreCase) && k.Split('_').Length >= 5
            && !mine.Any(m => k.StartsWith(m.Package, StringComparison.OrdinalIgnoreCase)) && !k.StartsWith("Microsoft.Xbox", StringComparison.OrdinalIgnoreCase) && !k.StartsWith("Microsoft.Gaming", StringComparison.OrdinalIgnoreCase));
        foreach (var same in all.GroupBy(k => (k.Split('_')[0], k.Split('_')[^1])))
        {
            var full = same.OrderDescending().First();
            if (registry.Text("HKCU", $@"{Packages}\{full}", "PackageRootFolder") is not { Length: > 3 } folder || Read(Path.Combine(folder, "MicrosoftGame.config")) is not { } config || AppLink(full, folder) is not { } link) continue;
            var (name, _, _) = OfConfig(config);
            name ??= registry.Text("HKCU", $@"{Packages}\{full}", "DisplayName") is { Length: > 0 } n && !n.StartsWith('@') && !n.StartsWith("ms-resource", StringComparison.OrdinalIgnoreCase) ? n : Regex.Replace(same.Key.Item1.Split('.')[^1], "(?<=[a-z])(?=[A-Z0-9])", " ");
            games.Add(new Game { Id = $"xbox:{same.Key.Item1}_{same.Key.Item2}".ToLowerInvariant(), Name = Library.Mended(name), Store = Store.Xbox, Installed = true, Folder = Real(folder), Link = link });
        }
        return games;
    }
    /// <summary>What the player reads, the package's name and the game's program.</summary>
    internal static (string? Title, string? Package, string? Exe) OfConfig(string config)
    {
        try
        {
            var all = System.Xml.Linq.XDocument.Parse(config).Descendants().ToList();
            string? Of(string element, string name) => all.FirstOrDefault(e => e.Name.LocalName == element)?.Attribute(name)?.Value is { Length: > 0 } v ? v : null;
            return (Of("ShellVisuals", "DefaultDisplayName") is { } t && !t.StartsWith("ms-resource", StringComparison.OrdinalIgnoreCase) ? t : null, Of("Identity", "Name"), Of("Executable", "Name"));
        }
        catch (System.Xml.XmlException) { return (null, null, null); }
    }
    internal static string? GameProgram(string folder) => Read(Path.Combine(folder, "MicrosoftGame.config")) is { } c && OfConfig(c).Exe is { } e ? Path.GetFileName(Local(e)) : null;
    private static string Real(string folder) { try { return new DirectoryInfo(folder).ResolveLinkTarget(true)?.FullName ?? folder; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return folder; } }
    /// <summary>Name_version_processor__publisher: Windows starts it by name, publisher and the program's own word in its manifest.</summary>
    private static string? AppLink(string package, string folder) => package.Split('_') is { Length: >= 5 } parts && AppOf(Read(Path.Combine(folder, "AppxManifest.xml"))) is { } app ? $@"shell:AppsFolder\{parts[0]}_{parts[^1]}!{app}" : null;

    /// <summary>A program out of a Store package, picked by hand: Windows refuses to start the file itself ("access denied"). This is the address it does start.</summary>
    public string? AppOfFile(string exe)
    {
        var at = Path.GetDirectoryName(exe);
        for (var i = 0; i < 6 && at is { Length: > 3 }; i++, at = Path.GetDirectoryName(at))
        {
            if (Path.GetFileName(Path.GetDirectoryName(at)) is { } above && above.Equals("WindowsApps", StringComparison.OrdinalIgnoreCase)) return AppLink(Path.GetFileName(at), at);
            if (Read(Path.Combine(at, "MicrosoftGame.config")) is { } config && OfConfig(config).Package is { } name)
                return registry.Keys("HKCU", Packages).Where(k => k.StartsWith(name + "_", StringComparison.OrdinalIgnoreCase) && !k.Contains("_split", StringComparison.OrdinalIgnoreCase)).OrderDescending().Select(k => AppLink(k, at)).FirstOrDefault();
        }
        return null;
    }

    // MARK: Games with a launcher of their own

    /// <summary>By the start of their name in Windows' list. The launcher signs in, updates and starts the game.</summary>
    private static readonly (string Name, Store Store)[] alone =
        [("Roblox Player", Store.Roblox), ("World of Tanks", Store.Wargaming), ("World of Warships", Store.Wargaming), ("World of Warplanes", Store.Wargaming),
         .. new[] { "Warframe", "osu!", "Path of Exile", "Escape from Tarkov", "War Thunder", "Enlisted", "Crossout", "Guild Wars 2", "FINAL FANTASY XIV", "RSI Launcher", "Jagex Launcher", "Wuthering Waves", "Black Desert", "EVE Online", "EVE Launcher", "The Elder Scrolls Online", "Tower of Fantasy", "Star Stable", "NIKKE", "Arknights: Endfield", "Lineage" }.Select(n => (n, Store.Solo))];

    public List<Game> Alone()
    {
        var games = new Dictionary<string, Game>();
        foreach (var p in Programs)
        {
            if (alone.FirstOrDefault(a => p.Name.StartsWith(a.Name, StringComparison.OrdinalIgnoreCase) && (p.Name.Length == a.Name.Length || !char.IsLetterOrDigit(p.Name[a.Name.Length]))) is not { Name: { } known, Store: var store }) continue;
            var folder = p.Folder.Length > 3 ? p.Folder : Path.GetDirectoryName(p.Icon) ?? "";
            if (!OfItsOwn(folder)) continue;
            // The picture in Windows' list is nearly always the program's own; an uninstaller's is not.
            var exe = p.Icon.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && Within(p.Icon, folder) && File.Exists(p.Icon) && !Path.GetFileName(p.Icon).Contains("unins", StringComparison.OrdinalIgnoreCase) ? p.Icon
                : Program(folder, Files(folder, "*.exe").Select(Path.GetFileName).OfType<string>(), p.Name);
            if (exe is null) continue;
            var title = known switch { "Roblox Player" => "Roblox", "RSI Launcher" => "Star Citizen", "Jagex Launcher" => "RuneScape", "EVE Launcher" => "EVE Online", _ => p.Name };
            var id = (store == Store.Roblox ? "roblox:player" : $"{store}:{p.Key}").ToLowerInvariant();   // Roblox's folder and number change with every update
            games.TryAdd(id, new Game { Id = id, Name = title, Store = store, Installed = true, Folder = folder, Exe = exe });
        }
        return [.. games.Values];
    }

    /// <summary>A game bought on Steam or Epic may leave notes of its maker's launcher too: it is listed once, by the shop it came from.</summary>
    internal static List<Game> Once(List<Game> all)
    {
        static string Plain(string f) => Path.TrimEndingDirectorySeparator(f.Replace('/', '\\')).TrimEnd('\\').ToLowerInvariant();
        var taken = new HashSet<string>(); var kept = new List<Game>();
        foreach (var g in all)
        {
            var at = g.Folder is { Length: > 3 } f ? Plain(f) : null;
            if (g.Store >= Store.Riot && at is not null && (at.Contains(@"\steamapps\") || taken.Contains(at))) continue;
            if (at is not null) taken.Add(at);
            kept.Add(g);
        }
        return kept;
    }
}
