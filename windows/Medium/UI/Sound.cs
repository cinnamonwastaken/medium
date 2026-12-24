using System.Reflection;
using System.Runtime.InteropServices;

namespace Medium;

/// <summary>The opening's sound, the only one Medium has.</summary>
public static partial class Sound
{
    [LibraryImport("winmm.dll", EntryPoint = "PlaySoundW")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool PlaySound(IntPtr data, IntPtr module, uint flags);
    private static IntPtr kept;
    public static void Opening()
    {
        if (!OperatingSystem.IsWindows() || !Settings.Now.OpeningSound) return;
        Task.Run(() =>
        {
            using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("opening.wav");
            if (s is null || kept != 0) return;
            var b = new byte[s.Length]; s.ReadExactly(b);
            kept = Marshal.AllocHGlobal(b.Length); Marshal.Copy(b, 0, kept, b.Length);   // stays while Windows plays it
            const uint async_ = 1, silent = 2, memory = 4;
            try { PlaySound(kept, 0, async_ | silent | memory); } catch (DllNotFoundException) { }
        });
    }
}
