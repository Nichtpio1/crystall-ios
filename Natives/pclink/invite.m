#import "invite.h"
#import <CommonCrypto/CommonCrypto.h>
#import <Security/Security.h>

// Without the ones that look alike (0 O, 1 I L, U V). 8 of 30: more than 600 billion codes
static NSString *const letters = @"23456789ABCDEFGHJKMNPQRSTVWXYZ";
enum { LENGTH = 8, ROUNDS = 200000, MOST_WRONG = 20 };

static NSString *Plain(NSString *code) {
    NSMutableString *plain = [NSMutableString new];
    NSString *upper = code.uppercaseString;
    for (NSUInteger i = 0; i < upper.length && plain.length <= LENGTH; i++) {
        NSString *one = [upper substringWithRange:NSMakeRange(i, 1)];
        if ([one isEqualToString:@"-"] || [one isEqualToString:@" "]) continue;
        if ([letters rangeOfString:one].location == NSNotFound) return nil;
        [plain appendString:one];
    }
    return plain.length == LENGTH ? plain : nil;
}

static NSString *Fresh(void) {
    NSMutableString *code = [NSMutableString new];
    for (int i = 0; i < LENGTH; i++) {
        uint32_t at = arc4random_uniform((uint32_t) letters.length); // the system's secure numbers, all equally likely
        if (i == LENGTH / 2) [code appendString:@"-"];
        [code appendFormat:@"%C", [letters characterAtIndex:at]];
    }
    return code;
}

@implementation CrystallLinkInvite {
    NSData *_me, *_key;
    NSMutableDictionary<NSData *, NSData *> *_in;
    NSMutableSet<NSData *> *_out;
    int _wrong;
    NSTimeInterval _since;
}
@synthesize code = _code;

- (instancetype)initWithIdentity:(NSData *)me {
    self = [super init];
    _me = me;
    _in = [NSMutableDictionary new];
    _out = [NSMutableSet new];
    _now = ^{ return NSDate.date.timeIntervalSince1970; };
    [self renew];
    return _key ? self : nil;
}

- (NSString *)code { @synchronized (self) { return _code; } }

- (void)renew {
    @synchronized (self) {
        _code = Fresh();
        _key = [CrystallLinkInvite keyOf:_code host:_me];
    }
}

- (NSData *)keyFor:(NSData *)guest back:(BOOL)back {
    @synchronized (self) {
        if ([_out containsObject:guest]) return nil;
        if (back) return _in[guest];
        // Guessing: 20 in a minute, then nobody new for the rest of it. Whoever is in stays in
        NSTimeInterval now = _now();
        if (now < _since || now - _since >= 60) {
            _since = now;
            _wrong = 0;
        }
        return _wrong >= MOST_WRONG ? nil : _key;
    }
}

- (BOOL)letIn:(NSData *)guest key:(NSData *)key with:(NSData *)with {
    @synchronized (self) {
        if ([_out containsObject:guest] || !with || with != _key) return NO;
        _in[guest] = key;
        return YES;
    }
}

- (BOOL)knows:(NSData *)guest { @synchronized (self) { return _in[guest] != nil; } }
- (void)wrong { @synchronized (self) { _wrong++; } }

- (void)remove:(NSData *)guest {
    @synchronized (self) {
        [_in removeObjectForKey:guest];
        [_out addObject:guest];
        // This one still has the code and could come with another name
        [self renew];
    }
}

+ (NSString *)placeOf:(NSString *)code {
    NSData *key = [self derive:code salt:[@"crystall place at the relay" dataUsingEncoding:NSUTF8StringEncoding]];
    NSMutableString *text = key ? [NSMutableString new] : nil;
    for (NSUInteger i = 0; i < key.length; i++) [text appendFormat:@"%02x", ((const uint8_t *) key.bytes)[i]];
    return text;
}

+ (NSData *)keyOf:(NSString *)code host:(NSData *)identity {
    if (!identity.length) return nil;
    NSMutableData *salt = [[@"crystall invite" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [salt appendData:identity];
    return [self derive:code salt:salt];
}

+ (NSData *)derive:(NSString *)code salt:(NSData *)salt {
    NSString *plain = Plain(code);
    if (!plain) return nil;
    NSMutableData *key = [NSMutableData dataWithLength:32];
    return CCKeyDerivationPBKDF(kCCPBKDF2, plain.UTF8String, LENGTH, salt.bytes, salt.length, kCCPRFHmacAlgSHA256, ROUNDS, key.mutableBytes, key.length) == kCCSuccess ? key : nil;
}

@end
