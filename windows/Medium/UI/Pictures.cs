using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using Avalonia;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using SkiaSharp;

namespace Medium;

/// <summary>Keeps the last pictures used, up to a number of bytes.</summary>
public sealed class Recently<T>(long limit) where T : class
{
    private readonly Dictionary<string, LinkedListNode<(string Key, T Value, long Cost)>> map = [];
    private readonly LinkedList<(string Key, T Value, long Cost)> order = new();
    private long total;
    public T? this[string key]
    {
        get
        {
            lock (map)
            {
                if (!map.TryGetValue(key, out var n)) return null;
                order.Remove(n); order.AddFirst(n);
                return n.Value.Value;
            }
        }
    }
    public void Add(string key, T value, long cost)
    {
        lock (map)
        {
            if (map.Remove(key, out var old)) { order.Remove(old); total -= old.Value.Cost; }
            map[key] = order.AddFirst((key, value, cost)); total += cost;
            // Not disposed: the window's own thread may still be drawing it. The collector takes it.
            while (total > limit && order.Last is { } last && order.Count > 1) { order.RemoveLast(); map.Remove(last.Value.Key); total -= last.Value.Cost; }
        }
    }
    public void Clear() { lock (map) { map.Clear(); order.Clear(); total = 0; } }
}

/// <summary>Pictures from the net or the disk, decoded away from the window's thread and no larger than needed.</summary>
public static class Pictures
{
    private static readonly Recently<Bitmap> shown = new(96 << 20);
    private static readonly ConcurrentDictionary<string, Task<byte[]?>> loading = new();
    private static readonly ConcurrentDictionary<string, DateTime> gone = new();
    private static readonly SemaphoreSlim decoding = new(Math.Clamp(Environment.ProcessorCount / 2, 2, 4));

    private static string Name(string address) => Path.Combine(Paths.Art, Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(address))));

    private static Task<byte[]?> Bytes(string address)
    {
        if (!address.StartsWith("https://", StringComparison.Ordinal))
            return Task.Run(() => { try { return (byte[]?)File.ReadAllBytes(address); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; } });
        if (gone.TryGetValue(address, out var t) && DateTime.UtcNow - t < TimeSpan.FromMinutes(10)) return Task.FromResult<byte[]?>(null);
        return loading.GetOrAdd(address, a => Task.Run(async () =>
        {
            try
            {
                var file = Name(a);
                if (File.Exists(file)) return await File.ReadAllBytesAsync(file);
                var data = await Web.Get(a, 25);
                if (data is null) gone[a] = DateTime.UtcNow; else Paths.Save(file, data);
                return data;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
            finally { loading.TryRemove(a, out _); }
        }));
    }

    /// <summary>The first address that has a picture, at most this wide.</summary>
    public static async Task<(SKBitmap Picture, string Address)?> First(IEnumerable<string?> addresses, int width)
    {
        foreach (var a in addresses)
        {
            if (string.IsNullOrEmpty(a) || await Bytes(a).ConfigureAwait(false) is not { } data) continue;
            await decoding.WaitAsync().ConfigureAwait(false);
            try { if (Decode(data, width) is { } b) return (b, a); }
            finally { decoding.Release(); }
        }
        return null;
    }

    public static SKBitmap? Decode(byte[] data, int width)
    {
        using var stream = new SKMemoryStream(data);
        using var codec = SKCodec.Create(stream);
        if (codec is null || codec.Info.Width is < 1 or > 16000 || codec.Info.Height is < 1 or > 16000) return null;
        var scale = Math.Min(1f, width / (float)codec.Info.Width);
        var size = codec.GetScaledDimensions(scale);   // JPEG can skip most of the work
        var info = new SKImageInfo(size.Width, size.Height, SKColorType.Bgra8888, SKAlphaType.Premul);
        var b = new SKBitmap(info);
        if (codec.GetPixels(info, b.GetPixels()) is not (SKCodecResult.Success or SKCodecResult.IncompleteInput))
        {
            b.Dispose();
            b = SKBitmap.Decode(data);
            if (b is null) return null;
        }
        if (b.Width <= width * 1.15) return b;
        var small = b.Resize(new SKImageInfo(width, Math.Max(1, b.Height * width / b.Width), SKColorType.Bgra8888, SKAlphaType.Premul), SKFilterQuality.High);
        b.Dispose();
        return small;
    }

    public static Bitmap ToAvalonia(SKBitmap b)
    {
        if (b.ColorType != SKColorType.Bgra8888) { using var c = b.Copy(SKColorType.Bgra8888); return ToAvalonia(c); }
        return new Bitmap(PixelFormat.Bgra8888, AlphaFormat.Premul, b.GetPixels(), new PixelSize(b.Width, b.Height), new Vector(96, 96), b.RowBytes);
    }

    public static Bitmap? Ready(string key) => shown[key];
    public static async Task<Bitmap?> Load(string key, Func<Task<string[]>> addresses, int width)
    {
        if (shown[key] is { } hit) return hit;
        if (await First(await addresses().ConfigureAwait(false), width).ConfigureAwait(false) is not { } found) return null;
        using (found.Picture)
        {
            var made = ToAvalonia(found.Picture);
            shown.Add(key, made, 4L * made.PixelSize.Width * made.PixelSize.Height);
            return made;
        }
    }

    // Which pictures a game has.
    public static async Task<string[]> Portrait(Game g) => [.. Some(g.Cover), .. g.SteamId is { } id ? await SteamArt.Portrait(id).ConfigureAwait(false) : [], .. Some(g.Poster)];
    public static async Task<string[]> Wide(Game g) => [.. Some(g.Wide), .. g.SteamId is { } id ? await SteamArt.Header(id).ConfigureAwait(false) : [], .. Some(g.Poster), .. Some(g.Cover)];
    public static async Task<string[]> Hero(Game g) => [.. g.SteamId is { } id ? await SteamArt.Hero(id).ConfigureAwait(false) : [], .. await Wide(g).ConfigureAwait(false)];
    private static string[] Some(string? s) => string.IsNullOrEmpty(s) ? [] : [s];

    public static long Used()
    {
        try { return Directory.Exists(Paths.Art) ? new DirectoryInfo(Paths.Art).EnumerateFiles().Sum(f => f.Length) : 0; } catch (IOException) { return 0; }
    }
    public static void Empty()
    {
        shown.Clear(); gone.Clear(); Cases.Clear();
        try { if (Directory.Exists(Paths.Art)) foreach (var f in Directory.GetFiles(Paths.Art)) File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    /// <summary>Drops what can be loaded again, e.g. while a game runs.</summary>
    public static void MakeRoom() { shown.Clear(); Cases.Clear(); GC.Collect(2, GCCollectionMode.Optimized, false); }
}
