#import "CrystallCrashHelp.h"
#import "CrystallReport.h"
#import "CrystallCrashReason.h"
#import "CrystallQuickInstall.h"
#import "LauncherPreferences.h"
#import "UnzipKit.h"
#import "utils.h"

static NSString *Say(NSString *key) { return localize([@"crystall.crash." stringByAppendingString:key], nil); }

@implementation CrystallCrashHelp

// Only the end: a long session writes a lot
static NSString *Log(void) {
    NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:[NSString stringWithFormat:@"%s/latestlog.txt", getenv("AME_HOME")]];
    unsigned long long size = 0, most = 2 << 20;
    if (![file seekToEndReturningOffset:&size error:nil]) return nil;
    [file seekToOffset:size > most ? size - most : 0 error:nil];
    NSData *data = [file readDataUpToLength:(NSUInteger)most error:nil];
    [file closeAndReturnError:nil];
    if (!data) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

// The mod's file by the id written in it, or nil (it may be inside another mod)
static NSString *FileOf(NSString *mod, NSString *folder) {
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]) { @autoreleasepool {
        if (![name.pathExtension.lowercaseString isEqualToString:@"jar"]) continue;
        UZKArchive *jar = [[UZKArchive alloc] initWithPath:[folder stringByAppendingPathComponent:name] error:nil];
        for (NSString *inside in @[@"fabric.mod.json", @"quilt.mod.json", @"META-INF/mods.toml", @"META-INF/neoforge.mods.toml"]) {
            NSData *data = [jar extractDataFromFile:inside error:nil];
            NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            if (!text) continue;
            NSString *pattern = [inside hasSuffix:@".toml"] ? @"modId\\s*=\\s*[\"']([\\w-]+)[\"']" : @"\"id\"\\s*:\\s*\"([\\w-]+)\"";
            NSRegularExpression *search = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
            NSTextCheckingResult *first = [search firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
            if (first && [[text substringWithRange:[first rangeAtIndex:1]] isEqualToString:mod]) return name;
        }
    } }
    return nil;
}

static BOOL SwitchOff(NSString *file, NSString *folder) {
    NSString *path = [folder stringByAppendingPathComponent:file], *off = [path stringByAppendingString:@".disabled"];
    [NSFileManager.defaultManager removeItemAtPath:off error:nil];
    return [NSFileManager.defaultManager moveItemAtPath:path toPath:off error:nil];
}

+ (void)tell:(NSString *)title text:(NSString *)text from:(UIViewController *)screen close:(void (^)(void))close {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:Say(@"log") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *leave = [UIAlertAction actionWithTitle:Say(@"close") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { close(); }];
    [alert addAction:leave];
    alert.preferredAction = leave;
    [screen presentViewController:alert animated:YES completion:nil];
}

// Mods to get; those that are there in the wrong version step aside first and come back if there is no other
+ (void)get:(NSArray<NSString *> *)ids old:(NSDictionary<NSString *, NSString *> *)old folder:(NSString *)folder from:(UIViewController *)screen close:(void (^)(void))close {
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:Say(@"getting") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [screen presentViewController:wait animated:YES completion:^{
        for (NSString *file in old.allValues) SwitchOff(file, folder);
        [CrystallQuickInstall installMods:ids done:^(NSArray<NSString *> *failed, NSString *error) {
            NSFileManager *fm = NSFileManager.defaultManager;
            for (NSString *mod in failed) {
                NSString *path = old[mod] ? [folder stringByAppendingPathComponent:old[mod]] : nil;
                if (path && ![fm fileExistsAtPath:path]) [fm moveItemAtPath:[path stringByAppendingString:@".disabled"] toPath:path error:nil];
            }
            [wait dismissViewControllerAnimated:YES completion:^{
                if (!failed.count) [self tell:Say(@"done") text:Say(@"again") from:screen close:close];
                else [self tell:Say(@"not_done") text:[NSString stringWithFormat:Say(@"not_found"), [failed componentsJoinedByString:@", "], error ?: @""] from:screen close:close];
            }];
        }];
    }];
}

+ (void)showFrom:(UIViewController *)screen close:(void (^)(void))close {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *log = Log(), *folder = [[CrystallQuickInstall gameFolder] stringByAppendingPathComponent:@"mods"];
        CrystallCrashReason *reason = log ? [CrystallCrashReason in:log] : nil;
        if (!reason) return;
        NSLog(@"[CrashHelp] %@: %@", reason.kind, [reason.names componentsJoinedByString:@", "]);
        if ([reason.kind isEqualToString:@"compiler"]) setPrefBool(@"internal.java8_quick", YES); // see JavaLauncher
        NSMutableDictionary *old = [NSMutableDictionary new], *off = [NSMutableDictionary new];
        for (NSString *mod in reason.replace) old[mod] = FileOf(mod, folder);
        for (NSString *mod in reason.off) off[mod] = FileOf(mod, folder);
        // Bundled in another mod: only its own new version would help, and that is not known
        NSMutableArray *get = [reason.missing mutableCopy];
        [get addObjectsFromArray:old.allKeys];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!screen.view.window) return;
            NSString *names = [reason.names componentsJoinedByString:@", "], *text = Say(reason.kind);
            if (reason.names.count) text = [text stringByReplacingOccurrencesOfString:@"%@" withString:names];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:Say(@"title") message:text preferredStyle:UIAlertControllerStyleAlert];
            void (^add)(NSString *, void (^)(void)) = ^(NSString *title, void (^work)(void)) {
                UIAlertAction *action = [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { work(); }];
                [alert addAction:action];
                if (!alert.preferredAction) alert.preferredAction = action;
            };
            if (get.count) add(Say(reason.missing.count ? @"fix.get" : @"fix.version"), ^{ [self get:get old:old folder:folder from:screen close:close]; });
            NSArray<NSString *> *files = off.count ? off.allValues : [reason.kind isEqualToString:@"version"] || [reason.kind isEqualToString:@"old"] ? old.allValues : @[];
            // A damaged file is known by its name
            if ([reason.kind isEqualToString:@"broken"] && [NSFileManager.defaultManager fileExistsAtPath:[folder stringByAppendingPathComponent:reason.names[0]]]) files = @[reason.names[0]];
            if (files.count) add([NSString stringWithFormat:Say(@"fix.off"), [files componentsJoinedByString:@", "]], ^{
                BOOL good = YES;
                for (NSString *file in files) good &= SwitchOff(file, folder);
                [self tell:Say(good ? @"done" : @"not_done") text:good ? Say(@"again") : nil from:screen close:close];
            });
            if ([reason.kind isEqualToString:@"memory"] || [reason.kind isEqualToString:@"toomuch"]) {
                float all = NSProcessInfo.processInfo.physicalMemory >> 20;
                BOOL more = [reason.kind isEqualToString:@"memory"];
                float now = getPrefBool(@"java.auto_ram") ? all * 0.25f : getPrefFloat(@"java.allocated_memory");
                float next = roundf(more ? MIN(now * 1.35f, all * 0.45f) : now * 0.7f);
                if (more ? next > now + 64 : next > 700) add([NSString stringWithFormat:Say(@"fix.memory"), (int)next], ^{
                    setPrefBool(@"java.auto_ram", NO);
                    setPrefFloat(@"java.allocated_memory", next);
                    [self tell:Say(@"done") text:Say(@"again") from:screen close:close];
                });
            }
            [alert addAction:[UIAlertAction actionWithTitle:localize(@"crystall.report", nil) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [CrystallReport openForMinecraft]; }]];
            [alert addAction:[UIAlertAction actionWithTitle:Say(@"log") style:UIAlertActionStyleCancel handler:nil]];
            [screen presentViewController:alert animated:YES completion:nil];
        });
    });
}

@end
