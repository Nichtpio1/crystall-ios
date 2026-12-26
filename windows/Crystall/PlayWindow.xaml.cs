using System.Collections.Concurrent;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Crystall.Link;
using Crystall.Media;

namespace Crystall;

/// <summary>The game from the iPad: its picture in a window, its sound, and everything the player does back to it.</summary>
public partial class PlayWindow : Window
{
    sealed class GameImage : D3DImage { public BitmapSource Copy() => CopyBackBuffer(); }

    static PlayWindow? _open;
    readonly GameImage _image = new();
    readonly DispatcherTimer _second = new() { Interval = TimeSpan.FromSeconds(1) }, _hideTools = new() { Interval = TimeSpan.FromSeconds(3) }, _hideNote = new() { Interval = TimeSpan.FromSeconds(4) };
    readonly Recorder _recorder = new();
    readonly HashSet<int> _keys = [];
    PadStream? _stream;
    Speaker? _speaker;
    Thread? _decoding, _pads;
    BlockingCollection<(byte[] Data, bool Key, long Time)>? _units;
    volatile bool _over, _active;
    bool _pointerShown = true, _away, _mini, _full, _java;
    int _round, _shown;
    long _bytes, _ageSum, _ageCount, _recordStart;
    double _moveX, _moveY;
    Rect _before;
    Graphics.Target? _latest;
    readonly ConcurrentQueue<Graphics> _done = new();

    internal static void Open(Window owner)
    {
        if (_open is { } window) { window.Activate(); return; }
        _open = new PlayWindow();
        _open.Closed += (_, _) => { _open = null; if (owner.IsLoaded) { owner.WindowState = WindowState.Normal; owner.Activate(); } };
        _open.Show();
    }

    PlayWindow()
    {
        InitializeComponent();
        Screen.Source = _image;
        Tool("\uE722", "Screenshot", "Ctrl+Alt+S", TakePicture);
        Tool("\uE81C", "Save clip", "Ctrl+Alt+C", SaveClip);
        _recordButton = Tool("\uE7C8", "Record", "Ctrl+Alt+R", ToggleRecording);
        Tool("\uE8A7", "Mini window", "Ctrl+Alt+M", ToggleMini);
        Tool("\uE740", "Full screen", "F11", ToggleFull);
        _darkButton = Tool("\uE708", "Black screen", "Ctrl+Alt+B", ToggleDark);
        ShowDark();
        Tool("\uE711", "Leave", "Ctrl+Alt+Q", Close);
        _second.Tick += (_, _) => Second();
        _hideTools.Tick += (_, _) => { if (Tools.IsMouseOver || _stream is null) return; _hideTools.Stop(); ShowTools(false); };
        _hideNote.Tick += (_, _) => { _hideNote.Stop(); Note.Visibility = Visibility.Collapsed; };
        Loaded += (_, _) => { if (Settings.Now.FullScreen) ToggleFull(); Root.Focus(); _ = StartAsync(); };
        Activated += (_, _) => { _active = true; Root.Focus(); Catch(); };
        Deactivated += (_, _) => { _active = false; LetGo(); Catch(); };
        SizeChanged += (_, _) => Catch();
        LocationChanged += (_, _) => Catch();
        SourceInitialized += (_, _) =>
        {
            var source = (HwndSource)PresentationSource.FromVisual(this)!;
            source.AddHook(Message);
            var mouse = new RawDevice { Page = 1, Usage = 2, Window = source.Handle };
            RegisterRawInputDevices(ref mouse, 1, Marshal.SizeOf<RawDevice>());
        };
        PreviewKeyDown += (_, e) => OnKey(e, true);
        PreviewKeyUp += (_, e) => OnKey(e, false);
        PreviewTextInput += (_, e) => { if (_java && e.Text.Length > 0 && !char.IsControl(e.Text[0])) _stream?.Text(e.Text); };
        Root.MouseMove += OnMove;
        Root.MouseDown += (_, e) => OnButton(e, true);
        Root.MouseUp += (_, e) => OnButton(e, false);
        Root.MouseWheel += (_, e) => { if (!_away) _stream?.Mouse(0x800, e.Delta); };
        _image.IsFrontBufferAvailableChanged += (_, _) => { if (_image.IsFrontBufferAvailable && _latest is { } target) Display(target); };
    }

    readonly Button _recordButton, _darkButton;

    /// <summary>This screen in pixels.</summary>
    internal static (int Width, int Height) GamePixels(Visual on)
    {
        DpiScale dpi = VisualTreeHelper.GetDpi(on);
        return Settings.Now.GamePixels(SystemParameters.PrimaryScreenWidth * dpi.DpiScaleX, SystemParameters.PrimaryScreenHeight * dpi.DpiScaleY);
    }

    void ToggleDark()
    {
        Settings.Now.Dark = !Settings.Now.Dark;
        Settings.Save();
        _stream?.Dark(Settings.Now.Dark);
        ShowDark();
        if (_stream is not null) Say(Settings.Now.Dark ? "The device's screen is black. Tap it twice to see the game there." : "The device shows the game again.");
    }
    void ShowDark() => ((TextBlock)((StackPanel)_darkButton.Content).Children[1]).Text = Settings.Now.Dark ? "Screen on" : "Black screen";

    Button Tool(string icon, string name, string keys, Action what)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(new TextBlock { Text = icon, Style = (Style)FindResource("IconText"), Margin = new(0, 0, 8, 0) });
        row.Children.Add(new TextBlock { Text = name, FontSize = 13 });
        var button = new Button { Content = row, Style = (Style)FindResource("Plain"), Padding = new(12, 8, 12, 8), ToolTip = keys, Focusable = false };
        // Below the row, where it covers no other button
        ToolTipService.SetPlacement(button, System.Windows.Controls.Primitives.PlacementMode.Bottom);
        ToolTipService.SetVerticalOffset(button, 10);
        System.Windows.Automation.AutomationProperties.SetName(button, name);
        button.Click += (_, _) => what();
        ToolRow.Children.Add(button);
        return button;
    }

    // ---- The stream

    async Task StartAsync()
    {
        int round = ++_round;
        Middle.Visibility = MiddleBar.Visibility = Visibility.Visible;
        MiddleButtons.Visibility = Visibility.Collapsed;
        MiddleText.Text = "Connecting to your device…";
        Settings s = Settings.Now;
        try
        {
            if (Session.Pad is not { } pad) throw new PadException("The device is not connected.");
            _java = Session.Info?.Java == true;
            var (width, height) = GamePixels(this);
            // A picture that stands alone is big: often only when clips need it
            PadStream stream = await pad.StreamAsync(new StreamWish(s.Height * 16 / 9 / 2 * 2, s.Height, s.Framerate, s.Megabits * 1000, s.Sound != 1, s.Sound == 2, s.KeepSeconds > 0 ? 5 : 600, s.Dark, width, height));
            if (_over || round != _round) { stream.Dispose(); return; }
            _stream = stream;
            Title = (Session.Info?.Game ?? "Game") + " – Crystall";
            MiddleText.Text = "Waiting for the picture…";
            if (s.Sound != 1) _speaker = new Speaker { Volume = s.Volume / 100f };
            _recorder.Keep = s.KeepSeconds;
            _recorder.Framerate = s.Framerate;
            var units = _units = new(240);
            _decoding = new Thread(() => Decode(units, stream, round)) { IsBackground = true, Name = "Crystall picture", Priority = ThreadPriority.AboveNormal };
            _decoding.SetApartmentState(ApartmentState.MTA);
            _decoding.Start();
            stream.Video = (data, key, time) =>
            {
                _recorder.Video(data.Span, key, PadStream.Now);
                try { if (!units.TryAdd((data.ToArray(), key, time))) stream.Keyframe(); } catch (InvalidOperationException) { }
            };
            Speaker? speaker = _speaker;
            stream.Audio = data => { speaker?.Add(data.Span); _recorder.Audio(data.Span); };
            stream.Pointer = (shown, x, y) =>
            {
                if (shown != _pointerShown) Dispatcher.BeginInvoke(() => { _pointerShown = shown; Catch(); });
                if (shown && StickMoves) Dispatcher.BeginInvoke(() => Follow(x, y));
            };
            stream.Ended = why => { try { units.CompleteAdding(); } catch (ObjectDisposedException) { } Dispatcher.BeginInvoke(() => Ended(round, why)); };
            stream.Start();
            if (_pads is null) { _pads = new Thread(Gamepads) { IsBackground = true, Name = "Crystall gamepads" }; _pads.Start(); }
            _second.Start();
            SetThreadExecutionState(0x80000003); // a controller alone does not keep the screen on
            _hideTools.Start();
            _started = Environment.TickCount64;
            Catch();
        }
        catch (Exception e) when (Session.Expected(e)) { Ended(round, e is PadException ? e.Message : "The device did not answer. Is Crystall open on it?"); }
    }
    long _started;

    void Ended(int round, string? why)
    {
        if (_over || round != _round) return;
        StopStream();
        Catch();
        ShowTools(true);
        _hideTools.Stop();
        Middle.Visibility = MiddleButtons.Visibility = Visibility.Visible;
        MiddleBar.Visibility = Visibility.Collapsed;
        MiddleText.Text = why ?? "The stream ended.";
    }

    void StopStream()
    {
        _second.Stop();
        SetThreadExecutionState(0x80000000);
        StatsBox.Visibility = Visibility.Collapsed;
        PadStream? stream = _stream;
        _stream = null;
        stream?.Dispose();
        try { _units?.CompleteAdding(); } catch (ObjectDisposedException) { }
        _decoding?.Join(2000);
        _speaker?.Dispose();
        _speaker = null;
        _keys.Clear();
        _buttons.Clear();
        Root.ReleaseMouseCapture();
        if (_recorder.Recording) _ = StopRecordingAsync();
        // The window lets go of the last picture before its texture goes
        _latest = null;
        _image.Lock();
        _image.SetBackBuffer(D3DResourceType.IDirect3DSurface9, 0);
        _image.Unlock();
        while (_done.TryDequeue(out Graphics? old)) old.Dispose();
    }

    void Decode(BlockingCollection<(byte[] Data, bool Key, long Time)> units, PadStream stream, int round)
    {
        Graphics? graphics = null;
        VideoDecoder? decoder = null;
        bool waiting = true;
        try
        {
            graphics = new Graphics();
            decoder = new VideoDecoder(graphics);
            foreach (var unit in units.GetConsumingEnumerable())
            {
                if (_over || round != _round) break;
                Interlocked.Add(ref _bytes, unit.Data.Length);
                if (waiting && !unit.Key) continue;
                waiting = false;
                try
                {
                    decoder.Decode(unit.Data, unit.Time * 10, (target, time) =>
                    {
                        bool first = Interlocked.Exchange(ref _latest, target) is null;
                        Interlocked.Increment(ref _shown);
                        long age = stream.Age(time / 10);
                        if (age >= 0) { Interlocked.Add(ref _ageSum, age); Interlocked.Increment(ref _ageCount); }
                        Dispatcher.BeginInvoke(DispatcherPriority.Render, () => { if (round == _round && _stream == stream && ReferenceEquals(_latest, target)) Display(target); });
                    });
                }
                catch (COMException)
                {
                    // A broken picture: start anew with one that stands alone
                    decoder.Dispose();
                    decoder = new VideoDecoder(graphics);
                    waiting = true;
                    stream.Keyframe();
                }
            }
        }
        catch (Exception e) when (e is COMException or NotSupportedException or InvalidCastException or DllNotFoundException)
        {
            Dispatcher.BeginInvoke(() => Ended(round, e is NotSupportedException ? e.Message : "The graphics card did not take the picture: " + e.Message));
        }
        finally
        {
            decoder?.Dispose();
            if (graphics is not null) _done.Enqueue(graphics);
        }
    }

    void Display(Graphics.Target target)
    {
        _image.Lock();
        _image.SetBackBuffer(D3DResourceType.IDirect3DSurface9, target.Surface9, true);
        _image.AddDirtyRect(new Int32Rect(0, 0, target.Width, target.Height));
        _image.Unlock();
        if (Middle.Visibility == Visibility.Visible) Middle.Visibility = Visibility.Collapsed;
    }

    void Second()
    {
        int pictures = Interlocked.Exchange(ref _shown, 0);
        long bytes = Interlocked.Exchange(ref _bytes, 0), sum = Interlocked.Exchange(ref _ageSum, 0), count = Interlocked.Exchange(ref _ageCount, 0);
        StatsBox.Visibility = Settings.Now.Stats && !_mini && _latest is not null ? Visibility.Visible : Visibility.Collapsed;
        string battery = Session.Info is { } info ? $"     Device  {info.Battery} %" : "";
        StatsText.Text = $"Speed  {pictures} fps     Delay  {(count > 0 ? (sum / count / 1000).ToString() : "–")} ms     {bytes * 8 / 1e6:0.0} Mbit/s{battery}";
        if (_speaker is { } speaker) speaker.Volume = Settings.Now.Volume / 100f;
        if (_recorder.Recording) RecordText.Text = TimeSpan.FromMilliseconds(Environment.TickCount64 - _recordStart).ToString(@"m\:ss");
        // The device says itself when none will come; until then the stream waits
        if (_latest is null && _stream is not null && Environment.TickCount64 - _started > 8000)
            MiddleText.Text = _java ? "No picture yet. Minecraft often shows none while it loads its mods; then it comes by itself. If the game is already on the screen of the device, choose the Metal or MobileGlues renderer for this version there." : "No picture yet. The game may still be loading.";
    }

    // ---- Pictures and clips

    void Say(string text) { NoteText.Text = text; Note.Visibility = Visibility.Visible; _hideNote.Stop(); _hideNote.Start(); }
    static string FileName(string folder, string end) => Path.Combine(folder, $"{AutoBackup.Safe(Session.Info?.Game ?? "Crystall")} {DateTime.Now:yyyy-MM-dd HH-mm-ss}{end}");

    void TakePicture()
    {
        if (_latest is null) return;
        try
        {
            string file = FileName(Settings.Now.Pictures, ".png");
            Directory.CreateDirectory(Settings.Now.Pictures);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(new FormatConvertedBitmap(_image.Copy(), PixelFormats.Bgr24, null, 0)));
            using FileStream stream = File.Create(file);
            encoder.Save(stream);
            Say("Screenshot saved: " + Path.GetFileName(file));
        }
        catch (Exception e) when (Session.Expected(e)) { Say("The screenshot could not be saved: " + e.Message); }
    }

    async void SaveClip()
    {
        if (Settings.Now.KeepSeconds == 0) { Say("This is off. Turn it on under Streaming, Clips."); return; }
        try { Say("Clip saved: " + Path.GetFileName(await _recorder.SaveLast(FileName(Settings.Now.Clips, ".mp4")))); }
        catch (Exception e) when (Session.Expected(e) || e is COMException) { Say(e is InvalidOperationException ? e.Message : "The clip could not be saved: " + e.Message); }
    }

    void ToggleRecording()
    {
        if (_recorder.Recording) { _ = StopRecordingAsync(); return; }
        if (_stream is null || _latest is null) return;
        _recorder.Start(FileName(Settings.Now.Clips, ".mp4"));
        _stream.Keyframe();
        _recordStart = Environment.TickCount64;
        RecordText.Text = "0:00";
        RecordBox.Visibility = Visibility.Visible;
        ((TextBlock)((StackPanel)_recordButton.Content).Children[1]).Text = "Stop";
    }

    async Task StopRecordingAsync()
    {
        RecordBox.Visibility = Visibility.Collapsed;
        ((TextBlock)((StackPanel)_recordButton.Content).Children[1]).Text = "Record";
        try { if (await _recorder.StopAsync() is { } file) Say("Recording saved: " + Path.GetFileName(file)); }
        catch (Exception e) when (Session.Expected(e) || e is COMException) { Say(e is InvalidOperationException ? e.Message : "The recording could not be saved: " + e.Message); }
    }

    // ---- The window

    void ToggleFull()
    {
        if (_mini) ToggleMini();
        _full = !_full;
        WindowState = WindowState.Normal;
        WindowStyle = _full ? WindowStyle.None : WindowStyle.SingleBorderWindow;
        ResizeMode = _full ? ResizeMode.NoResize : ResizeMode.CanResize;
        WindowState = _full ? WindowState.Maximized : WindowState.Normal;
        if (_full) Say("F11 leaves full screen. Ctrl+Alt gives you the mouse back.");
    }

    void ToggleMini()
    {
        if (_full) ToggleFull();
        _mini = !_mini;
        if (_mini)
        {
            WindowState = WindowState.Normal;
            _before = new Rect(Left, Top, Width, Height);
            WindowStyle = WindowStyle.None;
            Rect area = SystemParameters.WorkArea;
            double shape = _latest is { } t ? (double)t.Height / t.Width : 0.625;
            (Width, Height) = (460, 460 * shape);
            (Left, Top) = (area.Right - Width - 18, area.Bottom - Height - 18);
        }
        else
        {
            WindowStyle = WindowStyle.SingleBorderWindow;
            (Left, Top, Width, Height) = (_before.Left, _before.Top, _before.Width, _before.Height);
        }
        Topmost = _mini;
        for (int i = 0; i < 3; i++) ToolRow.Children[i].Visibility = _mini ? Visibility.Collapsed : Visibility.Visible;
        ToolRow.Children[5].Visibility = ToolRow.Children[4].Visibility = _mini ? Visibility.Collapsed : Visibility.Visible;
    }

    // Only see-through, not gone: a screen reader still finds the buttons
    void ShowTools(bool yes)
    {
        Tools.Opacity = yes ? 1 : 0;
        Tools.IsHitTestVisible = yes;
        _hideTools.Stop();
        if (yes) _hideTools.Start();
    }

    void Again(object sender, RoutedEventArgs e) => _ = StartAsync();
    void Leave(object sender, RoutedEventArgs e) => Close();

    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        LetGo();
        _over = true;
        _round++;
        StopStream();
        ClipCursor(0);
        _recorder.Dispose();
    }

    // ---- The player

    // Ctrl and Alt together give the mouse back to Windows, as in virtual machines; a click gives it to the game again
    void OnKey(KeyEventArgs e, bool down)
    {
        Key key = e.Key == Key.System ? e.SystemKey : e.Key == Key.ImeProcessed ? e.ImeProcessedKey : e.Key;
        bool chord = Keyboard.IsKeyDown(Key.LeftCtrl) && Keyboard.IsKeyDown(Key.LeftAlt);
        if (down && !e.IsRepeat)
        {
            if (key == Key.F11) { ToggleFull(); e.Handled = true; return; }
            if (chord)
            {
                Action? what = key switch { Key.S => TakePicture, Key.C => SaveClip, Key.R => ToggleRecording, Key.M => ToggleMini, Key.B => ToggleDark, Key.Q => Close, _ => null };
                if (what is not null || key is Key.LeftAlt or Key.LeftCtrl)
                {
                    LetGo();
                    _away = true;
                    Catch();
                    ShowTools(true);
                    e.Handled = true;
                    what?.Invoke();
                    return;
                }
            }
            if (key == Key.F4 && Keyboard.IsKeyDown(Key.LeftAlt)) return; // Windows closes the window
        }
        if (key == Key.F11 || Middle.Visibility == Visibility.Visible && _stream is null) return;
        // Java wants the letters too: those come as text, so the key must go on
        // (not those without a letter: Windows would open the window's menu with Alt and F10)
        e.Handled = !_java || key is Key.Tab or Key.LeftAlt or Key.RightAlt or Key.F10 or Key.Up or Key.Down or Key.Left or Key.Right;
        int code = KeyInterop.VirtualKeyFromKey(key);
        if (code is <= 0 or > 255 || down && e.IsRepeat && !_java) return;
        if (down) _keys.Add(code); else _keys.Remove(code);
        _stream?.Key(code, down);
    }

    void LetGo()
    {
        foreach (int key in _keys) _stream?.Key(key, false);
        _keys.Clear();
        foreach (var (flag, data) in _buttons) _stream?.Mouse(flag, data);
        _buttons.Clear();
    }
    readonly HashSet<(uint, int)> _buttons = [];

    static (uint Down, uint Up, int Data) Of(MouseButton button) => button switch
    {
        MouseButton.Left => (2, 4, 0), MouseButton.Right => (8, 0x10, 0), MouseButton.Middle => (0x20, 0x40, 0),
        MouseButton.XButton1 => (0x80, 0x100, 1), _ => (0x80, 0x100, 2),
    };

    void OnButton(MouseButtonEventArgs e, bool down)
    {
        if (Tools.IsMouseOver || MiddleButtons.IsMouseOver || _stream is null) return;
        if (down && _mini && e.ChangedButton == MouseButton.Left && Keyboard.IsKeyDown(Key.LeftCtrl)) { DragMove(); return; }
        if (down) Root.Focus();
        if (_away) { if (down) { _away = false; Catch(); } return; }
        var (press, release, data) = Of(e.ChangedButton);
        if (_pointerShown) SendPlace(e.GetPosition(Screen));
        if (down) { _buttons.Add((release, data)); Root.CaptureMouse(); }
        else { _buttons.Remove((release, data)); if (_buttons.Count == 0) Root.ReleaseMouseCapture(); }
        _stream.Mouse(down ? press : release, data);
    }

    void OnMove(object sender, MouseEventArgs e)
    {
        if (e.GetPosition(Root).Y < 60 && (_pointerShown || _away) || _stream is null || _away) ShowTools(true);
        if (_stream is not null && !_away && _pointerShown && !Tools.IsMouseOver && !StickMoves) SendPlace(e.GetPosition(Screen));
    }

    /// <summary>In Minecraft's menus the left stick moves the pointer on the iPad, and the one here goes with it.</summary>
    long _stick = -1000;
    bool StickMoves => _java && Environment.TickCount64 - Interlocked.Read(ref _stick) < 300;

    void Follow(float x, float y)
    {
        if (!_active || _away || !_pointerShown || !Screen.IsLoaded || Screen.ActualWidth < 1) return;
        Point at = Screen.PointToScreen(new(x * Screen.ActualWidth, y * Screen.ActualHeight));
        SetCursorPos((int)at.X, (int)at.Y);
    }

    void SendPlace(Point at)
    {
        if (Screen.ActualWidth < 1 || Screen.ActualHeight < 1) return;
        _stream?.Place((float)Math.Clamp(at.X / Screen.ActualWidth, 0, 1), (float)Math.Clamp(at.Y / Screen.ActualHeight, 0, 1));
    }

    /// <summary>While the game hides its pointer the mouse stays in the window and turns the view.</summary>
    void Catch()
    {
        bool caught = _active && !_away && !_pointerShown && _stream is not null;
        Root.Cursor = caught ? Cursors.None : Cursors.Arrow;
        if (caught && Root.IsLoaded)
        {
            Point a = Root.PointToScreen(new(0, 0)), b = Root.PointToScreen(new(Root.ActualWidth, Root.ActualHeight));
            var area = new Area { Left = (int)a.X + 2, Top = (int)a.Y + 2, Right = (int)b.X - 2, Bottom = (int)b.Y - 2 };
            ClipCursor(ref area);
        }
        else ClipCursor(0);
    }

    unsafe IntPtr Message(IntPtr window, int message, IntPtr w, IntPtr l, ref bool handled)
    {
        if (message != 0xFF || !_active || _away || _pointerShown || _stream is not { } stream) return 0;
        // RAWINPUT: a header of 24 bytes, then flags (2), buttons (6 with padding), raw buttons (4), x and y
        byte* raw = stackalloc byte[64];
        int size = 64;
        if (GetRawInputData(l, 0x10000003, raw, ref size, 24) < 48 || *(int*)raw != 0 || (*(ushort*)(raw + 24) & 1) != 0) return 0;
        double speed = Settings.Now.MouseSpeed / 100.0;
        _moveX += *(int*)(raw + 36) * speed;
        _moveY += *(int*)(raw + 40) * speed;
        int x = (int)_moveX, y = (int)_moveY;
        if (x == 0 && y == 0) return 0;
        (_moveX, _moveY) = (_moveX - x, _moveY - y);
        stream.Move(x, y);
        return 0;
    }

    // Asked 250 times a second; only changes are sent
    unsafe void Gamepads()
    {
        byte* state = stackalloc byte[16];
        uint* last = stackalloc uint[4];
        bool* there = stackalloc bool[4];
        PadStream? told = null;
        bool here = _active;
        for (int tick = 0; !_over; tick++, Thread.Sleep(4))
        {
            PadStream? stream = _stream;
            if (stream != told) { told = stream; for (int i = 0; i < 4; i++) there[i] = false; }
            if (stream is null) continue;
            // Held sticks and buttons are let go when another window comes to the front
            bool changed = here != _active;
            here = _active;
            for (int i = 0; i < 4; i++)
            {
                // Asking for one that is not there takes long: only now and then
                if (!there[i] && tick % 500 != i * 10) continue;
                if (Native.XInputGetState(i, state) != 0) { if (there[i]) { there[i] = false; stream.Gamepad(i, []); } continue; }
                uint number = *(uint*)state;
                short stickX = *(short*)(state + 8), stickY = *(short*)(state + 10);
                if (i == 0 && here && (double)stickX * stickX + (double)stickY * stickY > 7849.0 * 7849) Interlocked.Exchange(ref _stick, Environment.TickCount64);
                if (there[i] && number == last[i] && !changed) continue;
                (there[i], last[i]) = (true, number);
                stream.Gamepad(i, here ? new ReadOnlySpan<byte>(state + 4, 12) : new byte[12]);
            }
        }
    }

    [StructLayout(LayoutKind.Sequential)] struct RawDevice { public ushort Page, Usage; public int Flags; public IntPtr Window; }
    [StructLayout(LayoutKind.Sequential)] struct Area { public int Left, Top, Right, Bottom; }
    [DllImport("user32")] static extern bool RegisterRawInputDevices(ref RawDevice device, int count, int size);
    [DllImport("user32")] static extern unsafe int GetRawInputData(IntPtr input, int command, byte* data, ref int size, int header);
    [DllImport("user32")] static extern bool ClipCursor(ref Area area);
    [DllImport("user32")] static extern bool ClipCursor(IntPtr none);
    [DllImport("user32")] static extern bool SetCursorPos(int x, int y);
    [DllImport("kernel32")] static extern uint SetThreadExecutionState(uint what);
}
