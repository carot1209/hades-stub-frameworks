// HadesPad.m — tay cầm ảo (bố cục kiểu A/B/X/Y) cho bản port Hades iOS.
//
// - Nút nổi "PAD" (luôn hiện, kéo được): chạm = bật/tắt tay cầm ảo.
//   Giữ ~0.6s = vào chế độ chỉnh bố cục (kéo các nút tới chỗ khác, có Reset / Xong).
// - Khi BẬT: game thấy một GCController (extendedGamepad) như tay cầm ngoài đã kết nối,
//   overlay hiện lên và chặn hết chạm xuống game (điều khiển cảm ứng mặc định không còn tác dụng).
// - Khi TẮT: tay cầm "rút ra", overlay ẩn, chạm trả lại cho game.
// Vị trí nút lưu trong NSUserDefaults (key HadesPadLayout), theo tỉ lệ màn hình.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

#define PLOG(fmt, ...) NSLog(@"[HadesPad] " fmt, ##__VA_ARGS__)

// ═══════════════════════ Fake GameController objects ═══════════════════════
// Game (Gainput) chỉ hỏi qua objc_msgSend: controllers, extendedGamepad, buttonA…,
// isPressed, value, xAxis/yAxis, dpad up/down/left/right, physicalInputProfile.buttons…
// Selector lạ (set...Handler:, motion, haptics…) trả nil / bị nuốt, không crash.

static NSMethodSignature *HPSig(SEL sel) {
    NSUInteger args = [[NSStringFromSelector(sel) componentsSeparatedByString:@":"] count] - 1;
    NSMutableString *t = [NSMutableString stringWithString:@"@@:"];
    for (NSUInteger i = 0; i < args; i++) [t appendString:@"@"];
    return [NSMethodSignature signatureWithObjCTypes:t.UTF8String];
}
#define HP_SAFE_FORWARD \
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s { return [super methodSignatureForSelector:s] ?: HPSig(s); } \
- (void)forwardInvocation:(NSInvocation *)inv { id n = nil; if (inv.methodSignature.methodReturnType[0] == '@') [inv setReturnValue:&n]; }

@interface HPButton : NSObject
@property (atomic) float value;
@end
@implementation HPButton
- (BOOL)isPressed { return self.value > 0.5f; }
- (BOOL)pressed   { return self.isPressed; }
- (BOOL)isAnalog  { return NO; }
HP_SAFE_FORWARD
@end

@interface HPAxis : NSObject
@property (atomic) float value;
@end
@implementation HPAxis
- (BOOL)isAnalog { return YES; }
HP_SAFE_FORWARD
@end

// Thumbstick và D-pad cùng giao diện (GCControllerDirectionPad)
@interface HPDirPad : NSObject
@property (nonatomic, strong) HPAxis *xAxis, *yAxis;
@property (nonatomic, strong) HPButton *up, *down, *left, *right;
- (void)setX:(float)x y:(float)y;
@end
@implementation HPDirPad
- (instancetype)init {
    if ((self = [super init])) {
        _xAxis = [HPAxis new]; _yAxis = [HPAxis new];
        _up = [HPButton new]; _down = [HPButton new]; _left = [HPButton new]; _right = [HPButton new];
    }
    return self;
}
- (void)setX:(float)x y:(float)y {
    self.xAxis.value = x; self.yAxis.value = y;
    self.right.value = x > 0 ? x : 0; self.left.value = x < 0 ? -x : 0;
    self.up.value    = y > 0 ? y : 0; self.down.value = y < 0 ? -y : 0;
}
HP_SAFE_FORWARD
@end

@class HPController;
@interface HPGamepad : NSObject
@property (nonatomic, strong) HPButton *buttonA, *buttonB, *buttonX, *buttonY;
@property (nonatomic, strong) HPButton *leftShoulder, *rightShoulder, *leftTrigger, *rightTrigger;
@property (nonatomic, strong) HPButton *leftThumbstickButton, *rightThumbstickButton;
@property (nonatomic, strong) HPButton *buttonMenu, *buttonOptions, *buttonHome;
@property (nonatomic, strong) HPDirPad *leftThumbstick, *rightThumbstick, *dpad;
@property (nonatomic, weak) HPController *controller;
@property (nonatomic, strong) NSDictionary *buttons;  // cho physicalInputProfile.buttons
@end
@implementation HPGamepad
- (instancetype)init {
    if ((self = [super init])) {
        _buttonA = [HPButton new]; _buttonB = [HPButton new]; _buttonX = [HPButton new]; _buttonY = [HPButton new];
        _leftShoulder = [HPButton new]; _rightShoulder = [HPButton new];
        _leftTrigger = [HPButton new]; _rightTrigger = [HPButton new];
        _leftThumbstickButton = [HPButton new]; _rightThumbstickButton = [HPButton new];
        _buttonMenu = [HPButton new]; _buttonOptions = [HPButton new]; _buttonHome = [HPButton new];
        _leftThumbstick = [HPDirPad new]; _rightThumbstick = [HPDirPad new]; _dpad = [HPDirPad new];
        _buttons = @{
            @"Button A": _buttonA, @"Button B": _buttonB, @"Button X": _buttonX, @"Button Y": _buttonY,
            @"Left Shoulder": _leftShoulder, @"Right Shoulder": _rightShoulder,
            @"Left Trigger": _leftTrigger, @"Right Trigger": _rightTrigger,
            @"Left Thumbstick Button": _leftThumbstickButton, @"Right Thumbstick Button": _rightThumbstickButton,
            @"Button Menu": _buttonMenu, @"Button Options": _buttonOptions, @"Button Home": _buttonHome,
        };
    }
    return self;
}
- (id)objectForKeyedSubscript:(id)key { return self.buttons[key]; }
- (NSDictionary *)dpads { return @{ @"Direction Pad": self.dpad, @"Left Thumbstick": self.leftThumbstick, @"Right Thumbstick": self.rightThumbstick }; }
- (NSDictionary *)elements { return self.buttons; }
- (NSDictionary *)allButtons { return self.buttons; }
HP_SAFE_FORWARD
@end

@interface HPController : NSObject
@property (nonatomic, strong) HPGamepad *pad;
@property (nonatomic) NSInteger playerIndex;
@end
@implementation HPController
- (instancetype)init { if ((self = [super init])) { _pad = [HPGamepad new]; _pad.controller = self; _playerIndex = 0; } return self; }
- (id)extendedGamepad      { return self.pad; }
- (id)physicalInputProfile { return self.pad; }
- (id)gamepad              { return nil; }
- (id)microGamepad         { return nil; }
- (id)motion               { return nil; }
- (id)haptics              { return nil; }
- (id)light                { return nil; }
- (id)battery              { return nil; }
- (NSString *)vendorName   { return @"HadesPad"; }
- (NSString *)productCategory { return @"Xbox One"; }
- (BOOL)isAttachedToDevice { return NO; }
- (BOOL)isSnapshot         { return NO; }
HP_SAFE_FORWARD
@end

static HPController *gPad = nil;

// Cài đặt (lưu NSUserDefaults "HadesPadSettings")
static float gBtnScale   = 1.0f;   // Cỡ nút
static float gBtnAlpha   = 0.75f;  // Độ đậm nút
static float gDeadZone   = 0.12f;  // Vùng chết cần analog
static BOOL  gFloatStick = YES;    // Cần trái nổi (MOBA)
static BOOL  gHaptic     = YES;    // Rung khi bấm
static BOOL  gShowRStick = YES;    // Hiện cần phải
static BOOL  gShowDpad   = YES;    // Hiện D-pad
static void HPLoadSettings(void) {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"HadesPadSettings"];
    if (![d isKindOfClass:NSDictionary.class]) return;
    if (d[@"scale"])  gBtnScale   = [d[@"scale"] floatValue];
    if (d[@"alpha"])  gBtnAlpha   = [d[@"alpha"] floatValue];
    if (d[@"dead"])   gDeadZone   = [d[@"dead"] floatValue];
    if (d[@"float"])  gFloatStick = [d[@"float"] boolValue];
    if (d[@"haptic"]) gHaptic     = [d[@"haptic"] boolValue];
    if (d[@"rstick"]) gShowRStick = [d[@"rstick"] boolValue];
    if (d[@"dpad"])   gShowDpad   = [d[@"dpad"] boolValue];
}
static void HPSaveSettings(void) {
    [[NSUserDefaults standardUserDefaults] setObject:@{ @"scale": @(gBtnScale), @"alpha": @(gBtnAlpha), @"dead": @(gDeadZone),
                                                        @"float": @(gFloatStick), @"haptic": @(gHaptic), @"rstick": @(gShowRStick), @"dpad": @(gShowDpad) } forKey:@"HadesPadSettings"];
}
static BOOL gPadOn = NO;
static IMP gOrigControllers = NULL;
static IMP gOrigCurrent = NULL;

static id HPControllers(id self, SEL _cmd) {
    if (gPadOn && gPad) return @[gPad];
    return gOrigControllers ? ((id(*)(id, SEL))gOrigControllers)(self, _cmd) : @[];
}
static id HPCurrent(id self, SEL _cmd) {
    if (gPadOn && gPad) return gPad;
    return gOrigCurrent ? ((id(*)(id, SEL))gOrigCurrent)(self, _cmd) : nil;
}

static void HPHookGameController(void) {
    Class gc = NSClassFromString(@"GCController");
    if (!gc) { PLOG(@"GCController not available"); return; }
    Class meta = object_getClass(gc);
    Method m = class_getClassMethod(gc, @selector(controllers));
    if (m) { gOrigControllers = method_getImplementation(m); class_replaceMethod(meta, @selector(controllers), (IMP)HPControllers, method_getTypeEncoding(m)); }
    Method c = class_getClassMethod(gc, sel_registerName("current"));
    if (c) { gOrigCurrent = method_getImplementation(c); class_replaceMethod(meta, sel_registerName("current"), (IMP)HPCurrent, method_getTypeEncoding(c)); }
    PLOG(@"GCController hooked");
}

static void HPSetConnected(BOOL on) {
    if (on == gPadOn) return;
    gPadOn = on;
    // GCControllerDidConnectNotification / DidDisconnect: giá trị hằng = đúng tên
    NSString *n = on ? @"GCControllerDidConnectNotification" : @"GCControllerDidDisconnectNotification";
    [[NSNotificationCenter defaultCenter] postNotificationName:n object:gPad];
    if (on) [[NSNotificationCenter defaultCenter] postNotificationName:@"GCControllerDidBecomeCurrentNotification" object:gPad];
    else    [[NSNotificationCenter defaultCenter] postNotificationName:@"GCControllerDidStopBeingCurrentNotification" object:gPad];
    PLOG(@"virtual controller %@", on ? @"CONNECTED" : @"DISCONNECTED");
}

// ═══════════════════════════════ Overlay UI ═══════════════════════════════

typedef NS_ENUM(NSInteger, HPKind) { HPKindButton, HPKindStick };

@interface HPControl : UIView
@property (nonatomic, copy) NSString *ident;
@property (nonatomic) HPKind kind;
@property (nonatomic, strong) HPButton *button;   // kind == Button
@property (nonatomic, strong) HPDirPad *stick;    // kind == Stick
@property (nonatomic, strong) UIView *knob;
@property (nonatomic, strong) UILabel *label;
@property (nonatomic) CGPoint defaultCenter;      // tỉ lệ 0..1
@property (nonatomic) BOOL editing;
@property (nonatomic, strong) UIColor *baseColor;
- (void)endTouch;
- (void)updateStickWithTouch:(UITouch *)t;
- (void)resetStick;
- (void)applyStyle;
@end

@implementation HPControl {
    CGPoint _dragStart, _centerStart;
}
- (instancetype)initWithIdent:(NSString *)ident title:(NSString *)title size:(CGSize)sz
                        color:(UIColor *)color kind:(HPKind)kind round:(BOOL)round {
    if ((self = [super initWithFrame:CGRectMake(0, 0, sz.width, sz.height)])) {
        _ident = ident; _kind = kind; _baseColor = color;
        self.multipleTouchEnabled = NO;
        self.backgroundColor = [color colorWithAlphaComponent:(kind == HPKindStick ? 0.18 : 0.35)];
        self.layer.cornerRadius = round ? sz.height / 2 : 10;
        self.layer.borderWidth = 2;
        self.layer.borderColor = [color colorWithAlphaComponent:0.85].CGColor;
        if (kind == HPKindStick) {
            CGFloat k = sz.width * 0.42;
            _knob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, k, k)];
            _knob.center = CGPointMake(sz.width / 2, sz.height / 2);
            _knob.layer.cornerRadius = k / 2;
            _knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45];
            _knob.userInteractionEnabled = NO;
            [self addSubview:_knob];
        }
        _label = [[UILabel alloc] initWithFrame:self.bounds];
        _label.text = title;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.textColor = [UIColor colorWithWhite:1 alpha:0.95];
        _label.font = [UIFont boldSystemFontOfSize:(sz.height < 40 ? 12 : 18)];
        _label.userInteractionEnabled = NO;
        [self addSubview:_label];
    }
    return self;
}
- (void)setEditing:(BOOL)editing {
    _editing = editing;
    self.layer.borderColor = editing ? UIColor.whiteColor.CGColor : [self.baseColor colorWithAlphaComponent:0.85].CGColor;
    self.layer.borderWidth = editing ? 3 : 2;
}
- (void)setPressedVisual:(BOOL)p {
    self.alpha = p ? MIN(1.0, gBtnAlpha + 0.25) : gBtnAlpha;
    CGFloat k = gBtnScale * (p ? 0.92 : 1.0);
    CGAffineTransform t = { k, 0, 0, k, 0, 0 }; self.transform = t;   // tránh link CoreGraphics
    if (p && gHaptic) {
        static UIImpactFeedbackGenerator *gen; if (!gen) gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [gen impactOccurred];
    }
}
- (void)applyStyle { [self setPressedVisual:NO]; }

- (void)updateStickWithTouch:(UITouch *)t {
    CGPoint p = [t locationInView:self];
    CGFloat r = self.bounds.size.width / 2;
    CGFloat dx = p.x - r, dy = p.y - r;
    CGFloat d = sqrt(dx * dx + dy * dy);
    if (d > r) { dx = dx / d * r; dy = dy / d * r; }
    self.knob.center = CGPointMake(r + dx, r + dy);
    float x = dx / r, y = -dy / r;
    if (fabsf(x) < gDeadZone) x = 0;        // vùng chết
    if (fabsf(y) < gDeadZone) y = 0;
    [self.stick setX:x y:y];
}
- (void)resetStick { self.knob.center = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2); [self.stick setX:0 y:0]; }

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *t = touches.anyObject;
    if (self.editing) { _dragStart = [t locationInView:self.superview]; _centerStart = self.center; return; }
    if (self.kind == HPKindStick) [self updateStickWithTouch:t];
    else { self.button.value = 1; [self setPressedVisual:YES]; }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *t = touches.anyObject;
    if (self.editing) {
        CGPoint p = [t locationInView:self.superview];
        self.center = CGPointMake(_centerStart.x + p.x - _dragStart.x, _centerStart.y + p.y - _dragStart.y);
        return;
    }
    if (self.kind == HPKindStick) [self updateStickWithTouch:t];
}
- (void)endTouch {
    if (self.editing) return;
    if (self.kind == HPKindStick) [self resetStick];
    else { self.button.value = 0; [self setPressedVisual:NO]; }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self endTouch]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self endTouch]; }
@end

// Vùng cần nổi (kiểu MOBA): chạm ở đâu trong nửa trái thì cần trái nhảy tới đó.
@interface HPFloatZone : UIView
@property (nonatomic, weak) HPControl *stick;
@property (nonatomic) CGPoint restCenter;     // vị trí nghỉ (theo bố cục đã lưu)
@end
@implementation HPFloatZone {
    UITouch *_active;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (_active || !self.stick || !gFloatStick) return;
    _active = touches.anyObject;
    CGPoint p = [_active locationInView:self.stick.superview];
    self.stick.center = p;
    self.stick.alpha = 1.0;
    [self.stick updateStickWithTouch:_active];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (_active && [touches containsObject:_active]) [self.stick updateStickWithTouch:_active];
}
- (void)finish:(NSSet<UITouch *> *)touches {
    if (!_active || ![touches containsObject:_active]) return;
    _active = nil;
    [self.stick resetStick];
    [UIView animateWithDuration:0.12 animations:^{ self.stick.center = self.restCenter; self.stick.alpha = gBtnAlpha; }];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self finish:touches]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self finish:touches]; }
@end

// Window phủ: khi TẮT chỉ nhận chạm ở nút PAD; khi BẬT nuốt mọi chạm (game không nhận).
@interface HPWindow : UIWindow
@property (nonatomic, weak) UIView *toggleButton;
@property (nonatomic, weak) UIView *padLayer;
@property (nonatomic, weak) UIView *editBar;
@property (nonatomic, weak) UIView *panel;
@end
@implementation HPWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    if (!v) return nil;
    if (self.toggleButton && [v isDescendantOfView:self.toggleButton]) return v;
    if (self.editBar && !self.editBar.hidden && [v isDescendantOfView:self.editBar]) return v;
    if (self.panel && !self.panel.hidden && [v isDescendantOfView:self.panel]) return v;
    if (gPadOn) return v;          // BẬT: nuốt hết (kể cả nền trống) -> game không nhận chạm
    return nil;                    // TẮT: cho chạm xuyên xuống game
}
@end

@interface HPRootVC : UIViewController
@property (nonatomic, weak) id overlay;
@end
@implementation HPRootVC
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if ([self.overlay respondsToSelector:@selector(relayout)]) [self.overlay performSelector:@selector(relayout)];
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeAll; }
@end

@interface HPOverlay : NSObject
@property (nonatomic, strong) HPWindow *window;
@property (nonatomic, strong) UIView *padLayer;
@property (nonatomic, strong) UIButton *toggle;
@property (nonatomic, strong) UIView *editBar;
@property (nonatomic, strong) NSMutableArray<HPControl *> *controls;
@property (nonatomic, strong) HPFloatZone *floatZone;
@property (nonatomic, strong) UIView *settingsPanel;
@property (nonatomic, weak) UISwitch *swShow;
@property (nonatomic, weak) HPControl *leftStick;
@property (nonatomic) BOOL editing;
@end

@implementation HPOverlay

static UIColor *HPRGB(int r, int g, int b) { return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1]; }

- (HPControl *)add:(NSString *)ident title:(NSString *)t size:(CGFloat)w :(CGFloat)h color:(UIColor *)c
            button:(HPButton *)b at:(CGPoint)rel round:(BOOL)round {
    HPControl *v = [[HPControl alloc] initWithIdent:ident title:t size:CGSizeMake(w, h) color:c kind:HPKindButton round:round];
    v.button = b; v.defaultCenter = rel; v.alpha = 0.85;
    [self.padLayer addSubview:v]; [self.controls addObject:v];
    return v;
}
- (HPControl *)addStick:(NSString *)ident title:(NSString *)t size:(CGFloat)s stick:(HPDirPad *)st at:(CGPoint)rel {
    HPControl *v = [[HPControl alloc] initWithIdent:ident title:t size:CGSizeMake(s, s) color:[UIColor colorWithWhite:0.85 alpha:1] kind:HPKindStick round:YES];
    v.stick = st; v.defaultCenter = rel; v.alpha = 0.85;
    [self.padLayer addSubview:v]; [self.controls addObject:v];
    return v;
}

- (void)buildControls {
    HPGamepad *g = gPad.pad;
    UIColor *grey = HPRGB(90, 90, 100);
    // Mặt nút: bố cục quen thuộc A dưới, B phải, X trái, Y trên
    [self add:@"A" title:@"A" size:62 :62 color:HPRGB(96, 187, 70)  button:g.buttonA at:CGPointMake(0.86, 0.80) round:YES];
    [self add:@"B" title:@"B" size:62 :62 color:HPRGB(222, 64, 52)  button:g.buttonB at:CGPointMake(0.94, 0.62) round:YES];
    [self add:@"X" title:@"X" size:62 :62 color:HPRGB(52, 120, 222) button:g.buttonX at:CGPointMake(0.78, 0.62) round:YES];
    [self add:@"Y" title:@"Y" size:62 :62 color:HPRGB(240, 196, 40) button:g.buttonY at:CGPointMake(0.86, 0.44) round:YES];
    // Vai / cò
    [self add:@"LB" title:@"LB" size:86 :38 color:grey button:g.leftShoulder  at:CGPointMake(0.10, 0.20) round:NO];
    [self add:@"LT" title:@"LT" size:86 :38 color:grey button:g.leftTrigger   at:CGPointMake(0.10, 0.08) round:NO];
    [self add:@"RB" title:@"RB" size:86 :38 color:grey button:g.rightShoulder at:CGPointMake(0.90, 0.20) round:NO];
    [self add:@"RT" title:@"RT" size:86 :38 color:grey button:g.rightTrigger  at:CGPointMake(0.90, 0.08) round:NO];
    // View / Menu
    [self add:@"VIEW" title:@"⧉" size:44 :32 color:grey button:g.buttonOptions at:CGPointMake(0.43, 0.08) round:YES];
    [self add:@"MENU" title:@"≡" size:44 :32 color:grey button:g.buttonMenu    at:CGPointMake(0.57, 0.08) round:YES];
    // Cần analog
    self.leftStick = [self addStick:@"LS" title:@"" size:140 stick:g.leftThumbstick  at:CGPointMake(0.13, 0.68)];
    [self addStick:@"RS" title:@"" size:110 stick:g.rightThumbstick at:CGPointMake(0.66, 0.82)];
    [self add:@"L3" title:@"L3" size:40 :40 color:grey button:g.leftThumbstickButton  at:CGPointMake(0.26, 0.50) round:YES];
    [self add:@"R3" title:@"R3" size:40 :40 color:grey button:g.rightThumbstickButton at:CGPointMake(0.66, 0.60) round:YES];
    // D-pad (4 nút)
    [self add:@"DU" title:@"▲" size:46 :46 color:grey button:g.dpad.up    at:CGPointMake(0.34, 0.66) round:NO];
    [self add:@"DD" title:@"▼" size:46 :46 color:grey button:g.dpad.down  at:CGPointMake(0.34, 0.90) round:NO];
    [self add:@"DL" title:@"◀" size:46 :46 color:grey button:g.dpad.left  at:CGPointMake(0.29, 0.78) round:NO];
    [self add:@"DR" title:@"▶" size:46 :46 color:grey button:g.dpad.right at:CGPointMake(0.39, 0.78) round:NO];
}

// d-pad: nút riêng -> cập nhật trục x/y của dpad mỗi khung
- (void)syncDpad {
    HPDirPad *d = gPad.pad.dpad;
    d.xAxis.value = d.right.value - d.left.value;
    d.yAxis.value = d.up.value - d.down.value;
}

- (NSDictionary *)savedLayout {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"HadesPadLayout3"];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
- (CGSize)screenSize {
    CGSize S = self.window.windowScene.coordinateSpace.bounds.size;
    if (S.width < 100 || S.height < 100) S = UIScreen.mainScreen.bounds.size;
    if (S.height > S.width) S = CGSizeMake(S.height, S.width);   // Hades luôn nằm ngang
    return S;
}
- (void)applyVisibility {
    NSSet *rs = [NSSet setWithObjects:@"RS", nil];
    NSSet *dp = [NSSet setWithObjects:@"DU", @"DD", @"DL", @"DR", nil];
    for (HPControl *c in self.controls) {
        BOOL hide = ([rs containsObject:c.ident] && !gShowRStick) || ([dp containsObject:c.ident] && !gShowDpad);
        if (hide) [c endTouch];
        c.hidden = hide;
    }
}
- (void)applyLayout {
    // Không tin bounds của view (lúc mới tạo có thể = 0): ép khung theo kích thước màn hình ngang
    CGSize S = [self screenSize];
    CGRect full = CGRectMake(0, 0, S.width, S.height);
    UIView *root = self.padLayer.superview;
    if (self.window.bounds.size.width < 100) self.window.frame = full;
    root.frame = full;
    self.padLayer.frame = full;
    NSDictionary *saved = [self savedLayout];
    for (HPControl *c in self.controls) {
        CGPoint rel = c.defaultCenter;
        NSArray *p = saved[c.ident];
        if ([p isKindOfClass:NSArray.class] && p.count == 2) {
            double x = [p[0] doubleValue], y = [p[1] doubleValue];
            if (x > 0.01 && x < 0.99 && y > 0.01 && y < 0.99) rel = CGPointMake(x, y);
        }
        c.center = CGPointMake(rel.x * S.width, rel.y * S.height);
    }
    NSArray *tp = saved[@"TOGGLE"];
    CGPoint trel = CGPointMake(0.5, 0.93);
    if ([tp isKindOfClass:NSArray.class] && tp.count == 2) {
        double x = [tp[0] doubleValue], y = [tp[1] doubleValue];
        if (x > 0.01 && x < 0.99 && y > 0.01 && y < 0.99) trel = CGPointMake(x, y);
    }
    self.toggle.center = CGPointMake(trel.x * S.width, trel.y * S.height);
    self.editBar.center = CGPointMake(S.width / 2, 28);
    self.floatZone.frame = CGRectMake(0, 0, S.width * 0.5, S.height);
    if (self.leftStick) self.floatZone.restCenter = self.leftStick.center;
    for (HPControl *c in self.controls) [c applyStyle];
    [self applyVisibility];
    PLOG(@"layout applied %.0fx%.0f", S.width, S.height);
}
- (void)saveLayout {
    CGSize S = [self screenSize];
    if (S.width < 100 || S.height < 100) return;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (HPControl *c in self.controls) d[c.ident] = @[@(c.center.x / S.width), @(c.center.y / S.height)];
    d[@"TOGGLE"] = @[@(self.toggle.center.x / S.width), @(self.toggle.center.y / S.height)];
    [[NSUserDefaults standardUserDefaults] setObject:d forKey:@"HadesPadLayout3"];
    PLOG(@"layout saved");
}

- (void)setPadVisible:(BOOL)on {
    HPSetConnected(on);
    if (on && !self.editing) [self applyLayout];   // xếp lại nút theo bố cục đã lưu mỗi lần hiện
    self.padLayer.hidden = !on;
    [self.toggle setTitle:(on ? @"PAD ✓" : @"PAD") forState:UIControlStateNormal];
    self.toggle.backgroundColor = on ? [HPRGB(96, 187, 70) colorWithAlphaComponent:0.75] : [UIColor colorWithWhite:0 alpha:0.45];
    if (!on) { for (HPControl *c in self.controls) [c endTouch]; [self setEditing:NO]; }
}
- (void)toggleTapped {
    if (self.editing) return;
    [self setPadVisible:!gPadOn];
}
- (void)toggleLong:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    if (self.editing) { [self setEditing:NO]; return; }
    [self showSettings:self.settingsPanel ? self.settingsPanel.hidden : YES];
}
- (void)toggleDrag:(UIPanGestureRecognizer *)g {
    if (!self.editing) return;
    CGPoint t = [g translationInView:self.padLayer.superview];
    self.toggle.center = CGPointMake(self.toggle.center.x + t.x, self.toggle.center.y + t.y);
    [g setTranslation:CGPointMake(0, 0) inView:self.padLayer.superview];
}
- (void)setEditing:(BOOL)editing {
    BOOL wasEditing = _editing;
    _editing = editing;
    for (HPControl *c in self.controls) c.editing = editing;
    self.editBar.hidden = !editing;
    self.floatZone.userInteractionEnabled = !editing;
    // CHỈ lưu khi thật sự vừa thoát chế độ chỉnh bố cục.
    // (Bản trước lưu cả lúc khởi động -> ghi đè bố cục bằng vị trí góc màn hình.)
    if (wasEditing && !editing) { [self saveLayout]; self.floatZone.restCenter = self.leftStick.center; }
}
- (void)resetTapped {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"HadesPadLayout3"];
    [self applyLayout];
}
- (void)doneTapped { [self setEditing:NO]; }


// ═══════════════════════════ Bảng cài đặt ═══════════════════════════
- (UISwitch *)panelSwitch:(NSString *)title on:(BOOL)on y:(CGFloat *)y action:(SEL)a {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, *y, 220, 30)];
    l.text = title; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:15];
    [self.settingsPanel addSubview:l];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.onTintColor = HPRGB(96, 187, 70);
    sw.on = on; sw.frame = CGRectMake(self.settingsPanel.bounds.size.width - 70, *y, 51, 31);
    [sw addTarget:self action:a forControlEvents:UIControlEventValueChanged];
    [self.settingsPanel addSubview:sw];
    *y += 40;
    return sw;
}
- (UISlider *)panelSlider:(NSString *)title value:(float)v min:(float)mn max:(float)mx y:(CGFloat *)y action:(SEL)a {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, *y, 140, 30)];
    l.text = title; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:15];
    [self.settingsPanel addSubview:l];
    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(150, *y, self.settingsPanel.bounds.size.width - 166, 30)];
    sl.minimumValue = mn; sl.maximumValue = mx; sl.value = v;
    [sl addTarget:self action:a forControlEvents:UIControlEventValueChanged];
    [self.settingsPanel addSubview:sl];
    *y += 40;
    return sl;
}
- (void)buildSettingsPanel {
    UIView *root = self.padLayer.superview;
    self.settingsPanel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 380, 452)];
    self.settingsPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.93];
    self.settingsPanel.layer.cornerRadius = 14;
    self.settingsPanel.hidden = YES;
    [root addSubview:self.settingsPanel];
    CGFloat y = 12;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 300, 26)];
    t.text = @"Tay cầm ảo"; t.textColor = UIColor.whiteColor; t.font = [UIFont boldSystemFontOfSize:18];
    [self.settingsPanel addSubview:t];
    y += 36;
    self.swShow  = [self panelSwitch:@"Hiện tay cầm ảo" on:gPadOn y:&y action:@selector(swShowChanged:)];
    [self panelSlider:@"Cỡ nút"        value:gBtnScale min:0.6 max:1.5  y:&y action:@selector(slScale:)];
    [self panelSlider:@"Độ đậm nút"    value:gBtnAlpha min:0.15 max:1.0 y:&y action:@selector(slAlpha:)];
    [self panelSlider:@"Vùng chết cần" value:gDeadZone min:0.0 max:0.4  y:&y action:@selector(slDead:)];
    [self panelSwitch:@"Cần trái nổi (kiểu MOBA)" on:gFloatStick y:&y action:@selector(swFloat:)];
    [self panelSwitch:@"Rung khi bấm" on:gHaptic y:&y action:@selector(swHaptic:)];
    [self panelSwitch:@"Hiện cần phải" on:gShowRStick y:&y action:@selector(swRStick:)];
    [self panelSwitch:@"Hiện D-pad" on:gShowDpad y:&y action:@selector(swDpad:)];
    y += 4;
    CGFloat w = (self.settingsPanel.bounds.size.width - 16 * 2 - 10 * 2) / 3;
    UIButton *b1 = [self barButton:@"Chỉnh bố cục" action:@selector(panelEdit)];
    UIButton *b2 = [self barButton:@"Đặt lại" action:@selector(resetTapped)];
    UIButton *b3 = [self barButton:@"Đóng" action:@selector(panelClose)];
    b1.frame = CGRectMake(16, y, w, 38); b2.frame = CGRectMake(16 + w + 10, y, w, 38); b3.frame = CGRectMake(16 + 2 * (w + 10), y, w, 38);
    for (UIButton *b in @[b1, b2, b3]) { b.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1]; [self.settingsPanel addSubview:b]; }
    y += 48;
    UILabel *h = [[UILabel alloc] initWithFrame:CGRectMake(16, y, self.settingsPanel.bounds.size.width - 32, 34)];
    h.text = @"Chạm PAD: bật/tắt. Giữ PAD: mở bảng này. Chỉnh bố cục: kéo từng nút rồi bấm Xong.";
    h.numberOfLines = 2; h.textColor = [UIColor colorWithWhite:0.7 alpha:1]; h.font = [UIFont systemFontOfSize:11];
    [self.settingsPanel addSubview:h];
}
- (void)showSettings:(BOOL)show {
    if (!self.settingsPanel) { [self buildSettingsPanel]; self.window.panel = self.settingsPanel; }
    CGSize S = [self screenSize];
    self.settingsPanel.center = CGPointMake(S.width / 2, S.height / 2);
    self.swShow.on = gPadOn;
    self.settingsPanel.hidden = !show;
    if (show) [self.settingsPanel.superview bringSubviewToFront:self.settingsPanel];
}
- (void)swShowChanged:(UISwitch *)sw { [self setPadVisible:sw.on]; }
- (void)slScale:(UISlider *)s { gBtnScale = s.value; for (HPControl *c in self.controls) [c applyStyle]; HPSaveSettings(); }
- (void)slAlpha:(UISlider *)s { gBtnAlpha = s.value; for (HPControl *c in self.controls) [c applyStyle]; HPSaveSettings(); }
- (void)slDead:(UISlider *)s  { gDeadZone = s.value; HPSaveSettings(); }
- (void)swFloat:(UISwitch *)s { gFloatStick = s.on; HPSaveSettings(); }
- (void)swHaptic:(UISwitch *)s { gHaptic = s.on; HPSaveSettings(); }
- (void)swRStick:(UISwitch *)s { gShowRStick = s.on; HPSaveSettings(); [self applyVisibility]; }
- (void)swDpad:(UISwitch *)s { gShowDpad = s.on; HPSaveSettings(); [self applyVisibility]; }
- (void)panelEdit  { [self showSettings:NO]; if (!gPadOn) [self setPadVisible:YES]; [self setEditing:YES]; }
- (void)panelClose { [self showSettings:NO]; }

- (UIButton *)barButton:(NSString *)t action:(SEL)a {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
    b.layer.cornerRadius = 8;
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)installInScene:(UIWindowScene *)scene {
    self.controls = [NSMutableArray array];
    self.window = [[HPWindow alloc] initWithWindowScene:scene];
    self.window.windowLevel = UIWindowLevelAlert + 10;
    self.window.backgroundColor = UIColor.clearColor;
    HPRootVC *vc = [HPRootVC new];
    vc.overlay = self;
    vc.view.backgroundColor = UIColor.clearColor;
    vc.view.multipleTouchEnabled = YES;
    self.window.rootViewController = vc;

    self.padLayer = [[UIView alloc] initWithFrame:vc.view.bounds];
    self.padLayer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.padLayer.multipleTouchEnabled = YES;
    self.padLayer.backgroundColor = UIColor.clearColor;
    self.padLayer.hidden = YES;
    [vc.view addSubview:self.padLayer];
    self.floatZone = [[HPFloatZone alloc] initWithFrame:CGRectMake(0, 0, 0, 0)];
    self.floatZone.backgroundColor = UIColor.clearColor;
    [self.padLayer addSubview:self.floatZone];   // nằm dưới mọi nút
    [self buildControls];
    self.floatZone.stick = self.leftStick;

    self.toggle = [UIButton buttonWithType:UIButtonTypeCustom];
    self.toggle.frame = CGRectMake(0, 0, 66, 30);
    self.toggle.layer.cornerRadius = 15;
    self.toggle.layer.borderWidth = 1;
    self.toggle.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.6].CGColor;
    self.toggle.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [self.toggle addTarget:self action:@selector(toggleTapped) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleLong:)];
    lp.minimumPressDuration = 0.6;
    [self.toggle addGestureRecognizer:lp];
    [self.toggle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(toggleDrag:)]];
    [vc.view addSubview:self.toggle];

    self.editBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 330, 40)];
    self.editBar.hidden = YES;
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 160, 40)];
    hint.text = @"Kéo nút để di chuyển";
    hint.textColor = UIColor.whiteColor;
    hint.font = [UIFont systemFontOfSize:13];
    [self.editBar addSubview:hint];
    UIButton *reset = [self barButton:@"Reset" action:@selector(resetTapped)];
    reset.frame = CGRectMake(165, 4, 75, 32);
    UIButton *done = [self barButton:@"Xong" action:@selector(doneTapped)];
    done.frame = CGRectMake(250, 4, 75, 32);
    [self.editBar addSubview:reset];
    [self.editBar addSubview:done];
    [vc.view addSubview:self.editBar];

    self.window.toggleButton = self.toggle;
    self.window.padLayer = self.padLayer;
    self.window.editBar = self.editBar;
    self.window.hidden = NO;   // không makeKey: để game giữ key window

    [self setPadVisible:NO];
    dispatch_async(dispatch_get_main_queue(), ^{ [self relayout]; });
    for (double t = 0.5; t < 8; t *= 2)   // lúc mới mở game kích thước màn hình có thể chưa ổn định
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self relayout]; });
    CADisplayLink *dl = [CADisplayLink displayLinkWithTarget:self selector:@selector(syncDpad)];
    [dl addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    PLOG(@"overlay installed");
}
- (void)relayout {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.editing) [self applyLayout];
    });
}
@end

// ═══════════════════════════════ Entry point ═══════════════════════════════
static HPOverlay *gOverlay = nil;

static void HPTryInstall(int attempt) {
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) { scene = (UIWindowScene *)s; break; }
    if (!scene) {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)s; break; }
    }
    if (!scene || attempt < 2) {
        if (attempt < 60)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ HPTryInstall(attempt + 1); });
        return;
    }
    gOverlay = [HPOverlay new];
    [gOverlay installInScene:scene];
}

void HadesPadInstall(void) {
    HPLoadSettings();
    gPad = [HPController new];
    HPHookGameController();
    dispatch_async(dispatch_get_main_queue(), ^{ HPTryInstall(0); });
}
