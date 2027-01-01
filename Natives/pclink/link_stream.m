#import "link_stream.h"
#import <QuartzCore/QuartzCore.h>
#import <libkern/OSByteOrder.h>
#import <netinet/in.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <unistd.h>

@interface CrystallLinkPeer (Stream)
- (int)socket;
- (void)patience:(int)seconds;
@end

enum { LATE = 9 }; // pictures: 150 ms

// Somebody who sees the game
@interface CrystallLinkViewer : NSObject {
    @public CrystallLinkPeer *peer;
    dispatch_queue_t queue; // what goes to this one: a slow network holds up nobody else
    atomic_int waiting; // pictures the network has not taken yet
    atomic_bool skipping;
    BOOL sound, guest;
    uint8_t pointer[9]; // what it was told last about the pointer
    double asked; // when it last wanted a picture that stands alone
}
@end
@implementation CrystallLinkViewer
@end

// The game, encoded once for everybody who sees it. From the first one that comes to the last one that leaves
@interface CrystallLinkShow : NSObject {
    @public LinkSender sender;
    SenderEngine engine;
    SenderWish asked;
    void *stream;
    dispatch_source_t timer;
    atomic_bool any; // a picture came at all
    double start, asks;
    int tick, rate, calm, changed;
    BOOL (^running)(void);
    NSString *(^silent)(double);
    os_unfair_lock lock;
    NSArray<CrystallLinkViewer *> *viewers;
}
@property(nonatomic) NSArray<CrystallLinkViewer *> *all;
@end
@implementation CrystallLinkShow

- (NSArray<CrystallLinkViewer *> *)all {
    os_unfair_lock_lock(&lock);
    NSArray *now = viewers;
    os_unfair_lock_unlock(&lock);
    return now;
}

- (void)setAll:(NSArray<CrystallLinkViewer *> *)next {
    os_unfair_lock_lock(&lock);
    NSArray *before = viewers; // let go of outside
    viewers = next;
    os_unfair_lock_unlock(&lock);
    before = nil;
}

@end

static CrystallLinkShow *show; // under `coming`
static NSObject *Coming(void) {
    static NSObject *coming;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ coming = [NSObject new]; });
    return coming;
}

static void SizeChanged(void *context, int width, int height) {}

// A picture that would come late is worth nothing: when the network falls behind, everything up to the next picture
// that stands alone is left out, instead of a delay that grows and stays
static void Video(void *context, const uint8_t *data, size_t length, bool keyframe, double time) {
    CrystallLinkShow *now = (__bridge CrystallLinkShow *) context;
    now->any = true;
    NSMutableData *message = nil;
    for (CrystallLinkViewer *viewer in now.all) {
        int waiting = viewer->waiting;
        if (viewer->skipping ? !keyframe || waiting > 2 : waiting > LATE) {
            viewer->skipping = true;
            continue;
        }
        viewer->skipping = false;
        if (!message) {
            message = [NSMutableData dataWithLength:9 + length];
            uint8_t *m = message.mutableBytes;
            m[0] = keyframe;
            OSWriteBigInt64(m, 1, (uint64_t) (time * 1e6));
            memcpy(m + 9, data, length);
        }
        NSData *same = message;
        viewer->waiting++;
        dispatch_async(viewer->queue, ^{
            [viewer->peer send:LINK_VIDEO bytes:same.bytes length:same.length];
            viewer->waiting--;
        });
    }
}

static void Audio(void *context, const uint8_t *data, size_t length) {
    CrystallLinkShow *now = (__bridge CrystallLinkShow *) context;
    NSData *message = nil;
    for (CrystallLinkViewer *viewer in now.all) {
        if (!viewer->sound || viewer->waiting > LATE) continue;
        if (!message) message = [NSData dataWithBytes:data length:length];
        NSData *same = message;
        dispatch_async(viewer->queue, ^{ [viewer->peer send:LINK_AUDIO bytes:same.bytes length:same.length]; });
    }
}

static int Number(NSDictionary *wish, NSString *name, int least, int most) {
    id value = wish[name];
    return [value isKindOfClass:NSNumber.class] ? MIN(MAX([value intValue], least), most) : least;
}

static void PutFloat(uint8_t *to, float value) {
    uint32_t bits;
    memcpy(&bits, &value, 4);
    OSWriteBigInt32(to, 0, bits);
}

// Everybody is told, and their connections end
static void EndAll(CrystallLinkShow *now, uint8_t kind, NSString *text) {
    NSData *why = [text dataUsingEncoding:NSUTF8StringEncoding];
    for (CrystallLinkViewer *viewer in now.all) dispatch_async(viewer->queue, ^{
        [viewer->peer send:kind bytes:why.bytes length:why.length];
        shutdown(viewer->peer.socket, SHUT_RD);
    });
}

// Where the game's pointer is, whether the game is still there, and how much the network takes
static void Tick(CrystallLinkShow *now) {
    int tick = ++now->tick;
    if (tick % 17 == 0 && !now->running()) {
        EndAll(now, LINK_END, nil);
        return;
    }
    // By the clock: a busy device leaves ticks out
    double time = CACurrentMediaTime();
    if (!now->any && time >= now->asks) {
        now->asks = time + 1;
        NSString *none = now->silent(time - now->start);
        if (none) {
            EndAll(now, LINK_ERROR, none);
            return;
        }
    }
    // Pictures that wait mean a delay: fewer bits at once, and more again bit by bit once the network keeps up.
    // The player's own device decides; with guests only the slowest one, but not down to where the others see blocks
    NSArray<CrystallLinkViewer *> *all = now.all;
    int waiting = 0;
    BOOL own = NO, far = NO, skips = NO, ownSkips = NO;
    for (CrystallLinkViewer *viewer in all) {
        own |= !viewer->guest;
        far |= viewer->peer.far; // a mobile network may not take more
    }
    for (CrystallLinkViewer *viewer in all) {
        if (!own || !viewer->guest) waiting = MAX(waiting, viewer->waiting);
        BOOL needs = viewer->skipping && viewer->waiting < 2;
        skips |= needs;
        ownSkips |= needs && !viewer->guest;
    }
    int most = now->asked.kilobits, least = MIN(most, far && !own ? 1000 : all.count > 1 && !own ? 3000 : 1500), next = now->rate;
    now->calm = waiting > 1 ? 0 : now->calm + 1;
    if (waiting > 2 && tick - now->changed > 8) next = MAX(now->rate * 7 / 10, least);
    else if (now->calm > 60 && tick - now->changed > 30) next = MIN(now->rate + MAX(most / 16, 100), most);
    if (next != now->rate) {
        now->rate = next;
        now->changed = tick;
        uint8_t bits[5] = {9};
        OSWriteBigInt32(bits, 1, (uint32_t) next);
        now->sender.input(now->stream, bits, 5);
    }
    // While somebody skips, the encoder is asked again until a picture that stands alone gets through. Those are large:
    // a guest's bad network does not get to ask for them all the time
    if (ownSkips ? tick % 8 == 0 : skips && tick % 33 == 0) now->sender.input(now->stream, (const uint8_t[]) {6}, 1);
    if (!now->engine.look) return;
    int at[6] = {0};
    now->engine.look(at);
    uint8_t place[9] = {at[2] || !at[3]};
    PutFloat(place + 1, at[4] > 0 ? (float) at[0] / at[4] : 0.5f);
    PutFloat(place + 5, at[5] > 0 ? (float) at[1] / at[5] : 0.5f);
    for (CrystallLinkViewer *viewer in all) {
        if (viewer->waiting > 2 || memcmp(place, viewer->pointer, 9) == 0) continue;
        memcpy(viewer->pointer, place, 9);
        NSData *message = [NSData dataWithBytes:place length:9];
        dispatch_async(viewer->queue, ^{ [viewer->peer send:LINK_POINTER bytes:message.bytes length:9]; });
    }
}

// NO: nothing can be encoded
static BOOL Come(CrystallLinkViewer *viewer, SenderWish asked, SenderEngine engine, LinkSender sender, BOOL (^running)(void), NSString *(^silent)(double)) {
    @synchronized (Coming()) {
        if (show) {
            // As large and as sharp as the first one wanted it
            show.all = [show.all arrayByAddingObject:viewer];
            sender.input(show->stream, (const uint8_t[]) {6}, 1);
            return YES;
        }
        CrystallLinkShow *now = [CrystallLinkShow new];
        now->lock = OS_UNFAIR_LOCK_INIT;
        now->sender = sender;
        now->engine = engine;
        now->running = [running copy];
        now->silent = [silent copy];
        now->viewers = @[viewer];
        // The sound is always there for whoever comes later. Here it stays on unless the first one takes it away
        asked.both = asked.both || !asked.audio;
        asked.audio = 1;
        now->asked = asked;
        now->rate = asked.kilobits;
        now->start = CACurrentMediaTime();
        now->asks = now->start + 12;
        SenderOut out = {(__bridge void *) now, SizeChanged, Video, Audio};
        now->stream = sender.start(&engine, &asked, &out);
        // Connecting anew right away: the stream before may need a moment to end
        for (int i = 0; !now->stream && i < 20; i++) {
            usleep(100000);
            now->stream = sender.start(&engine, &asked, &out);
        }
        if (!now->stream) return NO;
        now->timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_queue_create("crystall.link.show", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0)));
        dispatch_source_set_timer(now->timer, DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(now->timer, ^{ Tick(now); });
        show = now;
        dispatch_resume(now->timer);
        return YES;
    }
}

static void Leave(CrystallLinkViewer *viewer) {
    @synchronized (Coming()) {
        CrystallLinkShow *now = show;
        NSMutableArray *rest = [now.all mutableCopy];
        [rest removeObjectIdenticalTo:viewer];
        now.all = rest;
        if (rest.count) {
            if (!viewer->guest) now->sender.input(now->stream, (const uint8_t[]) {11}, 1); // what it still held
        } else {
            show = nil;
            dispatch_semaphore_t over = dispatch_semaphore_create(0);
            dispatch_source_set_cancel_handler(now->timer, ^{ dispatch_semaphore_signal(over); });
            dispatch_source_cancel(now->timer);
            dispatch_semaphore_wait(over, DISPATCH_TIME_FOREVER); // no tick is under way any more
            now->sender.stop(now->stream);
        }
    }
    // What was on its way still uses the connection
    dispatch_sync(viewer->queue, ^{});
}

NSString *CrystallLinkStream(CrystallLinkPeer *peer, NSDictionary *wish, SenderEngine engine, LinkSender sender, BOOL (^running)(void), NSString *(^silent)(double seconds), void (^dark)(BOOL on)) {
    BOOL guest = peer.guest;
    SenderWish asked = {
        .width = Number(wish, @"width", 320, 1920), .height = Number(wish, @"height", 200, 1200), .framerate = Number(wish, @"framerate", 24, 60),
        .kilobits = Number(wish, @"kilobits", 1000, peer.far ? 6000 : guest ? 12000 : 40000), .audio = guest || Number(wish, @"sound", 0, 1), .both = guest || Number(wish, @"both", 0, 1),
        .anew = Number(wish, @"anew", 2, 600),
    };
    // Little video in the system's own buffer, and ahead of other traffic in the Wi-Fi
    int buffer = (peer.far ? 24 : 96) << 10, service = NET_SERVICE_TYPE_VI;
    setsockopt(peer.socket, SOL_SOCKET, SO_SNDBUF, &buffer, sizeof(buffer));
    setsockopt(peer.socket, SOL_SOCKET, SO_NET_SERVICE_TYPE, &service, sizeof(service));
    CrystallLinkViewer *viewer = [CrystallLinkViewer new];
    viewer->peer = peer;
    viewer->queue = dispatch_queue_create("crystall.link.stream", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    viewer->sound = asked.audio;
    viewer->guest = guest;
    viewer->pointer[0] = 2;
    viewer->skipping = true; // it begins with a picture that stands alone
    if (![peer sendJSON:@{}]) return nil;
    if (!Come(viewer, asked, engine, sender, running, silent)) return @"The game cannot be streamed right now. Is it already streamed through Steam?";
    peer.watches = NSDate.date;

    [peer patience:10]; // the other side says something twice a second
    while (YES) { @autoreleasepool {
        NSData *message = [peer receive];
        const uint8_t *m = message.bytes;
        if (message.length < 2 || m[0] != LINK_INPUT) break;
        if (m[1] == 7 && message.length == 10) {
            uint8_t pong[16];
            memcpy(pong, m + 2, 8);
            OSWriteBigInt64(pong, 8, (uint64_t) (CACurrentMediaTime() * 1e6));
            [peer send:LINK_PONG bytes:pong length:16];
        } else if (guest) {
            // No key, no touch and no button of a guest gets any further. Only a picture that stands alone, now and then:
            // the timer above sends it
            double time = CACurrentMediaTime();
            if (m[1] == 6 && time - viewer->asked > 1) {
                viewer->asked = time;
                viewer->skipping = true;
            }
        } else if (m[1] == 10) {
            if (message.length == 3 && dark) dark(m[2] != 0);
        } else if (m[1] != 9 && m[1] != 11) sender.input(show->stream, m + 1, message.length - 1); // these two are this side's own
    } }
    peer.watches = nil;
    Leave(viewer);
    return nil;
}
