#import "BaseAuthenticator.h"
#import <CommonCrypto/CommonDigest.h>

static NSString *CrystallOfflineUUID(NSString *username) {
    NSString *offlineName = [@"OfflinePlayer:" stringByAppendingString:username];
    NSData *nameData = [offlineName dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(nameData.bytes, (CC_LONG)nameData.length, digest);
    digest[6] = (digest[6] & 0x0f) | 0x30;
    digest[8] = (digest[8] & 0x3f) | 0x80;
    return [NSString stringWithFormat:
        @"%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
        digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
        digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]];
}

@implementation LocalAuthenticator

- (void)loginWithCallback:(Callback)callback {
    NSString *username = [self.authData[@"input"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSCharacterSet *invalidCharacters = [[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
    if (username.length < 3 || username.length > 16 ||
        [username rangeOfCharacterFromSet:invalidCharacters].location != NSNotFound) {
        callback([NSError errorWithDomain:@"CrystallOfflineAccount" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Use 3–16 characters: A–Z, 0–9 or underscore."}], NO);
        return;
    }

    self.authData[@"oldusername"] = self.authData[@"username"];
    self.authData[@"username"] = username;
    self.authData[@"profileId"] = CrystallOfflineUUID(username);
    self.authData[@"expiresAt"] = @0;
    [self.authData removeObjectsForKeys:@[@"xuid", @"xboxGamertag", @"profilePicURL", @"accessToken", @"msaRefreshToken"]];
    BOOL saved = [super saveChanges];
    callback(saved ? nil : [NSError errorWithDomain:@"CrystallOfflineAccount" code:2 userInfo:@{NSLocalizedDescriptionKey: @"Could not save the offline account."}], saved);
}

- (void)refreshTokenWithCallback:(Callback)callback {
    // Migrate accounts created by older Crystall builds, which used an all-zero UUID.
    NSString *username = self.authData[@"username"];
    if (username.length >= 3 && username.length <= 16 &&
        ![username hasPrefix:@"Demo."] &&
        ![self.authData[@"profileId"] isEqualToString:CrystallOfflineUUID(username)]) {
        self.authData[@"profileId"] = CrystallOfflineUUID(username);
        self.authData[@"expiresAt"] = @0;
        [self.authData removeObjectsForKeys:@[@"xuid", @"xboxGamertag", @"profilePicURL", @"accessToken", @"msaRefreshToken"]];
        if (![super saveChanges]) {
            callback([NSError errorWithDomain:@"CrystallOfflineAccount" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Could not update the offline account."}], NO);
            return;
        }
    }
    // Offline accounts have no token to refresh and never contact Microsoft services.
    callback(nil, YES);
}

@end
