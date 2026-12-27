using System.IO.Compression;
using System.Text;
using System.Text.Json;

namespace Crystall.Link;

/// <summary>A version of Minecraft on this PC: its game folder, and the launcher it belongs to.</summary>
public sealed record PcProfile(string Name, string Launcher, string Folder, string Version)
{
    public string Title => Launcher.Length > 0 && Launcher != Name ? $"{Name}  ({Launcher})" : Name;
}

public sealed record PcWorld(string Name, string Folder, DateTime Played, long Size, string Version);
public sealed record PcFile(string Name, string Path, long Size, bool On);

/// <summary>Finds the worlds and mods of the launchers on this PC. Only reads, except for BringAsync, which adds a new world.</summary>
public static class PcMinecraft
{
    /// <summary>The folder of Crystall's own launcher, if this app has one.</summary>
    public static string? Own { get; set; }

    public static List<PcProfile> Find() => [.. Own is null ? [] : Launcher.Instances.All(Own).Select(i => i.Profile), .. Others()];

    static List<PcProfile> Others()
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if (OperatingSystem.IsWindows()) return Find(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), home);
        // Linux: Minecraft's own folder is right in the home folder, the others are in ~/.local/share, or in a place of their own as a Flatpak
        var roots = new List<string> { home, Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData) };
        foreach (string app in Folders(Path.Combine(home, ".var", "app"))) { roots.Add(app); roots.Add(Path.Combine(app, "data")); }
        return [.. roots.Where(r => r.Length > 0).SelectMany(r => Find(r, home)).DistinctBy(p => Path.GetFullPath(p.Folder))];
    }

    public static List<PcProfile> Find(string appData, string home)
    {
        var all = new List<PcProfile>();
        void Add(string name, string launcher, string folder, string version)
        {
            if (Directory.Exists(folder) && !all.Any(p => Path.GetFullPath(p.Folder).Equals(Path.GetFullPath(folder), StringComparison.OrdinalIgnoreCase))) all.Add(new(name, launcher, folder, version));
        }

        string own = Path.Combine(appData, ".minecraft");
        Add("Minecraft Launcher", "Minecraft Launcher", own, "");
        if (Json(Path.Combine(own, "launcher_profiles.json")) is { } list && Child(list, "profiles") is { ValueKind: JsonValueKind.Object } profiles)
            foreach (JsonProperty one in profiles.EnumerateObject())
                if (Text(one.Value, "gameDir") is { Length: > 0 } folder) Add(Text(one.Value, "name") is { Length: > 0 } name ? name : "Unnamed", "Minecraft Launcher", folder, Text(one.Value, "lastVersionId") ?? "");

        foreach ((string launcher, string folder, string settings) in new[] { ("Prism Launcher", "PrismLauncher", "prismlauncher.cfg"), ("PolyMC", "PolyMC", "polymc.cfg"), ("MultiMC", "MultiMC", "multimc.cfg") })
        {
            string root = Path.Combine(appData, folder), instances = Path.Combine(root, Setting(Path.Combine(root, settings), "InstanceDir") ?? "instances");
            foreach (string one in Folders(instances))
            {
                string game = new[] { "minecraft", ".minecraft" }.Select(n => Path.Combine(one, n)).FirstOrDefault(Directory.Exists) ?? "";
                if (game.Length > 0) Add(Setting(Path.Combine(one, "instance.cfg"), "name") ?? Path.GetFileName(one), launcher, game, PackVersion(Path.Combine(one, "mmc-pack.json")));
            }
        }
        foreach (string one in Folders(Path.Combine(appData, "ModrinthApp", "profiles"))) Add(Path.GetFileName(one), "Modrinth App", one, "");
        foreach (string one in Folders(Path.Combine(home, "curseforge", "minecraft", "Instances"))) Add(Path.GetFileName(one), "CurseForge", one, "");
        return all;
    }

    static string[] Folders(string folder)
    {
        try { return Directory.Exists(folder) ? [.. Directory.GetDirectories(folder).Order(StringComparer.CurrentCultureIgnoreCase)] : []; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; }
    }

    static JsonElement? Json(string file)
    {
        try
        {
            if (!File.Exists(file)) return null;
            using JsonDocument all = JsonDocument.Parse(File.ReadAllBytes(file));
            return all.RootElement.Clone();
        }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { return null; }
    }

    static JsonElement? Child(JsonElement e, string name) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out JsonElement v) ? v : null;
    static string? Text(JsonElement e, string name) => Child(e, name) is { ValueKind: JsonValueKind.String } v ? v.GetString() : null;

    // "name=My world" in the .cfg files of Prism and its relatives
    static string? Setting(string file, string name)
    {
        try
        {
            string? line = File.Exists(file) ? File.ReadLines(file).FirstOrDefault(l => l.StartsWith(name + "=", StringComparison.Ordinal)) : null;
            return line?[(name.Length + 1)..].Trim().Trim('"') is { Length: > 0 } value ? value : null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    static string PackVersion(string file)
    {
        if (Json(file) is not { } pack || Child(pack, "components") is not { ValueKind: JsonValueKind.Array } parts) return "";
        string mc = "", loader = "";
        foreach (JsonElement one in parts.EnumerateArray())
            switch (Text(one, "uid"))
            {
                case "net.minecraft": mc = Text(one, "version") ?? ""; break;
                case "net.fabricmc.fabric-loader": loader = "Fabric "; break;
                case "org.quiltmc.quilt-loader": loader = "Quilt "; break;
                case "net.minecraftforge": loader = "Forge "; break;
                case "net.neoforged": loader = "NeoForge "; break;
            }
        return loader + mc;
    }

    public static List<PcWorld> Worlds(PcProfile of)
    {
        var worlds = new List<PcWorld>();
        foreach (string folder in Folders(Path.Combine(of.Folder, "saves")))
        {
            string level = Path.Combine(folder, "level.dat");
            try
            {
                if (!File.Exists(level)) continue;
                long size = new DirectoryInfo(folder).EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint }).Sum(f => f.Length);
                worlds.Add(new(Path.GetFileName(folder), folder, File.GetLastWriteTime(level), size, LevelVersion(level)));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
        return [.. worlds.OrderByDescending(w => w.Played)];
    }

    /// <summary>mods, resourcepacks or shaderpacks. A mod that is off ends in .disabled.</summary>
    public static List<PcFile> Files(PcProfile of, string kind)
    {
        string folder = Path.Combine(of.Folder, kind), wanted = kind == "mods" ? ".jar" : ".zip";
        try
        {
            if (!Directory.Exists(folder)) return [];
            return [.. new DirectoryInfo(folder).GetFiles().Where(f => f.Name.EndsWith(wanted, StringComparison.OrdinalIgnoreCase) || kind == "mods" && f.Name.EndsWith(".jar.disabled", StringComparison.OrdinalIgnoreCase))
                .OrderBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase).Select(f => new PcFile(f.Name, f.FullName, f.Length, !f.Name.EndsWith(".disabled", StringComparison.OrdinalIgnoreCase)))];
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return []; }
    }

    /// <summary>The Minecraft a world was last played with, from its level.dat; "" for very old ones.</summary>
    public static string LevelVersion(string level)
    {
        try
        {
            using var zip = new GZipStream(File.OpenRead(level), CompressionMode.Decompress);
            using var all = new MemoryStream();
            byte[] buffer = new byte[64 << 10];
            for (int n; all.Length < 16 << 20 && (n = zip.Read(buffer)) > 0;) all.Write(buffer, 0, n);
            ReadOnlySpan<byte> data = all.GetBuffer().AsSpan(0, (int)all.Length);
            // The compound "Version" and in it the text "Name"
            int at = data.IndexOf("\x0a\x00\x07Version"u8);
            if (at < 0) return "";
            data = data[(at + 10)..];
            at = data.IndexOf("\x08\x00\x04Name"u8);
            if (at is < 0 or > 200 || data.Length < at + 9) return "";
            data = data[(at + 7)..];
            int length = data[0] << 8 | data[1];
            return length is > 0 and < 40 && data.Length >= 2 + length ? Encoding.UTF8.GetString(data.Slice(2, length)) : "";
        }
        catch (Exception e) when (e is IOException or InvalidDataException or UnauthorizedAccessException) { return ""; }
    }

    /// <summary>Minecraft has the world open: half of it is not on the disk yet.</summary>
    public static bool IsOpen(string world)
    {
        string file = Path.Combine(world, "session.lock");
        if (!File.Exists(file)) return false;
        try { using FileStream _ = new(file, FileMode.Open, FileAccess.Read, FileShare.None); return false; }
        catch (IOException) { return true; }
        catch (UnauthorizedAccessException) { return false; }
    }

    /// <summary>Puts a world from the iPad into Minecraft on this PC, always as a new one. Returns its folder.</summary>
    public static async Task<string> BringAsync(Pad pad, string instance, string world, PcProfile to, IProgress<double>? progress = null, CancellationToken cancel = default)
    {
        string saves = Path.Combine(to.Folder, "saves"), work = Path.Combine(saves, ".crystall-" + Guid.NewGuid().ToString("N")), zip = work + ".zip";
        Directory.CreateDirectory(saves);
        try
        {
            await pad.GetAsync(instance, "world", world, zip, progress, cancel).ConfigureAwait(false);
            return await Task.Run(() =>
            {
                ZipFile.ExtractToDirectory(zip, work);
                string? level = Directory.EnumerateFiles(work, "level.dat", SearchOption.AllDirectories).MinBy(f => f.Length);
                if (level is null) throw new PadException("This world has no level.dat, so Minecraft could not open it.");
                string from = Path.GetDirectoryName(level)!, name = Path.GetFileName(from), target = Path.Combine(saves, name);
                for (int i = 2; Path.Exists(target); i++) target = Path.Combine(saves, $"{name} ({i})");
                Directory.Move(from, target);
                return target;
            }, cancel).ConfigureAwait(false);
        }
        finally
        {
            if (File.Exists(zip)) File.Delete(zip);
            if (Directory.Exists(work)) Directory.Delete(work, true);
        }
    }
}
