using System.Net.Sockets;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Controls;
using Crystall.Link;

namespace Crystall.Pages;

/// <summary>Finds iPads and pairs with one.</summary>
public partial class PairPanel : UserControl
{
    CancellationTokenSource? _search, _pair;

    public PairPanel()
    {
        InitializeComponent();
        Loaded += (_, _) => _ = LookAsync();
        Unloaded += (_, _) => { _search?.Cancel(); _pair?.Cancel(); };
    }

    async Task LookAsync()
    {
        _search?.Cancel();
        CancellationToken cancel = (_search = new()).Token;
        var all = new Dictionary<string, FoundPad>();
        try
        {
            for (int round = 0; !cancel.IsCancellationRequested; round++)
            {
                foreach (FoundPad pad in await Finder.SearchAsync(TimeSpan.FromSeconds(round == 0 ? 1.5 : 4), cancel)) all[pad.Name] = pad;
                Found.ItemsSource = all.Values.OrderBy(p => p.Name).ToList();
                Looking.Visibility = all.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                if (round == 3) LookingText.Text = "Still looking. If nothing appears: is the network set to \"Private\" in Windows, may Crystall use the local network in the settings of the iPhone or iPad, and is “My PC” on in Crystall for Android?";
            }
        }
        catch (OperationCanceledException) { }
    }

    void Connect(object sender, RoutedEventArgs e) => _ = PairAsync((FoundPad)((Button)sender).Tag);

    void ConnectTyped(object sender, RoutedEventArgs e)
    {
        string[] parts = Typed.Text.Trim().Split(':');
        if (parts is [{ Length: > 0 }]) parts = [parts[0], "51515"]; // the usual one
        if (parts is [{ Length: > 0 } host, var port] && int.TryParse(port, out int number) && number is > 0 and < 65536) _ = PairAsync(new(host, host, number));
        else Session.Say("Write the address as Crystall shows it on the device, for example 192.168.1.20:51515.");
    }

    void Cancel(object sender, RoutedEventArgs e) => _pair?.Cancel();

    async Task PairAsync(FoundPad pad)
    {
        _pair?.Cancel();
        CancellationTokenSource pair = _pair = new();
        try
        {
            var (peer, key) = await Pad.PairAsync(pad.Address, pad.Port, Settings.Now.Me, Environment.MachineName, code => Dispatcher.Invoke(() =>
            {
                CodeHead.Text = $"Type this code on {pad.Name}";
                Code.Text = code[..3] + " " + code[3..];
                CodeBox.Visibility = Visibility.Visible;
                Search.Visibility = Visibility.Collapsed;
            }), pair.Token);
            var paired = new PairedPad { Id = peer, Name = pad.Name, Address = pad.Address, Port = pad.Port, Key = ProtectedData.Protect(key, null, DataProtectionScope.CurrentUser) };
            Settings.Now.Pads.RemoveAll(p => p.Id == peer);
            Settings.Now.Pads.Add(paired);
            _search?.Cancel();
            Session.Choose(paired);
            Session.Say($"Connected with {pad.Name}.");
        }
        catch (OperationCanceledException) when (pair.IsCancellationRequested) { }
        catch (Exception e) when (Session.Expected(e))
        {
            Session.Say(e switch
            {
                PadException => e.Message,
                LinkBrokenException { Message: "busy" } => "The device is asking for another code right now. Try again in a moment.",
                SocketException or OperationCanceledException => $"{pad.Name} did not answer. Is Crystall open on it?",
                _ => "The device stopped pairing.",
            });
        }
        finally { if (_pair == pair) { CodeBox.Visibility = Visibility.Collapsed; Search.Visibility = Visibility.Visible; } }
    }
}
