using System.Collections.Concurrent;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Crystall.Link.Launcher;

/// <summary>A version Mojang offers. Kind: release, snapshot, old_beta or old_alpha.</summary>
public sealed record MinecraftVersion(string Id, string Kind, DateTimeOffset Day, string Url, string Sha1)
{
    public override string ToString() => Id;
}

/// <summary>One file to have. Size -1 or no Sha1: not known.</summary>
public sealed record Need(string Path, string Url, string? Sha1, long Size);

/// <summary>What the player sees while files come in.</summary>
public sealed record Step(string What, double Part);

/// <summary>Everything to start one version with, all of it on the disk.</summary>
public sealed record ReadyGame(JsonObject About, string Java, string Natives, List<string> ClassPath, string Assets, string AssetsId, string? Logging);

/// <summary>
/// Minecraft's own files, straight from Mojang and Fabric: versions, libraries, assets and Java, each checked against its checksum.
/// They lie in one folder and are shared by all versions; what belongs to the player is in instances (Instances.cs).
/// </summary>
public sealed class GameFiles(HttpClient web, string root)
{
    const string Versions = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json", Fabric = "https://meta.fabricmc.net/v2/versions/loader/",
        Javas = "https://piston-meta.mojang.com/v1/products/java-runtime/2ec0cc96c44e5a76b9c8b7c39df7210883d12871/all.json", Objects = "https://resources.download.minecraft.net/";

    public string Root => root;
    string In(params string[] parts) => Path.Combine([root, .. parts]);

    // ---- lists ----

    /// <summary>All versions, the newest first. Without internet those of the last time.</summary>
    public async Task<List<MinecraftVersion>> VersionsAsync(CancellationToken cancel = default)
    {
        JsonObject all = await KeptAsync(Versions, In("versions", "all.json"), cancel).ConfigureAwait(false);
        return [.. all["versions"]!.AsArray().Select(v => new MinecraftVersion(Text(v, "id"), Text(v, "type"), DateTimeOffset.Parse(Text(v, "releaseTime"), System.Globalization.CultureInfo.InvariantCulture), Text(v, "url"), Text(v, "sha1")))];
    }

    /// <summary>The newest Fabric that is not a test version; null: there is none for this Minecraft.</summary>
    public async Task<string?> FabricAsync(string minecraft, CancellationToken cancel = default)
    {
        using HttpResponseMessage answer = await web.GetAsync(Fabric + Uri.EscapeDataString(minecraft), cancel).ConfigureAwait(false);
        if (answer.StatusCode is System.Net.HttpStatusCode.NotFound or System.Net.HttpStatusCode.BadRequest) return null;
        answer.EnsureSuccessStatusCode();
        JsonArray all = JsonNode.Parse(await answer.Content.ReadAsStringAsync(cancel).ConfigureAwait(false)) as JsonArray ?? [];
        JsonNode? one = all.FirstOrDefault(l => l?["loader"]?["stable"] is JsonValue s && s.TryGetValue(out bool stable) && stable) ?? all.FirstOrDefault();
        return Text(one?["loader"], "version") is { Length: > 0 } version ? version : null;
    }

    // ---- getting a version ready ----

    /// <summary>What a version consists of.</summary>
    sealed record Plan(JsonObject About, string Id, List<Need> Needs, List<Need> Path, List<Need> Natives, Need Client, string? Logging, string AssetsId, JsonObject Index, List<(string Name, string Hash, long Size)> Objects, string Component, string Java, List<string> Runnable);

    async Task<Plan> PlanAsync(string minecraft, string? fabric, CancellationToken cancel)
    {
        JsonObject about = await AboutAsync(minecraft, fabric, cancel).ConfigureAwait(false);
        string id = Text(about, "id");

        var needs = new List<Need>();
        List<Need> path = Libraries(about, In("libraries"), out List<Need> natives);
        needs.AddRange(path);
        needs.AddRange(natives);
        var client = new Need(In("versions", minecraft, minecraft + ".jar"), Text(about["downloads"]?["client"], "url"), Text(about["downloads"]?["client"], "sha1"), Size(about["downloads"]?["client"]));
        if (client.Url.Length == 0) throw new LauncherException($"Mojang has no game file for {minecraft}.");
        needs.Add(client);

        string? logging = null;
        if (about["logging"]?["client"] is JsonObject log && log["file"] is JsonObject file)
        {
            string to = In("assets", "log_configs", Safe(Text(file, "id")));
            needs.Add(new(to, Text(file, "url"), Text(file, "sha1"), Size(file)));
            // This argument also closes the hole in Log4j (2021) of 1.7 to 1.18
            logging = Text(log, "argument").Replace("${path}", to);
        }

        string assetsId = Text(about["assetIndex"], "id");
        JsonObject index = await CheckedAsync(Text(about["assetIndex"], "url"), In("assets", "indexes", Safe(assetsId) + ".json"), Text(about["assetIndex"], "sha1"), cancel).ConfigureAwait(false);
        List<(string Name, string Hash, long Size)> objects = [.. index["objects"]!.AsObject().Select(o => (o.Key, Text(o.Value, "hash"), Size(o.Value)))];
        foreach (var (_, hash, size) in objects.DistinctBy(o => o.Hash))
        {
            if (hash.Length != 40 || !hash.All(char.IsAsciiHexDigit)) throw Strange("Mojang's list of sounds and languages");
            needs.Add(new(In("assets", "objects", hash[..2], hash), $"{Objects}{hash[..2]}/{hash}", hash, size));
        }

        string component = Text(about["javaVersion"], "component") is { Length: > 0 } named ? named : "jre-legacy";
        (string java, List<Need> javaNeeds, List<string> runnable) = await JavaAsync(Safe(component), cancel).ConfigureAwait(false);
        needs.AddRange(javaNeeds);
        return new(about, id, needs, path, natives, client, logging, assetsId, index, objects, component, java, runnable);
    }

    /// <summary>Gets whatever is missing. <paramref name="whole"/>: also reads every file that is there and gets broken ones again.</summary>
    public async Task<ReadyGame> GetAsync(string minecraft, string? fabric, bool whole, IProgress<Step>? progress = null, CancellationToken cancel = default)
    {
        progress?.Report(new("Looking what is needed", 0));
        var (about, id, needs, path, natives, client, logging, assetsId, index, objects, _, java, runnable) = await PlanAsync(minecraft, fabric, cancel).ConfigureAwait(false);

        await FetchAsync(needs, whole, id, progress, cancel).ConfigureAwait(false);
        if (!OperatingSystem.IsWindows()) foreach (string one in runnable) File.SetUnixFileMode(one, File.GetUnixFileMode(one) | UnixFileMode.UserExecute);

        // Up to 1.18 the natives come packed; newer versions unpack them on their own
        string nativesFolder = In("versions", id, "natives");
        Directory.CreateDirectory(nativesFolder);
        foreach (Need one in natives) Unpack(one.Path, nativesFolder);

        // Before 1.7.3 the sounds have names instead of checksums
        if (Yes(index, "virtual") || Yes(index, "map_to_resources"))
        {
            string named2 = In("assets", "virtual", Safe(assetsId));
            foreach (var (name, hash, size) in objects)
            {
                string to = Inside(named2, name);
                if (File.Exists(to) && new FileInfo(to).Length == size) continue;
                Directory.CreateDirectory(Path.GetDirectoryName(to)!);
                File.Copy(In("assets", "objects", hash[..2], hash), to, true);
            }
            about["crystallNamedAssets"] = named2;
            about["crystallAssetsInGame"] = Yes(index, "map_to_resources");
        }
        progress?.Report(new("Ready", 1));
        return new(about, java, nativesFolder, [.. path.Select(p => p.Path).Distinct(), client.Path], In("assets"), assetsId, logging);
    }

    /// <summary>Removes what none of these versions needs, and tells how many bytes that were. If one cannot be looked at, nothing is removed.</summary>
    public async Task<long> CleanAsync(IEnumerable<(string Minecraft, string? Fabric)> used, CancellationToken cancel = default)
    {
        HashSet<string> files = new(StringComparer.OrdinalIgnoreCase), versions = [], assets = [], javas = [];
        foreach (var (minecraft, fabric) in used.Distinct())
        {
            Plan plan = await PlanAsync(minecraft, fabric, cancel).ConfigureAwait(false);
            files.UnionWith(plan.Needs.Select(n => Path.GetFullPath(n.Path)));
            versions.UnionWith([minecraft, plan.Id]);
            assets.Add(plan.AssetsId);
            javas.Add(plan.Component);
        }
        return await Task.Run(() =>
        {
            long freed = 0;
            void Remove(string file) { freed += new FileInfo(file).Length; File.Delete(file); }
            void RemoveFolder(string folder) { foreach (string file in Directory.GetFiles(folder, "*", SearchOption.AllDirectories)) Remove(file); Directory.Delete(folder, true); }
            foreach (string part in new[] { In("libraries"), In("assets", "objects"), In("assets", "log_configs") })
            {
                if (!Directory.Exists(part)) continue;
                foreach (string file in Directory.GetFiles(part, "*", SearchOption.AllDirectories)) if (!files.Contains(Path.GetFullPath(file))) Remove(file);
                foreach (string folder in Directory.GetDirectories(part, "*", SearchOption.AllDirectories).OrderByDescending(f => f.Length)) if (!Directory.EnumerateFileSystemEntries(folder).Any()) Directory.Delete(folder);
            }
            foreach (var (where, keep) in new[] { (In("versions"), versions), (In("java"), javas), (In("assets", "virtual"), assets) })
                if (Directory.Exists(where)) foreach (string folder in Directory.GetDirectories(where)) if (!keep.Contains(Path.GetFileName(folder))) RemoveFolder(folder);
            if (Directory.Exists(In("assets", "indexes"))) foreach (string file in Directory.GetFiles(In("assets", "indexes"))) if (!assets.Contains(Path.GetFileNameWithoutExtension(file))) Remove(file);
            return freed;
        }, cancel).ConfigureAwait(false);
    }

    /// <summary>The version's own description, with Fabric's put over it.</summary>
    async Task<JsonObject> AboutAsync(string minecraft, string? fabric, CancellationToken cancel)
    {
        string file = In("versions", minecraft, minecraft + ".json");
        JsonObject game;
        try
        {
            MinecraftVersion one = (await VersionsAsync(cancel).ConfigureAwait(false)).FirstOrDefault(v => v.Id == minecraft) ?? throw new LauncherException($"Mojang does not offer Minecraft {minecraft}.");
            game = await CheckedAsync(one.Url, file, one.Sha1, cancel).ConfigureAwait(false);
        }
        catch (HttpRequestException) when (File.Exists(file)) { game = Read(file); }
        if (fabric is null) return game;

        string name = $"fabric-loader-{Safe(fabric)}-{minecraft}", mine = In("versions", name, name + ".json");
        JsonObject loader;
        if (File.Exists(mine)) loader = Read(mine);
        else
        {
            string text = await web.GetStringAsync($"{Fabric}{Uri.EscapeDataString(minecraft)}/{Uri.EscapeDataString(fabric)}/profile/json", cancel).ConfigureAwait(false);
            loader = Parse(text) ?? throw Strange("Fabric");
            Write(mine, text);
        }
        return Over(game, loader);
    }

    /// <summary>What a loader says goes first; a library it brings in another version replaces the game's.</summary>
    public static JsonObject Over(JsonObject game, JsonObject loader)
    {
        var both = (JsonObject)game.DeepClone();
        foreach (string one in new[] { "id", "mainClass" }) if (loader[one] is { } value) both[one] = value.DeepClone();
        foreach (string kind in new[] { "game", "jvm" })
        {
            if (loader["arguments"]?[kind] is not JsonArray { Count: > 0 } more) continue;
            if (both["arguments"] is not JsonObject arguments) both["arguments"] = arguments = [];
            if (arguments[kind] is not JsonArray have) arguments[kind] = have = [];
            foreach (JsonNode? a in more) have.Add(a?.DeepClone());
        }
        static string Which(JsonNode? l) => string.Join(':', Text(l, "name").Split(':') is { Length: >= 3 } p ? [p[0], p[1], .. p.Skip(3)] : [Text(l, "name")]);
        var libraries = new JsonArray();
        HashSet<string> there = [];
        foreach (JsonNode? l in loader["libraries"]?.AsArray() ?? []) { there.Add(Which(l)); libraries.Add(l?.DeepClone()); }
        foreach (JsonNode? l in game["libraries"]?.AsArray() ?? []) if (!there.Contains(Which(l))) libraries.Add(l?.DeepClone());
        both["libraries"] = libraries;
        return both;
    }

    // ---- rules and libraries ----

    static string System1 => OperatingSystem.IsWindows() ? "windows" : OperatingSystem.IsMacOS() ? "osx" : "linux";
    static string Processor => global::System.Runtime.InteropServices.RuntimeInformation.OSArchitecture switch
    {
        global::System.Runtime.InteropServices.Architecture.X86 => "x86",
        global::System.Runtime.InteropServices.Architecture.Arm64 => "arm64",
        _ => "x86_64",
    };

    /// <summary>Whether Mojang's rules let something in on this computer. Features (demo, quick play, own size) are only on if given.</summary>
    public static bool Allowed(JsonNode? of, IReadOnlySet<string>? features = null)
    {
        if (of?["rules"] is not JsonArray rules || rules.Count == 0) return true;
        bool yes = false;
        foreach (JsonNode? rule in rules)
        {
            bool fits = true;
            if (rule?["os"] is JsonObject os)
            {
                if (Text(os, "name") is { Length: > 0 } name && name != System1) fits = false;
                if (Text(os, "arch") is { Length: > 0 } arch && arch != Processor) fits = false;
                if (Text(os, "version") is { Length: > 0 } version && !global::System.Text.RegularExpressions.Regex.IsMatch(Environment.OSVersion.Version.ToString(), version, global::System.Text.RegularExpressions.RegexOptions.None, TimeSpan.FromSeconds(1))) fits = false;
            }
            if (rule?["features"] is JsonObject wanted)
                foreach (var (feature, value) in wanted) if ((features?.Contains(feature) ?? false) != (value is JsonValue v && v.TryGetValue(out bool on) && on)) fits = false;
            if (fits) yes = Text(rule, "action") == "allow";
        }
        return yes;
    }

    /// <summary>"a.b:c:1:d@zip" is a/b/c/1/c-1-d.zip.</summary>
    public static string MavenPath(string name)
    {
        string end = "jar";
        if (name.IndexOf('@') is var at and > 0) { end = name[(at + 1)..]; name = name[..at]; }
        string[] p = name.Split(':');
        if (p.Length < 3 || p.Any(x => x.Length == 0 || x.Contains("..") || x.Contains('/') || x.Contains('\\'))) throw Strange("a library's name");
        return $"{p[0].Replace('.', '/')}/{p[1]}/{p[2]}/{p[1]}-{p[2]}{string.Concat(p.Skip(3).Select(c => "-" + c))}.{end}";
    }

    static List<Need> Libraries(JsonObject about, string folder, out List<Need> natives)
    {
        var path = new List<Need>();
        natives = [];
        foreach (JsonNode? library in about["libraries"]?.AsArray() ?? [])
        {
            if (!Allowed(library)) continue;
            string name = Text(library, "name");
            JsonNode? downloads = library!["downloads"];
            if (downloads?["artifact"] is JsonObject one && Text(one, "url").Length > 0)
                path.Add(new(Inside(folder, Text(one, "path") is { Length: > 0 } p ? p : MavenPath(name)), Text(one, "url"), Text(one, "sha1"), Size(one)));
            else if (downloads is null && library["natives"] is null) // Fabric's way
            {
                string place = MavenPath(name), from = Text(library, "url") is { Length: > 0 } u ? u : "https://libraries.minecraft.net/";
                path.Add(new(Inside(folder, place), from.TrimEnd('/') + "/" + place, Text(library, "sha1") is { Length: 40 } sum ? sum : null, Size(library)));
            }
            if (Text(library["natives"], System1) is { Length: > 0 } which && downloads?["classifiers"]?[which.Replace("${arch}", Environment.Is64BitOperatingSystem ? "64" : "32")] is JsonObject packed)
                natives.Add(new(Inside(folder, Text(packed, "path")), Text(packed, "url"), Text(packed, "sha1"), Size(packed)));
        }
        return path;
    }

    static void Unpack(string jar, string to)
    {
        using ZipArchive zip = ZipFile.OpenRead(jar);
        foreach (ZipArchiveEntry one in zip.Entries)
        {
            // Only the libraries themselves, never a folder of the archive's choice
            if (Path.GetExtension(one.Name).ToLowerInvariant() is not (".dll" or ".so" or ".dylib" or ".jnilib")) continue;
            string file = Path.Combine(to, one.Name);
            if (File.Exists(file) && new FileInfo(file).Length == one.Length) continue;
            try { one.ExtractToFile(file, true); }
            catch (IOException) when (File.Exists(file)) { } // another game is using it
        }
    }

    // ---- Java ----

    async Task<(string Java, List<Need> Needs, List<string> Runnable)> JavaAsync(string component, CancellationToken cancel)
    {
        string arm = Processor == "arm64" ? "-arm64" : "", place = OperatingSystem.IsWindows() ? arm.Length > 0 ? "windows-arm64" : Environment.Is64BitOperatingSystem ? "windows-x64" : "windows-x86" : OperatingSystem.IsMacOS() ? "mac-os" + arm : "linux";
        JsonObject all = await KeptAsync(Javas, In("java", "all.json"), cancel).ConfigureAwait(false);
        JsonNode? one = (all[place]?[component] as JsonArray)?.FirstOrDefault();
        // Windows on ARM and Macs run the other kind, too
        if (one is null && arm.Length > 0) { place = OperatingSystem.IsWindows() ? "windows-x64" : "mac-os"; one = (all[place]?[component] as JsonArray)?.FirstOrDefault(); }
        if (one is null) throw new LauncherException("Mojang offers no Java for this version on this computer.");
        string folder = In("java", component, place);
        JsonObject files = await CheckedAsync(Text(one["manifest"], "url"), In("java", component, place + ".json"), Text(one["manifest"], "sha1"), cancel).ConfigureAwait(false);
        var needs = new List<Need>();
        var runnable = new List<string>();
        foreach (var (name, about) in files["files"]!.AsObject())
        {
            string to = Inside(folder, name);
            if (Text(about, "type") == "directory") Directory.CreateDirectory(to);
            if (Text(about, "type") != "file") continue;
            JsonNode? raw = about!["downloads"]?["raw"];
            needs.Add(new(to, Text(raw, "url"), Text(raw, "sha1"), Size(raw)));
            if (Yes(about, "executable")) runnable.Add(to);
        }
        string java = OperatingSystem.IsWindows() ? Path.Combine(folder, "bin", "javaw.exe") : OperatingSystem.IsMacOS() ? Path.Combine(folder, "jre.bundle", "Contents", "Home", "bin", "java") : Path.Combine(folder, "bin", "java");
        return (java, needs, runnable);
    }

    // ---- downloading ----

    static readonly HashSet<string> Trusted = ["libraries.minecraft.net", "piston-data.mojang.com", "piston-meta.mojang.com", "launcher.mojang.com", "launchermeta.mojang.com", "resources.download.minecraft.net", "maven.fabricmc.net"];

    async Task FetchAsync(List<Need> needs, bool whole, string name, IProgress<Step>? progress, CancellationToken cancel)
    {
        var missing = new ConcurrentBag<Need>();
        await Parallel.ForEachAsync(needs.DistinctBy(n => n.Path), new ParallelOptions { MaxDegreeOfParallelism = Environment.ProcessorCount, CancellationToken = cancel }, async (need, c) =>
        {
            var there = new FileInfo(need.Path);
            if (!there.Exists || need.Size >= 0 && there.Length != need.Size || whole && need.Sha1 is { Length: 40 } && !await RightAsync(need.Path, need.Sha1, c).ConfigureAwait(false)) missing.Add(need);
        }).ConfigureAwait(false);
        if (missing.IsEmpty) return;

        long all = missing.Sum(n => Math.Max(n.Size, 20_000)), done = 0;
        long shown = 0;
        void Tell(long more)
        {
            long now = Interlocked.Add(ref done, more), time = Environment.TickCount64, last = Interlocked.Read(ref shown);
            if (time - last > 80 && Interlocked.CompareExchange(ref shown, time, last) == last) progress?.Report(new($"Getting {name}, {Math.Min(now, all) / 1e6:0} of {all / 1e6:0} MB", Math.Min(1, (double)now / all)));
        }
        await Parallel.ForEachAsync(missing.OrderByDescending(n => n.Size), new ParallelOptions { MaxDegreeOfParallelism = 16, CancellationToken = cancel }, async (need, c) =>
        {
            for (int again = 1; ; again++)
            {
                long mine = 0;
                try { await OneAsync(need, n => { mine += n; Tell(n); }, c).ConfigureAwait(false); break; }
                catch (Exception e) when (again < 4 && !c.IsCancellationRequested && e is (HttpRequestException or IOException or InvalidDataException or OperationCanceledException))
                {
                    Tell(-mine);
                    await Task.Delay(400 * again * again, c).ConfigureAwait(false);
                }
            }
        }).ConfigureAwait(false);
    }

    async Task OneAsync(Need need, Action<long> got, CancellationToken stop)
    {
        // One that stands still for half a minute is started again
        using var idle = CancellationTokenSource.CreateLinkedTokenSource(stop);
        idle.CancelAfter(30_000);
        CancellationToken cancel = idle.Token;
        if (!Uri.TryCreate(need.Url, UriKind.Absolute, out Uri? from) || from.Scheme != "https" || !Trusted.Contains(from.Host)) throw new LauncherException("A file comes from a place that is not Mojang's or Fabric's: " + need.Url);
        Directory.CreateDirectory(Path.GetDirectoryName(need.Path)!);
        string part = need.Path + ".part";
        try
        {
            string? right = need.Sha1 is { Length: 40 } ? need.Sha1 : null;
            // Some of Fabric's libraries have their checksum in a file beside them
            right ??= (await web.GetStringAsync(from + ".sha1", cancel).ConfigureAwait(false)).Trim().Split(' ')[0];
            using HttpResponseMessage answer = await web.GetAsync(from, HttpCompletionOption.ResponseHeadersRead, cancel).ConfigureAwait(false);
            answer.EnsureSuccessStatusCode();
            using var check = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
            using (Stream source = await answer.Content.ReadAsStreamAsync(cancel).ConfigureAwait(false))
            using (FileStream file = File.Create(part))
            {
                byte[] buffer = new byte[64 << 10];
                for (int n; (n = await source.ReadAsync(buffer, cancel).ConfigureAwait(false)) > 0;)
                {
                    check.AppendData(buffer, 0, n);
                    await file.WriteAsync(buffer.AsMemory(0, n), cancel).ConfigureAwait(false);
                    got(n);
                    idle.CancelAfter(30_000);
                }
            }
            if (!Convert.ToHexString(check.GetHashAndReset()).Equals(right, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException(Path.GetFileName(need.Path) + " did not arrive in one piece. Try again.");
            File.Move(part, need.Path, true);
        }
        finally { File.Delete(part); }
    }

    static async Task<bool> RightAsync(string file, string sha1, CancellationToken cancel)
    {
        await using FileStream open = File.OpenRead(file);
        return Convert.ToHexString(await SHA1.HashDataAsync(open, cancel).ConfigureAwait(false)).Equals(sha1, StringComparison.OrdinalIgnoreCase);
    }

    readonly ConcurrentDictionary<string, (long At, JsonObject All)> _fresh = [];

    /// <summary>A list that changes: the newest, or without internet the one of the last time.</summary>
    async Task<JsonObject> KeptAsync(string url, string file, CancellationToken cancel)
    {
        if (_fresh.TryGetValue(url, out var there) && Environment.TickCount64 - there.At < 300_000) return there.All;
        try
        {
            string text = await web.GetStringAsync(url, cancel).ConfigureAwait(false);
            JsonObject all = Parse(text) ?? throw Strange("Mojang");
            Write(file, text);
            _fresh[url] = (Environment.TickCount64, all);
            return all;
        }
        catch (Exception e) when (e is HttpRequestException or LauncherException && File.Exists(file)) { return Read(file); }
    }

    /// <summary>A description that never changes: from the disk if it is the right one.</summary>
    async Task<JsonObject> CheckedAsync(string url, string file, string sha1, CancellationToken cancel)
    {
        if (!File.Exists(file) || !await RightAsync(file, sha1, cancel).ConfigureAwait(false)) await OneAsync(new(file, url, sha1, -1), _ => { }, cancel).ConfigureAwait(false);
        return Read(file);
    }

    // ---- small things ----

    static LauncherException Strange(string what) => new($"This program does not understand {what}. Try again later.");
    static JsonObject? Parse(string text) { try { return JsonNode.Parse(text) as JsonObject; } catch (JsonException) { return null; } }
    static JsonObject Read(string file) => Parse(File.ReadAllText(file)) ?? throw new LauncherException($"{Path.GetFileName(file)} is broken. Use “Repair” on this version.");
    static void Write(string file, string text) { Directory.CreateDirectory(Path.GetDirectoryName(file)!); string part = file + ".part"; File.WriteAllText(part, text); File.Move(part, file, true); }
    internal static string Text(JsonNode? of, string name) => of is JsonObject o && o[name] is JsonValue v && v.TryGetValue(out string? text) ? text : "";
    static long Size(JsonNode? of) => of is JsonObject o && o["size"] is JsonValue v && v.TryGetValue(out long size) ? size : -1;
    static bool Yes(JsonNode? of, string name) => of is JsonObject o && o[name] is JsonValue v && v.TryGetValue(out bool yes) && yes;
    static string Safe(string name) => name.Length is > 0 and < 100 && name.IndexOfAny(['/', '\\', ':', '*', '?', '"', '<', '>', '|', '\0']) < 0 && name is not ("." or "..") ? name : throw Strange("a name in Mojang's files");

    /// <summary>A path from a list, never outside of the folder.</summary>
    static string Inside(string folder, string path)
    {
        string whole = Path.GetFullPath(Path.Combine(folder, path)), home = Path.GetFullPath(folder) + Path.DirectorySeparatorChar;
        return whole.StartsWith(home, StringComparison.Ordinal) ? whole : throw Strange("a path in Mojang's files");
    }
}
