#import "known.h"

static NSString *const prefix = @"pc-";

NSData *CrystallLinkIdentity(id text) {
    if (![text isKindOfClass:NSString.class] || [text length] != 32) return nil;
    uint8_t bytes[16];
    for (int i = 0; i < 16; i++) {
        unsigned value = 0;
        for (int k = 0; k < 2; k++) {
            unichar c = [text characterAtIndex:i * 2 + k];
            int digit = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
            if (digit < 0) return nil;
            value = value * 16 + (unsigned) digit;
        }
        bytes[i] = (uint8_t) value;
    }
    return [NSData dataWithBytes:bytes length:16];
}

static NSString *Account(NSData *identity) {
    NSMutableString *text = [prefix mutableCopy];
    const uint8_t *bytes = identity.bytes;
    for (NSUInteger i = 0; i < identity.length; i++) [text appendFormat:@"%02x", bytes[i]];
    return text;
}

@implementation CrystallLinkKnown {
    NSDictionary *(^_load)(void);
    void (^_save)(NSDictionary *);
    NSData *(^_key)(NSString *);
    BOOL (^_keep)(NSString *, NSData *);
}

- (instancetype)initWithLoad:(NSDictionary *(^)(void))load save:(void (^)(NSDictionary *))save key:(NSData *(^)(NSString *))key keep:(BOOL (^)(NSString *, NSData *))keep {
    self = [super init];
    _load = [load copy];
    _save = [save copy];
    _key = [key copy];
    _keep = [keep copy];
    _now = ^{ return NSDate.date.timeIntervalSince1970; };
    return self;
}

- (NSMutableDictionary *)all {
    NSDictionary *kept = _load();
    return kept ? [kept mutableCopy] : [NSMutableDictionary new];
}

// Before 1.0b96 only the name was kept
- (NSMutableDictionary *)entry:(NSString *)account in:(NSDictionary *)all {
    id entry = all[account];
    if ([entry isKindOfClass:NSDictionary.class]) return [entry mutableCopy];
    return [entry isKindOfClass:NSString.class] ? [@{@"name": entry} mutableCopy] : nil;
}

- (NSData *)keyFor:(NSData *)identity {
    @synchronized (self) {
        NSString *account = Account(identity);
        NSMutableDictionary *all = [self all], *entry = [self entry:account in:all];
        if (!entry || [entry[@"blocked"] boolValue]) return nil;
        if ([all[@"day"] boolValue] && _now() - [entry[@"made"] doubleValue] >= 86400) {
            _keep(account, nil);
            [all removeObjectForKey:account];
            _save(all);
            return nil;
        }
        return _key(account);
    }
}

- (void)remember:(NSData *)identity name:(NSString *)name key:(NSData *)key {
    @synchronized (self) {
        NSString *account = Account(identity);
        NSMutableDictionary *all = [self all];
        if ([[self entry:account in:all][@"blocked"] boolValue]) return;
        if (!_keep(account, key)) NSLog(@"[PC] The key could not be kept");
        all[account] = @{@"name": name, @"made": @(_now()), @"seen": @(_now())};
        _save(all);
    }
}

- (BOOL)isBlocked:(NSData *)identity {
    @synchronized (self) { return [[self entry:Account(identity) in:[self all]][@"blocked"] boolValue]; }
}

- (void)saw:(NSData *)identity {
    @synchronized (self) {
        NSString *account = Account(identity);
        NSMutableDictionary *all = [self all], *entry = [self entry:account in:all];
        if (!entry || _now() - [entry[@"seen"] doubleValue] < 60) return;
        entry[@"seen"] = @(_now());
        all[account] = entry;
        _save(all);
    }
}

- (void)forget:(NSData *)identity block:(BOOL)block {
    @synchronized (self) {
        NSString *account = Account(identity);
        NSMutableDictionary *all = [self all], *entry = [self entry:account in:all];
        _keep(account, nil);
        if (!entry) return;
        entry[@"blocked"] = @YES;
        if (block) all[account] = entry;
        else [all removeObjectForKey:account];
        _save(all);
    }
}

- (void)unblock:(NSData *)identity {
    if ([self isBlocked:identity]) [self forget:identity block:NO];
}

- (NSArray<NSDictionary *> *)list {
    @synchronized (self) {
        NSMutableDictionary *all = [self all];
        NSMutableArray *list = [NSMutableArray new];
        for (NSString *account in all.allKeys) {
            NSData *identity = [account hasPrefix:prefix] ? CrystallLinkIdentity([account substringFromIndex:prefix.length]) : nil;
            NSDictionary *entry = [self entry:account in:all];
            if (!identity || !entry) continue;
            BOOL blocked = [entry[@"blocked"] boolValue];
            if (!blocked && ![self keyFor:identity]) continue; // over
            [list addObject:@{@"id": [account substringFromIndex:prefix.length], @"name": entry[@"name"] ?: @"PC", @"seen": @([entry[@"seen"] longLongValue]), @"blocked": blocked ? @YES : @NO}];
        }
        [list sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"seen" ascending:NO], [NSSortDescriptor sortDescriptorWithKey:@"id" ascending:YES]]];
        return list;
    }
}

- (BOOL)day {
    @synchronized (self) { return [[self all][@"day"] boolValue]; }
}

- (void)setDay:(BOOL)day {
    @synchronized (self) {
        NSMutableDictionary *all = [self all];
        if (day) for (NSString *account in all.allKeys) {
            NSMutableDictionary *entry = [self entry:account in:all];
            if (!entry) continue;
            entry[@"made"] = @(_now());
            all[account] = entry;
        }
        all[@"day"] = day ? @YES : @NO;
        _save(all);
    }
}

@end
