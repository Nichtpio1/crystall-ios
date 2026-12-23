using System.Windows.Controls;

namespace Crystall.Pages;

public partial class StreamPage : PadPage
{
    public StreamPage()
    {
        InitializeComponent();
        Settings s = Settings.Now;
        Pick(Resolution, s.Height, v => s.Height = v);
        Pick(Rate, s.Framerate, v => s.Framerate = v);
        Pick(KeepBox, s.KeepSeconds, v => s.KeepSeconds = v);
        Slide(Bits, BitsText, "Mbit/s", s.Megabits, v => s.Megabits = v);
        Slide(Loud, LoudText, "%", s.Volume, v => s.Volume = v);
        Slide(Speed, SpeedText, "%", s.MouseSpeed, v => s.MouseSpeed = v);
        Sound.SelectedIndex = s.Sound;
        Sound.SelectionChanged += (_, _) => s.Sound = Sound.SelectedIndex;
        // The order in the box: shape, size, as on the iPad
        GameSize.SelectedIndex = (s.GameSize + 2) % 3;
        GameSize.SelectionChanged += (_, _) => s.GameSize = (GameSize.SelectedIndex + 1) % 3;
        DarkBox.IsChecked = s.Dark;
        DarkBox.Click += (_, _) => s.Dark = DarkBox.IsChecked == true;
        Full.IsChecked = s.FullScreen;
        Full.Click += (_, _) => s.FullScreen = Full.IsChecked == true;
        StatsBox.IsChecked = s.Stats;
        StatsBox.Click += (_, _) => s.Stats = StatsBox.IsChecked == true;
        Unloaded += (_, _) => Settings.Save();
    }

    static void Pick(ComboBox box, int now, Action<int> set)
    {
        box.SelectedItem = box.Items.Cast<ComboBoxItem>().OrderBy(i => Math.Abs(int.Parse((string)i.Tag) - now)).First();
        box.SelectionChanged += (_, _) => set(int.Parse((string)((ComboBoxItem)box.SelectedItem).Tag));
    }

    static void Slide(Slider slider, TextBlock text, string unit, int now, Action<int> set)
    {
        slider.ValueChanged += (_, e) => { text.Text = $"{e.NewValue:0} {unit}"; set((int)e.NewValue); };
        slider.Value = now;
        text.Text = $"{now} {unit}";
    }
}
