// Crystall's side of the connection to Crystall for Windows, on a Mac: a folder instead of the versions, a drawn picture and
// a made sound instead of a game. scripts/pclink_test.sh lets windows/Crystall.Check talk to it.
//   test_link <folder>           prints its port; the player "types" what stands in <folder>/typed
//   test_link <folder> client    one device with another: a paired one, then guests with an invitation
#import "far.h"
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

static CrystallLinkInvite *invited;
static BOOL ownOff;
static atomic_int changes;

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
- (BOOL)ownDevices { return !ownOff; }
- (CrystallLinkInvite *)invite { return invited; }
- (void)viewersChanged { changes++; }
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
    if (!peer.guest) input = [NSMutableString new];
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

// Somebody who came with an invitation, and somebody who tries to do more than that
static void Guests(void) {
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    uint16_t port = [link startOnPort:51698];
    NSData *(^person)(NSString *) = ^(NSString *name) { return [name dataUsingEncoding:NSUTF8StringEncoding]; };
    NSData *anna = person(@"anna's iPhone!!!"), *ben = person(@"ben's old iPad!!"), *eve = person(@"eve wants in!!!!");
    CrystallLinkPeer *(^come)(NSData *, NSString *, CrystallLinkProblem *) = ^(NSData *who, NSString *code, CrystallLinkProblem *problem) {
        return [CrystallLinkPeer visit:@"127.0.0.1" port:port identity:who back:NO key:^(NSData *host) { return [CrystallLinkInvite keyOf:code host:host]; } problem:problem];
    };
    // In: it answers to its name
    BOOL (^in)(CrystallLinkPeer *, NSString *) = ^BOOL(CrystallLinkPeer *peer, NSString *name) { return [peer ask:@{@"do": @"hello", @"name": name} problem:NULL] != nil; };
    CrystallLinkProblem problem;
    Check(!come(eve, @"2345-6789", &problem) && problem == CrystallLinkNoInvite, @"nobody gets in while nobody is invited");
    invited = [[CrystallLinkInvite alloc] initWithIdentity:person(@"0123456789abcdef")];
    NSString *code = invited.code;
    Check([code rangeOfString:@"^[2-9A-HJKMNP-TV-Z]{4}-[2-9A-HJKMNP-TV-Z]{4}$" options:NSRegularExpressionSearch].length == 9, [@"a code is made: " stringByAppendingString:code]);
    [invited renew];
    Check(![invited.code isEqualToString:code], @"and another one each time");
    code = invited.code;
    Check(![CrystallLinkInvite keyOf:@"ABCD-234" host:anna] && ![CrystallLinkInvite keyOf:@"ABCD-2340" host:anna] && ![CrystallLinkInvite keyOf:@"" host:anna], @"what cannot be a code is none");
    Check([[CrystallLinkInvite keyOf:@"abcd 2345" host:anna] isEqualToData:[CrystallLinkInvite keyOf:@"ABCD-2345" host:anna]], @"small letters and spaces are fine");
    CrystallLinkPeer *peer = come(eve, [code hasPrefix:@"2"] ? [@"3" stringByAppendingString:[code substringFromIndex:1]] : [@"2" stringByAppendingString:[code substringFromIndex:1]], &problem);
    Check(peer && !in(peer, @"Eve"), @"one wrong letter stays out");
    // Without any code: as a paired device, as a new one while those are switched off, and as somebody who was in before
    NSData *(^zeros)(NSData *) = ^(NSData *host) { return (NSData *) [NSMutableData dataWithLength:32]; };
    Check(![CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:eve key:zeros problem:&problem], @"nobody is a paired device without pairing");
    Check(![CrystallLinkPeer visit:@"127.0.0.1" port:port identity:eve back:YES key:zeros problem:&problem], @"nor somebody who was in before");
    peer = [CrystallLinkPeer visit:@"127.0.0.1" port:port identity:eve back:NO key:zeros problem:&problem];
    Check(peer && !in(peer, @"Eve"), @"an empty key opens nothing");
    ownOff = YES;
    Check(![CrystallLinkPeer connectTo:@"127.0.0.1" port:port identity:eve key:nil problem:&problem], @"own devices switched off: only guests");
    ownOff = NO;
    Check(link.viewers.count == 0, @"none of them is on the list");

    // Nothing but watching
    for (NSString *what in @[@"library", @"log", @"pcs", @"forget", @"block", @"unblock", @"day", @"play", @"benchmark", @"shots", @"worlds", @"picture", @"list", @"switch", @"remove", @"get", @"put", @"pair"]) {
        CrystallLinkPeer *guest = come(anna, code, &problem);
        NSString *why = nil;
        BOOL good = in(guest, @"Anna");
        id answer = [guest ask:@{@"do": what, @"kind": @"world", @"instance": @"one", @"file": @"level.dat", @"id": @"30313233343536373839616263646566", @"profile": @"one", @"name": @"x"} problem:&why];
        if (!good || answer || ![why isEqualToString:@"Guests can only watch."]) Check(NO, [NSString stringWithFormat:@"a guest cannot use %@ (%d %@ %@)", what, good, answer, why]);
        [guest close];
    }
    Check(YES, @"a guest gets no worlds, files, logs or devices and starts nothing");
    peer = come(anna, code, &problem);
    Check([peer ask:@{@"do": @"state"} problem:NULL] == nil, @"it has to say its name first");
    peer = come(anna, code, &problem);
    in(peer, @"Anna\n\a with a name that is much, much, much longer than any list");
    NSDictionary *state = [peer ask:@{@"do": @"state"} problem:NULL];
    Check([state[@"game"] isEqual:@"Test"] && !state[@"battery"] && !state[@"free"] && !state[@"version"], @"it learns what runs, and nothing about the device");
    NSDictionary *seen = link.viewers.firstObject;
    Check([seen[@"name"] hasPrefix:@"Anna with a name"] && [seen[@"name"] length] <= 40 && [seen[@"guest"] boolValue] && !seen[@"since"], @"the player sees who it is");
    NSData *ticket = peer.pairKey;
    [peer close];
    usleep(300000);
    Check(link.viewers.count == 0 && changes > 1, @"and that it has left");
    CrystallLinkPeer *(^again)(NSData *, NSData *) = ^(NSData *who, NSData *key) {
        CrystallLinkPeer *one = [CrystallLinkPeer visit:@"127.0.0.1" port:port identity:who back:YES key:^(NSData *host) { return key; } problem:NULL];
        return one && in(one, @"Again") ? one : nil;
    };
    peer = again(anna, ticket);
    Check(peer != nil, @"it comes back with its own key");
    [peer close];
    Check(!again(ben, ticket), @"which is worth nothing to anybody else");

    // Two watch at once; one of them would like to play and is no friendly app
    input = [NSMutableString new];
    static atomic_int pictures[2], sounds[2];
    __block NSString *end0 = nil, *end1 = nil;
    dispatch_semaphore_t over0 = dispatch_semaphore_create(0), over1 = dispatch_semaphore_create(0);
    NSArray *who = @[anna, ben], *names = @[@"Anna", @"Ben"];
    NSMutableArray<CrystallLinkWire *> *wires = [NSMutableArray new];
    for (int i = 0; i < 2; i++) {
        CrystallLinkWire *wire = [[CrystallLinkWire alloc] initWithJava:NO guest:i == 0 connect:^(NSString **why) {
            CrystallLinkPeer *one = come(who[i], code, &(CrystallLinkProblem) {0});
            return one && in(one, names[i]) ? one : nil;
        }];
        [wires addObject:wire];
        [wire openWith:@{@"width": @640, @"height": @480, @"framerate": @30, @"kilobits": @2000, @"sound": @1} picture:^(const uint8_t *data, size_t length) { pictures[i]++; }
            sound:^(const uint8_t *data, size_t length) { sounds[i] += length; } pointer:^(BOOL shown, float x, float y) {}
            over:^(NSString *reason) {
                if (i) end1 = reason;
                else end0 = reason;
                dispatch_semaphore_signal(i ? over1 : over0);
            }];
        // The second one comes while the first is watching
        for (int wait = 0; wait < 300 && pictures[i] < 10; wait++) usleep(100000);
        Check(pictures[i] >= 10 && sounds[i] > 0, [NSString stringWithFormat:@"%@ sees and hears the game (%d pictures)", names[i], (int) pictures[i]]);
    }
    NSArray *viewers = link.viewers;
    Check(viewers.count == 2 && [viewers[0][@"name"] isEqual:@"Anna"] && [viewers[1][@"name"] isEqual:@"Ben"] && viewers[0][@"since"] && viewers[1][@"since"], @"both are on the list");
    const uint8_t key[] = {1, 87, 1}, dark[] = {10, 1}, bits[] = {9, 0, 0, 0, 1}, up[] = {11};
    uint8_t text[] = {8, 'h', 'i'}, pad[24] = {5}, place[9] = {2}, move[9] = {3}, button[4] = {4, 1, 1, 0};
    CrystallLinkWire *hostile = wires[1];
    [hostile input:key length:sizeof(key)];
    [hostile input:dark length:sizeof(dark)];
    [hostile input:bits length:sizeof(bits)];
    [hostile input:up length:sizeof(up)];
    [hostile input:text length:sizeof(text)];
    [hostile input:pad length:sizeof(pad)];
    [hostile input:place length:sizeof(place)];
    [hostile input:move length:sizeof(move)];
    [hostile input:button length:sizeof(button)];
    int before = pictures[0];
    sleep(2);
    @synchronized (input) { Check(input.length == 0, [NSString stringWithFormat:@"no key, button, touch or text of a guest reaches the game (%@)", input]); }
    Check(pictures[0] - before > 10, [NSString stringWithFormat:@"nor does it spoil the picture for the others (%d)", pictures[0] - before]);

    // Out
    CrystallLinkPeer *early = come(ben, code, &problem); // a connection from before, kept for later
    NSData *old = invited ? [CrystallLinkInvite keyOf:code host:person(@"0123456789abcdef")] : nil;
    NSString *his = viewers.count == 2 ? viewers[1][@"id"] : nil;
    [link kick:CrystallLinkIdentity(his)];
    Check(dispatch_semaphore_wait(over1, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0, [NSString stringWithFormat:@"who is removed is out at once (%@)", end1]);
    Check(![invited.code isEqualToString:code], @"and the code is another one");
    Check(!early || !in(early, @"Ben"), @"a connection from before is worth nothing");
    peer = come(ben, code, &problem);
    Check(!peer || !in(peer, @"Ben"), @"the old code does not let him in");
    peer = come(eve, code, &problem);
    Check(!peer || !in(peer, @"Ben with another name"), @"not under another name either");
    peer = come(ben, invited.code, &problem);
    Check(!peer || !in(peer, @"Ben"), @"nor the new one");
    before = pictures[0];
    sleep(1);
    Check(pictures[0] - before > 5 && link.viewers.count == 1 && old, @"the others keep watching");

    // As many as the Wi-Fi takes, and no more
    NSMutableArray *more = [NSMutableArray new];
    int let = 0;
    for (int i = 0; i < 4; i++) {
        peer = come(person([NSString stringWithFormat:@"guest number %d!!", i]), invited.code, &problem);
        if (peer && in(peer, @"More")) let++;
        if (peer) [more addObject:peer];
    }
    Check(let == CrystallLinkGuests - 1, [NSString stringWithFormat:@"four at once, not more (%d came)", let + 1]);
    for (CrystallLinkPeer *one in more) [one close];

    // Sharing ends
    CrystallLinkInvite *last = invited;
    invited = nil;
    [link cutGuests:YES];
    Check(dispatch_semaphore_wait(over0, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0, @"when sharing ends everybody is out");
    Check(!come(anna, last.code, &problem) && problem == CrystallLinkNoInvite && !again(anna, ticket), @"and nobody comes back");
    for (CrystallLinkWire *wire in wires) [wire close];

    // Guessing, without waiting for it
    CrystallLinkInvite *guessed = [[CrystallLinkInvite alloc] initWithIdentity:anna];
    __block double clock = 1000;
    guessed.now = ^{ return clock; };
    [guessed keyFor:eve back:NO];
    for (int i = 0; i < 20; i++) [guessed wrong];
    Check(![guessed keyFor:eve back:NO], @"after 20 wrong codes nobody new gets in");
    clock += 61;
    Check([guessed keyFor:eve back:NO] != nil, @"for a minute");
    [link stop];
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

    CrystallLinkWire *wire = [[CrystallLinkWire alloc] initWithJava:NO guest:NO connect:connect];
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
    Guests();
    printf(bad ? "%d failed\n" : "All fine\n", bad);
    return bad != 0;
}

// The same through the relay, as between two networks (far.h). server: a relay that runs here
static int Far(NSString *server) {
    NSData *(^person)(NSString *) = ^(NSString *name) { return [name dataUsingEncoding:NSUTF8StringEncoding]; };
    NSData *anna = person(@"anna's iPhone!!!"), *eve = person(@"eve wants in!!!!"), *secret = person(@"the secret of this one device...");
    invited = [[CrystallLinkInvite alloc] initWithIdentity:person(@"0123456789abcdef")];
    NSString *code = invited.code;
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    [link startOnPort:51699];
    CrystallFarProblem far;
    CrystallLinkProblem problem;
    Check(![CrystallFar roomOf:code server:server problem:&far] && far == CrystallFarNobody, @"a code leads nowhere before somebody shares");
    Check(![CrystallFar roomOf:code server:@"http://127.0.0.1:9" problem:&far] && far == CrystallFarServer, @"and it says when the relay is not there");
    CrystallFar *host = [[CrystallFar alloc] initWithServer:server secret:secret took:^(int socket) { [link take:socket]; }];
    host.code = code;
    BOOL (^ready)(void) = ^BOOL { for (int i = 0; i < 150 && !host.ready; i++) usleep(100000); return host.ready; };
    Check(ready(), @"the player waits at the relay");
    NSString *room = [CrystallFar roomOf:code server:server problem:&far];
    Check(room.length == 64 && ![room containsString:[code substringToIndex:4]], @"the code leads there");
    CrystallLinkPeer *(^come)(NSData *, uint8_t, NSData *(^)(NSData *)) = ^(NSData *who, uint8_t mode, NSData *(^key)(NSData *)) {
        CrystallFarProblem none;
        return [CrystallLinkPeer over:[CrystallFar visit:room server:server problem:&none] identity:who mode:mode key:key problem:NULL];
    };
    NSData *(^right)(NSData *) = ^(NSData *him) { return [CrystallLinkInvite keyOf:code host:him]; };
    BOOL (^in)(CrystallLinkPeer *, NSString *) = ^BOOL(CrystallLinkPeer *peer, NSString *name) { return [peer ask:@{@"do": @"hello", @"name": name} problem:NULL] != nil; };
    // Nobody from the internet gets to pair, or to be a paired device, even with its key
    TestHome *home = [link valueForKey:@"home"];
    NSData *paired = person(@"a key that was paired once......");
    [home.known remember:eve name:@"Eve" key:paired];
    Check([CrystallLinkPeer connectTo:@"127.0.0.1" port:51699 identity:eve key:^(NSData *him) { return paired; } problem:&problem] != nil, @"a paired device gets in at home");
    Check(!come(eve, 0, ^(NSData *him) { return paired; }), @"but not through the relay");
    Check(!come(eve, 1, nil), @"nobody can pair through the relay");
    CrystallLinkPeer *peer = come(eve, 2, ^(NSData *him) { return [CrystallLinkInvite keyOf:@"2222-2222" host:him]; });
    Check(!peer || !in(peer, @"Eve"), @"who knows the room but not the code stays out");
    peer = come(anna, 2, right);
    Check(peer && in(peer, @"Anna"), @"who has the code is in");
    Check([[peer ask:@{@"do": @"state"} problem:NULL][@"game"] isEqual:@"Test"], @"and learns what runs");
    NSData *ticket = peer.pairKey;
    NSString *why = nil;
    Check(![peer ask:@{@"do": @"get", @"kind": @"world", @"instance": @"one", @"file": @"x"} problem:&why] && [why isEqual:@"Guests can only watch."], @"but gets no files");
    [peer close];

    __block int pictures = 0, sounds = 0;
    __block size_t bytes = 0;
    __block useconds_t slow = 0;
    dispatch_semaphore_t over = dispatch_semaphore_create(0);
    CrystallLinkWire *wire = [[CrystallLinkWire alloc] initWithJava:NO guest:YES connect:^(NSString **reason) {
        CrystallLinkPeer *one = come(anna, 3, ^(NSData *him) { return ticket; });
        return one && in(one, @"Anna") ? one : nil;
    }];
    [wire openWith:@{@"width": @1280, @"height": @720, @"framerate": @60, @"kilobits": @9000, @"sound": @1} picture:^(const uint8_t *data, size_t length) {
        pictures++;
        bytes += length;
        if (slow) usleep(slow);
    } sound:^(const uint8_t *data, size_t length) { sounds++; } pointer:^(BOOL shown, float x, float y) {} over:^(NSString *reason) { dispatch_semaphore_signal(over); }];
    for (int i = 0; i < 300 && pictures < 30; i++) usleep(100000);
    int before = pictures;
    sleep(4);
    Check(pictures - before > 40 && sounds > 20, [NSString stringWithFormat:@"the game is seen and heard (%d pictures in 4 s, %zu kB so far)", pictures - before, bytes / 1000]);
    // A friend whose network takes little: pictures are left out, and nothing piles up on the way
    slow = 200000;
    sleep(6);
    slow = 0;
    before = pictures;
    sleep(1);
    int burst = pictures - before;
    Check(burst < 90, [NSString stringWithFormat:@"after a slow moment it is not far behind (%d pictures at once)", burst]);
    before = pictures;
    sleep(4);
    Check(pictures - before > 40, [NSString stringWithFormat:@"and goes on (%d pictures in 4 s)", pictures - before]);

    // Out, and the code with him
    NSString *his = link.viewers.firstObject[@"id"];
    [link kick:CrystallLinkIdentity(his)];
    Check(his && dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) == 0, @"who is removed is out at once");
    peer = come(anna, 3, ^(NSData *him) { return ticket; });
    Check(!peer || !in(peer, @"Anna"), @"and does not come back");
    host.code = invited.code;
    usleep(500000);
    Check(ready() && ![CrystallFar roomOf:code server:server problem:&far], @"the old code leads nowhere now");
    Check([[CrystallFar roomOf:invited.code server:server problem:&far] isEqual:room], @"the new one does");
    // Somebody else who got hold of the code cannot take its place
    CrystallFar *thief = [[CrystallFar alloc] initWithServer:server secret:person(@"another secret, of somebody else") took:^(int socket) { close(socket); }];
    thief.code = invited.code;
    sleep(3);
    Check(!thief.ready && [[CrystallFar roomOf:invited.code server:server problem:&far] isEqual:room], @"nobody else can lead the code to himself");
    [thief stop];
    [host stop];
    sleep(2);
    Check(![CrystallFar roomOf:invited.code server:server problem:&far], @"when sharing ends the code is gone");
    Check([CrystallFar visit:room server:server problem:&far] < 0 && far == CrystallFarNobody, @"and the room is empty");
    [link stop];
    printf(bad ? "%d failed\n" : "All fine\n", bad);
    return bad != 0;
}

int main(int argc, char **argv) { @autoreleasepool {
    root = @(argv[1]);
    Play();
    if (argc > 3) return Far(@(argv[3]));
    if (argc > 2) return Watch();
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    uint16_t port = [link startOnPort:51599];
    printf("%d\n", port);
    fflush(stdout);
    if (port) dispatch_main();
    return 1;
} }
