// Lines as the mod loaders write them, with made-up mods
#import "../Natives/CrystallCrashReason.h"
static int bad;
static void Try(NSString *log, NSString *kind, NSArray *names, NSArray *missing, NSArray *replace, NSArray *off) {
    CrystallCrashReason *r = [CrystallCrashReason in:log];
    BOOL ok = kind ? [r.kind isEqual:kind] && [r.names isEqual:names] && [r.missing isEqual:missing] && [r.replace isEqual:replace] && [r.off isEqual:off] : r == nil;
    printf("%s%s\n", ok ? "ok      " : "FAILED  ", (kind ?: @"nothing").UTF8String);
    if (!ok) { bad++; printf("        %s\n", [NSString stringWithFormat:@"%@ %@ %@ %@ %@", r.kind, r.names, r.missing, r.replace, r.off].UTF8String); }
}
int main(void) { @autoreleasepool {
    Try(@"[12:00:00] [main/ERROR]: Incompatible mods found!\n - Mod 'Mod Menu' (modmenu) 17.0.0 requires any version of fabric-api, which is missing!\n - Mod 'Other One' (other-one) 2.1 requires version 0.140.0 or later of mod 'Fabric API' (fabric-api), which is missing!\n",
        @"missing", @[@"fabric-api", @"Fabric API"], @[@"fabric-api"], @[], @[]);
    Try(@" - Mod 'Iris' (iris) 1.10 requires version 0.8.0 or later of mod 'Sodium' (sodium), but only the wrong version is present: 0.6.0!", @"old", @[@"Sodium"], @[], @[@"sodium"], @[]);
    Try(@" - Mod 'Sodium' (sodium) 0.6 requires version 1.21.10 of 'Minecraft' (minecraft), but only the wrong version is present: 1.21.11!", @"version", @[@"Sodium"], @[], @[@"sodium"], @[]);
    Try(@"\tMod ID: 'geckolib', Requested by: 'dragons', Expected range: '[4.0,)', Actual version: '[MISSING]'", @"missing", @[@"geckolib"], @[@"geckolib"], @[], @[]);
    Try(@"\tMod ID: 'minecraft', Requested by: 'dragons', Expected range: '[1.20,1.21)', Actual version: '1.21.1'", @"version", @[@"dragons"], @[], @[@"dragons"], @[]);
    Try(@" - Mod 'A' (a) 1.0 is incompatible with any version of mod 'B' (b), but a matching version is present: 2!", @"together", @[@"A", @"B"], @[], @[], @[@"a"]);
    Try(@"java.lang.OutOfMemoryError: Java heap space", @"memory", @[], @[], @[], @[]);
    Try(@"java.lang.UnsupportedClassVersionError: com/x/Y has been compiled by a more recent version of the Java Runtime (class file version 65.0), this", @"java", @[@"21"], @[], @[], @[]);
    Try(@"java.util.zip.ZipException: zip END header not found: /a/b/mods/thing-1.0.jar", @"broken", @[@"thing-1.0.jar"], @[], @[], @[]);
    Try(@"java.lang.RuntimeException: Could not execute entrypoint stage 'main' due to errors, provided by 'coolmod' at 'cool.Main'!", @"mod", @[@"coolmod"], @[], @[], @[@"coolmod"]);
    Try(@"org.spongepowered.asm.mixin.transformer.throwables.MixinApplyError: Mixin [cool.mixins.json:MixinX from mod coolmod] from phase [DEFAULT] in config [cool.mixins.json] FAILED during APPLY", @"mod", @[@"coolmod"], @[], @[], @[@"coolmod"]);
    Try(@"[main/WARN]: @Mixin target x was not found cool.mixins.json:Foo from mod fine\n[Render thread/INFO]: Stopping!", nil, nil, nil, nil, nil);
    Try(@"java.lang.UnsatisfiedLinkError: /tmp/a.so: incompatible platform\nlater all is well", nil, nil, nil, nil, nil);
    Try(@"---- Minecraft Crash Report ----\njava.lang.UnsatisfiedLinkError: /tmp/a.so: incompatible platform", @"native", @[], @[], @[], @[]);
    Try(@"java.io.IOException: No space left on device", @"space", @[], @[], @[], @[]);
    NSMutableString *big = [NSMutableString new];
    for (int i = 0; i < 60000; i++) [big appendFormat:@"[12:00:00] [Render thread/INFO]: Mod 'x' line %d requires nothing of anything\n", i];
    NSDate *start = NSDate.date;
    Try(big, nil, nil, nil, nil, nil);
    printf("%.1f s for %lu MB\n", -start.timeIntervalSinceNow, (unsigned long) big.length >> 20);
    if (-start.timeIntervalSinceNow > 10) bad++;
    return bad != 0;
} }
