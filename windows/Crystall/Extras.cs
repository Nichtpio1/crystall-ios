using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Reflection;
using Crystall.Link;
using Microsoft.Win32;

namespace Crystall;

/// <summary>Looks for a newer version once a day and installs it when the player says so.</summary>
static class Updater
{
    public static readonly HttpClient Web = Make();
    public static Version Mine { get; } = Assembly.GetExecutingAssembly().GetName().Version ?? new(0, 0, 0);
    public static Update? Ready { get; private set; }
    public static event Action? Changed;

    static HttpClient Make()
    {
        var web = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        web.DefaultRequestHeaders.UserAgent.ParseAdd("Crystall-for-Windows");
        return web;
    }

    /// <summary>There is an uninstaller beside the app only if it was installed.</summary>
    public static bool Installed { get; } = File.Exists(Path.Combine(AppContext.BaseDirectory, "unins000.exe"));

    static readonly Version Plain = new(Mine.Major, Mine.Minor, Math.Max(Mine.Build, 0));

    public static async Task<string> LookAsync()
    {
        try { Ready = await Update.LookAsync(Web, Plain); }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or System.Text.Json.JsonException) { return "Could not look for updates. Is this PC online?"; }
        Changed?.Invoke();
        return Ready is null ? "You have the newest version." : $"Version {Ready.Version} is ready.";
    }

    public static async Task FollowAsync()
    {
        while (true)
        {
            if (Settings.Now.LookForUpdates) await LookAsync();
            await Task.Delay(TimeSpan.FromHours(24));
        }
    }

    /// <summary>Downloads the installer, starts it and says true: the app has to close now.</summary>
    public static async Task<bool> InstallAsync(IProgress<double> progress)
    {
        if (Ready is not { } update) return false;
        try
        {
            // A folder of its own: nothing else in it is loaded by the installer
            string folder = Directory.CreateTempSubdirectory("Crystall update ").FullName, setup = Path.Combine(folder, "Crystall-Setup.exe");
            await update.GetAsync(Web, setup, progress);
            Process.Start(new ProcessStartInfo(setup, "/SILENT /SUPPRESSMSGBOXES /NORESTART /fromapp=1") { UseShellExecute = true })?.Dispose();
            return true;
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or IOException or InvalidDataException or UnauthorizedAccessException or System.ComponentModel.Win32Exception)
        {
            Session.Say("The update did not work: " + e.Message);
            return false;
        }
    }
}

/// <summary>Opening with Windows, in the tray.</summary>
static class Startup
{
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run", Name = "Crystall";

    public static bool On
    {
        get { using RegistryKey? key = Registry.CurrentUser.OpenSubKey(Key); return key?.GetValue(Name) is string; }
        set
        {
            using RegistryKey key = Registry.CurrentUser.CreateSubKey(Key);
            if (value) key.SetValue(Name, $"\"{Environment.ProcessPath}\" --tray"); else key.DeleteValue(Name, false);
        }
    }
}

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
            // No room (0x70, 0x27) or no such place; a lost connection is nothing to talk about
            if (e is UnauthorizedAccessException or DirectoryNotFoundException or IOException { HResult: unchecked((int)0x80070070) or unchecked((int)0x80070027) }) Session.Say("The daily backup did not work: " + e.Message);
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
