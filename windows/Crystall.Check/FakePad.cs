using System.Buffers.Binary;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json.Nodes;
using Crystall.Link;

namespace Crystall.Check;

/// <summary>An iPad for tests: answers as Natives/pclink does, from a folder with one subfolder for every version.</summary>
public sealed class FakePad
{
    static readonly Dictionary<string, string> Folders = new() { ["mods"] = "mods", ["resourcepacks"] = "resourcepacks", ["shaderpacks"] = "shaderpacks", ["shot"] = "screenshots", ["world"] = "saves" };
    readonly string _root;
    readonly string? _video;
    readonly Action<string>? _show;
    readonly Dictionary<Guid, byte[]> _keys = [];
    readonly Dictionary<Guid, (string Name, long Seen)> _names = [];
    readonly HashSet<Guid> _blocked = [];
    readonly List<SecureLink> _links = [];
    bool _day;
    int _measured = 6;
    readonly Guid _me = new("11111111-2222-3333-4444-555555555555");
    public string? Typed;
    public readonly List<byte> Got = [];
    public int Port { get; }
    string? _game = "Minecraft Legends";

    public FakePad(int port, string root, string? video, Action<string>? show)
    {
        (_root, _video, _show) = (root, video, show);
        var listener = new TcpListener(show is null ? IPAddress.Loopback : IPAddress.Loopback, port);
        listener.Start();
        Port = ((IPEndPoint)listener.LocalEndpoint).Port;
        string keys = Path.Combine(root, "keys");
        if (show is not null)
        {
            // Something to look at
            (_names[Guid.NewGuid()], _names[Guid.NewGuid()]) = (("LAPTOP-LENA", Unix(DateTime.UtcNow.AddHours(-3))), ("Living room PC", Unix(DateTime.UtcNow.AddDays(-2))));
            Guid stranger = Guid.NewGuid();
            _names[stranger] = ("DESKTOP-7QK2", Unix(DateTime.UtcNow.AddDays(-4)));
            _blocked.Add(stranger);
        }
        if (show is not null && File.Exists(keys)) foreach (string line in File.ReadAllLines(keys)) _keys[Guid.Parse(line.Split(' ')[0])] = Convert.FromHexString(line.Split(' ')[1]);
        new Thread(() => { while (true) { Socket s = listener.AcceptSocket(); new Thread(() => Serve(s)) { IsBackground = true }.Start(); } }) { IsBackground = true }.Start();
    }

    public static string MakeFiles(string root)
    {
        string world = Path.Combine(root, "one", "saves", "Über den Wolken");
        foreach (string d in new[] { Path.Combine(world, "region"), Path.Combine(root, "one", "mods"), Path.Combine(root, "one", "screenshots"), Path.Combine(root, "two") }) Directory.CreateDirectory(d);
        File.WriteAllText(Path.Combine(world, "level.dat"), "level");
        File.WriteAllText(Path.Combine(world, "session.lock"), "x");
        byte[] region = new byte[400_000];
        new Random(5).NextBytes(region);
        File.WriteAllBytes(Path.Combine(world, "region", "r.0.0.mca"), region);
        File.WriteAllText(Path.Combine(world, "icon.txt"), "i");
        File.WriteAllBytes(Path.Combine(root, "one", "mods", "fabric-api.jar"), new byte[1000]);
        File.WriteAllBytes(Path.Combine(root, "one", "screenshots", "2026-12-23_18.00.00.png"), Picture(600, 400));
        return root;
    }

    // A real PNG: the iPad makes it smaller
    static byte[] Picture(int width, int height)
    {
        using var rows = new MemoryStream();
        using (var z = new ZLibStream(rows, CompressionLevel.Optimal, true))
            for (int y = 0; y < height; y++) { z.WriteByte(0); for (int x = 0; x < width; x++) z.Write([(byte)x, (byte)y, (byte)(x ^ y)]); }
        using var png = new MemoryStream();
        png.Write([137, 80, 78, 71, 13, 10, 26, 10]);
        void Piece(string name, byte[] data)
        {
            byte[] all = [.. Encoding.ASCII.GetBytes(name), .. data], number = new byte[4];
            BinaryPrimitives.WriteInt32BigEndian(number, data.Length);
            png.Write(number);
            png.Write(all);
            uint crc = uint.MaxValue;
            foreach (byte b in all) { crc ^= b; for (int i = 0; i < 8; i++) crc = (crc >> 1) ^ (0xEDB88320 & (uint)-(int)(crc & 1)); }
            BinaryPrimitives.WriteUInt32BigEndian(number, ~crc);
            png.Write(number);
        }
        byte[] head = new byte[13];
        BinaryPrimitives.WriteInt32BigEndian(head, width);
        BinaryPrimitives.WriteInt32BigEndian(head.AsSpan(4), height);
        (head[8], head[9]) = (8, 2);
        Piece("IHDR", head);
        Piece("IDAT", rows.ToArray());
        Piece("IEND", []);
        return png.ToArray();
    }

    static string Safe(string? name) => string.IsNullOrEmpty(name) || name is "." or ".." || name.IndexOfAny(['/', '\\', '\0']) >= 0 ? throw new PadException("This name is not allowed.") : name;
    static long Unix(DateTime t) => new DateTimeOffset(t).ToUnixTimeSeconds();

    void Serve(Socket socket)
    {
        try
        {
            using SecureLink link = SecureLink.Accept(socket, _me, id => { lock (_keys) return _keys.GetValueOrDefault(id); }, out bool pairing);
            link.Patience = 0;
            if (pairing) { Pair(link); return; }
            lock (_keys) _links.Add(link);
            while (true)
            {
                link.Receive(out ReadOnlyMemory<byte> data);
                lock (_keys) if (!_keys.ContainsKey(link.Peer)) return;
                try { if (!Answer(link, JsonNode.Parse(data.Span)!)) return; }
                catch (PadException e) { link.Send(Kind.Error, Encoding.UTF8.GetBytes(e.Message)); }
            }
        }
        catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException or OperationCanceledException) { }
    }

    void Pair(SecureLink link)
    {
        link.Receive(out ReadOnlyMemory<byte> asked);
        string name = (string?)JsonNode.Parse(asked.Span)!["name"] ?? "PC";
        lock (_keys) if (_blocked.Contains(link.Peer)) { link.Send(Kind.Error, "This iPad has blocked your PC."u8); return; }
        _show?.Invoke(link.Code);
        for (int i = 0; Typed is null && _show is null && i < 100; i++) Thread.Sleep(20);
        if (_show is not null) Thread.Sleep(6000); // as if somebody typed it
        string? typed = Typed ?? (_show is null ? null : link.Code);
        Typed = null;
        if (typed != link.Code) { link.Send(Kind.Error, "The code was not right."u8); return; }
        lock (_keys) { _keys[link.Peer] = link.PairKey; _names[link.Peer] = (name, Unix(DateTime.UtcNow)); }
        if (_show is not null) File.AppendAllText(Path.Combine(_root, "keys"), $"{link.Peer} {Convert.ToHexString(link.PairKey)}\n");
        Json(link, new JsonObject());
        try { link.Receive(out _); } catch (IOException) { }
    }

    static void Json(SecureLink link, JsonNode node) => link.Send(Kind.Json, Encoding.UTF8.GetBytes(node.ToJsonString()));

    string Home(JsonNode ask)
    {
        string home = Path.Combine(_root, Safe((string?)ask["instance"]));
        return Directory.Exists(home) ? home : throw new PadException("This version is not on the iPad any more.");
    }

    static long Size(string folder) => new DirectoryInfo(folder).EnumerateFiles("*", SearchOption.AllDirectories).Where(f => f.Name != "session.lock").Sum(f => f.Length);

    bool Answer(SecureLink link, JsonNode ask)
    {
        string kind = (string?)ask["kind"] ?? "", file = (string?)ask["file"] ?? "";
        switch ((string?)ask["do"])
        {
            case "hello": lock (_keys) _names[link.Peer] = ((string?)ask["name"] ?? "PC", Unix(DateTime.UtcNow)); Json(link, new JsonObject()); break;
            case "pcs":
                lock (_keys) Json(link, new JsonObject { ["day"] = _day, ["pcs"] = new JsonArray([.. _names.OrderByDescending(n => n.Value.Seen).Select(n => (JsonNode)new JsonObject
                { ["id"] = n.Key.ToString("N"), ["name"] = n.Value.Name, ["seen"] = n.Value.Seen, ["me"] = n.Key == link.Peer, ["on"] = !_blocked.Contains(n.Key) && _links.Any(l => l.Peer == n.Key), ["blocked"] = _blocked.Contains(n.Key) })]) });
                break;
            case "forget": case "block": case "unblock":
                Guid who = ask["id"] is { } id ? Guid.ParseExact((string)id!, "N") : link.Peer;
                if ((string)ask["do"]! == "block" && who == link.Peer) throw new PadException("A PC cannot block itself.");
                lock (_keys)
                {
                    _keys.Remove(who);
                    if ((string)ask["do"]! == "block") _blocked.Add(who); else { _blocked.Remove(who); _names.Remove(who); }
                }
                Json(link, new JsonObject());
                lock (_keys) { foreach (SecureLink l in _links.Where(l => l.Peer == who)) l.Dispose(); _links.RemoveAll(l => l.Peer == who); }
                break;
            case "log": link.Send(Kind.Bytes, Encoding.UTF8.GetBytes((bool)ask["before"]! ? "the time before\n" : "Crystall 1.0\nstarting --accessToken eyJhbGciOiJIUzI1NiJ9.abcdefghijklmnop\nüber\n")); break;
            case "day": _day = (bool)ask["on"]!; Json(link, new JsonObject()); break;
            case "state":
                Json(link, new JsonObject { ["name"] = "iPad Air", ["model"] = "iPad13,16", ["version"] = "1.0", ["battery"] = 82, ["charging"] = false, ["free"] = 81_300_000_000, ["game"] = _game, ["streamable"] = _game is not null, ["java"] = false });
                break;
            case "library":
                Json(link, new JsonObject
                {
                    ["instances"] = new JsonArray([.. Directory.GetDirectories(_root).Order().Select(d => (JsonNode)new JsonObject
                    {
                        ["key"] = Path.GetFileName(d), ["name"] = Path.GetFileName(d), ["version"] = Path.GetFileName(d).StartsWith("Fabric") ? "fabric-loader-0.18.1-1.21.11" : "1.21.11", ["folder"] = Path.GetFileName(d),
                        ["worlds"] = Count(Path.Combine(d, "saves")), ["mods"] = Count(Path.Combine(d, "mods")),
                    })]),
                    ["games"] = new JsonArray([.. new[] { "Minecraft Legends", "Minecraft Dungeons", "Minecraft Dungeons II" }.Select(t => (JsonNode)new JsonObject { ["id"] = t.ToLowerInvariant().Replace(' ', '-'), ["title"] = t, ["steam"] = "1928870" })]),
                });
                break;
            case "worlds":
                string saves = Path.Combine(Home(ask), "saves");
                Json(link, new JsonArray([.. (Directory.Exists(saves) ? Directory.GetDirectories(saves) : []).Where(d => File.Exists(Path.Combine(d, "level.dat"))).Select(d => (JsonNode)new JsonObject
                { ["folder"] = Path.GetFileName(d), ["name"] = Path.GetFileName(d), ["date"] = Unix(File.GetLastWriteTimeUtc(Path.Combine(d, "level.dat"))), ["size"] = Size(d) })]));
                break;
            case "shots":
                Json(link, new JsonArray([.. Directory.GetDirectories(_root).Order().SelectMany(d => Directory.Exists(Path.Combine(d, "screenshots")) ? Directory.GetFiles(Path.Combine(d, "screenshots")) : [])
                    .OrderByDescending(File.GetLastWriteTimeUtc).Select(f => (JsonNode)new JsonObject { ["instance"] = Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(f))!), ["file"] = Path.GetFileName(f), ["date"] = Unix(File.GetLastWriteTimeUtc(f)), ["size"] = new FileInfo(f).Length })]));
                break;
            case "list":
                string folder = Path.Combine(Home(ask), Folders[kind]);
                Json(link, new JsonArray([.. (Directory.Exists(folder) ? Directory.GetFiles(folder) : []).Order().Select(f => (JsonNode)new JsonObject
                { ["file"] = f.EndsWith(".disabled") ? Path.GetFileName(f)[..^9] : Path.GetFileName(f), ["size"] = new FileInfo(f).Length, ["on"] = !f.EndsWith(".disabled") })]));
                break;
            case "picture":
                string home = Home(ask);
                string? path = kind switch { "world" => Path.Combine(home, "saves", Safe(file), "icon.png"), "shot" => Path.Combine(home, "screenshots", Safe(file)), _ => Path.Combine(home, "icon.png") };
                link.Send(Kind.Bytes, File.Exists(path) ? File.ReadAllBytes(path) : []);
                break;
            case "switch":
                string at = Path.Combine(Home(ask), Folders[kind], Safe(file));
                if ((bool)ask["on"]!) File.Move(at + ".disabled", at); else File.Move(at, at + ".disabled");
                Json(link, new JsonObject());
                break;
            case "remove":
                string gone = Path.Combine(Home(ask), Folders[kind], Safe(file));
                if (File.Exists(gone)) File.Delete(gone); else if (File.Exists(gone + ".disabled")) File.Delete(gone + ".disabled"); else throw new PadException("This file is not there any more.");
                Json(link, new JsonObject());
                break;
            case "play":
                if (ask["game"] is { } game) _game = Encoding.UTF8.GetString(Encoding.UTF8.GetBytes((string)game!)).Replace('-', ' '); else { Home(ask); }
                Json(link, new JsonObject());
                break;
            case "get": Get(link, ask, kind, file); return false;
            case "put": Put(link, ask, kind, file); return false;
            case "stream": Stream(link, ask); return false;
            case "benchmark":
                if (ask["tests"] is JsonArray tests) { if (tests.Count == 0) throw new PadException("Nothing was chosen."); _measured = 0; Json(link, new JsonObject()); break; }
                // Every question brings the next result
                string[] names = ["Your settings", "Fast", "Balanced", "Beautiful", "MakeUp Ultra Fast", "Photon"];
                double[] fps = [47, 60, 55, 38, 41, 22];
                int done = Math.Min(_measured++, names.Length);
                JsonObject Test(int i) => new() { ["id"] = names[i].ToLowerInvariant(), ["name"] = names[i] };
                Json(link, new JsonObject
                {
                    ["profile"] = "Fabric 1.21.11", ["playing"] = done < names.Length, ["settings"] = new JsonArray(Test(1), Test(2), Test(3)), ["packs"] = new JsonArray(Test(4), Test(5)),
                    ["report"] = new JsonObject
                    {
                        ["minecraft"] = "1.21.11", ["date"] = Unix(DateTime.UtcNow) * 1000, ["done"] = done == names.Length, ["running"] = done < names.Length ? names[done].ToLowerInvariant() : null,
                        ["results"] = new JsonArray([.. Enumerable.Range(0, done).Select(i => { JsonObject r = Test(i); (r["fps"], r["low"], r["limit"], r["heat"]) = (fps[i], fps[i] * 0.6, 60, i == 5 ? 2 : 1); return (JsonNode)r; })]),
                    },
                });
                break;
            default: throw new PadException("This Crystall cannot do that.");
        }
        return true;
    }
    static int Count(string d) => Directory.Exists(d) ? Directory.GetFileSystemEntries(d).Length : 0;

    void Get(SecureLink link, JsonNode ask, string kind, string file)
    {
        string path = Path.Combine(Home(ask), Folders[kind], Safe(file));
        if (!Path.Exists(path)) throw new PadException("This is not there any more.");
        string[] files = kind == "world" ? [.. Directory.GetFiles(path, "*", SearchOption.AllDirectories).Where(f => Path.GetFileName(f) != "session.lock")] : [path];
        Json(link, new JsonObject { ["path"] = file, ["size"] = files.Sum(f => new FileInfo(f).Length) });
        byte[] buffer = new byte[256 << 10];
        foreach (string f in files)
        {
            using FileStream s = File.OpenRead(f);
            Json(link, new JsonObject { ["path"] = kind == "world" ? Path.GetRelativePath(path, f).Replace('\\', '/') : file, ["size"] = s.Length });
            for (int n; (n = s.Read(buffer)) > 0;) link.Send(Kind.Bytes, buffer.AsSpan(0, n));
        }
        link.Send(Kind.End, []);
        try { link.Receive(out _); } catch (IOException) { }
    }

    void Put(SecureLink link, JsonNode ask, string kind, string file)
    {
        string folder = Path.Combine(Home(ask), Folders[kind]), name = Safe(file), part = Path.Combine(folder, ".crystall-in-" + Guid.NewGuid());
        Directory.CreateDirectory(part);
        try
        {
            Json(link, new JsonObject());
            while (link.Receive(out ReadOnlyMemory<byte> data) is Kind.Json)
            {
                JsonNode head = JsonNode.Parse(data.Span)!;
                string to = (string)head["path"]!;
                foreach (string piece in to.Split('/')) Safe(piece);
                to = Path.Combine(part, to);
                Directory.CreateDirectory(Path.GetDirectoryName(to)!);
                using FileStream s = File.Create(to);
                for (long left = (long)head["size"]!; left > 0; left -= data.Length) { link.Receive(out data); s.Write(data.Span); }
            }
            if (kind == "world")
            {
                string free = name;
                for (int i = 2; Path.Exists(Path.Combine(folder, free)); i++) free = $"{name} ({i})";
                Directory.Move(part, Path.Combine(folder, free));
                name = free;
            }
            else File.Move(Path.Combine(part, name), Path.Combine(folder, name), true);
            Json(link, new JsonObject { ["path"] = name, ["size"] = 0 });
        }
        catch (PadException e) { Directory.Delete(part, true); link.Send(Kind.Error, Encoding.UTF8.GetBytes(e.Message)); }
        finally { if (Directory.Exists(part)) Directory.Delete(part, true); }
        try { link.Receive(out _); } catch (IOException) { }
    }

    static List<(byte[] Data, bool Key)> Split(byte[] h264)
    {
        var all = new List<(byte[], bool)>();
        int start = 0;
        bool picture = false, key = false;
        for (int i = 0; i + 4 < h264.Length; i++)
        {
            // The mark before each part has two or three zeros
            if (h264[i] != 0 || h264[i + 1] != 0 || h264[i + 2] != 1) continue;
            int type = h264[i + 3] & 31, at = i > 0 && h264[i - 1] == 0 ? i - 1 : i;
            bool first = type is 7 or 9 || type is 1 or 5 && (h264[i + 4] & 0x80) != 0;
            if (first && picture) { all.Add((h264[start..at], key)); (start, picture, key) = (at, false, false); }
            if (type is 1 or 5) picture = true;
            if (type == 5) key = true;
        }
        all.Add((h264[start..], key));
        return all;
    }

    void Stream(SecureLink link, JsonNode ask)
    {
        if (_game is null) throw new PadException("No game is running on the iPad.");
        Json(link, new JsonObject());
        List<(byte[] Data, bool Key)> pictures = _video is null ? [.. Enumerable.Range(0, 100).Select(i => (new byte[9000], i == 0))] : Split(File.ReadAllBytes(_video));
        bool over = false, wanted = false;
        var input = new Thread(() =>
        {
            try
            {
                while (link.Receive(out ReadOnlyMemory<byte> data) == Kind.Input)
                {
                    byte[] m = data.ToArray();
                    if (m[0] == 7) { byte[] pong = new byte[16]; m.AsSpan(1, 8).CopyTo(pong); BinaryPrimitives.WriteInt64BigEndian(pong.AsSpan(8), PadStream.Now + 5_000_000); link.Send(Kind.Pong, pong); }
                    else if (m[0] == 6) wanted = true;
                    else if (_show is null) Got.Add(m[0]);
                    else if (m[0] is not 3 and not 2) Console.WriteLine("input " + Convert.ToHexString(m));
                }
            }
            catch (IOException) { }
            over = true;
        });
        input.Start();
        long start = PadStream.Now, soundAt = 0;
        double phase = 0;
        for (int i = 0, n = 0; !over; i++, n++)
        {
            if (wanted) { wanted = false; n = 0; }
            var (data, key) = pictures[n % pictures.Count];
            byte[] m = new byte[9 + data.Length];
            m[0] = (byte)(key ? 1 : 0);
            BinaryPrimitives.WriteInt64BigEndian(m.AsSpan(1), PadStream.Now + 5_000_000);
            data.CopyTo(m, 9);
            try
            {
                link.Send(Kind.Video, m);
                if (i % 6 == 0) { byte[] p = new byte[9]; p[0] = 1; BinaryPrimitives.WriteSingleBigEndian(p.AsSpan(1), 0.5f); BinaryPrimitives.WriteSingleBigEndian(p.AsSpan(5), 0.5f); link.Send(Kind.Pointer, p); }
                for (long due = (PadStream.Now - start) * 48 / 1000; soundAt + 480 <= due + 960; soundAt += 480)
                {
                    byte[] pcm = new byte[1920];
                    for (int s = 0; s < 480; s++, phase += 2 * Math.PI * 220 / 48000)
                    {
                        short v = (short)(Math.Sin(phase) * 900);
                        BinaryPrimitives.WriteInt16LittleEndian(pcm.AsSpan(s * 4), v);
                        BinaryPrimitives.WriteInt16LittleEndian(pcm.AsSpan(s * 4 + 2), v);
                    }
                    link.Send(Kind.Audio, pcm);
                }
            }
            catch (Exception e) when (e is IOException or SocketException or ObjectDisposedException) { break; }
            long next = start + (i + 1) * 1_000_000L / 60 - PadStream.Now;
            if (next > 1000) Thread.Sleep((int)(next / 1000));
        }
    }
}
