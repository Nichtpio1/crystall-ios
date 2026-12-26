#import "Foundation/Foundation.h"

typedef void(^Callback)(id status, BOOL success);

// The domain of an error that only a new sign-in with Microsoft solves
extern NSString *const CrystallSignInAgain;

@interface BaseAuthenticator : NSObject

@property(class) BaseAuthenticator *current;

@property NSMutableDictionary *authData;

// The one rule for downloading and for playing: the account comes from Microsoft and owns Minecraft, or plays
// Minecraft's own demo. Taking it out makes a fork that is not Crystall (FORKS.md)
+ (BOOL)mayPlay;
+ (id)loadSavedName:(NSString *)name;
+ (NSDictionary *)tokenDataOfProfile:(NSString *)profile;

- (id)initWithInput:(NSString *)string;
- (void)loginWithCallback:(Callback)callback;
- (void)refreshTokenWithCallback:(Callback)callback;
- (BOOL)saveChanges;

@end

@interface LocalAuthenticator : BaseAuthenticator
@end

@interface MicrosoftAuthenticator : BaseAuthenticator

+ (void)clearTokenDataOfProfile:(NSString *)profile;

@end
