// One encrypted connection to Crystall on an iPad, for Swift: Crystall's own code (Natives/pclink) does the work.
// Every call waits; `problem` says afterwards what the iPad answered instead, nil: the connection is over.
#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^MacLinkMoved)(unsigned long long bytes);

@interface MacLink : NSObject
// key: from the pairing; nil starts one. Returns nil and sets notPaired when the iPad does not know this Mac (any more)
+ (nullable MacLink *)openAddress:(NSString *)address port:(uint16_t)port me:(NSData *)me key:(nullable NSData *)key name:(NSString *)name notPaired:(BOOL *)notPaired NS_SWIFT_NAME(open(_:port:me:key:name:notPaired:));
@property(nonatomic, readonly, nullable) NSString *problem;
@property(nonatomic, readonly) NSString *code;
@property(nonatomic, readonly) NSData *pairKey, *identity;
// What came back, JSON or a file's bytes
- (nullable NSData *)ask:(NSDictionary<NSString *, id> *)what NS_SWIFT_NAME(ask(_:));
// The next message; the first byte is its kind
- (nullable NSData *)next;
- (BOOL)send:(uint8_t)kind data:(NSData *)data NS_SWIFT_NAME(send(_:_:));
- (void)patience:(int)seconds NS_SWIFT_NAME(patience(_:));
- (void)close;
// A file or world into a folder here, or from here into a version there. The connection is used up afterwards. Returns its name now
- (nullable NSString *)get:(NSString *)kind file:(NSString *)file of:(NSString *)version into:(NSString *)folder moved:(MacLinkMoved)moved NS_SWIFT_NAME(get(_:file:of:into:moved:));
- (nullable NSString *)put:(NSString *)kind path:(NSString *)path size:(unsigned long long)size into:(NSString *)version moved:(MacLinkMoved)moved NS_SWIFT_NAME(put(_:path:size:into:moved:));
@end
NS_ASSUME_NONNULL_END
