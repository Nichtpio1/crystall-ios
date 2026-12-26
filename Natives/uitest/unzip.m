// UnzipKit is only there for the device. In the simulator this reads zips in its place: the few calls the tested menus need.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <zlib.h>

@interface UZKFileInfo : NSObject
@property NSString *filename;
@property unsigned long long uncompressedSize, compressedSize;
@property BOOL isDirectory;
@property NSUInteger CRC, method, at;
@end
@implementation UZKFileInfo
@end

@interface UZKArchive : NSObject
@property NSData *data;
@property NSMutableArray<UZKFileInfo *> *all;
@end

static uint32_t U2(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t U4(const uint8_t *p) { return U2(p) | U2(p + 2) << 16; }

@implementation UZKArchive

- (instancetype)initWithPath:(NSString *)path error:(NSError **)error {
    self = [super init];
    self.data = [NSData dataWithContentsOfFile:path options:0 error:error];
    self.all = [NSMutableArray new];
    const uint8_t *b = self.data.bytes;
    NSUInteger size = self.data.length, end = 0;
    for (NSUInteger i = size < 22 ? 0 : size - 22 + 1; i-- > 0 && size - i < 66000;) if (U4(b + i) == 0x06054b50) { end = i; break; }
    if (!end) return nil;
    NSUInteger at = U4(b + end + 16);
    for (uint32_t n = U2(b + end + 10); n && at + 46 <= size && U4(b + at) == 0x02014b50; n--) {
        const uint8_t *e = b + at;
        UZKFileInfo *one = [UZKFileInfo new];
        one.method = U2(e + 10);
        one.CRC = U4(e + 16);
        one.compressedSize = U4(e + 20);
        one.uncompressedSize = U4(e + 24);
        one.at = U4(e + 42);
        one.filename = [[NSString alloc] initWithBytes:e + 46 length:U2(e + 28) encoding:NSUTF8StringEncoding];
        one.isDirectory = [one.filename hasSuffix:@"/"];
        [self.all addObject:one];
        at += 46 + U2(e + 28) + U2(e + 30) + U2(e + 32);
    }
    return self;
}

- (NSArray *)listFileInfo:(NSError **)error { return self.all; }
- (NSArray *)listFilenames:(NSError **)error { return [self.all valueForKey:@"filename"]; }

- (NSData *)extractDataFromFile:(NSString *)name error:(NSError **)error {
    for (UZKFileInfo *one in self.all) {
        if (![one.filename isEqualToString:name]) continue;
        const uint8_t *local = (const uint8_t *)self.data.bytes + one.at;
        const uint8_t *from = local + 30 + U2(local + 26) + U2(local + 28);
        NSMutableData *out = [NSMutableData dataWithLength:one.uncompressedSize];
        if (one.method == 0) memcpy(out.mutableBytes, from, out.length);
        else {
            z_stream z = {.next_in = (Bytef *)from, .avail_in = (uInt)one.compressedSize, .next_out = out.mutableBytes, .avail_out = (uInt)out.length};
            inflateInit2(&z, -15);
            inflate(&z, Z_FINISH);
            inflateEnd(&z);
        }
        if (crc32(0, out.bytes, (uInt)out.length) == one.CRC) return out;
    }
    if (error) *error = [NSError errorWithDomain:@"unzip" code:1 userInfo:nil];
    return nil;
}

- (BOOL)extractBufferedDataFromFile:(NSString *)name error:(NSError **)error action:(void (^)(NSData *chunk, CGFloat percent))action {
    NSData *data = [self extractDataFromFile:name error:error];
    if (data) action(data, 1);
    return data != nil;
}

- (BOOL)performOnFilesInArchive:(void (^)(UZKFileInfo *info, BOOL *stop))action error:(NSError **)error {
    BOOL stop = NO;
    for (UZKFileInfo *one in self.all) { action(one, &stop); if (stop) break; }
    return YES;
}

@end
