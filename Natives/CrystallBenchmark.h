#import <UIKit/UIKit.h>

// Home and Profiles > Benchmark: Minecraft flies the same way through a world once for every setting and shader pack
// and measures the frames (mods/crystall-bench). The page chooses what is tried and shows what came out.
@interface CrystallBenchmark : UITableViewController
+ (void)openFrom:(UIViewController *)presenter;
// Before the game starts: puts the mod into the instance for a benchmark and takes it out for a normal start.
// Returns the file with the plan when a benchmark was asked for
+ (NSString *)prepareLaunchIn:(NSString *)gameDir;
@end
