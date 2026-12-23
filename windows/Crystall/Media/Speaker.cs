using System.IO;
using System.Runtime.InteropServices;

namespace Crystall.Media;

/// <summary>Plays the iPad's sound with as little delay as the network allows.</summary>
sealed unsafe class Speaker : IDisposable
{
    const int Rate = 48000, Frame = 4;
    readonly byte[] _ring = new byte[Rate * Frame]; // a second
    long _in, _out;
    readonly Lock _lock = new();
    readonly AutoResetEvent _wake = new(false);
    readonly Thread _thread;
    volatile bool _over;
    public volatile float Volume = 1;

    public Speaker()
    {
        _thread = new Thread(Run) { IsBackground = true, Name = "Crystall sound", Priority = ThreadPriority.Highest };
        _thread.SetApartmentState(ApartmentState.MTA);
        _thread.Start();
    }

    public void Add(ReadOnlySpan<byte> pcm)
    {
        lock (_lock)
        {
            if (pcm.Length > _ring.Length / 2) return;
            for (int i = 0; i < pcm.Length;)
            {
                int at = (int)((_in + i) % _ring.Length), count = Math.Min(pcm.Length - i, _ring.Length - at);
                pcm.Slice(i, count).CopyTo(_ring.AsSpan(at));
                i += count;
            }
            _in += pcm.Length;
            // More than 120 ms waiting: the network held it up, go on with what plays now
            if (_in - _out > Rate * Frame * 120 / 1000) _out = _in - Rate * Frame * 40 / 1000;
        }
    }

    void Run()
    {
        while (!_over)
        {
            // Again with the new one when headphones come or go
            try { Play(); } catch (Exception e) when (e is COMException or InvalidCastException or FileNotFoundException) { }
            if (!_over) Thread.Sleep(500);
        }
    }

    void Play()
    {
        var devices = (IMMDeviceEnumerator)Activator.CreateInstance(Type.GetTypeFromCLSID(new("BCDE0395-E52F-467C-8E3D-C4579291692E"), true)!)!;
        devices.GetDefaultAudioEndpoint(0, 0, out IMMDevice device);
        device.Activate(typeof(IAudioClient).GUID, 23, 0, out object made);
        var client = (IAudioClient)made;
        var format = new WaveFormat { Tag = 1, Channels = 2, Rate = Rate, BytesPerSecond = Rate * Frame, BlockAlign = Frame, Bits = 16 };
        client.Initialize(0, 0x80000000 | 0x08000000 | 0x00040000, 300_000, 0, format, 0);
        client.SetEventHandle(_wake.SafeWaitHandle.DangerousGetHandle());
        client.GetBufferSize(out int size);
        client.GetService(typeof(IAudioRenderClient).GUID, out object service);
        var render = (IAudioRenderClient)service;
        client.Start();
        bool filling = true;
        try
        {
            while (!_over)
            {
                if (!_wake.WaitOne(1000)) return; // the device is gone
                client.GetCurrentPadding(out int full);
                int frames = size - full;
                if (frames <= 0) continue;
                render.GetBuffer(frames, out IntPtr to);
                var out16 = new Span<short>((void*)to, frames * 2);
                out16.Clear();
                lock (_lock)
                {
                    int have = (int)((_in - _out) / Frame);
                    // After a gap a little is collected first, or it would crackle on
                    if (filling && have >= Rate * 25 / 1000) filling = false;
                    if (!filling)
                    {
                        int count = Math.Min(have, frames);
                        float volume = Volume;
                        for (int i = 0; i < count * 2; i++)
                        {
                            int at = (int)((_out + i * 2) % _ring.Length);
                            out16[i] = (short)((short)(_ring[at] | _ring[at + 1] << 8) * volume);
                        }
                        _out += count * Frame;
                        if (count < frames) filling = true;
                    }
                }
                render.ReleaseBuffer(frames, 0);
            }
        }
        finally
        {
            try { client.Stop(); } catch (COMException) { }
            Marshal.ReleaseComObject(render);
            Marshal.ReleaseComObject(client);
            Marshal.ReleaseComObject(device);
            Marshal.ReleaseComObject(devices);
        }
    }

    public void Dispose()
    {
        _over = true;
        _wake.Set();
        _thread.Join(1500);
    }
}
