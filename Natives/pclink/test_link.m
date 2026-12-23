// Crystall's side of the connection to Crystall for Windows, on a Mac: a folder instead of the versions, a drawn picture and
// a made sound instead of a game. scripts/pclink_test.sh lets windows/Crystall.Check talk to it.
//   test_link <folder>      prints its port; the player "types" what stands in <folder>/typed
#import "link_stream.h"
#import <Metal/Metal.h>
#import <stdatomic.h>

typedef void (*TapFunction)(const float *, uint32_t, uint32_t, uint32_t);
void SenderPicture(id<MTLCommandBuffer> commands, id<MTLTexture> texture, id layer);

static NSString *root;
static _Atomic(TapFunction) tap;
static atomic_int turn, drawn, played; // drawn, played: what the "game" made, to compare with what the PC got
static NSMutableString *input;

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
            SenderPicture(commands, texture, layer);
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
- (NSData *)iconOfVersion:(NSString *)key { return nil; }
- (NSString *)play:(NSDictionary *)ask { return nil; }
- (NSString *)stream:(NSDictionary *)wish to:(CrystallLinkPeer *)peer {
    SenderEngine engine = {OnKey, OnPointer, OnPad, Look, SetTap, OnText};
    LinkSender sender = {CrystallDirectStart, CrystallDirectInput, CrystallDirectStop};
    input = [NSMutableString new];
    int pictures = drawn, sounds = played;
    NSString *problem = CrystallLinkStream(peer, wish, engine, sender, ^{ return YES; }, ^(BOOL on) { Note([NSString stringWithFormat:@"dark %d", on]); });
    [[NSString stringWithFormat:@"%d %d", drawn - pictures, played - sounds] writeToFile:[root stringByAppendingPathComponent:@"made"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSString *part = [root stringByAppendingPathComponent:@"input.tmp"];
    @synchronized (input) { [input writeToFile:part atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
    rename(part.fileSystemRepresentation, [root stringByAppendingPathComponent:@"input"].fileSystemRepresentation);
    return problem;
}
@end

int main(int argc, char **argv) { @autoreleasepool {
    root = @(argv[1]);
    Play();
    CrystallLink *link = [[CrystallLink alloc] initWithHome:[TestHome new]];
    uint16_t port = [link startOnPort:51599];
    printf("%d\n", port);
    fflush(stdout);
    if (port) dispatch_main();
    return 1;
} }
