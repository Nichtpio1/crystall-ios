using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Crystall.Pages;

namespace Crystall;

public partial class MainWindow : Window
{
    readonly List<(Button Button, TextBlock Icon, Func<UserControl> Make, string Name)> _links = [];
    readonly DispatcherTimer _note = new() { Interval = TimeSpan.FromSeconds(4) };

    public MainWindow()
    {
        InitializeComponent();
        Link("\uE80F", "Home", () => new HomePage(this));
        Link("\uE768", "Minecraft", () => new LauncherPage(this));
        Link("\uE909", "Worlds", () => new WorldsPage(this));
        Link("\uE7F8", "This PC", () => new PcPage());
        Link("\uE8B9", "Screenshots and clips", () => new ShotsPage());
        Link("\uE74C", "Mods and packs", () => new ModsPage());
        Link("\uE896", "Get mods", () => new GetPage());
        Link("\uE7FC", "Streaming", () => new StreamPage());
        Link("\uEC4A", "Benchmark", () => new BenchPage());
        Link("\uE713", "Settings", () => new SettingsPage(this));
        _note.Tick += (_, _) => { _note.Stop(); Note.Visibility = Visibility.Collapsed; };
        Session.Say = text => Dispatcher.BeginInvoke(() => { NoteText.Text = text; Note.Visibility = Visibility.Visible; _note.Stop(); _note.Start(); });
        Session.Changed += ShowDevice;
        Session.Choose(Settings.Now.Pads.FirstOrDefault(p => p.Id == Settings.Now.Last) ?? Settings.Now.Pads.FirstOrDefault());
        Open(0);
        Closed += (_, _) => { _tray?.Dispose(); Session.Choose(null); Settings.Save(); };
        Closing += (_, e) =>
        {
            if (_quit || !Settings.Now.StayInTray) return;
            e.Cancel = true;
            InTray();
        };
        // Windows shuts down: no hiding then
        Application.Current.SessionEnding += (_, _) => _quit = true;
        Updater.Changed += ShowUpdate;
        Games.Load();
        Games.Crashed += one =>
        {
            ToFront();
            if (MessageBox.Show(this, $"{one.Name} ended with an error. Look at its log?", "Crystall", MessageBoxButton.YesNo, MessageBoxImage.Warning) == MessageBoxResult.Yes) LogWindow.Of(one).Show();
        };
    }

    System.Windows.Forms.NotifyIcon? _tray;
    bool _quit, _low;

    /// <summary>Only the icon beside the clock.</summary>
    public void InTray()
    {
        if (_tray is null)
        {
            var menu = new System.Windows.Forms.ContextMenuStrip();
            menu.Items.Add("Open Crystall", null, (_, _) => ToFront());
            menu.Items.Add("Close Crystall", null, (_, _) => Quit());
            using Stream icon = Application.GetResourceStream(new Uri("pack://application:,,,/Assets/Crystall.ico")).Stream;
            _tray = new() { Icon = new System.Drawing.Icon(icon, System.Windows.Forms.SystemInformation.SmallIconSize), Text = "Crystall", ContextMenuStrip = menu };
            _tray.MouseClick += (_, e) => { if (e.Button == System.Windows.Forms.MouseButtons.Left) ToFront(); };
        }
        _tray.Visible = true;
        Hide();
    }

    public void ToFront()
    {
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        if (_tray is not null) _tray.Visible = false;
    }

    public void Quit() { _quit = true; Close(); Application.Current.Shutdown(); }

    void ShowUpdate()
    {
        UpdateBox.Visibility = Updater.Ready is not null && Updater.Installed ? Visibility.Visible : Visibility.Collapsed;
        UpdateText.Text = $"Update to {Updater.Ready?.Version}";
    }

    async void InstallUpdate(object sender, RoutedEventArgs e)
    {
        UpdateBox.IsEnabled = false;
        if (await Updater.InstallAsync(new Progress<double>(v => UpdateText.Text = $"Downloading, {v * 100:0} %"))) { Quit(); return; }
        UpdateBox.IsEnabled = true;
        ShowUpdate();
    }

    void Tell(string text)
    {
        if (_tray is { Visible: true } tray) tray.ShowBalloonTip(5000, "Crystall", text, System.Windows.Forms.ToolTipIcon.None);
        else Session.Say(text);
    }

    void Link(string icon, string name, Func<UserControl> make)
    {
        var picture = new TextBlock { Text = icon, Style = (Style)FindResource("IconText"), Width = 30 };
        var content = new DockPanel();
        content.Children.Add(picture);
        content.Children.Add(new TextBlock { Text = name, VerticalAlignment = VerticalAlignment.Center });
        var button = new Button { Style = (Style)FindResource("Plain"), Content = content, Padding = new(13, 9, 8, 9), Margin = new(0, 0, 0, 2) };
        System.Windows.Automation.AutomationProperties.SetName(button, name);
        int index = _links.Count;
        button.Click += (_, _) => Open(index);
        Links.Children.Add(button);
        _links.Add((button, picture, make, name));
    }

    public void Open(int page)
    {
        for (int i = 0; i < _links.Count; i++)
        {
            _links[i].Button.Background = i == page ? (Brush)FindResource("Card") : Brushes.Transparent;
            _links[i].Icon.Foreground = (Brush)FindResource(i == page ? "AccentText" : "Text2");
        }
        Page.Content = _links[page].Make();
    }

    public void Open(string name) => Open(_links.FindIndex(l => l.Name == name));

    void OpenDevices(object sender, RoutedEventArgs e) => Open(_links.Count - 1);

    void ShowDevice()
    {
        bool on = Session.Info is not null;
        AutoBackup.Look();
        if (Session.Info is { Battery: <= 15, Charging: false } low) { if (!_low) Tell($"{low.Name} has only {low.Battery} % battery left."); _low = true; }
        else if (on) _low = false;
        Dot.Fill = (Brush)FindResource(on ? "Good" : "Text2");
        DeviceName.Text = Session.Paired?.Name ?? "No device yet";
        DeviceState.Text = Session.Info is { } info ? $"Battery {info.Battery} %{(info.Charging ? ", charging" : "")}\n{Words.Size(info.Free)} free"
            : Session.Paired is null ? "Pair one to start" : "Not connected";
    }
}
