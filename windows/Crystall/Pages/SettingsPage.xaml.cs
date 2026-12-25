using System.Windows;
using System.Windows.Controls;
using Crystall.Link;
using Microsoft.Win32;

namespace Crystall.Pages;

public partial class SettingsPage : PadPage
{
    readonly MainWindow _window;

    public SettingsPage(MainWindow window)
    {
        _window = window;
        InitializeComponent();
        (BackupBox.IsChecked, TrayBox.IsChecked, StartBox.IsChecked) = (Settings.Now.DailyBackup, Settings.Now.StayInTray, Startup.On);
        // Opening by itself needs a place that stays
        StartBox.IsEnabled = Updater.Installed;
        UpdateText.Text = Updater.Ready is { } ready ? $"Version {ready.Version} is ready." : "Crystall looks for a new version once a day.";
        _ready = true;
        VersionText.Text = "Crystall for Windows " + typeof(App).Assembly.GetName().Version!.ToString(3) + " (beta)";
    }

    readonly bool _ready;
    void Switched(object sender, RoutedEventArgs e)
    {
        if (!_ready) return;
        (Settings.Now.DailyBackup, Settings.Now.StayInTray) = (BackupBox.IsChecked == true, TrayBox.IsChecked == true);
        Settings.Save();
        if (sender == StartBox) Startup.On = StartBox.IsChecked == true;
        if (sender == BackupBox) AutoBackup.Now();
    }

    async void LookForUpdate(object sender, RoutedEventArgs e)
    {
        UpdateText.Text = "Looking…";
        UpdateText.Text = await Updater.LookAsync();
        if (Updater.Ready is not null && !Updater.Installed) UpdateText.Text += " Get the installer from the website.";
    }

    void OpenLog(object sender, RoutedEventArgs e)
    {
        if (Session.Pad is null) { Session.Say("The device is not connected."); return; }
        new LogWindow { Owner = _window }.Show();
    }

    int _count = -1;
    protected override void Show()
    {
        Pads.ItemsSource = Settings.Now.Pads.ToList();
        if (_count >= 0 && Settings.Now.Pads.Count > _count) { Pairing.Content = null; AddButton.Visibility = Visibility.Visible; }
        _count = Settings.Now.Pads.Count;
        PicturesText.Text = Settings.Now.Pictures;
        ClipsText.Text = Settings.Now.Clips;
        BackupsText.Text = Settings.Now.Backups;
        _ = ShowPcs();
    }

    /// <summary>A PC in the list.</summary>
    sealed record PcRow(Pc Pc)
    {
        public string Name => Pc.Name;
        public override string ToString() => Name; // for screen readers
        public string About => Pc.Blocked ? "Blocked: it cannot connect or ask for a code" : Pc.Me ? "This PC" : Pc.On ? "Connected now"
            : Pc.Seen > 0 ? $"Last connected {DateTimeOffset.FromUnixTimeSeconds(Pc.Seen).LocalDateTime:g}" : "Not connected since the last update";
        public string BlockText => Pc.Blocked ? "Unblock" : "Block";
        public Visibility BlockShown => If(!Pc.Me);
        public Visibility RemoveShown => If(!Pc.Me && !Pc.Blocked);
    }

    bool _asking;
    async Task ShowPcs()
    {
        if (Session.Pad is not { } pad || Session.Info is not { } info) { PcPart.Visibility = Visibility.Collapsed; return; }
        if (_asking) return;
        _asking = true;
        try
        {
            PcList all = await pad.PcsAsync();
            if (Session.Pad != pad) return;
            List<PcRow> rows = [.. all.Pcs.Select(p => new PcRow(p))];
            // The same list again would take the focus from its buttons
            if (Pcs.ItemsSource is not List<PcRow> old || !old.SequenceEqual(rows)) Pcs.ItemsSource = rows;
            _day = all.Day;
            DayBox.IsChecked = _day;
            PcNote.Text = "Everyone who paired a PC with this device. A PC you remove is disconnected right away and needs a new code; a blocked one cannot even ask for one.";
            DayRow.Visibility = Visibility.Visible;
        }
        catch (PadException)
        {
            PcNote.Text = "Update Crystall on this device to 1.0b96 or newer to see, remove and block its PCs here.";
            Pcs.ItemsSource = null;
            DayRow.Visibility = Visibility.Collapsed;
        }
        catch (Exception e) when (Session.Expected(e)) { return; }
        finally { _asking = false; }
        PcHead.Text = $"PCs that can use {info.Name}";
        PcPart.Visibility = Visibility.Visible;
    }

    async void RemovePc(object sender, RoutedEventArgs e)
    {
        Pc pc = ((PcRow)((Button)sender).Tag).Pc;
        if (!Sure($"Remove {pc.Name}? It is disconnected right away and needs a new code to come back.")) return;
        if (await Session.Try(pad => pad.ForgetAsync(pc.Id))) Session.Say($"{pc.Name} was removed.");
        await ShowPcs();
    }

    async void Block(object sender, RoutedEventArgs e)
    {
        Pc pc = ((PcRow)((Button)sender).Tag).Pc;
        if (!pc.Blocked && !Sure($"Block {pc.Name}? It is disconnected right away and cannot ask for a code any more.")) return;
        if (await Session.Try(pad => pad.BlockAsync(pc.Id, !pc.Blocked))) Session.Say(pc.Blocked ? $"{pc.Name} may ask for a code again." : $"{pc.Name} is blocked.");
        await ShowPcs();
    }

    bool _day; // as the device has it
    async void DayChanged(object sender, RoutedEventArgs e)
    {
        bool on = DayBox.IsChecked == true;
        if (on == _day) return;
        _day = on;
        await Session.Try(pad => pad.DayAsync(on));
        await ShowPcs();
    }

    bool Sure(string question) => MessageBox.Show(_window, question, "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) == MessageBoxResult.OK;

    void Use(object sender, RoutedEventArgs e) { Session.Choose((PairedPad)((Button)sender).Tag); _window.Open(0); }

    async void Forget(object sender, RoutedEventArgs e)
    {
        var pad = (PairedPad)((Button)sender).Tag;
        if (!Sure($"Remove {pad.Name}? To use it again you pair it with a new code.")) return;
        Settings.Now.Pads.Remove(pad);
        Settings.Save();
        if (Session.Paired == pad) Session.Choose(Settings.Now.Pads.FirstOrDefault());
        Show();
        // The device forgets this PC as well, if it can be reached
        bool told = await Session.Leave(pad);
        Session.Say(told ? $"{pad.Name} was removed." : $"{pad.Name} was removed here. It is not reachable now: remove this PC there too, in Crystall's settings under Paired PCs.");
    }

    void AddPad(object sender, RoutedEventArgs e) { Pairing.Content = new PairPanel(); AddButton.Visibility = Visibility.Collapsed; }

    void Change(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog();
        if (dialog.ShowDialog(_window) != true) return;
        switch ((string)((Button)sender).Tag)
        {
            case "Pictures": Settings.Now.Pictures = dialog.FolderName; break;
            case "Clips": Settings.Now.Clips = dialog.FolderName; break;
            default: Settings.Now.Backups = dialog.FolderName; break;
        }
        Settings.Save();
        Show();
    }
}
