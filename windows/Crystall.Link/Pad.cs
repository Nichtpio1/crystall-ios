using System.Buffers.Binary;
using System.IO.Compression;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Crystall.Link;

public sealed record PadInfo(string Name, string Model, string Version, int Battery, bool Charging, long Free, string? Game, bool Streamable, bool Java, string? Platform = null)
{
    /// <summary>Crystall for Android: it shows no game on a PC yet, and does not answer while one runs.</summary>
    [JsonIgnore] public bool Android => Platform == "android";
}
public sealed record Instance(string Key, string Name, string Version, string Folder, int Worlds, int Mods);
public sealed record World(string Folder, string Name, long Date, long Size);
public sealed record Shot(string Instance, string File, long Date, long Size);
/// <summary>A mod, resource pack or shader pack.</summary>
public sealed record AddOn(string File, long Size, bool On);
public sealed record Game(string Id, string Title, string? Steam = null);
public sealed record Library(List<Instance> Instances, List<Game> Games);
public sealed record StreamWish(int Width, int Height, int Framerate, int Kilobits, bool Sound, bool Both, int Anew = 2, bool Dark = false, int GameWidth = 0, int GameHeight = 0);

/// <summary>A PC that may use the iPad, or one it blocked. Seen: when it last connected (Unix time), 0 if not known.</summary>
public sealed record Pc(string Id, string Name, long Seen, bool Me, bool On, bool Blocked);
/// <summary>Day: pairings end after a day.</summary>
public sealed record PcList(bool Day, List<Pc> Pcs);

/// <summary>Something the benchmark can try.</summary>
public sealed record BenchTest(string Id, string Name);
/// <summary>Average FPS, and the slowest hundredth. Limit: what the iPad's screen can show, 0 if not known; heat: 0 cool to 3 critical.</summary>
public sealed record BenchResult(string Id, string Name, double Fps, double Low, int Limit, int Heat);
/// <summary>Running: the test that is on, or that the game closed in.</summary>
public sealed record BenchReport(string Minecraft, long Date, bool Done, string? Running, string? Taken, List<BenchResult> Results);
public sealed record BenchState(string Profile, string? Problem, string? PackProblem, bool Playing, List<BenchTest> Settings, List<BenchTest> Packs, BenchReport? Report);

/// <summary>Crystall on the iPad said no; the message is for the player.</summary>
public sealed class PadException(string message) : Exception(message);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase)]
[JsonSerializable(typeof(PadInfo)), JsonSerializable(typeof(Library)), JsonSerializable(typeof(List<World>)), JsonSerializable(typeof(List<Shot>))]
[JsonSerializable(typeof(List<AddOn>)), JsonSerializable(typeof(Dictionary<string, object>)), JsonSerializable(typeof(int)), JsonSerializable(typeof(bool)), JsonSerializable(typeof(long)), JsonSerializable(typeof(string))]
[JsonSerializable(typeof(BenchState)), JsonSerializable(typeof(List<string>)), JsonSerializable(typeof(PcList)), JsonSerializable(typeof(Update)), JsonSerializable(typeof(JsonElement)), JsonSerializable(typeof(FileHead)), JsonSerializable(typeof(StreamWish))]
partial class LinkJson : JsonSerializerContext;
sealed record FileHead(string Path, long Size);

/// <summary>A paired iPad. Questions share one connection; every transfer and the stream have their own.</summary>
public sealed class Pad(string address, int port, Guid me, byte[] key, string pcName) : IDisposable
{
    readonly SemaphoreSlim _turn = new(1);
    SecureLink? _link;

    public string Address => address;
    public int Port => port;

    static byte[] Request(string what, params (string, object)[] more)
    {
        var all = new Dictionary<string, object> { ["do"] = what };
        foreach ((string name, object value) in more) all[name] = value;
        return JsonSerializer.SerializeToUtf8Bytes(all, LinkJson.Default.DictionaryStringObject);
    }

    async Task<SecureLink> OpenAsync(CancellationToken cancel)
    {
        SecureLink link = await SecureLink.ConnectAsync(address, port, me, key, cancel).ConfigureAwait(false);
        try
        {
            await Task.Run(() => { link.Send(Kind.Json, Request("hello", ("name", pcName))); Expect(link, Kind.Json); }, cancel).ConfigureAwait(false);
            return link;
        }
        catch { link.Dispose(); throw; }
    }

    static ReadOnlyMemory<byte> Expect(SecureLink link, byte kind)
    {
        byte got = link.Receive(out ReadOnlyMemory<byte> data);
        if (got == Kind.Error) throw new PadException(System.Text.Encoding.UTF8.GetString(data.Span));
        if (got != kind) throw new LinkBrokenException("unexpected answer");
        return data;
    }

    /// <summary>Pairs: shows the code through the callback and waits until the player typed it on the iPad.</summary>
    public static async Task<(Guid Peer, byte[] Key)> PairAsync(string address, int port, Guid me, string pcName, Action<string> showCode, CancellationToken cancel)
    {
        using SecureLink link = await SecureLink.ConnectAsync(address, port, me, null, cancel).ConfigureAwait(false);
        using CancellationTokenRegistration stop = cancel.Register(link.Dispose);
        showCode(link.Code);
        link.Patience = 150_000;
        try
        {
            await Task.Run(() => { link.Send(Kind.Json, Request("pair", ("name", pcName))); Expect(link, Kind.Json); }, cancel).ConfigureAwait(false);
        }
        catch when (cancel.IsCancellationRequested) { throw new OperationCanceledException(cancel); }
        return (link.Peer, link.PairKey);
    }

    async Task<T> AskAsync<T>(byte[] request, byte kind, Func<ReadOnlyMemory<byte>, T> read, CancellationToken cancel)
    {
        await _turn.WaitAsync(cancel).ConfigureAwait(false);
        try
        {
            for (int attempt = 0; ; attempt++)
            {
                bool fresh = _link is null;
                try
                {
                    _link ??= await OpenAsync(cancel).ConfigureAwait(false);
                    SecureLink link = _link;
                    return await Task.Run(() => { link.Send(Kind.Json, request); return read(Expect(link, kind)); }, CancellationToken.None).ConfigureAwait(false);
                }
                catch (PadException) { throw; }
                catch (Exception e) when (e is IOException or System.Net.Sockets.SocketException or ObjectDisposedException or OperationCanceledException)
                {
                    _link?.Dispose();
                    _link = null;
                    // An old connection ends when the iPad sleeps: once more with a new one
                    if (fresh || attempt > 0 || cancel.IsCancellationRequested) throw;
                }
            }
        }
        finally { _turn.Release(); }
    }

    Task<T> JsonAsync<T>(System.Text.Json.Serialization.Metadata.JsonTypeInfo<T> type, CancellationToken cancel, string what, params (string, object)[] more) =>
        AskAsync(Request(what, more), Kind.Json, data => JsonSerializer.Deserialize(data.Span, type) ?? throw new LinkBrokenException("empty answer"), cancel);

    public Task<PadInfo> StateAsync(CancellationToken cancel = default) => JsonAsync(LinkJson.Default.PadInfo, cancel, "state");
    public Task<Library> LibraryAsync(CancellationToken cancel = default) => JsonAsync(LinkJson.Default.Library, cancel, "library");
    public Task<List<World>> WorldsAsync(string instance, CancellationToken cancel = default) => JsonAsync(LinkJson.Default.ListWorld, cancel, "worlds", ("instance", instance));
    public Task<List<Shot>> ShotsAsync(CancellationToken cancel = default) => JsonAsync(LinkJson.Default.ListShot, cancel, "shots");
    public Task<List<AddOn>> AddOnsAsync(string instance, string kind, CancellationToken cancel = default) => JsonAsync(LinkJson.Default.ListAddOn, cancel, "list", ("instance", instance), ("kind", kind));
    /// <summary>Everyone who paired with the iPad.</summary>
    public Task<PcList> PcsAsync(CancellationToken cancel = default) => JsonAsync(LinkJson.Default.PcList, cancel, "pcs");
    /// <summary>Ends a PC's pairing and its connections; null: this PC's own.</summary>
    public Task ForgetAsync(string? id = null) => id is null ? DoAsync("forget") : DoAsync("forget", ("id", id));
    public Task BlockAsync(string id, bool block) => DoAsync(block ? "block" : "unblock", ("id", id));
    public Task DayAsync(bool on) => DoAsync("day", ("on", on));
    Task DoAsync(string what, params (string, object)[] more) => AskAsync(Request(what, more), Kind.Json, _ => true, default);
    public Task SwitchAsync(string instance, string kind, string file, bool on) => DoAsync("switch", ("instance", instance), ("kind", kind), ("file", file), ("on", on));
    public Task RemoveAsync(string instance, string kind, string file) => DoAsync("remove", ("instance", instance), ("kind", kind), ("file", file));
    public Task PlayAsync(string instance, string? world = null) => world is null ? DoAsync("play", ("instance", instance)) : DoAsync("play", ("instance", instance), ("world", world));
    public Task PlayGameAsync(string id, int width = 0, int height = 0) => DoAsync("play", ("game", id), ("gameWidth", width), ("gameHeight", height));

    /// <summary>What the benchmark can try on the iPad's selected version, and what came out last. Needs Crystall 1.0b109.</summary>
    public Task<BenchState> BenchmarkAsync(CancellationToken cancel = default) => JsonAsync(LinkJson.Default.BenchState, cancel, "benchmark");
    /// <summary>Length: 0 short, 1 normal, 2 long.</summary>
    public Task StartBenchmarkAsync(List<string> tests, int length) => DoAsync("benchmark", ("tests", tests), ("length", length));

    /// <summary>The end of Crystall's log; before: that of the time before.</summary>
    public Task<string> LogAsync(bool before, CancellationToken cancel = default) =>
        AskAsync(Request("log", ("before", before)), Kind.Bytes, d => System.Text.Encoding.UTF8.GetString(d.Span), cancel);

    /// <summary>A small JPEG or PNG of a world's or version's icon or a screenshot; null: there is none.</summary>
    public async Task<byte[]?> PictureAsync(string instance, string kind, string file, int width, CancellationToken cancel = default)
    {
        byte[] data = await AskAsync(Request("picture", ("instance", instance), ("kind", kind), ("file", file), ("width", width)), Kind.Bytes, d => d.ToArray(), cancel).ConfigureAwait(false);
        return data.Length > 0 ? data : null;
    }

    /// <summary>Gets a file, or a world as a zip.</summary>
    public async Task GetAsync(string instance, string kind, string name, string to, IProgress<double>? progress = null, CancellationToken cancel = default)
    {
        using SecureLink link = await OpenAsync(cancel).ConfigureAwait(false);
        using CancellationTokenRegistration stop = cancel.Register(link.Dispose);
        string part = to + ".part";
        try
        {
            await Task.Run(() =>
            {
                link.Send(Kind.Json, Request("get", ("instance", instance), ("kind", kind), ("file", name)));
                long total = JsonSerializer.Deserialize(Expect(link, Kind.Json).Span, LinkJson.Default.FileHead)!.Size, done = 0;
                using (FileStream file = File.Create(part))
                {
                    using ZipArchive? zip = kind == "world" ? new ZipArchive(file, ZipArchiveMode.Create, true) : null;
                    while (true)
                    {
                        byte got = link.Receive(out ReadOnlyMemory<byte> data);
                        if (got == Kind.End) break;
                        if (got == Kind.Error) throw new PadException(System.Text.Encoding.UTF8.GetString(data.Span));
                        if (got != Kind.Json) throw new LinkBrokenException("unexpected answer");
                        FileHead head = JsonSerializer.Deserialize(data.Span, LinkJson.Default.FileHead)!;
                        // Region files are compressed already
                        using Stream? entry = zip?.CreateEntry(name + "/" + head.Path, head.Path.EndsWith(".mca", StringComparison.Ordinal) ? CompressionLevel.NoCompression : CompressionLevel.Fastest).Open();
                        for (long left = head.Size; left > 0;)
                        {
                            ReadOnlyMemory<byte> bytes = Expect(link, Kind.Bytes);
                            if (bytes.Length == 0 || bytes.Length > left) throw new LinkBrokenException("wrong size");
                            (entry ?? file).Write(bytes.Span);
                            left -= bytes.Length;
                            done += bytes.Length;
                            progress?.Report(total > 0 ? (double)done / total : 0);
                        }
                    }
                }
                File.Move(part, to, true);
            }, CancellationToken.None).ConfigureAwait(false);
        }
        catch when (cancel.IsCancellationRequested) { throw new OperationCanceledException(cancel); }
        finally { if (File.Exists(part)) File.Delete(part); }
    }

    /// <summary>Sends a mod or pack, or a world (a zip or a folder). Returns the name it has on the iPad.</summary>
    public async Task<string> PutAsync(string instance, string kind, string from, IProgress<double>? progress = null, CancellationToken cancel = default)
    {
        using ZipArchive? zip = kind == "world" && File.Exists(from) ? ZipFile.OpenRead(from) : null;
        string name = kind == "world" ? Path.GetFileNameWithoutExtension(from) : Path.GetFileName(from);
        List<(string Path, long Size, Func<Stream> Open)> files;
        if (zip is not null) files = FromZip(zip, ref name);
        else if (kind == "world")
        {
            name = Path.GetFileName(Path.TrimEndingDirectorySeparator(from));
            if (!File.Exists(Path.Combine(from, "level.dat"))) throw new PadException("There is no level.dat in this folder, so it is not a Minecraft Java world.");
            files = [.. new DirectoryInfo(from).EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint })
                .Where(f => f.Name != "session.lock").Select(f => (Path.GetRelativePath(from, f.FullName).Replace('\\', '/'), f.Length, (Func<Stream>)f.OpenRead))];
        }
        else files = [(name, new FileInfo(from).Length, () => File.OpenRead(from))];

        using SecureLink link = await OpenAsync(cancel).ConfigureAwait(false);
        using CancellationTokenRegistration stop = cancel.Register(link.Dispose);
        try
        {
            return await Task.Run(() =>
            {
                long total = files.Sum(f => f.Size), done = 0;
                link.Send(Kind.Json, Request("put", ("instance", instance), ("kind", kind), ("file", name), ("size", total)));
                Expect(link, Kind.Json);
                byte[] buffer = new byte[256 << 10];
                foreach (var file in files)
                {
                    link.Send(Kind.Json, JsonSerializer.SerializeToUtf8Bytes(new FileHead(file.Path, file.Size), LinkJson.Default.FileHead));
                    using Stream stream = file.Open();
                    for (long left = file.Size; left > 0;)
                    {
                        int count = stream.Read(buffer, 0, (int)Math.Min(left, buffer.Length));
                        if (count == 0) throw new IOException(file.Path + " changed while it was sent");
                        link.Send(Kind.Bytes, buffer.AsSpan(0, count));
                        left -= count;
                        done += count;
                        progress?.Report(total > 0 ? (double)done / total : 1);
                    }
                }
                link.Send(Kind.End, []);
                link.Patience = 60_000;
                return JsonSerializer.Deserialize(Expect(link, Kind.Json).Span, LinkJson.Default.FileHead)!.Path;
            }, CancellationToken.None).ConfigureAwait(false);
        }
        catch when (cancel.IsCancellationRequested) { throw new OperationCanceledException(cancel); }
    }

    // The world may be at the top of the zip or in a folder in it
    static List<(string, long, Func<Stream>)> FromZip(ZipArchive zip, ref string name)
    {
        ZipArchiveEntry level = zip.Entries.Where(e => e.Name == "level.dat").OrderBy(e => e.FullName.Count(c => c is '/' or '\\')).FirstOrDefault()
            ?? throw new PadException("There is no level.dat in this zip, so it is not a Minecraft Java world.");
        string root = level.FullName[..^"level.dat".Length].Replace('\\', '/');
        if (root.Length > 1) name = root.TrimEnd('/').Split('/')[^1];
        return [.. zip.Entries.Select(e => (Entry: e, Path: e.FullName.Replace('\\', '/')))
            .Where(e => e.Path.StartsWith(root, StringComparison.Ordinal) && !e.Path.EndsWith('/') && e.Entry.Name != "session.lock")
            .Select(e => (e.Path[root.Length..], e.Entry.Length, (Func<Stream>)e.Entry.Open))];
    }

    public async Task<PadStream> StreamAsync(StreamWish wish, CancellationToken cancel = default)
    {
        SecureLink link = await OpenAsync(cancel).ConfigureAwait(false);
        try
        {
            await Task.Run(() =>
            {
                link.Send(Kind.Json, Request("stream", ("width", wish.Width), ("height", wish.Height), ("framerate", wish.Framerate), ("kilobits", wish.Kilobits), ("sound", wish.Sound), ("both", wish.Both),
                    ("anew", wish.Anew), ("dark", wish.Dark), ("gameWidth", wish.GameWidth), ("gameHeight", wish.GameHeight)));
                Expect(link, Kind.Json);
            }, cancel).ConfigureAwait(false);
            return new PadStream(link);
        }
        catch { link.Dispose(); throw; }
    }

    public void Dispose() => _link?.Dispose();
}

/// <summary>The game's picture and sound coming in, and what the player does going out.</summary>
public sealed class PadStream(SecureLink link) : IDisposable
{
    volatile bool _over;
    long _offset = long.MaxValue, _bestTrip = long.MaxValue;

    /// <summary>H.264 with start codes, whether it starts anew, and the iPad's time in microseconds.</summary>
    public Action<ReadOnlyMemory<byte>, bool, long>? Video;
    /// <summary>16-bit stereo at 48 kHz.</summary>
    public Action<ReadOnlyMemory<byte>>? Audio;
    public Action<bool, float, float>? Pointer;
    /// <summary>With the reason, or null after Dispose.</summary>
    public Action<string?>? Ended;
    public long Received { get; private set; }
    /// <summary>There and back, in microseconds.</summary>
    public long Trip { get; private set; }

    public static long Now => System.Diagnostics.Stopwatch.GetTimestamp() * 1_000_000 / System.Diagnostics.Stopwatch.Frequency;
    /// <summary>How long ago the iPad showed this picture, in microseconds; negative while the clocks are not compared yet.</summary>
    public long Age(long padTime) => _offset == long.MaxValue ? -1 : Math.Max(Now + _offset - padTime, 0);

    /// <summary>Call once, after setting the callbacks.</summary>
    public void Start()
    {
        link.Patience = 8000;
        new Thread(Run) { IsBackground = true, Name = "Crystall stream", Priority = ThreadPriority.AboveNormal }.Start();
        new Thread(SendAll) { IsBackground = true, Name = "Crystall input", Priority = ThreadPriority.AboveNormal }.Start();
        new Thread(Ping) { IsBackground = true, Name = "Crystall ping" }.Start();
    }

    void Run()
    {
        string? why = null;
        try
        {
            while (true)
            {
                byte kind = link.Receive(out ReadOnlyMemory<byte> data);
                ReadOnlySpan<byte> s = data.Span;
                Received += data.Length;
                switch (kind)
                {
                    case Kind.Video when s.Length > 9: Video?.Invoke(data[9..], s[0] == 1, BinaryPrimitives.ReadInt64BigEndian(s[1..])); break;
                    case Kind.Audio: Audio?.Invoke(data); break;
                    case Kind.Pointer when s.Length == 9: Pointer?.Invoke(s[0] == 1, BinaryPrimitives.ReadSingleBigEndian(s[1..]), BinaryPrimitives.ReadSingleBigEndian(s[5..])); break;
                    case Kind.Pong when s.Length == 16:
                        long sent = BinaryPrimitives.ReadInt64BigEndian(s), pad = BinaryPrimitives.ReadInt64BigEndian(s[8..]), now = Now;
                        Trip = now - sent;
                        // The quickest answer compares the clocks best; it counts less as time goes by
                        if (Trip <= _bestTrip) { _bestTrip = Trip; _offset = pad - (sent + now) / 2; } else _bestTrip += 20;
                        break;
                    case Kind.End: return;
                    case Kind.Error: why = System.Text.Encoding.UTF8.GetString(s); return;
                }
            }
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or System.Net.Sockets.SocketException) { why = _over ? null : "The connection to the device was lost."; }
        finally
        {
            bool mine = _over;
            _over = true;
            _queue.CompleteAdding();
            Ended?.Invoke(mine ? null : why ?? "The game on the device ended.");
        }
    }

    void Ping()
    {
        for (int i = 0; !_over; i++)
        {
            byte[] m = new byte[9];
            m[0] = 7;
            BinaryPrimitives.WriteInt64BigEndian(m.AsSpan(1), Now);
            Input(m);
            Thread.Sleep(i < 10 ? 50 : 500);
        }
    }

    // Sent by a thread of its own: a slow network must not hold up the window
    readonly System.Collections.Concurrent.BlockingCollection<byte[]> _queue = new(4096);
    void Input(ReadOnlySpan<byte> what) { if (!_over) try { _queue.TryAdd(what.ToArray()); } catch (InvalidOperationException) { } }

    void SendAll()
    {
        try
        {
            foreach (byte[] what in _queue.GetConsumingEnumerable())
            {
                if (_over) return;
                link.Send(Kind.Input, what);
            }
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or System.Net.Sockets.SocketException) { }
    }

    public void Key(int virtualKey, bool down) => Input([1, (byte)virtualKey, (byte)(down ? 1 : 0)]);
    public void Place(float x, float y) { Span<byte> m = stackalloc byte[9]; m[0] = 2; BinaryPrimitives.WriteSingleBigEndian(m[1..], x); BinaryPrimitives.WriteSingleBigEndian(m[5..], y); Input(m); }
    public void Move(int dx, int dy) { Span<byte> m = stackalloc byte[9]; m[0] = 3; BinaryPrimitives.WriteInt32BigEndian(m[1..], dx); BinaryPrimitives.WriteInt32BigEndian(m[5..], dy); Input(m); }
    /// <summary>As Windows' MOUSEEVENTF_...</summary>
    public void Mouse(uint flags, int data) { Span<byte> m = stackalloc byte[9]; m[0] = 4; BinaryPrimitives.WriteUInt32BigEndian(m[1..], flags); BinaryPrimitives.WriteInt32BigEndian(m[5..], data); Input(m); }
    /// <summary>The twelve bytes of XInput's XINPUT_GAMEPAD; empty: it is gone.</summary>
    public void Gamepad(int index, ReadOnlySpan<byte> state) { Span<byte> m = stackalloc byte[2 + state.Length]; m[0] = 5; m[1] = (byte)index; state.CopyTo(m[2..]); Input(m); }
    public void Keyframe() => Input([6]);
    /// <summary>The iPad's own screen goes black, or shows the game again.</summary>
    public void Dark(bool on) => Input([10, (byte)(on ? 1 : 0)]);
    public void Text(string text) => Input([8, .. System.Text.Encoding.UTF8.GetBytes(text)]);

    public void Dispose()
    {
        if (!_over) { _over = true; try { link.Send(Kind.End, []); } catch (Exception e) when (e is IOException or ObjectDisposedException or System.Net.Sockets.SocketException) { } }
        link.Dispose();
    }
}
