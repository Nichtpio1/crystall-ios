#import <UIKit/UIKit.h>

// The Christmas look (Settings > General): a winter night behind the launcher, falling snow in front of it
// and snow on the cards. Only from December to the first days of January.
@interface CrystallSnowView : UIView

// Switched on, and it is the time of the year for it
+ (BOOL)christmas;
// Snow lying on the top edge of a card; on: NO takes it away again
+ (void)setSnow:(BOOL)on onCell:(UITableViewCell *)cell;

@end
