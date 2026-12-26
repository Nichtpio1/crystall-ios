#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <WebKit/WebKit.h>
#import "LauncherNavigationController.h"
#import "LauncherProfileEditorViewController.h"
#import "MinecraftResourceUtils.h"
#import "OptiFineInstallViewController.h"
#import "UnzipKit.h"
#import "ios_uikit_bridge.h"
#import "utils.h"

@interface OptiFineInstallViewController () <WKNavigationDelegate, WKUIDelegate, UIDocumentPickerDelegate>
@property(nonatomic) WKWebView *webView;
@property(nonatomic) BOOL downloading, scrolled;
@end

@implementation OptiFineInstallViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"OptiFine";
    self.navigationItem.prompt = localize(@"crystall.optifine.how", nil);
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(leave)];
    self.webView = [[WKWebView alloc] initWithFrame:self.view.bounds];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    [self.view addSubview:self.webView];
    [self.webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://optifine.net/downloads"]]];
    [self busy:YES];
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)busy:(BOOL)busy {
    if (busy) {
        UIActivityIndicatorView *indicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [indicator startAnimating];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:indicator];
        return;
    }
    // Someone may have the file already
    UIBarButtonItem *file = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"folder"] style:UIBarButtonItemStylePlain target:self action:@selector(pick)];
    file.accessibilityLabel = localize(@"crystall.optifine.file", nil);
    self.navigationItem.rightBarButtonItem = file;
}

- (void)pick {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[[UTType typeWithFilenameExtension:@"jar"]] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.firstObject) [self install:urls.firstObject.path name:urls.firstObject.lastPathComponent];
}

#pragma mark - Their page

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (!self.downloading) [self busy:NO];
    if (self.scrolled || !self.minecraft.length || ![webView.URL.path hasPrefix:@"/downloads"]) return;
    self.scrolled = YES;
    if ([self.minecraft rangeOfString:@"^[0-9.]+$" options:NSRegularExpressionSearch].location == NSNotFound) return;
    [webView evaluateJavaScript:[NSString stringWithFormat:@"(function() {"
        "var all = document.querySelectorAll('h2');"
        "for (var i = 0; i < all.length; i++) if (all[i].textContent.trim() === 'Minecraft %@') { all[i].scrollIntoView(); return true; }"
        "return false; })()", self.minecraft] completionHandler:nil];
}

- (void)failed:(NSError *)error {
    if (!self.downloading) [self busy:NO];
    // Also reported when a tap became a download or another page
    if (error.code == NSURLErrorCancelled || [error.domain isEqualToString:@"WebKitErrorDomain"]) return;
    showDialog(localize(@"Error", nil), error.localizedDescription);
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *url = action.request.URL;
    NSString *file = nil;
    if ([url.scheme isEqualToString:@"https"] && ([url.host isEqualToString:@"optifine.net"] || [url.host hasSuffix:@".optifine.net"]) && [url.path hasPrefix:@"/downloadx"]) {
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) if ([item.name isEqualToString:@"f"]) file = item.value;
    }
    decide(file ? WKNavigationActionPolicyCancel : WKNavigationActionPolicyAllow);
    if (file) [self download:url name:file];
}

// Links that want a new window stay in this one
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    [webView loadRequest:action.request];
    return nil;
}

- (void)download:(NSURL *)url name:(NSString *)name {
    if (self.downloading) return;
    self.downloading = YES;
    [self busy:YES];
    self.webView.userInteractionEnabled = NO;
    self.webView.alpha = .5;
    __weak OptiFineInstallViewController *page = self;
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"optifine.jar"];
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        BOOL done = NO;
        if (location && status == 200) {
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            done = [NSFileManager.defaultManager moveItemAtPath:location.path toPath:path error:&error];
        }
        NSString *problem = error.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld", (long)status];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!page || page.navigationController.topViewController != page) return;
            page.downloading = NO;
            [page busy:NO];
            page.webView.userInteractionEnabled = YES;
            page.webView.alpha = 1;
            if (done) [page install:path name:name];
            else showDialog(localize(@"Error", nil), problem);
        });
    }] resume];
}

#pragma mark - The version

- (void)install:(NSString *)path name:(NSString *)name {
    NSRegularExpression *form = [NSRegularExpression regularExpressionWithPattern:@"OptiFine_([0-9]+(?:\\.[0-9]+)+)_([A-Za-z0-9_]+)" options:0 error:nil];
    NSTextCheckingResult *match = [form firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
    UZKArchive *jar = [[UZKArchive alloc] initWithPath:path error:nil];
    NSArray<NSString *> *files = [jar listFilenames:nil];
    if (!match || ![files containsObject:@"optifine/OptiFineTweaker.class"]) {
        showDialog(localize(@"Error", nil), localize(@"crystall.optifine.wrong", nil));
        return;
    }
    NSString *minecraft = [name substringWithRange:[match rangeAtIndex:1]], *edition = [name substringWithRange:[match rangeAtIndex:2]];
    NSString *full = [NSString stringWithFormat:@"%@_%@", minecraft, edition], *versionId = [NSString stringWithFormat:@"%@-OptiFine_%@", minecraft, edition];

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *libraries = [NSString stringWithFormat:@"%s/libraries", getenv("GAME_DIR")];
    NSString *(^place)(NSString *, NSString *) = ^(NSString *what, NSString *version) {
        NSString *target = [NSString stringWithFormat:@"%@/optifine/%@/%@/%@-%@.jar", libraries, what, version, what, version];
        [fm createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [fm removeItemAtPath:target error:nil];
        return target;
    };
    NSError *error = nil;
    BOOL ok = [fm copyItemAtPath:path toPath:place(@"OptiFine", full) error:&error];

    // Newer ones bring the thing that starts them along
    NSString *wrapper = @"net.minecraft:launchwrapper:1.12";
    NSData *note = [files containsObject:@"launchwrapper-of.txt"] ? [jar extractDataFromFile:@"launchwrapper-of.txt" error:nil] : nil;
    NSString *number = [[[NSString alloc] initWithData:note ?: NSData.data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (ok && number.length && [number rangeOfString:@"^[0-9.]+$" options:NSRegularExpressionSearch].location != NSNotFound) {
        NSData *inside = [jar extractDataFromFile:[NSString stringWithFormat:@"launchwrapper-of-%@.jar", number] error:nil];
        ok = inside && [inside writeToFile:place(@"launchwrapper-of", number) options:NSDataWritingAtomic error:&error];
        wrapper = [@"optifine:launchwrapper-of:" stringByAppendingString:number];
    }

    NSMutableDictionary *json = @{@"id": versionId, @"inheritsFrom": minecraft, @"type": @"release", @"mainClass": @"net.minecraft.launchwrapper.Launch",
        @"libraries": @[@{@"name": [@"optifine:OptiFine:" stringByAppendingString:full]}, @{@"name": wrapper}],
        @"arguments": @{@"game": @[@"--tweakClass", @"optifine.OptiFineTweaker"]}}.mutableCopy;
    // Crystall picks things by the date of Minecraft itself
    NSDictionary *base = (id)[MinecraftResourceUtils findVersion:minecraft inList:remoteVersionList];
    if ([base isKindOfClass:NSDictionary.class] && base[@"releaseTime"]) json[@"releaseTime"] = json[@"time"] = base[@"releaseTime"];
    NSString *jsonPath = [NSString stringWithFormat:@"%1$s/versions/%2$@/%2$@.json", getenv("GAME_DIR"), versionId];
    [fm createDirectoryAtPath:jsonPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    if (ok) error = saveJSONToFile(json, jsonPath);
    if (!ok || error) {
        showDialog(localize(@"Error", nil), error.localizedDescription ?: localize(@"crystall.optifine.wrong", nil));
        return;
    }
    NSLog(@"[OptiFine] Made version %@", versionId);
    if (![MinecraftResourceUtils findVersion:versionId inList:localVersionList]) [localVersionList addObject:@{@"id": versionId, @"type": @"custom"}];
    LauncherProfileEditorViewController *editor = [LauncherProfileEditorViewController new];
    editor.profile = @{@"name": [NSString stringWithFormat:@"OptiFine %@", minecraft], @"lastVersionId": versionId}.mutableCopy;
    [self.navigationController pushViewController:editor animated:YES];
}

@end
