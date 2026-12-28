#import "link_client.h"
#import <QuartzCore/QuartzCore.h>
#import <libkern/OSByteOrder.h>
#import <stdatomic.h>

@interface CrystallLinkPeer (Private)
- (void)patience:(int)seconds;
@end

@interface CrystallLink (Files)
+ (BOOL)send:(NSString *)path name:(NSString *)name whole:(BOOL)folder head:(BOOL)head to:(CrystallLinkPeer *)peer moved:(void (^)(unsigned long long bytes))moved;
+ (NSString *)take:(NSString *)name into:(NSString *)folder world:(BOOL)world size:(id)size ready:(BOOL)ready from:(CrystallLinkPeer *)peer
              done:(NSString **)outName moved:(void (^)(unsigned long long bytes))moved;
@end

@implementation CrystallLinkPeer (Asking)

- (NSString *)getWorld:(NSString *)world of:(NSString *)version into:(NSString *)saves moved:(void (^)(unsigned long long))moved problem:(NSString **)problem {
    NSDictionary *head = [self ask:@{@"do": @"get", @"kind": @"world", @"instance": version, @"file": world} problem:problem];
    if (![head isKindOfClass:NSDictionary.class]) return nil;
    NSString *done = nil, *wrong = [CrystallLink take:world into:saves world:YES size:head[@"size"] ready:NO from:self done:&done moved:moved];
    if (done) [self sendJSON:@{}];
    if (wrong && problem) *problem = wrong;
    return done;
}

- (NSString *)putWorld:(NSString *)path size:(unsigned long long)size into:(NSString *)version moved:(void (^)(unsigned long long))moved problem:(NSString **)problem {
    NSString *name = path.lastPathComponent;
    if (![self ask:@{@"do": @"put", @"kind": @"world", @"instance": version, @"file": name, @"size": @(size)} problem:problem]) return nil;
    BOOL sent = [CrystallLink send:path name:name whole:YES head:NO to:self moved:moved];
    [self patience:60];
    // Also after a stop: the other side says why
    NSData *answer = [self receive];
    if (answer.length < 2) return nil;
    uint8_t kind = *(const uint8_t *) answer.bytes;
    NSData *body = [answer subdataWithRange:NSMakeRange(1, answer.length - 1)];
    if (kind == LINK_ERROR && problem) *problem = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    NSDictionary *done = sent && kind == LINK_JSON ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
    return [done isKindOfClass:NSDictionary.class] && [done[@"path"] isKindOfClass:NSString.class] ? done[@"path"] : nil;
}

- (id)ask:(NSDictionary *)what problem:(NSString **)problem {
    if (![self sendJSON:what]) return nil;
    NSData *answer = [self receive];
    if (!answer.length) return nil;
    uint8_t kind = *(const uint8_t *) answer.bytes;
    NSData *body = [answer subdataWithRange:NSMakeRange(1, answer.length - 1)];
    if (kind == LINK_ERROR && problem) *problem = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    return kind == LINK_JSON ? [NSJSONSerialization JSONObjectWithData:body options:NSJSONReadingFragmentsAllowed error:nil] : nil;
}

@end

@implementation CrystallLinkWire {
    CrystallLinkPeer *(^_connect)(NSString **);
    CrystallLinkPeer *_peer;
    dispatch_queue_t _sending;
    atomic_int _waiting;
    NSInteger _number; // of the opening: what belongs to an earlier one is left out
}
@synthesize java = _java, guest = _guest;

- (instancetype)initWithJava:(BOOL)java guest:(BOOL)guest connect:(CrystallLinkPeer *(^)(NSString **))connect {
    self = [super init];
    _java = java;
    _guest = guest;
    _connect = [connect copy];
    _sending = dispatch_queue_create("crystall.wire", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0));
    return self;
}

static float BigFloat(const uint8_t *from) {
    uint32_t bits = OSReadBigInt32(from, 0);
    float value;
    memcpy(&value, &bits, 4);
    return value;
}

- (void)openWith:(NSDictionary *)wish picture:(void (^)(const uint8_t *, size_t))picture sound:(void (^)(const uint8_t *, size_t))sound
         pointer:(void (^)(BOOL, float, float))pointer over:(void (^)(NSString *))over {
    NSInteger number;
    @synchronized (self) { number = ++_number; }
    [NSThread detachNewThreadWithBlock:^{ @autoreleasepool {
        NSThread.currentThread.qualityOfService = NSQualityOfServiceUserInteractive;
        NSString *why = nil;
        CrystallLinkPeer *peer = self->_connect(&why);
        BOOL wanted;
        @synchronized (self) {
            wanted = self->_number == number;
            if (wanted) self->_peer = peer;
        }
        NSMutableDictionary *ask = [wish mutableCopy];
        ask[@"do"] = @"stream";
        if (wanted && peer && [peer ask:ask problem:&why]) why = [self run:peer picture:picture sound:sound pointer:pointer];
        [peer close];
        @synchronized (self) { if (self->_peer == peer) self->_peer = nil; }
        over(why);
    } }];
}

- (NSString *)run:(CrystallLinkPeer *)peer picture:(void (^)(const uint8_t *, size_t))picture sound:(void (^)(const uint8_t *, size_t))sound pointer:(void (^)(BOOL, float, float))pointer {
    [peer patience:8];
    // The other device wants to hear something twice a second
    dispatch_source_t ping = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _sending);
    dispatch_source_set_timer(ping, DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC, 50 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(ping, ^{
        uint8_t m[9] = {7};
        OSWriteBigInt64(m, 1, (uint64_t) (CACurrentMediaTime() * 1e6));
        [peer send:LINK_INPUT bytes:m length:9];
    });
    dispatch_resume(ping);
    NSString *why = nil;
    while (YES) { @autoreleasepool {
        NSData *message = [peer receive];
        const uint8_t *m = message.bytes;
        size_t length = message.length;
        if (!length || m[0] == LINK_END) break;
        if (m[0] == LINK_ERROR) {
            why = [[NSString alloc] initWithBytes:m + 1 length:length - 1 encoding:NSUTF8StringEncoding];
            break;
        }
        if (m[0] == LINK_VIDEO && length > 10) picture(m + 10, length - 10);
        else if (m[0] == LINK_AUDIO && length > 1) sound(m + 1, length - 1);
        else if (m[0] == LINK_POINTER && length == 10) pointer(m[1] == 1, BigFloat(m + 2), BigFloat(m + 6));
    } }
    dispatch_source_cancel(ping);
    return why;
}

- (void)input:(const uint8_t *)bytes length:(size_t)length {
    CrystallLinkPeer *peer;
    @synchronized (self) { peer = _peer; }
    // A network that takes nothing: old input is worth nothing
    if (!peer || _waiting > 500) return;
    // The other device takes nothing else from a guest
    if (_guest && (!length || bytes[0] != 6)) return;
    NSData *data = [NSData dataWithBytes:bytes length:length];
    _waiting++;
    dispatch_async(_sending, ^{
        [peer send:LINK_INPUT bytes:data.bytes length:data.length];
        self->_waiting--;
    });
}

- (void)close {
    CrystallLinkPeer *peer;
    @synchronized (self) {
        _number++;
        peer = _peer;
    }
    // After the last input: the other device lets go of what is held
    dispatch_async(_sending, ^{
        [peer send:LINK_END bytes:NULL length:0];
        [peer close];
    });
}

@end
