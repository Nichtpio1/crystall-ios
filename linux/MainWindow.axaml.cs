using Avalonia.Automation;
using Avalonia.Platform;
using Crystall.Pages;

namespace Crystall;

public partial class MainWindow : Window
{
    readonly List<(Button Button, Glyph Icon, Func<UserControl> Make)> _links = [];
    readonly DispatcherTimer _note = new() { Interval = TimeSpan.FromSeconds(4) };
    TrayIcon? _tray;
    bool _quit, _low;

    public MainWindow()
    {
        InitializeComponent();
        Link("home", "Home", () => new HomePage(this));
        Link("globe", "Worlds", () => new WorldsPage(this));
        Link("pc", "This PC", () => new PcPage());
        Link("picture", "Screenshots and clips", () => new ShotsPage());
        Link("package", "Mods and packs", () => new ModsPage());
        Link("download", "Get mods", () => new GetPage());
        Link("gamepad", "Streaming", () => new StreamPage());
        Link("chart", "Benchmark", () => new BenchPage());
        Link("gear", "Settings", () => new SettingsPage(this));
        _note.Tick += (_, _) => { _note.Stop(); Note.IsVisible = false; };
        Session.Say = text => Dispatcher.UIThread.Post(() => { NoteText.Text = text; Note.IsVisible = true; _note.Stop(); _note.Start(); });
        Session.Changed += ShowDevice;
        Updater.Changed += ShowUpdate;
        Session.Choose(Settings.Now.Pads.FirstOrDefault(p => p.Id == Settings.Now.Last) ?? Settings.Now.Pads.FirstOrDefault());
        // Tests look at one page after the other
        Open(int.TryParse(Environment.GetEnvironmentVariable("CRYSTALL_PAGE"), out int page) ? Math.Clamp(page, 0, _links.Count - 1) : 0);
        Closing += (_, e) =>
        {
            if (_quit || !Settings.Now.StayInTray || e.CloseReason is WindowCloseReason.OSShutdown or WindowCloseReason.ApplicationShutdown) return;
            e.Cancel = true;
            InTray();
        };
        Closed += (_, _) => { if (_tray is not null) _tray.IsVisible = false; Session.Choose(null, false); App.End(); };
    }

    /// <summary>Only the icon beside the clock, where the desktop shows such icons. Opening Crystall again brings the window back anyway.</summary>
    public void InTray()
    {
        if (_tray is null)
        {
            var menu = new NativeMenu();
            var open = new NativeMenuItem("Open Crystall");
            open.Click += (_, _) => ToFront();
            var close = new NativeMenuItem("Close Crystall");
            close.Click += (_, _) => Quit();
            menu.Items.Add(open);
            menu.Items.Add(close);
            _tray = new() { Icon = new WindowIcon(AssetLoader.Open(new Uri("avares://crystall/Assets/Crystall.png"))), ToolTipText = "Crystall", Menu = menu };
            _tray.Clicked += (_, _) => ToFront();
            TrayIcon.SetIcons(Application.Current!, [_tray]);
        }
        _tray.IsVisible = true;
        Hide();
    }

    public void ToFront()
    {
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        if (_tray is not null) _tray.IsVisible = false;
    }

    public void Quit() { _quit = true; Session.Choose(null, false); App.End(); }

    void ShowUpdate()
    {
        UpdateBox.IsVisible = Updater.Ready is not null && Updater.Installed;
        UpdateText.Text = $"Update to {Updater.Ready?.Version}";
    }

    async void InstallUpdate(object sender, RoutedEventArgs e)
    {
        UpdateBox.IsEnabled = false;
        if (await Updater.InstallAsync(new Progress<double>(v => UpdateText.Text = $"Downloading, {v * 100:0} %"))) { Quit(); return; }
        UpdateBox.IsEnabled = true;
        ShowUpdate();
    }

    void Tell(string text) { if (IsVisible) Session.Say(text); else Files.Run("notify-send", "-a", "Crystall", "Crystall", text); }

    void Link(string icon, string name, Func<UserControl> make)
    {
        var picture = new Glyph { Kind = icon, Margin = new(0, 0, 13, 0) };
        var content = new DockPanel();
        content.Children.Add(picture);
        content.Children.Add(new TextBlock { Text = name, VerticalAlignment = Avalonia.Layout.VerticalAlignment.Center });
        var button = new Button { Content = content, Padding = new(13, 9, 8, 9), Margin = new(0, 0, 0, 2) };
        button.Classes.Add("Plain");
        AutomationProperties.SetName(button, name);
        int index = _links.Count;
        button.Click += (_, _) => Open(index);
        Links.Children.Add(button);
        _links.Add((button, picture, make));
    }

    public void Open(int page)
    {
        for (int i = 0; i < _links.Count; i++)
        {
            _links[i].Button.Background = i == page ? (IBrush)this.FindResource("Card")! : Brushes.Transparent;
            _links[i].Icon.Foreground = (IBrush)this.FindResource(i == page ? "AccentText" : "Text2")!;
        }
        Page.Content = _links[page].Make();
    }

    void OpenDevices(object sender, RoutedEventArgs e) => Open(_links.Count - 1);

    void ShowDevice()
    {
        bool on = Session.Info is not null;
        AutoBackup.Look();
        if (Session.Info is { Battery: <= 15, Charging: false } low) { if (!_low) Tell($"{low.Name} has only {low.Battery} % battery left."); _low = true; }
        else if (on) _low = false;
        Dot.Fill = (IBrush)this.FindResource(on ? "Good" : "Text2")!;
        DeviceName.Text = Session.Paired?.Name ?? "No device yet";
        DeviceState.Text = Session.Info is { } info ? $"Battery {info.Battery} %{(info.Charging ? ", charging" : "")}\n{Words.Size(info.Free)} free"
            : Session.Paired is null ? "Pair one to start" : "Not connected";
    }
}
