using System.Runtime.InteropServices;

namespace Crystall.Media;

// The parts of Windows that play and write video and sound (Media Foundation, Direct3D, WASAPI, XInput).
// Every interface lists its functions in Windows' order; the ones this app does not call are only placeholders.

[ComImport, Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFAttributes
{
    void GetItem(); void GetItemType(); void CompareItem(); void Compare();
    [PreserveSig] int GetUINT32(in Guid key, out uint value);
    [PreserveSig] int GetUINT64(in Guid key, out ulong value);
    void GetDouble(); void GetGUID(in Guid key, out Guid value); void GetStringLength(); void GetString(); void GetAllocatedString();
    void GetBlobSize(); void GetBlob(); void GetAllocatedBlob(); void GetUnknown(); void SetItem(); void DeleteItem(); void DeleteAllItems();
    void SetUINT32(in Guid key, uint value);
    void SetUINT64(in Guid key, ulong value);
    void SetDouble();
    void SetGUID(in Guid key, in Guid value);
    void SetString();
    void SetBlob(in Guid key, [MarshalAs(UnmanagedType.LPArray, SizeParamIndex = 2)] byte[] data, int size);
}

[ComImport, Guid("44ae0fa8-ea31-4109-8d2e-4cae4997c555"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFMediaType : IMFAttributes
{
    new void GetItem(); new void GetItemType(); new void CompareItem(); new void Compare();
    [PreserveSig] new int GetUINT32(in Guid key, out uint value);
    [PreserveSig] new int GetUINT64(in Guid key, out ulong value);
    new void GetDouble(); new void GetGUID(in Guid key, out Guid value); new void GetStringLength(); new void GetString(); new void GetAllocatedString();
    new void GetBlobSize(); new void GetBlob(); new void GetAllocatedBlob(); new void GetUnknown(); new void SetItem(); new void DeleteItem(); new void DeleteAllItems();
    new void SetUINT32(in Guid key, uint value);
    new void SetUINT64(in Guid key, ulong value);
    new void SetDouble();
    new void SetGUID(in Guid key, in Guid value);
    new void SetString();
    new void SetBlob(in Guid key, [MarshalAs(UnmanagedType.LPArray, SizeParamIndex = 2)] byte[] data, int size);
}

[ComImport, Guid("045FA593-8799-42b8-BC8D-8968C6453507"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFMediaBuffer
{
    void Lock(out IntPtr data, out int max, out int length);
    void Unlock();
    void GetCurrentLength(out int length);
    void SetCurrentLength(int length);
}

[ComImport, Guid("e7174cfa-1c9e-48b1-8866-626226bfc258"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFDXGIBuffer
{
    void GetResource(in Guid id, out IntPtr resource);
    void GetSubresourceIndex(out int index);
}

[ComImport, Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFSample
{
    void GetItem(); void GetItemType(); void CompareItem(); void Compare(); void GetUINT32(); void GetUINT64(); void GetDouble(); void GetGUID();
    void GetStringLength(); void GetString(); void GetAllocatedString(); void GetBlobSize(); void GetBlob(); void GetAllocatedBlob(); void GetUnknown();
    void SetItem(); void DeleteItem(); void DeleteAllItems();
    void SetUINT32(in Guid key, uint value);
    void SetUINT64(); void SetDouble(); void SetGUID(); void SetString(); void SetBlob(); void SetUnknown(); void LockStore(); void UnlockStore();
    void GetCount(); void GetItemByIndex(); void CopyAllItems();
    void GetSampleFlags(); void SetSampleFlags();
    void GetSampleTime(out long time);
    void SetSampleTime(long time);
    void GetSampleDuration(out long time);
    void SetSampleDuration(long time);
    void GetBufferCount(out int count);
    void GetBufferByIndex(int index, out IMFMediaBuffer buffer);
    void ConvertToContiguousBuffer(out IMFMediaBuffer buffer);
    void AddBuffer(IMFMediaBuffer buffer);
}

[StructLayout(LayoutKind.Sequential)] struct OutputInfo { public int Flags, Size, Alignment; }
[StructLayout(LayoutKind.Sequential)] struct OutputData { public int Stream; public IntPtr Sample; public int Status; public IntPtr Events; }

[ComImport, Guid("bf94c121-5b05-4e6f-8000-ba598961414d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFTransform
{
    void GetStreamLimits(); void GetStreamCount(); void GetStreamIDs(); void GetInputStreamInfo();
    void GetOutputStreamInfo(int stream, out OutputInfo info);
    void GetAttributes(out IMFAttributes attributes);
    void GetInputStreamAttributes(); void GetOutputStreamAttributes(); void DeleteInputStream(); void AddInputStreams(); void GetInputAvailableType();
    [PreserveSig] int GetOutputAvailableType(int stream, int index, out IMFMediaType type);
    void SetInputType(int stream, IMFMediaType type, int flags);
    void SetOutputType(int stream, IMFMediaType type, int flags);
    void GetInputCurrentType();
    void GetOutputCurrentType(int stream, out IMFMediaType type);
    void GetInputStatus(); void GetOutputStatus(); void SetOutputBounds(); void ProcessEvent();
    [PreserveSig] int ProcessMessage(int message, IntPtr parameter);
    [PreserveSig] int ProcessInput(int stream, IMFSample sample, int flags);
    [PreserveSig] int ProcessOutput(int flags, int count, ref OutputData data, out int status);
}

[ComImport, Guid("eb533d5d-2db6-40f8-97a9-494692014f07"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFDXGIDeviceManager
{
    void CloseDeviceHandle(); void GetVideoService(); void LockDevice(); void OpenDeviceHandle();
    void ResetDevice(IntPtr device, int token);
}

[ComImport, Guid("3137f1cd-fe5e-4805-a5d8-fb477448cb3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMFSinkWriter
{
    void AddStream(IMFMediaType type, out int index);
    void SetInputMediaType(int index, IMFMediaType type, IntPtr parameters);
    void BeginWriting();
    void WriteSample(int index, IMFSample sample);
    void SendStreamTick(); void PlaceMarker(); void NotifyEndOfSegment(); void Flush();
    void DoFinalize();
}

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator
{
    void EnumAudioEndpoints();
    void GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
}

[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice
{
    void Activate(in Guid id, int context, IntPtr parameters, [MarshalAs(UnmanagedType.IUnknown)] out object client);
}

[StructLayout(LayoutKind.Sequential, Pack = 2)]
struct WaveFormat { public short Tag, Channels; public int Rate, BytesPerSecond; public short BlockAlign, Bits, Extra; }

[ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioClient
{
    void Initialize(int share, uint flags, long duration, long period, in WaveFormat format, IntPtr session);
    void GetBufferSize(out int frames);
    void GetStreamLatency();
    void GetCurrentPadding(out int frames);
    void IsFormatSupported(); void GetMixFormat(); void GetDevicePeriod();
    void Start(); void Stop(); void Reset();
    void SetEventHandle(IntPtr handle);
    void GetService(in Guid id, [MarshalAs(UnmanagedType.IUnknown)] out object service);
}

[ComImport, Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioRenderClient
{
    void GetBuffer(int frames, out IntPtr data);
    void ReleaseBuffer(int frames, int flags);
}

static unsafe class Native
{
    [DllImport("mfplat", ExactSpelling = true, PreserveSig = false)] public static extern void MFStartup(int version, int flags);
    [DllImport("mfplat", ExactSpelling = true, PreserveSig = false)] public static extern void MFCreateMediaType(out IMFMediaType type);
    [DllImport("mfplat", ExactSpelling = true, PreserveSig = false)] public static extern void MFCreateSample(out IMFSample sample);
    [DllImport("mfplat", ExactSpelling = true, PreserveSig = false)] public static extern void MFCreateMemoryBuffer(int size, out IMFMediaBuffer buffer);
    [DllImport("mfplat", ExactSpelling = true, PreserveSig = false)] public static extern void MFCreateDXGIDeviceManager(out int token, out IMFDXGIDeviceManager manager);
    [DllImport("mfreadwrite", ExactSpelling = true, PreserveSig = false, CharSet = CharSet.Unicode)] public static extern void MFCreateSinkWriterFromURL(string url, IntPtr stream, IMFAttributes? attributes, out IMFSinkWriter writer);
    [DllImport("d3d11", ExactSpelling = true, PreserveSig = false)]
    public static extern void D3D11CreateDevice(IntPtr adapter, int driver, IntPtr software, uint flags, int* levels, int levelCount, int sdk, out IntPtr device, out int level, out IntPtr context);
    [DllImport("d3d9", ExactSpelling = true, PreserveSig = false)] public static extern void Direct3DCreate9Ex(int sdk, out IntPtr d3d);
    [DllImport("user32", ExactSpelling = true)] public static extern IntPtr GetDesktopWindow();
    [DllImport("xinput1_4", ExactSpelling = true)] public static extern int XInputGetState(int index, byte* state);

    static readonly Lazy<bool> Started = new(() => { MFStartup(0x20070, 1); return true; });
    public static void StartMedia() => _ = Started.Value;

    public static readonly Guid MajorType = new("48eba18e-f8c9-4687-bf11-0a74c9f96a8f"), SubType = new("f7e34c9a-42e8-4714-b74b-cb29d72c35e5"),
        FrameSize = new("1652c33d-d6b2-4012-b834-72030849a37d"), FrameRate = new("c459a2e8-3d2c-4e44-b132-fee5156c7bb0"), PixelAspect = new("c6376a1e-8d0a-4027-be45-6d9a0ad39bb6"),
        Interlace = new("e2724bb8-e676-4806-b4b2-a8d6efb44ccd"), Bitrate = new("20332624-fb0d-4d9e-bd0d-cbf6786c102e"), SequenceHeader = new("3c036de7-3ad0-4c9e-9216-ee6d6ac21cb3"),
        Aperture = new("66758743-7e5f-400d-980a-aa8596c85696"),
        Video = new("73646976-0000-0010-8000-00aa00389b71"), Audio = new("73647561-0000-0010-8000-00aa00389b71"),
        H264 = new("34363248-0000-0010-8000-00aa00389b71"), NV12 = new("3231564e-0000-0010-8000-00aa00389b71"),
        Aac = new("00001610-0000-0010-8000-00aa00389b71"), Pcm = new("00000001-0000-0010-8000-00aa00389b71"),
        Channels = new("37e48bf5-645e-4c5b-89de-ada9e29b696a"), Rate = new("5faeeae7-0290-4c31-9e8a-c534f68d9dba"), BytesPerSecond = new("1aab75c8-cfef-451c-ab95-ac034b8e1731"),
        BlockAlign = new("322de230-9eeb-43bd-ab7a-ff412251541d"), Bits = new("f2deb57f-40fa-4764-aa33-ed4f2d1ff669"),
        LowLatency = new("9c27891a-ed7a-40e1-88e8-b22727a024ee"), CleanPoint = new("9cdf01d8-a0f0-43ba-b077-eaa06cbd728d"),
        Texture2D = new("6f15aaf2-d208-4e89-9ab4-489535d34f9c");

    public static ulong Pair(int high, int low) => (ulong)(uint)high << 32 | (uint)low;

    /// <summary>A function of a COM object by its place in the table.</summary>
    public static void* At(IntPtr com, int index) => (*(void***)com)[index];
    public static void Check(int result) { if (result < 0) Marshal.ThrowExceptionForHR(result); }
    public static IntPtr Query(IntPtr com, Guid id) { Check(Marshal.QueryInterface(com, in id, out IntPtr found)); return found; }
    public static void Release(ref IntPtr com) { if (com != 0) Marshal.Release(com); com = 0; }

    public static IMFSample Sample(ReadOnlySpan<byte> data, long time, long duration = 0)
    {
        MFCreateMemoryBuffer(data.Length, out IMFMediaBuffer buffer);
        buffer.Lock(out IntPtr to, out _, out _);
        data.CopyTo(new Span<byte>((void*)to, data.Length));
        buffer.Unlock();
        buffer.SetCurrentLength(data.Length);
        MFCreateSample(out IMFSample sample);
        sample.AddBuffer(buffer);
        sample.SetSampleTime(time);
        if (duration > 0) sample.SetSampleDuration(duration);
        Marshal.ReleaseComObject(buffer);
        return sample;
    }
}
