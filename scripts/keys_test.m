// clang -fobjc-arc -framework Foundation Natives/CrystallKeys.m scripts/keys_test.m && ./a.out
#import "../Natives/CrystallKeys.h"

static int bad;
static void Check(NSString *text, NSString *wanted) {
    NSString *is = CrystallHideKeys(text);
    if ([is isEqualToString:wanted]) return;
    bad++;
    printf("FAILED %s\n   is %s\n", wanted.UTF8String, is.UTF8String);
}

int main(void) { @autoreleasepool {
    Check(@"NSErrorFailingURLKey=https://login.live.com/oauth20_token.srf?client_id=0402b5328&grant_type=refresh_token&redirect_url=https%3A//x&refresh_token=M.C550_BL2.0.U.-Abc%2Adef%21x&scope=service, NSUnderlying",
        @"NSErrorFailingURLKey=https://login.live.com/oauth20_token.srf?client_id=0402b5328&grant_type=refresh_token&redirect_url=https%3A//x&refresh_token=(hidden)&scope=service, NSUnderlying");
    Check(@"{\"access_token\": \"eyJabcdefgh.ijk\",\"expires_in\":86400}", @"{\"access_token\": \"(hidden)\",\"expires_in\":86400}");
    Check(@"srf?code=M.C550_BL2.2.U.abcdef&lc=1031", @"srf?code=(hidden)&lc=1031");
    Check(@"Exit code: 1234567, error code=-1011234", @"Exit code: 1234567, error code=-1011234");
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSMutableData *log = [NSMutableData dataWithBytes:"a\xff\xfe refresh_token=" length:18], *wanted = [log mutableCopy];
    [log appendData:[@"M.C550_secret\nend" dataUsingEncoding:NSUTF8StringEncoding]];
    [wanted appendData:[@"(hidden)\nend" dataUsingEncoding:NSUTF8StringEncoding]];
    [log writeToFile:path atomically:YES];
    CrystallHideKeysInFile(path);
    if (![[NSData dataWithContentsOfFile:path] isEqualToData:wanted]) { bad++; printf("FAILED the file\n"); }
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    printf(bad ? "%d failed\n" : "Keys are hidden\n", bad);
    return bad != 0;
} }
