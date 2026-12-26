#import "BaseAuthenticator.h"
#import <CommonCrypto/CommonDigest.h>

static NSString *offlineUUIDForUsername(NSString *username) {
    NSString *seed = [NSString stringWithFormat:@"OfflinePlayer:%@", username];
    NSData *data = [seed dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH] = {0};
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);

    // Java UUID.nameUUIDFromBytes: version 3 (MD5) and RFC 4122 variant.
    digest[6] = (digest[6] & 0x0F) | 0x30;
    digest[8] = (digest[8] & 0x3F) | 0x80;

    return [NSString stringWithFormat:
            @"%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]];
}

@implementation LocalAuthenticator

- (void)loginWithCallback:(Callback)callback {
    id input = self.authData[@"input"];
    NSString *username = [input isKindOfClass:NSString.class] ? [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";

    NSRegularExpression *validName = [NSRegularExpression regularExpressionWithPattern:@"^[A-Za-z0-9_]{3,16}$" options:0 error:nil];
    NSUInteger matches = [validName numberOfMatchesInString:username options:0 range:NSMakeRange(0, username.length)];
    if (matches != 1) {
        if (callback) callback(@"Username must be 3–16 characters and contain only letters, numbers, or underscores.", NO);
        return;
    }

    self.authData[@"username"] = username;
    self.authData[@"oldusername"] = username;
    self.authData[@"profileId"] = offlineUUIDForUsername(username);
    self.authData[@"accessToken"] = @"0";
    self.authData[@"clientToken"] = @"0";
    // Local accounts have no Xbox identity. Leave xboxGamertag absent so the
    // account list correctly labels this entry as a local account.
    [self.authData removeObjectForKey:@"xboxGamertag"];
    [self.authData removeObjectForKey:@"xuid"];
    [self.authData removeObjectForKey:@"expiresAt"];

    BOOL saved = [super saveChanges];
    if (callback) callback(saved ? nil : @"Failed to save local account.", saved);
}

- (void)refreshTokenWithCallback:(Callback)callback {
    NSString *username = [self.authData[@"username"] isKindOfClass:NSString.class] ? self.authData[@"username"] : @"";
    if (username.length == 0) {
        if (callback) callback(@"Local account has no username. Please add it again.", NO);
        return;
    }
    if (![self.authData[@"profileId"] isKindOfClass:NSString.class] || [self.authData[@"profileId"] length] == 0) {
        self.authData[@"profileId"] = offlineUUIDForUsername(username);
    }
    self.authData[@"accessToken"] = @"0";
    if (callback) callback(nil, YES);
}

@end
