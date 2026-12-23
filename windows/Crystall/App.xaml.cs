using System.Windows;
using System.Windows.Threading;

namespace Crystall;

public partial class App : Application
{
    static Mutex? _single;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // The app speaks English, so its dates and numbers do too
        var english = System.Globalization.CultureInfo.GetCultureInfo("en-GB");
        System.Globalization.CultureInfo.DefaultThreadCurrentCulture = System.Globalization.CultureInfo.CurrentCulture = english;
        System.Globalization.CultureInfo.DefaultThreadCurrentUICulture = System.Globalization.CultureInfo.CurrentUICulture = english;
        // One window is enough; tests use a folder of their own
        _single = new Mutex(true, "Crystall for Windows " + Settings.Folder.ToLowerInvariant().Replace('\\', '/'), out bool first);
        if (!first) { MessageBox.Show("Crystall is already open.", "Crystall"); Shutdown(); return; }
        DispatcherUnhandledException += Failed;
        Settings.Load();
        new MainWindow().Show();
    }

    static void Failed(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        e.Handled = true;
        MessageBox.Show("Something went wrong:\n" + e.Exception.Message, "Crystall", MessageBoxButton.OK, MessageBoxImage.Warning);
    }
}
