// iPASTORENetflixHades.dylib — stub + window fix
// Load path: @executable_path/Frameworks/iPASTORENetflixHades.dylib
//
// Vấn đề: AppDelegate của game (application:didFinishLaunchingWithOptions:) gọi
//   [[self window] setRootViewController:<NetflixSplash VC>]
// nhưng window vốn do Main.storyboard tạo. Bản này không có Main storyboard hợp lệ
// nên [self window] == nil -> splash gán vào nil -> không có window nào -> màn đen.
// Fix: thay getter -window của AppDelegate: nếu nil thì tạo UIWindow, gán lại và hiện lên.
// Chỉ dùng Foundation + objc runtime (không cần link UIKit, workflow giữ nguyên).

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>

void HadesPadInstall(void);   // HadesPad.m: tay cầm ảo

#define HLOG(fmt, ...) NSLog(@"[HadesStub] " fmt, ##__VA_ARGS__)

typedef struct { double x, y, w, h; } HRect;

static IMP gOrigWindow = NULL;
static BOOL gMadeWindow = NO;

static id HadesFindWindowScene(void) {
    id app = ((id(*)(id, SEL))objc_msgSend)((id)NSClassFromString(@"UIApplication"), sel_registerName("sharedApplication"));
    if (!app) return nil;
    id scenes = ((id(*)(id, SEL))objc_msgSend)(app, sel_registerName("connectedScenes"));
    Class wsCls = NSClassFromString(@"UIWindowScene");
    for (id s in scenes) if ([s isKindOfClass:wsCls]) return s;
    return nil;
}

static id HadesWindowGetter(id self, SEL _cmd) {
    id w = gOrigWindow ? ((id(*)(id, SEL))gOrigWindow)(self, _cmd) : nil;
    if (w || gMadeWindow) return w;
    gMadeWindow = YES;

    Class winCls = NSClassFromString(@"UIWindow");
    id scene = HadesFindWindowScene();
    if (scene) {
        w = ((id(*)(id, SEL, id))objc_msgSend)([winCls alloc], sel_registerName("initWithWindowScene:"), scene);
        HLOG(@"window was nil -> created UIWindow with scene");
    } else {
        id screen = ((id(*)(id, SEL))objc_msgSend)((id)NSClassFromString(@"UIScreen"), sel_registerName("mainScreen"));
        HRect r = ((HRect(*)(id, SEL))objc_msgSend)(screen, sel_registerName("bounds"));
        w = ((id(*)(id, SEL, HRect))objc_msgSend)([winCls alloc], sel_registerName("initWithFrame:"), r);
        HLOG(@"window was nil -> created UIWindow with screen bounds %.0fx%.0f", r.w, r.h);
    }
    if ([self respondsToSelector:sel_registerName("setWindow:")])
        ((void(*)(id, SEL, id))objc_msgSend)(self, sel_registerName("setWindow:"), w);
    ((void(*)(id, SEL))objc_msgSend)(w, sel_registerName("makeKeyAndVisible"));
    // trả lại qua getter gốc nếu được (đã setWindow), nếu không thì trả w
    id w2 = gOrigWindow ? ((id(*)(id, SEL))gOrigWindow)(self, _cmd) : nil;
    return w2 ?: w;
}

__attribute__((constructor))
static void iPASTOREInit(void) {
    HLOG(@"iPASTORENetflixHades loaded (window fix build)");
    HadesPadInstall();
    const char *mainImage = _dyld_get_image_name(0);
    SEL dfl = sel_registerName("application:didFinishLaunchingWithOptions:");
    unsigned int n = 0;
    const char **names = objc_copyClassNamesForImage(mainImage, &n);
    for (unsigned int i = 0; i < n; i++) {
        Class c = objc_getClass(names[i]);
        if (!c || !class_getInstanceMethod(c, dfl)) continue;
        Method m = class_getInstanceMethod(c, sel_registerName("window"));
        if (!m) { HLOG(@"%s has no -window", names[i]); continue; }
        gOrigWindow = method_getImplementation(m);
        class_replaceMethod(c, sel_registerName("window"), (IMP)HadesWindowGetter, method_getTypeEncoding(m));
        HLOG(@"hooked -[%s window]", names[i]);
    }
    free(names);
}
