#import "CrystallKeys.h"

NSString *CrystallHideKeys(NSString *text) {
    if (!text.length) return text;
    static NSRegularExpression *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // In an address, in JSON or in a form: refresh_token=..., "access_token":"...", ?code=...
        keys = [NSRegularExpression regularExpressionWithPattern:@"((?:(?:refresh|access|id)_token\"?|[?&]code)\\s*[=:]\\s*\"?)[^\\s&\"',}]{6,}" options:NSRegularExpressionCaseInsensitive error:nil];
    });
    return [keys stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"$1(hidden)"];
}

void CrystallHideKeysInFile(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (![data rangeOfData:[@"_token" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, data.length)].length) return;
    // Latin 1 keeps every byte as it is, whatever a game wrote
    NSString *text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding], *clean = CrystallHideKeys(text);
    if (clean && ![clean isEqualToString:text]) [[clean dataUsingEncoding:NSISOLatin1StringEncoding] writeToFile:path atomically:YES];
}
