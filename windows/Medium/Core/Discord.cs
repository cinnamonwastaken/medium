using System.Buffers.Binary;
using System.IO.Pipes;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Medium;

/// <summary>Tells Discord which game runs, if the user wants that. Medium talks to the Discord app on this PC through its pipe;
/// no sign-in, no network of its own. The same words and rules stand in launcher/Sources/Medium/Services/Discord.swift.</summary>
public static class Discord
{
    /// <summary>Medium's number in Discord's developer portal. It is public; empty: nothing about Discord is shown or done.</summary>
    public static readonly string App = Environment.GetEnvironmentVariable("MEDIUM_DISCORD_APP") ?? "";
    public static bool On => App != "" && Settings.Now.DiscordStatus;

    public sealed record Status(string Name, DateTimeOffset Since, string? Picture);
    public enum Code { Hello, Frame, Close, Ping, Pong }
    public const int Most = 64 << 10;

    /// <summary>Two little-endian numbers, what it is and how long, then JSON.</summary>
    public static byte[] Pack(Code code, byte[] body)
    {
        var d = new byte[8 + body.Length];
        BinaryPrimitives.WriteInt32LittleEndian(d, (int)code); BinaryPrimitives.WriteInt32LittleEndian(d.AsSpan(4), body.Length);
        body.CopyTo(d, 8);
        return d;
    }
    /// <summary>null: this is not Discord's language.</summary>
    public static async Task<(Code Code, byte[] Body)?> Read(Stream s, CancellationToken stop)
    {
        var head = new byte[8];
        await s.ReadExactlyAsync(head, stop).ConfigureAwait(false);
        var code = BinaryPrimitives.ReadInt32LittleEndian(head); var size = BinaryPrimitives.ReadInt32LittleEndian(head.AsSpan(4));
        if (code is < 0 or > 4 || size is < 0 or > Most) return null;
        var body = new byte[size];
        await s.ReadExactlyAsync(body, stop).ConfigureAwait(false);
        return ((Code)code, body);
    }

    public static byte[] Hello(string app) => JsonSerializer.SerializeToUtf8Bytes(new JsonObject { ["v"] = 1, ["client_id"] = app });
    /// <summary>Discord wants 2 to 128 characters.</summary>
    public static string Line(string s) => s.Length > 128 ? s[..127] + "…" : s.Length < 2 ? s + "\u2800" : s;
    public static byte[] Message(Status s, int pid, string? nonce = null)
    {
        var activity = new JsonObject
        {
            ["type"] = 0,
            ["status_display_type"] = 2,   // the game's name stands beside the user's name, not "Medium"
            ["details"] = Line(s.Name),
            ["timestamps"] = new JsonObject { ["start"] = s.Since.ToUnixTimeMilliseconds() },
            ["instance"] = false,
        };
        if (s.Picture is { } p) activity["assets"] = new JsonObject { ["large_image"] = p, ["large_text"] = Line(s.Name) };
        return JsonSerializer.SerializeToUtf8Bytes(new JsonObject { ["cmd"] = "SET_ACTIVITY", ["nonce"] = nonce ?? Guid.NewGuid().ToString(), ["args"] = new JsonObject { ["pid"] = pid, ["activity"] = activity } });
    }

    private static readonly DiscordLine line = new(App);
    private static string? shown; private static DateTimeOffset since; private static int round;
    public static void Follow()
    {
        if (App == "") return;
        Launcher.Now.Changed += Look; Launcher.Now.Seen += Look; Look();
    }
    /// <summary>A game Medium started goes before one that Steam started.</summary>
    public static async void Look()
    {
        if (App == "") return;
        var mine = ++round; var l = Launcher.Now;
        var g = !On ? null : l.Running is { } r && l.Runs(r) ? r : Library.Now.Games.FirstOrDefault(l.Runs);
        if (g is null) { shown = null; line.Show(null); return; }
        if (shown != g.Id) { shown = g.Id; since = DateTimeOffset.Now; }
        var began = since;
        var picture = g.SteamId is { } id ? (await SteamArt.Portrait(id)).FirstOrDefault() : null;
        if (mine == round) line.Show(new(g.Name, began, picture));
    }
}

/// <summary>The line to Discord. It stays open while a game runs: closing it is what takes the status away again.</summary>
public sealed class DiscordLine(string app, Func<int, string>? pipe = null, int again = 30_000)
{
    private readonly object gate = new();
    private Discord.Status? wanted;
    private CancellationTokenSource? call;
    private Stream? open;   // greeted: messages may go out

    public void Show(Discord.Status? s)
    {
        Stream? to = null;
        lock (gate)
        {
            if (s == wanted) return;
            wanted = s;
            if (s is null) { call?.Cancel(); call = null; open = null; return; }
            if (call is null) { call = new(); _ = Task.Run(() => Hold(call.Token)); return; }
            to = open;
        }
        if (to is not null) _ = Task.Run(() => Tell(to));
    }
    private void Tell(Stream to)
    {
        // Pipes that were closed meanwhile: the reading side notices too and calls again.
        try { lock (to) if (wanted is { } w) { to.Write(Discord.Pack(Discord.Code.Frame, Discord.Message(w, Environment.ProcessId))); to.Flush(); } }
        catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidOperationException) { }
    }

    private async Task Hold(CancellationToken stop)
    {
        try
        {
            while (!stop.IsCancellationRequested)
            {
                if (!await Talk(stop).ConfigureAwait(false)) return;   // a no: not asked again for this game
                await Task.Delay(again, stop).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) { }
    }
    /// <summary>false: Discord said no.</summary>
    private async Task<bool> Talk(CancellationToken stop)
    {
        for (var n = 0; n < 10; n++)
        {
            await using var p = new NamedPipeClientStream(".", pipe?.Invoke(n) ?? $"discord-ipc-{n}", PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            try { await p.ConnectAsync(200, stop).ConfigureAwait(false); }
            catch (Exception e) when (e is TimeoutException or IOException or UnauthorizedAccessException) { continue; }
            var greeted = false;
            try
            {
                await p.WriteAsync(Discord.Pack(Discord.Code.Hello, Discord.Hello(app)), stop).ConfigureAwait(false);
                while (true)
                {
                    if (await Discord.Read(p, stop).ConfigureAwait(false) is not { } m) return false;
                    if (m.Code == Discord.Code.Close) return greeted;
                    if (m.Code == Discord.Code.Ping) { lock (p) p.Write(Discord.Pack(Discord.Code.Pong, m.Body)); continue; }
                    if (m.Code != Discord.Code.Frame) continue;
                    var o = JsonNode.Parse(m.Body);
                    if (o.At("evt").Str() == "READY") { greeted = true; lock (gate) { if (stop.IsCancellationRequested) return true; open = p; } Tell(p); }
                    else if (o.At("evt").Str() == "ERROR") { Log.Write("discord", $"{o.At("data", "code")} {o.At("data", "message")}"); return false; }
                }
            }
            catch (Exception e) when (e is IOException or ObjectDisposedException or JsonException) { return true; }
            finally { lock (gate) if (open == p) open = null; }
        }
        return true;   // Discord is not open
    }
}
