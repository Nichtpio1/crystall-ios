using System.Runtime.InteropServices;

namespace Crystall.Play;

enum What { Nothing, Close, KeyDown, KeyUp, Text, Move, ButtonDown, ButtonUp, Wheel, Focus, Blur, Size, Picture }

[StructLayout(LayoutKind.Sequential)]
unsafe struct Happening
{
    public What Type;
    public int A, B, Repeat;
    public float X, Y, PixelX, PixelY, Dx, Dy;
    public fixed byte Letters[64];
    public string Text { get { fixed (byte* at = Letters) return Marshal.PtrToStringUTF8((IntPtr)at) ?? ""; } }
}

/// <summary>native/play.c</summary>
static unsafe partial class Native
{
    const string Lib = "libcrystallplay.so";
    [LibraryImport(Lib)] private static partial IntPtr cr_error();
    public static string Error => Marshal.PtrToStringUTF8(cr_error()) is { Length: > 0 } text ? text : "no reason given";
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)] public static partial int cr_open(string title, int full);
    [LibraryImport(Lib)] public static partial void cr_close();
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)] public static partial void cr_title(string title);
    [LibraryImport(Lib)] public static partial void cr_shape(int shape);
    [LibraryImport(Lib)] public static partial void cr_size(out int w, out int h, out float scale);
    [LibraryImport(Lib)] public static partial void cr_catch(int on);
    [LibraryImport(Lib)] public static partial void cr_awake(int on);
    [LibraryImport(Lib)] public static partial void cr_warp(float x, float y);
    [LibraryImport(Lib)] public static partial int cr_event(out Happening to, int wait);
    [LibraryImport(Lib)] public static partial int cr_pad(int index, byte* to);
    [LibraryImport(Lib)] public static partial int cr_decoder();
    [LibraryImport(Lib)] public static partial int cr_decode(byte* data, int size, long time, out long shown);
    [LibraryImport(Lib)] public static partial void cr_forget();
    [LibraryImport(Lib)] public static partial void cr_overlay(IntPtr pixels, int w, int h);
    [LibraryImport(Lib)] public static partial int cr_draw();
    [LibraryImport(Lib)] public static partial int cr_snapshot(byte* to, int room, out int w, out int h);
    [LibraryImport(Lib)] public static partial int cr_speaker(int on, float volume);
    [LibraryImport(Lib)] public static partial void cr_sound(byte* data, int size);
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)] public static partial IntPtr cr_mux_open(string name, byte* sets, int size, int w, int h, int rate);
    [LibraryImport(Lib)] public static partial int cr_mux_video(IntPtr mux, byte* data, int size, long time, int key);
    [LibraryImport(Lib)] public static partial int cr_mux_audio(IntPtr mux, byte* data, int frames, long time);
    [LibraryImport(Lib)] public static partial int cr_mux_close(IntPtr mux);
}

/// <summary>An MP4 file that is being written; times in 100 ns, as the recorder has them.</summary>
sealed unsafe class Mp4 : IDisposable
{
    IntPtr _mux;
    readonly string _file;
    readonly long _start;

    public Mp4(string file, byte[] key, int framerate, long start)
    {
        (_file, _start) = (file, start);
        Directory.CreateDirectory(Path.GetDirectoryName(file)!);
        (byte[] sets, int width, int height) = H264Headers.Read(key);
        fixed (byte* at = sets) _mux = Native.cr_mux_open(file, at, sets.Length, width, height, framerate);
        if (_mux == 0) throw new IOException("the file could not be made");
    }

    public void Write(byte[] data, long time, bool video, bool key)
    {
        long at = (time - _start) / 10;
        if (at < 0) { if (video) at = 0; else return; }
        fixed (byte* from = data)
            if ((video ? Native.cr_mux_video(_mux, from, data.Length, at, key ? 1 : 0) : Native.cr_mux_audio(_mux, from, data.Length / 4, at)) == 0) throw new IOException("the file could not be written. Is the disk full?");
    }

    public void Finish()
    {
        (IntPtr mux, _mux) = (_mux, 0);
        if (Native.cr_mux_close(mux) == 0) throw new IOException("the file could not be finished. Is the disk full?");
    }

    // Not finished: something went wrong, half a file is of no use
    public void Dispose()
    {
        if (_mux == 0) return;
        Native.cr_mux_close(_mux);
        _mux = 0;
        try { File.Delete(_file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
