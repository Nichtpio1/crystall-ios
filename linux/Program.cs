using System.Globalization;
using System.Net.Sockets;
using Avalonia.Controls.ApplicationLifetimes;

namespace Crystall;

static class Program
{
    static Socket? _single;
    public static bool Hidden { get; private set; }

    [STAThread]
    static int Main(string[] args)
    {
        // The app speaks English, so its dates do too
        var english = (CultureInfo)CultureInfo.InvariantCulture.Clone();
        (english.DateTimeFormat.ShortDatePattern, english.DateTimeFormat.ShortTimePattern) = ("d MMM yyyy", "HH:mm");
        CultureInfo.DefaultThreadCurrentCulture = CultureInfo.CurrentCulture = english;
        if (args is ["--play", var size]) return Play.Game.Run(size);
        if (args is ["--version"]) { Console.WriteLine(Updater.Mine.ToString(3)); return 0; }
        // One window is enough: the open one comes to the front
        if (!First(args.Contains("--tray"))) return 0;
        Hidden = args.Contains("--tray");
        return AppBuilder.Configure<App>().UsePlatformDetect().WithInterFont()
            // Without a graphics chip only what changed is drawn again, not the whole window. GL drawn by the processor is slower than drawing right away
            .With(new X11PlatformOptions { UseRetainedFramebuffer = true, GlxRendererBlacklist = ["llvmpipe", "softpipe", "swrast", "Software Rasterizer"] })
            .StartWithClassicDesktopLifetime(args, ShutdownMode.OnExplicitShutdown);
    }

    static bool First(bool hidden)
    {
        try
        {
            Directory.CreateDirectory(Settings.Folder);
            string name = Path.Combine(Settings.Folder, "open");
            // The path of a socket may only be 107 letters long
            var place = new UnixDomainSocketEndPoint(name.Length < 100 ? name : Path.Combine(Path.GetTempPath(), $"crystall-{Environment.UserName}"));
            using (var other = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified))
                try { other.Connect(place); other.Send([hidden ? (byte)0 : (byte)1]); return false; }
                catch (SocketException) { }
            File.Delete(place.ToString()!);
            _single = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
            _single.Bind(place);
            _single.Listen();
        }
        catch (Exception e) when (e is IOException or SocketException or UnauthorizedAccessException or ArgumentException) { }
        return true;
    }

    /// <summary>Calls this whenever Crystall is opened once more.</summary>
    public static void Listen(Action show)
    {
        if (_single is not { } socket) return;
        new Thread(() =>
        {
            byte[] what = new byte[1];
            while (true)
                try { using Socket one = socket.Accept(); one.ReceiveTimeout = 1000; if (one.Receive(what) == 1 && what[0] == 1) Dispatcher.UIThread.Post(show); }
                catch (SocketException) { Thread.Sleep(200); }
                catch (ObjectDisposedException) { return; }
        }) { IsBackground = true }.Start();
    }
}

public partial class App : Application
{
    public override void Initialize() => Avalonia.Markup.Xaml.AvaloniaXamlLoader.Load(this);

    public override void OnFrameworkInitializationCompleted()
    {
        Settings.Load();
        var window = new MainWindow();
        if (Program.Hidden) window.InTray(); else window.Show();
        Program.Listen(window.ToFront);
        Dispatcher.UIThread.UnhandledException += (_, e) =>
        {
            e.Handled = true;
            Console.Error.WriteLine(e.Exception);
            Session.Say("Something went wrong: " + e.Exception.Message);
        };
        _ = Updater.FollowAsync();
        base.OnFrameworkInitializationCompleted();
    }

    public static void End() { Settings.Save(); (Current?.ApplicationLifetime as IClassicDesktopStyleApplicationLifetime)?.Shutdown(); }
}
