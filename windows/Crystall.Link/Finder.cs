using System.Buffers.Binary;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;

namespace Crystall.Link;

public sealed record FoundPad(string Name, string Address, int Port);

/// <summary>Finds iPads with Crystall open: asks the local network the way Bonjour does (RFC 6762) and reads who answers.</summary>
public static class Finder
{
    public const string Service = "_crystall._tcp.local";
    static readonly IPEndPoint Group = new(IPAddress.Parse("224.0.0.251"), 5353);

    /// <summary>Asks for this long and reports every iPad once.</summary>
    public static async Task<List<FoundPad>> SearchAsync(TimeSpan time, CancellationToken cancel = default)
    {
        var sockets = new List<UdpClient>();
        try
        {
            NetworkInterface[] all;
            try { all = NetworkInterface.GetAllNetworkInterfaces(); } catch (NetworkInformationException) { all = []; }
            foreach (NetworkInterface net in all)
            {
                if (net.OperationalStatus != OperationalStatus.Up || !net.SupportsMulticast) continue;
                foreach (UnicastIPAddressInformation own in net.GetIPProperties().UnicastAddresses)
                {
                    if (own.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    try
                    {
                        var udp = new UdpClient(new IPEndPoint(own.Address, 0));
                        sockets.Add(udp);
                        udp.Client.SetSocketOption(SocketOptionLevel.IP, SocketOptionName.MulticastInterface, own.Address.GetAddressBytes());
                    }
                    catch (SocketException) { }
                }
            }
            var records = new Records();
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            limit.CancelAfter(time);
            var work = sockets.Select(udp => ListenAsync(udp, records, limit.Token)).ToList();
            byte[] question = Question();
            for (int i = 0; i < 3 && !limit.IsCancellationRequested; i++)
            {
                foreach (UdpClient udp in sockets)
                    try { await udp.SendAsync(question, Group, limit.Token).ConfigureAwait(false); }
                    catch (Exception e) when (e is SocketException or OperationCanceledException) { }
                try { await Task.Delay(TimeSpan.FromMilliseconds(time.TotalMilliseconds / 4), limit.Token).ConfigureAwait(false); }
                catch (OperationCanceledException) { }
            }
            await Task.WhenAll(work).ConfigureAwait(false);
            cancel.ThrowIfCancellationRequested();
            return records.Found();
        }
        finally { sockets.ForEach(s => s.Dispose()); }
    }

    static async Task ListenAsync(UdpClient udp, Records records, CancellationToken cancel)
    {
        while (!cancel.IsCancellationRequested)
        {
            try
            {
                UdpReceiveResult got = await udp.ReceiveAsync(cancel).ConfigureAwait(false);
                lock (records) records.Read(got.Buffer, got.RemoteEndPoint.Address);
            }
            catch (OperationCanceledException) { return; }
            catch (SocketException) { await Task.Delay(50, CancellationToken.None).ConfigureAwait(false); } // a network said the port is closed: go on listening
        }
    }

    static byte[] Question()
    {
        var q = new List<byte> { 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0 };
        foreach (string label in Service.Split('.')) { q.Add((byte)label.Length); q.AddRange(Encoding.ASCII.GetBytes(label)); }
        q.AddRange([0, 0, 12, 0x80, 1]); // PTR, and the answer may come straight to this PC
        return [.. q];
    }

    /// <summary>What the answers said.</summary>
    public sealed class Records
    {
        readonly Dictionary<string, (string Host, int Port, IPAddress From)> _services = new(StringComparer.OrdinalIgnoreCase);
        readonly Dictionary<string, IPAddress> _hosts = new(StringComparer.OrdinalIgnoreCase);

        public void Read(byte[] p, IPAddress from)
        {
            if (p.Length < 12) return;
            int at = 12;
            ushort Short(int i) => i + 2 <= p.Length ? BinaryPrimitives.ReadUInt16BigEndian(p.AsSpan(i)) : (ushort)0;
            for (int i = Short(4); i > 0; i--) { if (Name(p, ref at) is null) return; at += 4; }
            for (int i = Short(6) + Short(8) + Short(10); i > 0; i--)
            {
                string? name = Name(p, ref at);
                if (name is null || at + 10 > p.Length) return;
                int type = Short(at), length = Short(at + 8), data = at + 10;
                at = data + length;
                if (at > p.Length) return;
                if (type == 1 && length == 4) _hosts[name] = new IPAddress(p.AsSpan(data, 4));
                if (type == 33 && length > 6 && name.EndsWith("." + Service, StringComparison.OrdinalIgnoreCase))
                {
                    int to = data + 6;
                    if (Name(p, ref to) is { } host) _services[name] = (host, Short(data + 4), from);
                }
            }
        }

        public List<FoundPad> Found() => [.. _services.Select(s => new FoundPad(s.Key[..^(Service.Length + 1)],
            (s.Value.From.AddressFamily == AddressFamily.InterNetwork ? s.Value.From : _hosts.GetValueOrDefault(s.Value.Host, s.Value.From)).ToString(), s.Value.Port))];

        static string? Name(byte[] p, ref int at)
        {
            var name = new StringBuilder();
            int i = at, jumps = 0;
            bool jumped = false;
            while (i < p.Length)
            {
                int length = p[i];
                if (length == 0) { if (!jumped) at = i + 1; return name.ToString(); }
                if ((length & 0xC0) == 0xC0)
                {
                    if (i + 1 >= p.Length || ++jumps > 16) return null;
                    if (!jumped) at = i + 2;
                    jumped = true;
                    i = (length & 0x3F) << 8 | p[i + 1];
                    continue;
                }
                if (length > 63 || i + 1 + length > p.Length || name.Length > 255) return null;
                if (name.Length > 0) name.Append('.');
                name.Append(Encoding.UTF8.GetString(p, i + 1, length));
                i += length + 1;
            }
            return null;
        }
    }
}
