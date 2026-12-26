using Crystall.Link;

namespace Crystall;

/// <summary>Copies every world that was played since the last time, at most once a day, whenever the iPad is there.</summary>
static class AutoBackup
{
    static bool _works;
    static DateTime _next;
    static PairedPad? _device;
    public static string Folder => Path.Combine(Settings.Now.Backups, "Automatic");

    public static string Safe(string name)
    {
        string safe = string.Concat(name.Select(c => Path.GetInvalidFileNameChars().Contains(c) ? '_' : c)).TrimEnd(' ', '.');
        return safe.Length == 0 ? "_" : safe;
    }

    public static void Look()
    {
        // A world that is being played changes while it is copied; afterwards is the best moment
        if (Session.Info is { Game: not null }) { _next = default; return; }
        if (_works || !Settings.Now.DailyBackup || Session.Library is null || Session.Info is null || Session.Paired is not { } device) return;
        // Looking through all worlds is work for the iPad: only now and then
        if (_device == device && DateTime.UtcNow < _next) return;
        _device = device;
        _ = RunAsync(device);
    }

    static async Task RunAsync(PairedPad device)
    {
        _works = true;
        int count = 0;
        bool whole = false;
        try
        {
            var seen = new HashSet<string>(); // versions may share a folder
            foreach (Instance instance in Session.Library!.Instances.Where(i => i.Worlds > 0))
            {
                if (Session.Pad is not { } pad) continue;
                foreach (World world in await pad.WorldsAsync(instance.Key))
                {
                    if (Session.Paired != device || Session.Info is not { Game: null } || !Settings.Now.DailyBackup) return;
                    if (!seen.Add($"{instance.Folder}|{world.Folder}|{world.Date}|{world.Size}")) continue;
                    string id = $"{device.Id}|{instance.Key}|{world.Folder}";
                    if (Settings.Now.BackedUp.TryGetValue(id, out Copied? last) && (last.World >= world.Date || DateTimeOffset.UtcNow.ToUnixTimeSeconds() - last.At < 20 * 3600)) continue;
                    string home = Path.Combine(Folder, Safe(instance.Name), Safe(world.Folder));
                    Directory.CreateDirectory(home);
                    await pad.GetAsync(instance.Key, "world", world.Folder, Path.Combine(home, $"{DateTime.Now:yyyy-MM-dd HH-mm-ss}.zip"));
                    Settings.Now.BackedUp[id] = new(world.Date, DateTimeOffset.UtcNow.ToUnixTimeSeconds());
                    Settings.Save();
                    count++;
                    Thin(home, Settings.Now.KeepBackups);
                }
            }
            whole = true;
        }
        catch (Exception e) when (Session.Expected(e))
        {
            // No room (28) or no such place; a lost connection is nothing to talk about
            if (e is UnauthorizedAccessException or DirectoryNotFoundException or IOException { HResult: 28 }) Session.Say("The daily backup did not work: " + e.Message);
        }
        finally
        {
            _works = false;
            _next = DateTime.UtcNow.AddMinutes(whole ? 60 : 10);
            if (count > 0) Session.Say($"{Words.Many(count, "world")} backed up by itself.");
        }
    }

    /// <summary>At once, for example when it was just switched on.</summary>
    public static void Now() { _next = default; Look(); }

    /// <summary>Keeps the newest; only files with a name as given above are ever deleted.</summary>
    static void Thin(string home, int keep)
    {
        foreach (string old in Directory.GetFiles(home, "*.zip")
            .Where(f => DateTime.TryParseExact(Path.GetFileNameWithoutExtension(f), "yyyy-MM-dd HH-mm-ss", null, System.Globalization.DateTimeStyles.None, out _))
            .OrderDescending(StringComparer.Ordinal).Skip(Math.Max(keep, 1))) File.Delete(old);
    }
}
