#import "installer/FabricUtils.h"
#import "ModpackUtils.h"

@implementation ModpackUtils

+ (NSString *)incompleteMarkerIn:(NSString *)gameDir {
    return [gameDir stringByAppendingPathComponent:@".crystall-pack-incomplete"];
}

+ (void)markPackIncomplete:(NSString *)gameDir {
    [NSFileManager.defaultManager createDirectoryAtPath:gameDir withIntermediateDirectories:YES attributes:nil error:nil];
    [NSData.data writeToFile:[self incompleteMarkerIn:gameDir] atomically:YES];
}

+ (void)markPackComplete:(NSString *)gameDir {
    [NSFileManager.defaultManager removeItemAtPath:[self incompleteMarkerIn:gameDir] error:nil];
    NSLog(@"[Modpack] Every file of %@ has arrived", gameDir.lastPathComponent);
}

+ (BOOL)packIsIncomplete:(NSString *)gameDir {
    return [NSFileManager.defaultManager fileExistsAtPath:[self incompleteMarkerIn:gameDir]];
}

+ (void)archive:(UZKArchive *)archive extractDirectory:(NSString *)dir toPath:(NSString *)path error:(NSError *__autoreleasing*)error {
    [archive performOnFilesInArchive:^(UZKFileInfo *fileInfo, BOOL *stop) {
        if (![fileInfo.filename hasPrefix:[dir stringByAppendingString:@"/"]] ||
            fileInfo.filename.length <= dir.length + 1 || ![self isSafePath:fileInfo.filename]) {
            return;
        }
        NSString *fileName = [fileInfo.filename substringFromIndex:dir.length+1];
        NSString *destItemPath = [path stringByAppendingPathComponent:fileName];
        NSString *destDirPath = fileInfo.isDirectory ? destItemPath : destItemPath.stringByDeletingLastPathComponent;
        BOOL createdDir = [NSFileManager.defaultManager createDirectoryAtPath:destDirPath
            withIntermediateDirectories:YES
            attributes:nil error:error];
        if (!createdDir) {
            *stop = YES;
            return;
        } else if (fileInfo.isDirectory) {
            return;
        }

        NSData *data = [archive extractData:fileInfo error:error];
        BOOL written = [data writeToFile:destItemPath options:NSDataWritingAtomic error:error];
        *stop = !data || !written;
        if (!*stop) {
            NSLog(@"[ModpackDL] Extracted %@", fileInfo.filename);
        }
    } error:error];
}

+ (BOOL)isSafePath:(id)path {
    return [path isKindOfClass:NSString.class] && [path length] > 0 && ![path hasPrefix:@"/"]
        && ![[path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"].pathComponents containsObject:@".."];
}

+ (NSDictionary *)infoForDependencies:(NSDictionary *)dependency {
    NSMutableDictionary *info = [NSMutableDictionary new];
    NSString *minecraftVersion = dependency[@"minecraft"];
    if (dependency[@"forge"]) {
        info[@"id"] = [NSString stringWithFormat:@"%@-forge-%@", minecraftVersion, dependency[@"forge"]];
    } else if (dependency[@"neoforge"]) {
        // The id NeoForge's installer gives its version; Play installs it when it is missing
        info[@"id"] = [NSString stringWithFormat:@"neoforge-%@", dependency[@"neoforge"]];
    } else if (dependency[@"fabric-loader"]) {
        info[@"id"] = [NSString stringWithFormat:@"fabric-loader-%@-%@", dependency[@"fabric-loader"], minecraftVersion];
        info[@"json"] = [NSString stringWithFormat:FabricUtils.endpoints[@"Fabric"][@"json"], minecraftVersion, dependency[@"fabric-loader"]];
    } else if (dependency[@"quilt-loader"]) {
        info[@"id"] = [NSString stringWithFormat:@"quilt-loader-%@-%@", dependency[@"quilt-loader"], minecraftVersion];
        info[@"json"] = [NSString stringWithFormat:FabricUtils.endpoints[@"Quilt"][@"json"], minecraftVersion, dependency[@"quilt-loader"]];
    } else if (minecraftVersion) {
        info[@"id"] = minecraftVersion; // a pack without a mod loader
    }
    return info;
}

@end
