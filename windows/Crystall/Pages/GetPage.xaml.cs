using System.IO;
using System.Net.Http;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Crystall.Link;

namespace Crystall.Pages;

/// <summary>Mods and packs from modrinth.com, sent to a version on the iPad with everything they need.</summary>
public partial class GetPage : PadPage
{
    sealed record Entry(Project Project)
    {
        public string Title => Project.Title;
        public override string ToString() => Title;
        public string About => Project.About;
        public string More => $"{Project.Downloads:N0} downloads";
        public string GetName => "Send " + Title + " to the device";
        public BitmapImage? Icon { get; } = Picture(Project.Icon);
        static BitmapImage? Picture(string? from)
        {
            if (from is null) return null;
            var image = new BitmapImage();
            image.BeginInit();
            image.UriSource = new(from);
            image.DecodePixelWidth = 96;
            image.EndInit();
            return image;
        }
    }

    readonly Modrinth _modrinth = new(Updater.Web);
    CancellationTokenSource? _search;
    Library? _shown;
    bool _busy;

    public GetPage()
    {
        InitializeComponent();
        Unloaded += (_, _) => _search?.Cancel();
    }

    Instance? Chosen => Version.SelectedItem as Instance;
    string Kind => (string)((ComboBoxItem)KindBox.SelectedItem).Tag;

    protected override void Show()
    {
        Off.Visibility = If(Session.Library is null);
        Top.Visibility = Scroll.Visibility = If(Session.Library is not null);
        if (Session.Library is not { } library || library == _shown) return;
        _shown = library;
        Version.ItemsSource = library.Instances;
        Version.SelectedItem = library.Instances.FirstOrDefault(i => i.Key == Session.Chosen) ?? library.Instances.FirstOrDefault(i => Modrinth.Read(i.Version).Loader is not null) ?? library.Instances.FirstOrDefault();
    }

    void Chose(object sender, SelectionChangedEventArgs e) { if (Chosen is { } one) { Session.Chosen = one.Key; _ = SearchAsync(0); } }
    void Typed(object sender, TextChangedEventArgs e) => _ = SearchAsync(350);

    async Task SearchAsync(int wait)
    {
        _search?.Cancel();
        if (Chosen is not { } instance) return;
        CancellationTokenSource search = _search = new();
        var (minecraft, loader) = Modrinth.Read(instance.Version);
        string kind = Kind;
        if (kind == "mods" && loader is null)
        {
            Note.Text = $"{instance.Name} is Minecraft without a mod loader. Choose a version with Fabric, Quilt, Forge or NeoForge.";
            List.ItemsSource = null;
            return;
        }
        try
        {
            await Task.Delay(wait, search.Token);
            List<Project> found = await _modrinth.SearchAsync(Words.Text.Trim(), kind, instance.Version, search.Token);
            List.ItemsSource = found.Select(p => new Entry(p)).ToList();
            Scroll.ScrollToTop();
            Note.Text = found.Count == 0 ? $"Nothing found for {minecraft}." : $"From modrinth.com, for Minecraft {minecraft}{(loader is null || kind != "mods" ? "" : " with " + char.ToUpper(loader[0]) + loader[1..])}. Not every mod works on a phone or tablet.";
        }
        catch (OperationCanceledException) when (search.IsCancellationRequested) { }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException or System.Text.Json.JsonException) { Note.Text = "Modrinth does not answer. Is this PC online?"; }
    }

    async void Get(object sender, RoutedEventArgs e)
    {
        var button = (Button)sender;
        Project project = ((Entry)button.Tag).Project;
        if (Chosen is not { } instance) return;
        if (_busy) { Session.Say("One after the other: something is still being sent."); return; }
        string kind = Kind;
        _busy = true;
        button.IsEnabled = false;
        Bar.Value = 0;
        Bar.Visibility = Visibility.Visible;
        DirectoryInfo temp = Directory.CreateTempSubdirectory("Crystall mods ");
        try
        {
            await Session.Try(async pad =>
            {
                try
                {
                    List<string> there = [.. (await pad.AddOnsAsync(instance.Key, kind)).Select(a => a.File)];
                    List<Pick> picks = [.. (await _modrinth.PickAsync(project, kind, instance.Version, there)).Where(p => !there.Contains(p.File))];
                    if (picks.Count == 0) { Session.Say($"{project.Title} is already in {instance.Name}."); return; }
                    // What it needs goes first: a mod alone would not start
                    picks.Reverse();
                    for (int i = 0; i < picks.Count; i++)
                    {
                        double before = i;
                        string file = Path.Combine(temp.FullName, picks[i].File);
                        await _modrinth.GetAsync(picks[i], file, new Progress<double>(v => Bar.Value = (before + v / 2) / picks.Count));
                        await pad.PutAsync(instance.Key, kind, file, new Progress<double>(v => Bar.Value = (before + .5 + v / 2) / picks.Count));
                    }
                    Session.Say($"{project.Title}{(picks.Count > 1 ? $" and {Crystall.Words.Many(picks.Count - 1, "file")} it needs" : "")} sent to {instance.Name}.");
                }
                catch (HttpRequestException x) { throw new InvalidOperationException("Modrinth does not answer: " + x.Message); }
            });
        }
        finally
        {
            try { temp.Delete(true); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
            _busy = false;
            button.IsEnabled = true;
            Bar.Visibility = Visibility.Collapsed;
        }
    }
}
