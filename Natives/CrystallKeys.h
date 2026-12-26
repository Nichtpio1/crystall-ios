#import <Foundation/Foundation.h>

// The keys of a sign-in belong neither on the screen nor into a log that people share
NSString *CrystallHideKeys(NSString *text);
// The same for a log that is already written; does nothing when there is none in it
void CrystallHideKeysInFile(NSString *path);
