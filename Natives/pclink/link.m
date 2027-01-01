#import "link_client.h"
#import <CommonCrypto/CommonCrypto.h>
#import <ImageIO/ImageIO.h>
#import <Security/Security.h>
#import <arpa/inet.h>
#import <errno.h>
#import <fcntl.h>
#import <libkern/OSByteOrder.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <netdb.h>
#import <poll.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <pthread.h>

enum { POINT = 65, NONCE = 32, IDENTITY = 16, TAG = 16, MAGIC = 8, MOST = 4 << 20, CHUNK = 256 << 10 };
static const char magic[] = "CRYSPC01";

static NSData *HMAC(NSData *key, NSData *what) {
    NSMutableData *out = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, key.bytes, key.length, what.bytes, what.length, out.mutableBytes);
    return out;
}

static NSData *Hash(NSData *what) {
    NSMutableData *out = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(what.bytes, (CC_LONG) what.length, out.mutableBytes);
    return out;
}

static BOOL Same(const uint8_t *a, const uint8_t *b, size_t length) {
    uint8_t different = 0;
    for (size_t i = 0; i < length; i++) different |= a[i] ^ b[i];
    return !different;
}

#pragma mark - A connection

@implementation CrystallLinkPeer {
    int _socket;
    pthread_mutex_t _sending;
    NSData *_sendKey, *_receiveKey, *_sendMac, *_receiveMac;
    uint64_t _sent, _received;
    NSMutableData *_out, *_in;
    @public NSData *_pairKey, *_with;
    NSString *_code;
    BOOL _pairing, _back, _foreign; // foreign: a message made with another key arrived
}

- (instancetype)initWithSocket:(int)socket {
    self = [super init];
    _socket = socket;
    pthread_mutex_init(&_sending, NULL);
    _out = [NSMutableData new];
    _in = [NSMutableData new];
    int on = 1;
    setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
    setsockopt(socket, IPPROTO_TCP, TCP_NODELAY, &on, sizeof(on));
    setsockopt(socket, SOL_SOCKET, SO_KEEPALIVE, &on, sizeof(on));
    [self patience:10];
    struct timeval limit = {15, 0};
    setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof(limit));
    return self;
}

- (void)dealloc {
    close(_socket);
    pthread_mutex_destroy(&_sending);
}

// How long to wait for a message; 0: as long as it takes
- (void)patience:(int)seconds {
    struct timeval limit = {seconds, 0};
    setsockopt(_socket, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
}

- (int)socket { return _socket; }
- (void)close { shutdown(_socket, SHUT_RDWR); }

- (BOOL)gone {
    struct pollfd p = {.fd = _socket, .events = POLLIN};
    char c;
    return poll(&p, 1, 0) > 0 && recv(_socket, &c, 1, MSG_PEEK | MSG_DONTWAIT) <= 0;
}

- (BOOL)write:(const void *)bytes length:(size_t)length {
    for (size_t at = 0; at < length;) {
        ssize_t n = send(_socket, (const char *) bytes + at, length - at, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        at += (size_t) n;
    }
    return YES;
}

- (BOOL)read:(void *)bytes length:(size_t)length {
    for (size_t at = 0; at < length;) {
        ssize_t n = recv(_socket, (char *) bytes + at, length - at, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        at += (size_t) n;
    }
    return YES;
}

- (BOOL)greet:(id<CrystallLinkHome>)home {
    uint8_t first[MAGIC + 1 + IDENTITY + POINT + NONCE];
    if (![self read:first length:sizeof(first)] || memcmp(first, magic, MAGIC)) return NO;
    // 0: paired, 1: wants to pair, 2: a guest with the code, 3: one that was in already
    uint8_t mode = first[MAGIC];
    if (mode > 3 || (self.far && mode < 2)) return NO;
    _pairing = mode == 1;
    _guest = mode >= 2;
    _back = mode == 3;
    _identity = [NSData dataWithBytes:first + MAGIC + 1 length:IDENTITY];
    NSData *known = _pairing ? nil : _guest ? [home.invite keyFor:_identity back:_back] : [home.known keyFor:_identity];
    if (known.length != 32) known = nil;
    if (_guest) _with = known;

    NSDictionary *kind = @{(id) kSecAttrKeyType: (id) kSecAttrKeyTypeECSECPrimeRandom, (id) kSecAttrKeySizeInBits: @256};
    NSMutableDictionary *how = [kind mutableCopy];
    how[(id) kSecPrivateKeyAttrs] = @{(id) kSecAttrIsPermanent: @NO};
    SecKeyRef mine = SecKeyCreateRandomKey((__bridge CFDictionaryRef) how, NULL);
    SecKeyRef open = mine ? SecKeyCopyPublicKey(mine) : NULL;
    NSData *point = open ? CFBridgingRelease(SecKeyCopyExternalRepresentation(open, NULL)) : nil;
    if (open) CFRelease(open);
    NSMutableDictionary *theirs = [kind mutableCopy];
    theirs[(id) kSecAttrKeyClass] = (id) kSecAttrKeyClassPublic;
    SecKeyRef other = SecKeyCreateWithData((__bridge CFDataRef) [NSData dataWithBytes:first + MAGIC + 1 + IDENTITY length:POINT], (__bridge CFDictionaryRef) theirs, NULL);
    NSData *shared = mine && other ? CFBridgingRelease(SecKeyCopyKeyExchangeResult(mine, kSecKeyAlgorithmECDHKeyExchangeStandard, other, (__bridge CFDictionaryRef) @{}, NULL)) : nil;
    if (mine) CFRelease(mine);
    if (other) CFRelease(other);
    if (point.length != POINT || shared.length != 32) return NO;

    uint8_t nonce[NONCE], theirNonce[NONCE], status = _guest ? (known ? 0 : 2) : !home.ownDevices || (!_pairing && !known);
    if (SecRandomCopyBytes(kSecRandomDefault, NONCE, nonce) != errSecSuccess) return NO;
    NSData *me = [home ownIdentity];
    if (me.length != IDENTITY) return NO;
    NSMutableData *answer = [NSMutableData dataWithBytes:magic length:MAGIC];
    [answer appendBytes:&status length:1];
    [answer appendData:me];
    [answer appendData:point];
    [answer appendBytes:nonce length:NONCE];
    if (![self write:answer.bytes length:answer.length] || status) return NO;
    NSMutableData *transcript = [NSMutableData dataWithBytes:first length:sizeof(first)];
    [transcript appendData:answer];
    if (_pairing) {
        // The number it had decided on before it saw ours
        if (![self read:theirNonce length:NONCE]) return NO;
        if (!Same(Hash([NSData dataWithBytes:theirNonce length:NONCE]).bytes, first + sizeof(first) - NONCE, NONCE)) return NO;
        [transcript appendBytes:theirNonce length:NONCE];
    }
    [self keysFrom:shared transcript:transcript known:known pc:NO];
    return YES;
}

- (void)keysFrom:(NSData *)shared transcript:(NSData *)transcript known:(NSData *)known pc:(BOOL)pc {
    NSMutableData *all = [shared mutableCopy];
    [all appendData:Hash(transcript)];
    NSData *root = HMAC(known ?: [NSMutableData dataWithLength:32], all);
    NSData *(^derive)(const char *) = ^(const char *what) { return HMAC(root, [NSData dataWithBytes:what length:strlen(what)]); };
    _sendKey = derive(pc ? "pc enc" : "pad enc");
    _sendMac = derive(pc ? "pc mac" : "pad mac");
    _receiveKey = derive(pc ? "pad enc" : "pc enc");
    _receiveMac = derive(pc ? "pad mac" : "pc mac");
    _pairKey = derive("pair key");
    uint64_t number;
    memcpy(&number, derive("code").bytes, 8);
    _code = [NSString stringWithFormat:@"%06llu", OSSwapBigToHostInt64(number) % 1000000];
}

- (NSString *)code { return _code; }
- (NSData *)pairKey { return _pairKey; }

// A socket that is connected within five seconds, or -1
static int Reach(NSString *address, uint16_t port) {
    struct addrinfo wish = {.ai_family = AF_UNSPEC, .ai_socktype = SOCK_STREAM, .ai_flags = AI_NUMERICHOST}, *found = NULL;
    if (getaddrinfo(address.UTF8String, [NSString stringWithFormat:@"%d", port].UTF8String, &wish, &found) != 0) return -1;
    int s = socket(found->ai_family, SOCK_STREAM, 0);
    if (s >= 0) {
        int flags = fcntl(s, F_GETFL), error = 0;
        socklen_t size = sizeof(error);
        fcntl(s, F_SETFL, flags | O_NONBLOCK);
        struct pollfd p = {.fd = s, .events = POLLOUT};
        BOOL there = connect(s, found->ai_addr, found->ai_addrlen) == 0
            || (errno == EINPROGRESS && poll(&p, 1, 5000) == 1 && getsockopt(s, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && !error);
        if (there) fcntl(s, F_SETFL, flags);
        else {
            close(s);
            s = -1;
        }
    }
    freeaddrinfo(found);
    return s;
}

+ (instancetype)connectTo:(NSString *)address port:(uint16_t)port identity:(NSData *)me key:(NSData *(^)(NSData *))key problem:(CrystallLinkProblem *)problem {
    CrystallLinkProblem ignored;
    if (!problem) problem = &ignored;
    *problem = CrystallLinkUnreachable;
    int s = me.length == IDENTITY ? Reach(address, port) : -1;
    if (s < 0) return nil;
    CrystallLinkPeer *peer = [[self alloc] initWithSocket:s];
    *problem = [peer introduce:me key:key mode:key ? 0 : 1];
    return *problem == CrystallLinkFine ? peer : nil;
}

+ (instancetype)visit:(NSString *)address port:(uint16_t)port identity:(NSData *)me back:(BOOL)back key:(NSData *(^)(NSData *))key problem:(CrystallLinkProblem *)problem {
    CrystallLinkProblem ignored;
    if (!problem) problem = &ignored;
    *problem = CrystallLinkUnreachable;
    int s = me.length == IDENTITY ? Reach(address, port) : -1;
    if (s < 0) return nil;
    CrystallLinkPeer *peer = [[self alloc] initWithSocket:s];
    *problem = [peer introduce:me key:key mode:back ? 3 : 2];
    return *problem == CrystallLinkFine ? peer : nil;
}

+ (instancetype)over:(int)socket identity:(NSData *)me mode:(uint8_t)mode key:(NSData *(^)(NSData *))key problem:(CrystallLinkProblem *)problem {
    CrystallLinkProblem ignored;
    if (!problem) problem = &ignored;
    *problem = CrystallLinkUnreachable;
    if (socket < 0) return nil;
    CrystallLinkPeer *peer = [[self alloc] initWithSocket:socket];
    peer.far = YES;
    *problem = me.length == IDENTITY ? [peer introduce:me key:key mode:mode] : CrystallLinkUnreachable;
    return *problem == CrystallLinkFine ? peer : nil;
}

- (CrystallLinkProblem)introduce:(NSData *)me key:(NSData *(^)(NSData *))key mode:(uint8_t)mode {
    _pairing = mode == 1;
    NSDictionary *kind = @{(id) kSecAttrKeyType: (id) kSecAttrKeyTypeECSECPrimeRandom, (id) kSecAttrKeySizeInBits: @256};
    NSMutableDictionary *how = [kind mutableCopy];
    how[(id) kSecPrivateKeyAttrs] = @{(id) kSecAttrIsPermanent: @NO};
    SecKeyRef mine = SecKeyCreateRandomKey((__bridge CFDictionaryRef) how, NULL);
    SecKeyRef open = mine ? SecKeyCopyPublicKey(mine) : NULL;
    NSData *point = open ? CFBridgingRelease(SecKeyCopyExternalRepresentation(open, NULL)) : nil;
    if (open) CFRelease(open);
    NSMutableData *nonce = [NSMutableData dataWithLength:NONCE];
    uint8_t answer[MAGIC + 1 + IDENTITY + POINT + NONCE];
    NSMutableData *first = [NSMutableData dataWithBytes:magic length:MAGIC];
    NSData *shared = nil;
    CrystallLinkProblem problem = CrystallLinkUnreachable;
    if (point.length == POINT && SecRandomCopyBytes(kSecRandomDefault, NONCE, nonce.mutableBytes) == errSecSuccess) {
        [first appendBytes:&mode length:1];
        [first appendData:me];
        [first appendData:point];
        // While pairing only a promise: the number itself follows the other side's
        [first appendData:_pairing ? Hash(nonce) : nonce];
        if ([self write:first.bytes length:first.length] && [self read:answer length:sizeof(answer)] && !memcmp(answer, magic, MAGIC)) {
            // A Crystall from before invitations says 1 to a guest as well
            if (answer[MAGIC]) problem = answer[MAGIC] > 2 ? CrystallLinkUnreachable : mode >= 2 ? CrystallLinkNoInvite : CrystallLinkNotPaired;
            else if (!_pairing || [self write:nonce.bytes length:NONCE]) {
                NSMutableDictionary *theirs = [kind mutableCopy];
                theirs[(id) kSecAttrKeyClass] = (id) kSecAttrKeyClassPublic;
                SecKeyRef other = SecKeyCreateWithData((__bridge CFDataRef) [NSData dataWithBytes:answer + MAGIC + 1 + IDENTITY length:POINT], (__bridge CFDictionaryRef) theirs, NULL);
                if (other) {
                    shared = CFBridgingRelease(SecKeyCopyKeyExchangeResult(mine, kSecKeyAlgorithmECDHKeyExchangeStandard, other, (__bridge CFDictionaryRef) @{}, NULL));
                    CFRelease(other);
                }
            }
        }
    }
    if (mine) CFRelease(mine);
    if (shared.length != 32) return problem;
    _identity = [NSData dataWithBytes:answer + MAGIC + 1 length:IDENTITY];
    NSData *known = key ? key(_identity) : nil;
    if (key && known.length != 32) return mode >= 2 ? CrystallLinkNoInvite : CrystallLinkNotPaired;
    NSMutableData *transcript = first;
    [transcript appendBytes:answer length:sizeof(answer)];
    if (_pairing) [transcript appendData:nonce];
    [self keysFrom:shared transcript:transcript known:known pc:YES];
    // The other player may take a while to type
    [self patience:_pairing ? 150 : 15];
    return CrystallLinkFine;
}

- (BOOL)send:(uint8_t)kind bytes:(const void *)bytes length:(size_t)length {
    if (length >= MOST) return NO;
    size_t padded = ((length + 1) / 16 + 1) * 16, body = 16 + padded + TAG;
    pthread_mutex_lock(&_sending);
    // 8 bytes for the counter (checked, not sent), then length, IV, text, tag. The length goes where the counter ends
    // once the tag is made. The plain text is laid at the back and encrypted to the front of it.
    if (_out.length < 8 + body + length + 32) _out.length = 8 + body + length + 32;
    uint8_t *out = _out.mutableBytes, *plain = out + 8 + body;
    plain[0] = kind;
    if (length) memcpy(plain + 1, bytes, length);
    OSWriteBigInt64(out, 0, _sent++);
    size_t made = 0;
    BOOL good = SecRandomCopyBytes(kSecRandomDefault, 16, out + 8) == errSecSuccess
        && CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding, _sendKey.bytes, 32, out + 8, plain, length + 1, out + 24, padded, &made) == kCCSuccess && made == padded;
    if (good) {
        uint8_t tag[CC_SHA256_DIGEST_LENGTH];
        CCHmac(kCCHmacAlgSHA256, _sendMac.bytes, 32, out, 24 + padded, tag);
        memcpy(out + 24 + padded, tag, TAG);
        OSWriteBigInt32(out, 4, (uint32_t) body);
        good = [self write:out + 4 length:4 + body];
    }
    pthread_mutex_unlock(&_sending);
    if (!good) [self close];
    return good;
}

- (BOOL)sendJSON:(id)object {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    return data && [self send:LINK_JSON bytes:data.bytes length:data.length];
}

- (BOOL)sendError:(NSString *)text {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    return [self send:LINK_ERROR bytes:data.bytes length:data.length];
}

- (NSData *)receive {
    uint32_t big;
    if (![self read:&big length:4]) return nil;
    size_t length = OSSwapBigToHostInt32(big);
    if (length < 16 + 16 + TAG || length > MOST + 64 || (length - 16 - TAG) % 16) return nil;
    size_t cipher = length - 16 - TAG;
    if (_in.length < 8 + length) _in.length = 8 + length;
    uint8_t *in = _in.mutableBytes, tag[CC_SHA256_DIGEST_LENGTH];
    OSWriteBigInt64(in, 0, _received++);
    if (![self read:in + 8 length:length]) return nil;
    CCHmac(kCCHmacAlgSHA256, _receiveMac.bytes, 32, in, 24 + cipher, tag);
    if (!Same(tag, in + 24 + cipher, TAG)) {
        _foreign = YES;
        return nil;
    }
    NSMutableData *plain = [NSMutableData dataWithLength:cipher];
    size_t made = 0;
    if (CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding, _receiveKey.bytes, 32, in + 8, in + 24, cipher, plain.mutableBytes, cipher, &made) != kCCSuccess || !made) return nil;
    plain.length = made;
    return plain;
}

@end

#pragma mark - The server

@implementation CrystallLink {
    id<CrystallLinkHome> _home;
    int _listener;
    atomic_int _count, _far, _asking;
    NSHashTable<CrystallLinkPeer *> *_peers;
}

- (instancetype)initWithHome:(id<CrystallLinkHome>)home {
    self = [super init];
    _home = home;
    _listener = -1;
    _peers = [NSHashTable weakObjectsHashTable];
    return self;
}

- (uint16_t)startOnPort:(uint16_t)port {
    @synchronized (self) {
        if (_listener >= 0) return 0;
        int s = -1;
        for (int attempt = 0; attempt < 2; attempt++) {
            s = socket(AF_INET, SOCK_STREAM, 0);
            if (s < 0) return 0;
            int on = 1;
            setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
            setsockopt(s, SOL_SOCKET, SO_REUSEPORT, &on, sizeof(on)); // one that was just stopped may still be closing
            struct sockaddr_in at = {.sin_len = sizeof(at), .sin_family = AF_INET, .sin_port = htons(attempt ? 0 : port), .sin_addr.s_addr = INADDR_ANY};
            if (bind(s, (struct sockaddr *) &at, sizeof(at)) == 0 && listen(s, 8) == 0) break;
            close(s);
            s = -1;
        }
        if (s < 0) return 0;
        struct sockaddr_in at;
        socklen_t size = sizeof(at);
        getsockname(s, (struct sockaddr *) &at, &size);
        _listener = s;
        [NSThread detachNewThreadWithBlock:^{ [self accept:s]; }];
        return ntohs(at.sin_port);
    }
}

- (void)stop {
    @synchronized (self) {
        // The thread closes it
        if (_listener >= 0) shutdown(_listener, SHUT_RDWR), _listener = -1;
        for (CrystallLinkPeer *peer in _peers) [peer close];
    }
}

- (void)cut:(NSData *)identity {
    @synchronized (self) { for (CrystallLinkPeer *peer in _peers) if (!peer.guest && [peer.identity isEqualToData:identity]) [peer close]; }
}

- (void)cutGuests:(BOOL)guests {
    @synchronized (self) { for (CrystallLinkPeer *peer in _peers) if (peer.guest == guests) [peer close]; }
}

- (void)kick:(NSData *)identity {
    if ([_home.invite knows:identity]) [_home.invite remove:identity];
    NSMutableArray<CrystallLinkPeer *> *gone = [NSMutableArray new];
    @synchronized (self) { for (CrystallLinkPeer *peer in _peers) if ([peer.identity isEqualToData:identity] && (peer.guest || peer.watches)) [gone addObject:peer]; }
    for (CrystallLinkPeer *peer in gone) {
        // The word may wait for a network that takes nothing: the end does not
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            [peer sendError:@"The player has ended this stream for you."];
            [peer close];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [peer close]; });
    }
}

- (NSArray<NSDictionary *> *)viewers {
    NSMutableDictionary<NSString *, NSMutableDictionary *> *all = [NSMutableDictionary new];
    NSMutableArray *order = [NSMutableArray new];
    @synchronized (self) {
        for (CrystallLinkPeer *peer in _peers) {
            // A guest has several connections: one that asks and one with the game
            if (!peer.name || (!peer.guest && !peer.watches)) continue;
            NSMutableString *text = [NSMutableString new];
            for (NSUInteger i = 0; i < peer.identity.length; i++) [text appendFormat:@"%02x", ((const uint8_t *) peer.identity.bytes)[i]];
            NSString *key = [text stringByAppendingString:peer.guest ? @"g" : @"o"];
            NSMutableDictionary *one = all[key];
            if (!one) {
                one = all[key] = [@{@"id": text, @"name": peer.name, @"guest": peer.guest ? @YES : @NO} mutableCopy];
                [order addObject:one];
            }
            if (peer.watches) one[@"since"] = peer.watches;
        }
    }
    [order sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES], [NSSortDescriptor sortDescriptorWithKey:@"id" ascending:YES]]];
    return order;
}

- (void)accept:(int)listener {
    pthread_setname_np("Crystall PC link");
    while (YES) {
        // Not every system wakes accept() after a shutdown: look now and then
        struct pollfd p = {.fd = listener, .events = POLLIN};
        poll(&p, 1, 500);
        @synchronized (self) { if (_listener != listener) break; }
        if (!(p.revents & POLLIN)) {
            if (p.revents) break;
            continue;
        }
        int s = accept(listener, NULL, NULL);
        if (s < 0) {
            if (errno == EINTR || errno == ECONNABORTED || errno == EAGAIN) continue;
            break;
        }
        if (_count >= 12) {
            close(s);
            continue;
        }
        _count++;
        [NSThread detachNewThreadWithBlock:^{
            [self meet:s far:NO listener:listener];
            self->_count--;
        }];
    }
    close(listener);
    @synchronized (self) { if (_listener == listener) _listener = -1; }
}

// Counted apart: however many call from the internet, there is room for the own devices
- (void)take:(int)socket {
    int listener;
    @synchronized (self) { listener = _listener; }
    if (listener < 0 || _far >= 2 * CrystallLinkGuests + 2) {
        close(socket);
        return;
    }
    _far++;
    [NSThread detachNewThreadWithBlock:^{
        [self meet:socket far:YES listener:listener];
        self->_far--;
    }];
}

- (void)meet:(int)socket far:(BOOL)far listener:(int)listener { @autoreleasepool {
    CrystallLinkPeer *peer = [[CrystallLinkPeer alloc] initWithSocket:socket];
    peer.far = far;
    BOOL over;
    @synchronized (self) {
        [_peers addObject:peer];
        over = _listener != listener;
    }
    if (!over && [peer greet:_home]) {
        if (peer.guest) [self serveGuest:peer];
        else [self serve:peer];
    }
    [peer close];
    @synchronized (self) { [_peers removeObject:peer]; }
    if (peer.name) [_home viewersChanged];
} }

- (void)serve:(CrystallLinkPeer *)peer {
    if (peer->_pairing) {
        [self pair:peer];
        return;
    }
    BOOL more = YES;
    while (more) { @autoreleasepool {
        // An open window on the PC asks every few seconds
        [peer patience:60];
        NSData *message = [peer receive];
        if (!message || *(const uint8_t *) message.bytes != LINK_JSON) return;
        NSDictionary *ask = [NSJSONSerialization JSONObjectWithData:[message subdataWithRange:NSMakeRange(1, message.length - 1)] options:0 error:nil];
        if (![ask isKindOfClass:NSDictionary.class]) return;
        // Removed, blocked or over since it connected
        if (!_home.ownDevices || ![_home.known keyFor:peer.identity]) return;
        more = [self answer:ask to:peer];
    } }
}

// Whoever has the invitation's code. Everything a guest can ask for is here: what runs, and to see it. Nothing of the
// own devices' part below is ever reached from here
- (void)serveGuest:(CrystallLinkPeer *)peer {
    [peer patience:15];
    NSData *message = [peer receive];
    if (!message) {
        // Another key than ours, so another code. The next try takes a while, and too many end it for everybody new.
        // Nothing was said here that would help with guessing
        if (!peer->_foreign) return;
        if (!peer->_back) [_home.invite wrong];
        sleep(2);
        return;
    }
    // Encrypted with the right key: this one has the code
    BOOL full = NO, in = NO;
    while (message) { @autoreleasepool {
        NSDictionary *ask = *(const uint8_t *) message.bytes == LINK_JSON
            ? [NSJSONSerialization JSONObjectWithData:[message subdataWithRange:NSMakeRange(1, message.length - 1)] options:0 error:nil] : nil;
        if (![ask isKindOfClass:NSDictionary.class]) return;
        NSString *what = [self text:ask[@"do"]];
        if (!in) {
            if (![what isEqualToString:@"hello"]) return;
            NSMutableSet *others = [NSMutableSet new];
            @synchronized (self) {
                for (CrystallLinkPeer *other in _peers) if (other.guest && other.name && ![other.identity isEqualToData:peer.identity]) [others addObject:other.identity];
                full = others.count >= CrystallLinkGuests;
                if (!full) peer.name = [self nameFrom:ask[@"name"]];
            }
            if (full) {
                [peer sendError:@"Too many people are watching already."];
                return;
            }
            if (!peer->_back && ![_home.invite letIn:peer.identity key:peer->_pairKey with:peer->_with]) return;
            in = YES;
            [_home viewersChanged];
        }
        // Removed since then, or nobody is invited any more
        if (![_home.invite knows:peer.identity]) return;
        if ([what isEqualToString:@"hello"]) {
            if (![peer sendJSON:@{}]) return;
        } else if ([what isEqualToString:@"state"]) {
            NSDictionary *state = [_home state];
            NSMutableDictionary *some = [NSMutableDictionary new];
            for (NSString *key in @[@"name", @"game", @"java", @"streamable"]) if (state[key]) some[key] = state[key];
            if (![peer sendJSON:some]) return;
        } else if ([what isEqualToString:@"stream"]) {
            NSString *problem = [_home stream:ask to:peer];
            if (problem) [peer sendError:problem];
            else [peer send:LINK_END bytes:NULL length:0];
            return;
        } else {
            [peer sendError:@"Guests can only watch."];
            return;
        }
        [peer patience:60];
        message = [peer receive];
    } }
}

// What somebody calls themselves is shown to the player: short, and nothing that is not seen
- (NSString *)nameFrom:(id)value {
    NSString *name = [[[self text:value] ?: @"" componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@""];
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (name.length > 40) name = [name substringWithRange:[name rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 40)]];
    return name.length ? name : @"?";
}

- (void)pair:(CrystallLinkPeer *)peer {
    NSData *message = [peer receive];
    if (message.length < 2) return;
    NSDictionary *ask = [NSJSONSerialization JSONObjectWithData:[message subdataWithRange:NSMakeRange(1, message.length - 1)] options:0 error:nil];
    NSString *name = [ask isKindOfClass:NSDictionary.class] ? [self text:ask[@"name"]] : nil;
    if (!name.length) return;
    if (name.length > 40) name = [name substringToIndex:40];
    if ([_home.known isBlocked:peer.identity]) {
        [peer sendError:@"This iPad has blocked your PC."];
        return;
    }
    // Right after a wrong code the next one waits a moment (below) instead of being sent away
    int none = 0;
    for (int i = 0; !atomic_compare_exchange_strong(&_asking, &none, 1); i++, none = 0) {
        if (i < 80 && ![peer gone]) {
            usleep(50000);
            continue;
        }
        [peer sendError:@"The iPad is asking for another code right now. Try again in a moment."];
        return;
    }
    NSString *typed = [_home codeForPC:name gone:^{ return [peer gone]; }];
    BOOL right = [typed isEqualToString:peer->_code];
    if (right) [_home.known remember:peer.identity name:name key:peer->_pairKey];
    if (right) [peer sendJSON:@{}];
    else [peer sendError:typed ? @"The code was not right. Try again with the new one." : @"The iPad did not allow it."];
    // One guess every few seconds
    if (!right) sleep(typed ? 1 : 3);
    _asking = 0;
}

#pragma mark Files

- (NSString *)text:(id)value { return [value isKindOfClass:NSString.class] ? value : nil; }

static BOOL Safe(NSString *name) {
    return name.length && name.length < 250 && ![name isEqualToString:@"."] && ![name isEqualToString:@".."] && ![name hasPrefix:@".crystall-in"]
        && [name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\"]].location == NSNotFound
        && [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

// What a PC may see of a version: these folders and nothing else
static NSString *FolderOf(NSString *kind) {
    return @{@"world": @"saves", @"shot": @"screenshots", @"mods": @"mods", @"resourcepacks": @"resourcepacks", @"shaderpacks": @"shaderpacks"}[kind ?: @""];
}

static BOOL IsShot(NSString *name) { return [@[@"png", @"jpg", @"jpeg"] containsObject:name.pathExtension.lowercaseString]; }

- (NSDictionary *)version:(NSString *)key {
    for (NSDictionary *version in [_home versions]) if ([version[@"key"] isEqual:key]) return version;
    return nil;
}

// Files in a folder, without links and without the lock a running game holds: {path from there: size}
static NSDictionary<NSString *, NSNumber *> *FilesIn(NSString *folder) {
    NSMutableDictionary *out = [NSMutableDictionary new];
    NSDirectoryEnumerator *all = [NSFileManager.defaultManager enumeratorAtPath:folder];
    for (NSString *path in all) {
        if (![all.fileAttributes.fileType isEqual:NSFileTypeRegular] || [path.lastPathComponent isEqualToString:@"session.lock"]) continue;
        out[path] = @(all.fileAttributes.fileSize);
    }
    return out;
}

static NSArray<NSString *> *Names(NSString *folder) {
    NSMutableArray *names = [NSMutableArray new];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]) if (![name hasPrefix:@"."]) [names addObject:name];
    return [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSDictionary *About(NSString *path) { return [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil]; }
static NSNumber *When(NSDictionary *about) { return @((long long) about.fileModificationDate.timeIntervalSince1970); }

- (NSArray *)worldsIn:(NSString *)home {
    NSString *saves = [home stringByAppendingPathComponent:@"saves"];
    NSMutableArray *worlds = [NSMutableArray new];
    for (NSString *name in Names(saves)) { @autoreleasepool {
        NSString *path = [saves stringByAppendingPathComponent:name];
        NSDictionary *level = About([path stringByAppendingPathComponent:@"level.dat"]);
        if (!level) continue;
        unsigned long long size = 0;
        for (NSNumber *one in FilesIn(path).allValues) size += one.unsignedLongLongValue;
        [worlds addObject:@{@"folder": name, @"name": name, @"date": When(level), @"size": @(size)}];
    } }
    return worlds;
}

// NO: this connection is used up
- (BOOL)answer:(NSDictionary *)ask to:(CrystallLinkPeer *)peer {
    NSString *what = [self text:ask[@"do"]], *kind = [self text:ask[@"kind"]], *file = [self text:ask[@"file"]] ?: @"";
    if ([what isEqualToString:@"hello"]) {
        [_home.known saw:peer.identity];
        return [peer sendJSON:@{}];
    }
    if ([what isEqualToString:@"log"]) {
        NSData *log = [_home logBefore:[ask[@"before"] isKindOfClass:NSNumber.class] && [ask[@"before"] boolValue]];
        return [peer send:LINK_BYTES bytes:log.bytes length:log.length];
    }
    if ([what isEqualToString:@"pcs"]) {
        NSMutableArray *list = [NSMutableArray new];
        for (NSDictionary *one in _home.known.list) {
            NSData *identity = CrystallLinkIdentity(one[@"id"]);
            BOOL on = NO;
            @synchronized (self) { for (CrystallLinkPeer *other in _peers) on |= !other.guest && [other.identity isEqualToData:identity]; }
            NSMutableDictionary *pc = [one mutableCopy];
            pc[@"me"] = [identity isEqualToData:peer.identity] ? @YES : @NO;
            pc[@"on"] = on && ![one[@"blocked"] boolValue] ? @YES : @NO;
            [list addObject:pc];
        }
        return [peer sendJSON:@{@"day": _home.known.day ? @YES : @NO, @"pcs": list}];
    }
    if ([what isEqualToString:@"forget"] || [what isEqualToString:@"block"] || [what isEqualToString:@"unblock"]) {
        // Without an id: the PC that asks
        NSData *identity = ask[@"id"] ? CrystallLinkIdentity(ask[@"id"]) : peer.identity;
        BOOL block = [what isEqualToString:@"block"];
        if (!identity) return [peer sendError:@"This PC is not known."];
        if (block && [identity isEqualToData:peer.identity]) return [peer sendError:@"A PC cannot block itself."];
        if ([what isEqualToString:@"unblock"]) [_home.known unblock:identity];
        else [_home.known forget:identity block:block];
        BOOL sent = [peer sendJSON:@{}];
        if (![what isEqualToString:@"unblock"]) [self cut:identity];
        return sent;
    }
    if ([what isEqualToString:@"day"]) {
        _home.known.day = [ask[@"on"] isKindOfClass:NSNumber.class] && [ask[@"on"] boolValue];
        return [peer sendJSON:@{}];
    }
    if ([what isEqualToString:@"state"]) return [peer sendJSON:[_home state]];
    if ([what isEqualToString:@"library"]) {
        NSMutableArray *versions = [NSMutableArray new];
        for (NSDictionary *version in [_home versions]) {
            NSString *path = version[@"path"];
            NSUInteger worlds = 0;
            for (NSString *name in Names([path stringByAppendingPathComponent:@"saves"]))
                worlds += [NSFileManager.defaultManager fileExistsAtPath:[NSString pathWithComponents:@[path, @"saves", name, @"level.dat"]]];
            [versions addObject:@{@"key": version[@"key"], @"name": version[@"name"], @"version": version[@"version"], @"folder": path.lastPathComponent,
                                  @"worlds": @(worlds), @"mods": @(Names([path stringByAppendingPathComponent:@"mods"]).count)}];
        }
        return [peer sendJSON:@{@"instances": versions, @"games": [_home games]}];
    }
    if ([what isEqualToString:@"play"]) {
        NSString *key = [self text:ask[@"instance"]], *world = [self text:ask[@"world"]];
        if (!ask[@"game"] && ![self version:key]) return [peer sendError:@"This version is not on the iPad any more."];
        if (world && !Safe(world)) return [peer sendError:@"This name is not allowed."];
        NSString *problem = [_home play:ask];
        return problem ? [peer sendError:problem] : [peer sendJSON:@{}];
    }
    if ([what isEqualToString:@"benchmark"]) {
        id answer = [_home benchmark:ask];
        return [answer isKindOfClass:NSDictionary.class] ? [peer sendJSON:answer] : [peer sendError:answer];
    }
    if ([what isEqualToString:@"stream"]) {
        for (NSDictionary *one in _home.known.list) if ([CrystallLinkIdentity(one[@"id"]) isEqualToData:peer.identity]) peer.name = one[@"name"];
        NSString *problem = [_home stream:ask to:peer];
        if (problem) [peer sendError:problem];
        else [peer send:LINK_END bytes:NULL length:0];
        return NO;
    }
    if ([what isEqualToString:@"shots"]) {
        NSMutableArray *shots = [NSMutableArray new];
        NSMutableSet *seen = [NSMutableSet new]; // versions may share a folder
        for (NSDictionary *version in [_home versions]) {
            NSString *folder = [version[@"path"] stringByAppendingPathComponent:@"screenshots"];
            if ([seen containsObject:folder]) continue;
            [seen addObject:folder];
            for (NSString *name in Names(folder)) {
                NSDictionary *about = IsShot(name) ? About([folder stringByAppendingPathComponent:name]) : nil;
                if ([about.fileType isEqual:NSFileTypeRegular]) [shots addObject:@{@"instance": version[@"key"], @"file": name, @"date": When(about), @"size": @(about.fileSize)}];
            }
        }
        [shots sortUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
        if (shots.count > 500) [shots removeObjectsInRange:NSMakeRange(500, shots.count - 500)];
        return [peer sendJSON:shots];
    }

    // Everything below belongs to a version
    NSString *key = [self text:ask[@"instance"]], *home = [self version:key][@"path"];
    if (!home) return [peer sendError:@"This version is not on the iPad any more."];
    if ([what isEqualToString:@"worlds"]) return [peer sendJSON:[self worldsIn:home]];
    if ([what isEqualToString:@"picture"]) {
        NSData *data = nil;
        double width = [ask[@"width"] isKindOfClass:NSNumber.class] ? MIN(MAX([ask[@"width"] doubleValue], 16), 1024) : 400;
        if ([kind isEqualToString:@"icon"]) data = [_home iconOfVersion:key];
        else if ([kind isEqualToString:@"world"] && Safe(file)) data = [self pictureAt:[NSString pathWithComponents:@[home, @"saves", file, @"icon.png"]] width:width];
        else if ([kind isEqualToString:@"shot"] && Safe(file)) data = [self pictureAt:[NSString pathWithComponents:@[home, @"screenshots", file]] width:width];
        if (data.length >= MOST) data = nil;
        return [peer send:LINK_BYTES bytes:data.bytes length:data.length];
    }
    NSString *folder = FolderOf(kind) ? [home stringByAppendingPathComponent:FolderOf(kind)] : nil;
    if (!folder) return [peer sendError:@"This Crystall cannot do that."];
    if ([what isEqualToString:@"list"]) {
        NSMutableArray *list = [NSMutableArray new];
        BOOL mods = [kind isEqualToString:@"mods"];
        for (NSString *name in Names(folder)) {
            BOOL off = [name hasSuffix:@".disabled"];
            NSString *plain = off ? name.stringByDeletingPathExtension : name;
            if (mods && ![plain.pathExtension.lowercaseString isEqualToString:@"jar"]) continue;
            NSDictionary *about = About([folder stringByAppendingPathComponent:name]);
            [list addObject:@{@"file": plain, @"size": @(about.fileSize), @"on": off ? @NO : @YES}];
        }
        return [peer sendJSON:list];
    }
    if (!Safe(file)) return [peer sendError:@"This name is not allowed."];
    NSString *path = [folder stringByAppendingPathComponent:file], *off = [path stringByAppendingString:@".disabled"];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL world = [kind isEqualToString:@"world"];
    if ([what isEqualToString:@"switch"] && [kind isEqualToString:@"mods"]) {
        BOOL on = [ask[@"on"] isKindOfClass:NSNumber.class] && [ask[@"on"] boolValue];
        NSError *error;
        if (![fm moveItemAtPath:on ? off : path toPath:on ? path : off error:&error]) return [peer sendError:error.localizedDescription];
        return [peer sendJSON:@{}];
    }
    // Worlds are never removed from here
    if ([what isEqualToString:@"remove"] && !world) {
        NSError *error;
        NSString *there = [fm fileExistsAtPath:path] ? path : off;
        if (![fm fileExistsAtPath:there]) return [peer sendError:@"This file is not there any more."];
        if (![fm removeItemAtPath:there error:&error]) return [peer sendError:error.localizedDescription];
        return [peer sendJSON:@{}];
    }
    if ([what isEqualToString:@"get"]) {
        [self send:path name:file whole:world to:peer];
        return NO;
    }
    if ([what isEqualToString:@"put"] && ![kind isEqualToString:@"shot"]) {
        [self take:file into:folder world:world size:ask[@"size"] from:peer];
        return NO;
    }
    return [peer sendError:@"This Crystall cannot do that."];
}

- (NSData *)pictureAt:(NSString *)path width:(double)width {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef) [NSURL fileURLWithPath:path], NULL);
    if (!source) return nil;
    NSDictionary *how = @{(id) kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id) kCGImageSourceThumbnailMaxPixelSize: @(width), (id) kCGImageSourceCreateThumbnailWithTransform: @YES};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef) how);
    CFRelease(source);
    if (!image) return nil;
    NSMutableData *data = [NSMutableData new];
    // Small pictures (a world's icon) stay exact
    BOOL small = CGImageGetWidth(image) <= 128;
    CGImageDestinationRef to = CGImageDestinationCreateWithData((__bridge CFMutableDataRef) data, small ? CFSTR("public.png") : CFSTR("public.jpeg"), 1, NULL);
    if (to) {
        CGImageDestinationAddImage(to, image, (__bridge CFDictionaryRef) @{(id) kCGImageDestinationLossyCompressionQuality: @0.8});
        if (!CGImageDestinationFinalize(to)) data = nil;
        CFRelease(to);
    }
    CGImageRelease(image);
    return data;
}

- (void)send:(NSString *)path name:(NSString *)name whole:(BOOL)folder to:(CrystallLinkPeer *)peer {
    if (![CrystallLink send:path name:name whole:folder head:YES to:peer moved:nil]) return;
    [peer patience:10];
    [peer receive]; // until the PC has it all
}

// head: the size of it all comes first. YES: everything was sent
+ (BOOL)send:(NSString *)path name:(NSString *)name whole:(BOOL)folder head:(BOOL)head to:(CrystallLinkPeer *)peer moved:(void (^)(unsigned long long bytes))moved {
    unsigned long long sent = 0;
    NSDictionary *about = About(path);
    if (![about.fileType isEqual:folder ? NSFileTypeDirectory : NSFileTypeRegular]) {
        [peer sendError:@"This is not there any more."];
        return NO;
    }
    NSDictionary<NSString *, NSNumber *> *files = folder ? FilesIn(path) : @{@"": @(about.fileSize)};
    unsigned long long total = 0;
    for (NSNumber *size in files.allValues) total += size.unsignedLongLongValue;
    if (head && ![peer sendJSON:@{@"path": name, @"size": @(total)}]) return NO;
    NSMutableData *buffer = [NSMutableData dataWithLength:CHUNK];
    for (NSString *one in [files.allKeys sortedArrayUsingSelector:@selector(compare:)]) { @autoreleasepool {
        int fd = open([one.length ? [path stringByAppendingPathComponent:one] : path fileSystemRepresentation], O_RDONLY | O_NOFOLLOW);
        struct stat now;
        if (fd < 0 || fstat(fd, &now) != 0) {
            if (fd >= 0) close(fd);
            // A running game removes files: the rest is still worth having, a single file is not
            if (folder) continue;
            [peer sendError:@"This file cannot be read."];
            return NO;
        }
        long long left = now.st_size;
        BOOL good = [peer sendJSON:@{@"path": one.length ? one : name, @"size": @(left)}];
        while (good && left > 0) {
            ssize_t n = read(fd, buffer.mutableBytes, (size_t) MIN(left, (long long) CHUNK));
            if (n <= 0) {
                [peer sendError:@"A file changed while it was sent. Is the world open? Leave it on the iPad and try again."];
                good = NO;
            } else {
                good = [peer send:LINK_BYTES bytes:buffer.bytes length:(size_t) n];
                left -= n;
                if (moved) moved(sent += (unsigned long long) n);
            }
        }
        close(fd);
        if (!good) return NO;
    } }
    return [peer send:LINK_END bytes:NULL length:0];
}

- (void)take:(NSString *)name into:(NSString *)folder world:(BOOL)world size:(id)size from:(CrystallLinkPeer *)peer {
    NSString *done = nil, *problem = [CrystallLink take:name into:folder world:world size:size ready:YES from:peer done:&done moved:nil];
    if (!problem && !done) return;
    if (problem) [peer sendError:problem];
    else [peer sendJSON:@{@"path": done, @"size": @0}];
    [peer patience:10];
    while ([peer receive]) {} // the PC may still be sending what it had begun
}

// ready: the other side waits for a word before it sends. Returns what went wrong; nil without `done`: the connection broke
+ (NSString *)take:(NSString *)name into:(NSString *)folder world:(BOOL)world size:(id)size ready:(BOOL)ready from:(CrystallLinkPeer *)peer
              done:(NSString **)outName moved:(void (^)(unsigned long long bytes))moved {
    unsigned long long got = 0;
    if (!Safe(name)) return @"This name is not allowed.";
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error;
    NSString *part = [folder stringByAppendingPathComponent:[@".crystall-in-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    if (![fm createDirectoryAtPath:part withIntermediateDirectories:YES attributes:nil error:&error]) {
        return error.localizedDescription ?: @"?";
    }
    NSString *problem = nil;
    unsigned long long free = [[fm attributesOfFileSystemForPath:folder error:nil][NSFileSystemFreeSize] unsignedLongLongValue];
    if ([size isKindOfClass:NSNumber.class] && [size unsignedLongLongValue] + (200ull << 20) > free) problem = @"There is not enough space on the iPad.";
    if (!problem && ready && ![peer sendJSON:@{}]) {
        [fm removeItemAtPath:part error:nil];
        return nil;
    }
    [peer patience:30];
    BOOL over = NO, lost = NO;
    while (!problem && !over && !lost) { @autoreleasepool {
        NSData *message = [peer receive];
        uint8_t kind = message ? *(const uint8_t *) message.bytes : 0;
        if (kind == LINK_END) { over = YES; continue; }
        if (kind == LINK_ERROR) { problem = [[NSString alloc] initWithBytes:(const uint8_t *) message.bytes + 1 length:message.length - 1 encoding:NSUTF8StringEncoding] ?: @"?"; continue; }
        NSDictionary *head = kind == LINK_JSON ? [NSJSONSerialization JSONObjectWithData:[message subdataWithRange:NSMakeRange(1, message.length - 1)] options:0 error:nil] : nil;
        NSString *path = [head isKindOfClass:NSDictionary.class] && [head[@"path"] isKindOfClass:NSString.class] ? head[@"path"] : nil;
        if (!path || ![head[@"size"] isKindOfClass:NSNumber.class]) { lost = YES; continue; }
        for (NSString *piece in [path componentsSeparatedByString:@"/"]) if (!Safe(piece)) problem = @"This name is not allowed.";
        if (problem) continue;
        NSString *to = [part stringByAppendingPathComponent:path];
        [fm createDirectoryAtPath:to.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        int fd = open(to.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0644);
        if (fd < 0) { problem = [NSString stringWithFormat:@"%@: %s", path, strerror(errno)]; continue; }
        long long left = [head[@"size"] longLongValue];
        while (left > 0) { @autoreleasepool {
            NSData *data = [peer receive];
            long long length = (long long) data.length - 1;
            const uint8_t *bytes = data.bytes;
            if (length < 1 || bytes[0] != LINK_BYTES || length > left) { lost = YES; break; }
            for (long long at = 0; at < length;) {
                ssize_t n = write(fd, bytes + 1 + at, (size_t) (length - at));
                if (n <= 0) { problem = @(strerror(errno)); break; }
                at += n;
            }
            if (problem) break;
            left -= length;
            if (moved) moved(got += (unsigned long long) length);
        } }
        close(fd);
    } }
    NSString *done = name;
    if (over && world) {
        if (![fm fileExistsAtPath:[part stringByAppendingPathComponent:@"level.dat"]]) problem = @"There is no level.dat in it, so it is not a Minecraft Java world.";
        // Beside a world of the same name, never over it
        for (int i = 2; [fm fileExistsAtPath:[folder stringByAppendingPathComponent:done]]; i++) done = [NSString stringWithFormat:@"%@ (%d)", name, i];
        if (!problem && ![fm moveItemAtPath:part toPath:[folder stringByAppendingPathComponent:done] error:&error]) problem = error.localizedDescription;
    } else if (over) {
        // A mod in its new version takes the old one's place at once
        if (rename([part stringByAppendingPathComponent:name].fileSystemRepresentation, [folder stringByAppendingPathComponent:name].fileSystemRepresentation) != 0) problem = @(strerror(errno));
    }
    [fm removeItemAtPath:part error:nil];
    if (!lost && !problem) *outName = done;
    return problem;
}

@end
