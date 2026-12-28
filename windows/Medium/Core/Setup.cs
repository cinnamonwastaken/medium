using System.Diagnostics;
using System.Reflection;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace Medium;

/// <summary>
/// Medium as an installed program: one copy in the user's own programs folder, with a desktop icon, a place in the Start menu and an entry
/// under Windows' apps. No administrator, nothing outside this user. The installer is Medium.exe itself under the name Medium-Setup.exe.
/// Before 1.6.0 Medium only ever was a loose exe: opened straight from the zip, Windows unpacks the old one again each time, and an update was lost.
/// </summary>
public static partial class Setup
{
    public static string Home { get; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Medium");
    public static string Exe => Path.Combine(Home, "Medium.exe");
    private const string Entry = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Medium";
    private const string Handed = "MEDIUM_HANDED";

    public static bool Here => Same(Environment.ProcessPath, Exe);
    internal static bool Same(string? a, string b) => a is not null && string.Equals(Path.GetFullPath(a), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase);
    /// <summary>Medium itself, not a developer's `dotnet Medium.dll`.</summary>
    public static bool Possible => OperatingSystem.IsWindows() && Environment.ProcessPath is { } p && Path.GetFileName(p).StartsWith("Medium", StringComparison.OrdinalIgnoreCase);
    /// <summary>Started from inside a zip or a browser's temporary folder: whatever is changed there is gone the next time.</summary>
    public static bool Passing => Environment.ProcessPath is { } p && IsBelow(p, Path.GetTempPath());
    internal static bool IsBelow(string path, string folder) => Path.GetFullPath(path).StartsWith(Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder)) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
    internal static bool IsSetup(string? exe) => Path.GetFileNameWithoutExtension(exe ?? "").Contains("setup", StringComparison.OrdinalIgnoreCase);

    public enum Way { Stay, HandOver, Install }
    /// <summary>What a start of `exe` means: `there` is the installed version, null without one.</summary>
    internal static Way Choose(bool here, bool setup, string? there, string mine) =>
        here ? Way.Stay : setup ? there is not null && Updates.Newer(there, mine) ? Way.HandOver : Way.Install
        : there is null ? Way.Stay : Updates.Newer(mine, there) ? Way.Install : Way.HandOver;

    /// <summary>Medium-Setup.exe was opened by a person: its own window asks first and shows what happens (UI/SetupWindow.cs).</summary>
    public static bool Asks { get; private set; }

    /// <summary>The first thing at a start. true: another Medium goes on, or this one was only here to install or remove; this one ends.</summary>
    public static bool Begin(string[] args)
    {
        if (!Possible) return false;
        if (args is ["--uninstall"]) { if (Here) Remove(); return true; }
        // Whoever was started by another Medium stays, so that two never send each other around.
        var handed = Environment.GetEnvironmentVariable(Handed) == "1"; Environment.SetEnvironmentVariable(Handed, null);
        if (handed) return false;
        var way = Choose(Here, IsSetup(Environment.ProcessPath), Installed(), Updates.Current);
        if (way == Way.Stay) return false;
        if (way == Way.Install && IsSetup(Environment.ProcessPath) && args is not ["--quiet", ..]) { Asks = true; return false; }
        if (way == Way.Install && !Install(Environment.ProcessPath!)) return false;   // then this copy opens as before
        return Start(args is ["--after", _] or ["--quiet"] ? [] : args);
    }

    /// <summary>The version of the installed Medium.</summary>
    public static string? Installed()
    {
        try { using var pe = new System.Reflection.PortableExecutable.PEReader(File.OpenRead(Exe)); return Updates.FileVersion(pe); }
        catch (Exception e) when (e is IOException or BadImageFormatException or UnauthorizedAccessException or InvalidOperationException or ArgumentException or OverflowException) { return null; }
    }

    public static bool Start(string[] args)
    {
        try
        {
            var p = new ProcessStartInfo(Exe) { UseShellExecute = false, WorkingDirectory = Home };
            foreach (var a in args) p.ArgumentList.Add(a);
            p.Environment[Handed] = "1";
            using var started = Process.Start(p);
            return started is not null;
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { Log.Write("setup", e.Message); return false; }
    }

    /// <summary>Puts `from` in its place and, the first time, the icons with it. An icon the user took away later does not come back with an update.</summary>
    public static bool Install(string from, bool desktop = true, Action<double>? progress = null)
    {
        if (!OperatingSystem.IsWindows()) return false;
        var first = Installed() is null;
        if (!Place(from, Exe, progress)) return false;
        Register(); Arrivals.Register(Exe);
        if (first) foreach (var link in desktop ? Links : Links.Skip(1)) Shortcut(link);
        return true;
    }

    /// <summary>A plain new file under the old name. An exe in use can be renamed, not overwritten.</summary>
    internal static bool Place(string from, string to, Action<double>? progress = null)
    {
        string fresh = Updates.Beside(to, "new"), old = Updates.Beside(to, "old");
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(to)!);
            using (var a = File.OpenRead(from)) using (var b = File.Create(fresh))
            {
                var part = new byte[1 << 20];
                for (int n; (n = a.Read(part)) > 0;) { b.Write(part, 0, n); progress?.Invoke(b.Length / (double)a.Length); }
            }
            if (File.Exists(to)) { File.Delete(old); File.Move(to, old); }
            try { File.Move(fresh, to); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { if (File.Exists(old)) File.Move(old, to); throw; }
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("setup", e.Message); try { File.Delete(fresh); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { } return false; }
    }

    private static string[] Links => [Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Medium.lnk"), Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Medium.lnk")];

    private static void Shortcut(string file)
    {
        if (!OperatingSystem.IsWindows() || Type.GetTypeFromProgID("WScript.Shell") is not { } kind) return;
        object? shell = null, link = null;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            shell = Activator.CreateInstance(kind);
            link = kind.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, [file])!;
            void Set(string what, string value) => link.GetType().InvokeMember(what, BindingFlags.SetProperty, null, link, [value]);
            Set("TargetPath", Exe); Set("WorkingDirectory", Home); Set("IconLocation", Exe + ",0");
            link.GetType().InvokeMember("Save", BindingFlags.InvokeMethod, null, link, null);
        }
        catch (Exception e) when (e is COMException or TargetInvocationException or UnauthorizedAccessException or IOException) { Log.Write("setup", e.Message); }
        finally { if (link is not null) Marshal.FinalReleaseComObject(link); if (shell is not null) Marshal.FinalReleaseComObject(shell); }
    }

    /// <summary>What Windows shows under its installed apps. Written again at each start of the installed Medium: an update changes the version.</summary>
    public static void Register()
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            using var k = Registry.CurrentUser.CreateSubKey(Entry);
            void Set(string name, object value) { if (!value.Equals(k.GetValue(name))) k.SetValue(name, value); }
            Set("DisplayName", "Medium"); Set("DisplayVersion", string.Join('.', (Installed() ?? Updates.Current).Split('.').Take(3))); Set("Publisher", "Medium"); Set("DisplayIcon", Exe + ",0");
            Set("InstallLocation", Home); Set("UninstallString", $"\"{Exe}\" --uninstall"); Set("NoModify", 1); Set("NoRepair", 1); Set("EstimatedSize", (int)(new FileInfo(Exe).Length >> 10));
            Set("URLInfoAbout", "https://github.com/cinnamonwastaken/medium");
        }
        catch (Exception e) when (e is System.Security.SecurityException or IOException or UnauthorizedAccessException) { Log.Write("setup", e.Message); }
    }

    // MARK: Removing it

    [LibraryImport("user32.dll", EntryPoint = "MessageBoxW", StringMarshalling = StringMarshalling.Utf16)] private static partial int Ask(nint owner, string text, string title, uint kind);

    private static void Remove()
    {
        if (!OperatingSystem.IsWindows()) return;
        const uint yesNo = 0x24, info = 0x40;
        if (Ask(0, Text.L("Medium von diesem PC entfernen? Deine Spiele bleiben, wo sie sind. Auch Mediums Einstellungen und Spielzeiten bleiben, falls du es wieder installierst.", "Remove Medium from this PC? Your games stay where they are. Medium's settings and play times stay too, in case you install it again."), "Medium", yesNo) != 6) return;
        using (var one = new Mutex(true, "Local\\MediumLauncher", out var alone))
            if (!alone) { Ask(0, Text.L("Medium ist noch offen. Schließ es und versuch es dann noch einmal.", "Medium is still open. Close it, then try again."), "Medium", info); return; }
        foreach (var link in Links) try { File.Delete(link); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("setup", e.Message); }
        try
        {
            Registry.CurrentUser.DeleteSubKeyTree(Entry, false);
            using var all = Registry.CurrentUser.OpenSubKey(@"Software\Classes", true);
            foreach (var (kind, open) in new[] { ("medium", @"medium\shell\open\command"), ("Medium.Disc", @"Medium.Disc\shell\open\command") })
            {
                using var k = all?.OpenSubKey(open);
                if ((k?.GetValue("") as string)?.Contains(Exe, StringComparison.OrdinalIgnoreCase) == true) all!.DeleteSubKeyTree(kind, false);
            }
            using var file = all?.OpenSubKey(".medium");
            if (file?.GetValue("") as string == "Medium.Disc") all!.DeleteSubKeyTree(".medium", false);
        }
        catch (Exception e) when (e is System.Security.SecurityException or IOException or UnauthorizedAccessException) { Log.Write("setup", e.Message); }
        // A program cannot delete itself while it runs: Windows' own command line does it a moment later. Only Medium's own files, and the folder only when it is empty then.
        var p = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "cmd.exe")) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Path.GetTempPath() };
        p.Environment["MEDIUM_DIR"] = Home;
        p.Arguments = "/d /c \"ping -n 4 127.0.0.1 >nul & del /q \"%MEDIUM_DIR%\\Medium.exe\" \"%MEDIUM_DIR%\\Medium.old.exe\" \"%MEDIUM_DIR%\\Medium.new.exe\" & rd \"%MEDIUM_DIR%\"\"";
        try { using var _ = Process.Start(p); } catch (System.ComponentModel.Win32Exception e) { Log.Write("setup", e.Message); }
    }
}
