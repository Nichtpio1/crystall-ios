using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using Crystall.Link;
using Crystall.Link.Launcher;

namespace Crystall;

/// <summary>Minecraft on this PC: who plays, what is being fetched and what runs. It goes on when the player looks at another page.</summary>
static class Games
{
    public static string Root { get; } = Path.Combine(Settings.Folder, "Minecraft");
    public static readonly GameFiles Files = new(Updater.Web, Root);
    public static readonly SignIn SignIn = new(Updater.Web);
    static string AccountFile => Path.Combine(Root, "account");

    public static Account? Who { get; private set; }
    public static List<GameInstance> All { get; private set; } = [];
    static readonly Dictionary<string, RunningGame> Running = [];
    /// <summary>The version whose files are coming in.</summary>
    public static GameInstance? Getting { get; private set; }
    public static Step Now { get; private set; } = new("", 0);
    static CancellationTokenSource? _stop;
    public static event Action? Changed;
    public static event Action<GameInstance>? Crashed;

    public static void Load()
    {
        PcMinecraft.Own = Root;
        // Locked with this Windows account: the file is worth nothing on another PC
        try { if (File.Exists(AccountFile)) Who = Account.Open(ProtectedData.Unprotect(File.ReadAllBytes(AccountFile), null, DataProtectionScope.CurrentUser)); }
        catch (Exception e) when (e is IOException or CryptographicException or UnauthorizedAccessException) { }
        Look();
    }

    public static void Look() { All = Instances.All(Root); Changed?.Invoke(); }

    public static void Use(Account? who)
    {
        if (who is null) File.Delete(AccountFile);
        else
        {
            Directory.CreateDirectory(Root);
            string part = AccountFile + ".part";
            File.WriteAllBytes(part, ProtectedData.Protect(who.Save(), null, DataProtectionScope.CurrentUser));
            File.Move(part, AccountFile, true);
        }
        Who = who;
        Changed?.Invoke();
    }

    public static bool Runs(GameInstance one) => Running.ContainsKey(one.Home);
    public static bool AnyRuns => Running.Count > 0;
    public static void End(GameInstance one) { if (Running.TryGetValue(one.Home, out RunningGame? game)) game.Stop(); }
    public static void StopGetting() => _stop?.Cancel();

    /// <summary>In MB: what the player chose, or a share of this PC's memory.</summary>
    public static int Memory(GameInstance one) => one.Memory > 0 ? one.Memory : Start.Memory(Computer);
    public static long Computer { get; } = GC.GetGCMemoryInfo().TotalAvailableMemoryBytes;

    public static Task PlayAsync(GameInstance one) => BusyAsync(one, async cancel =>
    {
        if (Who is not { } who) throw new LauncherException("Sign in first.");
        if (Runs(one)) return;
        Now = new("Signing in", 0);
        Changed?.Invoke();
        // Without internet: this account has shown before that it owns the game
        try { Account fresh = await SignIn.RefreshAsync(who, cancel); if (fresh != who) Use(who = fresh); }
        catch (HttpRequestException) { }
        ReadyGame ready = await Files.GetAsync(one.Minecraft, one.Fabric, false, Tell(), cancel);
        RunningGame game = Start.Run(ready, one, who, Memory(one));
        Running[one.Home] = game;
        _ = FollowAsync(game);
    });

    public static Task RepairAsync(GameInstance one) => BusyAsync(one, async cancel =>
    {
        await Files.GetAsync(one.Minecraft, one.Fabric, true, Tell(), cancel);
        Session.Say($"All files of {one.Name} are right.");
    });

    static Progress<Step> Tell() => new(s => { Now = s; Changed?.Invoke(); });

    static async Task FollowAsync(RunningGame game)
    {
        bool crashed = await game.Ended;
        Running.Remove(game.Of.Home);
        Look();
        if (crashed) Crashed?.Invoke(game.Of);
    }

    static async Task BusyAsync(GameInstance one, Func<CancellationToken, Task> what)
    {
        if (Getting is not null) { Session.Say("One after the other: files are still coming in."); return; }
        using var stop = _stop = new CancellationTokenSource();
        Getting = one;
        Now = new("Looking what is needed", 0);
        Changed?.Invoke();
        try { await what(stop.Token); }
        catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        catch (Exception e) when (Known(e)) { Session.Say(Plain(e)); }
        finally { Getting = null; _stop = null; Changed?.Invoke(); }
    }

    public static bool Known(Exception e) => e is LauncherException or HttpRequestException or IOException or UnauthorizedAccessException or OperationCanceledException or JsonException or InvalidDataException or CryptographicException or InvalidOperationException or FormatException;
    public static string Plain(Exception e) => e switch
    {
        LauncherException or InvalidDataException => e.Message,
        HttpRequestException or OperationCanceledException => "The server does not answer. Is this PC online?",
        _ => "That did not work: " + e.Message,
    };

    /// <summary>Into the recycle bin, worlds and all. Then what only this version needed is removed.</summary>
    public static async Task DeleteAsync(GameInstance one)
    {
        if (Runs(one) || Getting is not null) { Session.Say("Close the game first, or wait until its files are there."); return; }
        try { await Task.Run(() => Microsoft.VisualBasic.FileIO.FileSystem.DeleteDirectory(one.Home, Microsoft.VisualBasic.FileIO.UIOption.AllDialogs, Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin)); }
        catch (OperationCanceledException) { Look(); return; }
        catch (Exception e) when (Known(e)) { Session.Say(Plain(e)); Look(); return; }
        Look();
        try
        {
            if (AnyRuns) return;
            long freed = await Files.CleanAsync(All.Select(i => (i.Minecraft, i.Fabric)));
            Session.Say($"{one.Name} is in the recycle bin. {Words.Size(freed)} of game files were removed.");
        }
        catch (Exception e) when (Known(e)) { Session.Say($"{one.Name} is in the recycle bin."); }
    }
}
