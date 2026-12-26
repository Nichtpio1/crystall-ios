// Crystall's side of the connection to Crystall for Windows, on a Mac: a folder instead of the versions, a drawn picture and
// a made sound instead of a game. scripts/pclink_test.sh lets windows/Crystall.Check talk to it.
//   test_link <folder>      prints its port; the player "types" what stands in <folder>/typed
#import "link_client.h"
#import "link_stream.h"
#import <Metal/Metal.h>
#import <stdatomic.h>

typedef void (*TapFunction)(const float *, uint32_t, uint32_t, uint32_t);
void SenderPicture(id<MTLCommandBuffer> commands, id<MTLTexture> texture, id layer);

static NSString *root;
static _Atomic(TapFunction) tap;
static atomic_int turn, drawn, played; // drawn, played: what the "game" made, to compare with what the PC got
static NSMutableString *input;
static atomic_bool loading, never; // the "game" draws nothing yet; and it never will

static void Note(NSString *what) { @synchronized (input) { [input appendFormat:@"%@\n", what]; } }
static void OnKey(int key, int down) { Note([NSString stringWithFormat:@"key %d %d", key, down]); }
static void OnPointer(int x, int y, unsigned flags, unsigned data) { Note([NSString stringWithFormat:@"pointer %d %d %x %u", x, y, flags, data]); }
static void OnPad(int index, const SenderPad *pad) {
    if (pad && pad->connected) Note([NSString stringWithFormat:@"pad %d %x %d %d", index, pad->buttons, pad->leftTrigger, pad->ry]);
}
static void Look(int out[6]) {
    out[0] = turn++ % 100;
    out[1] = 50;
    out[2] = out[3] = 1;
    out[4] = 1000;
    out[5] = 1000;
}
static void SetTap(TapFunction next) { tap = next; }
static void OnText(const char *text) { Note([@"text " stringByAppendingString:@(text)]); }

static void Play(void) {
    [NSThread detachNewThreadWithBlock:^{
        float wave[480 * 2];
        for (int at = 0;; usleep(9900)) {
            for (int i = 0; i < 480; i++, at++) wave[i * 2] = wave[i * 2 + 1] = 0.5f * sinf((float) (at % 48000) * 440 * 2 * (float) M_PI / 48000);
            TapFunction play = tap;
            if (play) play(wave, 480, 2, 48000), played++;
        }
    }];
    [NSThread detachNewThreadWithBlock:^{
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> queue = [device newCommandQueue];
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1280 height:720 mipmapped:NO];
        descriptor.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
        // Made before: the test's Mac is slow
        NSMutableArray<NSMutableData *> *all = [NSMutableArray new];
        for (int n = 0; n < 8; n++) {
            [all addObject:[NSMutableData dataWithLength:1280 * 720 * 4]];
            uint32_t *p = all[n].mutableBytes;
            for (int i = 0; i < 1280 * 720; i++) p[i] = i / 1280 / 90 == n ? 0xffffffff : 0xff205080;
        }
        NSObject *layer = [NSObject new];
        for (int n = 0;; n++) { @autoreleasepool {
            [texture replaceRegion:MTLRegionMake2D(0, 0, 1280, 720) mipmapLevel:0 withBytes:all[n / 8 % 8].bytes bytesPerRow:1280 * 4];
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            if (!loading) SenderPicture(commands, texture, layer);
            [commands commit];
            [commands waitUntilCompleted];
            drawn++;
            usleep(12000);
        } }
    }];
}

@interface TestHome : NSObject <CrystallLinkHome>
@end
@implementation TestHome {
    CrystallLinkKnown *_known;
    NSMutableDictionary *_keys;
    NSDictionary *_list;
}
- (CrystallLinkKnown *)known {
    @synchronized (self) {
        if (_known) return _known;
        _keys = [NSMutableDictionary new];
        __weak TestHome *home = self;
        _known = [[CrystallLinkKnown alloc] initWithLoad:^{ TestHome *h = home; return h->_list; } save:^(NSDictionary *list) { TestHome *h = home; h->_list = [list copy]; }
            key:^(NSString *account) { TestHome *h = home; return (NSData *) h->_keys[account]; } keep:^(NSString *account, NSData *key) { TestHome *h = home; h->_keys[account] = key; return YES; }];
        // The test moves the clock: this file says by how many seconds
        _known.now = ^{ return NSDate.date.timeIntervalSince1970 + [[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"later"] encoding:NSUTF8StringEncoding error:nil] doubleValue]; };
        return _known;
    }
}
- (NSData *)ownIdentity { return [@"0123456789abcdef" dataUsingEncoding:NSUTF8StringEncoding]; }
- (NSString *)codeForPC:(NSString *)name gone:(BOOL (^)(void))gone {
    NSString *file = [root stringByAppendingPathComponent:@"typed"];
    for (int i = 0; i < 500 && !gone(); i++) {
        NSString *typed = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];
        if (typed) {
            [NSFileManager.defaultManager removeItemAtPath:file error:nil];
            return typed;
        }
        usleep(20000);
    }
    return nil;
}
- (NSDictionary *)state {
    return @{@"name": @"iPad on a Mac", @"model": @"Mac", @"version": @"1.0", @"battery": @82, @"charging": @NO, @"free": @1000000000ll, @"game": @"Test", @"streamable": @YES, @"java": @NO};
}
- (NSArray *)versions {
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *name in @[@"one", @"two"]) [out addObject:@{@"key": name, @"name": name, @"version": @"1.21.11", @"path": [root stringByAppendingPathComponent:name]}];
    return out;
}
- (NSArray *)games { return @[@{@"id": @"a", @"title": @"A"}, @{@"id": @"b", @"title": @"B"}, @{@"id": @"c", @"title": @"C"}]; }
- (NSData *)logBefore:(BOOL)before { return [before ? @"the time before\n" : @"Crystall 1.0\nüber\n" dataUsingEncoding:NSUTF8StringEncoding]; }
- (NSData *)iconOfVersion:(NSString *)key { return nil; }
- (NSString *)play:(NSDictionary *)ask { return nil; }
- (id)benchmark:(NSDictionary *)ask {
    if (ask[@"tests"]) return [ask[@"tests"] isKindOfClass:NSArray.class] && [ask[@"tests"] count] ? (id) @{} : @"Nothing was chosen.";
    return @{@"profile": @"one", @"playing": @NO, @"settings": @[@{@"id": @"fast", @"name": @"Fast"}, @{@"id": @"balanced", @"name": @"Balanced"}, @{@"id": @"beautiful", @"name": @"Beautiful"}],
        @"packs": @[@{@"id": @"makeup.zip", @"name": @"makeup"}], @"report": @{@"minecraft": @"1.21.11", @"date": @1798117717019, @"done": @YES,
            @"results": @[@{@"id": @"own", @"name": @"Yours", @"fps": @33, @"low": @14.2, @"limit": @60, @"heat": @1}, @{@"id": @"fast", @"name": @"Fast", @"fps": @56.1, @"low": @26, @"limit": @60, @"heat": @1}]}};
}
- (NSString *)stream:(NSDictionary *)wish to:(CrystallLinkPeer *)peer {
    SenderEngine engine = {OnKey, OnPointer, OnPad, Look, SetTap, OnText};
    LinkSender sender = {CrystallDirectStart, CrystallDirectInput, CrystallDirectStop};
    input = [NSMutableString new];
    int pictures = drawn, sounds = played;
    NSString *problem = CrystallLinkStream(peer, wish, engine, sender, ^{ return YES; }, ^NSString *(double seconds) { return never ? @"Nothing will come" : nil; }, ^(BOOL on) { Note([NSString stringWithFormat:@"dark %d", on]); });
    [[NSString stringWithFormat:@"%d %d", drawn - pictures, played - sounds] writeToFile:[root stringByAppendingPathComponent:@"made"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSString *part = [root stringByAppendingPathComponent:@"input.tmp"];
    @synchronized (input) { [input writeToFile:part atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
    rename(part.fileSystemRepresentation, [root stringByAppendingPathComponent:@"input"].fileSystemRepresentation);
    return problem;
}
@end

// One device shows the game of another: both sides of Crystall's own
static int bad;
static void Check(BOOL ok, NSString *what) {
    printf("%s%s\n", ok ? "ok      " : "FAILED  ", what.UTF8String);
    fflush(stdout);
    if (!ok) bad++;
}

static int Watch(void) {
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    uint16_t port = [link startOnPort:51699];
    NSData *me = [@"another iPhone!!" dataUsingEncoding:NSUTF8StringEncoding];
    CrystallLinkProblem problem;
    NSData *(^none)(NSData *) = ^(NSData *identity) { return (NSData *) nil; };
    Check(![CrystallLinkPeer connectTo:@"127.0.0.1" port:1 identity:me key:none problem:&problem] && problem == CrystallLinkUnreachable, @"nobody there");
    Check(![CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:me key:none problem:&problem] && problem == CrystallLinkNotPaired, @"not paired yet");
    NSString *typed = [root stringByAppendingPathComponent:@"typed"], *why = nil;
    CrystallLinkPeer *peer = [CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:me key:nil problem:&problem];
    [[peer.code isEqualToString:@"000000"] ? @"000001" : @"000000" writeToFile:typed atomically:YES encoding:NSUTF8StringEncoding error:nil];
    Check(peer && ![peer ask:@{@"do": @"pair", @"name": @"iPhone"} problem:&why] && why.length, @"a wrong code is refused");
    [peer close];
    peer = [CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:me key:nil problem:&problem];
    [peer.code writeToFile:typed atomically:YES encoding:NSUTF8StringEncoding error:nil];
    Check(peer && [peer ask:@{@"do": @"pair", @"name": @"iPhone"} problem:&why] != nil, @"the right one pairs");
    NSData *key = peer.pairKey, *who = peer.identity;
    [peer close];
    CrystallLinkPeer *(^connect)(NSString **) = ^(NSString **trouble) {
        CrystallLinkPeer *one = [CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:me key:^(NSData *identity) { return [identity isEqualToData:who] ? key : nil; } problem:NULL];
        return [one ask:@{@"do": @"hello", @"name": @"iPhone"} problem:trouble] ? one : nil;
    };
    peer = connect(&why);
    NSDictionary *state = [peer ask:@{@"do": @"state"} problem:&why];
    Check([state[@"streamable"] boolValue] && [state[@"game"] isEqual:@"Test"], @"it says what runs");
    NSDictionary *library = [peer ask:@{@"do": @"library"} problem:&why];
    Check([library[@"instances"] count] == 2 && [library[@"games"] count] == 3, @"and what it has");

    // Worlds in both directions
    NSString *there = [root stringByAppendingPathComponent:[library[@"instances"] firstObject][@"folder"]], *key1 = [library[@"instances"] firstObject][@"key"];
    NSString *here = [root stringByAppendingPathComponent:@"other device"], *saves = [here stringByAppendingPathComponent:@"saves"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *from = [saves stringByAppendingPathComponent:@"Höhle"];
    [fm createDirectoryAtPath:[from stringByAppendingPathComponent:@"region"] withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableData *region = [NSMutableData dataWithLength:3 << 20];
    arc4random_buf(region.mutableBytes, region.length);
    [region writeToFile:[from stringByAppendingPathComponent:@"region/r.0.0.mca"] atomically:YES];
    [[@"level" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:[from stringByAppendingPathComponent:@"level.dat"] atomically:YES];
    [[@"x" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:[from stringByAppendingPathComponent:@"session.lock"] atomically:YES];
    __block unsigned long long bytes = 0;
    NSString *(^put)(void) = ^{
        NSString *trouble = nil;
        CrystallLinkPeer *one = connect(&trouble);
        NSString *name = [one putWorld:from size:region.length + 5 into:key1 moved:^(unsigned long long n) { bytes = n; } problem:&trouble];
        [one close];
        if (!name) printf("        %s\n", trouble.UTF8String ?: "-");
        return name;
    };
    Check([put() isEqualToString:@"Höhle"] && bytes == region.length + 5, @"a world goes over");
    Check([put() isEqualToString:@"Höhle (2)"], @"and never over another one");
    NSString *arrived = [there stringByAppendingPathComponent:@"saves/Höhle"];
    Check([[NSData dataWithContentsOfFile:[arrived stringByAppendingPathComponent:@"region/r.0.0.mca"]] isEqualToData:region]
        && ![fm fileExistsAtPath:[arrived stringByAppendingPathComponent:@"session.lock"]], @"whole, without the lock");
    CrystallLinkPeer *getter = connect(&why);
    bytes = 0;
    NSString *back = [getter getWorld:@"Höhle (2)" of:key1 into:saves moved:^(unsigned long long n) { bytes = n; } problem:&why];
    [getter close];
    Check([back isEqualToString:@"Höhle (2)"] && bytes == region.length + 5
        && [[NSData dataWithContentsOfFile:[saves stringByAppendingPathComponent:@"Höhle (2)/region/r.0.0.mca"]] isEqualToData:region], @"and comes back");
    getter = connect(&why);
    why = nil;
    Check(![getter getWorld:@"none" of:key1 into:saves moved:nil problem:&why] && why.length, @"a missing one says so");
    [getter close];
    Check([fm contentsOfDirectoryAtPath:saves error:nil].count == 2, @"nothing half is left");

    CrystallLinkWire *wire = [[CrystallLinkWire alloc] initWithJava:NO connect:connect];
    for (int round = 0; round < 2; round++) {
        [NSFileManager.defaultManager removeItemAtPath:[root stringByAppendingPathComponent:@"input"] error:nil];
        __block int pictures = 0, sounds = 0, pointers = 0;
        __block BOOL starts = NO;
        dispatch_semaphore_t enough = dispatch_semaphore_create(0), over = dispatch_semaphore_create(0);
        __block NSString *end = nil;
        [wire openWith:@{@"width": @640, @"height": @480, @"framerate": @30, @"kilobits": @2000, @"sound": @1} picture:^(const uint8_t *data, size_t length) {
            if (!pictures) starts = length > 4 && data[0] == 0 && data[1] == 0;
            if (++pictures == 20) dispatch_semaphore_signal(enough);
        } sound:^(const uint8_t *data, size_t length) { sounds += length; } pointer:^(BOOL shown, float x, float y) { pointers++; }
        over:^(NSString *reason) { end = reason; dispatch_semaphore_signal(over); }];
        Check(dispatch_semaphore_wait(enough, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC)) == 0 && starts, @"its picture comes over");
        Check(sounds > 0 && pointers > 0, @"with sound and pointer");
        [wire input:(const uint8_t[]) {1, 87, 1} length:3];
        usleep(200000);
        [wire close];
        Check(dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0 && !end, @"it ends when asked to");
        NSString *input = nil;
        for (int i = 0; i < 100 && !input; i++) {
            usleep(50000);
            input = [NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"input"] encoding:NSUTF8StringEncoding error:nil];
        }
        Check([input containsString:@"key 87 1"] && [input containsString:@"key 87 0"], @"keys arrive and are let go at the end");
    }
    // A game that loads for longer than anybody waits, and one that never shows anything
    for (int round = 0; round < 2; round++) {
        loading = true;
        never = round == 1;
        __block int pictures = 0;
        __block NSString *end = nil;
        dispatch_semaphore_t first = dispatch_semaphore_create(0), over = dispatch_semaphore_create(0);
        [wire openWith:@{@"width": @640, @"height": @480, @"framerate": @30, @"kilobits": @2000} picture:^(const uint8_t *data, size_t length) {
            if (!pictures++) dispatch_semaphore_signal(first);
        } sound:^(const uint8_t *data, size_t length) {} pointer:^(BOOL shown, float x, float y) {}
        over:^(NSString *reason) { end = reason; dispatch_semaphore_signal(over); }];
        if (never) {
            NSDate *start = NSDate.date;
            BOOL ended = dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC)) == 0;
            Check(ended && [end isEqual:@"Nothing will come"], [NSString stringWithFormat:@"it says when no picture will come (%@, %.0f s, %d pictures)", ended ? end ?: @"no reason" : @"still on", -start.timeIntervalSinceNow, pictures]);
            [wire close];
            continue;
        }
        Check(dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 16 * NSEC_PER_SEC)) != 0 && !pictures, @"it waits while a game loads");
        loading = false;
        Check(dispatch_semaphore_wait(first, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0, @"and then shows it");
        [wire close];
        dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    }
    loading = false;
    Check([peer ask:@{@"do": @"forget"} problem:&why] != nil && !connect(&why), @"it can leave");
    [link stop];
    printf(bad ? "%d failed\n" : "All fine\n", bad);
    return bad != 0;
}

int main(int argc, char **argv) { @autoreleasepool {
    root = @(argv[1]);
    Play();
    if (argc > 2) return Watch();
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    uint16_t port = [link startOnPort:51599];
    printf("%d\n", port);
    fflush(stdout);
    if (port) dispatch_main();
    return 1;
} }
