#import <UIKit/UIKit.h>

// The look of the controller focus ring: a glowing gradient outline that slowly turns.
// Players pick a preset or their own two colours in Settings > General > Focus ring.
extern NSString *const CrystallFocusStyleChangedNotification;

@interface CrystallFocusStyle : NSObject

// The three colours of the ring's gradient
+ (NSArray<UIColor *> *)colors;
// The same as "#rrggbb" strings, for the web pages
+ (NSArray<NSString *> *)hexColors;
+ (BOOL)animated;
// For the Home and Mods & more pages: {colors: [...], animated: bool}
+ (NSDictionary *)webStyle;

@end

// The ring itself: place it with its frame (the outline is drawn just inside the edges)
@interface CrystallFocusRingView : UIView
@property(nonatomic) CGFloat cornerRadius;
// Re-reads the colours and animation from the settings
- (void)applyStyle;
// A short, soft fade-in, when the focus moved to something new
- (void)appear;
@end

// Settings > General > Focus ring
@interface CrystallFocusStyleViewController : UIViewController
@end
