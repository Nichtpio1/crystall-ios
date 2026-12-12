#import <UIKit/UIKit.h>

@interface SurfaceView : UIView
- (void)displayLayer;
@end

@interface JavaGUIViewController : UIViewController
@property(nonatomic) NSString* filepath;
@property(nonatomic, readonly) int requiredJavaVersion;

- (void)setHitEnterAfterWindowShown:(BOOL)hitEnter;

// Game controller (CrystallControllerNav): a mouse pointer moved by the stick, clicks and keys
- (void)controllerMoveCursorBy:(CGPoint)delta;
- (void)controllerMouseButton:(int)button pressed:(BOOL)pressed;
- (void)controllerKey:(int)keycode;
- (void)controllerToggleKeyboard;
@end
