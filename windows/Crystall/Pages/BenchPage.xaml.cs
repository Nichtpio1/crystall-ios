using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Crystall.Link;

namespace Crystall.Pages;

/// <summary>Starts the benchmark on the iPad and shows the results as they come in.</summary>
public partial class BenchPage : PadPage
{
    sealed record Entry(string Name, string Numbers, string More, GridLength Low, GridLength Rest, GridLength Free, Brush Color, Visibility HasBar);

    readonly DispatcherTimer _look = new() { Interval = TimeSpan.FromSeconds(3) };
    readonly HashSet<string> _off = [];
    BenchState? _state;
    bool _asking, _old;
    string _tests = "";
    DateTime _asked;
    long _before; // the result that was there when it was started

    public BenchPage()
    {
        InitializeComponent();
        _look.Tick += (_, _) => _ = LoadAsync();
        Loaded += (_, _) => { _look.Start(); _ = LoadAsync(); };
        Unloaded += (_, _) => _look.Stop();
    }

    protected override void Show()
    {
        if (Session.Info is null) { All.Visibility = Visibility.Collapsed; Off.Visibility = Visibility.Visible; _state = null; _old = false; }
        else if (_state is null && !_old) _ = LoadAsync();
    }

    async Task LoadAsync()
    {
        if (_asking || _old || Session.Pad is not { } pad || Session.Info is null) return;
        _asking = true;
        try { _state = await pad.BenchmarkAsync(); }
        catch (PadException)
        {
            _old = true;
            Off.Text = "The benchmark needs a newer Crystall on the device (1.0b109 on an iPhone or iPad).";
            return;
        }
        catch (Exception e) when (Session.Expected(e) || e is System.Text.Json.JsonException) { return; }
        finally { _asking = false; }
        Fill(_state);
    }

    void Fill(BenchState state)
    {
        Off.Visibility = Visibility.Collapsed;
        All.Visibility = Visibility.Visible;
        BenchReport? report = state.Report;
        bool starting = DateTime.Now - _asked < TimeSpan.FromMinutes(2) && (report?.Date ?? 0) == _before, on = starting || state.Playing && report is { Done: false, Running: not null };
        Head.Text = on ? "The device is measuring" : state.Problem is null ? state.Profile : "Not with this version";
        HeadMore.Text = on ? "Minecraft flies the same way through a world for every setting. Let the device alone until it is done."
            : state.Problem ?? (state.Playing ? "A game is open on the device. Close it to start the benchmark." : "Minecraft flies the same way through a world for every setting and shader pack and measures the FPS. It uses the version that is selected on the device.");
        Choice.Visibility = If(!on && state.Problem is null && !state.Playing);
        Bar.Visibility = If(on);
        PackNote.Text = state.PackProblem ?? "";
        PackNote.Visibility = If(state.PackProblem is not null);
        // Only made anew when there is something else to choose
        string tests = string.Join("|", state.Settings.Concat(state.Packs).Select(t => t.Id));
        if (tests != _tests || Tests.Children.Count == 0)
        {
            _tests = tests;
            Tests.Children.Clear();
            foreach (BenchTest test in state.Settings.Concat(state.Packs))
            {
                var box = new CheckBox { Content = test.Name, IsChecked = !_off.Contains(test.Id), Margin = new(0, 0, 22, 8), Tag = test.Id };
                box.Click += (_, _) => { if (box.IsChecked == true) _off.Remove(test.Id); else _off.Add(test.Id); };
                Tests.Children.Add(box);
            }
        }

        double most = Math.Max(1, report?.Results.Select(r => Math.Max(r.Fps, r.Low)).DefaultIfEmpty(1).Max() ?? 1);
        List<Entry> all = report?.Results.Select(r =>
        {
            double low = Math.Clamp(r.Low, 0, r.Fps);
            string note = $"{r.Low:0} FPS in the slowest moments" + (r.Limit > 0 && r.Fps > r.Limit * 0.97 ? ", the screen shows no more" : "") + (r.Heat >= 2 ? ", the device was hot" : "") + (r.Id == report.Taken ? ", in use now" : "");
            return new Entry(r.Name, $"{r.Fps:0} FPS", note, new(low, GridUnitType.Star), new(r.Fps - low, GridUnitType.Star), new(most - r.Fps, GridUnitType.Star),
                r.Fps >= 50 ? (Brush)FindResource("Good") : r.Fps >= 30 ? Brushes.Orange : (Brush)FindResource("Bad"), Visibility.Visible);
        }).ToList() ?? [];
        if (report is { Running: { Length: > 0 } now })
        {
            string name = now == "prepare" ? "The world" : now == "own" ? "The device's settings" : state.Settings.Concat(state.Packs).FirstOrDefault(t => t.Id == now)?.Name ?? now;
            all.Add(new(name, "", state.Playing ? now == "prepare" ? "Being prepared" : "Being measured" : "The game closed here", new(0), new(0), new(1, GridUnitType.Star), Brushes.Transparent, Visibility.Collapsed));
        }
        if (List.ItemsSource is not List<Entry> old || !old.SequenceEqual(all)) List.ItemsSource = all;
        ResultHead.Text = report is null || all.Count == 0 ? "" : on && !starting ? "So far" : $"Last result, {Words.When(report.Date / 1000)}, Minecraft {report.Minecraft}";
        CopyButton.Visibility = If(report is { Results.Count: > 0 });
    }

    async void Start(object sender, RoutedEventArgs e)
    {
        List<string> tests = [.. Tests.Children.OfType<CheckBox>().Where(b => b.IsChecked == true).Select(b => (string)b.Tag)];
        StartButton.IsEnabled = false;
        _before = _state?.Report?.Date ?? 0;
        if (await Session.Try(pad => pad.StartBenchmarkAsync(tests, Length.SelectedIndex))) { _asked = DateTime.Now; Session.Say("The benchmark is starting on your device."); }
        StartButton.IsEnabled = true;
        await LoadAsync();
        Session.Refresh();
    }

    void Copy(object sender, RoutedEventArgs e)
    {
        if (_state?.Report is not { } report) return;
        string text = $"Crystall benchmark, {Session.Info?.Name}, Minecraft {report.Minecraft}\n" + string.Join("\n", report.Results.Select(r => $"{r.Name}: {r.Fps:0} FPS, slowest moments {r.Low:0} FPS"));
        try { Clipboard.SetText(text); Session.Say("Copied."); }
        catch (System.Runtime.InteropServices.ExternalException) { Session.Say("Another program is using the clipboard. Try again."); }
    }
}
