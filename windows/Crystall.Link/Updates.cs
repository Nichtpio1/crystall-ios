using System.Security.Cryptography;
using System.Text.Json;

namespace Crystall.Link;

/// <summary>What is on offer: windows.json beside the installer in the release "windows".</summary>
public sealed record Update(string Version, string Sha256, long Size)
{
    public const string Place = "https://github.com/Nichtpio1/crystall-ios/releases/download/windows/";

    /// <summary>null: this version is the newest.</summary>
    public static Update? Newer(string json, Version mine)
    {
        Update? one = JsonSerializer.Deserialize(json, LinkJson.Default.Update);
        return one is { Sha256.Length: 64, Size: > 0 } && System.Version.TryParse(one.Version, out Version? there) && there > mine ? one : null;
    }

    public static async Task<Update?> LookAsync(HttpClient web, Version mine, CancellationToken cancel = default) =>
        Newer(await web.GetStringAsync(Place + "windows.json", cancel).ConfigureAwait(false), mine);

    /// <summary>Gets the installer; it is only there afterwards if it is exactly the one that was announced.</summary>
    public Task GetAsync(HttpClient web, string to, IProgress<double>? progress = null, CancellationToken cancel = default) =>
        Download.GetAsync(web, Place + "Crystall-Setup.exe", to, Size, Convert.FromHexString(Sha256), HashAlgorithmName.SHA256, progress, cancel);
}

public static class Download
{
    /// <summary>Downloads a file and keeps it only if its checksum is right.</summary>
    public static async Task GetAsync(HttpClient web, string from, string to, long size, byte[] hash, HashAlgorithmName kind, IProgress<double>? progress, CancellationToken cancel)
    {
        string part = to + ".part";
        try
        {
            using HttpResponseMessage answer = await web.GetAsync(from, HttpCompletionOption.ResponseHeadersRead, cancel).ConfigureAwait(false);
            answer.EnsureSuccessStatusCode();
            using var check = IncrementalHash.CreateHash(kind);
            long done = 0;
            using (Stream source = await answer.Content.ReadAsStreamAsync(cancel).ConfigureAwait(false))
            using (FileStream file = File.Create(part))
            {
                byte[] buffer = new byte[128 << 10];
                for (int n; (n = await source.ReadAsync(buffer, cancel).ConfigureAwait(false)) > 0;)
                {
                    if ((done += n) > size) break;
                    check.AppendData(buffer, 0, n);
                    await file.WriteAsync(buffer.AsMemory(0, n), cancel).ConfigureAwait(false);
                    progress?.Report((double)done / size);
                }
            }
            if (done != size || !CryptographicOperations.FixedTimeEquals(check.GetHashAndReset(), hash)) throw new InvalidDataException("The download is not complete or was changed. Try again in a few minutes.");
            File.Move(part, to, true);
        }
        finally { File.Delete(part); }
    }
}
