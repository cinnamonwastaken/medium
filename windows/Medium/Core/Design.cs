using System.Collections.Concurrent;
using static Medium.Text;

namespace Medium;

public enum CaseFinish { Natural, Matte, Gloss, Foil }
public enum CaseSticker { None, Star, Heart, Bolt, Leaf, Pad }
public enum ShelfFloor { Off, Soft, Strong }
public enum ShelfSpacing { Tight, Normal, Wide }
public enum ShelfLean { Flat, Normal, Steep }
public enum ShelfSpin { Still, Slow, Normal, Fast }
public enum BackdropLight { Dark, Normal, Bright }

/// <summary>What a case looks like. Its code is the one of the Mac edition (CaseDesign.swift): a design can be sent from one to the other.</summary>
public sealed record CaseDesign(CaseStyle Style = CaseStyle.Plain, uint? Color = null, CaseFinish Finish = CaseFinish.Natural, bool Spine = false, CaseSticker Sticker = CaseSticker.None, bool Worn = false, DiscStyle Disc = DiscStyle.Printed)
{
    public static readonly uint[] Colors = [0x17181C, 0xF2F2F0, 0x8B8F98, 0xC9343A, 0xE8772E, 0xE9BD3C, 0x3FA35B, 0x1FA3A3, 0x2F6BDE, 0x5B45D6, 0x9A45C9, 0xDB5A9B];

    public string Code => $"M1-{Name(Style)}-{(Color is { } c ? c.ToString("X6") : "game")}-{Name(Finish)}-{(Spine ? "spine" : "nospine")}-{Name(Sticker)}-{(Worn ? "worn" : "new")}-{Name(Disc)}";
    private static string Name<T>(T v) where T : struct, Enum => v.ToString().ToLowerInvariant();
    private static T? One<T>(string s) where T : struct, Enum { foreach (var v in Enum.GetValues<T>()) if (Name(v) == s) return v; return null; }

    public static CaseDesign? Read(string? code)
    {
        var w = (code ?? "").Trim().ToLowerInvariant().Split('-');
        if (w.Length != 8 || w[0] != "m1" || w[4] is not ("spine" or "nospine") || w[6] is not ("worn" or "new")) return null;
        uint? color = null;
        if (w[2] != "game") { if (w[2].Length != 6 || !w[2].All(char.IsAsciiHexDigit)) return null; color = Convert.ToUInt32(w[2], 16); }
        if (One<CaseStyle>(w[1]) is not { } style || One<CaseFinish>(w[3]) is not { } finish || One<CaseSticker>(w[5]) is not { } sticker || One<DiscStyle>(w[7]) is not { } disc) return null;
        return new(style, color, finish, w[4] == "spine", sticker, w[6] == "worn", disc);
    }

    /// <summary>Another one each time, but never an ugly pile of everything.</summary>
    public CaseDesign Surprise()
    {
        static T Any<T>(IReadOnlyList<T> of) => of[Random.Shared.Next(of.Count)];
        bool One(int of) => Random.Shared.Next(of) == 0;
        while (true)
        {
            var d = new CaseDesign(Any(Enum.GetValues<CaseStyle>()), One(2) ? null : Any(Colors), Any(Enum.GetValues<CaseFinish>()), One(3), One(3) ? Any(Enum.GetValues<CaseSticker>()) : CaseSticker.None, One(4), Any(Enum.GetValues<DiscStyle>()));
            if (d != this) return d;
        }
    }

    private static readonly ConcurrentDictionary<string, CaseDesign?> read = new();
    /// <summary>The design of all games without one of their own.</summary>
    public static CaseDesign Common => read.GetOrAdd(Settings.Now.Design, Read) ?? new(Settings.Now.Case, Disc: Settings.Now.Disc);   // chosen before there were designs
    public static CaseDesign Of(Game g) => Settings.Now.Designs.TryGetValue(g.Id, out var c) && read.GetOrAdd(c, Read) is { } own ? own : Common;
    public static bool HasOwn(Game g) => Settings.Now.Designs.ContainsKey(g.Id);
    /// <summary>null: like all others again.</summary>
    public static void Set(Game? g, CaseDesign? d)
    {
        var s = Settings.Now;
        if (g is null) s.Design = (d ?? new()).Code;
        else
        {
            // A new table instead of a changed one: pictures are drawn on other threads and look in here meanwhile.
            var all = new Dictionary<string, string>(s.Designs);
            if (d is null || d == Common) all.Remove(g.Id); else all[g.Id] = d.Code;
            s.Designs = all;
        }
        Settings.Save();
    }
    public bool HasDisc => Style != CaseStyle.Cartridge;
    /// <summary>Whether a disc looks out of this game's case.</summary>
    public static bool ShowsDisc(Game g) => Settings.Now.ShelfDisc && Of(g).HasDisc;

    public static string Title(CaseStyle s) => s switch { CaseStyle.Plain => L("Schlicht", "Plain"), CaseStyle.Console => L("Konsolenhülle", "Console case"), CaseStyle.Jewel => L("CD-Hülle", "CD case"), CaseStyle.Box => L("Pappschachtel", "Cardboard box"), CaseStyle.Metal => L("Metallhülle", "Metal case"), CaseStyle.Acrylic => L("Acryl", "Acrylic"), _ => L("Steckmodul", "Cartridge") };
    public static string Title(DiscStyle s) => s switch { DiscStyle.Printed => L("Bedruckt", "Printed"), DiscStyle.Vinyl => "Vinyl", DiscStyle.Clear => L("Klar", "Clear"), DiscStyle.Holo => L("Hologramm", "Hologram"), DiscStyle.Colored => L("Einfarbig", "One color"), _ => "Gold" };
    public static string Title(CaseFinish s) => s switch { CaseFinish.Natural => L("Natürlich", "Natural"), CaseFinish.Matte => L("Matt", "Matte"), CaseFinish.Gloss => L("Glänzend", "Glossy"), _ => L("Hologramm", "Hologram") };
    public static string Title(CaseSticker s) => s switch { CaseSticker.None => L("Keiner", "None"), CaseSticker.Star => L("Stern", "Star"), CaseSticker.Heart => L("Herz", "Heart"), CaseSticker.Bolt => L("Blitz", "Bolt"), CaseSticker.Leaf => L("Blatt", "Leaf"), _ => "Controller" };
    public static (string Icon, uint Color)? Look(CaseSticker s) => s switch { CaseSticker.Star => ("star.fill", 0xF5B82E), CaseSticker.Heart => ("heart.fill", 0xE8476A), CaseSticker.Bolt => ("sticker.bolt", 0x3E7BFA), CaseSticker.Leaf => ("sticker.leaf", 0x3FAE5A), CaseSticker.Pad => ("sticker.pad", 0x7A4FE0), _ => null };
}

/// <summary>How the cases stand: asked for by every frame.</summary>
public sealed record ShelfLook(ShelfFloor Floor = ShelfFloor.Soft, ShelfSpacing Spacing = ShelfSpacing.Normal, ShelfLean Lean = ShelfLean.Normal, ShelfSpin Spin = ShelfSpin.Normal, bool Disc = true)
{
    private static Settings S => Settings.Now;
    public static ShelfLook Now
    {
        get => new(S.ShelfFloor, S.ShelfSpacing, S.ShelfLean, S.ShelfSpin, S.ShelfDisc);
        set => (S.ShelfFloor, S.ShelfSpacing, S.ShelfLean, S.ShelfSpin, S.ShelfDisc) = (value.Floor, value.Spacing, value.Lean, value.Spin, value.Disc);
    }
    public static float Strength => S.ShelfFloor switch { ShelfFloor.Off => 0, ShelfFloor.Soft => 0.62f, _ => 1 };
    public static double Pitch => S.ShelfSpacing switch { ShelfSpacing.Tight => 0.3, ShelfSpacing.Wide => 0.6, _ => 0.42 };
    public static double Degrees => S.ShelfLean switch { ShelfLean.Flat => 30, ShelfLean.Steep => 66, _ => 52 };
    /// <summary>Against the usual 40 degrees a second.</summary>
    public static double Pace => S.ShelfSpin switch { ShelfSpin.Still => 0, ShelfSpin.Slow => 0.45, ShelfSpin.Fast => 2.6, _ => 1 };

    public string Code => $"{Floor}-{Spacing}-{Lean}-{Spin}-{(Disc ? "disc" : "nodisc")}".ToLowerInvariant();
    public static ShelfLook? Read(string code)
    {
        var w = code.Split('-');
        static bool Is<T>(string s, out T v) where T : struct, Enum { foreach (var x in Enum.GetValues<T>()) if (x.ToString().ToLowerInvariant() == s) { v = x; return true; } v = default; return false; }
        return w.Length == 5 && Is<ShelfFloor>(w[0], out var f) && Is<ShelfSpacing>(w[1], out var s) && Is<ShelfLean>(w[2], out var l) && Is<ShelfSpin>(w[3], out var p) && w[4] is "disc" or "nodisc" && w.Length == 5
            ? new(f, s, l, p, w[4] == "disc") : null;
    }
}

public sealed record LookTheme(string Title, CaseDesign Design, ShelfLook Shelf, bool Own = false)
{
    /// <summary>What sticks on every case with it (Sticker.Text); null: only what the design brings along.</summary>
    public string? Stickers { get; init; }
    /// <summary>One saved by hand, as it is kept: design, shelf, name.</summary>
    public string Line => $"{Design.Code}|{Shelf.Code}|{Title}";
    public static LookTheme? Read(string line)
    {
        var w = line.Split('|', 3);
        return w.Length == 3 && CaseDesign.Read(w[0]) is { } d && ShelfLook.Read(w[1]) is { } s ? new(w[2], d, s, true) : null;
    }
    public static List<LookTheme> All =>
    [
        new("Medium", new(), new()),
        new(L("Konsole", "Console"), new(CaseStyle.Console, 0x2F6BDE, CaseFinish.Gloss), new()),
        new("Retro", new(CaseStyle.Cartridge, 0x8B8F98, Worn: true), new(Spacing: ShelfSpacing.Tight)),
        new(L("Plattenladen", "Record Shop"), new(CaseStyle.Box, Spine: true, Worn: true, Disc: DiscStyle.Vinyl), new(Spacing: ShelfSpacing.Tight, Lean: ShelfLean.Steep, Spin: ShelfSpin.Slow)),
        new(L("Sammler", "Collector"), new(CaseStyle.Metal, 0x17181C, CaseFinish.Gloss, Disc: DiscStyle.Gold), new(ShelfFloor.Strong, ShelfSpacing.Wide)),
        new(L("Hologramm", "Hologram"), new(CaseStyle.Acrylic, Finish: CaseFinish.Foil, Disc: DiscStyle.Holo), new(ShelfFloor.Strong)),
        .. Settings.Now.Themes.Select(Read).OfType<LookTheme>().Select(t => t with { Stickers = Settings.Now.LookStickers.GetValueOrDefault(t.Title) })
    ];
    public bool On => Design == CaseDesign.Common && Shelf == ShelfLook.Now && Stickers == Settings.Now.CommonStickers;
    public void Use() { ShelfLook.Now = Shelf; Settings.Now.CommonStickers = Stickers; Settings.Now.LookBase = Own ? Title : ""; CaseDesign.Set(null, Design); }
    /// <summary>The saved theme used last: what is changed afterwards can go back into it.</summary>
    public static LookTheme? Base => Settings.Now.LookBase == "" ? null : All.FirstOrDefault(t => t.Own && t.Title == Settings.Now.LookBase);
    /// <summary>The name, or the same one with a number when somebody already has it.</summary>
    public static string Free(string name, Func<string, bool> taken) { var s = name; for (var n = 2; taken(s); n++) s = $"{name} {n}"; return s; }
    /// <summary>Saves what stands on the shelf now. The same name replaces the older one.</summary>
    public static void Save(string name)
    {
        var t = new LookTheme(name, CaseDesign.Common, ShelfLook.Now, true);
        Settings.Now.Themes = [.. Settings.Now.Themes.Where(x => Read(x)?.Title != name), t.Line]; Settings.Now.LookBase = name; Keep(null, name);
        Settings.Save();
    }
    /// <summary>Puts what stands on the shelf now into this saved theme, or gives it another name. It keeps its place.</summary>
    public void Change(string? name = null)
    {
        var others = Settings.Now.Themes.Where(x => x != Line).Select(x => Read(x)?.Title).ToHashSet();
        var t = new LookTheme(Free(name ?? Title, others.Contains), CaseDesign.Common, ShelfLook.Now, true);
        Settings.Now.Themes = [.. Settings.Now.Themes.Select(x => x == Line ? t.Line : x)]; Settings.Now.LookBase = t.Title; Keep(Title, t.Title);
        Settings.Save();
    }
    /// <summary>One from somebody else. It never replaces an own one.</summary>
    public static LookTheme Add(string name, CaseDesign design, ShelfLook shelf)
    {
        var all = All;
        if (all.FirstOrDefault(t => t.Design == design && t.Shelf == shelf && t.Stickers is null) is { } same) return same;
        var t = new LookTheme(Free(name, n => all.Any(x => x.Title == n)), design, shelf, true);
        Settings.Now.Themes = [.. Settings.Now.Themes, t.Line]; Settings.Save();
        return t;
    }
    /// <summary>The stickers on the shelf now belong to this look; the name it had before is free.</summary>
    private static void Keep(string? before, string? name)
    {
        var all = new Dictionary<string, string>(Settings.Now.LookStickers);
        if (before is not null) all.Remove(before);
        if (name is not null) { if (Settings.Now.CommonStickers is { } on) all[name] = on; else all.Remove(name); }
        Settings.Now.LookStickers = all;
    }
    public void Drop() { Keep(Title, null); Settings.Now.Themes = [.. Settings.Now.Themes.Where(x => x != Line)]; if (Settings.Now.LookBase == Title) Settings.Now.LookBase = ""; Settings.Save(); }
}
