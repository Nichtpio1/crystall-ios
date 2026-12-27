using System.IO;
using System.Windows;
using System.Windows.Controls;
using Crystall.Link;

namespace Crystall.Pages;

public partial class ModsPage : PadPage
{
    sealed record Entry(string File, string More, bool On, Visibility HasSwitch) { public string RemoveName => "Remove " + File; }

    (Library? Library, int Here)? _shown;

    public ModsPage() => InitializeComponent();

    Place? Chosen => Version.SelectedItem as Place;
    string Kind => (string)((ComboBoxItem)KindBox.SelectedItem).Tag;

    protected override void Show()
    {
        if (_shown == (Session.Library, Games.All.Count)) return;
        _shown = (Session.Library, Games.All.Count);
        List<Place> all = Place.All();
        Off.Visibility = If(all.Count == 0);
        All.Visibility = If(all.Count > 0);
        Version.ItemsSource = all;
        string? most = Session.Library?.Instances.MaxBy(i => i.Mods)?.Key;
        Version.SelectedItem = all.FirstOrDefault(i => i.Key == Session.Chosen) ?? all.FirstOrDefault(i => i.Key == most) ?? all.FirstOrDefault();
    }

    void Chose(object sender, SelectionChangedEventArgs e) { if (Chosen is { } one) { Session.Chosen = one.Key; _ = LoadAsync(); } }

    const string Off1 = ".disabled"; // a mod that is off ends like this

    /// <summary>Changes files on this PC; Minecraft keeps the mods of a running game to itself.</summary>
    static bool Here(Action what)
    {
        try { what(); return true; }
        catch (OperationCanceledException) { return false; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Session.Say("That did not work. Is the game still running? " + e.Message); return false; }
    }

    async Task LoadAsync()
    {
        if (Chosen is not { } instance) return;
        string kind = Kind;
        string where = instance.Here is null ? "to send them to your device" : "to add them to this version";
        DropText.Text = kind == "mods" ? "Drop mods (.jar) here " + where : "Drop packs (.zip) here " + where;
        if (instance.Here is { } here)
        {
            List<PcFile> files = PcMinecraft.Files(here.Profile, kind);
            List.ItemsSource = files.Select(f => new Entry(f.On ? f.Name : f.Name[..^Off1.Length], f.On ? Words.Size(f.Size) : "Off, " + Words.Size(f.Size), f.On, If(kind == "mods"))).ToList();
            Empty.Visibility = If(files.Count == 0);
            return;
        }
        await Session.Try(async pad =>
        {
            List<AddOn> all = await pad.AddOnsAsync(instance.Key, kind);
            if (instance != Chosen || kind != Kind) return;
            List.ItemsSource = all.Select(a => new Entry(a.File, a.On ? Words.Size(a.Size) : "Off, " + Words.Size(a.Size), a.On, If(kind == "mods"))).ToList();
            Empty.Visibility = If(all.Count == 0);
        });
    }

    async void SwitchOne(object sender, RoutedEventArgs e)
    {
        var box = (CheckBox)sender;
        var entry = (Entry)box.Tag;
        if (Chosen is not { } instance) return;
        if (instance.Here is { } here)
        {
            string file = Path.Combine(here.Folder, Kind, entry.File);
            Here(() => { if (box.IsChecked == true) File.Move(file + Off1, file); else File.Move(file, file + Off1); });
        }
        else await Session.Try(pad => pad.SwitchAsync(instance.Key, Kind, entry.File, box.IsChecked == true));
        await LoadAsync();
    }

    async void Remove(object sender, RoutedEventArgs e)
    {
        var entry = (Entry)((Button)sender).Tag;
        if (Chosen is not { } instance) return;
        if (instance.Here is { } here)
        {
            string file = Path.Combine(here.Folder, Kind, entry.On ? entry.File : entry.File + Off1);
            if (Here(() => Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(file, Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs, Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin))) Session.Say(entry.File + " is in the recycle bin.");
            await LoadAsync();
            return;
        }
        if (MessageBox.Show(Window.GetWindow(this)!, $"Remove {entry.File} from {instance.Name} on your device? This cannot be undone.", "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
        if (await Session.Try(pad => pad.RemoveAsync(instance.Key, Kind, entry.File))) Session.Say(entry.File + " was removed.");
        await LoadAsync();
    }

    void Over(object sender, DragEventArgs e) { e.Effects = e.Data.GetDataPresent(DataFormats.FileDrop) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; }

    async void Dropped(object sender, DragEventArgs e)
    {
        if (e.Data.GetData(DataFormats.FileDrop) is not string[] files || Chosen is not { } instance) return;
        string kind = Kind, wanted = kind == "mods" ? ".jar" : ".zip";
        string[] right = [.. files.Where(f => Path.GetExtension(f).Equals(wanted, StringComparison.OrdinalIgnoreCase))];
        if (right.Length == 0) { Session.Say($"Only {wanted} files go here."); return; }
        if (instance.Here is { } here)
        {
            string folder = Path.Combine(here.Folder, kind);
            if (Here(() => { Directory.CreateDirectory(folder); foreach (string file in right) File.Copy(file, Path.Combine(folder, Path.GetFileName(file)), true); })) Session.Say($"{(right.Length == 1 ? Path.GetFileName(right[0]) : right.Length + " files")} added to {here.Name}.");
            await LoadAsync();
            return;
        }
        Bar.Visibility = Visibility.Visible;
        try
        {
            for (int i = 0; i < right.Length; i++)
            {
                double before = i;
                if (!await Session.Try(pad => pad.PutAsync(instance.Key, kind, right[i], new Progress<double>(v => Bar.Value = (before + v) / right.Length)))) return;
            }
            Session.Say($"{(right.Length == 1 ? Path.GetFileName(right[0]) : right.Length + " files")} sent to {instance.Name}.");
        }
        finally { Bar.Visibility = Visibility.Collapsed; await LoadAsync(); }
    }
}
