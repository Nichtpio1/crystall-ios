#import <arpa/inet.h>
#import <QuartzCore/QuartzCore.h>
#import <dns_sd.h>
#import <fcntl.h>
#import <netdb.h>
#import <netinet/tcp.h>
#import <poll.h>
#import <sys/socket.h>
#import "CrystallServers.h"
#import "CrystallShortcuts.h"
#import "PLProfiles.h"
#import "utils.h"

// Implemented in CrystallShortcuts.m
@interface CrystallShortcuts (Servers)
+ (NSArray<NSDictionary *> *)serversForProfile:(NSDictionary *)profile;
@end

static NSString *const CVOwn = @"crystall.servers", *const CVHidden = @"crystall.hiddenServers";
static void (^changedBlock)(void);
static NSMutableDictionary<NSString *, NSDictionary *> *answers; // by address
static NSMutableDictionary<NSString *, NSNumber *> *asked;       // when
static const NSUInteger CVMost = 24;

#pragma mark - Asking a server

static double CVNow(void) { return CACurrentMediaTime(); }

// Waits until the socket can be read or written
static BOOL CVWait(int fd, short what, double until) {
    double left = until - CVNow();
    if (left <= 0) return NO;
    struct pollfd p = {fd, what, 0};
    return poll(&p, 1, (int)(left * 1000) + 1) > 0;
}

static int CVConnect(NSString *host, int port, double until) {
    struct addrinfo hints = {0}, *all = NULL;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host.UTF8String, @(port).stringValue.UTF8String, &hints, &all)) return -1;
    int found = -1;
    for (struct addrinfo *a = all; a && found < 0 && CVNow() < until; a = a->ai_next) {
        int fd = socket(a->ai_family, a->ai_socktype, a->ai_protocol);
        if (fd < 0) continue;
        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
        fcntl(fd, F_SETFL, O_NONBLOCK);
        int error = 0;
        socklen_t size = sizeof(error);
        // Half of the time at most for one address: a phone without IPv6 still gets to the next one
        if (connect(fd, a->ai_addr, a->ai_addrlen) == 0 ||
            (errno == EINPROGRESS && CVWait(fd, POLLOUT, a->ai_next ? MIN(until, CVNow() + 2.5) : until)
                && getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) == 0 && error == 0)) found = fd;
        else close(fd);
    }
    freeaddrinfo(all);
    return found;
}

static BOOL CVSend(int fd, NSData *data, double until) {
    const uint8_t *bytes = data.bytes;
    size_t at = 0;
    while (at < data.length) {
        ssize_t n = send(fd, bytes + at, data.length - at, 0);
        if (n > 0) at += (size_t)n;
        else if (n < 0 && errno == EAGAIN) { if (!CVWait(fd, POLLOUT, until)) return NO; }
        else return NO;
    }
    return YES;
}

static BOOL CVRead(int fd, uint8_t *out, size_t count, double until) {
    size_t at = 0;
    while (at < count) {
        ssize_t n = recv(fd, out + at, count - at, 0);
        if (n > 0) at += (size_t)n;
        else if (n < 0 && errno == EAGAIN) { if (!CVWait(fd, POLLIN, until)) return NO; }
        else return NO;
    }
    return YES;
}

// Minecraft's numbers: seven bits a byte
static void CVPut(NSMutableData *data, uint32_t value) {
    do {
        uint8_t byte = (value & 127) | (value > 127 ? 128 : 0);
        [data appendBytes:&byte length:1];
        value >>= 7;
    } while (value);
}

static int CVGet(int fd, double until) {
    uint32_t value = 0;
    for (int i = 0; i < 5; i++) {
        uint8_t byte;
        if (!CVRead(fd, &byte, 1, until)) return -1;
        value |= (uint32_t)(byte & 127) << (7 * i);
        if (!(byte & 128)) return (int)value;
    }
    return -1;
}

static NSData *CVPacket(NSData *inside) {
    NSMutableData *packet = [NSMutableData new];
    CVPut(packet, (uint32_t)inside.length);
    [packet appendData:inside];
    return packet;
}

static void CVService(DNSServiceRef ref, DNSServiceFlags flags, uint32_t interface, DNSServiceErrorType error, const char *name,
                      uint16_t type, uint16_t class, uint16_t length, const void *data, uint32_t ttl, void *context) {
    NSMutableDictionary *found = (__bridge NSMutableDictionary *)context;
    const uint8_t *b = data;
    if (error || length < 8 || found[@"host"]) return;
    NSMutableArray *parts = [NSMutableArray new];
    for (size_t p = 6; p < length && b[p];) {
        size_t n = b[p];
        if (p + 1 + n > length) return;
        [parts addObject:[[NSString alloc] initWithBytes:b + p + 1 length:n encoding:NSUTF8StringEncoding] ?: @""];
        p += n + 1;
    }
    if (!parts.count) return;
    found[@"host"] = [parts componentsJoinedByString:@"."];
    found[@"port"] = @(b[4] << 8 | b[5]);
}

// Many servers name another address in their domain's _minecraft._tcp entry
static NSDictionary *CVRedirect(NSString *host) {
    NSMutableDictionary *found = [NSMutableDictionary new];
    DNSServiceRef ref = NULL;
    NSString *name = [@"_minecraft._tcp." stringByAppendingString:host];
    if (DNSServiceQueryRecord(&ref, kDNSServiceFlagsReturnIntermediates, 0, name.UTF8String, kDNSServiceType_SRV, kDNSServiceClass_IN,
                              CVService, (__bridge void *)found) != kDNSServiceErr_NoError) return nil;
    if (CVWait(DNSServiceRefSockFD(ref), POLLIN, CVNow() + 2)) DNSServiceProcessResult(ref);
    DNSServiceRefDeallocate(ref);
    return found[@"host"] ? found : nil;
}

// "play.example.org:25566" or "[::1]:25565" into its two parts; port 0 when none was given
static NSString *CVSplit(NSString *address, int *port) {
    *port = 0;
    if ([address hasPrefix:@"["]) {
        NSRange end = [address rangeOfString:@"]"];
        if (end.location == NSNotFound) return address;
        if (address.length > end.location + 2) *port = [address substringFromIndex:end.location + 2].intValue;
        return [address substringWithRange:NSMakeRange(1, end.location - 1)];
    }
    NSArray *parts = [address componentsSeparatedByString:@":"];
    if (parts.count != 2) return address;
    *port = [parts[1] intValue];
    return parts[0];
}

static NSString *CVText(id component, int depth) {
    if (depth > 16) return @"";
    if ([component isKindOfClass:NSString.class]) return component;
    NSMutableString *text = [NSMutableString new];
    if ([component isKindOfClass:NSArray.class]) for (id part in component) [text appendString:CVText(part, depth + 1)];
    if ([component isKindOfClass:NSDictionary.class]) {
        [text appendString:CVText(component[@"text"] ?: component[@"translate"], depth + 1)];
        [text appendString:CVText(component[@"extra"], depth + 1)];
    }
    return text;
}

// Without the game's colour codes
static NSString *CVPlain(NSString *text) {
    return [text stringByReplacingOccurrencesOfString:@"§." withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
}

static NSNumber *CVNumber(id value) {
    return [value isKindOfClass:NSNumber.class] ? @(MAX(0, MIN(99999999, [value longLongValue]))) : @0;
}

// The same question that the multiplayer menu asks; nil when nobody answers
static NSDictionary *CVAsk(NSString *address) {
    int port = 0;
    NSString *host = CVSplit(address, &port), *named = host;
    struct in6_addr number;
    if ((port == 0 || port == 25565) && inet_pton(AF_INET, host.UTF8String, &number) != 1 && inet_pton(AF_INET6, host.UTF8String, &number) != 1) {
        NSDictionary *other = CVRedirect(host);
        if (other) {
            host = other[@"host"];
            port = [other[@"port"] intValue];
        }
    }
    if (port <= 0 || port > 65535) port = 25565;
    double until = CVNow() + 6;
    int fd = CVConnect(host, port, until);
    if (fd < 0) return nil;
    NSDictionary *answer = nil;
    NSMutableData *hello = [NSMutableData new];
    NSData *name = [named dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t id0 = 0, end[2] = {(uint8_t)(port >> 8), (uint8_t)port};
    [hello appendBytes:&id0 length:1];
    CVPut(hello, 767);
    CVPut(hello, (uint32_t)name.length);
    [hello appendData:name];
    [hello appendBytes:end length:2];
    CVPut(hello, 1);
    NSMutableData *all = CVPacket(hello).mutableCopy;
    [all appendData:CVPacket([NSData dataWithBytes:&id0 length:1])];
    if (CVSend(fd, all, until)) {
        int length = CVGet(fd, until), kind = length > 0 ? CVGet(fd, until) : -1, size = kind == 0 ? CVGet(fd, until) : -1;
        if (size > 1 && size <= 2 * 1024 * 1024) {
            NSMutableData *text = [NSMutableData dataWithLength:(NSUInteger)size];
            NSDictionary *json = CVRead(fd, text.mutableBytes, (size_t)size, until) ? [NSJSONSerialization JSONObjectWithData:text options:0 error:nil] : nil;
            if ([json isKindOfClass:NSDictionary.class]) {
                NSMutableDictionary *info = [NSMutableDictionary new];
                NSDictionary *players = [json[@"players"] isKindOfClass:NSDictionary.class] ? json[@"players"] : @{};
                info[@"online"] = CVNumber(players[@"online"]);
                info[@"max"] = CVNumber(players[@"max"]);
                NSMutableArray *words = [NSMutableArray new];
                NSString *line = CVPlain(CVText(json[@"description"], 0));
                for (NSString *word in [line componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) if (word.length) [words addObject:word];
                line = [words componentsJoinedByString:@" "];
                info[@"text"] = line.length > 160 ? [line substringToIndex:[line rangeOfComposedCharacterSequenceAtIndex:160].location] : line;
                NSString *icon = json[@"favicon"];
                if ([icon isKindOfClass:NSString.class] && icon.length < 60000 && [icon rangeOfString:@"^data:image/png;base64,[A-Za-z0-9+/=\\s]+$" options:NSRegularExpressionSearch].location == 0) {
                    info[@"icon"] = [[icon componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@""];
                }
                // How long an answer takes
                uint8_t ping[9] = {1, 0, 0, 0, 0, 0, 0, 0, 7}, back[10];
                double start = CVNow();
                if (CVSend(fd, CVPacket([NSData dataWithBytes:ping length:9]), start + 3) && CVRead(fd, back, 10, start + 3)) info[@"ping"] = @((int)ceil((CVNow() - start) * 1000));
                answer = info;
            }
        }
    }
    close(fd);
    return answer;
}

#pragma mark - The list

@implementation CrystallServers

+ (void (^)(void))changed { return changedBlock; }
+ (void)setChanged:(void (^)(void))changed { changedBlock = [changed copy]; }

// How an address is compared: the usual port does not matter
static NSString *CVKey(NSString *address) {
    NSString *key = address.lowercaseString;
    return [key hasSuffix:@":25565"] ? [key substringToIndex:key.length - 6] : key;
}

static NSArray *CVSaved(NSString *name) {
    NSArray *list = [NSUserDefaults.standardUserDefaults arrayForKey:name];
    return list ?: @[];
}

// {name, address}: the added ones, then those of the instance
+ (NSArray<NSDictionary *> *)servers {
    NSMutableArray *list = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet setWithArray:CVSaved(CVHidden)];
    NSMutableArray *all = [CVSaved(CVOwn) mutableCopy];
    NSDictionary *profile = PLProfiles.current.selectedProfile;
    if (profile) [all addObjectsFromArray:[CrystallShortcuts serversForProfile:profile]];
    NSUInteger own = CVSaved(CVOwn).count, i = 0;
    for (NSDictionary *server in all) {
        BOOL added = i++ < own;
        if (![server isKindOfClass:NSDictionary.class] || ![server[@"address"] isKindOfClass:NSString.class] || ![server[@"name"] isKindOfClass:NSString.class]) continue;
        NSString *key = CVKey(server[@"address"]);
        if ((!added && [seen containsObject:key]) || list.count >= CVMost) continue;
        [seen addObject:key];
        [list addObject:server];
    }
    return list;
}

+ (NSURL *)iconFile:(NSString *)address {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *name = [CVKey(address) stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    return [[caches URLByAppendingPathComponent:@"servers"] URLByAppendingPathComponent:[name stringByAppendingString:@".txt"]];
}

+ (NSString *)iconOf:(NSString *)address {
    NSString *icon = nil;
    @synchronized (self) { icon = answers[CVKey(address)][@"icon"]; }
    if (!icon) icon = [NSString stringWithContentsOfURL:[self iconFile:address] encoding:NSUTF8StringEncoding error:nil];
    return [icon hasPrefix:@"data:image/png;base64,"] ? icon : nil;
}

+ (NSArray<NSDictionary *> *)list {
    NSMutableArray *list = [NSMutableArray new];
    for (NSDictionary *server in [self servers]) {
        NSString *address = server[@"address"];
        NSDictionary *answer;
        @synchronized (self) { answer = answers[CVKey(address)]; }
        NSMutableDictionary *one = [NSMutableDictionary dictionaryWithDictionary:answer ?: @{@"state": @"wait"}];
        NSString *name = CVPlain(server[@"name"]);
        one[@"name"] = name.length ? name : address;
        one[@"address"] = address;
        one[@"icon"] = [self iconOf:address] ?: @"";
        [list addObject:one];
    }
    return list;
}

+ (void)refresh {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        answers = [NSMutableDictionary new];
        asked = [NSMutableDictionary new];
        dispatch_queue_attr_t kind = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_UTILITY, 0);
        queue = dispatch_queue_create("crystall.servers", kind);
    });
    for (NSDictionary *server in [self servers]) {
        NSString *address = server[@"address"], *key = CVKey(address);
        @synchronized (self) {
            if (asked[key] && CVNow() - asked[key].doubleValue < 30) continue;
            asked[key] = @(CVNow());
        }
        dispatch_async(queue, ^{
            NSMutableDictionary *answer = [CVAsk(address) mutableCopy];
            if (answer[@"icon"]) {
                NSURL *file = [self iconFile:address];
                [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                [answer[@"icon"] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }
            if (answer) answer[@"state"] = @"on";
            @synchronized (self) { answers[key] = answer ?: @{@"state": @"off"}; }
            dispatch_async(dispatch_get_main_queue(), ^{ if (changedBlock) changedBlock(); });
        });
    }
}

+ (void)addFrom:(UIViewController *)vc {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:localize(@"crystall.servers.add", nil) message:localize(@"crystall.servers.add_text", nil) preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"play.example.org";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = localize(@"crystall.servers.name", nil); }];
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"Cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAsk = ask;
    [ask addAction:[UIAlertAction actionWithTitle:localize(@"crystall.servers.add", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        NSString *address = [weakAsk.textFields[0].text stringByTrimmingCharactersInSet:space], *name = [weakAsk.textFields[1].text stringByTrimmingCharactersInSet:space];
        // People paste whole links
        NSRange scheme = [address rangeOfString:@"^[a-zA-Z]+://" options:NSRegularExpressionSearch];
        if (scheme.location == 0) address = [address substringFromIndex:scheme.length];
        address = [address componentsSeparatedByString:@"/"].firstObject;
        if (!address.length || address.length > 255 || [address rangeOfCharacterFromSet:space].location != NSNotFound) return;
        NSString *key = CVKey(address);
        NSMutableArray *own = [CVSaved(CVOwn) mutableCopy], *hidden = [CVSaved(CVHidden) mutableCopy];
        [own filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *one, NSDictionary *bindings) { return ![CVKey(one[@"address"]) isEqualToString:key]; }]];
        [own insertObject:@{@"address": address, @"name": name.length ? name : address} atIndex:0];
        [hidden removeObject:key];
        [NSUserDefaults.standardUserDefaults setObject:own forKey:CVOwn];
        [NSUserDefaults.standardUserDefaults setObject:hidden forKey:CVHidden];
        [self refresh];
        if (changedBlock) changedBlock();
    }]];
    [vc presentViewController:ask animated:YES completion:nil];
}

// Off Home; the game's own list is not touched
+ (void)remove:(NSString *)address {
    NSString *key = CVKey(address);
    NSMutableArray *own = [CVSaved(CVOwn) mutableCopy], *hidden = [CVSaved(CVHidden) mutableCopy];
    [own filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *one, NSDictionary *bindings) { return ![CVKey(one[@"address"]) isEqualToString:key]; }]];
    if (![hidden containsObject:key]) [hidden addObject:key];
    [NSUserDefaults.standardUserDefaults setObject:own forKey:CVOwn];
    [NSUserDefaults.standardUserDefaults setObject:hidden forKey:CVHidden];
    if (changedBlock) changedBlock();
}

@end
