using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using Crystall.Link.Launcher;

namespace Crystall.Pages;

/// <summary>Minecraft: Java Edition on this PC.</summary>
public partial class LauncherPage : PadPage
{
    sealed record Entry(GameInstance Of, string About, bool Runs, bool Gets, double Part)
    {
        public string Name => Of.Name;
        public Visibility CanPlay => If(!Runs && !Gets);
        public Visibility CanStop => If(Runs || Gets);
        public Visibility Busy => If(Gets);
        public string StopText => Runs ? "Close game" : "Cancel";
        public string PlayName => "Play " + Name;
        public string StopName => $"{StopText} {Name}";
        public string MoreName => "More about " + Name;
        public override string ToString() => Name;
    }

    readonly MainWindow _window;
    List<MinecraftVersion> _versions = [];
    CancellationTokenSource? _signIn;
    string _suggested = "";

    public LauncherPage(MainWindow window)
    {
        _window = window;
        InitializeComponent();
        Loaded += (_, _) => { Games.Changed += Update; Games.Look(); };
        Unloaded += (_, _) => { Games.Changed -= Update; _signIn?.Cancel(); };
    }

    void Update()
    {
        Out.Visibility = If(Games.Who is null);
        WhoButton.Visibility = If(Games.Who is not null);
        WhoButton.Content = Games.Who?.Name;
        Empty.Visibility = If(Games.All.Count == 0 && NewBox.Visibility != Visibility.Visible);
        List.ItemsSource = Games.All.Select(i =>
        {
            bool gets = Games.Getting?.Home == i.Home, runs = Games.Runs(i);
            string about = gets ? Games.Now.What : runs ? "Running" : $"{i.About}, {(i.Played is { } played ? "played " + Words.When(played.ToUnixTimeSeconds()) : "not played yet")}{(i.Seconds >= 3600 ? $", {i.Seconds / 3600.0:0.#} hours in all" : "")}";
            return new Entry(i, about, runs, gets, Games.Now.Part);
        }).ToList();
    }

    // ---- account ----

    async void SignIn(object sender, RoutedEventArgs e)
    {
        using var stop = _signIn = new CancellationTokenSource();
        SignInButton.IsEnabled = false;
        StopSignIn.Visibility = Visibility.Visible;
        try
        {
            SignInCode code = await Games.SignIn.StartAsync(stop.Token);
            CodeText.Text = code.Code;
            CodeBox.Visibility = Visibility.Visible;
            try { Clipboard.SetText(code.Code); } catch (System.Runtime.InteropServices.ExternalException) { CodeNote.Text = "Type this code on Microsoft's page, then come back."; }
            Process.Start(new ProcessStartInfo(code.Page) { UseShellExecute = true });
            Account who = await Games.SignIn.FinishAsync(code, stop.Token);
            Games.Use(who);
            Session.Say($"Welcome, {who.Name}.");
            _window.ToFront();
        }
        catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        catch (Exception x) when (Games.Known(x)) { OutText.Text = Games.Plain(x); }
        catch (System.ComponentModel.Win32Exception) { OutText.Text = "No browser opened. Go to microsoft.com/link by yourself and type the code there."; }
        finally
        {
            _signIn = null;
            SignInButton.IsEnabled = true;
            StopSignIn.Visibility = CodeBox.Visibility = Visibility.Collapsed;
        }
    }

    void CancelSignIn(object sender, RoutedEventArgs e) => _signIn?.Cancel();

    void SignOut(object sender, RoutedEventArgs e)
    {
        if (MessageBox.Show(_window, $"Sign {Games.Who?.Name} out? Your versions and worlds stay.", "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Question) == MessageBoxResult.OK) Games.Use(null);
    }

    // ---- a new version ----

    async void OpenNew(object sender, RoutedEventArgs e)
    {
        NewBox.Visibility = Visibility.Visible;
        Update();
        if (_versions.Count > 0) return;
        try { _versions = await Games.Files.VersionsAsync(); FillVersions(); }
        catch (Exception x) when (Games.Known(x)) { Session.Say(Games.Plain(x)); CloseNew(sender, e); }
    }

    void FillVersions()
    {
        VersionBox.ItemsSource = _versions.Where(v => v.Kind == "release" || OldBox.IsChecked == true).ToList();
        VersionBox.SelectedIndex = 0;
    }

    void ShowOld(object sender, RoutedEventArgs e) => FillVersions();
    void CloseNew(object sender, RoutedEventArgs e) { NewBox.Visibility = Visibility.Collapsed; Update(); }

    void VersionChosen(object sender, SelectionChangedEventArgs e)
    {
        if (VersionBox.SelectedItem is not MinecraftVersion one) return;
        // A name the player wrote stays
        if (NameBox.Text == _suggested) NameBox.Text = "Minecraft " + one.Id;
        _suggested = "Minecraft " + one.Id;
    }

    async void Make(object sender, RoutedEventArgs e)
    {
        if (VersionBox.SelectedItem is not MinecraftVersion one) return;
        MakeButton.IsEnabled = false;
        try
        {
            string? fabric = LoaderBox.SelectedIndex == 1 ? await Games.Files.FabricAsync(one.Id) : null;
            if (fabric is null && LoaderBox.SelectedIndex == 1) { Session.Say($"There is no Fabric for {one.Id}. Choose “Without mods”."); return; }
            Instances.Make(Games.Root, NameBox.Text, one.Id, fabric);
            NewBox.Visibility = Visibility.Collapsed;
            NameBox.Text = _suggested;
            Games.Look();
        }
        catch (Exception x) when (Games.Known(x)) { Session.Say(Games.Plain(x)); }
        finally { MakeButton.IsEnabled = true; }
    }

    // ---- a version ----

    static GameInstance Of(object sender) => ((Entry)((Button)sender).Tag).Of;

    async void Play(object sender, RoutedEventArgs e)
    {
        if (Games.Who is null) { Session.Say("Sign in first."); return; }
        await Games.PlayAsync(Of(sender));
    }

    void Stop(object sender, RoutedEventArgs e)
    {
        GameInstance one = Of(sender);
        if (!Games.Runs(one)) { Games.StopGetting(); return; }
        if (MessageBox.Show(_window, $"Close {one.Name} now? Save and quit in the game if you can: what was not saved yet is lost.", "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel) == MessageBoxResult.OK) Games.End(one);
    }

    void More(object sender, RoutedEventArgs e)
    {
        GameInstance one = Of(sender);
        var menu = new ContextMenu { PlacementTarget = (Button)sender, Placement = PlacementMode.Bottom };
        MenuItem Add(ItemsControl to, string name, Action? then, bool on = true)
        {
            var item = new MenuItem { Header = name, IsEnabled = on };
            if (then is not null) item.Click += (_, _) => then();
            to.Items.Add(item);
            return item;
        }
        bool free = !Games.Runs(one) && Games.Getting is null;
        Add(menu, one.Fabric is null ? "Get packs" : "Get mods and packs", () => { Session.Chosen = Place.KeyOf(one); _window.Open("Get mods"); });
        Add(menu, "Mods and packs", () => { Session.Chosen = Place.KeyOf(one); _window.Open("Mods and packs"); });
        Add(menu, "Open folder", () => Process.Start(new ProcessStartInfo(one.Folder) { UseShellExecute = true }));
        Add(menu, "Log", () => LogWindow.Of(one).Show(), System.IO.File.Exists(one.LogFile));
        MenuItem memory = Add(menu, "Memory", null);
        foreach (int gigabytes in new[] { 0, 2, 3, 4, 6, 8, 12, 16 })
        {
            // Windows needs some for itself
            if (gigabytes * 1024L > Games.Computer / (1 << 20) * 3 / 4) continue;
            int amount = gigabytes * 1024;
            Add(memory, gigabytes == 0 ? $"Automatic ({Start.Memory(Games.Computer) / 1024.0:0.#} GB)" : $"{gigabytes} GB", () => { one.Memory = amount; one.Save(); Games.Look(); }).IsChecked = one.Memory == amount;
        }
        Add(menu, "Check and repair the files", async () => await Games.RepairAsync(one), free);
        menu.Items.Add(new Separator());
        Add(menu, "Delete", async () =>
        {
            if (MessageBox.Show(_window, $"Move {one.Name} to the recycle bin, with its worlds, mods and settings?", "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel) == MessageBoxResult.OK) await Games.DeleteAsync(one);
        }, free);
        menu.IsOpen = true;
    }
}

/// <summary>Where mods and packs go: a version on the device or one of Crystall's on this PC.</summary>
sealed record Place(string Name, string Key, string Version, GameInstance? Here)
{
    public static string KeyOf(GameInstance one) => "pc:" + one.Home;
    public static List<Place> All() =>
    [
        .. (Session.Library?.Instances ?? []).Select(i => new Place(i.Name, i.Key, i.Version, null)),
        .. Games.All.Select(i => new Place(i.Name + " (this PC)", KeyOf(i), i.Version, i)),
    ];
    public override string ToString() => Name;
}
