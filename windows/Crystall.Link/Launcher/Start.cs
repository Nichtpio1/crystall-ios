using System.Diagnostics;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Crystall.Link.Launcher;

/// <summary>A Minecraft that runs. Ended says how it went; a stop by the player is no crash.</summary>
public sealed class RunningGame
{
    readonly Process _process;
    readonly GameInstance _of;
    readonly DateTimeOffset _since = DateTimeOffset.UtcNow;
    bool _stopped;

    public GameInstance Of => _of;
    /// <summary>true: it crashed.</summary>
    public Task<bool> Ended { get; }

    internal RunningGame(Process process, GameInstance of, string secret)
    {
        (_process, _of) = (process, of);
        Ended = FollowAsync(secret);
    }

    async Task<bool> FollowAsync(string secret)
    {
        // The log belongs to the player and is shown to others: the key to the account must not be in it
        await using (var log = new StreamWriter(_of.LogFile, false, new UTF8Encoding(false)) { AutoFlush = true })
        {
            var gate = new Lock();
            async Task Read(StreamReader from)
            {
                var lines = new LogLines();
                while (await from.ReadLineAsync().ConfigureAwait(false) is { } line)
                    foreach (string one in lines.Take(line)) lock (gate) log.WriteLine(secret.Length > 0 ? one.Replace(secret, "(removed)") : one);
            }
            await Task.WhenAll(Read(_process.StandardOutput), Read(_process.StandardError)).ConfigureAwait(false);
        }
        await _process.WaitForExitAsync().ConfigureAwait(false);
        int code = _process.ExitCode;
        _process.Dispose();
        _of.Played = DateTimeOffset.UtcNow;
        _of.Seconds += (long)(DateTimeOffset.UtcNow - _since).TotalSeconds;
        try { _of.Save(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return code != 0 && !_stopped;
    }

    public void Stop()
    {
        _stopped = true;
        try { _process.Kill(true); } catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }
    }
}

/// <summary>Minecraft writes its log as XML for launchers; this makes the lines of latest.log out of it.</summary>
public sealed partial class LogLines
{
    [GeneratedRegex("""<log4j:Event logger="[^"]*" timestamp="(\d+)" level="(\w+)" thread="([^"]*)">""")] private static partial Regex Event();
    string _head = "";
    bool _inside;

    public IEnumerable<string> Take(string line)
    {
        string bare = line.Trim();
        if (!_inside)
        {
            if (Event().Match(bare) is { Success: true } e)
            {
                _head = $"[{DateTimeOffset.FromUnixTimeMilliseconds(long.Parse(e.Groups[1].Value)).ToLocalTime():HH:mm:ss}] [{System.Net.WebUtility.HtmlDecode(e.Groups[3].Value)}/{e.Groups[2].Value}]: ";
                yield break;
            }
            if (bare is "</log4j:Event>" or "") yield break;
            int at = bare.StartsWith("<log4j:Message><![CDATA[", StringComparison.Ordinal) ? 24 : bare.StartsWith("<log4j:Throwable><![CDATA[", StringComparison.Ordinal) ? 26 : 0;
            if (at == 0) { yield return line; yield break; }
            line = (at == 24 ? _head : "") + bare[at..];
            _inside = true;
        }
        int end = line.IndexOf("]]></log4j:", StringComparison.Ordinal);
        if (end >= 0) { _inside = false; line = line[..end]; }
        if (line.Length > 0) yield return line;
    }
}

public static partial class Start
{
    [GeneratedRegex(@"\$\{([A-Za-z0-9_]+)\}")] private static partial Regex Hole();

    /// <summary>A sensible share of this computer's memory, in MB.</summary>
    public static int Memory(long computer) => (int)Math.Clamp(computer / (1 << 20) / 2, 1024, 4096);

    /// <summary>Everything that comes after "java". Features: Mojang's names for things that are off otherwise, like is_demo_user.</summary>
    public static List<string> Arguments(ReadyGame game, GameInstance of, Account who, int memory, IReadOnlySet<string>? features = null)
    {
        JsonObject about = game.About;
        string named = GameFiles.Text(about, "crystallNamedAssets");
        bool inGame = about["crystallAssetsInGame"] is JsonValue v && v.TryGetValue(out bool yes) && yes;
        var values = new Dictionary<string, string>
        {
            ["auth_player_name"] = who.Name, ["auth_uuid"] = who.Uuid.Replace("-", ""), ["auth_access_token"] = who.MinecraftToken, ["auth_session"] = $"token:{who.MinecraftToken}:{who.Uuid.Replace("-", "")}",
            ["auth_xuid"] = who.Xuid, ["clientid"] = "", ["user_type"] = "msa", ["user_properties"] = "{}", ["version_name"] = GameFiles.Text(about, "id"), ["version_type"] = "Crystall",
            ["game_directory"] = of.Folder, ["assets_root"] = game.Assets, ["assets_index_name"] = game.AssetsId, ["game_assets"] = inGame ? Path.Combine(of.Folder, "resources") : named.Length > 0 ? named : game.Assets,
            ["natives_directory"] = game.Natives, ["launcher_name"] = "Crystall", ["launcher_version"] = "1", ["classpath"] = string.Join(Path.PathSeparator, game.ClassPath),
            ["classpath_separator"] = Path.PathSeparator.ToString(), ["library_directory"] = Path.GetFullPath(Path.Combine(game.Natives, "..", "..", "..", "libraries")), ["primary_jar"] = game.ClassPath[^1],
        };
        string Fill(string text) => Hole().Replace(text, m => values.GetValueOrDefault(m.Groups[1].Value, ""));
        IEnumerable<string> Flat(JsonNode? list)
        {
            foreach (JsonNode? one in list as JsonArray ?? [])
            {
                if (one is JsonValue plain) { yield return plain.GetValue<string>(); continue; }
                if (!GameFiles.Allowed(one, features)) continue;
                if (one?["value"] is JsonArray more) foreach (JsonNode? m in more) yield return (string)m!;
                else if (one?["value"] is JsonValue single) yield return single.GetValue<string>();
            }
        }

        var all = new List<string> { $"-Xmx{memory}M", "-Xms512M", "-Dstdout.encoding=UTF-8", "-Dstderr.encoding=UTF-8" };
        if (about["arguments"]?["jvm"] is JsonArray { Count: > 0 } jvm && Flat(jvm).Any(a => a.Contains("${classpath}"))) all.AddRange(Flat(jvm).Select(Fill));
        else
        {
            // Before 1.13 the launcher knew these by itself
            all.AddRange(["-Djava.library.path=" + game.Natives, "-Dminecraft.launcher.brand=Crystall"]);
            all.AddRange(Flat(about["arguments"]?["jvm"]).Select(Fill));
            all.AddRange(["-cp", values["classpath"]]);
        }
        if (game.Logging is { Length: > 0 } logging) all.Add(logging);
        all.Add(GameFiles.Text(about, "mainClass"));
        // Split first: a folder's name may have spaces
        if (GameFiles.Text(about, "minecraftArguments") is { Length: > 0 } old) all.AddRange(old.Split(' ', StringSplitOptions.RemoveEmptyEntries).Select(Fill));
        all.AddRange(Flat(about["arguments"]?["game"]).Select(Fill));
        if (features?.Contains("is_demo_user") == true && !all.Contains("--demo")) all.Add("--demo");
        return all;
    }

    public static RunningGame Run(ReadyGame game, GameInstance of, Account who, int memory, IReadOnlySet<string>? features = null)
    {
        Directory.CreateDirectory(of.Folder);
        if (about(game) && !Directory.Exists(Path.Combine(of.Folder, "resources"))) Copy(GameFiles.Text(game.About, "crystallNamedAssets"), Path.Combine(of.Folder, "resources"));
        var how = new ProcessStartInfo(game.Java)
        {
            WorkingDirectory = of.Folder, UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true,
            StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (string one in Arguments(game, of, who, memory, features)) how.ArgumentList.Add(one);
        // What was set for other Java programs must not change this one
        foreach (string one in new[] { "JAVA_TOOL_OPTIONS", "_JAVA_OPTIONS", "JDK_JAVA_OPTIONS", "CLASSPATH" }) how.Environment.Remove(one);
        try
        {
            Process process = Process.Start(how) ?? throw new LauncherException("Java did not start.");
            of.Played = DateTimeOffset.UtcNow;
            of.Save();
            return new(process, of, who.MinecraftToken);
        }
        catch (System.ComponentModel.Win32Exception e) { throw new LauncherException("Java did not start: " + e.Message, e); }

        static bool about(ReadyGame g) => g.About["crystallAssetsInGame"] is JsonValue v && v.TryGetValue(out bool yes) && yes;
    }

    static void Copy(string from, string to)
    {
        foreach (string file in Directory.EnumerateFiles(from, "*", SearchOption.AllDirectories))
        {
            string there = Path.Combine(to, Path.GetRelativePath(from, file));
            Directory.CreateDirectory(Path.GetDirectoryName(there)!);
            File.Copy(file, there, true);
        }
    }
}
