using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media.Imaging;

namespace Crystall.Media;

/// <summary>The picture Windows shows for a clip in its folders.</summary>
static class Thumbnail
{
    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFactory { [PreserveSig] int GetImage(Size2 size, int flags, out IntPtr bitmap); }

    [StructLayout(LayoutKind.Sequential)]
    struct Size2 { public int Width, Height; }

    [DllImport("shell32", CharSet = CharSet.Unicode)]
    static extern int SHCreateItemFromParsingName(string path, IntPtr context, in Guid id, [MarshalAs(UnmanagedType.Interface)] out IFactory? item);
    [DllImport("gdi32")]
    static extern bool DeleteObject(IntPtr what);

    public static BitmapSource? Of(string path, int width)
    {
        if (SHCreateItemFromParsingName(path, 0, typeof(IFactory).GUID, out IFactory? item) < 0 || item is null) return null;
        IntPtr bitmap = 0;
        try
        {
            // 8: a picture of what is in it, not the icon of its kind
            if (item.GetImage(new Size2 { Width = width, Height = width }, 8, out bitmap) < 0 || bitmap == 0) return null;
            BitmapSource source = Imaging.CreateBitmapSourceFromHBitmap(bitmap, 0, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
            source.Freeze();
            return source;
        }
        catch (COMException) { return null; }
        finally
        {
            if (bitmap != 0) DeleteObject(bitmap);
            Marshal.ReleaseComObject(item);
        }
    }
}
