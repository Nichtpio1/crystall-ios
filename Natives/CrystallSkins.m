#import <WebKit/WebKit.h>
#import "CrystallSkins.h"
#import "LauncherNewsViewController.h"
#import "LauncherPreferences.h"
#import "authenticator/BaseAuthenticator.h"
#import "utils.h"

typedef void (^CKReply)(id result, NSString *error);

// The page's handler is held by the web view: a weak link, so that both can go away
@interface CKProxy : NSObject <WKScriptMessageHandlerWithReply>
@property(nonatomic, weak) id<WKScriptMessageHandlerWithReply> target;
@end

@implementation CKProxy
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(void (^)(id, NSString *))reply {
    id<WKScriptMessageHandlerWithReply> target = self.target;
    if (target) [target userContentController:controller didReceiveScriptMessage:message replyHandler:reply];
    else reply(nil, @"closed");
}
@end

@interface CrystallSkins () <WKScriptMessageHandlerWithReply, WKNavigationDelegate>
@property(nonatomic) WKWebView *web;
@end

@implementation CrystallSkins

+ (void)openFrom:(UIViewController *)presenter {
    UINavigationController *screen = [[UINavigationController alloc] initWithRootViewController:[self new]];
    screen.modalPresentationStyle = UIModalPresentationPageSheet;
    // Turning the figure must not pull the sheet away
    screen.modalInPresentation = YES;
    [presenter presentViewController:screen animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = localize(@"crystall.skins", nil);
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    CKProxy *proxy = [CKProxy new];
    proxy.target = self;
    [config.userContentController addScriptMessageHandlerWithReply:proxy contentWorld:WKContentWorld.pageWorld name:@"crystall"];
    self.web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
    self.web.translatesAutoresizingMaskIntoConstraints = NO;
    self.web.navigationDelegate = self;
    self.web.opaque = NO;
    self.web.backgroundColor = UIColor.clearColor;
    self.web.scrollView.backgroundColor = UIColor.clearColor;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.web];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.web.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.web.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    NSURL *page = [NSBundle.mainBundle URLForResource:@"skins" withExtension:@"html"];
    if (page) [self.web loadFileURL:page allowingReadAccessToURL:page.URLByDeletingLastPathComponent];
}

- (void)leave {
    [self dismissViewControllerAnimated:YES completion:nil];
    // The face on Home may be another one now
    [NSNotificationCenter.defaultCenter postNotificationName:CrystallHomeNeedsRefreshNotification object:nil];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView { [webView reload]; }

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    decide(action.request.URL.isFileURL ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

#pragma mark - Saved skins

+ (NSString *)folder { return [NSString stringWithFormat:@"%s/skins", getenv("AME_HOME")]; }

static NSString *CKPicture(NSData *data) {
    return data ? [@"data:image/png;base64," stringByAppendingString:[data base64EncodedStringWithOptions:0]] : nil;
}

// A PNG of a size skins have, out of the page's data URL
static NSData *CKSkin(id text) {
    if (![text isKindOfClass:NSString.class] || ![text hasPrefix:@"data:image/png;base64,"]) return nil;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:[text substringFromIndex:22] options:0];
    if (data.length < 57 || data.length > 200000 || memcmp(data.bytes, "\x89PNG\r\n\x1a\n", 8)) return nil;
    const uint8_t *b = data.bytes;
    return b[18] == 0 && b[19] == 64 && b[22] == 0 && b[23] == 64 ? data : nil;
}

// {id, name, slim, data}, the newest first
+ (NSArray *)saved {
    NSMutableArray *list = [NSMutableArray new];
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self folder] error:nil]) {
        if (![file.pathExtension isEqualToString:@"json"]) continue;
        NSString *path = [[self folder] stringByAppendingPathComponent:file];
        NSData *text = [NSData dataWithContentsOfFile:path];
        NSDictionary *about = text ? [NSJSONSerialization JSONObjectWithData:text options:0 error:nil] : nil;
        NSString *picture = CKPicture([NSData dataWithContentsOfFile:[path.stringByDeletingPathExtension stringByAppendingPathExtension:@"png"]]);
        if (![about isKindOfClass:NSDictionary.class] || !picture) continue;
        [list addObject:@{@"id": file.stringByDeletingPathExtension, @"name": [about[@"name"] isKindOfClass:NSString.class] ? about[@"name"] : @"",
            @"slim": @([about[@"slim"] isKindOfClass:NSNumber.class] && [about[@"slim"] boolValue]), @"data": picture}];
    }
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"id"] compare:a[@"id"] options:NSNumericSearch]; }];
    return list;
}

+ (void)save:(NSDictionary *)body reply:(CKReply)reply {
    NSData *skin = CKSkin(body[@"data"]);
    if (!skin) { reply(nil, @"size"); return; }
    NSString *name = [body[@"name"] isKindOfClass:NSString.class] ? body[@"name"] : @"";
    if (name.length > 40) name = [name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:40].location];
    NSString *number = [NSString stringWithFormat:@"%lld", (long long)(NSDate.date.timeIntervalSince1970 * 1000)], *path = [[self folder] stringByAppendingPathComponent:number];
    [NSFileManager.defaultManager createDirectoryAtPath:[self folder] withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *about = [NSJSONSerialization dataWithJSONObject:@{@"name": name, @"slim": @([body[@"slim"] isEqual:@YES])} options:0 error:nil];
    NSError *error;
    if (![skin writeToFile:[path stringByAppendingPathExtension:@"png"] options:NSDataWritingAtomic error:&error] ||
        ![about writeToFile:[path stringByAppendingPathExtension:@"json"] options:NSDataWritingAtomic error:&error]) reply(nil, error.localizedDescription ?: @"disk");
    else reply(@{@"id": number}, nil);
}

+ (void)remove:(id)number reply:(CKReply)reply {
    // Only ever one of the numbers from above
    if (![number isKindOfClass:NSString.class] || ![number length] || [number rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) { reply(nil, @"id"); return; }
    for (NSString *kind in @[@"png", @"json"]) [NSFileManager.defaultManager removeItemAtPath:[[[self folder] stringByAppendingPathComponent:number] stringByAppendingPathExtension:kind] error:nil];
    reply(@{}, nil);
}

#pragma mark - Mojang

static BOOL CKCanWear(void) {
    BaseAuthenticator *account = BaseAuthenticator.current;
    return [account isKindOfClass:MicrosoftAuthenticator.class] && ![account.authData[@"profileId"] isEqual:@"00000000-0000-0000-0000-000000000000"];
}

// One request to the account's profile. done: on some thread
static void CKAsk(NSString *method, NSString *path, NSString *kind, NSData *body, NSString *token, void (^done)(NSData *data, NSInteger status, NSString *error)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[@"https://api.minecraftservices.com/minecraft/profile" stringByAppendingString:path]]];
    request.HTTPMethod = method;
    request.timeoutInterval = 30;
    [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    if (kind) [request setValue:kind forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = body;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        done(data, status, error.localizedDescription);
    }] resume];
}

// ... with a sign-in that still counts; a second try with a new one when Mojang does not take it
static void CKRequest(NSString *method, NSString *path, NSString *kind, NSData *body, BOOL again, void (^done)(NSData *data, NSString *error)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        BaseAuthenticator *account = BaseAuthenticator.current;
        if (!CKCanWear()) { done(nil, @"account"); return; }
        if (again) account.authData[@"expiresAt"] = @1;
        __block BOOL went = NO;
        [account refreshTokenWithCallback:^(id status, BOOL success) {
            // It also tells how far it is; the end comes without a text
            if (went || (success && status)) return;
            went = YES;
            NSString *token = [MicrosoftAuthenticator tokenDataOfProfile:account.authData[@"xuid"]][@"accessToken"];
            if (!success || !token.length) {
                done(nil, [status isKindOfClass:NSError.class] ? [status localizedDescription] : @"account");
                return;
            }
            CKAsk(method, path, kind, body, token, ^(NSData *data, NSInteger code, NSString *error) {
                if (code == 401 && !again) CKRequest(method, path, kind, body, YES, done);
                else if (code >= 200 && code < 300) done(data ?: NSData.data, nil);
                else done(nil, code ? @(code).stringValue : error ?: @"offline");
            });
        }];
    });
}

static NSData *CKLoad(NSString *address) {
    if (![address isKindOfClass:NSString.class]) return nil;
    // Mojang writes http, and has the same over https
    if ([address hasPrefix:@"http://"]) address = [@"https://" stringByAppendingString:[address substringFromIndex:7]];
    NSURL *url = [NSURL URLWithString:address];
    if (![url.scheme isEqualToString:@"https"]) return nil;
    __block NSData *result = nil;
    dispatch_semaphore_t wait = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && ((NSHTTPURLResponse *)response).statusCode == 200 && data.length < 2000000) result = data;
        dispatch_semaphore_signal(wait);
    }] resume];
    dispatch_semaphore_wait(wait, DISPATCH_TIME_FOREVER);
    return result;
}

static NSDictionary *CKDictionary(NSData *data) {
    id object = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [object isKindOfClass:NSDictionary.class] ? object : nil;
}

static NSArray *CKList(id object) { return [object isKindOfClass:NSArray.class] ? object : @[]; }

+ (void)account:(CKReply)reply {
    CKRequest(@"GET", @"", nil, nil, NO, ^(NSData *data, NSString *error) {
        NSDictionary *profile = CKDictionary(data);
        if (!profile) { reply(nil, error ?: @"Mojang"); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableDictionary *result = [NSMutableDictionary new];
            for (NSDictionary *skin in CKList(profile[@"skins"])) {
                if (![skin isKindOfClass:NSDictionary.class] || ![skin[@"state"] isEqual:@"ACTIVE"]) continue;
                NSString *picture = CKPicture(CKLoad(skin[@"url"]));
                if (picture) result[@"skin"] = @{@"data": picture, @"slim": @([[skin[@"variant"] description].uppercaseString isEqualToString:@"SLIM"])};
            }
            NSMutableArray *capes = [NSMutableArray new];
            for (NSDictionary *cape in CKList(profile[@"capes"])) {
                if (![cape isKindOfClass:NSDictionary.class] || ![cape[@"id"] isKindOfClass:NSString.class]) continue;
                NSString *picture = CKPicture(CKLoad(cape[@"url"]));
                if (picture) [capes addObject:@{@"id": cape[@"id"], @"name": [cape[@"alias"] isKindOfClass:NSString.class] ? cape[@"alias"] : @"", @"active": @([cape[@"state"] isEqual:@"ACTIVE"]), @"data": picture}];
            }
            result[@"capes"] = capes;
            reply(result, nil);
        });
    });
}

+ (void)wear:(NSDictionary *)body reply:(CKReply)reply {
    NSData *skin = CKSkin(body[@"data"]);
    if (!skin) { reply(nil, @"size"); return; }
    NSString *line = [@"Crystall" stringByAppendingString:[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""]];
    NSMutableData *form = [NSMutableData new];
    void (^text)(NSString *) = ^(NSString *t) { [form appendData:[t dataUsingEncoding:NSUTF8StringEncoding]]; };
    text([NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"variant\"\r\n\r\n%@\r\n", line, [body[@"slim"] isEqual:@YES] ? @"slim" : @"classic"]);
    text([NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"file\"; filename=\"skin.png\"\r\nContent-Type: image/png\r\n\r\n", line]);
    [form appendData:skin];
    text([NSString stringWithFormat:@"\r\n--%@--\r\n", line]);
    CKRequest(@"POST", @"/skins", [@"multipart/form-data; boundary=" stringByAppendingString:line], form, NO, ^(NSData *data, NSString *error) {
        if (!error) dispatch_async(dispatch_get_main_queue(), ^{
            // The small face next to the account is asked for again
            NSString *uuid = [BaseAuthenticator.current.authData[@"profileId"] stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
            if (uuid.length) [skin writeToFile:[NSString stringWithFormat:@"%s/cache/skins/%@.png", getenv("AME_HOME"), uuid] atomically:YES];
        });
        reply(error ? nil : @{}, error);
    });
}

+ (void)cape:(id)number reply:(CKReply)reply {
    BOOL on = [number isKindOfClass:NSString.class] && [number length];
    NSData *body = on ? [NSJSONSerialization dataWithJSONObject:@{@"capeId": number} options:0 error:nil] : nil;
    CKRequest(on ? @"PUT" : @"DELETE", @"/capes/active", on ? @"application/json" : nil, body, NO, ^(NSData *data, NSString *error) { reply(error ? nil : @{}, error); });
}

// The skin another player wears, which anyone may ask for
+ (void)player:(id)name reply:(CKReply)reply {
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"].invertedSet;
    if (![name isKindOfClass:NSString.class] || ![name length] || [name length] > 16 || [name rangeOfCharacterFromSet:bad].location != NSNotFound) { reply(nil, @"nobody"); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *who = CKDictionary(CKLoad([@"https://api.mojang.com/users/profiles/minecraft/" stringByAppendingString:name]));
        if (![who[@"id"] isKindOfClass:NSString.class]) { reply(nil, @"nobody"); return; }
        NSDictionary *profile = CKDictionary(CKLoad([@"https://sessionserver.mojang.com/session/minecraft/profile/" stringByAppendingString:who[@"id"]]));
        for (NSDictionary *property in CKList(profile[@"properties"])) {
            if (![property isKindOfClass:NSDictionary.class] || ![property[@"name"] isEqual:@"textures"] || ![property[@"value"] isKindOfClass:NSString.class]) continue;
            NSDictionary *textures = CKDictionary([[NSData alloc] initWithBase64EncodedString:property[@"value"] options:NSDataBase64DecodingIgnoreUnknownCharacters])[@"textures"];
            NSDictionary *skin = [textures isKindOfClass:NSDictionary.class] ? textures[@"SKIN"] : nil;
            if (![skin isKindOfClass:NSDictionary.class]) continue;
            NSString *picture = CKPicture(CKLoad(skin[@"url"]));
            NSDictionary *more = [skin[@"metadata"] isKindOfClass:NSDictionary.class] ? skin[@"metadata"] : nil;
            if (picture) {
                reply(@{@"name": [who[@"name"] isKindOfClass:NSString.class] ? who[@"name"] : name, @"data": picture, @"slim": @([more[@"model"] isEqual:@"slim"])}, nil);
                return;
            }
        }
        reply(nil, @"nobody");
    });
}

#pragma mark - Messages from the page

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(void (^)(id, NSString *))answer {
    CKReply reply = ^(id result, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) answer(nil, error);
            else answer(result ?: @{}, nil);
        });
    };
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : @{};
    NSString *action = body[@"action"];
    if ([action isEqual:@"state"]) {
        NSString *name = BaseAuthenticator.current.authData[@"username"];
        reply(@{@"lang": currentLanguageCode(), @"name": [name isKindOfClass:NSString.class] ? name : @"", @"canWear": @(CKCanWear()), @"saved": [CrystallSkins saved]}, nil);
    }
    else if ([action isEqual:@"account"]) [CrystallSkins account:reply];
    else if ([action isEqual:@"save"]) [CrystallSkins save:body reply:reply];
    else if ([action isEqual:@"remove"]) [CrystallSkins remove:body[@"id"] reply:reply];
    else if ([action isEqual:@"wear"]) [CrystallSkins wear:body reply:reply];
    else if ([action isEqual:@"cape"]) [CrystallSkins cape:body[@"id"] reply:reply];
    else if ([action isEqual:@"player"]) [CrystallSkins player:body[@"name"] reply:reply];
    else reply(nil, @"action");
}

@end
