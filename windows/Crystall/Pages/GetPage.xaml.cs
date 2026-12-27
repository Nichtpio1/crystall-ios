using System.IO;
using System.Net.Http;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;
using Crystall.Link;
using Crystall.Link.Launcher;

namespace Crystall.Pages;

/// <summary>Mods and packs from modrinth.com, with everything they need, for a version on the iPad or on this PC.</summary>
public partial class GetPage : PadPage
{
    sealed record Entry(Project Project)
    {
        public string Title => Project.Title;
        public override string ToString() => Title;
        public string About => Project.About;
        public string More => $"{Project.Downloads:N0} downloads";
        public string GetName => "Add " + Title;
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
    (Library? Library, int Here)? _shown;
    bool _busy;

    public GetPage()
    {
        InitializeComponent();
        Unloaded += (_, _) => _search?.Cancel();
    }

    Place? Chosen => Version.SelectedItem as Place;
    string Kind => (string)((ComboBoxItem)KindBox.SelectedItem).Tag;

    protected override void Show()
    {
        if (_shown == (Session.Library, Games.All.Count)) return;
        _shown = (Session.Library, Games.All.Count);
        List<Place> all = Place.All();
        Off.Visibility = If(all.Count == 0);
        Top.Visibility = Scroll.Visibility = If(all.Count > 0);
        Version.ItemsSource = all;
        Version.SelectedItem = all.FirstOrDefault(i => i.Key == Session.Chosen) ?? all.FirstOrDefault(i => Modrinth.Read(i.Version).Loader is not null) ?? all.FirstOrDefault();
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
            Note.Text = found.Count == 0 ? $"Nothing found for {minecraft}." : $"From modrinth.com, for Minecraft {minecraft}{(loader is null || kind != "mods" ? "" : " with " + char.ToUpper(loader[0]) + loader[1..])}.{(instance.Here is null ? " Not every mod works on a phone or tablet." : "")}";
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
            if (instance.Here is { } here) await PutHereAsync(project, kind, here);
            else await Session.Try(async pad =>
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

    async Task PutHereAsync(Project project, string kind, GameInstance to)
    {
        string folder = Path.Combine(to.Folder, kind);
        try
        {
            List<string> there = [.. PcMinecraft.Files(to.Profile, kind).Select(f => f.On ? f.Name : f.Name[..^".disabled".Length])];
            List<Pick> picks = [.. (await _modrinth.PickAsync(project, kind, to.Version, there)).Where(p => !there.Contains(p.File))];
            if (picks.Count == 0) { Session.Say($"{project.Title} is already in {to.Name}."); return; }
            Directory.CreateDirectory(folder);
            picks.Reverse();
            for (int i = 0; i < picks.Count; i++)
            {
                double before = i;
                string file = Path.Combine(folder, picks[i].File), part = file + ".part";
                try { await _modrinth.GetAsync(picks[i], part, new Progress<double>(v => Bar.Value = (before + v) / picks.Count)); File.Move(part, file, true); }
                finally { File.Delete(part); }
            }
            Session.Say($"{project.Title}{(picks.Count > 1 ? $" and {Crystall.Words.Many(picks.Count - 1, "file")} it needs" : "")} added to {to.Name}.");
        }
        catch (Exception x) when (x is HttpRequestException or OperationCanceledException) { Session.Say("Modrinth does not answer. Is this PC online?"); }
        catch (Exception x) when (Session.Expected(x)) { Session.Say("That did not work: " + x.Message); }
    }
}
