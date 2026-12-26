using System.Diagnostics;

namespace Crystall.Play;

/// <summary>
/// Opens the game's window. It is a process of its own: SDL wants the first thread for itself, and whatever happens there, this window stays.
/// </summary>
static class Playing
{
    static Process? _open;

    /// <summary>What the game should draw for this screen, in pixels.</summary>
    internal static (int Width, int Height) GamePixels(Visual on)
    {
        PixelRect screen = (TopLevel.GetTopLevel(on) as Window)?.Screens.Primary?.Bounds ?? new(0, 0, 0, 0);
        return Settings.Now.GamePixels(screen.Width, screen.Height);
    }

    internal static async void Open(MainWindow owner)
    {
        if (_open is not null) { Session.Say("The game's window is open already."); return; }
        Settings.Save();
        var (width, height) = GamePixels(owner);
        try
        {
            var start = new ProcessStartInfo(Environment.ProcessPath!) { ArgumentList = { "--play", $"{width}x{height}" }, RedirectStandardOutput = true, RedirectStandardError = true };
            using Process game = _open = Process.Start(start) ?? throw new InvalidOperationException("it did not start");
            string? last = null;
            game.ErrorDataReceived += (_, e) => { if (e.Data is { Length: > 0 } line) { Console.Error.WriteLine(line); last = line; } };
            game.BeginErrorReadLine();
            // It says what was changed there
            while (await game.StandardOutput.ReadLineAsync() is { } line)
                if (line is "dark 0" or "dark 1") { Settings.Now.Dark = line == "dark 1"; Settings.Save(); }
            await game.WaitForExitAsync();
            if (game.ExitCode != 0) Session.Say("The game's window closed by itself" + (last is null ? "." : ": " + last));
            else if (owner.IsVisible) owner.Activate();
        }
        catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException or IOException) { Session.Say("The game's window did not open: " + e.Message); }
        finally { _open = null; }
    }
}
