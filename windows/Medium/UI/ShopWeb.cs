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
            var world = await CoreWebView2Environment.CreateAsync(null, Folder, options);
            if (ended) return;
            var made = await world.CreateCoreWebView2ControllerAsync(window);
            if (ended) { made.Close(); return; }
            controller = made;
            var web = made.CoreWebView2; var s = web.Settings;
            s.AreDevToolsEnabled = s.AreHostObjectsAllowed = s.IsWebMessageEnabled = s.IsStatusBarEnabled = s.IsPasswordAutosaveEnabled = s.IsGeneralAutofillEnabled = false;
            // Payment leads to other sites (PayPal, banks), so any secure page may open; the address always shows.
            web.NavigationStarting += (_, e) => { if (!Allowed(e.Uri)) { e.Cancel = true; return; } Loading = true; Failed = false; Read(web); };
            web.SourceChanged += (_, _) => Read(web);
            web.HistoryChanged += (_, _) => Read(web);
            web.NavigationCompleted += (_, e) => { Loading = false; Failed = !e.IsSuccess && e.WebErrorStatus is not (CoreWebView2WebErrorStatus.OperationCanceled or CoreWebView2WebErrorStatus.ConnectionAborted); Read(web); };
            web.NewWindowRequested += (_, e) => { e.Handled = true; if (Allowed(e.Uri)) web.Navigate(e.Uri); };
            web.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
            web.DownloadStarting += (_, e) => e.Cancel = true;
            web.ProcessFailed += (_, e) => { if (e.ProcessFailedKind is CoreWebView2ProcessFailedKind.BrowserProcessExited or CoreWebView2ProcessFailedKind.RenderProcessExited) { Failed = true; Loading = false; Changed?.Invoke(); } };
            made.AcceleratorKeyPressed += (_, e) => { if (e.VirtualKey == 0x1B && e.KeyEventKind == CoreWebView2KeyEventKind.KeyDown) { e.Handled = true; Avalonia.Threading.Dispatcher.UIThread.Post(() => Leaves?.Invoke()); } };
            made.DefaultBackgroundColor = System.Drawing.Color.FromArgb(255, 27, 40, 56);
            Fit(); made.IsVisible = IsVisible;
            web.Navigate(first); made.MoveFocus(CoreWebView2MoveFocusReason.Programmatic);
        }
        // Whatever a foreign engine throws: the window says so and offers the browser.
        catch (Exception e) when (e is not OutOfMemoryException) { Log.Write("shop", $"{e.GetType().Name} {e.HResult:X8}"); Failed = true; Loading = false; Changed?.Invoke(); }
    }
    /// <summary>Secure pages only: no program and no file can be opened from a page.</summary>
    public static bool Allowed(string address) => address == "about:blank" || Uri.TryCreate(address, UriKind.Absolute, out var u) && u.Scheme == "https";

    private void Read(CoreWebView2 web) { Address = web.Source; CanGoBack = web.CanGoBack; Changed?.Invoke(); }
    public void Back() => Try(() => controller?.CoreWebView2.GoBack());
    public void Again() => Try(() => { if (Address is "" or "about:blank") controller?.CoreWebView2.Navigate(first); else controller?.CoreWebView2.Reload(); });

    /// <summary>The engine has a window of its own, which lies above everything Medium draws: it steps aside for a question.</summary>
    public void Shown(bool yes) { if (IsVisible == yes) return; IsVisible = yes; Try(() => { if (controller is { } c) c.IsVisible = yes; }); }

    protected override void OnSizeChanged(SizeChangedEventArgs e) { base.OnSizeChanged(e); Avalonia.Threading.Dispatcher.UIThread.Post(Fit); }
    private void Fit() => Try(() =>
    {
        if (window == 0 || Bounds.Width < 1) return;
        var k = TopLevel.GetTopLevel(this)?.RenderScaling ?? 1;
        int w = (int)Math.Round(Bounds.Width * k), h = (int)Math.Round(Bounds.Height * k), round = (int)Math.Round(Corner * 2 * k);
        // The page is a window of its own, so its shape is cut: Windows keeps the region from here on. Its edge has no half pixels; the round field behind it softens that.
        if (OperatingSystem.IsWindows()) _ = SetWindowRgn(window, CreateRoundRectRgn(0, 0, w + 1, h + 1, round, round), true);
        if (controller is not { } c) return;
        c.Bounds = new(0, 0, w, h);
        // Steam's pages are made for about 1000 points; in a narrower frame they stand a little smaller, like a browser's own zoom.
        c.ZoomFactor = Math.Clamp(Bounds.Width / 1000, 0.75, 1);
    });
    private static void Try(Action act) { try { act(); } catch (Exception e) when (e is COMException or InvalidOperationException) { Log.Write("shop", e.GetType().Name); } }
    public void End() { if (ended) return; ended = true; Try(() => controller?.Close()); controller = null; window = 0; }

    // MARK: The shop's own sign-in

    private static string Marker => Paths.File("shop-forget");
    public static bool Known => Directory.Exists(Folder) && !File.Exists(Marker);
    /// <summary>Signs out of the shop: everything the engine kept goes. It needs a moment to let go of its files, so this also happens at the next start.</summary>
    public static void Forget()
    {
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
