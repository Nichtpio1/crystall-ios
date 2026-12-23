using System.Runtime.InteropServices;
using static Crystall.Media.Native;

namespace Crystall.Media;

/// <summary>Windows' H.264 decoder on the graphics card, set to give every picture back at once. For one thread.</summary>
sealed class VideoDecoder : IDisposable
{
    const int NeedMore = unchecked((int)0xC00D6D72), Changed = unchecked((int)0xC00D6D61), NotAccepting = unchecked((int)0xC00D36B5);
    readonly Graphics _graphics;
    readonly IMFDXGIDeviceManager _manager;
    readonly IMFTransform _decoder;
    static readonly byte[] Delimiter = [0, 0, 0, 1, 9, 0xF0];
    byte[] _unit = [];
    int _width, _height;
    bool _ready;

    public (int Width, int Height) Size => (_width, _height);

    public VideoDecoder(Graphics graphics)
    {
        StartMedia();
        _graphics = graphics;
        _decoder = (IMFTransform)Activator.CreateInstance(Type.GetTypeFromCLSID(new("62CE7E72-4C71-4d20-B15D-452831A87D9D"), true)!)!;
        _decoder.GetAttributes(out IMFAttributes attributes);
        attributes.SetUINT32(LowLatency, 1);
        MFCreateDXGIDeviceManager(out int token, out _manager);
        _manager.ResetDevice(graphics.Device, token);
        IntPtr manager = Marshal.GetIUnknownForObject(_manager);
        try { Check(_decoder.ProcessMessage(2, manager)); } finally { Marshal.Release(manager); }
        MFCreateMediaType(out IMFMediaType input);
        input.SetGUID(MajorType, Native.Video);
        input.SetGUID(SubType, H264);
        input.SetUINT64(FrameSize, Pair(1920, 1200)); // the stream says its own later
        input.SetUINT32(Interlace, 2);
        _decoder.SetInputType(0, input, 0);
        ChooseOutput();
        _decoder.ProcessMessage(0x10000000, 0);
        _decoder.ProcessMessage(0x10000003, 0);
    }

    void ChooseOutput()
    {
        for (int i = 0; _decoder.GetOutputAvailableType(0, i, out IMFMediaType type) >= 0; i++)
        {
            type.GetGUID(SubType, out Guid sub);
            if (sub != NV12) continue;
            _decoder.SetOutputType(0, type, 0);
            type.GetUINT64(FrameSize, out ulong size);
            (_width, _height) = ((int)(size >> 32), (int)size);
            // The part of it that is the picture (MFVideoArea: two offsets, then the size)
            byte[] area = new byte[16];
            if (Blob(type, area)) (_width, _height) = (BitConverter.ToInt32(area, 8), BitConverter.ToInt32(area, 12));
            _ready = true;
            return;
        }
        throw new NotSupportedException("This PC's graphics card cannot decode the stream.");
    }

    static unsafe bool Blob(IMFMediaType type, byte[] to)
    {
        IntPtr com = Marshal.GetComInterfaceForObject<IMFMediaType, IMFMediaType>(type);
        try
        {
            Guid key = Aperture;
            int size;
            fixed (byte* p = to) return ((delegate* unmanaged<IntPtr, Guid*, byte*, int, int*, int>)At(com, 15))(com, &key, p, to.Length, &size) >= 0 && size == to.Length;
        }
        finally { Marshal.Release(com); }
    }

    /// <summary>One access unit in; every picture that is ready goes to the callback.</summary>
    public void Decode(ReadOnlySpan<byte> data, long time, Action<Graphics.Target, long> picture)
    {
        // The decoder only knows that a picture is complete when the next one begins: a delimiter says so right away,
        // instead of a sixtieth of a second later
        if (_unit.Length < data.Length + 6) _unit = new byte[data.Length * 3 / 2 + 6];
        data.CopyTo(_unit);
        Delimiter.CopyTo(_unit.AsSpan(data.Length));
        IMFSample sample = Sample(_unit.AsSpan(0, data.Length + 6), time);
        try
        {
            int result = _decoder.ProcessInput(0, sample, 0);
            if (result == NotAccepting) { Take(picture); result = _decoder.ProcessInput(0, sample, 0); }
            Check(result);
        }
        finally { Marshal.ReleaseComObject(sample); }
        Take(picture);
    }

    void Take(Action<Graphics.Target, long> picture)
    {
        while (_ready)
        {
            var output = new OutputData();
            int result = _decoder.ProcessOutput(0, 1, ref output, out _);
            if (output.Events != 0) Marshal.Release(output.Events);
            if (result == Changed) { ChooseOutput(); continue; }
            if (result == NeedMore) return;
            Check(result);
            if (output.Sample == 0) return;
            var sample = (IMFSample)Marshal.GetObjectForIUnknown(output.Sample);
            Marshal.Release(output.Sample);
            IMFMediaBuffer? buffer = null;
            IntPtr texture = 0;
            try
            {
                sample.GetSampleTime(out long time);
                sample.GetBufferByIndex(0, out buffer);
                if (buffer is not IMFDXGIBuffer shared) throw new NotSupportedException("This PC's graphics card cannot decode the stream.");
                shared.GetResource(Texture2D, out texture);
                shared.GetSubresourceIndex(out int slice);
                picture(_graphics.Show(texture, slice, _width, _height), time);
            }
            finally
            {
                Release(ref texture);
                if (buffer is not null) Marshal.ReleaseComObject(buffer);
                Marshal.ReleaseComObject(sample);
            }
        }
    }

    public void Dispose()
    {
        _decoder.ProcessMessage(2, 0);
        Marshal.ReleaseComObject(_decoder);
        Marshal.ReleaseComObject(_manager);
    }
}
