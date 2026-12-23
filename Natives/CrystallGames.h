#import <UIKit/UIKit.h>

// Minecraft Legends, Minecraft Dungeons and Minecraft Dungeons II (their Steam versions) in Crystall.
//
// The game engine is the Crystall Games fork of BCD (github.com/Nichtpio1/crystall-games): its app code,
// built as Crystall.app/CrystallGamesEngine.dylib with its files beside Crystall's, by scripts/games_engine.sh.
// Nothing of it is loaded until a game's Play button: then Crystall loads the engine into its own process
// and shows the engine's screens over the launcher (Steam sign-in, download, play), with a button back.
// A build without the engine still has the pages; Play then says the engine is missing.

@interface CrystallGames : NSObject

// The three games: id, title, steam (App ID), symbol (SF Symbol), note (localization key)
+ (NSArray<NSDictionary *> *)games;

// The sidebar's page for one game
+ (UIViewController *)pageForGame:(NSString *)gameID;

// The game's SF Symbol
+ (NSString *)symbolForGame:(NSString *)gameID;

// The game's picture for the sidebar (from its Steam store page), or nil while it isn't loaded yet: then it
// is loaded once and `loaded` runs on the main thread when it is there
+ (UIImage *)sidebarPictureForGame:(NSString *)gameID loaded:(void (^)(void))loaded;

// YES when this build has the engine
+ (BOOL)engineInstalled;

// The engine's version ("0.1.1012"), or nil without the engine
+ (NSString *)engineVersion;

// Streams the game from the Steam on the player's PC (Natives/steamstream, built by scripts/steam_stream.sh as
// Crystall.app/Frameworks/libcrystallstream.dylib): the PC runs it, so it needs neither JIT nor game files here
+ (BOOL)streamInstalled;
+ (void)openStream:(NSString *)gameID from:(UIViewController *)presenter;
// A Steam number, "library" for everything in the Steam on the PC, or "desktop"
+ (void)streamFromPC:(NSString *)what from:(UIViewController *)presenter;
+ (UIViewController *)steamPage;
// A game on another iPhone or iPad (CrystallWatch.m)
+ (void)showWire:(id)wire name:(NSString *)name from:(UIViewController *)presenter;

// Loads the engine (the first time) and shows its screens for this game over the launcher
+ (void)openGame:(NSString *)gameID from:(UIViewController *)presenter;

// The Switch versions of the games: Crystall NX (github.com/Nichtpio1/Crystall-NX, a fork of MeloNX), built
// as Crystall.app/CrystallNXEngine.dylib with its frameworks in NXFrameworks, by scripts/nx_engine.sh.
// YES when this build has it
+ (BOOL)switchInstalled;
// Its build ("19"), or nil without it
+ (NSString *)switchVersion;
// Loads Crystall NX (the first time), gets JIT with its script and shows its Switch screen for this game
// (setup, settings, Play) over the launcher
+ (void)openSwitchGame:(NSString *)gameID from:(UIViewController *)presenter;

/// The engine's JIT script (madeira-jit.js) is attached to Crystall: it answers Java's debugger requests wrongly
/// (Java's x16 = 2, 3 and 4 mean other things to it), so Java must not start under it.
+ (BOOL)engineJITAttached;
// A game of the engine, of Crystall NX or streamed from a PC is on the screen right now (not only its page with Play)
+ (BOOL)gameRunningIn:(UIWindowScene *)scene;
// The title of the engine's game whose screens are open, or nil; and whether it runs already (CrystallPC.m)
+ (NSString *)openedGame;
+ (BOOL)engineGameRunning;
// The engine or Crystall NX was loaded in this app run (they cannot be unloaded again)
+ (BOOL)engineLoaded;
/// Asks the engine's script to detach and waits for it (at most 3 s); JIT is then off and Java asks for it again
/// with its own script. Returns whether the debugger is gone.
+ (BOOL)releaseEngineJIT;

@end
