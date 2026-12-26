using System.Text.RegularExpressions;

namespace Crystall;

/// <summary>What Crystall and the game wrote down on the iPad, for looking why something does not work.</summary>
public partial class LogWindow : Window
{
    public LogWindow() { InitializeComponent(); Loaded += async (_, _) => await LoadAsync(); }

    // A log is often shown to others: nothing that opens an account may be in it
    [GeneratedRegex(@"(?i)(accessToken|refreshToken|access_token|refresh_token|authorization|--clientId|--xuid|session ?id)([""']?\s*[:=,]?\s*[""']?(?:bearer\s+)?)[A-Za-z0-9._\-]{8,}|eyJ[A-Za-z0-9._\-]{20,}")] private static partial Regex Secret();
    public static string Clean(string text) => Secret().Replace(text, m => m.Groups[1].Value + m.Groups[2].Value + "(removed)");

    async Task LoadAsync()
    {
        bool before = Which.SelectedIndex == 1;
        await Session.Try(async pad =>
        {
            string text = Clean(await pad.LogAsync(before));
            Log.Text = text.Length == 0 ? "There is no log." : text;
            Log.CaretIndex = text.Length;
        });
    }

    async void Chose(object sender, SelectionChangedEventArgs e) { if (IsLoaded) await LoadAsync(); }
    async void Again(object sender, RoutedEventArgs e) => await LoadAsync();

    async void Copy(object sender, RoutedEventArgs e)
    {
        if (Clipboard is { } board) await board.SetTextAsync(Log.Text ?? "");
    }

    // The form takes private things out of the log before it is sent
    void Report(object sender, RoutedEventArgs e) => Files.Open("https://nichtpio1.github.io/crystall-ios/reports.html#new");

    async void Save(object sender, RoutedEventArgs e)
    {
        if (await Files.AskSave(this, $"Crystall log {DateTime.Now:yyyy-MM-dd HH-mm}.txt", "Text", "*.txt") is not { } to) return;
        try { File.WriteAllText(to, Log.Text); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { await Ask.Tell(this, x.Message); }
    }
}
