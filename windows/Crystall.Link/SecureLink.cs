using System.Buffers.Binary;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;

namespace Crystall.Link;

/// <summary>The other side is not the one it was paired with, or a message was changed on its way.</summary>
public sealed class LinkBrokenException(string why, Guid peer = default) : IOException(why)
{
    /// <summary>Who said no, if it said so.</summary>
    public Guid Peer => peer;
}

/// <summary>What a message carries. The same numbers are in Natives/pclink/link.h.</summary>
public static class Kind
{
    public const byte Json = 1, Bytes = 2, Video = 3, Audio = 4, Input = 5, Error = 6, Pong = 7, Pointer = 8, End = 9;
}

/// <summary>
/// One encrypted connection between a PC and Crystall on an iPad.
/// Both sides make a fresh P-256 key for every connection. A paired PC mixes in the key from the pairing, so nobody
/// else can take part. While pairing, both work out six digits from everything exchanged so far: the PC shows them and
/// the player types them on the iPad. The PC commits to its random number before it sees the iPad's, so somebody in
/// between has one guess in a million.
/// Messages: length, IV, AES-256-CBC, HMAC-SHA256 (first 16 bytes) over a counter, the IV and the ciphertext.
/// </summary>
public sealed class SecureLink : IDisposable
{
    public const int MaxMessage = 4 << 20;
    const int PointLength = 65, NonceLength = 32, IdLength = 16, TagLength = 16;
    static readonly byte[] Magic = "CRYSPC01"u8.ToArray();

    readonly Socket _socket;
    readonly NetworkStream _stream;
    readonly Lock _sending = new();
    readonly Aes _sendAes = Aes.Create(), _receiveAes = Aes.Create();
    readonly byte[] _sendMac, _receiveMac, _pairKey;
    readonly byte[] _length = new byte[4];
    byte[] _in = new byte[64 << 10], _out = new byte[64 << 10], _plain = new byte[64 << 10];
    ulong _sent, _received;

    /// <summary>The six digits to compare; only means something while pairing.</summary>
    public string Code { get; }
    /// <summary>What both sides keep after the player confirmed the digits.</summary>
    public byte[] PairKey => _pairKey;
    /// <summary>The other side's identity (random, made once per installation).</summary>
    public Guid Peer { get; }
    public Socket Socket => _socket;

    SecureLink(Socket socket, NetworkStream stream, bool pc, byte[] shared, byte[] transcript, byte[]? pairKey, Guid peer)
    {
        _socket = socket;
        _stream = stream;
        Peer = peer;
        byte[] root = HMACSHA256.HashData(pairKey ?? new byte[32], (byte[])[.. shared, .. transcript]);
        byte[] Derive(string what) => HMACSHA256.HashData(root, Encoding.ASCII.GetBytes(what));
        (_sendAes.Key, _receiveAes.Key) = pc ? (Derive("pc enc"), Derive("pad enc")) : (Derive("pad enc"), Derive("pc enc"));
        (_sendMac, _receiveMac) = pc ? (Derive("pc mac"), Derive("pad mac")) : (Derive("pad mac"), Derive("pc mac"));
        _pairKey = Derive("pair key");
        Code = (BinaryPrimitives.ReadUInt64BigEndian(Derive("code")) % 1_000_000).ToString("D6");
        CryptographicOperations.ZeroMemory(shared);
        CryptographicOperations.ZeroMemory(root);
    }

    static void Tune(Socket socket)
    {
        socket.NoDelay = true;
        socket.SendTimeout = 15000;
        socket.ReceiveTimeout = 15000;
    }

    /// <summary>Connects a PC. Without a key it starts pairing.</summary>
    public static async Task<SecureLink> ConnectAsync(string host, int port, Guid me, byte[]? pairKey, CancellationToken cancel = default)
    {
        var socket = new Socket(SocketType.Stream, ProtocolType.Tcp);
        try
        {
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            limit.CancelAfter(6000);
            await socket.ConnectAsync(host, port, limit.Token).ConfigureAwait(false);
            Tune(socket);
            return await Task.Run(() => AsPc(socket, me, pairKey), cancel).ConfigureAwait(false);
        }
        catch
        {
            socket.Dispose();
            throw;
        }
    }

    static byte[] Point(ECDiffieHellman key)
    {
        ECParameters p = key.ExportParameters(false);
        return [4, .. p.Q.X!, .. p.Q.Y!];
    }

    static byte[] Shared(ECDiffieHellman mine, ReadOnlySpan<byte> theirs)
    {
        if (theirs[0] != 4) throw new LinkBrokenException("not a key");
        // Import fails for a point that is not on the curve
        using ECDiffieHellman other = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            Q = new ECPoint { X = theirs.Slice(1, 32).ToArray(), Y = theirs.Slice(33, 32).ToArray() },
        });
        return mine.DeriveRawSecretAgreement(other.PublicKey);
    }

    static SecureLink AsPc(Socket socket, Guid me, byte[]? pairKey)
    {
        var stream = new NetworkStream(socket, true);
        using ECDiffieHellman mine = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        byte[] nonce = RandomNumberGenerator.GetBytes(NonceLength);
        bool pairing = pairKey is null;
        byte[] first = [.. Magic, (byte)(pairing ? 1 : 0), .. me.ToByteArray(), .. Point(mine), .. pairing ? SHA256.HashData(nonce) : nonce];
        stream.Write(first);
        byte[] answer = new byte[Magic.Length + 1 + IdLength + PointLength + NonceLength];
        stream.ReadExactly(answer);
        if (!answer.AsSpan(0, Magic.Length).SequenceEqual(Magic)) throw new LinkBrokenException("this is not Crystall");
        if (answer[Magic.Length] != 0) throw new LinkBrokenException(answer[Magic.Length] == 1 ? "not paired" : "busy", new Guid(answer.AsSpan(Magic.Length + 1, IdLength)));
        if (pairing) stream.Write(nonce);
        byte[] transcript = SHA256.HashData((byte[])[.. first, .. answer, .. pairing ? nonce : []]);
        int at = Magic.Length + 1;
        var peer = new Guid(answer.AsSpan(at, IdLength));
        return new SecureLink(socket, stream, true, Shared(mine, answer.AsSpan(at + IdLength, PointLength)), transcript, pairKey, peer);
    }

    /// <summary>The iPad's side; Crystall has its own (Natives/pclink/link.m), this one is for tests.</summary>
    public static SecureLink Accept(Socket socket, Guid me, Func<Guid, byte[]?> keyOf, out bool pairing)
    {
        Tune(socket);
        var stream = new NetworkStream(socket, true);
        byte[] first = new byte[Magic.Length + 1 + IdLength + PointLength + NonceLength];
        stream.ReadExactly(first);
        if (!first.AsSpan(0, Magic.Length).SequenceEqual(Magic)) throw new LinkBrokenException("this is not Crystall");
        pairing = first[Magic.Length] == 1;
        int at = Magic.Length + 1;
        var peer = new Guid(first.AsSpan(at, IdLength));
        byte[]? key = pairing ? null : keyOf(peer);
        using ECDiffieHellman mine = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        byte[] answer = [.. Magic, (byte)(!pairing && key is null ? 1 : 0), .. me.ToByteArray(), .. Point(mine), .. RandomNumberGenerator.GetBytes(NonceLength)];
        stream.Write(answer);
        if (!pairing && key is null) throw new LinkBrokenException("not paired");
        byte[] nonce = [];
        if (pairing)
        {
            nonce = new byte[NonceLength];
            stream.ReadExactly(nonce);
            if (!SHA256.HashData(nonce).AsSpan().SequenceEqual(first.AsSpan(first.Length - NonceLength))) throw new LinkBrokenException("changed its number");
        }
        byte[] transcript = SHA256.HashData((byte[])[.. first, .. answer, .. nonce]);
        return new SecureLink(socket, stream, false, Shared(mine, first.AsSpan(at + IdLength, PointLength)), transcript, key, peer);
    }

    /// <summary>Waits without a limit for the next message (a player may take a while), or no longer than this.</summary>
    public int Patience { set => _socket.ReceiveTimeout = value; }

    public void Send(byte kind, ReadOnlySpan<byte> data)
    {
        if (data.Length >= MaxMessage) throw new ArgumentException("too long");
        lock (_sending)
        {
            int plain = data.Length + 1, padded = (plain / 16 + 1) * 16, total = 4 + 16 + padded + TagLength;
            // The counter goes in front of the IV for the check; it is not sent
            if (_out.Length < total + 8) _out = new byte[Math.Max(total + 8, _out.Length * 2)];
            if (_plain.Length < plain) _plain = new byte[Math.Max(plain, _plain.Length * 2)];
            _plain[0] = kind;
            data.CopyTo(_plain.AsSpan(1));
            Span<byte> iv = _out.AsSpan(12, 16);
            RandomNumberGenerator.Fill(iv);
            _sendAes.EncryptCbc(_plain.AsSpan(0, plain), iv, _out.AsSpan(28, padded));
            BinaryPrimitives.WriteUInt64BigEndian(_out.AsSpan(4), _sent++);
            Span<byte> tag = stackalloc byte[32];
            HMACSHA256.HashData(_sendMac, _out.AsSpan(4, 8 + 16 + padded), tag);
            tag[..TagLength].CopyTo(_out.AsSpan(28 + padded));
            BinaryPrimitives.WriteInt32BigEndian(_out.AsSpan(8), 16 + padded + TagLength);
            _stream.Write(_out, 8, total);
        }
    }

    /// <summary>The next message. Its data is only valid until the next call.</summary>
    public byte Receive(out ReadOnlyMemory<byte> data)
    {
        _stream.ReadExactly(_length);
        int length = BinaryPrimitives.ReadInt32BigEndian(_length), cipher = length - 16 - TagLength;
        if (cipher < 16 || cipher % 16 != 0 || length > MaxMessage + 64) throw new LinkBrokenException("wrong length");
        if (_in.Length < length + 8) _in = new byte[Math.Max(length + 8, _in.Length * 2)];
        BinaryPrimitives.WriteUInt64BigEndian(_in, _received++);
        _stream.ReadExactly(_in, 8, length);
        Span<byte> tag = stackalloc byte[32];
        HMACSHA256.HashData(_receiveMac, _in.AsSpan(0, 8 + 16 + cipher), tag);
        if (!CryptographicOperations.FixedTimeEquals(tag[..TagLength], _in.AsSpan(24 + cipher, TagLength))) throw new LinkBrokenException("changed on its way");
        // In place is not allowed to overlap, so the text goes to the front of a second buffer
        if (_text.Length < cipher) _text = new byte[Math.Max(cipher, _text.Length * 2)];
        int plain = _receiveAes.DecryptCbc(_in.AsSpan(24, cipher), _in.AsSpan(8, 16), _text);
        if (plain < 1) throw new LinkBrokenException("empty");
        data = _text.AsMemory(1, plain - 1);
        return _text[0];
    }
    byte[] _text = new byte[64 << 10];

    public void Dispose()
    {
        try { _socket.Shutdown(SocketShutdown.Both); } catch (Exception e) when (e is SocketException or ObjectDisposedException) { }
        _stream.Dispose();
        _socket.Dispose();
    }
}
