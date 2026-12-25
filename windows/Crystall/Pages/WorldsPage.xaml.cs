using System.IO;
using System.Windows;
using System.Windows.Controls;
using Crystall.Link;
using Microsoft.Win32;

namespace Crystall.Pages;

public partial class WorldsPage : PadPage
{
    sealed record Entry(World World, string Instance)
    {
        public string Picture => $"{Instance}|world|{World.Folder}";
        public string More => $"Played {Words.When(World.Date)}, {Words.Size(World.Size)}";
        public string PlayName => "Play " + World.Folder;
        public string ToPcName => $"Copy {World.Folder} to this PC";
        public string BackUpName => "Back up " + World.Folder;
    }

    readonly MainWindow _window;
    CancellationTokenSource? _stop;
    Library? _shown;

    public WorldsPage(MainWindow window)
    {
        _window = window;
        InitializeComponent();
        Unloaded += (_, _) => _stop?.Cancel();
    }

    Instance? Chosen => Version.SelectedItem as Instance;

    protected override void Show()
    {
        Off.Visibility = If(Session.Library is null);
        All.Visibility = If(Session.Library is not null);
        if (Session.Library is not { } library || library == _shown) return;
        bool again = _shown is not null;
        _shown = library;
        Version.ItemsSource = library.Instances;
        Version.SelectedItem = library.Instances.FirstOrDefault(i => i.Key == Session.Chosen) ?? library.Instances.OrderByDescending(i => i.Worlds).FirstOrDefault();
        if (again) _ = LoadAsync(); // the same version is no new choice
    }

    void VersionChosen(object sender, SelectionChangedEventArgs e) { if (Chosen is { } one) { Session.Chosen = one.Key; _ = LoadAsync(); } }

    async Task LoadAsync()
    {
        if (Chosen is not { } instance) return;
        await Session.Try(async pad =>
        {
            List<World> worlds = await pad.WorldsAsync(instance.Key);
            if (instance != Chosen) return;
            List.ItemsSource = worlds.OrderByDescending(w => w.Date).Select(w => new Entry(w, instance.Key)).ToList();
            Empty.Visibility = If(worlds.Count == 0);
        });
    }

    static Entry Of(object sender) => (Entry)((Button)sender).Tag;

    async void Play(object sender, RoutedEventArgs e)
    {
        Entry entry = Of(sender);
        if (await Session.Try(pad => pad.PlayAsync(entry.Instance, entry.World.Folder))) { Session.Say($"{entry.World.Folder} is opening on your device."); _window.Open(0); }
        Session.Refresh();
    }

    async Task<bool> WorkAsync(string what, Func<Pad, IProgress<double>, CancellationToken, Task> work)
    {
        if (_stop is not null) { Session.Say("One after the other: something is still being copied."); return false; }
        _stop = new();
        BusyText.Text = what;
        BusyBar.Value = 0;
        Busy.Visibility = Visibility.Visible;
        try { return await Session.Try(pad => work(pad, new Progress<double>(v => BusyBar.Value = v), _stop.Token)); }
        finally { Busy.Visibility = Visibility.Collapsed; _stop = null; }
    }

    void Stop(object sender, RoutedEventArgs e) => _stop?.Cancel();

    static string BackupFile(Entry entry, DateTime now)
    {
        string safe = string.Concat(entry.World.Folder.Select(c => Path.GetInvalidFileNameChars().Contains(c) ? '_' : c));
        return Path.Combine(Settings.Now.Backups, $"{safe} {now:yyyy-MM-dd HH-mm-ss}.zip");
    }

    async void BackUp(object sender, RoutedEventArgs e)
    {
        Entry entry = Of(sender);
        Directory.CreateDirectory(Settings.Now.Backups);
        if (await WorkAsync("Backing up " + entry.World.Folder, (pad, p, c) => pad.GetAsync(entry.Instance, "world", entry.World.Folder, BackupFile(entry, DateTime.Now), p, c)))
            Session.Say($"{entry.World.Folder} is safe in {Settings.Now.Backups}.");
    }

    async void BackUpAll(object sender, RoutedEventArgs e)
    {
        if (List.ItemsSource is not List<Entry> { Count: > 0 } all) return;
        Directory.CreateDirectory(Settings.Now.Backups);
        DateTime now = DateTime.Now;
        if (await WorkAsync($"Backing up {Words.Many(all.Count, "world")}", async (pad, p, c) =>
            {
                double total = Math.Max(all.Sum(w => (double)w.World.Size), 1), before = 0;
                foreach (Entry entry in all)
                {
                    double start = before;
                    await pad.GetAsync(entry.Instance, "world", entry.World.Folder, BackupFile(entry, now), new Progress<double>(v => p.Report((start + v * entry.World.Size) / total)), c);
                    before += entry.World.Size;
                }
            })) Session.Say($"{Words.Many(all.Count, "world")} backed up to {Settings.Now.Backups}.");
    }

    async void SaveAs(object sender, RoutedEventArgs e)
    {
        Entry entry = Of(sender);
        var dialog = new SaveFileDialog { FileName = entry.World.Folder + ".zip", Filter = "Zip file|*.zip" };
        if (dialog.ShowDialog(_window) != true) return;
        if (await WorkAsync("Saving " + entry.World.Folder, (pad, p, c) => pad.GetAsync(entry.Instance, "world", entry.World.Folder, dialog.FileName, p, c))) Session.Say("Saved " + dialog.FileName);
    }

    // Asks which Minecraft on this PC it should go into
    async void ToThisPC(object sender, RoutedEventArgs e)
    {
        var button = (Button)sender;
        Entry entry = Of(sender);
        List<PcProfile> all = await Task.Run(PcMinecraft.Find);
        if (all.Count == 0) { Session.Say("No Minecraft Java was found on this PC."); return; }
        var menu = new ContextMenu { PlacementTarget = button, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        foreach (PcProfile to in all.OrderByDescending(p => p.Folder == Settings.Now.PcFolder))
        {
            var item = new MenuItem { Header = new TextBlock { Text = to.Title + (to.Version.Length > 0 ? ", " + to.Version : "") } };
            item.Click += async (_, _) =>
            {
                Settings.Now.PcFolder = to.Folder;
                string folder = "";
                if (await WorkAsync($"Copying {entry.World.Folder} to {to.Name}", async (pad, p, c) => folder = await PcMinecraft.BringAsync(pad, entry.Instance, entry.World.Folder, to, p, c)))
                    Session.Say($"{Path.GetFileName(folder)} is in {to.Name} now. Open it with the same Minecraft version or a newer one.");
            };
            menu.Items.Add(item);
        }
        menu.IsOpen = true;
    }

    async void Add(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog { Filter = "World as a zip|*.zip;*.mcworld", Multiselect = true };
        if (dialog.ShowDialog(_window) == true) await SendAsync(dialog.FileNames);
    }

    void Over(object sender, DragEventArgs e) { e.Effects = e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; }
    async void Dropped(object sender, DragEventArgs e) { if (e.Data.GetData(DataFormats.FileDrop) is string[] files) await SendAsync(files); }

    async Task SendAsync(string[] files)
    {
        if (Chosen is not { } instance) return;
        foreach (string file in files)
        {
            string name = "";
            if (!await WorkAsync($"Sending {Path.GetFileName(file)} to {instance.Name}", async (pad, p, c) => name = await pad.PutAsync(instance.Key, "world", file, p, c))) break;
            Session.Say($"{name} is on your device now, in {instance.Name}.");
        }
        await LoadAsync();
    }
}
