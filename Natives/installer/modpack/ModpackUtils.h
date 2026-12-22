#import <Foundation/Foundation.h>
#import "UnzipKit.h"

@interface ModpackUtils : NSObject

+ (void)archive:(UZKArchive *)archive extractDirectory:(NSString *)dir toPath:(NSString *)path error:(NSError **)error;
// Whether a path from a pack stays inside the pack's folder
+ (BOOL)isSafePath:(id)path;
+ (NSDictionary *)infoForDependencies:(NSDictionary *)dependency;

// A pack's folder holds this marker from the start of its install until every file has arrived and been checked
+ (NSString *)incompleteMarkerIn:(NSString *)gameDir;
+ (void)markPackIncomplete:(NSString *)gameDir;
+ (void)markPackComplete:(NSString *)gameDir;
+ (BOOL)packIsIncomplete:(NSString *)gameDir;

@end
