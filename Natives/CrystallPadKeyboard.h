#import <UIKit/UIKit.h>

// A keyboard drawn on screen that a game controller can type on:
// the d-pad or stick picks a key, A types it, B deletes, X adds a space,
// Y switches to capitals, ☰ is Enter and ⧉ closes it. Keys can also be tapped.
// The owner says what typing does through the blocks.
@interface CrystallPadKeyboard : UIView

@property(nonatomic, copy) void (^insert)(NSString *text);
@property(nonatomic, copy) void (^backspace)(void);
@property(nonatomic, copy) void (^enter)(void);
@property(nonatomic, copy) void (^closed)(void);
@property(nonatomic, copy) NSString *(^currentText)(void);
@property(nonatomic, copy) NSString *placeholder;

// The keyboard on screen, or nil
+ (CrystallPadKeyboard *)current;
+ (CrystallPadKeyboard *)showIn:(UIView *)host;

// up, down, left, right, a, b, x, y, menu, options; returns NO for buttons it does not use
- (BOOL)press:(NSString *)button;
- (void)refreshText;
- (void)dismiss;

@end
