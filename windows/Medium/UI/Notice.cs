using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Avalonia.Threading;

namespace Medium;

/// <summary>Messages of Windows itself, in its corner and its list of messages. Medium's icon stands beside the clock only as long as one is there; a click leads to what it is about.</summary>
public static partial class Notice
{
    [StructLayout(LayoutKind.Sequential)]
    private unsafe struct IconData
    {
        public uint Size; public nint Window; public uint Id, Flags, Callback; public nint Icon; public fixed char Tip[128];
        public uint State, StateMask; public fixed char Info[256]; public uint Version; public fixed char Title[64]; public uint InfoFlags; public Guid Item; public nint Balloon;
    }
    [StructLayout(LayoutKind.Sequential)]
    private unsafe struct WindowClass { public uint Style; public delegate* unmanaged<nint, uint, nuint, nint, nint> Proc; public int ClassExtra, WindowExtra; public nint Instance, Icon, Cursor, Background; public char* Menu, Name; }

    [LibraryImport("shell32.dll", EntryPoint = "Shell_NotifyIconW")] [return: MarshalAs(UnmanagedType.Bool)] private static unsafe partial bool ShellNotifyIcon(uint message, IconData* data);
    [LibraryImport("shell32.dll", EntryPoint = "ExtractIconExW", StringMarshalling = StringMarshalling.Utf16)] private static unsafe partial uint ExtractIconEx(string file, int index, nint* large, nint* small, uint count);
    [LibraryImport("user32.dll", EntryPoint = "RegisterClassW")] private static unsafe partial ushort RegisterClass(WindowClass* c);
    [LibraryImport("user32.dll", EntryPoint = "CreateWindowExW", StringMarshalling = StringMarshalling.Utf16)] private static partial nint CreateWindowEx(uint ex, string name, string title, uint style, int x, int y, int w, int h, nint parent, nint menu, nint instance, nint data);
    [LibraryImport("user32.dll", EntryPoint = "DefWindowProcW")] private static partial nint DefWindowProc(nint w, uint m, nuint a, nint b);
    [LibraryImport("kernel32.dll", EntryPoint = "GetModuleHandleW")] private static partial nint GetModuleHandle(nint name);

    private const uint Mine = 0x8000 + 1;   // WM_APP
    private static nint window, small, large;
    private static bool there;
    private static Action? leads;

    /// <summary>On the window's thread. false: Windows took no message.</summary>
    public static unsafe bool Send(string title, string text, Action click)
    {
        if (!OperatingSystem.IsWindows()) return false;
        if (window == 0)
        {
            const string name = "MediumNotice";
            var self = GetModuleHandle(0);
            fixed (char* n = name) { var c = new WindowClass { Proc = &Heard, Instance = self, Name = n }; RegisterClass(&c); }
            window = CreateWindowEx(0, name, "Medium", 0, 0, 0, 0, 0, 0, 0, self, 0);
            if (window == 0) return false;
            nint l = 0, s = 0;
            if (Environment.ProcessPath is { } exe) ExtractIconEx(exe, 0, &l, &s, 1);
            (large, small) = (l, s);
            AppDomain.CurrentDomain.ProcessExit += (_, _) => Remove();
        }
        var d = Data(1 | 2 | 4 | 0x10);   // message, icon, tip, info
        d.Callback = Mine; d.Icon = small; d.Balloon = large; d.InfoFlags = large == 0 ? 1u : 4u | 0x20;   // Medium's icon, large
        Write("Medium", d.Tip, 128); Write(title, d.Title, 64); Write(text, d.Info, 256);
        leads = click;
        var done = ShellNotifyIcon(there ? 1u : 0u, &d);
        if (done && !there) { there = true; var v = Data(0); v.Version = 4; ShellNotifyIcon(4, &v); }
        return done;
    }
    private static unsafe IconData Data(uint flags) => new() { Size = (uint)sizeof(IconData), Window = window, Id = 1, Flags = flags };
    private static unsafe void Write(string text, char* to, int room)
    {
        if (text.Length >= room) text = text[..(char.IsHighSurrogate(text[room - 3]) ? room - 3 : room - 2)] + "…";
        text.AsSpan().CopyTo(new Span<char>(to, room)); to[text.Length] = '\0';
    }
    private static unsafe void Remove() { if (!there) return; there = false; var d = Data(0); ShellNotifyIcon(2, &d); }

    [UnmanagedCallersOnly]
    private static nint Heard(nint w, uint m, nuint a, nint b)
    {
        if (m != Mine) return DefWindowProc(w, m, a, b);
        switch ((uint)b & 0xFFFF)
        {
            case 0x400 or 0x401 or 0x405: Remove(); var go = leads; leads = null; if (go is not null) Dispatcher.UIThread.Post(go); break;   // the icon or the message was pressed
            case 0x404: Remove(); break;   // it ran out or was put away
        }
        return 0;
    }

    /// <summary>Now and then while Medium is open, never during a game: a sale must not wait until the wish list is opened.</summary>
    public static async void WatchSales()
    {
        if (!OperatingSystem.IsWindows()) return;
        await Task.Delay(20_000);   // the start comes first
        var next = DateTime.MinValue;
        while (true)
        {
            try
            {
                if (Settings.Now.TellSales && !Updater.Playing && DateTime.UtcNow >= next)
                {
                    next = DateTime.UtcNow.AddHours(3);
                    var news = await Task.Run(Sales.Look);
                    while (Updater.Playing) await Task.Delay(5000);
                    if (news.Count > 0 && Settings.Now.TellSales) Tell(news);
                }
            }
            catch (Exception e) { Log.Write("sales", e.ToString()); }
            await Task.Delay(TimeSpan.FromMinutes(1));
        }
    }
    public static bool Tell(IReadOnlyList<ShopItem> news)
    {
        var (title, text) = Sales.Words(news);
        return Send(title, text, () =>
        {
            var w = MainWindow.Now; w.ComeForward();
            if (!w.Quiet) return;   // something else is open there: it stays
            if (news.Count == 1) w.Open(Library.Now.Steam(news[0].Id) ?? news[0].Game); else w.Place("wishes");
        });
    }
}
