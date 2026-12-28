// The game's picture and sound on a connection to Crystall for Windows, and its input back
#pragma once
#import "link.h"
#import "../steamstream/sender.h"

typedef struct {
    void *(*start)(const SenderEngine *engine, const SenderWish *wish, const SenderOut *out);
    void (*input)(void *stream, const uint8_t *data, size_t length);
    void (*stop)(void *stream);
} LinkSender; // libcrystallstream.dylib's CrystallDirect...

// Several at once see the same picture, as the first one wanted it. A guest (peer.guest) sees and hears, and that is all.
// Until the PC leaves or `running` says NO. Returns what went wrong before it began, or nil
// silent: no picture came for so many seconds. Says why none will come, or nil to wait on: a game that loads draws none
// dark: the PC wants this device's screen black, or not any more; called on the connection's thread
NSString *CrystallLinkStream(CrystallLinkPeer *peer, NSDictionary *wish, SenderEngine engine, LinkSender sender, BOOL (^running)(void), NSString *(^silent)(double seconds), void (^dark)(BOOL on));
