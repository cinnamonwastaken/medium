using System.Text;
using Microsoft.Win32;

namespace Medium;

/// <summary>A disc from a friend that comes in from outside: a link that was clicked (medium://open/…) or a .medium file that was opened.</summary>
public static class Arrivals
{
    /// <summary>What Windows handed over at the start, as text for Parcel.Read. null: nothing of ours.</summary>
    public static string? TextOf(IReadOnlyList<string> args)
    {
        if (args.Count == 0) return null;
        var a = args[0];
        if (a.StartsWith("medium://open/", StringComparison.OrdinalIgnoreCase)) return a.Length > Parcel.MostText ? null : a.TrimEnd('/');
        if (!a.EndsWith(".medium", StringComparison.OrdinalIgnoreCase)) return null;
        try
        {
            // Read with a limit: a stranger's file may be anything.
            using var f = new FileStream(a, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var some = new byte[Parcel.MostText + 1]; return Encoding.UTF8.GetString(some, 0, f.ReadAtLeast(some, some.Length, false));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { Log.Write("disc", e.Message); return ""; }
    }

    /// <summary>What another Medium sends to the one that runs: a byte that means "come to the front", then the text, if there is any.</summary>
    public static async Task Send(Stream to, string? text, CancellationToken stop)
    {
        await to.WriteAsync(new byte[] { 1 }, stop);
        if (text is not null) await to.WriteAsync(Encoding.UTF8.GetBytes(text), stop);
        await to.FlushAsync(stop);
    }
    public static async Task<string?> Receive(Stream from, CancellationToken stop)
    {
        var some = new byte[Parcel.MostText * 4 + 2]; var n = await from.ReadAtLeastAsync(some, some.Length, false, stop);
        return n > 1 && some[0] == 1 ? Encoding.UTF8.GetString(some, 1, n - 1) : null;
    }

    /// <summary>Tells Windows that links and files of discs belong to this Medium: for this user only, and again when the program has moved.</summary>
    public static void Register()
    {
        if (!OperatingSystem.IsWindows() || Environment.ProcessPath is not { } exe || !Path.GetFileName(exe).StartsWith("Medium", StringComparison.OrdinalIgnoreCase)) return;
        try
        {
            using var all = Registry.CurrentUser.CreateSubKey(@"Software\Classes");
            void Set(string key, string name, string value) { using var k = all.CreateSubKey(key); if (k.GetValue(name) as string != value) k.SetValue(name, value); }
            var open = $"\"{exe}\" \"%1\"";
            Set("medium", "", "URL:Medium Disc"); Set("medium", "URL Protocol", ""); Set(@"medium\DefaultIcon", "", $"\"{exe}\",0"); Set(@"medium\shell\open\command", "", open);
            Set("Medium.Disc", "", "Medium Disc"); Set(@"Medium.Disc\DefaultIcon", "", $"\"{exe}\",0"); Set(@"Medium.Disc\shell\open\command", "", open); Set(".medium", "", "Medium.Disc");
        }
        catch (Exception e) when (e is System.Security.SecurityException or IOException or UnauthorizedAccessException) { Log.Write("disc", e.Message); }
    }
}
