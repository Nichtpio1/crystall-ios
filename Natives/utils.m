#import <SafariServices/SafariServices.h>

#include "jni.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <dirent.h>
#include <sys/mman.h>

#include "utils.h"
#import "LauncherPreferences.h"

CFTypeRef SecTaskCopyValueForEntitlement(void* task, NSString* entitlement, CFErrorRef  _Nullable *error);
void* SecTaskCreateFromSelf(CFAllocatorRef allocator);

BOOL getEntitlementValue(NSString *key) {
    void *secTask = SecTaskCreateFromSelf(NULL);
    if (!secTask) return NO;
    id value = (__bridge_transfer id)SecTaskCopyValueForEntitlement(secTask, key, nil);
    CFRelease(secTask);
    if (value == nil) {
        return NO;
    }
    return ![value isKindOfClass:NSNumber.class] || [value boolValue];
}

BOOL isJITEnabled(BOOL checkCSFlags) {
    if (!checkCSFlags && (getEntitlementValue(@"dynamic-codesigning") || isJailbroken)) {
        return YES;
    }

    int flags;
    csops(getpid(), 0, &flags, sizeof(flags));
    if ((flags & CS_DEBUGGED) == 0) {
        return NO;
    }
    if (!DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
        // Device below iOS 26 or without TXM is sufficient at this point
        return YES;
    }
    // Device with iOS 26+ and TXM requires a debugger attached for JIT script to bypass TXM restrictions
    return JIT26IsLikelyDebuggerKeepAttached();
}

void openLink(UIViewController* sender, NSURL* link) {
    // The web view ends the app for anything else
    if (![@[@"http", @"https"] containsObject:link.scheme.lowercaseString ?: @""]) {
        NSLog(@"[Link] Not a web address: %@", link);
        return;
    }
    if (NSClassFromString(@"SFSafariViewController") == nil) {
        NSData *data = [link.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
        CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
        [filter setValue:data forKey:@"inputMessage"];
        UIImage *image = [UIImage imageWithCIImage:filter.outputImage scale:1.0 orientation:UIImageOrientationUp];
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(300, 300), NO, 0.0);
        CGRect frame = CGRectMake(0, 0, 300, 300);
        [image drawInRect:frame];
        UIImageView *imageView = [[UIImageView alloc] initWithFrame:frame];
        imageView.image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();

        UIAlertController* alert = [UIAlertController alertControllerWithTitle:nil
            message:link.absoluteString
            preferredStyle:UIAlertControllerStyleAlert];

        UIViewController *vc = UIViewController.new;
        vc.view = imageView;
        [alert setValue:vc forKey:@"contentViewController"];

        UIAlertAction* doneAction = [UIAlertAction actionWithTitle:localize(@"Done", nil) style:UIAlertActionStyleCancel handler:nil];
        [alert addAction:doneAction];
        [sender presentViewController:alert animated:YES completion:nil];
    } else {
        SFSafariViewController *vc = [[SFSafariViewController alloc] initWithURL:link];
        [sender presentViewController:vc animated:YES completion:nil];
    }
}

NSMutableDictionary* parseJSONFromFile(NSString *path) {
    NSError *error;

    NSString *content = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&error];
    if (content == nil) {
        NSLog(@"[ParseJSON] Error: could not read %@: %@", path, error.localizedDescription);
        return @{@"NSErrorObject": error}.mutableCopy;
    }

    NSData* data = [content dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&error];
    if (error) {
        NSLog(@"[ParseJSON] Error: could not parse JSON: %@", error.localizedDescription);
        return @{@"NSErrorObject": error}.mutableCopy;
    }
    // A list or a single value is valid JSON too, but every caller asks it for keys
    if (![dict isKindOfClass:NSMutableDictionary.class]) {
        NSLog(@"[ParseJSON] Error: %@ does not contain an object", path);
        return @{@"NSErrorObject": [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]}.mutableCopy;
    }
    return dict;
}

NSError* saveJSONToFile(NSDictionary *dict, NSString *path) {
    // Writing anything else throws instead of returning an error
    if (!dict || ![NSJSONSerialization isValidJSONObject:dict]) {
        return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
    }
    // TODO: handle rename
    NSError *error;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:dict options:NSJSONWritingPrettyPrinted error:&error];
    if (jsonData == nil) {
        return error;
    }
    BOOL success = [jsonData writeToFile:path options:NSDataWritingAtomic error:&error];
    if (!success) {
        return error;
    }
    return nil;
}

// The language picked in Settings > General, or nil when Crystall follows the iPad's language.
static NSString* chosenLanguage(void) {
    id chosen = getPrefObject(@"general.language");
    if ([chosen isKindOfClass:NSString.class] && ![chosen isEqualToString:@"system"]) {
        return chosen;
    }
    return nil;
}

NSString* currentLanguageCode(void) {
    return chosenLanguage() ?: NSBundle.mainBundle.preferredLocalizations.firstObject ?: @"en";
}

static NSBundle* languageBundle(NSString *code) {
    static NSMutableDictionary<NSString *, id> *bundles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bundles = [NSMutableDictionary new];
    });
    @synchronized (bundles) {
        id bundle = bundles[code];
        if (!bundle) {
            NSString *path = [NSBundle.mainBundle pathForResource:code ofType:@"lproj"];
            bundle = (path ? [NSBundle bundleWithPath:path] : nil) ?: (id)NSNull.null;
            bundles[code] = bundle;
        }
        return bundle == NSNull.null ? nil : bundle;
    }
}

NSString* localize(NSString* key, NSString* comment) {
    NSString *code = currentLanguageCode();
    NSString *value = [languageBundle(code) localizedStringForKey:key value:nil table:nil] ?: key;
    if ([value isEqualToString:key] && ![code isEqualToString:@"en"]) {
        value = [languageBundle(@"en") localizedStringForKey:key value:nil table:nil] ?: key;
        // UIKit's strings follow the iPad's language, so only use them when Crystall does too
        if ([value isEqualToString:key] && !chosenLanguage()) {
            value = [[NSBundle bundleWithIdentifier:@"com.apple.UIKit"] localizedStringForKey:key value:nil table:nil];
        }
    }

    return value;
}

void customNSLog(const char *file, int lineNumber, const char *functionName, NSString *format, ...)
{
    va_list ap; 
    va_start (ap, format);
    NSString *body = [[NSString alloc] initWithFormat:format arguments:ap];
    printf("%s", [body UTF8String]);
    if (![format hasSuffix:@"\n"]) {
        printf("\n");
    }
    va_end (ap);
}

CGFloat MathUtils_dist(CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2) {
    const CGFloat x = (x2 - x1);
    const CGFloat y = (y2 - y1);
    return (CGFloat) hypot(x, y);
}

//Ported from https://www.arduino.cc/reference/en/language/functions/math/map/
CGFloat MathUtils_map(CGFloat x, CGFloat in_min, CGFloat in_max, CGFloat out_min, CGFloat out_max) {
    return (x - in_min) * (out_max - out_min) / (in_max - in_min) + out_min;
}

CGFloat dpToPx(CGFloat dp) {
    CGFloat screenScale = [[UIScreen mainScreen] scale];
    return dp * screenScale;
}

CGFloat pxToDp(CGFloat px) {
    CGFloat screenScale = [[UIScreen mainScreen] scale];
    return px / screenScale;
}

void setButtonPointerInteraction(UIButton *button) {
    button.pointerInteractionEnabled = YES;
    button.pointerStyleProvider = ^ UIPointerStyle* (UIButton* button, UIPointerEffect* proposedEffect, UIPointerShape* proposedShape) {
        UITargetedPreview *preview = [[UITargetedPreview alloc] initWithView:button];
        return [NSClassFromString(@"UIPointerStyle") styleWithEffect:[NSClassFromString(@"UIPointerHighlightEffect") effectWithPreview:preview] shape:proposedShape];
    };
}

// Both JIT scripts' CMD_DETACH: the attached debugger lets go of the app.
__attribute__((noinline,optnone,naked))
void JIT26DetachDebugger(void) {
    asm("mov x16, #0 \n"
        "brk #0xf00d \n"
        "ret");
}
__attribute__((noinline,optnone,naked))
void* JIT26CreateRegionLegacy(size_t len) {
    asm("brk #0x69 \n"
        "ret");
}
__attribute__((noinline,optnone,naked))
void* JIT26PrepareRegion(void *addr, size_t len) {
    asm("mov x16, #1 \n"
        "brk #0xf00d \n"
        "ret");
}
__attribute__((noinline,optnone,naked))
void BreakSendJITScript(char* script, size_t len) {
   asm("mov x16, #2 \n"
       "brk #0xf00d \n"
       "ret");
}
__attribute__((noinline,optnone,naked))
void JIT26SetDetachAfterFirstBr(BOOL value) {
   asm("mov x16, #3 \n"
       "brk #0xf00d \n"
       "ret");
}
__attribute__((noinline,optnone,naked))
void JIT26PrepareRegionForPatching(void *addr, size_t size) {
   asm("mov x16, #4 \n"
       "brk #0xf00d \n"
       "ret");
}
void JIT26SendJITScript(NSString* script) {
    NSCAssert(script, @"Script must not be nil");
    BreakSendJITScript((char*)script.UTF8String, [script lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

BOOL JIT26IsLikelyDebuggerKeepAttached(void) {
    // getppid() always return launchd PID (1) unless debugger is actively attached
    return getppid() != 1;
}

BOOL DeviceCanCreateRXMap(void) {
    // This is only guaranteed to be accurate when JIT is already enabled. Obviously this is only useful for vphone and similar internal environments where JIT is always enabled.
    uint32_t *map = mmap(NULL, getpagesize(), PROT_READ | PROT_WRITE, MAP_ANONYMOUS | MAP_SHARED, -1, 0);
    assert(map != MAP_FAILED);
    *map = 0xFFFFFFFF;
    int ret = mprotect(map, getpagesize(), PROT_READ | PROT_EXEC) | mprotect(map, getpagesize(), PROT_READ | PROT_EXEC);
    munmap(map, getpagesize());
    return ret == 0;
}

BOOL DeviceHasTXMReal(void) {
    DIR *d = opendir("/private/preboot");
    if(!d) {
        // /private/preboot is not accessible in 27.0 and 26.6?, fallback to speculation
        NSUInteger (*MGGetSInt64Answer)(NSString *) = dlsym(RTLD_DEFAULT, "MGGetSInt64Answer");
        NSUInteger chipID = MGGetSInt64Answer(@"ChipID");
        switch(chipID) {
            case 0x8020: // A12
            case 0x8027: // A12X/Z
                return NO;
            case 0x8030: // A13
            case 0x8101: // A14
            case 0x8103: // M1
                if (@available(iOS 27.0, *)) return YES; return NO;
            default:
                if (@available(iOS 19.0, *)) return YES; return NO;
        }
    }
    // deterministically detect TXM for 17.0-26.5?
    struct dirent *dir;
    char txmPath[PATH_MAX];
    while ((dir = readdir(d)) != NULL) {
        if(strlen(dir->d_name) == 96) {
            snprintf(txmPath, sizeof(txmPath), "/private/preboot/%s/usr/standalone/firmware/FUD/Ap,TrustedExecutionMonitor.img4", dir->d_name);
            break;
        }
    }
    closedir(d);
    return access(txmPath, F_OK) == 0;
}
// Thin wrapper of DeviceHasJITFlags to respect overriden flag
__exported BOOL DeviceHasTXM(void) {
    return DeviceHasJITFlags(JIT_FLAG_HAS_TXM);
}

JITFlags DeviceGetJITFlags(BOOL refresh) {
    static JITFlags cachedFlags = 0;
    static dispatch_once_t onceToken;
    if (refresh) onceToken = 0;
    dispatch_once(&onceToken, ^{
        const char *s = getenv("JIT_FLAGS");
        if (s) {
            if (s[0] == '0' && tolower(s[1]) == 'b') {
                cachedFlags = strtoul(s + 2, NULL, 2);
            } else {
                cachedFlags = strtoul(s, NULL, 0);
            }
            NSLog(@"[JIT] Using overridden JIT flags: 0x%X", cachedFlags);
            return;
        }
        
        if (@available(iOS 26.0, *)) {
            cachedFlags |= JIT_FLAG_IS_IOS_26;
            if (!DeviceCanCreateRXMap()) {
                cachedFlags |= JIT_FLAG_FORCE_MIRRORED;
            }
        }
        if (DeviceHasTXMReal()) {
            cachedFlags |= JIT_FLAG_HAS_TXM;
        }
        
        if (refresh) NSLog(@"[JIT] Using computed JIT flags: 0x%X", cachedFlags);
    });
    return cachedFlags;
}
BOOL DeviceHasJITFlags(JITFlags flags) {
    return (DeviceGetJITFlags(NO) & flags) == flags;
}

static const char *CrystallSwitchReserveName = "CRYSTALLNX_RESERVE";
static const char *CrystallSwitchJITPoolName = "CRYSTALLNX_JIT_POOL";

// The emulator's JIT memory (512 MB) has to lie below 64 GB: StikDebug and StikJIT write a page's address with
// 9 hex digits when they prepare it. Later in the launch the .NET runtime and the emulator take that room, so
// it is reserved now (no access) and Crystall NX maps its JIT regions inside it.
void CrystallReserveSwitchJITPool(void) {
    const size_t size = 544ull << 20;
    const uintptr_t limit = 0x1000000000ull;
    // From the top down, right under the limit: the room below stays in one piece (the game needs 4 GB of it)
    for (uintptr_t hint = limit - size; hint >= 0x100000000ull; hint -= 0x40000000ull) {
        void *map = mmap((void *)hint, size, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
        if (map == MAP_FAILED) continue;
        uintptr_t at = (uintptr_t)map;
        if (at >= hint && at + size <= limit) {
            char value[64];
            snprintf(value, sizeof(value), "%llx:%llx", (unsigned long long)at, (unsigned long long)size);
            setenv(CrystallSwitchJITPoolName, value, 1);
            return;
        }
        munmap(map, size);
    }
    NSLog(@"[Switch] No room below 64 GB for the JIT memory");
}

void CrystallReserveSwitchAddressSpace(void) {
    // The Switch games' guest RAM (4 GB) and the page table of a 39-bit address space
    // ((2^39 / 4 KB) * 8 bytes = 1 GB, plus a page): one piece, so the 4 GB can't be split up
    size_t size = (5ull << 30) + (1ull << 20);
    void *map = mmap(NULL, size, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (map == MAP_FAILED) {
        NSLog(@"[Switch] Could not reserve the address space for Switch games");
        return;
    }
    char value[64];
    snprintf(value, sizeof(value), "%llx:%llx", (unsigned long long)(uintptr_t)map, (unsigned long long)size);
    setenv(CrystallSwitchReserveName, value, 1);
}

void CrystallReleaseSwitchAddressSpace(void) {
    const char *value = getenv(CrystallSwitchReserveName);
    unsigned long long address = 0, size = 0;
    if (value && sscanf(value, "%llx:%llx", &address, &size) == 2 && address && size) {
        munmap((void *)(uintptr_t)address, (size_t)size);
    }
    unsetenv(CrystallSwitchReserveName);
    value = getenv(CrystallSwitchJITPoolName);
    if (value && sscanf(value, "%llx:%llx", &address, &size) == 2 && address && size) {
        munmap((void *)(uintptr_t)address, (size_t)size);
    }
    unsetenv(CrystallSwitchJITPoolName);
}
