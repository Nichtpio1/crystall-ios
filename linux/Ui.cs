using System.Diagnostics;
using Avalonia.Layout;
using Avalonia.Platform.Storage;
using Avalonia.VisualTree;

namespace Crystall
{
    /// <summary>Crystall's own line drawings, 24 by 24.</summary>
    static class Icons
    {
        const string Frame = "M4 5 H20 V19 H4 Z ";
        public static readonly Dictionary<string, string> All = new()
        {
            ["home"] = "M4 11 L12 4 L20 11 V20 H14.5 V14 H9.5 V20 H4 Z",
            ["globe"] = "M4 12 A8 8 0 1 0 20 12 A8 8 0 1 0 4 12 M4 12 H20 M12 4 C8 8 8 16 12 20 M12 4 C16 8 16 16 12 20",
            ["pc"] = "M4 5 H20 V16 H4 Z M9 20 H15 M12 16 V20",
            ["picture"] = Frame + "M4 16 L9 11 L13 15 L16 12.5 L20 16 M15 9 A1 1 0 1 0 17 9 A1 1 0 1 0 15 9",
            ["package"] = "M12 3.5 L20 7.5 V16.5 L12 20.5 L4 16.5 V7.5 Z M4 7.5 L12 11.5 L20 7.5 M12 11.5 V20.5",
            ["download"] = "M12 4 V15 M7.5 10.5 L12 15 L16.5 10.5 M5 19.5 H19",
            ["gamepad"] = "M8 7 H16 A5 5 0 0 1 21 12 V15.5 A2.5 2.5 0 0 1 16.3 16.7 L15.5 15 H8.5 L7.7 16.7 A2.5 2.5 0 0 1 3 15.5 V12 A5 5 0 0 1 8 7 Z M8 9.5 V12.5 M6.5 11 H9.5 M15 11 H17",
            ["chart"] = "M5 20 V12 M12 20 V5 M19 20 V9",
            ["gear"] = "M4 7 H13 M17 7 H20 M4 17 H7 M11 17 H20 M13 7 A2 2 0 1 0 17 7 A2 2 0 1 0 13 7 M7 17 A2 2 0 1 0 11 17 A2 2 0 1 0 7 17",
            ["trash"] = "M5 7 H19 M9.5 7 V4.5 H14.5 V7 M7 7 L8 20 H16 L17 7 M10.5 10.5 V16.5 M13.5 10.5 V16.5",
            ["folder"] = "M3.5 6 H9.5 L11.5 8.5 H20.5 V18.5 H3.5 Z",
            ["film"] = Frame + "M10 9 L15 12 L10 15 Z",
            ["tablet"] = "M6 3.5 H18 V20.5 H6 Z M10.5 17.5 H13.5",
            ["camera"] = "M4 8 H8 L9.5 5.5 H14.5 L16 8 H20 V18.5 H4 Z M9 13 A3 3 0 1 0 15 13 A3 3 0 1 0 9 13",
            ["clip"] = "M4 12 A8 8 0 1 0 6.5 6.2 M4 4.5 V9 H8.5 M12 8 V12.5 L15 14",
            ["record"] = "M5 12 A7 7 0 1 0 19 12 A7 7 0 1 0 5 12 M10 12 A2 2 0 1 0 14 12 A2 2 0 1 0 10 12",
            ["mini"] = Frame + "M12.5 12.5 H17.5 V16.5 H12.5 Z",
            ["full"] = "M4 9 V4 H9 M15 4 H20 V9 M20 15 V20 H15 M9 20 H4 V15",
            ["moon"] = "M19 14.5 A8 8 0 1 1 9.5 5 A6.5 6.5 0 0 0 19 14.5 Z",
            ["close"] = "M6 6 L18 18 M18 6 L6 18",
        };
    }

    public sealed class Glyph : Control
    {
        public static readonly StyledProperty<string?> KindProperty = AvaloniaProperty.Register<Glyph, string?>(nameof(Kind));
        public static readonly StyledProperty<double> SizeProperty = AvaloniaProperty.Register<Glyph, double>(nameof(Size), 18);
        public static readonly StyledProperty<IBrush?> ForegroundProperty = Avalonia.Controls.Documents.TextElement.ForegroundProperty.AddOwner<Glyph>();
        public string? Kind { get => GetValue(KindProperty); set => SetValue(KindProperty, value); }
        public double Size { get => GetValue(SizeProperty); set => SetValue(SizeProperty, value); }
        public IBrush? Foreground { get => GetValue(ForegroundProperty); set => SetValue(ForegroundProperty, value); }
        static Glyph() { AffectsRender<Glyph>(KindProperty, ForegroundProperty); AffectsMeasure<Glyph>(SizeProperty); VerticalAlignmentProperty.OverrideDefaultValue<Glyph>(VerticalAlignment.Center); IsHitTestVisibleProperty.OverrideDefaultValue<Glyph>(false); }
        static readonly Dictionary<string, Geometry> Shapes = [];
        static Geometry Shape(string path) => Shapes.TryGetValue(path, out Geometry? shape) ? shape : Shapes[path] = StreamGeometry.Parse(path);
        protected override Size MeasureOverride(Size available) => new(Size, Size);
        public override void Render(DrawingContext to)
        {
            if (Kind is null || !Icons.All.TryGetValue(Kind, out string? path)) return;
            double scale = Size / 24;
            using (to.PushTransform(Matrix.CreateScale(scale, scale) * Matrix.CreateTranslation((Bounds.Width - Size) / 2, (Bounds.Height - Size) / 2)))
                to.DrawGeometry(null, new Pen(Foreground, Math.Max(1.6, 1.3 / scale), null, PenLineCap.Round, PenLineJoin.Round), Shape(path));
        }
    }

    /// <summary>Three dots that take turns while something is searched. A moving bar would draw 60 times a second, too much for a computer without a graphics chip.</summary>
    public sealed class Waiting : Control
    {
        static readonly IBrush On = new SolidColorBrush(Color.Parse("#A468DC")), Off = new SolidColorBrush(Color.Parse("#4A4550"));
        readonly DispatcherTimer _next = new() { Interval = TimeSpan.FromMilliseconds(500) };
        int _at;
        public Waiting()
        {
            HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Left;
            _next.Tick += (_, _) => { if (!IsEffectivelyVisible) return; _at = (_at + 1) % 3; InvalidateVisual(); };
        }
        protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e) { base.OnAttachedToVisualTree(e); _next.Start(); }
        protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e) { _next.Stop(); base.OnDetachedFromVisualTree(e); }
        protected override Size MeasureOverride(Size available) => new(36, 8);
        public override void Render(DrawingContext to) { for (int i = 0; i < 3; i++) to.DrawEllipse(i == _at ? On : Off, null, new Point(4 + i * 14, 4), 4, 4); }
    }

    /// <summary>A result of the benchmark: the slowest moments strong, the average behind it.</summary>
    public sealed class Bar : Control
    {
        public static readonly StyledProperty<double> LowProperty = AvaloniaProperty.Register<Bar, double>(nameof(Low)), ValueProperty = AvaloniaProperty.Register<Bar, double>(nameof(Value)), MostProperty = AvaloniaProperty.Register<Bar, double>(nameof(Most), 1);
        public static readonly StyledProperty<IBrush?> FillProperty = AvaloniaProperty.Register<Bar, IBrush?>(nameof(Fill));
        public double Low { get => GetValue(LowProperty); set => SetValue(LowProperty, value); }
        public double Value { get => GetValue(ValueProperty); set => SetValue(ValueProperty, value); }
        public double Most { get => GetValue(MostProperty); set => SetValue(MostProperty, value); }
        public IBrush? Fill { get => GetValue(FillProperty); set => SetValue(FillProperty, value); }
        static Bar() => AffectsRender<Bar>(LowProperty, ValueProperty, MostProperty, FillProperty);
        public override void Render(DrawingContext to)
        {
            void Draw(double part, IBrush? brush) { double w = Bounds.Width * Math.Clamp(part / Math.Max(Most, 1), 0, 1); if (w > 0) to.DrawRectangle(brush, null, new Rect(0, 0, w, Bounds.Height), 4, 4); }
            Draw(Most, new SolidColorBrush(Colors.White, .08));
            using (to.PushOpacity(.45)) Draw(Value, Fill);
            Draw(Low, Fill);
        }
    }

    /// <summary>A picture from modrinth.com.</summary>
    public sealed class WebImage : Image
    {
        public static readonly StyledProperty<string?> AddressProperty = AvaloniaProperty.Register<WebImage, string?>(nameof(Address));
        public string? Address { get => GetValue(AddressProperty); set => SetValue(AddressProperty, value); }
        static readonly SemaphoreSlim Few = new(6);
        protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change) { base.OnPropertyChanged(change); if (change.Property == AddressProperty) Load(); }
        async void Load()
        {
            string? address = Address;
            Source = null;
            if (address is null) return;
            await Few.WaitAsync();
            try
            {
                if (address != Address) return;
                byte[] data = await Updater.Web.GetByteArrayAsync(address);
                Bitmap? picture = await Task.Run(() => Pictures.Open(new MemoryStream(data), 96));
                if (address == Address) Source = picture;
            }
            catch (Exception e) when (e is HttpRequestException or TaskCanceledException or InvalidOperationException) { }
            finally { Few.Release(); }
        }
    }

    static class Ask
    {
        public static Task<bool> Sure(Visual from, string question, string yes) => Show(from, question, yes, true);
        public static Task Tell(Visual from, string text) => Show(from, text, "OK", false);

        static async Task<bool> Show(Visual from, string text, string yes, bool cancel)
        {
            if (TopLevel.GetTopLevel(from) is not Window owner) return false;
            var window = new Window { Title = "Crystall", Width = 440, SizeToContent = SizeToContent.Height, CanResize = false, WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false, Icon = owner.Icon };
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Spacing = 8, Margin = new(0, 22, 0, 0) };
            var good = new Button { Content = yes, Padding = new(20, 7), IsDefault = !cancel };
            good.Classes.Add("accent");
            good.Click += (_, _) => window.Close(true);
            if (cancel)
            {
                var no = new Button { Content = "Cancel", Padding = new(20, 7), IsCancel = true, IsDefault = true };
                no.Click += (_, _) => window.Close(false);
                buttons.Children.Add(no);
            }
            buttons.Children.Add(good);
            window.Content = new StackPanel { Margin = new(24), Children = { new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap }, buttons } };
            return await window.ShowDialog<bool?>(owner) == true;
        }
    }

    static class Files
    {
        public static bool Run(string program, params string[] args)
        {
            try
            {
                var start = new ProcessStartInfo(program) { RedirectStandardOutput = true, RedirectStandardError = true };
                foreach (string arg in args) start.ArgumentList.Add(arg);
                Process? one = Process.Start(start);
                one?.BeginOutputReadLine();
                one?.BeginErrorReadLine();
                return one is not null;
            }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { return false; }
        }
        /// <summary>With the program the desktop has for it.</summary>
        public static bool Open(string what) => Run("xdg-open", what);
        public static void Show(string file) => Open(Directory.Exists(file) ? file : Path.GetDirectoryName(file) ?? file);

        static string? Of(IStorageItem? item) => item?.TryGetLocalPath();
        public static async Task<string?> AskSave(TopLevel on, string name, string kind, string pattern) =>
            Of(await on.StorageProvider.SaveFilePickerAsync(new() { SuggestedFileName = name, FileTypeChoices = [new(kind) { Patterns = [pattern] }], ShowOverwritePrompt = true }));
        public static async Task<string[]> AskOpen(TopLevel on, string kind, params string[] patterns) =>
            [.. (await on.StorageProvider.OpenFilePickerAsync(new() { AllowMultiple = true, FileTypeFilter = [new(kind) { Patterns = patterns }] })).Select(Of).OfType<string>()];
        public static async Task<string?> AskFolder(TopLevel on) => Of((await on.StorageProvider.OpenFolderPickerAsync(new())).FirstOrDefault());

        public static void Dropped(Control area, Action<string[]> take)
        {
            area.AddHandler(DragDrop.DragOverEvent, (_, e) => { e.DragEffects = e.Data.Contains(DataFormats.Files) ? DragDropEffects.Copy : DragDropEffects.None; e.Handled = true; });
            area.AddHandler(DragDrop.DropEvent, (_, e) => { if (e.Data.GetFiles()?.Select(Of).OfType<string>().ToArray() is { Length: > 0 } files) take(files); });
        }
    }
}

namespace Crystall.Pages
{
    /// <summary>A page that shows something of the iPad and follows its changes.</summary>
    public class PadPage : UserControl
    {
        public PadPage()
        {
            Loaded += (_, _) => { Session.Changed += Show; Show(); };
            Unloaded += (_, _) => Session.Changed -= Show;
        }
        protected virtual void Show() { }
        protected static bool If(bool yes) => yes;
    }

    /// <summary>An image that is fetched from the iPad when it comes on the screen: Remote="instance|kind|file".</summary>
    public sealed class PadImage : Image
    {
        public static readonly StyledProperty<string?> RemoteProperty = AvaloniaProperty.Register<PadImage, string?>(nameof(Remote));
        public string? Remote { get => GetValue(RemoteProperty); set => SetValue(RemoteProperty, value); }
        protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change) { base.OnPropertyChanged(change); if (change.Property == RemoteProperty) Load(); }
        async void Load()
        {
            string? remote = Remote;
            Source = null;
            if (remote?.Split('|') is not [var instance, var kind, var file]) return;
            Bitmap? picture = await Pictures.Get(instance, kind, file, 400);
            if (remote != Remote || picture is null) return;
            // Block art stays sharp
            RenderOptions.SetBitmapInterpolationMode(this, picture.PixelSize.Width <= 128 ? BitmapInterpolationMode.None : BitmapInterpolationMode.HighQuality);
            Source = picture;
        }
    }
}
