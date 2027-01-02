using System.Buffers.Binary;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Channels;

namespace Medium;

/// <summary>A paired phone.</summary>
public sealed record Phone(string Id, string Name, byte[] Key, DateTime Seen);

/// <summary>A controller's state as XInput has it.</summary>
public readonly record struct PadState(ushort Buttons, byte LT, byte RT, short LX, short LY, short RX, short RY)
{
    public const ushort Guide = 0x400;
    public static PadState Read(ReadOnlySpan<byte> b) => new(BinaryPrimitives.ReadUInt16LittleEndian(b), b[2], b[3], BinaryPrimitives.ReadInt16LittleEndian(b[4..]),
        BinaryPrimitives.ReadInt16LittleEndian(b[6..]), BinaryPrimitives.ReadInt16LittleEndian(b[8..]), BinaryPrimitives.ReadInt16LittleEndian(b[10..]));
    public void Write(Span<byte> b)
    {
        BinaryPrimitives.WriteUInt16LittleEndian(b, Buttons); b[2] = LT; b[3] = RT; BinaryPrimitives.WriteInt16LittleEndian(b[4..], LX);
        BinaryPrimitives.WriteInt16LittleEndian(b[6..], LY); BinaryPrimitives.WriteInt16LittleEndian(b[8..], RX); BinaryPrimitives.WriteInt16LittleEndian(b[10..], RY);
    }
}

/// <summary>How the phone and Medium talk: android/PROTOCOL.md.</summary>
public static class Wire
{
    public const int Port = 47630;
    public static byte[] Key(byte[] secret, byte[] salt, string info) => HKDF.DeriveKey(HashAlgorithmName.SHA256, secret, 32, salt, Encoding.UTF8.GetBytes(info));
    private static byte[] Nonce(ulong n) { var b = new byte[12]; BinaryPrimitives.WriteUInt64BigEndian(b.AsSpan(4), n); return b; }
    public static byte[] Seal(ReadOnlySpan<byte> d, byte[] key, ulong n)
    {
        using var a = new AesGcm(key, 16);
        var o = new byte[d.Length + 16];
        a.Encrypt(Nonce(n), d, o.AsSpan(0, d.Length), o.AsSpan(d.Length));
        return o;
    }
    public static byte[]? Open(ReadOnlySpan<byte> d, byte[] key, ulong n)
    {
        if (d.Length < 16) return null;
        using var a = new AesGcm(key, 16);
        var o = new byte[d.Length - 16];
        try { a.Decrypt(Nonce(n), d[..^16], d[^16..], o); return o; } catch (CryptographicException) { return null; }
    }
    public static byte[] Sign(byte[] secret, string word, ReadOnlySpan<byte> d) => HMACSHA256.HashData(secret, (byte[])[.. Encoding.UTF8.GetBytes(word), .. d])[..16];
    public static string Link(IEnumerable<string> hosts, string name, string id, byte[] key) =>
        $"medium://pair?h={string.Join(",", hosts)}&p={Port}&n={Uri.EscapeDataString(name)}&i={id}&k={Convert.ToBase64String(key).Replace('+', '-').Replace('/', '_').TrimEnd('=')}";

    /// <summary>This PC's addresses at home. Only networks with a way out: virtual ones of other programs have none.</summary>
    public static List<string> Addresses()
    {
        try
        {
            return [.. NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType is NetworkInterfaceType.Ethernet or NetworkInterfaceType.Wireless80211 or NetworkInterfaceType.GigabitEthernet)
                .Select(n => n.GetIPProperties()).Where(p => p.GatewayAddresses.Count > 0).SelectMany(p => p.UnicastAddresses).Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork).Select(a => a.Address.ToString()).Distinct()];
        }
        catch (NetworkInformationException) { return []; }
    }
}

/// <summary>A game's files for a phone that plays it by itself. Only what lies inside the game's own folder.</summary>
public sealed record PhoneFiles(string Root, List<(string Path, long Size, long Date)> List, string Exe)
{
    public const int Most = 1 << 20;

    /// <summary>The folder of a program the user added. null where it would hand out more than a game: Downloads, a whole drive, Windows itself.</summary>
    public static string? RootOf(string exe)
    {
        var parts = exe.Replace('/', '\\').Split('\\', StringSplitOptions.RemoveEmptyEntries).SkipLast(1).ToList();
        var up = 0;
        if (parts.Count > 4 && parts[^1].ToLowerInvariant() is "win64" or "win32" && parts[^2].Equals("binaries", StringComparison.OrdinalIgnoreCase)) up = 2;
        if (up > 0) parts = parts[..^up];
        var name = parts.Count > 0 ? parts[^1].ToLowerInvariant() : "";
        if (parts.Count < 2 || name is "windows" or "system32" or "syswow64" or "program files" or "program files (x86)" or "desktop" or "downloads" or "documents" or "users"
            or "pictures" or "videos" or "music" or "onedrive" or "dropbox" or "public" or "appdata" or "local" or "roaming" or "locallow" or "temp" or "programdata" or "games" or "spiele" or "common" or "steamapps") return null;
        if (parts.Count <= 3 && parts[1].Equals("users", StringComparison.OrdinalIgnoreCase) || parts.Any(p => p.Equals("windows", StringComparison.OrdinalIgnoreCase))) return null;
        var root = Path.GetDirectoryName(exe);
        while (up-- > 0) root = Path.GetDirectoryName(root);
        if (root is not null && parts.Count > 3 && Path.GetDirectoryName(root) is { } above && Directory.Exists(Path.Combine(above, "Engine", "Binaries"))) root = above;
        return root;
    }

    public static PhoneFiles? Read(string root, string? exe)
    {
        try
        {
            var full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(root)) + Path.DirectorySeparatorChar;
            var list = new DirectoryInfo(full).EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.ReparsePoint })
                .Select(f => (f.FullName[full.Length..].Replace('\\', '/'), f.Length, new DateTimeOffset(f.LastWriteTimeUtc).ToUnixTimeSeconds())).ToList();
            var at = exe is null ? "" : Path.GetFullPath(exe);
            return list.Count == 0 ? null : new(full, list, at.StartsWith(full, StringComparison.OrdinalIgnoreCase) ? at[full.Length..].Replace('\\', '/') : "");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { return null; }
    }

    public async Task<byte[]?> Piece(long n, long at, long size)
    {
        if (n < 0 || n >= List.Count || at < 0 || size is < 1 or > Most) return null;
        try
        {
            using var h = File.OpenHandle(Path.Combine(Root, List[(int)n].Path), options: FileOptions.Asynchronous);
            var b = new byte[(int)size]; var got = 0;
            while (got < size) { var r = await RandomAccess.ReadAsync(h, b.AsMemory(got), at + got).ConfigureAwait(false); if (r == 0) break; got += r; }
            return got == size ? b : [];   // the file has changed: a short piece would shift everything after it
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }
}

/// <summary>Listens in the local network for paired phones. What it tells comes from its own threads.</summary>
public sealed class PhoneServer(int port = Wire.Port)
{
    public sealed class Link(TcpClient client)
    {
        internal readonly TcpClient Client = client;
        internal readonly byte[] Tag = RandomNumberGenerator.GetBytes(4);
        internal readonly Channel<byte[]> Out = Channel.CreateBounded<byte[]>(new BoundedChannelOptions(128) { SingleReader = true });
        internal byte[]? C2S, S2C, Udp;
        internal ulong Received; internal ulong? LastPacket;
        internal bool Pairing; internal volatile bool Proven;
        public Phone Phone { get; internal set; } = new("", "", [], default);
        internal long Heard; internal bool Pressed;
        /// <summary>The game this line fetches, once Medium has allowed it.</summary>
        public PhoneFiles? Files { get; set; }
        public void Drop() => Client.Close();
    }

    private readonly object gate = new();
    private readonly List<Link> links = [];
    private Dictionary<string, Phone> phones = [];
    private byte[]? offer;
    private TcpListener? listener;
    private Socket? air;

    public event Action<Link, JsonNode>? Message;
    public event Action<Link>? Closed;
    public event Action<Phone>? Paired;
    public event Action<Link, PadState>? Pad;
    public bool Runs => listener is not null;
    public int Bound => (listener?.LocalEndpoint as IPEndPoint)?.Port ?? 0;

    /// <summary>A damaged list must not keep Medium from starting.</summary>
    public static List<Phone> Usable(IEnumerable<Phone?> list) => [.. list.OfType<Phone>().Where(p => p.Id is not null).DistinctBy(p => p.Id)];

    public void Know(IEnumerable<Phone> list, byte[]? offered)
    {
        List<Link> gone;
        lock (gate) { phones = list.ToDictionary(p => p.Id); offer = offered; gone = [.. links.Where(l => l.Proven && !phones.ContainsKey(l.Phone.Id))]; }
        foreach (var l in gone) l.Drop();
    }

    /// <summary>false: another program uses the port.</summary>
    public bool Start()
    {
        if (listener is not null) return true;
        try
        {
            var t = new TcpListener(IPAddress.Any, port); t.Start(8);
            var u = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp) { ReceiveTimeout = 200 };
            try { u.Bind(new IPEndPoint(IPAddress.Any, ((IPEndPoint)t.LocalEndpoint).Port)); } catch (SocketException) { t.Stop(); u.Dispose(); throw; }
            listener = t; air = u;
        }
        catch (SocketException e) { Log.Write("phone", e.Message); return false; }
        _ = Accept(listener);
        new Thread(() => Packets(air)) { IsBackground = true, Name = "phone" }.Start();
        return true;
    }
    public void Stop()
    {
        listener?.Stop(); listener = null; air?.Close(); air = null;
        List<Link> all; lock (gate) all = [.. links];
        foreach (var l in all) l.Drop();
    }

    // MARK: Commands

    private async Task Accept(TcpListener t)
    {
        while (true)
        {
            TcpClient c;
            try { c = await t.AcceptTcpClientAsync().ConfigureAwait(false); }
            catch (Exception e) when (e is ObjectDisposedException or InvalidOperationException) { return; }
            catch (SocketException) { if (listener != t) return; await Task.Delay(200).ConfigureAwait(false); continue; }
            var l = new Link(c);
            Link? old = null;
            lock (gate)
            {
                if (links.Count(x => x.Proven) >= 8) { c.Close(); continue; }
                // Lines that say nothing must not keep a phone out: the oldest one makes room.
                if (links.Count(x => !x.Proven) >= 8) { old = links.First(x => !x.Proven); links.Remove(old); }
                links.Add(l);
            }
            old?.Drop();
            _ = Serve(l);
        }
    }

    private async Task Serve(Link l)
    {
        try
        {
            var s = l.Client.Client;
            s.NoDelay = true; s.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
            s.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveTime, 5); s.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveInterval, 3); s.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveRetryCount, 3);
            var stream = l.Client.GetStream();
            // Whoever only holds the line open is no phone.
            _ = Task.Delay(8000).ContinueWith(_ => { if (!l.Proven) l.Drop(); }, TaskScheduler.Default);
            var head = new byte[4];
            while (true)
            {
                await stream.ReadExactlyAsync(head).ConfigureAwait(false);
                var n = BinaryPrimitives.ReadUInt32BigEndian(head);
                if (n == 0 || n > (l.Proven ? 262_144 : 2_048)) return;
                var body = new byte[n];
                await stream.ReadExactlyAsync(body).ConfigureAwait(false);
                if (l.C2S is null) { if (Greet(body, l) is not { } answer) return; await stream.WriteAsync(Framed(answer)).ConfigureAwait(false); _ = Send(l, stream); continue; }
                if (Wire.Open(body, l.C2S, l.Received++) is not { } plain || Json.Parse(plain) is not JsonObject m) return;
                if (!l.Proven && !Welcome(l, m)) return;
                if (m.At("t").Str() == "file")
                {
                    // A piece of a file: a zero byte, then the content.
                    if (l.Files is not { } files || m.At("n").Int() is not { } which || m.At("at").Int() is not { } at || m.At("size").Int() is not { } size) return;
                    await l.Out.Writer.WriteAsync([0, .. await files.Piece(which, at, size).ConfigureAwait(false) ?? []]).ConfigureAwait(false);
                    continue;
                }
                Message?.Invoke(l, m);
            }
        }
        catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException or InvalidOperationException) { }
        finally
        {
            l.Out.Writer.TryComplete(); l.Client.Close();
            lock (gate) links.Remove(l);
            if (l.Proven) Closed?.Invoke(l);
        }
    }

    private byte[]? Greet(byte[] d, Link l)
    {
        var m = Json.Parse(d) as JsonObject;
        var n = new byte[16];
        if (m.At("v").Int() != 1 || m.At("i").Str() is not { Length: >= 8 and <= 64 } id || m.At("n").Str() is not { } text || !Convert.TryFromBase64String(text, n, out var got) || got != 16) return null;
        lock (gate)
        {
            // A code on the screen goes first: the phone may have forgotten its old key.
            l.Pairing = m.At("pair").Yes();
            if (l.Pairing) { if (offer is null) return null; l.Phone = new(id, "", offer, DateTime.Now); }
            else if (phones.TryGetValue(id, out var p)) l.Phone = p; else return null;
        }
        var mine = RandomNumberGenerator.GetBytes(16);
        byte[] salt = [.. n, .. mine];
        l.S2C = Wire.Key(l.Phone.Key, salt, "medium s2c"); l.Udp = Wire.Key(l.Phone.Key, salt, "medium udp"); l.C2S = Wire.Key(l.Phone.Key, salt, "medium c2s");
        return JsonSerializer.SerializeToUtf8Bytes(new JsonObject { ["v"] = 1, ["n"] = Convert.ToBase64String(mine) });
    }

    /// <summary>The first frame opened, so it is really that phone.</summary>
    private bool Welcome(Link l, JsonObject m)
    {
        var w = new JsonObject { ["t"] = "welcome", ["name"] = Environment.MachineName, ["platform"] = "windows", ["tag"] = Convert.ToBase64String(l.Tag) };
        Phone? fresh = null;
        lock (gate)
        {
            if (!links.Contains(l)) return false;   // it made room for a newer line
            if (l.Pairing)
            {
                if (offer is null || !offer.AsSpan().SequenceEqual(l.Phone.Key)) return false;
                offer = null;   // the picture has done its work
                var name = m.At("name").Str() ?? "Android";
                fresh = new(l.Phone.Id, name[..Math.Min(name.Length, 60)], RandomNumberGenerator.GetBytes(32), DateTime.Now);
                phones[fresh.Id] = l.Phone = fresh;
                w["key"] = Convert.ToBase64String(fresh.Key);
            }
            l.Proven = true;
        }
        Post(l, w);
        if (fresh is not null) Paired?.Invoke(fresh);
        return true;
    }

    private static byte[] Framed(byte[] d) { var f = new byte[d.Length + 4]; BinaryPrimitives.WriteUInt32BigEndian(f, (uint)d.Length); d.CopyTo(f, 4); return f; }
    public void Post(Link l, JsonNode m) { if (l.Proven && !l.Out.Writer.TryWrite(JsonSerializer.SerializeToUtf8Bytes(m))) l.Drop(); }
    private static async Task Send(Link l, NetworkStream s)
    {
        ulong n = 0;
        try { await foreach (var d in l.Out.Reader.ReadAllAsync().ConfigureAwait(false)) await s.WriteAsync(Framed(Wire.Seal(d, l.S2C!, n++))).ConfigureAwait(false); }
        catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException) { l.Drop(); }
    }

    // MARK: Controller packets and being found

    private void Packets(Socket u)
    {
        Boost.FirstInLine();
        var b = new byte[256];
        EndPoint from = new IPEndPoint(IPAddress.Any, 0);
        while (air == u)
        {
            var n = 0;
            try { n = u.ReceiveFrom(b, ref from); }
            catch (SocketException e) when (e.SocketErrorCode is SocketError.TimedOut or SocketError.WouldBlock or SocketError.ConnectionReset or SocketError.MessageSize) { }
            catch (ObjectDisposedException) { return; }
            catch (SocketException) { if (air != u) return; Thread.Sleep(50); }   // the network went away for a moment: controllers must work again after it
            var now = Environment.TickCount64;
            if (n > 41 && b[0] == 1) Take(b.AsSpan(0, n), now);
            if (n == 33 && b[0] == 2)
            {
                Phone? p; lock (gate) p = phones.Values.FirstOrDefault(p => CryptographicOperations.FixedTimeEquals(Wire.Sign(p.Key, "find", b.AsSpan(1, 16)), b.AsSpan(17, 16)));
                if (p is not null) try { u.SendTo([3, .. Wire.Sign(p.Key, "here", b.AsSpan(1, 16))], from); } catch (Exception e) when (e is SocketException or ObjectDisposedException) { }
            }
            // A phone that fell silent holds nothing down.
            List<Link>? quiet = null;
            lock (gate) foreach (var l in links) if (l.Pressed && now - l.Heard > 500) { l.Pressed = false; (quiet ??= []).Add(l); }
            foreach (var l in quiet ?? []) Pad?.Invoke(l, default);
        }
    }
    private void Take(ReadOnlySpan<byte> d, long now)
    {
        var n = BinaryPrimitives.ReadUInt64BigEndian(d[5..]);
        Link? l = null;
        lock (gate) foreach (var x in links) if (x.Proven && d.Slice(1, 4).SequenceEqual(x.Tag)) l = x;
        if (l?.Udp is null || l.LastPacket is { } last && n <= last || Wire.Open(d[13..], l.Udp, n) is not { Length: >= 13 } plain) return;
        var s = PadState.Read(plain);
        l.LastPacket = n; l.Heard = now; l.Pressed = s != default;
        Pad?.Invoke(l, s);
    }
}

/// <summary>
/// An Xbox controller that games see, through the ViGEmBus driver if the user has installed it. Medium does not bring the driver.
/// Written after its public interface (ViGEmClient, BusShared.h, MIT).
/// </summary>
[System.Runtime.Versioning.SupportedOSPlatform("windows")]
public sealed unsafe partial class VirtualPad : IDisposable
{
    private static readonly Guid bus = new("96E42B22-F5E9-42F8-B043-ED0F932F014F");
    [LibraryImport("cfgmgr32.dll", EntryPoint = "CM_Get_Device_Interface_List_SizeW", StringMarshalling = StringMarshalling.Utf16)] private static partial int Size(out int length, in Guid kind, string? device, int flags);
    [LibraryImport("cfgmgr32.dll", EntryPoint = "CM_Get_Device_Interface_ListW", StringMarshalling = StringMarshalling.Utf16)] private static partial int List(in Guid kind, string? device, [Out] char[] list, int length, int flags);
    [LibraryImport("kernel32.dll", EntryPoint = "CreateFileW", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)] private static partial nint Create(string path, uint access, int share, nint security, int how, uint flags, nint template);
    [LibraryImport("kernel32.dll", SetLastError = true)] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool DeviceIoControl(nint h, uint code, byte* input, int inSize, byte* output, int outSize, int* got, NativeOverlapped* o);
    [LibraryImport("kernel32.dll", SetLastError = true)] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool GetOverlappedResult(nint h, NativeOverlapped* o, int* got, [MarshalAs(UnmanagedType.Bool)] bool wait);
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool CancelIoEx(nint h, NativeOverlapped* o);
    [LibraryImport("kernel32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool CloseHandle(nint h);

    private static string? Path()
    {
        if (Size(out var n, bus, null, 0) != 0 || n < 2) return null;
        var b = new char[n];
        return List(bus, null, b, n, 0) == 0 && new string(b).Split('\0')[0] is { Length: > 0 } p ? p : null;
    }
    [System.Runtime.Versioning.SupportedOSPlatformGuard("windows")] public static bool Present => OperatingSystem.IsWindows() && Path() is not null;

    // CTL_CODE(FILE_DEVICE_BUS_EXTENDER, number, METHOD_BUFFERED, access)
    public static uint Code(uint number, bool read = false) => 0x2A0000 | (read ? 3u : 2u) << 14 | number << 2;
    private const uint plug = 0x801, unplug = 0x802, version = 0x803, ready = 0x804, feel = 0xA01, report = 0xA02;

    private readonly nint h;
    private readonly int serial;
    private readonly object gate = new();
    private volatile bool ended;
    private readonly Thread? listen;
    /// <summary>What the game wants to be felt: heavy and light motor, 0…255. From a thread of its own.</summary>
    public event Action<byte, byte>? Felt;

    private VirtualPad(nint h, int serial) { this.h = h; this.serial = serial; listen = new Thread(Listen) { IsBackground = true, Name = "rumble" }; listen.Start(); }

    public static VirtualPad? Plug()
    {
        if (Path() is not { } p) return null;
        var h = Create(p, 0xC0000000, 3, 0, 3, 0x40000080, 0);
        if (h is -1 or 0) { Log.Write("pad", $"the driver does not open: {Marshal.GetLastPInvokeError()}"); return null; }
        if (Call(h, Code(version), Ints(8, 1)))
            for (var n = 1; n <= 32; n++)
            {
                var b = Ints(16, n, 0, 0); BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(12), 0x045E); BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(14), 0x028E);
                if (!Call(h, Code(plug), b)) continue;   // the number is taken
                Call(h, Code(ready), Ints(8, n));        // older drivers do not know it
                return new(h, n);
            }
        Log.Write("pad", "the driver takes no controller");
        CloseHandle(h); return null;
    }
    private static byte[] Ints(params int[] v) { var b = new byte[v.Length * 4]; for (var i = 0; i < v.Length; i++) BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(i * 4), v[i]); return b; }

    /// <summary>One request, waited for. The answer comes back in the same bytes.</summary>
    private static bool Call(nint h, uint code, byte[] data)
    {
        using var done = new ManualResetEvent(false);
        var o = new NativeOverlapped { EventHandle = done.SafeWaitHandle.DangerousGetHandle() }; int got = 0;
        fixed (byte* p = data)
        {
            if (DeviceIoControl(h, code, p, data.Length, p, data.Length, &got, &o)) return true;
            return Marshal.GetLastPInvokeError() == 997 && GetOverlappedResult(h, &o, &got, true);   // 997: under way
        }
    }
    public static byte[] Report(int serial, PadState s) { var b = new byte[20]; Ints(20, serial).CopyTo(b, 0); s.Write(b.AsSpan(8)); return b; }
    public void Set(PadState s) { lock (gate) if (!ended) Call(h, Code(report), Report(serial, s)); }

    private void Listen()
    {
        while (!ended)
        {
            var b = Ints(12, serial, 0);
            if (!Call(h, Code(feel, true), b)) { if (ended) return; Thread.Sleep(200); continue; }
            Felt?.Invoke(b[8], b[9]);
        }
    }
    public void Dispose()
    {
        lock (gate) { if (ended) return; ended = true; Call(h, Code(report), Report(serial, default)); Call(h, Code(unplug), Ints(8, serial)); }
        CancelIoEx(h, null);
        if (listen?.Join(1000) == true) CloseHandle(h);   // else the thread still uses it; Windows closes it with Medium
    }
}
