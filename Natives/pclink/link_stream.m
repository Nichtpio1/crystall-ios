#import "link_stream.h"
#import <QuartzCore/QuartzCore.h>
#import <libkern/OSByteOrder.h>
#import <netinet/in.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <unistd.h>

@interface CrystallLinkPeer (Stream)
- (int)socket;
- (void)patience:(int)seconds;
@end

enum { LATE = 9 }; // pictures: 150 ms

typedef struct {
    void *peer; // CrystallLinkPeer, held by CrystallLinkStream
    void *queue;
    atomic_int waiting; // pictures the network has not taken yet
    atomic_bool skipping, any; // any: a picture came at all
    uint8_t pointer[9]; // what the PC was told last about the pointer
} Way;

static void SizeChanged(void *context, int width, int height) {}

// A picture that would come late is worth nothing: when the network falls behind, everything up to the next picture
// that stands alone is left out, instead of a delay that grows and stays
static void Video(void *context, const uint8_t *data, size_t length, bool keyframe, double time) {
    Way *way = context;
    way->any = true;
    int waiting = way->waiting;
    if (way->skipping ? !keyframe || waiting > 2 : waiting > LATE) {
        way->skipping = true;
        return;
    }
    way->skipping = false;
    NSMutableData *message = [NSMutableData dataWithLength:9 + length];
    uint8_t *m = message.mutableBytes;
    m[0] = keyframe;
    OSWriteBigInt64(m, 1, (uint64_t) (time * 1e6));
    memcpy(m + 9, data, length);
    CrystallLinkPeer *peer = (__bridge CrystallLinkPeer *) way->peer;
    way->waiting++;
    dispatch_async((__bridge dispatch_queue_t) way->queue, ^{
        [peer send:LINK_VIDEO bytes:message.bytes length:message.length];
        way->waiting--;
    });
}

static void Audio(void *context, const uint8_t *data, size_t length) {
    Way *way = context;
    if (way->waiting > LATE) return;
    NSData *message = [NSData dataWithBytes:data length:length];
    CrystallLinkPeer *peer = (__bridge CrystallLinkPeer *) way->peer;
    dispatch_async((__bridge dispatch_queue_t) way->queue, ^{ [peer send:LINK_AUDIO bytes:message.bytes length:message.length]; });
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

NSString *CrystallLinkStream(CrystallLinkPeer *peer, NSDictionary *wish, SenderEngine engine, LinkSender sender, BOOL (^running)(void), NSString *(^silent)(double seconds), void (^dark)(BOOL on)) {
    SenderWish asked = {
        .width = Number(wish, @"width", 320, 1920), .height = Number(wish, @"height", 200, 1200), .framerate = Number(wish, @"framerate", 24, 60),
        .kilobits = Number(wish, @"kilobits", 1000, 40000), .audio = Number(wish, @"sound", 0, 1), .both = Number(wish, @"both", 0, 1),
        .anew = Number(wish, @"anew", 2, 600),
    };
    // Little video in the system's own buffer, and ahead of other traffic in the Wi-Fi
    int buffer = 96 << 10, service = NET_SERVICE_TYPE_VI;
    setsockopt(peer.socket, SOL_SOCKET, SO_SNDBUF, &buffer, sizeof(buffer));
    setsockopt(peer.socket, SOL_SOCKET, SO_NET_SERVICE_TYPE, &service, sizeof(service));
    dispatch_queue_t queue = dispatch_queue_create("crystall.link.stream", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    Way *way = calloc(1, sizeof(Way));
    way->peer = (__bridge void *) peer;
    way->queue = (__bridge void *) queue;
    SenderOut out = {way, SizeChanged, Video, Audio};
    if (![peer sendJSON:@{}]) {
        free(way);
        return nil;
    }
    void *stream = sender.start(&engine, &asked, &out);
    // Connecting anew right away: the stream before may need a moment to end
    for (int i = 0; !stream && i < 20; i++) {
        usleep(100000);
        stream = sender.start(&engine, &asked, &out);
    }
    if (!stream) {
        free(way);
        return @"The game cannot be streamed right now. Is it already streamed through Steam?";
    }

    // Where the game's pointer is, and whether the game is still there
    way->pointer[0] = 2;
    __block double asks = CACurrentMediaTime() + 12;
    double start = asks - 12;
    __block int tick = 0, rate = asked.kilobits, calm = 0, changed = 0;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        if (++tick % 17 == 0 && !running()) {
            [peer send:LINK_END bytes:NULL length:0];
            shutdown(peer.socket, SHUT_RD);
            return;
        }
        // By the clock: a busy device leaves ticks out
        NSString *none = nil;
        double now = CACurrentMediaTime();
        if (!way->any && now >= asks) {
            asks = now + 1;
            none = silent(now - start);
        }
        if (none) {
            NSData *why = [none dataUsingEncoding:NSUTF8StringEncoding];
            [peer send:LINK_ERROR bytes:why.bytes length:why.length];
            shutdown(peer.socket, SHUT_RD);
            return;
        }
        // Pictures that wait mean a delay: fewer bits at once, and more again bit by bit once the network keeps up
        int waiting = way->waiting, next = rate;
        calm = waiting > 1 ? 0 : calm + 1;
        if (waiting > 2 && tick - changed > 8) next = MAX(rate * 7 / 10, MIN(asked.kilobits, 1500));
        else if (calm > 60 && tick - changed > 30) next = MIN(rate + MAX(asked.kilobits / 16, 100), asked.kilobits);
        if (next != rate) {
            rate = next;
            changed = tick;
            uint8_t bits[5] = {9};
            OSWriteBigInt32(bits, 1, (uint32_t) rate);
            sender.input(stream, bits, 5);
        }
        // While it skips, the encoder is asked again until a picture that stands alone gets through
        if (way->skipping && way->waiting < 2 && tick % 8 == 0) sender.input(stream, (const uint8_t[]) {6}, 1);
        if (!engine.look) return;
        int at[6] = {0};
        engine.look(at);
        uint8_t place[9] = {at[2] || !at[3]};
        PutFloat(place + 1, at[4] > 0 ? (float) at[0] / at[4] : 0.5f);
        PutFloat(place + 5, at[5] > 0 ? (float) at[1] / at[5] : 0.5f);
        if (memcmp(place, way->pointer, 9) == 0) return;
        memcpy(way->pointer, place, 9);
        [peer send:LINK_POINTER bytes:place length:9];
    });
    dispatch_resume(timer);

    [peer patience:10]; // the PC says something twice a second
    while (YES) { @autoreleasepool {
        NSData *message = [peer receive];
        const uint8_t *m = message.bytes;
        if (message.length < 2 || m[0] != LINK_INPUT) break;
        if (m[1] == 7 && message.length == 10) {
            uint8_t pong[16];
            memcpy(pong, m + 2, 8);
            OSWriteBigInt64(pong, 8, (uint64_t) (CACurrentMediaTime() * 1e6));
            [peer send:LINK_PONG bytes:pong length:16];
        } else if (m[1] == 10) {
            if (message.length == 3 && dark) dark(m[2] != 0);
        } else if (m[1] != 9) sender.input(stream, m + 1, message.length - 1); // 9 is this side's own
    } }
    dispatch_source_cancel(timer);
    dispatch_sync(queue, ^{});
    sender.stop(stream);
    // What was on its way still uses `way`
    dispatch_sync(queue, ^{});
    free(way);
    return nil;
}
