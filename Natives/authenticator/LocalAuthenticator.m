#import "BaseAuthenticator.h"
#import <CommonCrypto/CommonDigest.h>

@interface LocalAuthenticator : BaseAuthenticator
@end

static NSString *offlineUUIDForUsername(NSString *username) {
    NSString *seed = [NSString stringWithFormat:@"OfflinePlayer:%@", username];
    NSData *data = [seed dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);

    // Version 3 (name-based MD5) and RFC 4122 variant bits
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
    NSString *rawInput = [self.authData[@"input"] isKindOfClass:NSString.class] ? self.authData[@"input"] : @"";
    NSString *username = [rawInput stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (username.length == 0) {
        username = @"Player";
    }

    self.authData[@"username"] = username;
    self.authData[@"oldusername"] = username;
    self.authData[@"profileId"] = offlineUUIDForUsername(username);
    self.authData[@"accessToken"] = @"0";
    self.authData[@"xboxGamertag"] = @"";

    BOOL saved = [super saveChanges];
    if (callback) {
        callback(saved ? nil : @"Failed to save local account.", saved);
    }
}

- (void)refreshTokenWithCallback:(Callback)callback {
    if (![self.authData[@"profileId"] isKindOfClass:NSString.class] || [self.authData[@"profileId"] length] == 0) {
        NSString *username = self.authData[@"username"] ?: @"Player";
        self.authData[@"profileId"] = offlineUUIDForUsername(username);
    }
    if (callback) {
        callback(nil, YES);
    }
}

@end
