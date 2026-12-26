using System.Diagnostics;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using Crystall.Link;

namespace Crystall;

/// <summary>Looks for a newer version once a day and puts it in the place of this one when the player says so.</summary>
static class Updater
{
    public sealed record Offer(string Version, string File, string Sha256, long Size);
    const string Place = "https://github.com/Nichtpio1/crystall-ios/releases/download/linux/";

    public static readonly HttpClient Web = Make();
    public static Version Mine { get; } = Assembly.GetExecutingAssembly().GetName().Version ?? new(0, 0, 0);
    public static Offer? Ready { get; private set; }
    public static event Action? Changed;

    static HttpClient Make()
    {
        var web = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        web.DefaultRequestHeaders.UserAgent.ParseAdd("Crystall-for-Linux");
        return web;
    }

    /// <summary>The AppImage this runs from.</summary>
    public static string? Image { get; } = Environment.GetEnvironmentVariable("APPIMAGE") is { Length: > 0 } image && File.Exists(image) ? image : null;
    public static bool Installed => Image is not null;

    static readonly Version Plain = new(Mine.Major, Mine.Minor, Math.Max(Mine.Build, 0));

    /// <summary>linux.json: the version, and for each kind of processor the file; null: this version is the newest.</summary>
    public static Offer? Newer(string json, Version mine, string processor)
    {
        using JsonDocument all = JsonDocument.Parse(json);
        JsonElement e = all.RootElement;
        if (!Version.TryParse(e.GetProperty("version").GetString(), out Version? there) || there <= mine || !e.TryGetProperty(processor, out JsonElement file)) return null;
        var one = new Offer(there.ToString(), $"Crystall-{processor}.AppImage", file.GetProperty("sha256").GetString() ?? "", file.GetProperty("size").GetInt64());
        return one is { Sha256.Length: 64, Size: > 0 } ? one : null;
    }

    public static async Task<string> LookAsync()
    {
        try { Ready = Newer(await Web.GetStringAsync(Place + "linux.json"), Plain, RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "aarch64" : "x86_64"); }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or JsonException or KeyNotFoundException or InvalidOperationException or FormatException) { return "Could not look for updates. Is this PC online?"; }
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

    /// <summary>Downloads the new AppImage over this one, starts it and says true: the app has to close now.</summary>
    public static async Task<bool> InstallAsync(IProgress<double> progress)
    {
        if (Ready is not { } update || Image is not { } image) return false;
        string next = image + ".new";
        try
        {
            await Download.GetAsync(Web, Place + update.File, next, update.Size, Convert.FromHexString(update.Sha256), HashAlgorithmName.SHA256, progress, default);
            File.SetUnixFileMode(next, File.GetUnixFileMode(image) | UnixFileMode.UserExecute);
            File.Move(next, image, true); // this one runs on from the old file
            // It starts when this one is gone, or it would only bring this one to the front
            var start = new ProcessStartInfo("/bin/sh") { ArgumentList = { "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec \"$2\"", "sh", Environment.ProcessId.ToString(), image } };
            foreach (string name in new[] { "APPIMAGE", "APPDIR", "ARGV0", "OWD" }) start.Environment.Remove(name);
            Process.Start(start)?.Dispose();
            return true;
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or IOException or InvalidDataException or UnauthorizedAccessException or System.ComponentModel.Win32Exception)
        {
            try { File.Delete(next); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
            Session.Say("The update did not work: " + e.Message);
            return false;
        }
    }
}

/// <summary>Files that tell the desktop about Crystall.</summary>
static class Desktop
{
    static string Quoted(string path) => "\"" + path.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("`", "\\`").Replace("$", "\\$").Replace("%", "%%") + "\"";
    public static string Entry(string image, string icon, string more) =>
        $"[Desktop Entry]\nType=Application\nName=Crystall\nComment=Your worlds, mods and games from Crystall on an iPhone, iPad or Android device\nExec={Quoted(image)}{more}\nIcon={icon}\nTerminal=false\nCategories=Game;\nStartupWMClass=crystall\n";
    static string Config => Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData, Environment.SpecialFolderOption.DoNotVerify);
    static string Data => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolderOption.DoNotVerify);
    static string Menu => Path.Combine(Data, "applications", "io.github.nichtpio1.crystall.desktop");
    static string Picture => Path.Combine(Data, "icons", "hicolor", "256x256", "apps", "io.github.nichtpio1.crystall.png");

    public static bool Has(string file) => File.Exists(file);
    public static string Auto => Path.Combine(Config, "autostart", "io.github.nichtpio1.crystall.desktop");

    static void Write(string file, string text) { Directory.CreateDirectory(Path.GetDirectoryName(file)!); File.WriteAllText(file, text); }
    static void Set(string file, bool on, Action write)
    {
        try { if (on) write(); else File.Delete(file); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Session.Say("That did not work: " + e.Message); }
    }

    /// <summary>Opening when the player signs in, without a window.</summary>
    public static bool AtLogin { get => Has(Auto); set => Set(Auto, value, () => Write(Auto, Entry(Updater.Image!, "io.github.nichtpio1.crystall", " --tray"))); }

    /// <summary>Crystall among the desktop's other programs.</summary>
    public static bool InMenu
    {
        get => Has(Menu);
        set => Set(Menu, value, () =>
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Picture)!);
            using (Stream from = Avalonia.Platform.AssetLoader.Open(new Uri("avares://crystall/Assets/Crystall.png"))) using (FileStream to = File.Create(Picture)) from.CopyTo(to);
            Write(Menu, Entry(Updater.Image!, "io.github.nichtpio1.crystall", ""));
        });
    }
}
