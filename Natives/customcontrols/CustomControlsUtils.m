#import "ControlDrawer.h"
#import "ControlJoystick.h"
#import "ControlSubButton.h"
#import "CustomControlsUtils.h"
#import "../LauncherPreferences.h"
#import "../ios_uikit_bridge.h"
#include "../glfw_keycodes.h"
#include "../utils.h"

NSMutableDictionary* createButton(NSString* name, int* keycodes, NSString* dynamicX, NSString* dynamicY, CGFloat width, CGFloat height) {
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"name"] = name;
    dict[@"keycodes"] = [[NSMutableArray alloc] initWithCapacity:4];
    for (int i = 0; i < 4; i++) {
        [dict[@"keycodes"] addObject:@(keycodes[i])];
    }
    dict[@"dynamicX"] = dynamicX;
    dict[@"dynamicY"] = dynamicY;
    dict[@"width"] = @(width);
    dict[@"height"] = @(height);
    dict[@"opacity"] = @(1);
    dict[@"cornerRadius"] = @(0);
    dict[@"bgColor"] = @(0x4d000000);
    dict[@"displayInGame"] = @YES;
    dict[@"displayInMenu"] = @YES;
    return dict;
}

static NSMutableDictionary* createDefaultControlButton(NSString* name, int* keycodes, NSString* dynamicX, NSString* dynamicY, CGFloat width, CGFloat height, BOOL isToggle, BOOL isSwipeable, BOOL displayInGame, BOOL displayInMenu, CGFloat strokeWidth) {
    NSMutableDictionary *dict = createButton(name, keycodes, dynamicX, dynamicY, width, height);
    dict[@"cornerRadius"] = @(100);
    dict[@"isToggle"] = @(isToggle);
    dict[@"isSwipeable"] = @(isSwipeable);
    dict[@"displayInGame"] = @(displayInGame);
    dict[@"displayInMenu"] = @(displayInMenu);
    dict[@"passThruEnabled"] = @NO;
    dict[@"strokeColor"] = @(-1);
    dict[@"strokeWidth"] = @(strokeWidth);
    return dict;
}

NSMutableDictionary* createGamepadButton(NSString* name, int gamepad_button, int keycode) {
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"name"] = name;
    dict[@"gamepad_button"] = @(gamepad_button);
    dict[@"keycode"] = @(keycode);
    return dict;
}

UIColor* convertARGB2UIColor(int argb) {
    return [UIColor 
        colorWithRed:((argb>>16)&0xFF)/255.0
               green:((argb>>8)&0xFF)/255.0
                blue:((argb>>0)&0xFF)/255.0
               alpha:((argb>>24)&0xFF)/255.0];
}

// Grays have two parts only, and the colour picker also gives colours outside of 0 to 1
static int colorBits(UIColor *color, BOOL withAlpha) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a] && [color getWhite:&r alpha:&a]) {
        g = b = r;
    }
    unsigned (^bits)(CGFloat) = ^unsigned(CGFloat part) {
        return (unsigned)(MAX(0, MIN(1, part)) * 255);
    };
    return (int)(((withAlpha ? bits(a) : 0xFFu) << 24) | (bits(r) << 16) | (bits(g) << 8) | bits(b));
}

int convertUIColor2ARGB(UIColor* color) {
    return colorBits(color, YES);
}

int convertUIColor2RGB(UIColor* color) {
    return colorBits(color, NO);
}

static int computeStrokeWidth(float widthInPercent, float width, float height) {
    CGFloat maxSize = MAX(width, height);
    return (int) ((maxSize / 2) * (widthInPercent / 100));
}

// Normalize the layout to v8 from v6/7
void convertV6_7Layout(NSMutableDictionary* dict) {
    for (NSMutableDictionary *data in (NSMutableArray *)dict[@"mJoystickDataList"]) {
        if ([data[@"height"] floatValue] > [data[@"width"] floatValue]) {
            // Make the size square, adjust the dynamic position related to height
            CGFloat ratio = [data[@"height"] floatValue] / [data[@"width"] floatValue];
            data[@"dynamicX"] = [data[@"dynamicX"] stringByReplacingOccurrencesOfString:@"${height}" withString:[NSString stringWithFormat:@"(%f * ${height})", ratio]];
            data[@"dynamicY"] = [data[@"dynamicY"] stringByReplacingOccurrencesOfString:@"${height}" withString:[NSString stringWithFormat:@"(%f * ${height})", ratio]];
            data[@"height"] = data[@"width"];
        }
    }
    
    dict[@"version"] = @(8);
}

void convertV3_4Layout(NSMutableDictionary* dict) {
    // Convert the layout stroke width to the V5 form
    for (NSMutableDictionary *button in (NSMutableArray *)dict[@"mControlDataList"]) {
        button[@"strokeWidth"] = @(computeStrokeWidth([button[@"strokeWidth"] intValue], [button[@"width"] intValue], [button[@"height"] intValue]));
    }

    // Add default values
    for (NSString *key in @[@"mControlDataList", @"mDrawerDataList"]) {
        for (NSMutableDictionary *button in (NSMutableArray *)dict[key]) {
            button[@"displayInGame"] = @YES;
            button[@"displayInMenu"] = @YES;
        }
    }

    dict[@"version"] = @(7);
}

void convertV2Layout(NSMutableDictionary* dict) {
    CGRect screenBounds = [[UIScreen mainScreen] bounds];
    CGFloat screenScale = [[UIScreen mainScreen] scale];
    UIEdgeInsets insets = UIApplication.sharedApplication.windows.firstObject.safeAreaInsets;

    // width: offset the notch parts
    CGFloat screenWidth = (screenBounds.size.width - insets.left - insets.right) * screenScale;

    for (NSMutableDictionary *button in (NSMutableArray *)dict[@"mControlDataList"]) {
        if (![button[@"isDynamicBtn"] boolValue]) {
            button[@"dynamicX"] = [NSString stringWithFormat:@"%f * ${screen_width}", [button[@"x"] floatValue] / screenWidth];
            button[@"dynamicY"] = [NSString stringWithFormat:@"%f * ${screen_height}", [button[@"y"] floatValue] / screenBounds.size.height];
            [button removeObjectForKey:@"x"];
            [button removeObjectForKey:@"y"];
        }
    }
    for (NSMutableDictionary *button in (NSMutableArray *)dict[@"mDrawerDataList"]) {
        NSMutableDictionary *buttonProp = button[@"properties"];
        if (![buttonProp[@"isDynamicBtn"] boolValue]) {
            buttonProp[@"dynamicX"] = [NSString stringWithFormat:@"%f * ${screen_width}", [buttonProp[@"x"] floatValue] / screenWidth];
            buttonProp[@"dynamicY"] = [NSString stringWithFormat:@"%f * ${screen_height}", [buttonProp[@"y"] floatValue] / screenBounds.size.height];
            [buttonProp removeObjectForKey:@"x"];
            [buttonProp removeObjectForKey:@"y"];
        }
    }

    dict[@"version"] = @(5);
    convertV3_4Layout(dict);
}

void convertV1Layout(NSMutableDictionary* dict) {
    for (NSMutableDictionary *btnDict in (NSMutableArray *)dict[@"mControlDataList"]) {
        NSMutableArray *keycodes = [NSMutableArray arrayWithCapacity:4];
        CGFloat scale = [dict[@"scaledAt"] floatValue] ?: 100;

        // default values
        btnDict[@"bgColor"] = @(0x4d000000);
        btnDict[@"strokeWidth"] = @(0);

        // opacity -> reverse transparency
        btnDict[@"opacity"] = @((100.0 - [btnDict[@"transparency"] intValue]) / 100.0);
        [btnDict removeObjectForKey:@"transparency"];

        // pixel of width, height -> dp
        btnDict[@"width"] = @([btnDict[@"width"] floatValue] / scale * 50.0);
        btnDict[@"height"] = @([btnDict[@"height"] floatValue] / scale * 50.0);

        // isRound -> cornerRadius 35%
        if ([btnDict[@"isRound"] boolValue] == YES) {
            btnDict[@"cornerRadius"] = @(35.0f);
        }
        [btnDict removeObjectForKey:@"isRound"];

        // keycode -> keycodes[0]
        [keycodes addObject:btnDict[@"keycode"] ?: @0];
        [btnDict removeObjectForKey:@"keycode"];

        // alt -> keycodes[i++]
        if ([btnDict[@"holdAlt"] boolValue] == YES) {
            [keycodes addObject:@(GLFW_KEY_LEFT_ALT)];
        }
        [btnDict removeObjectForKey:@"holdAlt"];

        // ctrl -> keycodes[i++]
        if ([btnDict[@"holdCtrl"] boolValue] == YES) {
            [keycodes addObject:@(GLFW_KEY_LEFT_CONTROL)];
        }
        [btnDict removeObjectForKey:@"holdCtrl"];

        // shift -> keycodes[i++]
        if ([btnDict[@"holdShift"] boolValue] == YES) {
            [keycodes addObject:@(GLFW_KEY_LEFT_SHIFT)];
        }
        [btnDict removeObjectForKey:@"holdShift"];

        // set final keycode array
        btnDict[@"keycodes"] = keycodes;

        btnDict[@"mDrawerDataList"] = [[NSMutableArray alloc] init];
    }

    dict[@"scaledAt"] = @(100);
    dict[@"version"] = @(2);

    convertV2Layout(dict);
}

// Every button has four keys, the game reads them all
static void fillKeycodes(NSMutableDictionary *button) {
    if (![button isKindOfClass:NSMutableDictionary.class]) return;
    NSArray *old = [button[@"keycodes"] isKindOfClass:NSArray.class] ? button[@"keycodes"] : @[];
    if (old.count >= 4) return;
    NSMutableArray *keycodes = old.mutableCopy;
    while (keycodes.count < 4) [keycodes addObject:@0];
    button[@"keycodes"] = keycodes;
}

BOOL convertLayoutIfNecessary(NSMutableDictionary* dict) {
    int version = [dict[@"version"] intValue];
    switch (version) {
        case 0:
        case 1:
            convertV1Layout(dict);
            break;
        case 2:
            convertV2Layout(dict);
            break;
        case 3:
        case 4:
        case 5:
            convertV3_4Layout(dict);
            break;
        case 6:
        case 7:
            convertV6_7Layout(dict);
        case 8:
            break;
        default:
            showDialog(localize(@"custom_controls.control_menu.save.error.json", nil), [NSString stringWithFormat:localize(@"custom_controls.error.incompatible", nil), version]);
            return NO;
    }
    for (NSString *list in @[@"mControlDataList", @"mDrawerDataList", @"mJoystickDataList"]) {
        if (![dict[list] isKindOfClass:NSArray.class]) continue;
        for (NSMutableDictionary *item in dict[list]) {
            if (![item isKindOfClass:NSMutableDictionary.class]) continue;
            if (![list isEqualToString:@"mDrawerDataList"]) {
                fillKeycodes(item);
                continue;
            }
            fillKeycodes(item[@"properties"]);
            if (![item[@"buttonProperties"] isKindOfClass:NSArray.class]) continue;
            for (id button in item[@"buttonProperties"]) fillKeycodes(button);
        }
    }
    return YES;
}

void generateAndSaveDefaultControl() {
    NSString *defaultPath = [NSString stringWithFormat:@"%s/controlmap/default.json", getenv("AME_HOME")];
    if ([NSFileManager.defaultManager fileExistsAtPath:defaultPath]) {
        return;
    }

    // Generate the built-in default control layout.
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"version"] = @(8);
    dict[@"scaledAt"] = @(100);
    dict[@"mControlDataList"] = [NSMutableArray new];
    dict[@"mDrawerDataList"] = [NSMutableArray new];
    dict[@"mJoystickDataList"] = [NSMutableArray new];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Jump",
        (int[]){GLFW_KEY_SPACE,0,0,0},
        @"0.94878495 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin} - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin}",
        @"0.31131014 * ${screen_height} + (px(69.6) /100.0 * ${preferred_scale}) + ${margin}",
        69.6, 69.6, NO, NO, YES, NO, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Runtime\nMenu",
        (int[]){SPECIALBTN_MENU,0,0,0},
        @"1.0 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin}",
        @"0.0 * ${screen_height}",
        104.8, 39.2, NO, NO, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Shift",
        (int[]){GLFW_KEY_LEFT_SHIFT,0,0,0},
        @"0.94878495 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin} - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin} - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin}",
        @"0.31131014 * ${screen_height}",
        69.6, 69.6, YES, NO, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Right\nClick",
        (int[]){SPECIALBTN_MOUSESEC,0,0,0},
        @"0.8756154 * ${screen_width} - ${width}",
        @"0.8178498 * ${screen_height} - ${height}",
        69.6, 69.6, NO, YES, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Left\nClick",
        (int[]){SPECIALBTN_MOUSEPRI,0,0,0},
        @"0.7756397 * ${screen_width} - ${width}",
        @"0.8224885 * ${screen_height} - ${height}",
        69.6, 69.6, NO, YES, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Middle\nClick",
        (int[]){SPECIALBTN_MOUSEMID,0,0,0},
        @"0.83548373 * ${screen_width} - ${width}",
        @"0.67798775 * ${screen_height} - ${height}",
        69.6, 69.6, NO, YES, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Sprint",
        (int[]){GLFW_KEY_LEFT_CONTROL,0,0,0},
        @"0.94878495 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin} - (px(69.6) / 100.0 * ${preferred_scale}) - ${margin} + (px(69.6) / 100.0 * ${preferred_scale}) + ${margin} - ${width} - ${margin}",
        @"0.31131014 * ${screen_height}",
        69.6, 69.6, YES, NO, YES, NO, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Hide\nGUI",
        (int[]){SPECIALBTN_TOGGLECTRL,0,0,0},
        @"1.0 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin}",
        @"0.0 * ${screen_height}",
        69.6, 40.0, NO, NO, YES, YES, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Pause",
        (int[]){GLFW_KEY_ESCAPE,0,0,0},
        @"1.0 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - ${width} - ${margin}",
        @"0.0 * ${screen_height}",
        104.8, 39.2, NO, NO, YES, NO, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Inventory",
        (int[]){GLFW_KEY_E,0,0,0},
        @"1.0 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} - ${width} - ${margin}",
        @"0.0 * ${screen_height}",
        100.0, 40.0, NO, NO, YES, NO, 0
    )];
    [dict[@"mControlDataList"] addObject:createDefaultControlButton(@"Exit\nMenu",
        (int[]){GLFW_KEY_ESCAPE,0,0,0},
        @"1.0 * ${screen_width} - (px(69.6) / 100.0 * ${preferred_scale}) - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} - (px(104.8) / 100.0 * ${preferred_scale}) - ${margin} + (px(104.8) / 100.0 * ${preferred_scale}) + ${margin} - ${width} - ${margin}",
        @"0.0 * ${screen_height}",
        104.8, 39.2, NO, NO, NO, YES, 0
    )];

    NSMutableDictionary *drawer = [NSMutableDictionary new];
    drawer[@"orientation"] = @"FREE";
    drawer[@"properties"] = createDefaultControlButton(@"More",
        (int[]){0,0,0,0},
        @"0.0 * ${screen_width}",
        @"0.0 * ${screen_height}",
        96.0, 40.0, NO, NO, YES, YES, 1.5
    );
    drawer[@"buttonProperties"] = [NSMutableArray arrayWithArray:@[
        createDefaultControlButton(@"Third\nperson",
            (int[]){GLFW_KEY_F5,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} - ${width} - ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin}",
            96.0, 40.0, NO, NO, YES, YES, 0
        ),
        createDefaultControlButton(@"Debug\nMenu",
            (int[]){GLFW_KEY_F3,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin}",
            96.0, 40.0, NO, NO, YES, YES, 0
        ),
        createDefaultControlButton(@"Mouse\nToggle",
            (int[]){SPECIALBTN_VIRTUALMOUSE,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin}",
            96.0, 40.0, NO, NO, YES, YES, 0
        ),
        createDefaultControlButton(@"Chat",
            (int[]){GLFW_KEY_T,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} - ${width} - ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin}",
            96.0, 40.0, NO, NO, YES, YES, 0
        ),
        createDefaultControlButton(@"Keyboard",
            (int[]){SPECIALBTN_KEYBOARD,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} - (px(96.0) / 100.0 * ${preferred_scale}) - ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin}",
            96.0, 40.0, NO, NO, YES, YES, 0
        ),
        createDefaultControlButton(@"Player\nList",
            (int[]){GLFW_KEY_TAB,0,0,0},
            @"0.0 * ${screen_width} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin} + (px(96.0) / 100.0 * ${preferred_scale}) + ${margin}",
            @"0.0026855469 * ${screen_height} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - (px(40.0) /100.0 * ${preferred_scale}) - ${margin} + (px(40.0) /100.0 * ${preferred_scale}) + ${margin} - ${height} - ${margin}",
            96.0, 40.0, YES, NO, YES, YES, 0
        )
    ]];
    [dict[@"mDrawerDataList"] addObject:drawer];

    NSMutableDictionary *joystick = createDefaultControlButton(@"button",
        (int[]){0,0,0,0},
        @"0.02326631 * ${screen_width}",
        @"0.9753418 * ${screen_height} - ${height}",
        204.8, 204.8, NO, NO, YES, NO, 0
    );
    joystick[@"absolute"] = @NO;
    joystick[@"forwardLock"] = @NO;
    joystick[@"cornerRadius"] = @(0);
    joystick[@"strokeColor"] = @(1291845632);
    [dict[@"mJoystickDataList"] addObject:joystick];

    NSOutputStream *os = [[NSOutputStream alloc] initToFileAtPath:defaultPath append:NO];
    [os open];
    [NSJSONSerialization writeJSONObject:dict toStream:os options:NSJSONWritingPrettyPrinted error:nil];
    [os close];
}

void generateAndSaveDefaultControlForGamepad() {
    NSString *gamepadPath = [NSString stringWithFormat:@"%s/controlmap/gamepads/default.json", getenv("AME_HOME")];
    if ([NSFileManager.defaultManager fileExistsAtPath:gamepadPath]) {
        return;
    }
    
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"version"] = @(1);
    
    dict[@"mGameMappingList"] = [[NSMutableArray alloc] init];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"bumper_left", GLFW_GAMEPAD_BUTTON_LEFT_BUMPER, SPECIALBTN_SCROLLUP)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"bumper_right", GLFW_GAMEPAD_BUTTON_RIGHT_BUMPER, SPECIALBTN_SCROLLDOWN)];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"trigger_left", GLFW_GAMEPAD_BUTTON_LEFT_TRIGGER, SPECIALBTN_MOUSESEC)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"trigger_right", GLFW_GAMEPAD_BUTTON_RIGHT_TRIGGER, SPECIALBTN_MOUSEPRI)];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_back", GLFW_GAMEPAD_BUTTON_BACK, GLFW_KEY_TAB)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_start", GLFW_GAMEPAD_BUTTON_START, GLFW_KEY_ESCAPE)];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_a", GLFW_GAMEPAD_BUTTON_A, GLFW_KEY_SPACE)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_b", GLFW_GAMEPAD_BUTTON_B, GLFW_KEY_Q)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_x", GLFW_GAMEPAD_BUTTON_X, GLFW_KEY_E)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"named_y", GLFW_GAMEPAD_BUTTON_Y, GLFW_KEY_F)];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"dpad_up", GLFW_GAMEPAD_BUTTON_DPAD_UP, GLFW_KEY_LEFT_SHIFT)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"dpad_down", GLFW_GAMEPAD_BUTTON_DPAD_DOWN, GLFW_KEY_O)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"dpad_left", GLFW_GAMEPAD_BUTTON_DPAD_LEFT, GLFW_KEY_J)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"dpad_right", GLFW_GAMEPAD_BUTTON_DPAD_RIGHT, GLFW_KEY_K)];
    
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"thumb_left", GLFW_GAMEPAD_BUTTON_LEFT_THUMB, GLFW_KEY_LEFT_CONTROL)];
    [dict[@"mGameMappingList"] addObject:createGamepadButton(@"thumb_right", GLFW_GAMEPAD_BUTTON_RIGHT_THUMB, GLFW_KEY_LEFT_SHIFT)];
    
    dict[@"mMenuMappingList"] = [[NSMutableArray alloc] init];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"bumper_left", GLFW_GAMEPAD_BUTTON_LEFT_BUMPER, SPECIALBTN_SCROLLUP)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"bumper_right", GLFW_GAMEPAD_BUTTON_RIGHT_BUMPER, SPECIALBTN_SCROLLDOWN)];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"trigger_left", GLFW_GAMEPAD_BUTTON_LEFT_TRIGGER, GLFW_KEY_UNKNOWN)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"trigger_right", GLFW_GAMEPAD_BUTTON_RIGHT_TRIGGER, GLFW_KEY_UNKNOWN)];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_back", GLFW_GAMEPAD_BUTTON_BACK, GLFW_KEY_UNKNOWN)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_start", GLFW_GAMEPAD_BUTTON_START, GLFW_KEY_UNKNOWN)];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_a", GLFW_GAMEPAD_BUTTON_A, SPECIALBTN_MOUSEPRI)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_b", GLFW_GAMEPAD_BUTTON_B, GLFW_KEY_ESCAPE)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_x", GLFW_GAMEPAD_BUTTON_X, SPECIALBTN_MOUSESEC)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"named_y", GLFW_GAMEPAD_BUTTON_Y, GLFW_KEY_LEFT_SHIFT)];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"dpad_up", GLFW_GAMEPAD_BUTTON_DPAD_UP, GLFW_KEY_UNKNOWN)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"dpad_down", GLFW_GAMEPAD_BUTTON_DPAD_DOWN, GLFW_KEY_O)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"dpad_left", GLFW_GAMEPAD_BUTTON_DPAD_LEFT, GLFW_KEY_J)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"dpad_right", GLFW_GAMEPAD_BUTTON_DPAD_RIGHT, GLFW_KEY_K)];
    
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"thumb_left", GLFW_GAMEPAD_BUTTON_LEFT_THUMB, GLFW_KEY_UNKNOWN)];
    [dict[@"mMenuMappingList"] addObject:createGamepadButton(@"thumb_right", GLFW_GAMEPAD_BUTTON_RIGHT_THUMB, GLFW_KEY_UNKNOWN)];
    
    NSOutputStream *os = [[NSOutputStream alloc] initToFileAtPath:gamepadPath append:NO];
    [os open];
    [NSJSONSerialization writeJSONObject:dict toStream:os options:NSJSONWritingPrettyPrinted error:nil];
    [os close];
}

void loadControlObject(UIView* targetView, NSMutableDictionary* controlDictionary) {
    NSMutableString *errorString = [[NSMutableString alloc] init];

    if (convertLayoutIfNecessary(controlDictionary)) {
        NSMutableArray *controlDataList = controlDictionary[@"mControlDataList"];
        //setPrefObject(@"internal.internal_current_button_scale", controlDictionary[@"scaledAt"]);
        for (NSMutableDictionary *buttonDict in controlDataList) {
            //APPLY_SCALE(buttonDict[@"strokeWidth"]);
            @try {
                ControlButton *button = [ControlButton buttonWithProperties:buttonDict];
                [targetView addSubview:button];
                [button update];
            } @catch (NSException *exception) {
                [errorString appendFormat:@"%@: %@\n", buttonDict[@"name"], exception.reason];
            }
            //NSLog(@"DBG Added button=%@", button);
        }

        NSMutableArray *drawerDataList = controlDictionary[@"mDrawerDataList"];
        for (NSMutableDictionary *drawerData in drawerDataList) {
            ControlDrawer *drawer;
            @try {
                drawer = [ControlDrawer buttonWithData:drawerData];
            } @catch (NSException *exception) {
                [errorString appendFormat:@"%@: %@\n", drawerData[@"name"], exception.reason];
            }
            if (isControlModifiable) drawer.areButtonsVisible = YES;
            [targetView addSubview:drawer];
            //NSLog(@"DBG Added drawer=%@", drawer);

            for (NSMutableDictionary *subButton in drawerData[@"buttonProperties"]) {
                ControlSubButton *subView = [ControlSubButton buttonWithProperties:subButton];
                [drawer addButton:subView];
                [targetView addSubview:subView];
            }
            [drawer update];
        }

        NSMutableArray *joystickDataList = controlDictionary[@"mJoystickDataList"];
        if (!joystickDataList) {
            controlDictionary[@"mJoystickDataList"] = [NSMutableArray new];
        }
        for (NSMutableDictionary *joystickDict in joystickDataList) {
            @try {
                ControlJoystick *button = [ControlJoystick buttonWithProperties:joystickDict];
                [targetView addSubview:button];
                [button update];
            } @catch (NSException *exception) {
                [errorString appendFormat:@"%@: %@\n", @"ControlJoystick", exception.reason];
            }
        }

        controlDictionary[@"scaledAt"] = getPrefObject(@"control.button_scale");

        if (errorString.length > 0) {
            showDialog(@"Error processing dynamic position", errorString);
        }
    }
}


// Crystall's controller layout, close to what console players know:
// RT attack, LT use, A jump, Y inventory, LB/RB hotbar, L3 sprint, R3 sneak (toggle)
void generateAndSaveCrystallControlForGamepad() {
    NSString *dir = [NSString stringWithFormat:@"%s/controlmap/gamepads", getenv("AME_HOME")];
    NSString *path = [dir stringByAppendingPathComponent:@"crystall.json"];

    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    dict[@"version"] = @(1);
    NSMutableArray *game = [[NSMutableArray alloc] init];
    [game addObject:createGamepadButton(@"bumper_left", GLFW_GAMEPAD_BUTTON_LEFT_BUMPER, SPECIALBTN_SCROLLUP)];
    [game addObject:createGamepadButton(@"bumper_right", GLFW_GAMEPAD_BUTTON_RIGHT_BUMPER, SPECIALBTN_SCROLLDOWN)];
    [game addObject:createGamepadButton(@"trigger_left", GLFW_GAMEPAD_BUTTON_LEFT_TRIGGER, SPECIALBTN_MOUSESEC)];
    [game addObject:createGamepadButton(@"trigger_right", GLFW_GAMEPAD_BUTTON_RIGHT_TRIGGER, SPECIALBTN_MOUSEPRI)];
    [game addObject:createGamepadButton(@"named_back", GLFW_GAMEPAD_BUTTON_BACK, GLFW_KEY_T)];
    [game addObject:createGamepadButton(@"named_start", GLFW_GAMEPAD_BUTTON_START, GLFW_KEY_ESCAPE)];
    [game addObject:createGamepadButton(@"named_a", GLFW_GAMEPAD_BUTTON_A, GLFW_KEY_SPACE)];
    [game addObject:createGamepadButton(@"named_b", GLFW_GAMEPAD_BUTTON_B, GLFW_KEY_Q)];
    [game addObject:createGamepadButton(@"named_x", GLFW_GAMEPAD_BUTTON_X, GLFW_KEY_F)];
    [game addObject:createGamepadButton(@"named_y", GLFW_GAMEPAD_BUTTON_Y, GLFW_KEY_E)];
    [game addObject:createGamepadButton(@"dpad_up", GLFW_GAMEPAD_BUTTON_DPAD_UP, GLFW_KEY_F5)];
    [game addObject:createGamepadButton(@"dpad_down", GLFW_GAMEPAD_BUTTON_DPAD_DOWN, GLFW_KEY_TAB)];
    [game addObject:createGamepadButton(@"dpad_left", GLFW_GAMEPAD_BUTTON_DPAD_LEFT, SPECIALBTN_MOUSEMID)];
    [game addObject:createGamepadButton(@"dpad_right", GLFW_GAMEPAD_BUTTON_DPAD_RIGHT, GLFW_KEY_F3)];
    [game addObject:createGamepadButton(@"thumb_left", GLFW_GAMEPAD_BUTTON_LEFT_THUMB, GLFW_KEY_LEFT_CONTROL)];
    [game addObject:createGamepadButton(@"thumb_right", GLFW_GAMEPAD_BUTTON_RIGHT_THUMB, -GLFW_KEY_LEFT_SHIFT)];
    dict[@"mGameMappingList"] = game;

    NSMutableArray *menu = [[NSMutableArray alloc] init];
    [menu addObject:createGamepadButton(@"bumper_left", GLFW_GAMEPAD_BUTTON_LEFT_BUMPER, SPECIALBTN_SCROLLUP)];
    [menu addObject:createGamepadButton(@"bumper_right", GLFW_GAMEPAD_BUTTON_RIGHT_BUMPER, SPECIALBTN_SCROLLDOWN)];
    [menu addObject:createGamepadButton(@"trigger_left", GLFW_GAMEPAD_BUTTON_LEFT_TRIGGER, SPECIALBTN_MOUSESEC)];
    [menu addObject:createGamepadButton(@"trigger_right", GLFW_GAMEPAD_BUTTON_RIGHT_TRIGGER, SPECIALBTN_MOUSEPRI)];
    [menu addObject:createGamepadButton(@"named_back", GLFW_GAMEPAD_BUTTON_BACK, SPECIALBTN_KEYBOARD)];
    [menu addObject:createGamepadButton(@"named_start", GLFW_GAMEPAD_BUTTON_START, GLFW_KEY_ESCAPE)];
    [menu addObject:createGamepadButton(@"named_a", GLFW_GAMEPAD_BUTTON_A, SPECIALBTN_MOUSEPRI)];
    [menu addObject:createGamepadButton(@"named_b", GLFW_GAMEPAD_BUTTON_B, GLFW_KEY_ESCAPE)];
    [menu addObject:createGamepadButton(@"named_x", GLFW_GAMEPAD_BUTTON_X, SPECIALBTN_MOUSESEC)];
    [menu addObject:createGamepadButton(@"named_y", GLFW_GAMEPAD_BUTTON_Y, GLFW_KEY_LEFT_SHIFT)];
    [menu addObject:createGamepadButton(@"dpad_up", GLFW_GAMEPAD_BUTTON_DPAD_UP, GLFW_KEY_DPAD_UP)];
    [menu addObject:createGamepadButton(@"dpad_down", GLFW_GAMEPAD_BUTTON_DPAD_DOWN, GLFW_KEY_DPAD_DOWN)];
    [menu addObject:createGamepadButton(@"dpad_left", GLFW_GAMEPAD_BUTTON_DPAD_LEFT, GLFW_KEY_DPAD_LEFT)];
    [menu addObject:createGamepadButton(@"dpad_right", GLFW_GAMEPAD_BUTTON_DPAD_RIGHT, GLFW_KEY_DPAD_RIGHT)];
    [menu addObject:createGamepadButton(@"thumb_left", GLFW_GAMEPAD_BUTTON_LEFT_THUMB, SPECIALBTN_KEYBOARD)];
    [menu addObject:createGamepadButton(@"thumb_right", GLFW_GAMEPAD_BUTTON_RIGHT_THUMB, GLFW_KEY_UNKNOWN)];
    dict[@"mMenuMappingList"] = menu;

    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        NSOutputStream *os = [[NSOutputStream alloc] initToFileAtPath:path append:NO];
        [os open];
        [NSJSONSerialization writeJSONObject:dict toStream:os options:NSJSONWritingPrettyPrinted error:nil];
        [os close];
    }

    // Move people who still use the old, untouched default layout over to this one, once
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults boolForKey:@"crystall.gamepadLayoutMigrated"]) return;
    [defaults setBool:YES forKey:@"crystall.gamepadLayoutMigrated"];
    if (![getPrefObject(@"control.default_gamepad_ctrl") isEqualToString:@"default.json"]) return;
    NSDictionary *old = parseJSONFromFile([dir stringByAppendingPathComponent:@"default.json"]);
    NSArray *oldGame = old[@"mGameMappingList"];
    if (old && ![oldGame isKindOfClass:NSArray.class]) return;
    // The old default layout: A jump, B drop, X inventory, Y swap, d-pad up shift, down O, left J, right K
    NSDictionary *untouched = @{
        @(GLFW_GAMEPAD_BUTTON_A): @(GLFW_KEY_SPACE), @(GLFW_GAMEPAD_BUTTON_X): @(GLFW_KEY_E),
        @(GLFW_GAMEPAD_BUTTON_DPAD_DOWN): @(GLFW_KEY_O), @(GLFW_GAMEPAD_BUTTON_DPAD_LEFT): @(GLFW_KEY_J),
        @(GLFW_GAMEPAD_BUTTON_DPAD_RIGHT): @(GLFW_KEY_K)
    };
    for (NSDictionary *entry in oldGame) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSNumber *expected = untouched[@([entry[@"gamepad_button"] intValue])];
        if (expected && [entry[@"keycode"] intValue] != expected.intValue) return;   // changed by the user
    }
    setPrefObject(@"control.default_gamepad_ctrl", @"crystall.json");
}

NSUInteger keycodeRow(NSMutableArray* keyCodeMap, NSMutableArray* keyValueMap, NSNumber* keycode) {
    if (![keycode isKindOfClass:NSNumber.class]) keycode = @(GLFW_KEY_UNKNOWN);
    NSUInteger row = [keyValueMap indexOfObject:keycode];
    if (row != NSNotFound) return row;
    // Layouts may use keys that the table leaves out: keep them instead of failing
    [keyCodeMap addObject:keycode.intValue == -GLFW_KEY_LEFT_SHIFT ? localize(@"custom_controls.key.sneak", nil) : [NSString stringWithFormat:@"%@ %@", localize(@"custom_controls.key.other", nil), keycode]];
    [keyValueMap addObject:keycode];
    return keyValueMap.count - 1;
}

/// LEFT_SHIFT -> Left Shift
static NSString *keyName(NSString *key) {
    return [[key stringByReplacingOccurrencesOfString:@"DPAD" withString:@"ARROW"] stringByReplacingOccurrencesOfString:@"_" withString:@" "].capitalizedString;
}

void initKeycodeTable(NSMutableArray* keyCodeMap, NSMutableArray* keyValueMap) {
#define GLFW_KEY_NONE 0
#define addkey(key) \
    [keyCodeMap addObject:keyName(@(#key))]; \
    [keyValueMap addObject:@(GLFW_KEY_##key)];
#define addspec(key, name) \
    [keyCodeMap addObject:localize(name, nil)]; \
    [keyValueMap addObject:@(key)];

    addspec(SPECIALBTN_MENU, @"custom_controls.key.menu")
    addspec(SPECIALBTN_SCROLLDOWN, @"custom_controls.key.scroll_down")
    addspec(SPECIALBTN_SCROLLUP, @"custom_controls.key.scroll_up")
    addspec(SPECIALBTN_VIRTUALMOUSE, @"custom_controls.key.virtual_mouse")
    addspec(SPECIALBTN_MOUSEMID, @"custom_controls.key.mouse_middle")
    addspec(SPECIALBTN_MOUSESEC, @"custom_controls.key.mouse_right")
    addspec(SPECIALBTN_MOUSEPRI, @"custom_controls.key.mouse_left")
    addspec(SPECIALBTN_TOGGLECTRL, @"custom_controls.key.toggle_controls")
    addspec(SPECIALBTN_KEYBOARD, @"custom_controls.key.keyboard")

    addkey(NONE)
    addkey(HOME)
    addkey(ESCAPE)

    // 0-9 keys
    addkey(0) addkey(1) addkey(2) addkey(3) addkey(4)
    addkey(5) addkey(6) addkey(7) addkey(8) addkey(9)
    //addkey(POUND)

    // Arrow keys
    addkey(DPAD_UP) addkey(DPAD_DOWN) addkey(DPAD_LEFT) addkey(DPAD_RIGHT)

    // A-Z keys
    addkey(A) addkey(B) addkey(C) addkey(D) addkey(E)
    addkey(F) addkey(G) addkey(H) addkey(I) addkey(J)
    addkey(K) addkey(L) addkey(M) addkey(N) addkey(O)
    addkey(P) addkey(Q) addkey(R) addkey(S) addkey(T)
    addkey(U) addkey(V) addkey(W) addkey(X) addkey(Y)
    addkey(Z)

    addkey(COMMA)
    addkey(PERIOD)

    // Alt keys
    addkey(LEFT_ALT)
    addkey(RIGHT_ALT)

    // Shift keys
    addkey(LEFT_SHIFT)
    addkey(RIGHT_SHIFT)

    addkey(TAB)
    addkey(SPACE)
    addkey(ENTER)
    addkey(BACKSPACE)
    addkey(DELETE)
    addkey(GRAVE_ACCENT)
    addkey(MINUS)
    addkey(EQUAL)
    addkey(LEFT_BRACKET) addkey(RIGHT_BRACKET)
    addkey(BACKSLASH)
    addkey(SEMICOLON)
    addkey(SLASH)
    //addkey(AT) //@

    // Page keys
    addkey(PAGE_UP) addkey(PAGE_DOWN)

    // Control keys
    addkey(LEFT_CONTROL)
    addkey(RIGHT_CONTROL)

    addkey(CAPS_LOCK)
    addkey(PAUSE)
    addkey(INSERT)

    // Fn keys
    addkey(F1) addkey(F2) addkey(F3) addkey(F4)
    addkey(F5) addkey(F6) addkey(F7) addkey(F8)
    addkey(F9) addkey(F10) addkey(F11) addkey(F12)

    // Num keys
    addkey(NUM_LOCK)
    addkey(NUMPAD_0)
    addkey(NUMPAD_1) addkey(NUMPAD_2) addkey(NUMPAD_3)
    addkey(NUMPAD_4) addkey(NUMPAD_5) addkey(NUMPAD_6)
    addkey(NUMPAD_7) addkey(NUMPAD_8) addkey(NUMPAD_9)
    addkey(NUMPAD_DECIMAL)
    addkey(NUMPAD_DIVIDE)
    addkey(NUMPAD_MULTIPLY)
    addkey(NUMPAD_SUBTRACT)
    addkey(NUMPAD_ADD)
    addkey(NUMPAD_ENTER)
    addkey(NUMPAD_EQUAL)

    //addkey(APOSTROPHE)
    //addkey(WORLD_1) addkey(WORLD_2)
    //addkey(END)
    //addkey(SCROLL_LOCK) 
    //addkey(PRINT_SCREEN)
    //addkey(LEFT_SUPER) addkey(RIGHT_ENTER)
    //addkey(MENU)
#undef addkey
}
