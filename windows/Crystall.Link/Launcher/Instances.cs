using System.Text.Json;
using System.Text.Json.Nodes;

namespace Crystall.Link.Launcher;

/// <summary>One Minecraft of the player's: which version, with or without Fabric, and a game folder of its own.</summary>
public sealed class GameInstance
{
    public required string Home { get; init; }
    public required string Name { get; set; }
    public required string Minecraft { get; init; }
    /// <summary>Fabric's version; null: Minecraft as it comes.</summary>
    public string? Fabric { get; set; }
    /// <summary>In MB; 0: as much as fits this computer.</summary>
    public int Memory { get; set; }
    public DateTimeOffset? Played { get; set; }
    public long Seconds { get; set; }

    /// <summary>The game folder: saves, mods, options.</summary>
    public string Folder => Path.Combine(Home, "minecraft");
    public string LogFile => Path.Combine(Home, "log.txt");
    /// <summary>As Modrinth.Read understands it.</summary>
    public string Version => Fabric is null ? Minecraft : $"fabric-loader-{Fabric}-{Minecraft}";
    public string About => Fabric is null ? "Minecraft " + Minecraft : $"Minecraft {Minecraft} with Fabric";
    public PcProfile Profile => new(Name, "Crystall", Folder, (Fabric is null ? "" : "Fabric ") + Minecraft);
    public override string ToString() => Name;

    public void Save()
    {
        Directory.CreateDirectory(Folder);
        string file = Path.Combine(Home, Instances.File1), part = file + ".part";
        File.WriteAllText(part, new JsonObject
        {
            ["name"] = Name, ["minecraft"] = Minecraft, ["fabric"] = Fabric, ["memory"] = Memory, ["played"] = Played?.ToUnixTimeSeconds() ?? 0, ["seconds"] = Seconds,
        }.ToJsonString());
        File.Move(part, file, true);
    }
}

public static class Instances
{
    internal const string File1 = "crystall.json";

    public static List<GameInstance> All(string root)
    {
        string home = Path.Combine(root, "instances");
        var all = new List<GameInstance>();
        if (!Directory.Exists(home)) return all;
        foreach (string folder in Directory.GetDirectories(home))
        {
            try
            {
                string file = Path.Combine(folder, File1);
                if (!File.Exists(file) || JsonNode.Parse(File.ReadAllText(file)) is not JsonObject one) continue;
                string minecraft = GameFiles.Text(one, "minecraft");
                if (minecraft.Length == 0) continue;
                long played = (long?)one["played"] ?? 0;
                all.Add(new()
                {
                    Home = folder, Name = GameFiles.Text(one, "name") is { Length: > 0 } name ? name : Path.GetFileName(folder), Minecraft = minecraft, Fabric = GameFiles.Text(one, "fabric") is { Length: > 0 } f ? f : null,
                    Memory = (int?)one["memory"] ?? 0, Played = played > 0 ? DateTimeOffset.FromUnixTimeSeconds(played) : null, Seconds = (long?)one["seconds"] ?? 0,
                });
            }
            catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException or InvalidOperationException or FormatException) { }
        }
        return [.. all.OrderByDescending(i => i.Played ?? DateTimeOffset.MinValue).ThenBy(i => i.Name, StringComparer.CurrentCultureIgnoreCase)];
    }

    public static GameInstance Make(string root, string name, string minecraft, string? fabric)
    {
        // Names Windows keeps for itself (CON, NUL …) and signs it does not know
        string safe = string.Concat(name.Select(c => c < 32 || "<>:\"/\\|?*".Contains(c) ? '_' : c)).Trim(' ', '.');
        if (safe.Length > 60) safe = safe[..60].Trim(' ', '.');
        if (safe.Length == 0 || safe.Split('.')[0].ToUpperInvariant() is "CON" or "PRN" or "AUX" or "NUL" || safe.Length == 4 && (safe.StartsWith("COM", StringComparison.OrdinalIgnoreCase) || safe.StartsWith("LPT", StringComparison.OrdinalIgnoreCase))) safe = "Minecraft " + safe;
        string home = Path.Combine(root, "instances", safe);
        for (int i = 2; Path.Exists(home); i++) home = Path.Combine(root, "instances", $"{safe} ({i})");
        var made = new GameInstance { Home = home, Name = name.Trim() is { Length: > 0 } n ? n : safe, Minecraft = minecraft, Fabric = fabric };
        made.Save();
        return made;
    }
}
