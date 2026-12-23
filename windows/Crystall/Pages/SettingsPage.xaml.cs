using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace Crystall.Pages;

public partial class SettingsPage : PadPage
{
    readonly MainWindow _window;

    public SettingsPage(MainWindow window)
    {
        _window = window;
        InitializeComponent();
        VersionText.Text = "Crystall for Windows " + typeof(App).Assembly.GetName().Version!.ToString(3) + " (beta)";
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
    }

    void Use(object sender, RoutedEventArgs e) { Session.Choose((PairedPad)((Button)sender).Tag); _window.Open(0); }

    void Forget(object sender, RoutedEventArgs e)
    {
        var pad = (PairedPad)((Button)sender).Tag;
        if (MessageBox.Show(_window, $"Forget {pad.Name}? To use it again you pair it with a new code.", "Crystall", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
        Settings.Now.Pads.Remove(pad);
        Settings.Save();
        if (Session.Paired == pad) Session.Choose(Settings.Now.Pads.FirstOrDefault());
        Show();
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
