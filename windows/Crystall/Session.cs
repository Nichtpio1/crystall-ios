using System.IO;
using System.Net.Sockets;
using System.Windows.Media.Imaging;
using Crystall.Link;

namespace Crystall;

/// <summary>The iPad this window belongs to: keeps in touch with it and tells the pages when something changed.</summary>
static class Session
{
    public static PairedPad? Paired { get; private set; }
    public static Pad? Pad { get; private set; }
    public static PadInfo? Info { get; private set; }
    public static Library? Library { get; private set; }
    public static string? Problem { get; private set; }
    /// <summary>On the window's thread.</summary>
    public static event Action? Changed;
    /// <summary>A short note at the bottom of the window.</summary>
    public static Action<string> Say = _ => { };
    /// <summary>The version chosen on the Worlds and Mods pages.</summary>
    public static string? Chosen;

    static readonly SemaphoreSlim Look = new(0);
    static int _round;

    public static void Choose(PairedPad? pad)
    {
        _round++;
        Pad?.Dispose();
        (Paired, Pad, Info, Library, Problem) = (pad, null, null, null, null);
        Pictures.Clear();
        if (pad is not null)
        {
            Settings.Now.Last = pad.Id;
            Settings.Save();
            _ = Follow(pad, _round);
        }
        Changed?.Invoke();
    }

    /// <summary>Asks again right away, for example after starting a game.</summary>
    public static void Refresh() => Look.Release();

    static async Task Follow(PairedPad pad, int round)
    {
        bool searched = false, moved = false;
        var tried = new HashSet<string>();
        while (round == _round)
        {
            try
            {
                Pad ??= new Pad(pad.Address, pad.Port, Settings.Now.Me, pad.OpenKey(), Environment.MachineName);
                PadInfo info = await Pad.StateAsync();
                if (round != _round) return;
                // After a game there may be other worlds and screenshots
                bool fresh = Library is null || Info is null || Info.Game is not null && info.Game is null;
                Info = info;
                Problem = null;
                searched = false;
                tried.Clear();
                if (moved || info.Name != pad.Name) { pad.Name = info.Name; moved = false; Settings.Save(); }
                if (fresh) Library = await Pad.LibraryAsync();
                if (round != _round) return;
                Changed?.Invoke();
            }
            catch (Exception e) when (e is IOException or SocketException or OperationCanceledException or PadException or ObjectDisposedException or System.Security.Cryptography.CryptographicException or System.Text.Json.JsonException)
            {
                if (round != _round) return;
                // Another iPad may have its address or its name now: that one does not know this PC
                bool forgotten = e is LinkBrokenException { Message: "not paired" } no && no.Peer == pad.Id;
                Info = null;
                Library = null;
                Problem = forgotten ? "This PC was removed on the device, or the pairing ended. Remove the device in Settings and pair again." : null;
                Pad?.Dispose();
                Pad = null;
                Changed?.Invoke();
                // Its address may be another one today
                if (!forgotten)
                {
                    tried.Add($"{pad.Address}:{pad.Port}");
                    List<FoundPad> found = await Finder.SearchAsync(TimeSpan.FromSeconds(searched ? 4 : 2));
                    if (round != _round) return;
                    if (found.Where(f => f.Name == pad.Name || Settings.Now.Pads.Count == 1 || f.Name.StartsWith(pad.Name + " (", StringComparison.Ordinal)).OrderByDescending(f => f.Name == pad.Name).FirstOrDefault(f => !tried.Contains($"{f.Address}:{f.Port}")) is { } next)
                    {
                        (pad.Address, pad.Port, moved) = (next.Address, next.Port, true);
                        continue;
                    }
                    tried.Clear();
                    if (!searched) { searched = true; continue; }
                }
            }
            await Look.WaitAsync(Info is null ? 3000 : 5000);
        }
    }

    /// <summary>Tells a device that this PC does not want to know it any more; false: it was not reached or is too old for that.</summary>
    public static async Task<bool> Leave(PairedPad pad)
    {
        try
        {
            using var link = new Pad(pad.Address, pad.Port, Settings.Now.Me, pad.OpenKey(), Environment.MachineName);
            await link.ForgetAsync();
            return true;
        }
        catch (LinkBrokenException e) when (e.Message == "not paired") { return true; }
        catch (Exception e) when (Expected(e) || e is System.Security.Cryptography.CryptographicException) { return false; }
    }

    public static async Task ReloadLibrary()
    {
        if (Pad is null) return;
        try { Library = await Pad.LibraryAsync(); Changed?.Invoke(); } catch (Exception e) when (Expected(e)) { }
    }

    public static bool Expected(Exception e) => e is IOException or SocketException or OperationCanceledException or PadException or ObjectDisposedException or UnauthorizedAccessException or InvalidOperationException or InvalidDataException or System.Text.Json.JsonException;

    /// <summary>Runs something with the iPad and says in plain words what went wrong.</summary>
    public static async Task<bool> Try(Func<Pad, Task> what)
    {
        if (Pad is not { } pad) { Say("The device is not connected."); return false; }
        try { await what(pad); return true; }
        catch (OperationCanceledException) { return false; }
        catch (Exception e) when (Expected(e)) { Say(e is PadException or InvalidOperationException ? e.Message : "That did not work: " + e.Message); return false; }
    }
}

/// <summary>Small pictures from the iPad, fetched once.</summary>
static class Pictures
{
    static readonly Dictionary<string, Task<BitmapSource?>> Known = [];
    static readonly SemaphoreSlim Few = new(3);

    public static void Clear() => Known.Clear();
    public static void Forget(string instance, string kind, string file) => Known.Remove($"{instance}|{kind}|{file}|400");

    public static Task<BitmapSource?> Get(string instance, string kind, string file, int width)
    {
        string name = $"{instance}|{kind}|{file}|{width}";
        if (Known.TryGetValue(name, out Task<BitmapSource?>? known) && !known.IsFaulted && !(known.IsCompleted && known.Result is null)) return known;
        return Known[name] = Load(instance, kind, file, width);
    }

    static async Task<BitmapSource?> Load(string instance, string kind, string file, int width)
    {
        if (Session.Pad is not { } pad) return null;
        await Few.WaitAsync();
        try { return await pad.PictureAsync(instance, kind, file, width) is { } data ? await Task.Run(() => Open(new MemoryStream(data), 0)) : null; }
        catch (Exception e) when (Session.Expected(e)) { return null; }
        finally { Few.Release(); }
    }

    public static BitmapSource? Open(Stream stream, int width)
    {
        try
        {
            using (stream)
            {
                var image = new BitmapImage();
                image.BeginInit();
                image.CacheOption = BitmapCacheOption.OnLoad;
                if (width > 0) image.DecodePixelWidth = width;
                image.StreamSource = stream;
                image.EndInit();
                image.Freeze();
                return image;
            }
        }
        catch (Exception e) when (e is NotSupportedException or IOException or FormatException or ArgumentException or OverflowException) { return null; } // not a picture
    }
}

static class Words
{
    public static string Size(long bytes) => bytes switch
    {
        >= 1L << 30 => (bytes / (double)(1L << 30)).ToString("0.0") + " GB",
        >= 1L << 20 => (bytes / (double)(1L << 20)).ToString(bytes < 10L << 20 ? "0.0" : "0") + " MB",
        _ => Math.Max(1, bytes >> 10) + " KB",
    };

    public static string When(long unix)
    {
        DateTime at = DateTimeOffset.FromUnixTimeSeconds(unix).LocalDateTime;
        int days = (DateTime.Today - at.Date).Days;
        return days switch { 0 => "today, " + at.ToString("HH:mm"), 1 => "yesterday, " + at.ToString("HH:mm"), > 1 and < 7 => days + " days ago", _ => at.ToString("d MMM yyyy") };
    }

    public static string Many(int count, string one) => count == 1 ? "1 " + one : $"{count} {one}s";
}
