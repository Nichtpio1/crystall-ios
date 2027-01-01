#import "far.h"
#import <CommonCrypto/CommonCrypto.h>
#import <poll.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <unistd.h>
#import "invite.h"

// LARGEST: one message. WINDOW: what may be on its way. Without that the relay would have to keep what a slow network
// does not take, and the picture would be seconds late. PAUSE: each message counts at the relay, so small ones go together
enum { LARGEST = 64 << 10, WINDOW = 128 << 10, SAID = 40 << 10, PAUSE = 40 };

static NSString *Hex(NSData *data) {
    NSMutableString *text = [NSMutableString new];
    for (NSUInteger i = 0; i < data.length; i++) [text appendFormat:@"%02x", ((const uint8_t *) data.bytes)[i]];
    return text;
}

static double Now(void) { return NSProcessInfo.processInfo.systemUptime; }

static NSMutableURLRequest *Call(NSString *server, NSString *path, NSData *secret) {
    NSMutableURLRequest *call = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[server stringByAppendingString:path]] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    if (secret) [call setValue:Hex(secret) forHTTPHeaderField:@"x-crystall-key"];
    return call;
}

static NSURLSessionWebSocketTask *Open(NSURLSession *session, NSString *server, NSString *path, NSData *secret) {
    // http becomes ws, and https wss
    NSURLSessionWebSocketTask *task = [session webSocketTaskWithRequest:Call([@"ws" stringByAppendingString:[server substringFromIndex:4]], path, secret)];
    task.maximumMessageSize = 1 << 20;
    [task resume];
    return task;
}

static NSURLSession *Session(void) {
    NSURLSessionConfiguration *how = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    how.waitsForConnectivity = NO;
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    queue.qualityOfService = NSQualityOfServiceUserInteractive;
    return [NSURLSession sessionWithConfiguration:how delegate:nil delegateQueue:queue];
}

#pragma mark - One connection

@interface CrystallFarPipe : NSObject
@end

@implementation CrystallFarPipe {
    NSURLSession *_session;
    NSURLSessionWebSocketTask *_task;
    int _near; // our end; the other one is given away
    NSCondition *_room;
    unsigned long long _sent, _heard, _got, _told;
    BOOL _over, _goes;
    NSInteger _status;
}

// far: the end to give away
- (instancetype)initWithServer:(NSString *)server path:(NSString *)path secret:(NSData *)secret far:(int *)far {
    self = [super init];
    int both[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, both)) return nil;
    _near = both[0];
    *far = both[1];
    int on = 1, size = 32 << 10;
    struct timeval limit = {15, 0};
    setsockopt(_near, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
    setsockopt(_near, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof(limit));
    for (int i = 0; i < 2; i++) {
        setsockopt(both[i], SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
        setsockopt(both[i], SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
    }
    _room = [NSCondition new];
    _session = Session();
    _task = Open(_session, server, path, secret);
    [self listen];
    return self;
}

- (void)dealloc { close(_near); }

- (void)end {
    [_room lock];
    BOOL first = !_over;
    _over = YES;
    [_room broadcast];
    [_room unlock];
    if (!first) return;
    shutdown(_near, SHUT_RDWR);
    [_task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [_session finishTasksAndInvalidate];
}

- (void)listen {
    [_task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        if (!message) {
            NSURLResponse *answer = self->_task.response;
            [self->_room lock];
            self->_status = [answer isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *) answer).statusCode : 0;
            [self->_room unlock];
            [self end];
            return;
        }
        if (message.type == NSURLSessionWebSocketMessageTypeString) {
            [self->_room lock];
            if ([message.string isEqualToString:@"go"]) self->_goes = YES;
            else if ([message.string hasPrefix:@"a"]) self->_heard = MAX(self->_heard, strtoull(message.string.UTF8String + 1, NULL, 10));
            [self->_room broadcast];
            [self->_room unlock];
        } else if (![self take:message.data]) {
            [self end];
            return;
        }
        [self listen];
    }];
}

- (BOOL)take:(NSData *)data {
    for (size_t at = 0; at < data.length;) {
        ssize_t n = send(_near, (const char *) data.bytes + at, data.length - at, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        at += (size_t) n;
    }
    _got += data.length;
    if (_got - _told >= SAID) {
        _told = _got;
        [_task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:[NSString stringWithFormat:@"a%llu", _got]] completionHandler:^(NSError *error) {}];
    }
    return YES;
}

// The friend waits for the player's device. The answer's status if it did not come to that
- (BOOL)waitFor:(double)seconds status:(NSInteger *)status {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    [_room lock];
    while (!_goes && !_over && [_room waitUntilDate:until]) {}
    BOOL goes = _goes && !_over;
    *status = _status;
    [_room unlock];
    return goes;
}

- (void)run {
    [NSThread detachNewThreadWithBlock:^{
        NSThread.currentThread.name = @"Crystall far";
        NSThread.currentThread.qualityOfService = NSQualityOfServiceUserInteractive;
        double last = 0;
        while (YES) { @autoreleasepool {
            NSMutableData *out = [NSMutableData dataWithLength:LARGEST];
            ssize_t n = recv(self->_near, out.mutableBytes, LARGEST, 0);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            size_t size = (size_t) n;
            // The first one goes at once. What comes right after it waits a moment for more
            for (double left; size < LARGEST && (left = last + PAUSE / 1000.0 - Now()) > 0;) {
                struct pollfd p = {.fd = self->_near, .events = POLLIN};
                if (poll(&p, 1, MAX(1, (int) (left * 1000))) <= 0) break;
                n = recv(self->_near, (char *) out.mutableBytes + size, LARGEST - size, 0);
                if (n <= 0) break;
                size += (size_t) n;
            }
            out.length = size;
            last = Now();
            [self->_room lock];
            while (!self->_over && self->_sent + size > self->_heard + WINDOW) if (![self->_room waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:20]]) break;
            BOOL go = !self->_over && self->_sent + size <= self->_heard + WINDOW;
            self->_sent += size;
            [self->_room unlock];
            if (!go) break;
            [self->_task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:out] completionHandler:^(NSError *error) { if (error) [self end]; }];
        } }
        [self end];
    }];
}

@end

#pragma mark - The two sides

@implementation CrystallFar {
    NSString *_server, *_name, *_told; // told: the place of the code that leads here now
    NSData *_secret;
    void (^_took)(int);
    NSCondition *_news;
    BOOL _stopped, _lost;
    NSString *_code;
    double _pong; // when the relay was heard last
    atomic_bool _ready;
}

+ (NSString *)server { return @"https://crystall-relay.nichtpio1.workers.dev"; }

- (instancetype)initWithServer:(NSString *)server secret:(NSData *)secret took:(void (^)(int))took {
    self = [super init];
    _server = server;
    _secret = secret;
    _took = [took copy];
    NSMutableData *name = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(secret.bytes, (CC_LONG) secret.length, name.mutableBytes);
    _name = Hex(name);
    _news = [NSCondition new];
    [NSThread detachNewThreadWithBlock:^{ [self call]; }];
    return self;
}

- (NSString *)code {
    [_news lock];
    NSString *code = _code;
    [_news unlock];
    return code;
}

- (void)setCode:(NSString *)code {
    [_news lock];
    _code = [code copy];
    [_news broadcast];
    [_news unlock];
}

- (BOOL)ready { return _ready; }
- (void)ready:(BOOL)now { if (atomic_exchange(&_ready, now) != now && self.changed) self.changed(); }

- (void)stop {
    [_news lock];
    _stopped = YES;
    [_news broadcast];
    [_news unlock];
}

- (void)lose {
    [_news lock];
    _lost = YES;
    [_news broadcast];
    [_news unlock];
}

// The status, or 0
static NSInteger Ask(NSURLSession *session, NSMutableURLRequest *call, NSString *method, NSString **text) {
    call.HTTPMethod = method;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSInteger status = 0;
    __block NSString *said = nil;
    [[session dataTaskWithRequest:call completionHandler:^(NSData *data, NSURLResponse *answer, NSError *error) {
        if ([answer isKindOfClass:NSHTTPURLResponse.class]) status = ((NSHTTPURLResponse *) answer).statusCode;
        if (data.length && data.length < 1000) said = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER); // the request ends by itself after 12 seconds
    if (text) *text = said;
    return status;
}

- (void)hear:(NSURLSessionWebSocketTask *)task {
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        if (!message) {
            [self lose];
            return;
        }
        NSString *text = message.type == NSURLSessionWebSocketMessageTypeString ? message.string : @"";
        [self->_news lock];
        self->_pong = Now();
        [self->_news unlock];
        NSDictionary *news = [text hasPrefix:@"{"] ? [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
        NSString *n = [news isKindOfClass:NSDictionary.class] && [news[@"open"] isKindOfClass:NSString.class] ? news[@"open"] : nil;
        if (n.length == 36 && [n rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef-"].invertedSet].location == NSNotFound) {
            int far = -1;
            CrystallFarPipe *pipe = [[CrystallFarPipe alloc] initWithServer:self->_server path:[NSString stringWithFormat:@"/room/%@/take?n=%@", self->_name, n] secret:self->_secret far:&far];
            [pipe run];
            if (pipe) self->_took(far);
        }
        [self hear:task];
    }];
}

// Waits at the relay, and comes back whenever the network was gone
- (void)call {
    NSThread.currentThread.name = @"Crystall far host";
    NSURLSession *session = Session();
    for (int wait = 1;; wait = MIN(wait * 2, 30)) { @autoreleasepool {
        [_news lock];
        _lost = NO;
        _pong = Now();
        BOOL stopped = _stopped;
        [_news unlock];
        if (stopped) break;
        NSURLSessionWebSocketTask *task = Open(session, _server, [NSString stringWithFormat:@"/room/%@/host", _name], _secret);
        [self hear:task];
        NSString *here = nil; // which code was told on this connection
        double asked = 0;
        while (YES) {
            [_news lock];
            NSString *code = _code;
            double now = Now();
            BOOL over = _stopped || _lost || now - _pong > 60, same = here && [here isEqualToString:code];
            if (!over && same && now - asked < 25) {
                [_news waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:25 - (now - asked)]];
                [_news unlock];
                continue;
            }
            [_news unlock];
            if (over) break;
            if (!same) {
                [self ready:NO];
                NSString *place = [CrystallLinkInvite placeOf:code], *old = _told;
                if (old && ![old isEqualToString:place]) Ask(session, Call(_server, [@"/code/" stringByAppendingString:old], _secret), @"DELETE", NULL);
                _told = place;
                here = code ?: @"";
                if (place) {
                    NSInteger status = Ask(session, Call(_server, [@"/code/" stringByAppendingString:place], _secret), @"PUT", NULL);
                    if (status != 200) break;
                    // Only now it is certain that the connection stands as well
                    [_news lock];
                    BOOL good = !_lost && !_stopped;
                    [_news unlock];
                    if (!good) break;
                    wait = 1;
                    [self ready:YES];
                }
            }
            asked = Now();
            [task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:@"ping"] completionHandler:^(NSError *error) { if (error) [self lose]; }];
        }
        [self ready:NO];
        [task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        [_news lock];
        if (!_stopped) [_news waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:wait]];
        [_news unlock];
    } }
    if (_told) Ask(session, Call(_server, [@"/code/" stringByAppendingString:_told], _secret), @"DELETE", NULL);
    [session finishTasksAndInvalidate];
}

+ (NSString *)roomOf:(NSString *)code server:(NSString *)server problem:(CrystallFarProblem *)problem {
    *problem = CrystallFarNobody;
    NSString *place = [CrystallLinkInvite placeOf:code], *room = nil;
    if (!place) return nil;
    NSURLSession *session = Session();
    NSInteger status = Ask(session, Call(server, [@"/code/" stringByAppendingString:place], nil), @"GET", &room);
    [session finishTasksAndInvalidate];
    if (status == 200 && room.length == 64) {
        *problem = CrystallFarFine;
        return room;
    }
    if (status != 404) *problem = CrystallFarServer;
    return nil;
}

+ (int)visit:(NSString *)room server:(NSString *)server problem:(CrystallFarProblem *)problem {
    int far = -1;
    NSInteger status = 0;
    CrystallFarPipe *pipe = [[CrystallFarPipe alloc] initWithServer:server path:[NSString stringWithFormat:@"/room/%@/join", room] secret:nil far:&far];
    if ([pipe waitFor:12 status:&status]) {
        *problem = CrystallFarFine;
        [pipe run];
        return far;
    }
    *problem = status == 404 || status == 101 ? CrystallFarNobody : CrystallFarServer;
    [pipe end];
    if (far >= 0) close(far);
    return -1;
}

@end
