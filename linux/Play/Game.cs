using System.Collections.Concurrent;
using Crystall.Link;
using SkiaSharp;

namespace Crystall.Play;

/// <summary>The game from the iPad: its picture in a window, its sound, and everything the player does back to it.</summary>
sealed class Game
{
    readonly PairedPad _device;
    readonly int _width, _height;
    readonly Overlay _over = new();
    readonly Recorder _recorder = new();
    readonly ConcurrentQueue<Action> _todo = new();
    readonly HashSet<int> _keys = [], _held = [];
    readonly HashSet<(uint, int)> _buttons = [];
    Overlay.Tool _recordTool, _darkTool;
    Pad? _pad;
    PadInfo? _info;
    PadStream? _stream;
    BlockingCollection<(byte[] Data, bool Key, long Time)>? _units;
    Thread? _decoding;
    volatile bool _ended;
    bool _active = true, _away, _pointerShown = true, _java, _picture, _caught, _connecting;
    int _shape, _round, _shown;
    long _bytes, _ageSum, _ageCount, _recordStart, _started, _stick = -1000, _toolsUntil, _noteUntil, _nextSecond, _nextState;
    double _moveX, _moveY;

    static long Tick => Environment.TickCount64;

    public static int Run(string size)
    {
        Settings.Load();
        if (Settings.Now.Pads.FirstOrDefault(p => p.Id == Settings.Now.Last) is not { } device) { Console.Error.WriteLine("No device is connected."); return 2; }
        string[] parts = size.Split('x');
        _ = int.TryParse(parts[0], out int width);
        _ = int.TryParse(parts[^1], out int height);
        try
        {
            if (Native.cr_open("Crystall", Settings.Now.FullScreen ? 1 : 0) == 0) { Console.Error.WriteLine("The window could not be opened: " + Native.Error); return 1; }
        }
        catch (DllNotFoundException e) { Console.Error.WriteLine(e.Message); return 1; }
        var game = new Game(device, width, height);
        try { game.Loop(); }
        finally { game.Stop(); game._recorder.Dispose(); game._pad?.Dispose(); game._over.Dispose(); Native.cr_close(); }
        return 0;
    }

    Game(PairedPad device, int width, int height)
    {
        (_device, _width, _height) = (device, width, height);
        _recordTool = new("record", "Record", "Ctrl+Alt+R", ToggleRecording);
        _darkTool = new("moon", "Black screen", "Ctrl+Alt+B", ToggleDark);
        if (Settings.Now.FullScreen) _shape = 1;
        ListTools();
    }

    void ListTools()
    {
        Overlay.Tool mini = new("mini", _shape == 2 ? "Bigger" : "Mini window", "Ctrl+Alt+M", () => Shape(2)), leave = new("close", "Leave", "Ctrl+Alt+Q", () => _ended = true);
        _over.Tools = _shape == 2 ? [mini, leave]
            : [new("camera", "Screenshot", "Ctrl+Alt+S", TakePicture), new("clip", "Save clip", "Ctrl+Alt+C", SaveClip), _recordTool, mini, new("full", "Full screen", "F11", () => Shape(1)), _darkTool with { Name = Settings.Now.Dark ? "Screen on" : "Black screen" }, leave];
        _over.Changed = true;
    }

    void Loop()
    {
        Start();
        while (!_ended)
        {
            bool draw = false;
            if (Native.cr_event(out Happening e, 4) != 0)
                do draw |= Take(e); while (!_ended && Native.cr_event(out e, 0) != 0);
            while (_todo.TryDequeue(out Action? what)) what();
            Pads();
            long now = Tick;
            if (_over.ShowTools && now > _toolsUntil && !_over.OnTools && _stream is not null) { _over.ShowTools = false; _over.Changed = true; }
            if (_over.Note is not null && now > _noteUntil) { _over.Note = null; _over.Changed = true; }
            if (now >= _nextSecond) { _nextSecond = now + 1000; Second(); }
            if (draw || _over.Changed)
            {
                _over.Draw();
                bool picture = Native.cr_draw() != 0;
                if (picture && !_picture) { _picture = true; _over.Middle = null; _over.Changed = true; }
            }
        }
        LetGo();
    }

    /// <summary>true: the window has to be drawn anew.</summary>
    bool Take(in Happening e)
    {
        switch (e.Type)
        {
            case What.Close: _ended = true; break;
            case What.Picture: return true;
            case What.Size: _over.Changed = true; return true;
            case What.Focus: _active = true; Catch(); break;
            case What.Blur: _active = false; LetGo(); _held.Clear(); Catch(); break;
            case What.KeyDown: OnKey(e.A, e.B, true, e.Repeat != 0); break;
            case What.KeyUp: OnKey(e.A, e.B, false, false); break;
            case What.Text: if (_java && !_away && e.Text is { Length: > 0 } text && !char.IsControl(text[0])) _stream?.Text(text); break;
            case What.Wheel: if (!_away) { _wheel += e.Dy * 120; int turn = (int)_wheel; _wheel -= turn; if (turn != 0) _stream?.Mouse(0x800, turn); } break;
            case What.Move: OnMove(e); break;
            case What.ButtonDown: OnButton(e, true); break;
            case What.ButtonUp: OnButton(e, false); break;
        }
        return false;
    }
    double _wheel;

    // ---- The stream

    void Start()
    {
        if (_connecting) return;
        _connecting = true;
        int round = ++_round;
        Middle("Connecting to your device…");
        Settings s = Settings.Now;
        _ = Task.Run(async () =>
        {
            try
            {
                Pad pad = _pad ??= new Pad(_device.Address, _device.Port, s.Me, _device.OpenKey(), Environment.MachineName);
                PadInfo info = await pad.StateAsync();
                // A picture that stands alone is big: often only when clips need it
                PadStream stream = await pad.StreamAsync(new StreamWish(s.Height * 16 / 9 / 2 * 2, s.Height, s.Framerate, s.Megabits * 1000, s.Sound != 1, s.Sound == 2, s.KeepSeconds > 0 ? 5 : 600, s.Dark, _width, _height));
                _todo.Enqueue(() => { _connecting = false; if (round == _round && !_ended) Begin(stream, info, round); else stream.Dispose(); });
            }
            catch (Exception e) when (Session.Expected(e) || e is System.Security.Cryptography.CryptographicException)
            {
                _todo.Enqueue(() => { _connecting = false; _pad?.Dispose(); _pad = null; Ended(round, e is PadException ? e.Message : "The device did not answer. Is Crystall open on it?"); });
            }
        });
    }

    void Begin(PadStream stream, PadInfo info, int round)
    {
        Settings s = Settings.Now;
        (_stream, _info, _java, _started) = (stream, info, info.Java, Tick);
        Native.cr_title((info.Game ?? "Game") + " – Crystall");
        Middle("Waiting for the picture…");
        if (s.Sound != 1 && Native.cr_speaker(1, s.Volume / 100f) == 0) Say("The sound could not be opened: " + Native.Error);
        _recorder.Keep = s.KeepSeconds;
        _recorder.Framerate = s.Framerate;
        var units = _units = new(240);
        _decoding = new Thread(() => Decode(units, stream, round)) { IsBackground = true, Name = "Crystall picture", Priority = ThreadPriority.AboveNormal };
        _decoding.Start();
        stream.Video = (data, key, time) =>
        {
            _recorder.Video(data.Span, key, PadStream.Now);
            try { if (!units.TryAdd((data.ToArray(), key, time))) stream.Keyframe(); } catch (InvalidOperationException) { }
        };
        stream.Audio = data => { Sound(data.Span); _recorder.Audio(data.Span); };
        stream.Pointer = (shown, x, y) => _todo.Enqueue(() =>
        {
            if (shown != _pointerShown) { _pointerShown = shown; Catch(); }
            if (shown && StickMoves && _active && !_away) Native.cr_warp(x, y);
        });
        stream.Ended = why => { try { units.CompleteAdding(); } catch (ObjectDisposedException) { } _todo.Enqueue(() => Ended(round, why)); };
        stream.Start();
        Native.cr_awake(1); // a controller alone does not keep the screen on
        Tools(true);
        Catch();
    }

    static unsafe void Sound(ReadOnlySpan<byte> data) { fixed (byte* at = data) Native.cr_sound(at, data.Length); }

    void Ended(int round, string? why)
    {
        if (round != _round || _ended) return;
        Stop();
        Catch();
        Tools(true);
        Middle(why ?? "The stream ended.", ("Connect again", Start), ("Close", () => _ended = true));
    }

    void Stop()
    {
        _round++;
        PadStream? stream = _stream;
        _stream = null;
        stream?.Dispose();
        try { _units?.CompleteAdding(); } catch (ObjectDisposedException) { }
        _decoding?.Join(2000);
        _decoding = null;
        if (_recorder.Recording) StopRecording().Wait(5000);
        Native.cr_speaker(0, 0);
        Native.cr_awake(0);
        Native.cr_forget();
        _picture = false;
        _over.Stats = null;
        _keys.Clear();
        _buttons.Clear();
    }

    unsafe void Decode(BlockingCollection<(byte[] Data, bool Key, long Time)> units, PadStream stream, int round)
    {
        bool waiting = true;
        if (Native.cr_decoder() == 0) { _todo.Enqueue(() => Ended(round, "The picture cannot be decoded here.")); return; }
        foreach (var unit in units.GetConsumingEnumerable())
        {
            if (_ended || round != _round) break;
            Interlocked.Add(ref _bytes, unit.Data.Length);
            if (waiting && !unit.Key) continue;
            waiting = false;
            int count;
            long time;
            fixed (byte* at = unit.Data) count = Native.cr_decode(at, unit.Data.Length, unit.Time, out time);
            if (count < 0)
            {
                // A broken picture: start anew with one that stands alone
                if (count == -2 || Native.cr_decoder() == 0) { _todo.Enqueue(() => Ended(round, "The device sends a picture that cannot be shown here.")); return; }
                waiting = true;
                stream.Keyframe();
                continue;
            }
            if (count == 0) continue;
            Interlocked.Add(ref _shown, count);
            long age = stream.Age(time);
            if (age >= 0) { Interlocked.Add(ref _ageSum, age); Interlocked.Increment(ref _ageCount); }
        }
    }

    void Second()
    {
        int pictures = Interlocked.Exchange(ref _shown, 0);
        long bytes = Interlocked.Exchange(ref _bytes, 0), sum = Interlocked.Exchange(ref _ageSum, 0), count = Interlocked.Exchange(ref _ageCount, 0);
        string? stats = null;
        if (Settings.Now.Stats && _shape != 2 && _picture)
            stats = $"Speed  {pictures} fps     Delay  {(count > 0 ? (sum / count / 1000).ToString() : "–")} ms     {bytes * 8 / 1e6:0.0} Mbit/s{(_info is { } info ? $"     Device  {info.Battery} %" : "")}";
        string? recording = _recorder.Recording ? TimeSpan.FromMilliseconds(Tick - _recordStart).ToString(@"m\:ss") : null;
        if (stats != _over.Stats || recording != _over.Recording) { (_over.Stats, _over.Recording) = (stats, recording); _over.Changed = true; }
        if (!_picture && _stream is not null && Tick - _started > 8000)
            Middle(_java ? "No picture yet. Minecraft often shows none while it loads its mods; then it comes by itself. If the game is already on the screen of the device, choose the Metal or MobileGlues renderer for this version there." : "No picture yet. The game may still be loading.");
        if (_stream is not null && Tick > _nextState && _pad is { } pad)
        {
            _nextState = Tick + 15000;
            _ = Task.Run(async () => { try { PadInfo now = await pad.StateAsync(); _todo.Enqueue(() => _info = now); } catch (Exception e) when (Session.Expected(e)) { } });
        }
    }

    // ---- Notes, pictures and clips

    void Middle(string text, params (string, Action)[] buttons) { if (_over.Middle == text && _over.Buttons.Count == buttons.Length) return; (_over.Middle, _over.Buttons) = (text, [.. buttons]); _over.Changed = true; }
    void Say(string text) { _over.Note = text; _noteUntil = Tick + 4000; _over.Changed = true; }
    void Tools(bool yes) { if (yes) _toolsUntil = Tick + 3000; if (_over.ShowTools != yes) { _over.ShowTools = yes; _over.Changed = true; } }
    string FileName(string folder, string end) => Path.Combine(folder, $"{AutoBackup.Safe(_info?.Game ?? "Crystall")} {DateTime.Now:yyyy-MM-dd HH-mm-ss}{end}");

    unsafe void TakePicture()
    {
        byte[] pixels = new byte[4096 * 2400 * 4];
        int w, h;
        fixed (byte* at = pixels) if (Native.cr_snapshot(at, pixels.Length, out w, out h) == 0) return;
        try
        {
            string file = FileName(Settings.Now.Pictures, ".png");
            Directory.CreateDirectory(Settings.Now.Pictures);
            fixed (byte* at = pixels)
            {
                using SKImage image = SKImage.FromPixelCopy(new SKImageInfo(w, h, SKColorType.Rgba8888, SKAlphaType.Opaque), (IntPtr)at);
                using SKData data = image.Encode(SKEncodedImageFormat.Png, 100);
                using FileStream to = File.Create(file);
                data.SaveTo(to);
            }
            Say("Screenshot saved: " + Path.GetFileName(file));
        }
        catch (Exception e) when (Session.Expected(e)) { Say("The screenshot could not be saved: " + e.Message); }
    }

    void SaveClip()
    {
        if (Settings.Now.KeepSeconds == 0) { Say("This is off. Turn it on under Streaming, Clips."); return; }
        _ = Saved("Clip", _recorder.SaveLast(FileName(Settings.Now.Clips, ".mp4"))!);
    }

    async Task Saved(string what, Task<string?> file)
    {
        string text;
        try { text = await file.ConfigureAwait(false) is { } name ? $"{what} saved: {Path.GetFileName(name)}" : ""; }
        catch (Exception e) when (Session.Expected(e)) { text = e is InvalidOperationException ? e.Message : $"The {what.ToLowerInvariant()} could not be saved: {e.Message}"; }
        if (text.Length > 0) _todo.Enqueue(() => Say(text));
    }

    void ToggleRecording()
    {
        if (_recorder.Recording) { _ = StopRecording(); return; }
        if (_stream is null || !_picture) return;
        _recorder.Start(FileName(Settings.Now.Clips, ".mp4"));
        _stream.Keyframe();
        _recordStart = Tick;
        _over.Recording = "0:00";
        _recordTool = _recordTool with { Name = "Stop" };
        ListTools();
    }

    Task StopRecording()
    {
        _over.Recording = null;
        _recordTool = _recordTool with { Name = "Record" };
        ListTools();
        return Saved("Recording", _recorder.StopAsync());
    }

    void ToggleDark()
    {
        Settings.Now.Dark = !Settings.Now.Dark;
        Console.WriteLine(Settings.Now.Dark ? "dark 1" : "dark 0"); // the main window remembers it
        _stream?.Dark(Settings.Now.Dark);
        ListTools();
        if (_stream is not null) Say(Settings.Now.Dark ? "The device's screen is black. Tap it twice to see the game there." : "The device shows the game again.");
    }

    void Shape(int to)
    {
        _shape = _shape == to ? 0 : to;
        Native.cr_shape(_shape);
        ListTools();
        if (_shape == 1) Say("F11 leaves full screen. Ctrl+Alt gives you the mouse back.");
    }

    // ---- The player

    // Ctrl and Alt together give the mouse back to the desktop, as in virtual machines; a click gives it to the game again
    void OnKey(int place, int letter, bool down, bool again)
    {
        if (down) _held.Add(place); else _held.Remove(place);
        if (down && !again)
        {
            if (place == Keys.F11) { Shape(1); return; }
            if (_held.Contains(Keys.LeftCtrl) && _held.Contains(Keys.LeftAlt))
            {
                Action? what = letter switch { 's' => TakePicture, 'c' => SaveClip, 'r' => ToggleRecording, 'm' => () => Shape(2), 'b' => ToggleDark, 'q' => () => _ended = true, _ => null };
                if (what is not null || place is Keys.LeftAlt or Keys.LeftCtrl)
                {
                    LetGo();
                    _away = true;
                    Catch();
                    Tools(true);
                    what?.Invoke();
                    return;
                }
            }
        }
        if (place == Keys.F11 || _stream is null) return;
        int code = Keys.Windows(place, letter);
        if (code == 0 || down && again && !_java) return;
        if (down) { if (_away) return; _keys.Add(code); } else if (!_keys.Remove(code)) return;
        _stream.Key(code, down);
    }

    void LetGo()
    {
        foreach (int key in _keys) _stream?.Key(key, false);
        _keys.Clear();
        foreach (var (flag, data) in _buttons) _stream?.Mouse(flag, data);
        _buttons.Clear();
    }

    static (uint Down, uint Up, int Data) Of(int button) => button switch { 1 => (2, 4, 0), 3 => (8, 0x10, 0), 2 => (0x20, 0x40, 0), 4 => (0x80, 0x100, 1), _ => (0x80, 0x100, 2) };

    void OnButton(in Happening e, bool down)
    {
        if (!_caught)
        {
            _over.Point(e.PixelX, e.PixelY);
            if (_over.OnTools || _over.OnSpot) { if (down && e.A == 1) _over.Click(); if (down) return; }
        }
        if (_stream is null) return;
        if (_away) { if (down) { _away = false; Catch(); } return; }
        var (press, release, data) = Of(e.A);
        if (down) _buttons.Add((release, data)); else if (!_buttons.Remove((release, data))) return;
        if (_pointerShown) _stream.Place(e.X, e.Y);
        _stream.Mouse(down ? press : release, data);
    }

    void OnMove(in Happening e)
    {
        if (_caught)
        {
            double speed = Settings.Now.MouseSpeed / 100.0;
            _moveX += e.Dx * speed;
            _moveY += e.Dy * speed;
            int x = (int)_moveX, y = (int)_moveY;
            if (x == 0 && y == 0) return;
            (_moveX, _moveY) = (_moveX - x, _moveY - y);
            _stream?.Move(x, y);
            return;
        }
        _over.Point(e.PixelX, e.PixelY);
        Native.cr_size(out _, out _, out float scale);
        if (e.PixelY < 60 * scale || _stream is null || _away) Tools(true);
        if (_stream is not null && !_away && _pointerShown && !_over.OnTools && !StickMoves) _stream.Place(e.X, e.Y);
    }

    /// <summary>In Minecraft's menus the left stick moves the pointer on the iPad, and the one here goes with it.</summary>
    bool StickMoves => _java && Tick - _stick < 300;

    /// <summary>While the game hides its pointer the mouse stays in the window and turns the view.</summary>
    void Catch()
    {
        bool caught = _active && !_away && !_pointerShown && _stream is not null;
        if (caught == _caught) return;
        _caught = caught;
        (_moveX, _moveY) = (0, 0);
        Native.cr_catch(caught ? 1 : 0);
    }

    readonly byte[][] _last = [new byte[12], new byte[12], new byte[12], new byte[12]];
    readonly bool[] _there = new bool[4];
    PadStream? _told;

    // Asked 250 times a second; only changes are sent
    unsafe void Pads()
    {
        if (_stream != _told) { _told = _stream; Array.Clear(_there); }
        if (_stream is null) return;
        byte* now = stackalloc byte[12];
        for (int i = 0; i < 4; i++)
        {
            if (Native.cr_pad(i, now) == 0) { if (_there[i]) { _there[i] = false; _stream.Gamepad(i, []); } continue; }
            var state = new Span<byte>(now, 12);
            // Held sticks and buttons are let go when another window comes to the front
            if (!_active) state.Clear();
            short x = *(short*)(now + 4), y = *(short*)(now + 6);
            if (i == 0 && (double)x * x + (double)y * y > 7849.0 * 7849) _stick = Tick;
            if (_there[i] && state.SequenceEqual(_last[i])) continue;
            _there[i] = true;
            state.CopyTo(_last[i]);
            _stream.Gamepad(i, state);
        }
    }
}
