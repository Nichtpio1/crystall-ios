#import <UIKit/UIKit.h>

// Reports about a game or about Crystall itself (resources/report.html, and Home's own sheet in home.html): opened from the log after
// Minecraft ended with an error, from the pages of Legends and Dungeons, and offered at the next start after everything closed by itself.
@interface CrystallReport : NSObject

// At the very start, before the last log is moved away: did the last run end without anyone wanting it?
+ (void)start;
// What is on the screen from now on: Minecraft: Java Edition with its version, a game of CrystallGames by its title, or (nil, nil) the launcher
+ (void)playing:(NSString *)game version:(NSString *)version;
// This run ends as it should, or its error is on the screen already
+ (void)ended;

// The question after the last run closed by itself; does nothing otherwise
+ (void)askAfterCrash;
// The report for Minecraft: Java Edition, whose log is on the screen
+ (void)openForMinecraft;
// The report for Legends or Dungeons; ask: with the question first, because it just crashed
+ (void)openForGame:(NSString *)title;
+ (void)askForGame:(NSString *)title;
// The engine's log, and whether it says that the game crashed in this session
+ (NSString *)gameLogPath;
+ (BOOL)gameCrashedSince:(unsigned long long)place;

// The reports this device sent, [[id, ticket], ...]: Home asks what became of them. With the ticket only this device can
+ (NSArray *)sent;
+ (void)keep:(id)one;
+ (void)forget:(id)number;

// What Home gives to its own sheet
+ (void)info:(void (^)(NSString *json))then;

@end
