using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Crystall.Link;

namespace Crystall.Pages;

public partial class ShotsPage : PadPage
{
    sealed record Entry(string Name, string Title, string More, Shot? Shot, string? Path, BitmapSource? Local)
    {
        public string? Remote => Shot is null ? null : $"{Shot.Instance}|shot|{Shot.File}";
        public string Icon => Path?.EndsWith(".mp4", StringComparison.OrdinalIgnoreCase) == true ? "\uE714" : "\uE8B9";
        public string SecondName => Shot is null ? "Show in folder" : "Save to this PC";
        public string SecondIcon => Shot is null ? "\uE838" : "\uE896";
    }

    int _round;

    public ShotsPage() => InitializeComponent();

    Library? _shown;
    protected override void Show()
    {
        if (OnPad.IsChecked == true && Session.Library != _shown) _ = LoadAsync();
        else if (List.ItemsSource is null) _ = LoadAsync();
    }

    void Switched(object sender, RoutedEventArgs e) { if (IsLoaded) _ = LoadAsync(); }

    async Task LoadAsync()
    {
        int round = ++_round;
        _shown = Session.Library;
        List.ItemsSource = null;
        Empty.Visibility = Visibility.Collapsed;
        List<Entry> entries = [];
        string empty;
        if (OnPc.IsChecked == true)
        {
            empty = "Screenshots and clips you make while playing on this PC appear here.";
            entries = await Task.Run(() => new[] { Settings.Now.Pictures, Settings.Now.Clips }.Distinct().Where(Directory.Exists)
                .SelectMany(d => new DirectoryInfo(d).EnumerateFiles()).Where(f => f.Extension.ToLowerInvariant() is ".png" or ".jpg" or ".mp4")
                .OrderByDescending(f => f.LastWriteTimeUtc).Take(200)
                .Select(f => new Entry(f.Name, Path.GetFileNameWithoutExtension(f.Name), $"{Words.When(new DateTimeOffset(f.LastWriteTimeUtc).ToUnixTimeSeconds())}, {(f.Extension.Equals(".mp4", StringComparison.OrdinalIgnoreCase) ? "clip, " : "")}{Words.Size(f.Length)}", null, f.FullName,
                    f.Extension.Equals(".mp4", StringComparison.OrdinalIgnoreCase) ? Media.Thumbnail.Of(f.FullName, 400) : Pictures.Open(f.OpenRead(), 400))).ToList());
        }
        else
        {
            empty = Session.Library is null ? "Your screenshots appear here when the device is connected." : "There are no screenshots on the device yet. In Minecraft, F2 takes one.";
            if (Session.Library is { } library)
                await Session.Try(async pad => entries = [.. (await pad.ShotsAsync()).Select(s => new Entry(s.File, library.Instances.FirstOrDefault(i => i.Key == s.Instance)?.Name ?? s.Instance, $"{Words.When(s.Date)}, {Words.Size(s.Size)}", s, null, null))]);
        }
        if (round != _round) return;
        List.ItemsSource = entries;
        Empty.Text = empty;
        Empty.Visibility = If(entries.Count == 0);
    }

    static Entry Of(object sender) => (Entry)((Button)sender).Tag;

    static async Task<string?> SaveAsync(Entry entry)
    {
        string to = Path.Combine(Settings.Now.Pictures, entry.Title.Length > 0 ? string.Concat(entry.Title.Select(c => Path.GetInvalidFileNameChars().Contains(c) ? '_' : c)) + " " + Path.GetFileName(entry.Name) : Path.GetFileName(entry.Name));
        if (File.Exists(to)) return to;
        Directory.CreateDirectory(Settings.Now.Pictures);
        return await Session.Try(pad => pad.GetAsync(entry.Shot!.Instance, "shot", entry.Shot.File, to)) ? to : null;
    }

    async void OpenOne(object sender, RoutedEventArgs e)
    {
        Entry entry = Of(sender);
        if ((entry.Path ?? await SaveAsync(entry)) is not { } file) return;
        // Only pictures and clips, never something else that has such a name on the iPad
        if (Path.GetExtension(file).ToLowerInvariant() is ".png" or ".jpg" or ".jpeg" or ".mp4") Process.Start(new ProcessStartInfo(file) { UseShellExecute = true });
    }

    async void Second(object sender, RoutedEventArgs e)
    {
        Entry entry = Of(sender);
        if (entry.Path is { } file) Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{file}\""));
        else if (await SaveAsync(entry) is { } saved) Session.Say("Saved " + saved);
    }
}
