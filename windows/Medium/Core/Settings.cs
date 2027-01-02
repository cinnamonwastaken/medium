namespace Medium;

public enum CaseStyle { Plain, Console, Jewel, Box, Cartridge, Metal, Acrylic }
public enum DiscStyle { Printed, Vinyl, Clear, Gold, Holo, Colored }
public enum BackdropStyle { Picture, Blurred, Colors, Black, Own }

/// <summary>What the user can change. Kept in settings.json.</summary>
public sealed class Settings
{
    public string Language { get; set; } = "";
    /// <summary>Whose prices the shop shows; empty: Windows' own country.</summary>
    public string PriceCountry { get; set; } = "";
    /// <summary>The language games should speak, by Steam's number; null: as Medium's.</summary>
    public int? GameLanguage { get; set; }
    /// <summary>A card after a round of play.</summary>
    public bool Recap { get; set; } = true;
    /// <summary>The window with Steam's shop is as large as Medium's own.</summary>
    public bool ShopFills { get; set; }
    /// <summary>Only read: chosen before there were designs.</summary>
    public CaseStyle Case { get; set; }
    public DiscStyle Disc { get; set; }
    /// <summary>The code of the design of all cases, those of single games, and saved themes.</summary>
    public string Design { get; set; } = "";
    public Dictionary<string, string> Designs { get; set; } = [];
    /// <summary>What sticks on single cases, by game (Sticker.Text).</summary>
    public Dictionary<string, string> Stickers { get; set; } = [];
    /// <summary>What sticks on all cases without stickers of their own; null: only what the design brings along. LookStickers: the same for saved looks, by name.</summary>
    public string? CommonStickers { get; set; }
    public Dictionary<string, string> LookStickers { get; set; } = [];
    /// <summary>How the last disc for a friend was packed (Wrapping.Code).</summary>
    public string Wrapping { get; set; } = "";
    public string WrappingStickers { get; set; } = "";
    public List<string> Themes { get; set; } = [];
    public ShelfFloor ShelfFloor { get; set; } = ShelfFloor.Soft;
    public ShelfSpacing ShelfSpacing { get; set; } = ShelfSpacing.Normal;
    public ShelfLean ShelfLean { get; set; } = ShelfLean.Normal;
    public ShelfSpin ShelfSpin { get; set; } = ShelfSpin.Normal;
    public bool ShelfDisc { get; set; } = true;
    /// <summary>Name of the saved look used last.</summary>
    public string LookBase { get; set; } = "";
    public BackdropStyle Backdrop { get; set; }
    public BackdropLight BackdropLight { get; set; } = BackdropLight.Normal;
    /// <summary>The user's own picture behind everything.</summary>
    public string OwnBackdrop { get; set; } = "";
    /// <summary>The version whose news have been shown.</summary>
    public string SeenNews { get; set; } = "";
    /// <summary>How Medium is made (`Letter`) was shown.</summary>
    public bool LetterRead { get; set; }
    public bool Motion { get; set; } = true;
    public OpeningStyle Opening { get; set; }
    /// <summary>The one seen last, so the next start brings another.</summary>
    public OpeningStyle LastOpening { get; set; } = OpeningStyle.Rise;
    public bool OpeningSound { get; set; } = true;
    public double TextSize { get; set; } = 1;
    public bool Minimize { get; set; } = true;
    /// <summary>Discord may show the running game.</summary>
    public bool DiscordStatus { get; set; }
    public bool BigPictureOnPad { get; set; } = true;
    /// <summary>The introduction has been seen or put away.</summary>
    public bool Introduced { get; set; }
    public Taste Taste { get; set; } = new();
    /// <summary>While a game runs it goes before other programs.</summary>
    public bool Favor { get; set; } = true;
    /// <summary>Windows' fastest power plan while a game runs. It changes something in Windows, so the user decides.</summary>
    public bool FastPlan { get; set; }
    public SteamHead SteamHead { get; set; } = SteamHead.Page;
    public string SteamId { get; set; } = "";
    public string SteamAccount { get; set; } = "";
    /// <summary>What paired phones know this PC by.</summary>
    public string PhoneId { get; set; } = "";
    /// <summary>A message of Windows when something on the wish list goes on sale.</summary>
    public bool TellSales { get; set; }
    public bool LookForUpdates { get; set; } = true;
    /// <summary>Asked whether Medium should be installed.</summary>
    public bool InstallAsked { get; set; }
    public DateTime? LookedForUpdates { get; set; }
    /// <summary>A version the user does not want to be asked about.</summary>
    public string SkippedUpdate { get; set; } = "";
    /// <summary>The version the pop-up last came for, and when.</summary>
    public string OfferedUpdate { get; set; } = "";
    public DateTime? OfferedAt { get; set; }
    /// <summary>Whether crash reports may be sent; null: not asked yet.</summary>
    public bool? CrashReports { get; set; }
    /// <summary>Starts that fail, updates that break off; with ReportNames also which game of Steam it was.</summary>
    public bool ReportProblems { get; set; }
    public bool ReportNames { get; set; }
    /// <summary>How long Medium takes to open, to start a game and to show a page.</summary>
    public bool ReportSpeed { get; set; }
    /// <summary>A random number along with reports, only with a yes; "" while there is none.</summary>
    public bool ReportNumbered { get; set; }
    public string ReportNumber { get; set; } = "";
    /// <summary>Which words the question had when it was last asked: 2 since 1.7.0, when reports began to hold more.</summary>
    public int ReportWords { get; set; }
    /// <summary>Said yes to what reports hold since 1.7.0. A yes from before does not cover it.</summary>
    public bool ReportMore { get; set; }
    /// <summary>Asked once for each number of `Reports.Words`, whatever the answer before was.</summary>
    [System.Text.Json.Serialization.JsonIgnore] public bool ReportsAnswered => ReportWords >= Reports.Words;
    /// <summary>After a crash or a start that failed, ask whether this one report may go.</summary>
    public bool AskAfterTrouble { get; set; } = true;
    /// <summary>What was asked about, and when: the same thing not twice a day.</summary>
    public Dictionary<string, DateTime> TroubleAsked { get; set; } = [];
    public double Width { get; set; } = 1240;
    public double Height { get; set; } = 800;
    public bool Maximized { get; set; }
    /// <summary>Where the window stood, in the screen's own points.</summary>
    public int? Left { get; set; }
    public int? Top { get; set; }
    /// <summary>Say so once when a controller's battery runs low.</summary>
    public bool TellBattery { get; set; } = true;

    public static Settings Now { get; private set; } = Load();
    public static event Action? Changed;
    private static Settings Load()
    {
        var s = Paths.Load<Settings>(Paths.File("settings.json")) ?? new Settings();
        s.TextSize = Math.Clamp(s.TextSize, 1, 1.3); s.Designs ??= []; s.Stickers ??= []; s.LookStickers ??= []; s.Themes ??= []; s.Design ??= ""; s.OwnBackdrop ??= ""; s.SeenNews ??= ""; s.ReportNumber ??= ""; s.TroubleAsked ??= [];
        Text.Use(s.Language);
        return s;
    }
    public static void Save(bool tell = true)
    {
        Paths.Save(Paths.File("settings.json"), Now);
        if (tell) Changed?.Invoke();
    }
}
