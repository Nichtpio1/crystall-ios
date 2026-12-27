using System.IO;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace Crystall;

/// <summary>What Crystall and the game wrote down on the iPad, for looking why something does not work.</summary>
public partial class LogWindow : Window
{
    readonly string? _file;

    public LogWindow() { InitializeComponent(); Loaded += async (_, _) => await LoadAsync(); }

    LogWindow(string title, string file) : this() { (Title, _file) = (title, file); Which.Visibility = Visibility.Collapsed; }

    /// <summary>The log of a Minecraft on this PC.</summary>
    public static LogWindow Of(Crystall.Link.Launcher.GameInstance one) => new("Log of " + one.Name, one.LogFile) { Owner = Application.Current.MainWindow };

    // A log is often shown to others: nothing that opens an account may be in it
    [GeneratedRegex(@"(?i)(accessToken|refreshToken|access_token|refresh_token|authorization|--clientId|--xuid|session ?id)([""']?\s*[:=,]?\s*[""']?(?:bearer\s+)?)[A-Za-z0-9._\-]{8,}|eyJ[A-Za-z0-9._\-]{20,}")] private static partial Regex Secret();
    public static string Clean(string text) => Secret().Replace(text, m => m.Groups[1].Value + m.Groups[2].Value + "(removed)");

    async Task LoadAsync()
    {
        if (_file is not null)
        {
            try
            {
                // The game may still be writing it
                using var reader = new StreamReader(new FileStream(_file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete));
                Log.Text = Clean(await reader.ReadToEndAsync());
                Log.ScrollToEnd();
            }
            catch (Exception x) when (x is IOException or UnauthorizedAccessException) { Log.Text = "There is no log yet."; }
            return;
        }
        bool before = Which.SelectedIndex == 1;
        await Session.Try(async pad =>
        {
            string text = Clean(await pad.LogAsync(before));
            Log.Text = text.Length == 0 ? "There is no log." : text;
            Log.ScrollToEnd();
        });
    }

    async void Chose(object sender, SelectionChangedEventArgs e) { if (IsLoaded) await LoadAsync(); }
    async void Again(object sender, RoutedEventArgs e) => await LoadAsync();

    void Copy(object sender, RoutedEventArgs e)
    {
        try { Clipboard.SetText(Log.Text); } catch (System.Runtime.InteropServices.ExternalException) { Session.Say("The clipboard is used by another program. Try again."); }
    }

    void Save(object sender, RoutedEventArgs e)
    {
        var dialog = new SaveFileDialog { FileName = $"Crystall log {DateTime.Now:yyyy-MM-dd HH-mm}.txt", Filter = "Text|*.txt" };
        if (dialog.ShowDialog(this) != true) return;
        try { File.WriteAllText(dialog.FileName, Log.Text); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { MessageBox.Show(this, x.Message, "Crystall"); }
    }
}
