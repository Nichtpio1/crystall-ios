using System.IO;
using System.Runtime.InteropServices;
using static Crystall.Media.Native;

namespace Crystall.Media;

/// <summary>
/// Writes MP4 files from the stream as it came: the picture is not encoded again, so a clip looks as good as the stream
/// and costs the PC almost nothing. Always keeps the last seconds in memory for "save what just happened".
/// </summary>
sealed class Recorder : IDisposable
{
    readonly record struct Piece(byte[] Data, long Time, bool Video, bool Key); // time in 100 ns

    readonly Queue<Piece> _last = new();
    readonly Lock _lock = new();
    List<Piece>? _waiting; // of a running recording, until the writer takes them
    readonly SemaphoreSlim _more = new(0);
    Task<string>? _writing;
    long _audioTime = -1;

    /// <summary>How many seconds to keep; 0: none.</summary>
    public int Keep { get; set; } = 30;
    public bool Recording => _writing is not null;
    public int Framerate { get; set; } = 60;

    public void Video(ReadOnlySpan<byte> data, bool key, long microseconds) => Add(new(data.ToArray(), microseconds * 10, true, key));

    public void Audio(ReadOnlySpan<byte> data)
    {
        long now = Link.PadStream.Now * 10, length = data.Length / 4 * 10_000_000L / 48000;
        // Sound has no times of its own: it goes on where it was unless it fell behind
        if (_audioTime < 0 || Math.Abs(now - _audioTime) > 1_500_000) _audioTime = now;
        Add(new(data.ToArray(), _audioTime, false, false));
        _audioTime += length;
    }

    void Add(Piece piece)
    {
        lock (_lock)
        {
            if (Keep > 0)
            {
                _last.Enqueue(piece);
                while (_last.Peek().Time < piece.Time - (Keep + 6) * 10_000_000L) _last.Dequeue();
            }
            else _last.Clear();
            if (_waiting is null) return;
            _waiting.Add(piece);
        }
        _more.Release();
    }

    /// <summary>Saves the last seconds.</summary>
    public Task<string> SaveLast(string file)
    {
        List<Piece> pieces;
        lock (_lock) pieces = [.. _last];
        return Task.Run(() =>
        {
            int start = pieces.FindIndex(p => p.Video && p.Key);
            if (start < 0) throw new InvalidOperationException("There is nothing to save yet. Play for a few seconds first.");
            using var file2 = new Mp4(file, pieces[start].Data, Framerate, pieces[start].Time);
            foreach (Piece p in pieces.Skip(start)) file2.Write(p.Data, p.Time, p.Video, p.Key);
            file2.Finish();
            return file;
        });
    }

    /// <summary>Starts with the next picture that stands alone: ask the iPad for one.</summary>
    public void Start(string file)
    {
        lock (_lock) _waiting = [];
        _writing = Task.Run(async () =>
        {
            Mp4? mp4 = null;
            try
            {
                while (true)
                {
                    await _more.WaitAsync().ConfigureAwait(false);
                    List<Piece> take;
                    bool over;
                    lock (_lock) { over = _waiting is null; take = _waiting ?? []; if (!over) _waiting = []; }
                    foreach (Piece p in take)
                    {
                        if (mp4 is null && p is { Video: true, Key: true }) mp4 = new Mp4(file, p.Data, Framerate, p.Time);
                        mp4?.Write(p.Data, p.Time, p.Video, p.Key);
                    }
                    if (over) break;
                }
                if (mp4 is null) throw new InvalidOperationException("The recording was too short.");
                mp4.Finish();
                return file;
            }
            finally
            {
                // Full disk: nothing more is collected for it
                lock (_lock) _waiting = null;
                mp4?.Dispose();
            }
        });
    }

    public async Task<string?> StopAsync()
    {
        if (_writing is not { } writing) return null;
        lock (_lock) _waiting = null;
        _more.Release();
        try { return await writing.ConfigureAwait(false); }
        finally { _writing = null; }
    }

    public void Dispose() { lock (_lock) { _waiting = null; _last.Clear(); } _more.Release(); }

    sealed class Mp4 : IDisposable
    {
        readonly IMFSinkWriter _writer;
        readonly int _video, _audio;
        readonly long _start, _step;
        long _lastVideo = -1, _lastAudio = -1;

        public Mp4(string file, byte[] key, int framerate, long start)
        {
            StartMedia();
            _start = start;
            _step = 10_000_000 / framerate;
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            (byte[] sets, int width, int height) = H264Headers.Read(key);
            MFCreateSinkWriterFromURL(file, 0, null, out _writer);
            MFCreateMediaType(out IMFMediaType video);
            video.SetGUID(MajorType, Native.Video);
            video.SetGUID(SubType, H264);
            video.SetUINT64(FrameSize, Pair(width, height));
            video.SetUINT64(FrameRate, Pair(framerate, 1));
            video.SetUINT64(PixelAspect, Pair(1, 1));
            video.SetUINT32(Interlace, 2);
            video.SetUINT32(Bitrate, 15_000_000);
            video.SetBlob(SequenceHeader, sets, sets.Length);
            _writer.AddStream(video, out _video);
            _writer.SetInputMediaType(_video, video, 0);

            IMFMediaType Sound(Guid sub, int bytes)
            {
                MFCreateMediaType(out IMFMediaType type);
                type.SetGUID(MajorType, Native.Audio);
                type.SetGUID(SubType, sub);
                type.SetUINT32(Channels, 2);
                type.SetUINT32(Rate, 48000);
                type.SetUINT32(Bits, 16);
                type.SetUINT32(BytesPerSecond, (uint)bytes);
                return type;
            }
            _writer.AddStream(Sound(Aac, 24000), out _audio);
            IMFMediaType pcm = Sound(Pcm, 192000);
            pcm.SetUINT32(BlockAlign, 4);
            _writer.SetInputMediaType(_audio, pcm, 0);
            _writer.BeginWriting();
        }

        public void Write(byte[] data, long time, bool video, bool key)
        {
            time -= _start;
            if (time < 0) return;
            ref long last = ref video ? ref _lastVideo : ref _lastAudio;
            if (time <= last) time = last + 1;
            last = time;
            IMFSample sample = Sample(data, time, video ? _step : data.Length / 4 * 10_000_000L / 48000);
            if (video && key) sample.SetUINT32(CleanPoint, 1);
            try { _writer.WriteSample(video ? _video : _audio, sample); } finally { Marshal.ReleaseComObject(sample); }
        }

        public void Finish()
        {
            // Without any sound the writer would wait for it
            if (_lastAudio < 0) Write(new byte[1920], _start, false, false);
            _writer.DoFinalize();
        }

        public void Dispose() => Marshal.ReleaseComObject(_writer);
    }
}

/// <summary>Reads what an MP4 file has to know about the picture from the stream itself.</summary>
static class H264Headers
{
    /// <summary>The parameter sets with start codes, and the size of the picture.</summary>
    public static (byte[] Sets, int Width, int Height) Read(ReadOnlySpan<byte> unit)
    {
        var sets = new List<byte>();
        int width = 0, height = 0;
        for (int i = 0; i + 4 < unit.Length;)
        {
            int start = unit[i..].IndexOf("\0\0\u0001"u8);
            if (start < 0) break;
            start += i + 3;
            int next = unit[start..].IndexOf("\0\0\u0001"u8);
            int end = next < 0 ? unit.Length : start + next;
            while (next >= 0 && end > start && unit[end - 1] == 0) end--;
            int type = unit[start] & 31;
            if (type is 7 or 8) { sets.AddRange([0, 0, 0, 1]); sets.AddRange(unit[start..end]); }
            if (type == 7) (width, height) = Size(unit[(start + 1)..end]);
            if (type is 1 or 5) break;
            i = next < 0 ? unit.Length : start + next;
        }
        if (width == 0) throw new InvalidDataException("The stream has no picture size.");
        return ([.. sets], width, height);
    }

    static (int, int) Size(ReadOnlySpan<byte> sps)
    {
        var plain = new List<byte>();
        for (int i = 0, zeros = 0; i < sps.Length; i++)
        {
            if (zeros >= 2 && sps[i] == 3) { zeros = 0; continue; }
            zeros = sps[i] == 0 ? zeros + 1 : 0;
            plain.Add(sps[i]);
        }
        int at = 0;
        int Bit() { int b = at / 8 < plain.Count ? plain[at / 8] >> (7 - at % 8) & 1 : 0; at++; return b; }
        int Bits(int n) { int v = 0; while (n-- > 0) v = v << 1 | Bit(); return v; }
        int Ue() { int n = 0; while (Bit() == 0 && n < 31) n++; return (1 << n) - 1 + Bits(n); }
        int Se() { int v = Ue(); return (v & 1) != 0 ? (v + 1) / 2 : -(v / 2); }
        int profile = Bits(8);
        Bits(16);
        Ue();
        int chroma = 1;
        if (profile is 100 or 110 or 122 or 244 or 44 or 83 or 86 or 118 or 128)
        {
            chroma = Ue();
            if (chroma == 3) Bit();
            Ue(); Ue(); Bit();
            if (Bit() == 1)
                for (int i = 0; i < (chroma == 3 ? 12 : 8); i++)
                    if (Bit() == 1) for (int j = 0, last = 8, next = 8; j < (i < 6 ? 16 : 64); j++) { if (next != 0) next = (last + Se() + 256) % 256; last = next == 0 ? last : next; }
        }
        Ue();
        int order = Ue();
        if (order == 0) Ue();
        else if (order == 1) { Bit(); Se(); Se(); for (int n = Ue(); n > 0; n--) Se(); }
        Ue(); Bit();
        int width = (Ue() + 1) * 16, lines = Ue() + 1, frames = Bit();
        int height = lines * 16 * (2 - frames);
        if (frames == 0) Bit();
        Bit();
        if (Bit() == 1)
        {
            int x = chroma is 1 or 2 ? 2 : 1, y = (chroma == 1 ? 2 : 1) * (2 - frames);
            int left = Ue(), right = Ue(), top = Ue(), bottom = Ue();
            width -= (left + right) * x;
            height -= (top + bottom) * y;
        }
        return (width, height);
    }
}
