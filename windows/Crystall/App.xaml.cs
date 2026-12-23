using System.Windows;
using System.Windows.Threading;

namespace Crystall;

public partial class App : Application
{
    static Mutex? _single, _open;
    static EventWaitHandle? _show;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // The app speaks English, so its dates and numbers do too
        var english = System.Globalization.CultureInfo.GetCultureInfo("en-GB");
        System.Globalization.CultureInfo.DefaultThreadCurrentCulture = System.Globalization.CultureInfo.CurrentCulture = english;
        System.Globalization.CultureInfo.DefaultThreadCurrentUICulture = System.Globalization.CultureInfo.CurrentUICulture = english;
        // One window is enough; tests use a folder of their own
        string mine = "Crystall for Windows " + Settings.Folder.ToLowerInvariant().Replace('\\', '/');
        _single = new Mutex(true, mine, out bool first);
        _show = new EventWaitHandle(false, EventResetMode.AutoReset, mine + " show");
        if (!first) { _show.Set(); Shutdown(); return; } // the open one comes to the front
        _open = new Mutex(false, "CrystallForWindows"); // the installer waits for this one
        DispatcherUnhandledException += Failed;
        Settings.Load();
        var window = new MainWindow();
        MainWindow = window;
        if (e.Args.Contains("--tray")) window.InTray(); else window.Show();
        var wait = new Thread(() => { while (_show.WaitOne()) Dispatcher.BeginInvoke(window.ToFront); }) { IsBackground = true };
        wait.Start();
        _ = Updater.FollowAsync();
    }

    static void Failed(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        e.Handled = true;
        MessageBox.Show("Something went wrong:\n" + e.Exception.Message, "Crystall", MessageBoxButton.OK, MessageBoxImage.Warning);
    }
}
