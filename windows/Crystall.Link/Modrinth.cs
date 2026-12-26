using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Crystall.Link;

/// <summary>Something on Modrinth.</summary>
public sealed record Project(string Id, string Slug, string Title, string About, string? Icon, long Downloads);

/// <summary>The files to send for one choice: the thing itself and what it needs.</summary>
public sealed record Pick(string Project, string Slug, string File, string Url, string Sha512, long Size);

/// <summary>Finds mods and packs on modrinth.com that fit a version on the iPad.</summary>
public sealed partial class Modrinth(HttpClient web)
{
    const string Api = "https://api.modrinth.com/v2/";

    [GeneratedRegex(@"^(fabric|quilt)-loader-[^-]+-(.+)$")] private static partial Regex FabricName();
    [GeneratedRegex(@"^(1\.\d+(?:\.\d+)?|\d\d\.\d+(?:\.\d+)?)-forge")] private static partial Regex ForgeName();
    [GeneratedRegex(@"^neoforge-(\d+)\.(\d+)\.(\d+)")] private static partial Regex NeoName();

    /// <summary>"fabric-loader-0.18.1-1.21.11" is 1.21.11 with fabric. No loader: no mods.</summary>
    public static (string Minecraft, string? Loader) Read(string version)
    {
        if (FabricName().Match(version) is { Success: true } f) return (f.Groups[2].Value, f.Groups[1].Value);
        if (ForgeName().Match(version) is { Success: true } g) return (g.Groups[1].Value, "forge");
        if (NeoName().Match(version) is { Success: true } n)
        {
            int a = int.Parse(n.Groups[1].Value), b = int.Parse(n.Groups[2].Value), c = int.Parse(n.Groups[3].Value);
            return (a >= 26 ? c == 0 ? $"{a}.{b}" : $"{a}.{b}.{c}" : b == 0 ? $"1.{a}" : $"1.{a}.{b}", "neoforge");
        }
        // Cleanroom ("1.12.2-Cleanroom-0.6.13-alpha", "Cleanroom-0.7.20-alpha") runs Forge's mods for 1.12.2
        if (version.Contains("cleanroom", StringComparison.OrdinalIgnoreCase)) return ("1.12.2", "forge");
        return (version, null);
    }

    static string List(params string[] all) => "[" + string.Join(",", all.Select(a => JsonSerializer.Serialize(a, LinkJson.Default.String))) + "]";
    static string Type(string kind) => kind switch { "mods" => "mod", "resourcepacks" => "resourcepack", _ => "shader" };

    async Task<JsonElement> AskAsync(string what, CancellationToken cancel)
    {
        using HttpResponseMessage answer = await web.GetAsync(Api + what, cancel).ConfigureAwait(false);
        answer.EnsureSuccessStatusCode();
        return JsonSerializer.Deserialize(await answer.Content.ReadAsStringAsync(cancel).ConfigureAwait(false), LinkJson.Default.JsonElement);
    }

    static string Text(JsonElement of, string name) => of.TryGetProperty(name, out JsonElement value) && value.ValueKind == JsonValueKind.String ? value.GetString()! : "";

    public async Task<List<Project>> SearchAsync(string words, string kind, string version, CancellationToken cancel = default)
    {
        var (minecraft, loader) = Read(version);
        string facets = $"[{List("project_type:" + Type(kind))},{List("versions:" + minecraft)}{(kind == "mods" && loader is not null ? "," + List("categories:" + loader) : "")}]";
        JsonElement all = await AskAsync($"search?limit=30&query={Uri.EscapeDataString(words)}&index={(words.Length == 0 ? "downloads" : "relevance")}&facets={Uri.EscapeDataString(facets)}", cancel).ConfigureAwait(false);
        return [.. all.GetProperty("hits").EnumerateArray().Select(h => new Project(Text(h, "project_id"), Text(h, "slug"), Text(h, "title"), Text(h, "description"),
            Text(h, "icon_url") is { Length: > 0 } icon && icon.StartsWith("https://cdn.modrinth.com/") ? icon : null, h.GetProperty("downloads").GetInt64()))];
    }

    /// <summary>The newest fitting file and everything it needs that is not in <paramref name="there"/> yet.</summary>
    public async Task<List<Pick>> PickAsync(Project project, string kind, string version, IReadOnlyCollection<string> there, CancellationToken cancel = default)
    {
        var picks = new List<Pick>();
        await AddAsync(picks, project.Id, project.Slug, null, kind, version, there, 0, cancel).ConfigureAwait(false);
        return picks;
    }

    static string Plain(string name) => string.Concat(name.ToLowerInvariant().Where(char.IsAsciiLetterOrDigit));

    async Task AddAsync(List<Pick> picks, string id, string slug, string? exact, string kind, string version, IReadOnlyCollection<string> there, int depth, CancellationToken cancel)
    {
        if (picks.Any(p => p.Project == id) || depth > 4) return;
        var (minecraft, loader) = Read(version);
        string filter = $"?game_versions={Uri.EscapeDataString(List(minecraft))}{(kind == "mods" && loader is not null ? "&loaders=" + Uri.EscapeDataString(List(loader)) : "")}";
        List<JsonElement> all = [.. (await AskAsync($"project/{Uri.EscapeDataString(id)}/version{filter}", cancel).ConfigureAwait(false)).EnumerateArray()];
        JsonElement one = all.FirstOrDefault(v => exact is not null && Text(v, "id") == exact);
        if (one.ValueKind == JsonValueKind.Undefined) one = all.FirstOrDefault(v => Text(v, "version_type") == "release");
        if (one.ValueKind == JsonValueKind.Undefined) one = all.FirstOrDefault();
        if (one.ValueKind == JsonValueKind.Undefined) throw new InvalidOperationException($"{(slug.Length > 0 ? slug : "Something it needs")} has no version for {minecraft}{(loader is null ? "" : " with " + loader)}.");
        List<JsonElement> files = [.. one.GetProperty("files").EnumerateArray()];
        if (files.Count == 0) throw new InvalidOperationException("Modrinth has no file for this.");
        JsonElement file = files.FirstOrDefault(f => f.GetProperty("primary").GetBoolean());
        if (file.ValueKind == JsonValueKind.Undefined) file = files[0];
        string name = Text(file, "filename"), url = Text(file, "url");
        if (!url.StartsWith("https://cdn.modrinth.com/", StringComparison.Ordinal) || name.Length is 0 or > 200 || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || Path.GetExtension(name).ToLowerInvariant() is not (".jar" or ".zip"))
            throw new InvalidOperationException("Modrinth gave a file that does not belong here.");
        picks.Add(new(id, slug, name, url, Text(file.GetProperty("hashes"), "sha512"), file.GetProperty("size").GetInt64()));
        if (kind != "mods" || !one.TryGetProperty("dependencies", out JsonElement needs)) return;
        foreach (JsonElement need in needs.EnumerateArray().Where(n => Text(n, "dependency_type") == "required"))
        {
            string wanted = Text(need, "project_id"), exactly = Text(need, "version_id");
            if (wanted.Length == 0 || picks.Any(p => p.Project == wanted)) continue;
            string short1 = Text(await AskAsync("project/" + Uri.EscapeDataString(wanted), cancel).ConfigureAwait(false), "slug");
            // Two versions of the same thing stop some loaders
            if (short1.Length > 0 && there.Any(t => Plain(t).StartsWith(Plain(short1), StringComparison.Ordinal))) continue;
            await AddAsync(picks, wanted, short1, exactly.Length > 0 ? exactly : null, kind, version, there, depth + 1, cancel).ConfigureAwait(false);
        }
    }

    public Task GetAsync(Pick pick, string to, IProgress<double>? progress = null, CancellationToken cancel = default) =>
        Download.GetAsync(web, pick.Url, to, pick.Size, Convert.FromHexString(pick.Sha512), HashAlgorithmName.SHA512, progress, cancel);
}
