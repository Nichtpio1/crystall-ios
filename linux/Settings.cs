using System.Security.Cryptography;
using System.Text.Json;

namespace Crystall;

sealed class PairedPad
{
    public Guid Id { get; set; }
    public string Name { get; set; } = "Device";
    public override string ToString() => Name;
    public string Address { get; set; } = "";
    public int Port { get; set; }
    /// <summary>The file is only for this user.</summary>
    public byte[] Key { get; set; } = [];
    public byte[] OpenKey() => Key;
}

/// <summary>A world's own date and when it was copied (Unix time).</summary>
sealed record Copied(long World, long At);

/// <summary>What the app remembers, in ~/.config/Crystall.</summary>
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
    /// <summary>The iPad's screen is black while this PC shows the game.</summary>
    public bool Dark { get; set; }
    /// <summary>0: as on the iPad, 1: this screen's shape at 720 lines, 2: this screen's size.</summary>
    public int GameSize { get; set; } = 1;
    /// <summary>What the game should draw, in pixels; zeros: its own choice. The stream shows at most 1920 x 1200.</summary>
    public (int Width, int Height) GamePixels(double width, double height)
    {
        if (GameSize == 0 || width < 1 || height < 1 || height > width) return (0, 0);
        double scale = GameSize == 1 ? 720 / height : Math.Min(1, Math.Min(1920 / width, 1200 / height));
        if (width * scale > 1920) scale = 1920 / width;
        return ((int)Math.Round(width * scale / 8) * 8, (int)Math.Round(height * scale / 8) * 8);
    }
    public int MouseSpeed { get; set; } = 100;
    public int KeepSeconds { get; set; } = 30;
    // DoNotVerify: without it a folder that is not there yet is no name at all
    public string Clips { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos, Environment.SpecialFolderOption.DoNotVerify), "Crystall");
    public string Pictures { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures, Environment.SpecialFolderOption.DoNotVerify), "Crystall");
    public string Backups { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments, Environment.SpecialFolderOption.DoNotVerify), "Crystall Backups");

    public bool LookForUpdates { get; set; } = true;
    /// <summary>Closing the window leaves the app in the tray.</summary>
    public bool StayInTray { get; set; }
    public bool DailyBackup { get; set; }
    /// <summary>The game folder on this PC that was chosen last.</summary>
    public string PcFolder { get; set; } = "";
    /// <summary>For each world.</summary>
    public int KeepBackups { get; set; } = 7;
    public Dictionary<string, Copied> BackedUp { get; set; } = [];

    public static Settings Now { get; private set; } = new();
    public static string Folder { get; } = Environment.GetEnvironmentVariable("CRYSTALL_DATA") is { Length: > 0 } other ? other
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData, Environment.SpecialFolderOption.DoNotVerify), "Crystall");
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
        Now.GameSize = Math.Clamp(Now.GameSize, 0, 2);
        Now.Volume = Math.Clamp(Now.Volume, 0, 100);
        Now.KeepSeconds = Math.Clamp(Now.KeepSeconds, 0, 120);
        Now.KeepBackups = Math.Clamp(Now.KeepBackups, 1, 100);
        Now.BackedUp ??= [];
    }

    public static void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            string part = FileName + ".part";
            File.Delete(part);
            // It holds the keys of the devices: nobody else on this computer may read it
            using (var file = new FileStream(part, new FileStreamOptions { Mode = FileMode.CreateNew, Access = FileAccess.Write, UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite }))
                JsonSerializer.Serialize(file, Now, Pretty);
            File.Move(part, FileName, true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
