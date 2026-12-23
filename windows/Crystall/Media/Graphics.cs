using System.Runtime.InteropServices;
using static Crystall.Media.Native;

namespace Crystall.Media;

/// <summary>
/// The graphics card: turns decoded pictures (NV12) into ones a window can show, without a copy in main memory.
/// Direct3D 11 writes into a texture that Direct3D 9 opens too, because WPF's D3DImage takes only that.
/// </summary>
sealed unsafe class Graphics : IDisposable
{
    [StructLayout(LayoutKind.Sequential)] struct TextureDescription { public int Width, Height, Mips, Array, Format, Samples, Quality, Usage, Bind, Cpu, Misc; }
    [StructLayout(LayoutKind.Sequential)] struct Content { public int Interlace, RateIn, RateInPer, WidthIn, HeightIn, RateOut, RateOutPer, WidthOut, HeightOut, Use; }
    [StructLayout(LayoutKind.Sequential)] struct InputView { public int FourCC, Dimension, Mip, Slice; }
    [StructLayout(LayoutKind.Sequential)] struct OutputView { public int Dimension, Mip, First, Count; }
    [StructLayout(LayoutKind.Sequential)] struct VideoStream { public int Enable, OutputIndex, Frame, Past, Future; public IntPtr PastSurfaces, Surface, FutureSurfaces, PastRight, Right, FutureRight; }
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct Present9 { public int Width, Height, Format, Count, Samples, Quality, Effect; public IntPtr Window; public int Windowed, Depth, DepthFormat, Flags, Refresh, Interval; }

    /// <summary>A picture for the window: the Direct3D 9 surface of the shared texture.</summary>
    public sealed class Target { public IntPtr Texture11, View, Texture9, Surface9; public int Width, Height; }

    readonly IntPtr _device, _context, _videoDevice, _videoContext, _query;
    readonly IntPtr _d3d9, _device9;
    IntPtr _enumerator, _processor;
    int _width, _height;
    readonly Target?[] _targets = new Target?[3];
    int _next;
    readonly List<Target> _old = [];

    public IntPtr Device => _device;

    public Graphics()
    {
        // With video support, on the card if there is one that can
        D3D11CreateDevice(0, 1, 0, 0x820, null, 0, 7, out _device, out _, out _context);
        IntPtr threads = Query(_context, new("9B7E4E00-342C-4106-A19F-4F2704F689F0"));
        ((delegate* unmanaged<IntPtr, int, int>)At(threads, 5))(threads, 1);
        Marshal.Release(threads);
        _videoDevice = Query(_device, new("10EC4D5B-975A-4689-B9E4-D0AAC30FE333"));
        _videoContext = Query(_context, new("61F21C45-3C0E-4a74-9CEA-67100D9AD5E4"));
        long query = 0; // D3D11_QUERY_EVENT, no flags
        fixed (IntPtr* q = &_query) Check(((delegate* unmanaged<IntPtr, long*, IntPtr*, int>)At(_device, 24))(_device, &query, q));

        Direct3DCreate9Ex(32, out _d3d9);
        var present = new Present9 { Width = 1, Height = 1, Effect = 1, Windowed = 1, Window = GetDesktopWindow(), Interval = unchecked((int)0x80000000) };
        fixed (IntPtr* d = &_device9)
            Check(((delegate* unmanaged<IntPtr, int, int, IntPtr, int, Present9*, IntPtr, IntPtr*, int>)At(_d3d9, 20))(_d3d9, 0, 1, GetDesktopWindow(), 0x40 | 4 | 2, &present, 0, d));
    }

    Target Make(int width, int height)
    {
        var target = new Target { Width = width, Height = height };
        var description = new TextureDescription { Width = width, Height = height, Mips = 1, Array = 1, Format = 87, Samples = 1, Bind = 0x20 | 8, Misc = 2 };
        fixed (IntPtr* t = &target.Texture11) Check(((delegate* unmanaged<IntPtr, TextureDescription*, IntPtr, IntPtr*, int>)At(_device, 5))(_device, &description, 0, t));
        var view = new OutputView { Dimension = 1 };
        fixed (IntPtr* v = &target.View) Check(((delegate* unmanaged<IntPtr, IntPtr, IntPtr, OutputView*, IntPtr*, int>)At(_videoDevice, 9))(_videoDevice, target.Texture11, _enumerator, &view, v));
        IntPtr shared = Query(target.Texture11, new("035f3ab4-482e-4e50-b41f-8a7f8bd8960b")), handle = 0;
        Check(((delegate* unmanaged<IntPtr, IntPtr*, int>)At(shared, 8))(shared, &handle));
        Marshal.Release(shared);
        fixed (IntPtr* t = &target.Texture9) Check(((delegate* unmanaged<IntPtr, int, int, int, int, int, int, IntPtr*, IntPtr*, int>)At(_device9, 23))(_device9, width, height, 1, 1, 21, 0, t, &handle));
        fixed (IntPtr* s = &target.Surface9) Check(((delegate* unmanaged<IntPtr, int, IntPtr*, int>)At(target.Texture9, 18))(target.Texture9, 0, s));
        return target;
    }

    static void Free(Target target)
    {
        Release(ref target.Surface9);
        Release(ref target.Texture9);
        Release(ref target.View);
        Release(ref target.Texture11);
    }

    void Prepare(int width, int height)
    {
        if (_processor != 0 && _width == width && _height == height) return;
        Release(ref _processor);
        Release(ref _enumerator);
        (_width, _height) = (width, height);
        var content = new Content { RateIn = 60, RateInPer = 1, WidthIn = width, HeightIn = height, RateOut = 60, RateOutPer = 1, WidthOut = width, HeightOut = height, Use = 1 };
        fixed (IntPtr* e = &_enumerator) Check(((delegate* unmanaged<IntPtr, Content*, IntPtr*, int>)At(_videoDevice, 10))(_videoDevice, &content, e));
        fixed (IntPtr* p = &_processor) Check(((delegate* unmanaged<IntPtr, IntPtr, int, IntPtr*, int>)At(_videoDevice, 4))(_videoDevice, _enumerator, 0, p));
        // The iPad sends BT.709 in the video range; the screen has the full range. Nothing may be "improved" on the way
        int input = 1 << 2 | 1 << 4, output = 0;
        ((delegate* unmanaged<IntPtr, IntPtr, int, int*, void>)At(_videoContext, 28))(_videoContext, _processor, 0, &input);
        ((delegate* unmanaged<IntPtr, IntPtr, int*, void>)At(_videoContext, 15))(_videoContext, _processor, &output);
        ((delegate* unmanaged<IntPtr, IntPtr, int, int, void>)At(_videoContext, 37))(_videoContext, _processor, 0, 0);
        // The window may still show an old one: they stay until the end
        for (int i = 0; i < _targets.Length; i++) { if (_targets[i] is { } old) _old.Add(old); _targets[i] = null; }
    }

    /// <summary>Makes a decoded picture ready for the window and waits until the card is done with it.</summary>
    public Target Show(IntPtr texture, int slice, int width, int height)
    {
        Prepare(width, height);
        Target target = _targets[_next] ??= Make(width, height);
        _next = (_next + 1) % _targets.Length;
        var view = new InputView { Dimension = 1, Slice = slice };
        IntPtr input = 0;
        Check(((delegate* unmanaged<IntPtr, IntPtr, IntPtr, InputView*, IntPtr*, int>)At(_videoDevice, 8))(_videoDevice, texture, _enumerator, &view, &input));
        try
        {
            // A decoder's texture may be larger than its picture (1088 lines for 1080)
            var part = new Rect { Right = width, Bottom = height };
            ((delegate* unmanaged<IntPtr, IntPtr, int, int, Rect*, void>)At(_videoContext, 30))(_videoContext, _processor, 0, 1, &part);
            var stream = new VideoStream { Enable = 1, Surface = input };
            Check(((delegate* unmanaged<IntPtr, IntPtr, IntPtr, int, int, VideoStream*, int>)At(_videoContext, 53))(_videoContext, _processor, target.View, 0, 1, &stream));
        }
        finally { Marshal.Release(input); }
        ((delegate* unmanaged<IntPtr, IntPtr, void>)At(_context, 28))(_context, _query);
        long limit = Environment.TickCount64 + 100;
        int done = 0;
        while (((delegate* unmanaged<IntPtr, IntPtr, int*, int, int, int>)At(_context, 29))(_context, _query, &done, 4, 0) == 1 && Environment.TickCount64 < limit) Thread.Yield();
        return target;
    }

    public void Dispose()
    {
        foreach (Target target in _targets.OfType<Target>().Concat(_old)) Free(target);
        foreach (IntPtr one in new[] { _processor, _enumerator, _query, _videoContext, _videoDevice, _context, _device, _device9, _d3d9 }) if (one != 0) Marshal.Release(one);
    }
}
