#import "AccountAvatar.h"
#import "utils.h"

// How long a saved skin is used before asking Mojang again (skins rarely change)
static const NSTimeInterval kSkinRefreshInterval = 60 * 60;

// The account's profile ID without dashes, or nil for accounts without a Minecraft profile
// (local and demo accounts use an all-zero ID).
static NSString *skinProfileId(NSDictionary *account) {
    NSString *uuid = account[@"profileId"];
    if (![uuid isKindOfClass:NSString.class]) return nil;
    uuid = [uuid stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
    NSCharacterSet *notHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet;
    if (uuid.length != 32 || [uuid rangeOfCharacterFromSet:notHex].location != NSNotFound) return nil;
    if ([uuid isEqualToString:@"00000000000000000000000000000000"]) return nil;
    return uuid;
}

static NSString *skinCachePath(NSString *uuid) {
    NSString *dir = [@(getenv("AME_HOME")) stringByAppendingPathComponent:@"cache/skins"];
    return [dir stringByAppendingPathComponent:[uuid stringByAppendingPathExtension:@"png"]];
}

static BOOL imageHasTransparency(CGImageRef image) {
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    uint8_t *pixels = calloc(w * h, 4);
    if (!pixels) return YES;
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, w, h, 8, w * 4, colorSpace, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    BOOL found = YES;
    if (ctx) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        CGContextRelease(ctx);
        found = NO;
        for (size_t i = 0; i < w * h; i++) {
            if (pixels[i * 4 + 3] < 255) {
                found = YES;
                break;
            }
        }
    }
    free(pixels);
    return found;
}

// Draws the 8x8 face of a skin texture and its hat layer on top, with sharp pixels.
static UIImage *faceFromSkinData(NSData *data, CGFloat size) {
    if (data.length == 0) return nil;
    UIImage *skinImage = [UIImage imageWithData:data]; // keeps the CGImage alive below
    CGImageRef skin = skinImage.CGImage;
    if (!skin) return nil;
    size_t w = CGImageGetWidth(skin), h = CGImageGetHeight(skin);
    // 64x64 skins, old 64x32 ones, and their HD multiples
    if (w < 64 || w % 64 != 0 || (h != w && h != w / 2)) return nil;
    CGFloat px = w / 64.0;

    CGImageRef face = CGImageCreateWithImageInRect(skin, CGRectMake(8 * px, 8 * px, 8 * px, 8 * px));
    CGImageRef hat = CGImageCreateWithImageInRect(skin, CGRectMake(40 * px, 8 * px, 8 * px, 8 * px));
    if (!face) {
        if (hat) CGImageRelease(hat);
        return nil;
    }
    // Like the game: an old-style skin whose hat area has no transparent pixel has no hat
    if (hat && h == w / 2 && !imageHasTransparency(hat)) {
        CGImageRelease(hat);
        hat = NULL;
    }

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
    UIImage *result = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationNone);
        CGRect rect = CGRectMake(0, 0, size, size);
        [[UIImage imageWithCGImage:face] drawInRect:rect];
        if (hat) {
            [[UIImage imageWithCGImage:hat] drawInRect:rect];
        }
    }];
    CGImageRelease(face);
    if (hat) CGImageRelease(hat);
    return [result imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// Asks Mojang's session server for the account's skin and downloads the texture.
static void fetchSkin(NSString *uuid, void (^done)(NSData *skin)) {
    NSURL *profileURL = [NSURL URLWithString:[@"https://sessionserver.mojang.com/session/minecraft/profile/" stringByAppendingString:uuid]];
    [[NSURLSession.sharedSession dataTaskWithURL:profileURL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *profile = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *encoded = nil;
        if ([profile isKindOfClass:NSDictionary.class] && [profile[@"properties"] isKindOfClass:NSArray.class]) {
            for (NSDictionary *property in profile[@"properties"]) {
                if ([property isKindOfClass:NSDictionary.class] && [property[@"name"] isEqual:@"textures"]) {
                    encoded = property[@"value"];
                }
            }
        }
        NSData *texturesData = [encoded isKindOfClass:NSString.class] ? [[NSData alloc] initWithBase64EncodedString:encoded options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
        NSDictionary *textures = texturesData ? [NSJSONSerialization JSONObjectWithData:texturesData options:0 error:nil] : nil;
        NSString *skinURL = nil;
        if ([textures isKindOfClass:NSDictionary.class] && [textures[@"textures"] isKindOfClass:NSDictionary.class]) {
            NSDictionary *skin = textures[@"textures"][@"SKIN"];
            if ([skin isKindOfClass:NSDictionary.class] && [skin[@"url"] isKindOfClass:NSString.class]) {
                skinURL = skin[@"url"];
            }
        }
        if (!skinURL) {
            if (error || !profile) {
                NSLog(@"[AccountAvatar] Could not read the skin of %@: %@", uuid, error.localizedDescription ?: @"unexpected answer");
            }
            done(nil);
            return;
        }
        // Mojang hands out http links; the texture server serves the same file over https
        if ([skinURL hasPrefix:@"http://"]) {
            skinURL = [@"https://" stringByAppendingString:[skinURL substringFromIndex:7]];
        }
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:skinURL] completionHandler:^(NSData *skinData, NSURLResponse *skinResponse, NSError *skinError) {
            NSInteger status = [skinResponse isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)skinResponse).statusCode : 0;
            if (skinError || status != 200) {
                NSLog(@"[AccountAvatar] Could not download the skin of %@: %@", uuid, skinError.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status]);
                skinData = nil;
            }
            done(skinData);
        }] resume];
    }] resume];
}

// Local accounts have no profile ID, but their name usually belongs to a real player:
// ask Mojang which profile has that name, so the face shows that player's skin.
// Found IDs are kept on disk; names without a player are only asked once per app run.
static BOOL isPlayerName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length < 3 || name.length > 16) return NO;
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"].invertedSet;
    return [name rangeOfCharacterFromSet:bad].location == NSNotFound;
}

static void profileIdForName(NSString *name, void (^done)(NSString *uuid)) {
    static NSMutableSet<NSString *> *unknown;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ unknown = [NSMutableSet new]; });
    NSString *key = name.lowercaseString;
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.playerIds"];
    NSString *known = saved[key];
    if ([known isKindOfClass:NSString.class] && known.length == 32) {
        done(known);
        return;
    }
    @synchronized (unknown) {
        if ([unknown containsObject:key]) {
            done(nil);
            return;
        }
    }
    NSURL *url = [NSURL URLWithString:[@"https://api.mojang.com/users/profiles/minecraft/" stringByAppendingString:name]];
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *uuid = [json isKindOfClass:NSDictionary.class] && [json[@"id"] isKindOfClass:NSString.class] ? json[@"id"] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (uuid.length == 32) {
                NSMutableDictionary *ids = [[NSUserDefaults.standardUserDefaults dictionaryForKey:@"crystall.playerIds"] mutableCopy] ?: [NSMutableDictionary new];
                ids[key] = uuid.lowercaseString;
                [NSUserDefaults.standardUserDefaults setObject:ids forKey:@"crystall.playerIds"];
                done(uuid.lowercaseString);
            } else {
                // No such player (or offline): do not ask again this run, unless it was a network error
                if (!error && (status == 204 || status == 404 || status == 200)) {
                    @synchronized (unknown) { [unknown addObject:key]; }
                }
                done(nil);
            }
        });
    }] resume];
}

void loadAccountAvatar(NSDictionary *account, CGFloat size, void (^completion)(UIImage *image)) {
    NSString *uuid = skinProfileId(account);
    if (!uuid) {
        NSString *name = account[@"username"];
        if (isPlayerName(name)) {
            profileIdForName(name, ^(NSString *found) {
                if (found) {
                    loadAccountAvatar(@{@"profileId": found}, size, completion);
                } else {
                    completion(nil);
                }
            });
            return;
        }
        completion(nil);
        return;
    }

    NSString *path = skinCachePath(uuid);
    NSData *saved = [NSData dataWithContentsOfFile:path];
    UIImage *savedFace = faceFromSkinData(saved, size);
    if (savedFace) {
        completion(savedFace);
        NSDate *modified = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
        if (modified && -modified.timeIntervalSinceNow < kSkinRefreshInterval) {
            return;
        }
    }

    fetchSkin(uuid, ^(NSData *skin) {
        UIImage *face = faceFromSkinData(skin, size);
        if (face) {
            [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [skin writeToFile:path atomically:YES];
        }
        if ([skin isEqualToData:saved]) {
            return; // already shown
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (face || !savedFace) {
                completion(face);
            }
        });
    });
}
