#import "MacLink.h"
#import "../Natives/pclink/link_client.h"

@interface CrystallLinkPeer (Private)
- (void)patience:(int)seconds;
@end
@interface CrystallLink (Files)
+ (BOOL)send:(NSString *)path name:(NSString *)name whole:(BOOL)folder head:(BOOL)head to:(CrystallLinkPeer *)peer moved:(void (^)(unsigned long long bytes))moved;
+ (NSString *)take:(NSString *)name into:(NSString *)folder world:(BOOL)world size:(id)size ready:(BOOL)ready from:(CrystallLinkPeer *)peer
              done:(NSString **)outName moved:(void (^)(unsigned long long bytes))moved;
@end

@implementation MacLink {
    CrystallLinkPeer *_peer;
}

+ (MacLink *)openAddress:(NSString *)address port:(uint16_t)port me:(NSData *)me key:(NSData *)key name:(NSString *)name notPaired:(BOOL *)notPaired {
    CrystallLinkProblem problem = CrystallLinkFine;
    CrystallLinkPeer *peer = [CrystallLinkPeer connectTo:address port:port identity:me key:key ? ^(NSData *identity) { return key; } : nil problem:&problem];
    *notPaired = problem == CrystallLinkNotPaired;
    if (!peer) return nil;
    MacLink *link = [MacLink new];
    link->_peer = peer;
    if (key && ![link ask:@{@"do": @"hello", @"name": name}]) {
        // Its key and ours do not fit any more: it hangs up at the first message
        *notPaired = YES;
        [peer close];
        return nil;
    }
    return link;
}

- (NSString *)code { return _peer.code ?: @""; }
- (NSData *)pairKey { return _peer.pairKey ?: NSData.data; }
- (NSData *)identity { return _peer.identity ?: NSData.data; }
- (NSData *)next { return [_peer receive]; }
- (BOOL)send:(uint8_t)kind data:(NSData *)data { return [_peer send:kind bytes:data.bytes length:data.length]; }
- (void)patience:(int)seconds { [_peer patience:seconds]; }
- (void)close { [_peer close]; }

- (NSData *)answer {
    NSData *answer = [_peer receive];
    if (!answer.length) return nil;
    uint8_t kind = *(const uint8_t *) answer.bytes;
    NSData *body = [answer subdataWithRange:NSMakeRange(1, answer.length - 1)];
    if (kind == LINK_ERROR) _problem = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: @"?";
    return kind == LINK_JSON || kind == LINK_BYTES ? body : nil;
}

- (NSData *)ask:(NSDictionary<NSString *, id> *)what {
    _problem = nil;
    return [_peer sendJSON:what] ? [self answer] : nil;
}

- (NSString *)get:(NSString *)kind file:(NSString *)file of:(NSString *)version into:(NSString *)folder moved:(MacLinkMoved)moved {
    NSData *said = [self ask:@{@"do": @"get", @"kind": kind, @"instance": version, @"file": file}];
    NSDictionary *head = said ? [NSJSONSerialization JSONObjectWithData:said options:0 error:nil] : nil;
    if (![head isKindOfClass:NSDictionary.class]) return nil;
    NSString *done = nil, *wrong = [CrystallLink take:file into:folder world:[kind isEqualToString:@"world"] size:head[@"size"] ready:NO from:_peer done:&done moved:moved];
    if (done) [_peer sendJSON:@{}];
    if (wrong) _problem = [wrong isEqualToString:@"There is not enough space on the iPad."] ? @"There is not enough space on this Mac." : wrong;
    return done;
}

- (NSString *)put:(NSString *)kind path:(NSString *)path size:(unsigned long long)size into:(NSString *)version moved:(MacLinkMoved)moved {
    NSString *name = path.lastPathComponent;
    if (![self ask:@{@"do": @"put", @"kind": kind, @"instance": version, @"file": name, @"size": @(size)}]) return nil;
    BOOL sent = [CrystallLink send:path name:name whole:[kind isEqualToString:@"world"] head:NO to:_peer moved:moved];
    [_peer patience:60];
    NSData *answer = [self answer]; // also after a stop: the other side says why
    NSDictionary *done = sent && answer ? [NSJSONSerialization JSONObjectWithData:answer options:0 error:nil] : nil;
    return [done isKindOfClass:NSDictionary.class] && [done[@"path"] isKindOfClass:NSString.class] ? done[@"path"] : nil;
}

@end
