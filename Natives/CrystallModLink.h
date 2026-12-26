#import <Foundation/Foundation.h>

// Crystall's mod asks the app: what is set, change this, open that. Both ways it is JSON.
//   {"ask":"state"}                        what device it is, and every setting the mod may show
//   {"set":"video.resolution","to":80}     changes one of them, at once
//   {"open":"controls"}                    controls, settings, clips
//   {"keyboard":true}                      the keyboard of iOS
//   {"touch":true}                         in menus the mod handles the finger itself
// The answer is JSON too, or nil. Called on the game's thread.
NSString *CrystallModAnswer(NSString *request);

// In menus: finger down, moved and up go to the game as they are. Tapping, holding and scrolling are the mod's work
extern BOOL CrystallModTouches;
