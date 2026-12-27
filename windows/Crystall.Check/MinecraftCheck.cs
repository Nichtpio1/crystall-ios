using System.Diagnostics;
using System.Text.Json.Nodes;
using Crystall.Link.Launcher;

namespace Crystall.Check;

/// <summary>The launcher: small things without internet, and real versions of Minecraft (as Mojang's demo, which needs no account).</summary>
static class MinecraftCheck
{
    public static void Small(Action<bool, string> check)
    {
        check(GameFiles.MavenPath("org.lwjgl:lwjgl:3.3.3:natives-windows") == "org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3-natives-windows.jar" && GameFiles.MavenPath("a.b:c:1:d@zip") == "a/b/c/1/c-1-d.zip", "names of libraries become paths");
        bool refused = false;
        try { GameFiles.MavenPath("a:..:1"); } catch (LauncherException) { refused = true; }
        check(refused, "a library cannot leave its folder");
        string here = OperatingSystem.IsWindows() ? "windows" : OperatingSystem.IsMacOS() ? "osx" : "linux", other = here == "osx" ? "linux" : "osx";
        JsonNode Rule(string text) => JsonNode.Parse($"{{\"rules\":[{text}]}}")!;
        check(GameFiles.Allowed(new JsonObject()) && GameFiles.Allowed(Rule($"{{\"action\":\"allow\",\"os\":{{\"name\":\"{here}\"}}}}")) && !GameFiles.Allowed(Rule($"{{\"action\":\"allow\",\"os\":{{\"name\":\"{other}\"}}}}"))
            && GameFiles.Allowed(Rule($"{{\"action\":\"allow\"}},{{\"action\":\"disallow\",\"os\":{{\"name\":\"{other}\"}}}}")) && !GameFiles.Allowed(Rule($"{{\"action\":\"allow\"}},{{\"action\":\"disallow\",\"os\":{{\"name\":\"{here}\"}}}}")), "Mojang's rules for each system");
        JsonNode demo = Rule("{\"action\":\"allow\",\"features\":{\"is_demo_user\":true}}");
        check(!GameFiles.Allowed(demo) && GameFiles.Allowed(demo, new HashSet<string> { "is_demo_user" }), "the demo only when it is asked for");
        JsonObject both = GameFiles.Over(
            JsonNode.Parse("""{"id":"1","mainClass":"a","arguments":{"game":["x"],"jvm":["y"]},"libraries":[{"name":"o:asm:9.1"},{"name":"o:lwjgl:3"},{"name":"o:lwjgl:3:natives"}]}""")!.AsObject(),
            JsonNode.Parse("""{"id":"f","mainClass":"b","arguments":{"game":[],"jvm":["z"]},"libraries":[{"name":"o:asm:9.9"}]}""")!.AsObject());
        check((string)both["id"]! == "f" && (string)both["mainClass"]! == "b" && both["arguments"]!["jvm"]!.AsArray().Count == 2 && string.Join(' ', both["libraries"]!.AsArray().Select(l => (string)l!["name"]!)) == "o:asm:9.9 o:lwjgl:3 o:lwjgl:3:natives", "Fabric goes over the game, its newer library wins");
        var lines = new LogLines();
        string[] log = [.. new[] { "plain", "<log4j:Event logger=\"a\" timestamp=\"1700000000000\" level=\"INFO\" thread=\"Render thread\">", "  <log4j:Message><![CDATA[Hello", "  two]]></log4j:Message>", "  <log4j:Throwable><![CDATA[java.lang.Error", "\tat x]]></log4j:Throwable>", "</log4j:Event>" }.SelectMany(l => lines.Take(l).ToArray())];
        check(log.Length == 5 && log[0] == "plain" && log[1].EndsWith("[Render thread/INFO]: Hello") && log[2] == "  two" && log[3] == "java.lang.Error" && log[4] == "\tat x", "the log is readable");
        var who = new Account("Ä", Guid.NewGuid().ToString(), "1", "token", DateTimeOffset.FromUnixTimeSeconds(1_800_000_000), "again");
        check(Account.Open(who.Save()) == who && Account.Open([1, 2]) is null, "an account is kept as it was");
        string root = Directory.CreateTempSubdirectory("crystall-launcher").FullName;
        GameInstance one = Instances.Make(root, "My: world?", "1.21.11", "0.18.4"), two = Instances.Make(root, "My: world?", "1.8.9", null), con = Instances.Make(root, "con", "1.8.9", null);
        two.Played = DateTimeOffset.UtcNow; two.Memory = 3000; two.Save();
        List<GameInstance> all = Instances.All(root);
        check(all.Count == 3 && all[0] is { Name: "My: world?", Minecraft: "1.8.9", Fabric: null, Memory: 3000 } && one.Home != two.Home && Path.GetFileName(con.Home) == "Minecraft con" && Crystall.Link.Modrinth.Read(one.Version) == ("1.21.11", "fabric"), "versions are kept, two with one name too");
        Directory.Delete(root, true);
    }

    public static async Task<int> RunAsync(string root, string[] wanted)
    {
        using var web = new HttpClient { Timeout = TimeSpan.FromMinutes(5) };
        web.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0");
        var files = new GameFiles(web, Path.GetFullPath(root));
        Console.WriteLine($"{(await files.VersionsAsync()).Count} versions");
        int bad = 0;
        foreach (string one in wanted)
        {
            string minecraft = one.Split('+')[0];
            string? fabric = one.EndsWith("+fabric") ? await files.FabricAsync(minecraft) : null;
            if (one.EndsWith("+fabric") && fabric is null) { Console.WriteLine($"FAILED  {one}: no Fabric"); bad++; continue; }
            var clock = Stopwatch.StartNew();
            try
            {
                string last = "";
                ReadyGame game = await files.GetAsync(minecraft, fabric, false, new Direct(s => last = s.What));
                double got = clock.Elapsed.TotalSeconds;
                clock.Restart();
                await files.GetAsync(minecraft, fabric, true);
                Console.WriteLine($"{one}: there after {got:0} s ({last}), checked again in {clock.Elapsed.TotalSeconds:0.0} s");
                GameInstance of = Instances.Make(root, "Test " + one, minecraft, fabric);
                var nobody = new Account("Tester", Guid.Empty.ToString(), "", "0", DateTimeOffset.MaxValue, "");
                RunningGame run = Start.Run(game, of, nobody, 1500, new HashSet<string> { "is_demo_user" });
                clock.Restart();
                string text = "";
                bool there = false;
                while (clock.Elapsed < TimeSpan.FromSeconds(90) && !run.Ended.IsCompleted && !there)
                {
                    await Task.Delay(1000);
                    using var reader = new StreamReader(new FileStream(of.LogFile, FileMode.OpenOrCreate, FileAccess.Read, FileShare.ReadWrite));
                    text = await reader.ReadToEndAsync();
                    // The pictures are loaded: the start screen comes
                    there = text.Contains("textures/atlas") || text.Contains("Sound engine started") || text.Contains("Starting up SoundSystem");
                }
                if (there) await Task.Delay(4000);
                bool fine = there && !run.Ended.IsCompleted;
                Console.WriteLine($"{(fine ? "ok      " : "FAILED  ")}{one}: {(fine ? "runs" : "does not run")} after {clock.Elapsed.TotalSeconds:0} s");
                if (!fine) { bad++; Console.WriteLine(string.Join('\n', text.Split('\n').TakeLast(25))); }
                run.Stop();
                if (await run.Ended) { bad++; Console.WriteLine("FAILED  a stop by the player counts as a crash"); }
            }
            catch (Exception e) when (e is LauncherException or HttpRequestException or IOException) { bad++; Console.WriteLine($"FAILED  {one}: {e.Message}"); }
        }
        return bad == 0 ? 0 : 1;
    }

    sealed class Direct(Action<Step> then) : IProgress<Step> { public void Report(Step value) => then(value); }
}
