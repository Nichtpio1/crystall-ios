#import <UIKit/UIKit.h>

// The looks of the events (Settings > General > Event looks): a picture behind the launcher, something that falls in front
// of it and something on the cards. Each one is there only while its event is; the website has the same days (index.html).
@interface CrystallSnowView : UIView

// The event of today: christmas, newyear, valentine, easter or halloween; nil on other days or when the looks are switched off
+ (NSString *)event;
// The same, whether they are switched on or not
+ (NSString *)eventOn:(NSDate *)date;
// Its picture behind the launcher, for wallpaper.html
+ (NSString *)scene;
// What lies on the top edge of a card; event: nil takes it away again
+ (void)decorate:(UITableViewCell *)cell for:(NSString *)event;
// Dresses a page with events.css
+ (NSString *)script;

@end
