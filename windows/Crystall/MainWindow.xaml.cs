using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Crystall.Pages;

namespace Crystall;

public partial class MainWindow : Window
{
    readonly List<(Button Button, TextBlock Icon, Func<UserControl> Make)> _links = [];
    readonly DispatcherTimer _note = new() { Interval = TimeSpan.FromSeconds(4) };

    public MainWindow()
    {
        InitializeComponent();
        Link("\uE80F", "Home", () => new HomePage(this));
        Link("\uE909", "Worlds", () => new WorldsPage(this));
        Link("\uE8B9", "Screenshots and clips", () => new ShotsPage());
        Link("\uE74C", "Mods and packs", () => new ModsPage());
        Link("\uE7FC", "Streaming", () => new StreamPage());
        Link("\uE713", "Settings", () => new SettingsPage(this));
        _note.Tick += (_, _) => { _note.Stop(); Note.Visibility = Visibility.Collapsed; };
        Session.Say = text => Dispatcher.BeginInvoke(() => { NoteText.Text = text; Note.Visibility = Visibility.Visible; _note.Stop(); _note.Start(); });
        Session.Changed += ShowDevice;
        Session.Choose(Settings.Now.Pads.FirstOrDefault(p => p.Id == Settings.Now.Last) ?? Settings.Now.Pads.FirstOrDefault());
        Open(0);
        Closed += (_, _) => { Session.Choose(null); Settings.Save(); };
    }

    void Link(string icon, string name, Func<UserControl> make)
    {
        var picture = new TextBlock { Text = icon, Style = (Style)FindResource("IconText"), Width = 30 };
        var content = new DockPanel();
        content.Children.Add(picture);
        content.Children.Add(new TextBlock { Text = name, VerticalAlignment = VerticalAlignment.Center });
        var button = new Button { Style = (Style)FindResource("Plain"), Content = content, Padding = new(13, 9, 8, 9), Margin = new(0, 0, 0, 2) };
        int index = _links.Count;
        button.Click += (_, _) => Open(index);
        Links.Children.Add(button);
        _links.Add((button, picture, make));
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

    void OpenDevices(object sender, RoutedEventArgs e) => Open(5);

    void ShowDevice()
    {
        bool on = Session.Info is not null;
        Dot.Fill = (Brush)FindResource(on ? "Good" : "Text2");
        DeviceName.Text = Session.Paired?.Name ?? "No iPad yet";
        DeviceState.Text = Session.Info is { } info ? $"Battery {info.Battery} %{(info.Charging ? ", charging" : "")}\n{Words.Size(info.Free)} free"
            : Session.Paired is null ? "Pair one to start" : "Not connected";
    }
}
