using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Crystall.Link.Launcher;

/// <summary>Something the player can read. The message says what to do.</summary>
public sealed class LauncherException(string message, Exception? inner = null) : Exception(message, inner);

/// <summary>A signed-in player who owns Minecraft: Java Edition.</summary>
public sealed record Account(string Name, string Uuid, string Xuid, string MinecraftToken, DateTimeOffset Until, string MicrosoftToken)
{
    public byte[] Save() => Encoding.UTF8.GetBytes(new JsonObject
    {
        ["name"] = Name, ["uuid"] = Uuid, ["xuid"] = Xuid, ["minecraft"] = MinecraftToken, ["until"] = Until.ToUnixTimeSeconds(), ["microsoft"] = MicrosoftToken,
    }.ToJsonString());

    public static Account? Open(byte[] saved)
    {
        try
        {
            JsonNode all = JsonNode.Parse(saved)!;
            return new((string)all["name"]!, (string)all["uuid"]!, (string)all["xuid"]!, (string)all["minecraft"]!, DateTimeOffset.FromUnixTimeSeconds((long)all["until"]!), (string)all["microsoft"]!);
        }
        catch (Exception e) when (e is JsonException or NullReferenceException or InvalidOperationException or FormatException) { return null; }
    }
}

/// <summary>The code the player types at <paramref name="Page"/>, in a browser of their own: this program never sees a password.</summary>
public sealed record SignInCode(string Code, string Page, string Secret, TimeSpan Wait, DateTimeOffset End);

/// <summary>Microsoft, then Xbox, then Minecraft: the same way Crystall for iOS signs in (MicrosoftAuthenticator.m).</summary>
public sealed class SignIn(HttpClient web)
{
    const string Client = "00000000402b5328", Scope = "service::user.auth.xboxlive.com::MBI_SSL";

    public async Task<SignInCode> StartAsync(CancellationToken cancel = default)
    {
        JsonNode answer = await FormAsync("https://login.live.com/oauth20_connect.srf", cancel, ("client_id", Client), ("scope", Scope), ("response_type", "device_code")).ConfigureAwait(false);
        string page = Text(answer, "verification_uri");
        // It is opened in the browser: only Microsoft's own page
        if (!Uri.TryCreate(page, UriKind.Absolute, out Uri? at) || at.Scheme != "https" || !(at.Host == "microsoft.com" || at.Host.EndsWith(".microsoft.com", StringComparison.Ordinal))) throw Strange();
        return new(Text(answer, "user_code"), page, Text(answer, "device_code"), TimeSpan.FromSeconds(Math.Clamp(Number(answer, "interval", 5), 1, 60)), DateTimeOffset.UtcNow.AddSeconds(Number(answer, "expires_in", 900)));
    }

    /// <summary>Waits until the code was typed in.</summary>
    public async Task<Account> FinishAsync(SignInCode code, CancellationToken cancel = default)
    {
        TimeSpan wait = code.Wait;
        while (DateTimeOffset.UtcNow < code.End)
        {
            await Task.Delay(wait, cancel).ConfigureAwait(false);
            JsonNode answer;
            try { answer = await FormAsync("https://login.live.com/oauth20_token.srf", cancel, ("client_id", Client), ("device_code", code.Secret), ("grant_type", "urn:ietf:params:oauth:grant-type:device_code")).ConfigureAwait(false); }
            catch (HttpRequestException) { continue; } // the internet was gone for a moment
            switch (Text(answer, "error"))
            {
                case "": return await XboxAsync(Text(answer, "access_token"), Text(answer, "refresh_token"), cancel).ConfigureAwait(false);
                case "authorization_pending": break;
                case "slow_down": wait += TimeSpan.FromSeconds(5); break;
                case "authorization_declined" or "access_denied": throw new LauncherException("The sign-in was refused at Microsoft.");
                case "expired_token" or "bad_verification_code": throw new LauncherException("The code is too old. Start the sign-in again.");
                default: throw new LauncherException("Microsoft did not accept the sign-in: " + Text(answer, "error_description"));
            }
        }
        throw new LauncherException("The code is too old. Start the sign-in again.");
    }

    /// <summary>The same player with a token that is good for a day. HttpRequestException: no internet.</summary>
    public async Task<Account> RefreshAsync(Account old, CancellationToken cancel = default)
    {
        if (old.Until > DateTimeOffset.UtcNow.AddHours(1)) return old;
        JsonNode answer = await FormAsync("https://login.live.com/oauth20_token.srf", cancel, ("client_id", Client), ("refresh_token", old.MicrosoftToken), ("grant_type", "refresh_token"), ("scope", Scope)).ConfigureAwait(false);
        if (Text(answer, "error").Length > 0) throw new LauncherException("Microsoft ended your sign-in. Sign in again.");
        return await XboxAsync(Text(answer, "access_token"), Text(answer, "refresh_token") is { Length: > 0 } fresh ? fresh : old.MicrosoftToken, cancel).ConfigureAwait(false);
    }

    async Task<Account> XboxAsync(string microsoft, string refresh, CancellationToken cancel)
    {
        if (microsoft.Length == 0 || refresh.Length == 0) throw Strange();
        var (_, user) = await JsonAsync("https://user.auth.xboxlive.com/user/authenticate", new JsonObject
        {
            ["Properties"] = new JsonObject { ["AuthMethod"] = "RPS", ["SiteName"] = "user.auth.xboxlive.com", ["RpsTicket"] = microsoft },
            ["RelyingParty"] = "http://auth.xboxlive.com", ["TokenType"] = "JWT",
        }, null, cancel).ConfigureAwait(false);
        if (Text(user, "Token") is not { Length: > 0 } token) throw new LauncherException("Xbox did not accept the sign-in. Try again later.");

        var (_, xsts) = await JsonAsync("https://xsts.auth.xboxlive.com/xsts/authorize", new JsonObject
        {
            ["Properties"] = new JsonObject { ["SandboxId"] = "RETAIL", ["UserTokens"] = new JsonArray(token) },
            ["RelyingParty"] = "rp://api.minecraftservices.com/", ["TokenType"] = "JWT",
        }, null, cancel).ConfigureAwait(false);
        if (Text(xsts, "Token") is not { Length: > 0 } right) throw new LauncherException((Number(xsts, "XErr", 0) - 2148916230) switch
        {
            3 => "This Microsoft account has no Xbox profile yet. Make one at xbox.com, then sign in again.",
            5 => "Xbox is not available in the country of this account.",
            6 or 7 => "This account needs an age check at xbox.com first.",
            8 => "This is a child's account. An adult has to add it to a Microsoft family first.",
            _ => "Xbox did not accept the sign-in. Try again later.",
        });
        JsonNode? who = xsts["DisplayClaims"]?["xui"]?[0];
        string hash = Text(who, "uhs");

        var (status, minecraft) = await JsonAsync("https://api.minecraftservices.com/authentication/login_with_xbox", new JsonObject { ["identityToken"] = $"XBL3.0 x={hash};{right}" }, null, cancel).ConfigureAwait(false);
        if (Text(minecraft, "access_token") is not { Length: > 0 } access) throw new LauncherException(status == HttpStatusCode.TooManyRequests ? "Too many sign-ins in a short time. Wait a few minutes." : $"Minecraft did not accept the sign-in ({(int)status}). Try again later.");

        // Only an account that owns the game has a profile
        var (found, profile) = await JsonAsync("https://api.minecraftservices.com/minecraft/profile", null, access, cancel).ConfigureAwait(false);
        if (found == HttpStatusCode.NotFound) throw new LauncherException("This account does not own Minecraft: Java Edition, or has no player name yet. You can buy the game and choose a name at minecraft.net.");
        if (Text(profile, "id") is not { Length: 32 } id || Text(profile, "name") is not { Length: > 0 } name) throw new LauncherException($"Minecraft did not say who you are ({(int)found}). Try again later.");
        return new(name, Guid.ParseExact(id, "N").ToString("D"), hash, access, DateTimeOffset.UtcNow.AddSeconds(Number(minecraft, "expires_in", 86400)), refresh);
    }

    static LauncherException Strange() => new("Microsoft gave an answer this program does not understand. Try again later.");
    static string Text(JsonNode? of, string name) => of is JsonObject o && o[name] is JsonValue v && v.TryGetValue(out string? text) ? text : "";
    static long Number(JsonNode? of, string name, long other) => of is JsonObject o && o[name] is JsonValue v && v.TryGetValue(out long number) ? number : other;

    async Task<JsonNode> FormAsync(string to, CancellationToken cancel, params (string, string)[] fields)
    {
        using var form = new FormUrlEncodedContent(fields.Select(f => KeyValuePair.Create(f.Item1, f.Item2)));
        using HttpResponseMessage answer = await web.PostAsync(to, form, cancel).ConfigureAwait(false);
        return await ReadAsync(answer, cancel).ConfigureAwait(false);
    }

    async Task<(HttpStatusCode, JsonNode)> JsonAsync(string to, JsonNode? body, string? bearer, CancellationToken cancel)
    {
        using var ask = new HttpRequestMessage(body is null ? HttpMethod.Get : HttpMethod.Post, to);
        if (body is not null) ask.Content = new StringContent(body.ToJsonString(), Encoding.UTF8, "application/json");
        if (bearer is not null) ask.Headers.Authorization = new("Bearer", bearer);
        ask.Headers.Accept.ParseAdd("application/json");
        using HttpResponseMessage answer = await web.SendAsync(ask, cancel).ConfigureAwait(false);
        return (answer.StatusCode, await ReadAsync(answer, cancel).ConfigureAwait(false));
    }

    static async Task<JsonNode> ReadAsync(HttpResponseMessage answer, CancellationToken cancel)
    {
        string text = await answer.Content.ReadAsStringAsync(cancel).ConfigureAwait(false);
        if ((int)answer.StatusCode >= 500) throw new HttpRequestException($"{answer.RequestMessage!.RequestUri!.Host} has a problem right now ({(int)answer.StatusCode}).");
        try { return JsonNode.Parse(text) as JsonObject ?? new JsonObject(); }
        catch (JsonException) { return new JsonObject(); }
    }
}
