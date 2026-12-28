using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Avalonia.Controls;
using Avalonia.Platform;
using Microsoft.Web.WebView2.Core;

namespace Medium;

/// <summary>A web page inside Medium's window, drawn by Edge's engine that Windows brings along (WebView2). It shows pages as they are:
/// no script and no style of Medium's goes in, nothing on them is read. Only their address is.</summary>
public sealed partial class ShopWeb : NativeControlHost
{
    /// <summary>The shop's own sign-in lives here, apart from the browser and from Medium's.</summary>
    public static string Folder => Paths.File("Shop");
    private readonly string first;
    private CoreWebView2Controller? controller;
    private bool ended;
    private IntPtr window;
    /// <summary>How round the page's corners are, as on the Mac.</summary>
    public const double Corner = 14;
    [LibraryImport("gdi32.dll")] private static partial IntPtr CreateRoundRectRgn(int left, int top, int right, int bottom, int width, int height);
    [LibraryImport("user32.dll")] private static partial int SetWindowRgn(IntPtr window, IntPtr region, [MarshalAs(UnmanagedType.Bool)] bool redraw);
    public string Address { get; private set; } = "";
    public bool Loading { get; private set; } = true;
    public bool CanGoBack { get; private set; }
    public bool Failed { get; private set; }
    /// <summary>Something of the first page is there. Until then the engine's window has no shape at all, so that Medium's sign for loading behind it can be seen.</summary>
    public bool Ready { get; private set; }
    private void Come() { if (Ready) return; Ready = true; Fit(); Changed?.Invoke(); }
    public event Action? Changed;
    /// <summary>Esc, pressed inside the page.</summary>
    public event Action? Leaves;

    public ShopWeb(string address) => first = address;

    /// <summary>false: Windows has no web engine for programs; the browser takes over then.</summary>
    public static bool Available
    {
        get
        {
            if (!OperatingSystem.IsWindows()) return false;
            try { return Version() is { Length: > 0 }; }
            catch (Exception e) when (e is WebView2RuntimeNotFoundException or DllNotFoundException or COMException or BadImageFormatException or IOException) { Log.Write("shop", e.GetType().Name); return false; }
        }
    }
    [MethodImpl(MethodImplOptions.NoInlining)] private static string? Version() => CoreWebView2Environment.GetAvailableBrowserVersionString(null);

    protected override IPlatformHandle CreateNativeControlCore(IPlatformHandle parent)
    {
        var own = base.CreateNativeControlCore(parent);
        window = own.Handle;
        _ = Begin(window);
        return own;
    }
    protected override void DestroyNativeControlCore(IPlatformHandle control) { End(); base.DestroyNativeControlCore(control); }

    private async Task Begin(IntPtr window)
    {
        try
        {
            // Its crash reports would go to Microsoft: not without a yes.
            var options = new CoreWebView2EnvironmentOptions { Language = Text.L("de", "en"), IsCustomCrashReportingEnabled = true };
            var world = shared ?? await CoreWebView2Environment.CreateAsync(null, Folder, options);
            if (ended) return;
            CoreWebView2Controller made;
            try { made = await world.CreateCoreWebView2ControllerAsync(window); }
            catch (Exception e) when (world == shared && e is COMException or InvalidOperationException)
            {
                // The engine ended by itself meanwhile (an update of Edge, a crash): once more from the start.
                Rest(); world = await CoreWebView2Environment.CreateAsync(null, Folder, options);
                made = await world.CreateCoreWebView2ControllerAsync(window);
            }
            if (ended) { made.Close(); return; }
            _ = Stay(world);
            controller = made;
            var web = made.CoreWebView2; Dress(made, world);
            Fit(); made.IsVisible = IsVisible;
            if (first.StartsWith(sites[0], StringComparison.Ordinal)) await Task.WhenAny(Carry(web.CookieManager), Task.Delay(6000));
            if (ended) return;
            web.Navigate(first); made.MoveFocus(CoreWebView2MoveFocusReason.Programmatic);
        }
        // Whatever a foreign engine throws: the window says so and offers the browser.
        catch (Exception e) when (e is not OutOfMemoryException) { Log.Write("shop", $"{e.GetType().Name} {e.HResult:X8}"); Failed = true; Loading = false; Changed?.Invoke(); }
        // A page that never says it is there must not stay hidden.
        await Task.Delay(12_000); if (!ended) Come();
    }
    /// <summary>Windows that pages opened, the newest last: PayPal and banks ask in one and tell the page below how it went.</summary>
    private readonly List<CoreWebView2Controller> above = [];
    private CoreWebView2Controller? Top => above.Count > 0 ? above[^1] : controller;
    /// <summary>What is seen is a window that a page opened.</summary>
    public bool Over => above.Count > 0;

    /// <summary>The same rules for the page and for every window it opens.</summary>
    private void Dress(CoreWebView2Controller made, CoreWebView2Environment world)
    {
        var web = made.CoreWebView2; var s = web.Settings;
        s.AreDevToolsEnabled = s.AreHostObjectsAllowed = s.IsWebMessageEnabled = s.IsStatusBarEnabled = s.IsPasswordAutosaveEnabled = s.IsGeneralAutofillEnabled = false;
        // Payment leads to other sites (PayPal, banks), so any secure page may open; the address always shows.
        web.NavigationStarting += (_, e) => { if (!Allowed(e.Uri)) { e.Cancel = true; return; } if (Top != made) return; Loading = true; Failed = false; Read(); };
        web.SourceChanged += (_, _) => Read();
        web.HistoryChanged += (_, _) => Read();
        web.DOMContentLoaded += (_, _) => Come();
        web.NavigationCompleted += (_, e) =>
        {
            if (Top == made) { Loading = false; Failed = !e.IsSuccess && e.WebErrorStatus is not (CoreWebView2WebErrorStatus.OperationCanceled or CoreWebView2WebErrorStatus.ConnectionAborted); }
            Read(); if (web.Source != "about:blank") Come();
        };
        web.NewWindowRequested += (_, e) => _ = Open(e, world);
        web.WindowCloseRequested += (_, _) => Shut(made);
        web.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
        web.DownloadStarting += (_, e) => e.Cancel = true;
        web.ProcessFailed += (_, e) => { if (e.ProcessFailedKind is CoreWebView2ProcessFailedKind.BrowserProcessExited or CoreWebView2ProcessFailedKind.RenderProcessExited) { Failed = true; Loading = false; Changed?.Invoke(); } };
        made.AcceleratorKeyPressed += (_, e) => { if (e.VirtualKey == 0x1B && e.KeyEventKind == CoreWebView2KeyEventKind.KeyDown) { e.Handled = true; Avalonia.Threading.Dispatcher.UIThread.Post(() => Leaves?.Invoke()); } };
        made.DefaultBackgroundColor = System.Drawing.Color.FromArgb(255, 27, 40, 56);
    }

    /// <summary>A page opens a window. It has to be a real one, also when it is still empty: the page fills it afterwards, and it answers the page that opened it.
    /// Loading its address into the page itself, as before, wiped the checkout away and left a dark area.</summary>
    private async Task Open(CoreWebView2NewWindowRequestedEventArgs e, CoreWebView2Environment world)
    {
        e.Handled = true;
        if (!Opens(e.Uri) || above.Count >= 4 || window == 0) return;
        var wait = e.GetDeferral(); CoreWebView2Controller? made = null;
        try
        {
            made = await world.CreateCoreWebView2ControllerAsync(window);
            if (ended) { made.Close(); return; }
            Dress(made, world);
            var below = Top; above.Add(made);
            Fit(); made.IsVisible = IsVisible;
            e.NewWindow = made.CoreWebView2;
            if (below is not null) below.IsVisible = false;
            Failed = false; Loading = true; Read(); made.MoveFocus(CoreWebView2MoveFocusReason.Programmatic);
        }
        catch (Exception x) when (x is COMException or InvalidOperationException or ArgumentException) { Log.Write("shop", $"window {x.GetType().Name} {x.HResult:X8}"); if (made is not null) Shut(made); }
        finally { Try(wait.Complete); }
    }
    private void Shut(CoreWebView2Controller gone)
    {
        var at = above.IndexOf(gone); if (at < 0) return;
        var all = above.Skip(at).ToList(); above.RemoveRange(at, all.Count);
        // Not in the middle of the engine's own message.
        Avalonia.Threading.Dispatcher.UIThread.Post(() => { foreach (var c in all) Try(c.Close); });
        if (ended) return;
        Failed = Loading = false; Try(() => { if (Top is { } c) { c.IsVisible = IsVisible; Fit(); c.MoveFocus(CoreWebView2MoveFocusReason.Programmatic); } }); Read();
    }
    /// <summary>An empty address is normal for a new window.</summary>
    public static bool Opens(string? address) => string.IsNullOrEmpty(address) || Allowed(address);

    /// <summary>The engine goes on after the shop closes, with an empty page nobody sees: PayPal's sign-in and others only last as long as it runs, and ended with every visit before.</summary>
    private static CoreWebView2Environment? shared;
    private static CoreWebView2Controller? quiet;
    private static async Task Stay(CoreWebView2Environment world)
    {
        if (shared == world) return;
        shared = world;
        try
        {
            var made = await world.CreateCoreWebView2ControllerAsync(new IntPtr(-3));   // HWND_MESSAGE: a window that is never shown
            if (shared != world) { made.Close(); return; }
            made.IsVisible = false; quiet = made;
            made.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low;
            await made.CoreWebView2.TrySuspendAsync();
        }
        catch (Exception e) when (e is COMException or InvalidOperationException or NotImplementedException) { Log.Write("shop", e.GetType().Name); if (quiet is null && shared == world) shared = null; }
    }
    private static void Rest() { var was = quiet; quiet = null; shared = null; Try(() => was?.Close()); }

    private static readonly string[] sites = ["https://store.steampowered.com/", "https://checkout.steampowered.com/"];
    /// <summary>Whoever signed in to Steam in Medium is signed in on Steam's own pages here too. Only the short-lived tokens Steam makes for these two pages go there,
    /// as the cookie Steam sets itself. Without them Steam's page asks for a sign-in, as before.</summary>
    private static async Task Carry(CoreWebView2CookieManager jar)
    {
        if (!SteamAccount.SignedIn) return;
        foreach (var site in sites)
            try
            {
                // Signed in there already, perhaps with another account on purpose: that stays.
                if ((await jar.GetCookiesAsync(site)).Any(c => Holds(c.Name, c.Value, DateTime.UtcNow))) continue;
                if (await SteamAccount.SiteToken(site) is not { } token || Cookie(token) is not { } value) continue;
                var made = jar.CreateCookie("steamLoginSecure", value, new Uri(site).Host, "/");
                made.IsSecure = made.IsHttpOnly = true; made.Expires = SteamAccount.Expiry(token);
                jar.AddOrUpdateCookie(made);
            }
            catch (Exception e) when (e is COMException or InvalidOperationException or ArgumentException) { Log.Write("shop", e.GetType().Name); }
    }
    public static bool Holds(string name, string value, DateTime now) => name == "steamLoginSecure" && SteamAccount.Expiry(Uri.UnescapeDataString(value).Split("||")[^1]) > now.AddMinutes(5);
    public static string? Cookie(string token) => SteamAccount.Subject(token) is { Length: > 0 } id && id.All(char.IsAsciiDigit) ? $"{id}%7C%7C{token}" : null;

    /// <summary>Secure pages only: no program and no file can be opened from a page.</summary>
    public static bool Allowed(string address) => address == "about:blank" || Uri.TryCreate(address, UriKind.Absolute, out var u) && u.Scheme == "https";

    private void Read() => Try(() => { if (Top?.CoreWebView2 is not { } web) return; Address = web.Source; CanGoBack = Over || web.CanGoBack; Changed?.Invoke(); });
    /// <summary>Back in a window that a page opened closes it in the end, as its own cross would.</summary>
    public void Back() => Try(() => { if (Top is not { } c) return; if (c.CoreWebView2.CanGoBack) c.CoreWebView2.GoBack(); else Shut(c); });
    public void Again() => Try(() => { if (Over) Top?.CoreWebView2.Reload(); else if (Address is "" or "about:blank") controller?.CoreWebView2.Navigate(first); else controller?.CoreWebView2.Reload(); });

    /// <summary>The engine has a window of its own, which lies above everything Medium draws: it steps aside for a question.</summary>
    public void Shown(bool yes) { if (IsVisible == yes) return; IsVisible = yes; Try(() => { if (Top is { } c) c.IsVisible = yes; }); }

    protected override void OnSizeChanged(SizeChangedEventArgs e) { base.OnSizeChanged(e); Avalonia.Threading.Dispatcher.UIThread.Post(Fit); }
    private void Fit() => Try(() =>
    {
        if (window == 0 || Bounds.Width < 1) return;
        var k = TopLevel.GetTopLevel(this)?.RenderScaling ?? 1;
        int w = (int)Math.Round(Bounds.Width * k), h = (int)Math.Round(Bounds.Height * k), round = (int)Math.Round(Corner * 2 * k);
        // The page is a window of its own, so its shape is cut: Windows keeps the region from here on. Its edge has no half pixels; the round field behind it softens that.
        if (OperatingSystem.IsWindows()) _ = SetWindowRgn(window, Ready ? CreateRoundRectRgn(0, 0, w + 1, h + 1, round, round) : CreateRoundRectRgn(0, 0, 0, 0, 0, 0), true);
        foreach (var c in above.Prepend(controller).OfType<CoreWebView2Controller>())
        {
            c.Bounds = new(0, 0, w, h);
            // Steam's pages are made for about 1000 points; in a narrower frame they stand a little smaller, like a browser's own zoom.
            c.ZoomFactor = Math.Clamp(Bounds.Width / 1000, 0.75, 1);
        }
    });
    private static void Try(Action act) { try { act(); } catch (Exception e) when (e is COMException or InvalidOperationException) { Log.Write("shop", e.GetType().Name); } }
    public void End() { if (ended) return; ended = true; foreach (var c in above) Try(c.Close); above.Clear(); Try(() => controller?.Close()); controller = null; window = 0; }

    // MARK: The shop's own sign-in

    private static string Marker => Paths.File("shop-forget");
    public static bool Known => Directory.Exists(Folder) && !File.Exists(Marker);
    /// <summary>Signs out of the shop: everything the engine kept goes. It needs a moment to let go of its files, so this also happens at the next start.</summary>
    public static void Forget()
    {
        Avalonia.Threading.Dispatcher.UIThread.Post(Rest);
        if (!Directory.Exists(Folder)) return;
        try { File.WriteAllText(Marker, ""); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("shop", e.Message); }
        _ = Task.Run(async () => { for (var n = 0; n < 5 && !Clean(); n++) await Task.Delay(2000); });
    }
    /// <summary>true: nothing is left that should go.</summary>
    public static bool Clean()
    {
        if (!File.Exists(Marker)) return true;
        try { if (Directory.Exists(Folder)) Directory.Delete(Folder, true); File.Delete(Marker); return true; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }
}
