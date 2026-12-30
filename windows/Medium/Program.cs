using System.IO.Pipes;
using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Media;
using Avalonia.Styling;
using Avalonia.Themes.Fluent;
using Avalonia.Threading;

namespace Medium;

public static partial class Program
{
    // Two people signed in to one PC have a Medium each.
    private static readonly string Pipe = "medium-launcher-window-" + System.Diagnostics.Process.GetCurrentProcess().SessionId;

    [System.Runtime.InteropServices.LibraryImport("user32.dll")] [return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)]
    private static partial bool AllowSetForegroundWindow(int process);

    /// <summary>The disc this Medium was started with.</summary>
    public static string? First { get; private set; }

    [STAThread]
    public static int Main(string[] args)
    {
#if DEBUG
        if (Shots.Wanted(args)) return Shots.Run(args);
#endif
        // Started by an update: the old Medium closes first, or this one would only call it to the front.
        if (args is ["--after", var before] && int.TryParse(before, out var id))
        {
            try { using var old = System.Diagnostics.Process.GetProcessById(id); old.WaitForExit(60_000); }
            catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception) { }
        }
        // One installed Medium for all: an old exe opened again hands over to it.
        if (Setup.Begin(args)) return 0;
        if (Setup.Asks) return Build().StartWithClassicDesktopLifetime(args);
        var arrived = Arrivals.TextOf(args);
        // One Medium at a time: a second start brings the first one to the front.
        Mutex? one = null; bool first;
        try { one = new Mutex(true, "Local\\MediumLauncher", out first); } catch (UnauthorizedAccessException) { first = false; }   // started as administrator before
        using var keep = one;
        if (!first)
        {
            const int any = -1;
            // Only the program the user has just started may hand the front to another.
            if (OperatingSystem.IsWindows()) AllowSetForegroundWindow(any);
            try { using var p = new NamedPipeClientStream(".", Pipe, PipeDirection.Out, PipeOptions.CurrentUserOnly); p.Connect(800); using var late = new CancellationTokenSource(2000); Arrivals.Send(p, arrived, late.Token).GetAwaiter().GetResult(); } catch (Exception e) when (e is IOException or TimeoutException or UnauthorizedAccessException or OperationCanceledException) { }
            return 0;
        }
        First = arrived;
        Reports.Follow(); Trail.Add(Trail.Step.Opens);
        AppDomain.CurrentDomain.UnhandledException += (_, e) => { Log.Write("crash", e.ExceptionObject.ToString() ?? ""); if (e.ExceptionObject is Exception x) Reports.Keep(x); };
        TaskScheduler.UnobservedTaskException += (_, e) => { Log.Write("task", e.Exception.ToString()); e.SetObserved(); };
        try { return Build().StartWithClassicDesktopLifetime(args); }
        catch (Exception e) { Log.Write("crash", e.ToString()); throw; }
    }

    public static AppBuilder Build() => AppBuilder.Configure<App>().UsePlatformDetect()
        // Without a usable graphics chip Windows draws with the processor: slower, but there.
        .With(new Win32PlatformOptions
        {
            // MEDIUM_SOFTWARE=1 is the way out for a graphics driver that shows a black window.
            RenderingMode = Environment.GetEnvironmentVariable("MEDIUM_SOFTWARE")?.Trim() == "1" ? [Win32RenderingMode.Software] : [Win32RenderingMode.AngleEgl, Win32RenderingMode.Software]
        })
        // Avalonia keeps 28 MB of pictures on the graphics chip. The covers of a large window need more: they were sent anew for every frame.
        .With(new SkiaOptions { MaxGpuResourceSizeBytes = 160L << 20 })
        .With(new MacOSPlatformOptions { ShowInDock = false, DisableDefaultApplicationMenuItems = true })
        .With(new FontManagerOptions { DefaultFamilyName = "avares://Medium/Assets/Fonts#Medium Text" });

    public static async void Listen(Action<string?> show)
    {
        while (true)
        {
            try
            {
                using var p = new NamedPipeServerStream(Pipe, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await p.WaitForConnectionAsync();
                string? text = null;
                using (var late = new CancellationTokenSource(3000)) try { text = await Arrivals.Receive(p, late.Token); } catch (OperationCanceledException) { }
                Dispatcher.UIThread.Post(() => show(text));
            }
            // Whatever goes wrong: a second start must still be able to call this one.
            catch (Exception e) { Log.Write("pipe", e.Message); await Task.Delay(5000); }
        }
    }
}

public sealed class App : Application
{
    public override void Initialize()
    {
        Name = "Medium";
        RequestedThemeVariant = ThemeVariant.Dark;
        Styles.Add(new FluentTheme());
        // The system's blue has no place in Medium: selections and the text cursor are white.
        foreach (var key in new[] { "SystemAccentColor", "SystemAccentColorLight1", "SystemAccentColorLight2", "SystemAccentColorLight3", "SystemAccentColorDark1", "SystemAccentColorDark2", "SystemAccentColorDark3" }) Resources[key] = Color.FromRgb(120, 120, 130);
        Resources["ScrollBarSize"] = 10.0;
    }
    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime d)
        {
            if (Setup.Asks) { d.MainWindow = new SetupWindow(Setup.Installed()); base.OnFrameworkInitializationCompleted(); return; }
            Dispatcher.UIThread.UnhandledException += (_, e) => { Log.Write("window", e.Exception.ToString()); Reports.Tell(e.Exception); e.Handled = true; };
            var w = new MainWindow();
            d.MainWindow = w;
            // Windows shuts down or signs off: the power plan goes back before Medium is ended.
            d.ShutdownRequested += (_, _) => Boost.End();
            if (OperatingSystem.IsWindows()) { Program.Listen(text => { w.ComeForward(); if (text is not null) w.Arrive(text); }); _ = Task.Run(() => { ShopWeb.Clean(); Arrivals.Register(Environment.ProcessPath); if (Setup.Here) Setup.Register(); }); }
            if (Program.First is { } first) w.Arrive(first);
        }
        base.OnFrameworkInitializationCompleted();
    }
}
