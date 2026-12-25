using System.IO;
using System.Windows;
using System.Windows.Controls;
using Crystall.Link;

namespace Crystall.Pages;

public partial class ModsPage : PadPage
{
    sealed record Entry(string File, string More, bool On, Visibility HasSwitch) { public string RemoveName => "Remove " + File; }

    Library? _shown;

    public ModsPage() => InitializeComponent();

    Instance? Chosen => Version.SelectedItem as Instance;
    string Kind => (string)((ComboBoxItem)KindBox.SelectedItem).Tag;

    protected override void Show()
    {
        Off.Visibility = If(Session.Library is null);
        All.Visibility = If(Session.Library is not null);
        if (Session.Library is not { } library || library == _shown) return;
        _shown = library;
        Version.ItemsSource = library.Instances;
        Version.SelectedItem = library.Instances.FirstOrDefault(i => i.Key == Session.Chosen) ?? library.Instances.OrderByDescending(i => i.Mods).FirstOrDefault();
    }

    void Chose(object sender, SelectionChangedEventArgs e) { if (Chosen is { } one) { Session.Chosen = one.Key; _ = LoadAsync(); } }

    async Task LoadAsync()
    {
        if (Chosen is not { } instance) return;
        string kind = Kind;
        DropText.Text = kind == "mods" ? "Drop mods (.jar) here to send them to your device" : "Drop packs (.zip) here to send them to your device";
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
        await Session.Try(pad => pad.SwitchAsync(instance.Key, Kind, entry.File, box.IsChecked == true));
        await LoadAsync();
    }

    async void Remove(object sender, RoutedEventArgs e)
    {
        var entry = (Entry)((Button)sender).Tag;
        if (Chosen is not { } instance) return;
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
