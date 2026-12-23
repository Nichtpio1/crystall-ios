using System.IO;
using System.Security.Cryptography;
using System.Text.Json;

namespace Crystall;

sealed class PairedPad
{
    public Guid Id { get; set; }
    public string Name { get; set; } = "iPad";
    public string Address { get; set; } = "";
    public int Port { get; set; }
    /// <summary>Locked with this Windows account (DPAPI).</summary>
    public byte[] Key { get; set; } = [];
    public byte[] OpenKey() => ProtectedData.Unprotect(Key, null, DataProtectionScope.CurrentUser);
}

/// <summary>What the app remembers, in %APPDATA%\Crystall.</summary>
sealed class Settings
{
    public Guid Me { get; set; } = Guid.NewGuid();
    public List<PairedPad> Pads { get; set; } = [];
    public Guid Last { get; set; }

    public int Height { get; set; } = 1200;
    public int Framerate { get; set; } = 60;
    public int Megabits { get; set; } = 15;
    /// <summary>0: this PC, 1: the iPad, 2: both.</summary>
    public int Sound { get; set; }
    public int Volume { get; set; } = 100;
    public bool Stats { get; set; } = true;
    public bool FullScreen { get; set; }
    public int MouseSpeed { get; set; } = 100;
    public int KeepSeconds { get; set; } = 30;
    public string Clips { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "Crystall");
    public string Pictures { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Crystall");
    public string Backups { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "Crystall Backups");

    public static Settings Now { get; private set; } = new();
    public static string Folder { get; } = Environment.GetEnvironmentVariable("CRYSTALL_DATA") is { Length: > 0 } other ? other
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Crystall");
    static string FileName => Path.Combine(Folder, "settings.json");
    static readonly JsonSerializerOptions Pretty = new() { WriteIndented = true };

    public static void Load()
    {
        try { if (File.Exists(FileName)) Now = JsonSerializer.Deserialize<Settings>(File.ReadAllText(FileName)) ?? new(); }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { }
        Now.Height = Math.Clamp(Now.Height, 480, 1200);
        Now.Megabits = Math.Clamp(Now.Megabits, 3, 40);
        Now.Framerate = Now.Framerate == 30 ? 30 : 60;
        Now.MouseSpeed = Math.Clamp(Now.MouseSpeed, 20, 300);
        Now.Volume = Math.Clamp(Now.Volume, 0, 100);
        Now.KeepSeconds = Math.Clamp(Now.KeepSeconds, 0, 120);
    }

    public static void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            string part = FileName + ".part";
            File.WriteAllText(part, JsonSerializer.Serialize(Now, Pretty));
            File.Move(part, FileName, true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
