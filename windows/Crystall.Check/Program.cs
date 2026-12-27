// Checks the PC's side of the connection.
//   Crystall.Check                          against an iPad made of C# in this program
//   Crystall.Check pad <host> <port>        against Crystall's own code (Natives/pclink), run on a Mac by scripts/pclink_test.sh
//   Crystall.Check files <folder>          only makes the files the checks expect
//   Crystall.Check fake <port> <folder> [h264]   only the made-up iPad, to look at the app with
//   Crystall.Check minecraft <folder> <version[+fabric]…>   gets Minecraft from Mojang and starts its demo
using System.IO.Compression;
using System.Net;
using Crystall.Check;
using Crystall.Link;

if (args is ["fake", var fakePort, var fakeRoot, ..])
{
    var pad = new FakePad(int.Parse(fakePort), fakeRoot, args.Length > 3 ? args[3] : null, c => Console.WriteLine("code " + c));
    Console.WriteLine($"port {pad.Port}");
    Thread.Sleep(Timeout.Infinite);
}

if (args is ["minecraft", var gameRoot, .. var wanted]) return await MinecraftCheck.RunAsync(gameRoot, wanted);
if (args is ["files", var folder]) { FakePad.MakeFiles(folder); return 0; }

int bad = 0;
void Check(bool ok, string what) { Console.WriteLine((ok ? "ok      " : "FAILED  ") + what); if (!ok) bad++; }

MinecraftCheck.Small(Check);
string temp = Directory.CreateTempSubdirectory("crystall-check").FullName;
bool real = args is ["pad", _, _];
string host = real ? args[1] : "127.0.0.1", root = real ? Environment.GetEnvironmentVariable("PAD_ROOT")! : Path.Combine(temp, "pad");
FakePad? fake = real ? null : new FakePad(0, FakePad.MakeFiles(root), null, null);
int port = real ? int.Parse(args[2]) : fake!.Port;
Guid me = Guid.NewGuid();

// Pairing: the test's iPad types whatever stands in this file (Crystall's own code) or in Typed (the made-up one)
Task<(Guid Peer, byte[] Key)> Pair(Func<string, string> typed) => PairAs("Test PC", typed);
async Task<(Guid Peer, byte[] Key)> PairAs(string name, Func<string, string> typed) => await Pad.PairAsync(host, port, me, name, code =>
{
    if (fake is not null) fake.Typed = typed(code);
    else { File.WriteAllText(Path.Combine(root, "typed.tmp"), typed(code)); File.Move(Path.Combine(root, "typed.tmp"), Path.Combine(root, "typed"), true); }
}, default);

try { await Pair(c => c == "000000" ? "000001" : "000000"); Check(false, "a wrong code is refused"); }
catch (PadException) { Check(true, "a wrong code is refused"); }
try { using var p = new Pad(host, port, me, new byte[32], "Test PC"); await p.StateAsync(); Check(false, "an unknown PC is refused"); }
catch (LinkBrokenException) { Check(true, "an unknown PC is refused"); }
var (peer, key) = await Pair(c => c);
Check(key.Length == 32 && peer != Guid.Empty, "the right code pairs");
try { byte[] other = [.. key]; other[3] ^= 1; using var p = new Pad(host, port, me, other, "Test PC"); await p.StateAsync(); Check(false, "a wrong key is refused"); }
catch (IOException) { Check(true, "a wrong key is refused"); }

using var pad2 = new Pad(host, port, me, key, "Test PC");
PadInfo info = await pad2.StateAsync();
Check(info.Name.Length > 0 && info.Free > 0, $"state: {info}");
Library library = await pad2.LibraryAsync();
Check(library.Instances.Count == 2 && library.Games.Count == 3, $"library: {library.Instances.Count} versions, {library.Games.Count} games");
string one = library.Instances[0].Key;
List<World> worlds = await pad2.WorldsAsync(one);
Check(worlds.Count == 1 && worlds[0].Size > 300_000 && worlds[0].Folder == "Über den Wolken", $"worlds: {string.Join(", ", worlds)}");
List<Shot> shots = await pad2.ShotsAsync();
Check(shots.Count == 1 && shots[0].File == "2026-12-23_18.00.00.png", $"screenshots: {string.Join(", ", shots)}");
byte[]? small = await pad2.PictureAsync(one, "shot", shots[0].File, 200);
Check(small is { Length: > 100 }, $"small screenshot: {small?.Length} bytes");
Check(await pad2.PictureAsync(one, "shot", "none.png", 200) is null, "no picture where there is none");

string zip = Path.Combine(temp, "world.zip");
double last = 0;
await pad2.GetAsync(one, "world", worlds[0].Folder, zip, new Now(p => last = p));
using (ZipArchive z = ZipFile.OpenRead(zip))
{
    byte[] Bytes(string name) { using var m = new MemoryStream(); using Stream s = z.GetEntry(worlds[0].Folder + "/" + name)!.Open(); s.CopyTo(m); return m.ToArray(); }
    string there = Path.Combine(root, "one", "saves", worlds[0].Folder);
    Check(z.Entries.Count == 3 && Bytes("region/r.0.0.mca").AsSpan().SequenceEqual(File.ReadAllBytes(Path.Combine(there, "region", "r.0.0.mca"))), "a world comes over whole");
    Check(last > 0.999, "progress reaches the end");
}
string sent = await pad2.PutAsync(one, "world", zip);
Check(sent == worlds[0].Folder + " (2)" && (await pad2.WorldsAsync(one)).Count == 2, $"the same world goes back beside it: {sent}");
Directory.CreateDirectory(Path.Combine(temp, "folder", "Second", "region"));
File.WriteAllText(Path.Combine(temp, "folder", "Second", "level.dat"), "x");
File.WriteAllBytes(Path.Combine(temp, "folder", "Second", "region", "empty.mca"), []);
Check(await pad2.PutAsync(one, "world", Path.Combine(temp, "folder", "Second")) == "Second", "a world from a folder");

string jar = Path.Combine(temp, "sodium.jar");
File.WriteAllBytes(jar, new byte[700_000]);
await pad2.PutAsync(one, "mods", jar);
await pad2.PutAsync(one, "mods", jar);
List<AddOn> mods = await pad2.AddOnsAsync(one, "mods");
Check(mods.Count == 2 && mods.Any(m => m is { File: "sodium.jar", Size: 700_000, On: true }), $"mods: {string.Join(", ", mods)}");
await pad2.SwitchAsync(one, "mods", "sodium.jar", false);
Check((await pad2.AddOnsAsync(one, "mods")).Any(m => m is { File: "sodium.jar", On: false }), "a mod off");
await pad2.SwitchAsync(one, "mods", "sodium.jar", true);
await pad2.RemoveAsync(one, "mods", "sodium.jar");
Check((await pad2.AddOnsAsync(one, "mods")).Count == 1, "a mod removed");

foreach (string evil in new[] { "../two", "..", "a/b", "", ".", "/etc" })
{
    bool refused = false;
    try { await pad2.GetAsync(one, "world", evil, Path.Combine(temp, "evil")); } catch (PadException) { refused = true; }
    bool refused2 = false;
    try { await pad2.RemoveAsync(one, "mods", evil); } catch (PadException) { refused2 = true; }
    Check(refused && refused2, $"no way out of the folder with \"{evil}\"");
}
Directory.CreateDirectory(Path.Combine(temp, "evil"));
using (ZipArchive z = ZipFile.Open(Path.Combine(temp, "evil", "w.zip"), ZipArchiveMode.Create)) { z.CreateEntry("w/level.dat").Open().Dispose(); z.CreateEntry("w/../../../out.txt").Open().Dispose(); }
try { await pad2.PutAsync(one, "world", Path.Combine(temp, "evil", "w.zip")); Check(false, "a zip that climbs out is refused"); }
catch (PadException) { Check(!Directory.EnumerateFiles(root, "out.txt", SearchOption.AllDirectories).Any(), "a zip that climbs out is refused"); }
Check(!Directory.EnumerateFileSystemEntries(root, ".crystall-in*", SearchOption.AllDirectories).Any(), "nothing half sent stays");
BenchState bench = await pad2.BenchmarkAsync();
Check(bench.Settings.Count == 3 && bench.Packs.Count > 0 && bench.Report is { Results.Count: > 1 } && bench.Report.Results[1] is { Fps: > 50, Low: > 20 }, $"benchmark: {bench.Profile}, {string.Join(", ", bench.Report?.Results ?? [])}");
await pad2.StartBenchmarkAsync(["fast"], 0);
try { await pad2.StartBenchmarkAsync([], 0); Check(false, "a benchmark of nothing is refused"); } catch (PadException) { Check(true, "a benchmark of nothing is refused"); }

// Minecraft on this PC, made up
string data = Path.Combine(temp, "appdata"), prism = Path.Combine(data, "PrismLauncher", "instances", "a"), game = Path.Combine(prism, "minecraft");
Directory.CreateDirectory(Path.Combine(data, ".minecraft", "saves"));
Directory.CreateDirectory(Path.Combine(temp, "elsewhere"));
Directory.CreateDirectory(Path.Combine(game, "saves", "Home"));
Directory.CreateDirectory(Path.Combine(game, "mods"));
Directory.CreateDirectory(Path.Combine(data, "ModrinthApp", "profiles", "Pack"));
File.WriteAllText(Path.Combine(prism, "instance.cfg"), "[General]\nname=My 1.21\n");
File.WriteAllText(Path.Combine(prism, "mmc-pack.json"), """{"components":[{"uid":"net.minecraft","version":"1.21.11"},{"uid":"net.fabricmc.fabric-loader","version":"0.18.1"}]}""");
File.WriteAllText(Path.Combine(data, ".minecraft", "launcher_profiles.json"), "{\"profiles\":{\"x\":{\"name\":\"Far\",\"lastVersionId\":\"1.20.1\",\"gameDir\":" + System.Text.Json.JsonSerializer.Serialize(Path.Combine(temp, "elsewhere")) + "},\"y\":{\"name\":\"\"}}}");
File.WriteAllBytes(Path.Combine(game, "mods", "on.jar"), new byte[10]);
File.WriteAllBytes(Path.Combine(game, "mods", "off.jar.disabled"), new byte[10]);
using (var gz = new GZipStream(File.Create(Path.Combine(game, "saves", "Home", "level.dat")), CompressionMode.Compress))
    gz.Write([10, 0, 0, 10, 0, 4, .. "Data"u8, 10, 0, 7, .. "Version"u8, 1, 0, 8, .. "Snapshot"u8, 0, 8, 0, 4, .. "Name"u8, 0, 7, .. "1.21.11"u8, 0, 0, 0]);
List<PcProfile> profiles = PcMinecraft.Find(data, temp);
Check(profiles.Count == 4 && profiles.Any(p => p is { Name: "My 1.21", Launcher: "Prism Launcher", Version: "Fabric 1.21.11" }) && profiles.Any(p => p is { Name: "Far", Version: "1.20.1" }), "launchers on this PC: " + string.Join(", ", profiles.Select(p => p.Title)));
PcProfile prismOne = profiles.First(p => p.Name == "My 1.21");
Check(PcMinecraft.Worlds(prismOne) is [{ Name: "Home", Version: "1.21.11", Size: > 0 }], "its worlds, with their version");
Check(PcMinecraft.Files(prismOne, "mods") is [{ Name: "off.jar.disabled", On: false }, { Name: "on.jar", On: true }], "its mods");
string brought = await PcMinecraft.BringAsync(pad2, one, worlds[0].Folder, prismOne), again = await PcMinecraft.BringAsync(pad2, one, worlds[0].Folder, prismOne);
Check(Path.GetFileName(brought) == worlds[0].Folder && Path.GetFileName(again) == worlds[0].Folder + " (2)" && File.Exists(Path.Combine(again, "region", "r.0.0.mca")), "a world comes into it, and a second time beside it");
Check(Directory.GetFileSystemEntries(Path.Combine(game, "saves")).Length == 3, "nothing else stays there");
bool gone = false;
try { await PcMinecraft.BringAsync(pad2, one, "not there", prismOne); } catch (PadException) { gone = true; }
Check(gone && Directory.GetFileSystemEntries(Path.Combine(game, "saves")).Length == 3, "nor after a mistake");
if (OperatingSystem.IsWindows())
{
    string lockFile = Path.Combine(brought, "session.lock");
    File.WriteAllText(lockFile, "x");
    bool before = PcMinecraft.IsOpen(brought);
    using (new FileStream(lockFile, FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite)) Check(!before && PcMinecraft.IsOpen(brought), "a world that is open is noticed");
}
try { await pad2.PlayAsync("nothing"); Check(false, "an unknown version is refused"); } catch (PadException) { Check(true, "an unknown version is refused"); }

// The stream
{
    int pictures = 0, keys = 0, sound = 0, pointers = 0;
    string? why = "";
    var over = new ManualResetEventSlim();
    using FileStream? keep = Environment.GetEnvironmentVariable("KEEP_H264") is { } name ? File.Create(name) : null;
    PadStream stream = await pad2.StreamAsync(new StreamWish(1280, 720, 60, 10000, true, false));
    stream.Video = (d, k, t) => { pictures++; if (k) keys++; keep?.Write(d.Span); };
    stream.Audio = d => sound += d.Length;
    stream.Pointer = (_, _, _) => pointers++;
    stream.Ended = w => { why = w; over.Set(); };
    stream.Start();
    stream.Key(0x57, true);
    stream.Move(5, -3);
    stream.Mouse(2, 0);
    stream.Place(0.5f, 0.25f);
    stream.Gamepad(0, new byte[12]);
    stream.Text("ä");
    stream.Dark(true);
    // A Mac without a chip for video starts slowly
    var clock = System.Diagnostics.Stopwatch.StartNew();
    double Wait(Func<bool> done) { double from = clock.Elapsed.TotalSeconds; while (!done() && !over.IsSet && clock.Elapsed.TotalSeconds < from + 25) Thread.Sleep(10); return clock.Elapsed.TotalSeconds - from; }
    double first = Wait(() => pictures > 0), more = Wait(() => pictures >= 40);
    int before = keys;
    stream.Keyframe();
    double fresh = Wait(() => keys > before);
    double all = clock.Elapsed.TotalSeconds;
    int seen = pictures, starts = keys, heard = sound;
    long received = stream.Received;
    Check(pointers > 0, "the pointer's place");
    Check(stream.Trip > 0 && stream.Trip < 100_000, $"there and back: {stream.Trip / 1000.0:0.0} ms");
    stream.Dispose();
    Check(over.Wait(3000) && why is null, "the stream ends quietly");
    // The Mac of the test is slow and has no chip for video: what counts there is that what it makes arrives
    int[] made = [60, 20];
    if (fake is null)
    {
        for (int i = 0; i < 100 && !File.Exists(Path.Combine(root, "input")); i++) Thread.Sleep(50);
        made = [.. File.ReadAllText(Path.Combine(root, "made")).Split(' ').Select(int.Parse)];
    }
    Check(seen >= 40 && starts > before && before > 0, $"stream: {seen} pictures of {made[0]} made in {all:0.0} s, the first after {first:0.0} s, the next 39 in {more:0.0} s, a new start {fresh:0.0} s after asking, {received / 1024} KB{(why is { Length: > 0 } ? ", ended: " + why : "")}");
    Check(heard > made[1] * 1920 * 0.7, $"sound: {heard / 192000.0:0.0} s of {made[1] / 100.0:0.0} s made");
    if (fake is not null) Check(fake.Got.SequenceEqual(new byte[] { 1, 3, 4, 2, 5, 8, 10 }), "all input arrived in order: " + string.Join(" ", fake.Got));
    else
    {
        string arrived = Path.Combine(root, "input");
        for (int i = 0; i < 100 && !File.Exists(arrived); i++) Thread.Sleep(50);
        string got = File.Exists(arrived) ? File.ReadAllText(arrived).Trim().Replace("\n", ", ") : "nothing";
        Check(got == "key 87 1, pointer 5 -3 1 0, pointer 0 0 2 0, pointer 500 250 8001 0, pad 0 0 0 0, text ä, dark 1, key 87 0, pointer 0 0 4 0", "all input arrived, and what was held is let go: " + got);
        Check(small![0] == 0xFF && small[1] == 0xD8 && small.Length < shots[0].Size, "the screenshot came smaller");
    }
}
Check((await pad2.StateAsync()).Name == info.Name, "still there after the stream");

{
    string log = await pad2.LogAsync(false);
    Check(log.Contains("Crystall") && log.EndsWith("\n") && !(await pad2.LogAsync(true)).Contains("Crystall"), "the log and the one before");
}

// Who is paired: the list, removing, blocking and the end after a day
{
    async Task<bool> Works(Pad p) { try { await p.StateAsync(); return true; } catch (LinkBrokenException) { return false; } }
    async Task<Pc?> Of(Guid id) => (await pad2.PcsAsync()).Pcs.Find(p => p.Name == (id == me ? "Test PC" : "Other PC"));
    Guid mine = me, other = Guid.NewGuid();
    async Task<Pad> Other() { me = other; try { var (_, k) = await PairAs("Other PC", c => c); return new(host, port, other, k, "Other PC"); } finally { me = mine; } }
    Pad second = await Other();
    Check(await Works(second), "a second PC pairs");
    PcList all = await pad2.PcsAsync();
    Check(all is { Day: false, Pcs.Count: 2 } && await Of(mine) is { Me: true, On: true, Blocked: false } && await Of(other) is { Me: false, On: true, Seen: > 0 }, "both are in the list with their names");
    string id = (await Of(other))!.Id;
    await pad2.ForgetAsync(id);
    Check(!await Works(second) && await Of(other) is null, "a removed PC is out at once");
    second.Dispose();
    second = await Other();
    Check(await Works(second), "it can pair again with a code");
    await pad2.BlockAsync(id, true);
    Check(!await Works(second) && await Of(other) is { Blocked: true, On: false }, "a blocked PC is out at once");
    second.Dispose();
    try { await Other(); Check(false, "a blocked PC cannot ask for a code"); } catch (PadException e) { Check(e.Message.Contains("blocked"), "a blocked PC cannot ask for a code"); }
    try { await pad2.BlockAsync((await Of(mine))!.Id, true); Check(false, "nobody blocks themselves"); } catch (PadException) { Check(true, "nobody blocks themselves"); }
    await pad2.BlockAsync(id, false);
    second = await Other();
    Check(await Works(second), "unblocked, it pairs again");
    if (real)
    {
        void Later(int seconds) => File.WriteAllText(Path.Combine(root, "later"), seconds.ToString());
        Later(400 * 86400);
        Check(await Works(second), "a pairing lasts for good");
        await pad2.DayAsync(true);
        Later(400 * 86400 + 80000);
        Check((await pad2.PcsAsync()).Day && await Works(second), "with the switch on: still paired after 22 hours");
        Later(400 * 86400 + 86500);
        Check(!await Works(second) && !await Works(pad2), "and not after a day");
        second.Dispose();
        second = await Other();
        await second.DayAsync(false);
        Later(800 * 86400);
        Check(await Works(second), "switched off, it lasts again");
    }
    else { await pad2.DayAsync(true); Check((await pad2.PcsAsync()).Day, "the switch is kept"); }
    await second.ForgetAsync();
    Check(!await Works(second), "a PC can leave by itself");
    second.Dispose();
}

if (!real)
{
    Check(Modrinth.Read("fabric-loader-0.18.1-1.21.11") == ("1.21.11", "fabric") && Modrinth.Read("1.20.1-forge-47.2.0") == ("1.20.1", "forge") && Modrinth.Read("neoforge-21.1.200") == ("1.21.1", "neoforge")
        && Modrinth.Read("neoforge-21.0.3-beta") == ("1.21", "neoforge") && Modrinth.Read("neoforge-26.2.0.5") == ("26.2", "neoforge") && Modrinth.Read("26.3") == ("26.3", null) && Modrinth.Read("1.12.2-Cleanroom-0.6.13-alpha") == ("1.12.2", "forge") && Modrinth.Read("Cleanroom-0.7.20-alpha") == ("1.12.2", "forge") && Modrinth.Read("quilt-loader-0.29.0-1.21.1") == ("1.21.1", "quilt"), "versions and their loaders");
    string offer = $"{{\"version\":\"0.2.30\",\"sha256\":\"{new string('a', 64)}\",\"size\":5}}";
    Check(Update.Newer(offer, new(0, 2, 29)) is not null && Update.Newer(offer, new(0, 2, 30)) is null && Update.Newer(offer, new(0, 3, 0)) is null, "only newer versions are offered");
    using var web = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
    web.DefaultRequestHeaders.UserAgent.ParseAdd("Crystall-for-Windows");
    var modrinth = new Modrinth(web);
    try
    {
        List<Project> hits = await modrinth.SearchAsync("sodium", "mods", "fabric-loader-0.18.1-1.21.11");
        Check(hits.Any(h => h.Slug == "sodium"), $"Modrinth finds Sodium: {hits.Count} hits");
        Project menu = (await modrinth.SearchAsync("mod menu", "mods", "fabric-loader-0.18.1-1.21.11")).First(h => h.Slug == "modmenu");
        List<Pick> picks = await modrinth.PickAsync(menu, "mods", "fabric-loader-0.18.1-1.21.11", []);
        Check(picks[0].File.StartsWith("modmenu") && picks.Any(p => p.Slug == "fabric-api"), "with what it needs: " + string.Join(", ", picks.Select(p => p.File)));
        Check(!(await modrinth.PickAsync(menu, "mods", "fabric-loader-0.18.1-1.21.11", ["fabric-api-0.1.jar"])).Any(p => p.Slug == "fabric-api"), "but not what is there already");
        string got = Path.Combine(temp, picks[0].File);
        await modrinth.GetAsync(picks[0], got);
        Check(new FileInfo(got).Length == picks[0].Size, "it comes over whole");
        try { await modrinth.GetAsync(picks[0] with { Sha512 = new string('0', 128) }, got + "2"); Check(false, "a changed file is refused"); }
        catch (InvalidDataException) { Check(!File.Exists(got + "2") && !File.Exists(got + "2.part"), "a changed file is refused"); }
        Check((await modrinth.SearchAsync("", "shaderpacks", "26.2")).Count > 0 && (await modrinth.SearchAsync("", "resourcepacks", "1.21.11")).Count > 0, "packs are found too");
    }
    catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { Console.WriteLine("skipped Modrinth: " + e.Message); }

    byte[] answer = [0, 0, 0x84, 0, 0, 0, 0, 1, 0, 0, 0, 2,
        9, .. "_crystall"u8, 4, .. "_tcp"u8, 5, .. "local"u8, 0, 0, 12, 0, 1, 0, 0, 0, 10, 0, 12, 9, .. "iPad v\u00F6n"u8, 0xC0, 12,
        0xC0, 44, 0, 33, 0, 1, 0, 0, 0, 10, 0, 12, 0, 0, 0, 0, 0x1F, 0x90, 3, .. "pad"u8, 0xC0, 27,
        3, .. "pad"u8, 0xC0, 27, 0, 1, 0, 1, 0, 0, 0, 10, 0, 4, 192, 168, 1, 7];
    var records = new Finder.Records();
    records.Read(answer, IPAddress.Parse("192.168.1.7"));
    List<FoundPad> found = records.Found();
    Check(found is [{ Port: 8080, Address: "192.168.1.7" }] && found[0].Name.StartsWith("iPad"), $"finds an iPad: {string.Join(", ", found)}");
    var random = new Random(1);
    for (int i = 0; i < 20000; i++) { byte[] broken = [.. answer]; broken[random.Next(broken.Length)] = (byte)random.Next(256); records.Read(broken[..random.Next(broken.Length)], IPAddress.Loopback); }
    Check(true, "broken answers do no harm");
}
Directory.Delete(temp, true);
Console.WriteLine(bad == 0 ? "All fine" : $"{bad} failed");
return bad == 0 ? 0 : 1;

sealed class Now(Action<double> report) : IProgress<double> { public void Report(double value) => report(value); }
