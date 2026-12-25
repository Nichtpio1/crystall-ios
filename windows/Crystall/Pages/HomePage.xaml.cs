using System.Windows;
using System.Windows.Controls;
using Crystall.Link;

namespace Crystall.Pages;

public partial class HomePage : PadPage
{
    sealed record Entry(string Name, string More, string Icon, string Picture, string? Instance, string? Game, bool CanStart, string? Steam = null)
    {
        public string StartName => "Start " + Name;
        public Visibility OnPC => Steam is { Length: > 0 } id && id.All(char.IsAsciiDigit) ? Visibility.Visible : Visibility.Collapsed;
    }

    readonly MainWindow _window;

    public HomePage(MainWindow window)
    {
        _window = window;
        InitializeComponent();
    }

    protected override void Show()
    {
        bool none = Session.Paired is null, here = Session.Info is not null;
        Head.Text = none ? "Connect your device" : "Home";
        Pairing.Visibility = If(none);
        if (none && Pairing.Content is null) Pairing.Content = new PairPanel();
        if (!none) Pairing.Content = null;
        Away.Visibility = If(!none && !here);
        Here.Visibility = If(here);
        if (Session.Problem is { } problem) AwayText.Text = problem;
        if (Session.Info is not { } info) return;
        NowSmall.Text = info.Game is null ? "On your " + info.Name : "Running on your " + info.Name;
        NowBig.Text = info.Game ?? "No game is running";
        NowMore.Text = info.Android ? "Start a version here to play it on the device. Crystall for Android cannot show its game on a PC yet."
            : info.Game is null ? "Start one here or on the device, then play it on this PC."
            : info.Streamable ? "Picture, sound and your keyboard, mouse or controller are on this PC."
            : "The game is still starting.";
        Play.IsEnabled = info.Streamable;
        Play.Visibility = If(!info.Android);
        var entries = new List<Entry>();
        bool free = info.Game is null;
        if (Session.Library is { } library)
        {
            entries.AddRange(library.Games.Select(g => new Entry(g.Title, "Steam version", "\uE7FC", "", null, g.Id, free, g.Steam)));
            entries.AddRange(library.Instances.Select(i => new Entry(i.Name, i.Version, "\uE7B8", i.Key + "|icon|", i.Key, null, free)));
        }
        if (Games.ItemsSource is not List<Entry> old || !old.SequenceEqual(entries)) Games.ItemsSource = entries;
    }

    void OpenStream(object sender, RoutedEventArgs e) => PlayWindow.Open(_window);

    // The PC's own graphics card and processor, nothing translated and nothing sent over the Wi-Fi
    void OnThisPC(object sender, RoutedEventArgs e)
    {
        var entry = (Entry)((Button)sender).Tag;
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("steam://rungameid/" + entry.Steam) { UseShellExecute = true })?.Dispose();
            Session.Say($"Steam starts {entry.Name} on this PC. Close it on the device first, so the newest save is in the Steam Cloud.");
        }
        catch (Exception x) when (x is System.ComponentModel.Win32Exception or InvalidOperationException) { Session.Say("Steam is not installed on this PC."); }
    }

    async void Start(object sender, RoutedEventArgs e)
    {
        var entry = (Entry)((Button)sender).Tag;
        var size = PlayWindow.GamePixels(this);
        if (await Session.Try(pad => entry.Game is { } game ? pad.PlayGameAsync(game, size.Width, size.Height) : pad.PlayAsync(entry.Instance!))) Session.Say($"{entry.Name} is starting on your device." + (Session.Info?.Android == true ? " It connects again when you are back in Crystall." : ""));
        Session.Refresh();
    }
}
