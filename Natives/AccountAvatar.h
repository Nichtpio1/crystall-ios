#import <UIKit/UIKit.h>

// Loads the face of the account's Minecraft skin (with its hat layer), size x size points.
// The skin comes from Mojang's session server, the same place the game gets it from, and the
// face is kept on disk so it shows offline and right away next time. Calls completion on the
// main thread: first with the saved face if there is one, again when a newer one arrived,
// or once with nil when the account has no skin to show.
void loadAccountAvatar(NSDictionary *account, CGFloat size, void (^completion)(UIImage *image));
