using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;

namespace Crystall.Pages;

/// <summary>A page that shows something of the iPad and follows its changes.</summary>
public class PadPage : UserControl
{
    public PadPage()
    {
        Loaded += (_, _) => { Session.Changed += Show; Show(); };
        Unloaded += (_, _) => Session.Changed -= Show;
    }

    protected virtual void Show() { }

    protected static Visibility If(bool yes) => yes ? Visibility.Visible : Visibility.Collapsed;
}

/// <summary>An image that is fetched from the iPad when it comes on the screen: Remote="instance|kind|file".</summary>
public sealed class PadImage : Image
{
    public static readonly DependencyProperty RemoteProperty = DependencyProperty.Register(nameof(Remote), typeof(string), typeof(PadImage), new(null, (o, _) => ((PadImage)o).Load()));
    public string? Remote { get => (string?)GetValue(RemoteProperty); set => SetValue(RemoteProperty, value); }

    async void Load()
    {
        string? remote = Remote;
        Source = null;
        if (remote?.Split('|') is not [var instance, var kind, var file]) return;
        BitmapSource? picture = await Pictures.Get(instance, kind, file, 400);
        if (remote != Remote || picture is null) return;
        // Block art stays sharp
        System.Windows.Media.RenderOptions.SetBitmapScalingMode(this, picture.PixelWidth <= 128 ? System.Windows.Media.BitmapScalingMode.NearestNeighbor : System.Windows.Media.BitmapScalingMode.HighQuality);
        Source = picture;
    }
}
