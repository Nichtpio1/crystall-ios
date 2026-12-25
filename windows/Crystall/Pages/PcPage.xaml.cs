using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Crystall.Link;

namespace Crystall.Pages;

/// <summary>The worlds, mods and packs of the launchers on this PC, to send to the iPad.</summary>
public partial class PcPage : PadPage
{
    sealed record Entry(string Name, string More, string Path, long Size, bool World, BitmapSource? Picture)
    {
        public Visibility IsWorld => If(World);
        public string SendName => $"Send {Name} to the device";
        public string FolderName => $"Show {Name} in Explorer";
    }

    CancellationTokenSource? _stop;
    Library? _shown;
    int _round;

    public PcPage()
    {
        InitializeComponent();
        Loaded += async (_, _) =>
        {
            if (Profile.ItemsSource is not null) return;
            List<PcProfile> all = await Task.Run(PcMinecraft.Find);
            None.Visibility = If(all.Count == 0);
            All.Visibility = If(all.Count > 0);
            Profile.ItemsSource = all;
            Profile.SelectedItem = all.FirstOrDefault(p => p.Folder == Settings.Now.PcFolder) ?? all.MaxBy(p => Directory.GetLastWriteTimeUtc(System.IO.Path.Combine(p.Folder, "saves"))); // where someone played last
        };
        Unloaded += (_, _) => _stop?.Cancel();
    }

    string Kind => (string)((ComboBoxItem)KindBox.SelectedItem).Tag;

    protected override void Show()
    {
        bool on = Session.Library is not null;
        ToText.Text = on ? "Send to" : "Connect the device to send something to it.";
        Target.Visibility = If(on);
        List.IsEnabled = AllButton.IsEnabled = on;
        if (Session.Library is not { } library || library == _shown) return;
        _shown = library;
        Target.ItemsSource = library.Instances;
        Target.SelectedItem = library.Instances.FirstOrDefault(i => i.Key == Session.Chosen) ?? library.Instances.FirstOrDefault();
    }

    void TargetChosen(object sender, SelectionChangedEventArgs e) { if (Target.SelectedItem is Instance one) Session.Chosen = one.Key; }

    async void Chose(object sender, SelectionChangedEventArgs e)
    {
        if (Profile?.SelectedItem is not PcProfile from) return;
        Settings.Now.PcFolder = from.Folder;
        string kind = Kind;
        int round = ++_round;
        List<Entry> all = await Task.Run(() => kind == "world"
            ? PcMinecraft.Worlds(from).Select(w => new Entry(w.Name, $"Played {Words.When(new DateTimeOffset(w.Played).ToUnixTimeSeconds())}, {Words.Size(w.Size)}{(w.Version.Length > 0 ? ", Minecraft " + w.Version : "")}", w.Folder, w.Size, true, Icon(w.Folder))).ToList()
            : PcMinecraft.Files(from, kind).Select(f => new Entry(f.Name, f.On ? Words.Size(f.Size) : "Off, " + Words.Size(f.Size), f.Path, f.Size, false, null)).ToList());
        if (round != _round) return;
        List.ItemsSource = all;
        AllButton.Visibility = If(all.Count > 1 && kind != "world");
        Empty.Text = kind switch { "world" => "This version has no worlds.", "mods" => "This version has no mods.", _ => "This version has no packs." };
        Empty.Visibility = If(all.Count == 0);
    }

    static BitmapSource? Icon(string world)
    {
        try { string file = System.IO.Path.Combine(world, "icon.png"); return File.Exists(file) ? Pictures.Open(File.OpenRead(file), 0) : null; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    void Stop(object sender, RoutedEventArgs e) => _stop?.Cancel();
    async void SendOne(object sender, RoutedEventArgs e) => await SendAsync([(Entry)((Button)sender).Tag]);
    async void SendAll(object sender, RoutedEventArgs e) { if (List.ItemsSource is List<Entry> { Count: > 0 } all) await SendAsync(all); }

    async Task SendAsync(List<Entry> what)
    {
        if (Target.SelectedItem is not Instance to) return;
        if (_stop is not null) { Session.Say("One after the other: something is still being copied."); return; }
        string kind = Kind;
        if (kind == "world" && PcMinecraft.IsOpen(what[0].Path)) { Session.Say($"{what[0].Name} is open in Minecraft. Leave the world first, so everything is saved."); return; }
        _stop = new();
        Busy.Visibility = Visibility.Visible;
        BusyBar.Value = 0;
        int sent = 0, skipped = 0;
        string name = what[0].Name;
        double total = Math.Max(1, what.Sum(w => (double)w.Size)), before = 0;
        try
        {
            CancellationToken cancel = _stop.Token;
            bool fine = await Session.Try(async pad =>
            {
                HashSet<string> there = kind == "world" ? [] : [.. (await pad.AddOnsAsync(to.Key, kind, cancel)).Select(a => a.File)];
                foreach (Entry one in what)
                {
                    double start = before;
                    before += one.Size;
                    // What is there already stays as it is, a mod that is off here does not go over with the others
                    if (there.Contains(one.Name) || what.Count > 1 && one.Name.EndsWith(".disabled", StringComparison.OrdinalIgnoreCase)) { skipped++; continue; }
                    if (one.Name.EndsWith(".disabled", StringComparison.OrdinalIgnoreCase)) throw new PadException($"{one.Name} is switched off on this PC. Switch it on in your launcher first.");
                    BusyText.Text = $"Sending {one.Name} to {to.Name}";
                    name = await pad.PutAsync(to.Key, kind, one.Path, new Progress<double>(v => BusyBar.Value = (start + v * one.Size) / total), cancel);
                    sent++;
                }
            });
            if (sent > 0 && what.Count > 1) Session.Say($"{Words.Many(sent, "file")} sent to {to.Name}{(skipped > 0 ? $", {skipped} skipped" : "")}.");
            else if (sent > 0) Session.Say($"{name} is on your device now, in {to.Name}.");
            else if (fine) Session.Say(what.Count > 1 ? "Everything is on the device already." : $"{name} is on the device already.");
        }
        finally { Busy.Visibility = Visibility.Collapsed; _stop = null; }
        if (sent > 0) await Session.ReloadLibrary();
    }

    void OpenFolder(object sender, RoutedEventArgs e)
    {
        try { System.Diagnostics.Process.Start("explorer.exe", $"/select,\"{((Entry)((Button)sender).Tag).Path}\"")?.Dispose(); }
        catch (Exception x) when (x is System.ComponentModel.Win32Exception or InvalidOperationException) { }
    }
}
