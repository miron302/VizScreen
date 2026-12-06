#import "VZSHost.h"
#import "VZSBarsView.h"
#import "VZSShared.h"
#import "VZSColor.h"
#import <notify.h>
#import <dlfcn.h>

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
@end
@interface SpringBoard : UIApplication
- (id)_accessibilityFrontMostApplication;
@end

typedef void (*VZSMRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*VZSMRRegisterFn)(dispatch_queue_t);

#pragma mark - Config

@interface VZSConfig : NSObject
@property (nonatomic) BOOL enabled, adapt;
@property (nonatomic) NSInteger bars;
@property (nonatomic) CGFloat sens, height;
@property (nonatomic, strong) UIColor *color;
@end
@implementation VZSConfig
+ (instancetype)loadPrefix:(NSString *)p from:(NSUserDefaults *)d {
    VZSConfig *c = [VZSConfig new];
    id v;
    #define K(x) [NSString stringWithFormat:@"%@_%@", p, x]
    v = [d objectForKey:K(@"enabled")]; c.enabled = v ? [v boolValue] : YES;
    v = [d objectForKey:K(@"adapt")];   c.adapt   = v ? [v boolValue] : NO;
    v = [d objectForKey:K(@"bars")];    c.bars    = v ? [v integerValue] : 32;
    v = [d objectForKey:K(@"sens")];    c.sens    = v ? [v doubleValue] : 1.0;
    v = [d objectForKey:K(@"height")];  c.height  = v ? [v doubleValue] : 48;
    c.color = VZSColorFromHex([d stringForKey:K(@"color")], VZSColorFromHex(VZS_DEFAULT_COLOR_HEX, UIColor.systemPinkColor));
    #undef K
    c.bars = MAX(4, MIN(64, c.bars));
    c.sens = MAX(0.1, MIN(5.0, c.sens));
    c.height = MAX(16, c.height);
    return c;
}
@end

#pragma mark - Cover art colour

static UIColor *VZSDominantColor(UIImage *img) {
    if (!img.CGImage) return nil;
    enum { S = 24 };
    uint8_t px[S * S * 4];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, S, S, 8, S * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!c) return nil;
    CGContextDrawImage(c, CGRectMake(0, 0, S, S), img.CGImage);
    CGContextRelease(c);

    double R = 0, G = 0, B = 0, W = 0;
    for (int i = 0; i < S * S; i++) {
        double a = px[i*4+3] / 255.0; if (a < 0.5) continue;
        double r = px[i*4] / 255.0 / a, g = px[i*4+1] / 255.0 / a, b = px[i*4+2] / 255.0 / a;
        double mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b));
        double sat = mx > 0 ? (mx - mn) / mx : 0;
        double w = sat * sat * mx + 0.02;           // favour vivid pixels
        R += r * w; G += g * w; B += b * w; W += w;
    }
    if (W <= 0) return nil;
    UIColor *base = [UIColor colorWithRed:R / W green:G / W blue:B / W alpha:1];
    CGFloat h, s, v, a;
    [base getHue:&h saturation:&s brightness:&v alpha:&a];
    return [UIColor colorWithHue:h saturation:MAX(s, 0.55) brightness:MAX(v, 0.85) alpha:1]; // keep it readable
}

#pragma mark - Host

@implementation VZSHost {
    int _bandTok[VZS_N_TOKENS];
    int _enabledTok, _blankTok, _frameTok, _prefsTok;
    uint8_t _levels[VZS_N_BANDS];
    NSMutableDictionary<NSString *, VZSBarsView *> *_views;
    NSMutableDictionary<NSString *, VZSConfig *> *_configs;
    UIColor *_artColor;
    VZSMRGetInfoFn _mrGetInfo;
    NSTimer *_demoTimer;
    BOOL _loggedFirstFrame;
}

+ (instancetype)shared {
    static VZSHost *h; static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [VZSHost new]; });
    return h;
}

- (instancetype)init {
    if ((self = [super init])) {
        _views = [NSMutableDictionary new];
        _configs = [NSMutableDictionary new];

        for (int t = 0; t < VZS_N_TOKENS; t++) {
            char name[96]; snprintf(name, sizeof name, VZS_BAND_NOTIFY_FMT, t);
            notify_register_check(name, &_bandTok[t]);
        }
        notify_register_check(VZS_ENABLED_NOTIFY, &_enabledTok);
        notify_register_check("com.apple.springboard.hasBlankedScreen", &_blankTok);

        __weak VZSHost *ws = self;
        notify_register_dispatch(VZS_FRAME_NOTIFY, &_frameTok, dispatch_get_main_queue(), ^(int t) { [ws onFrame]; });
        notify_register_dispatch(VZS_PREFS_NOTIFY, &_prefsTok, dispatch_get_main_queue(), ^(int t) { [ws reload]; });

        [self reload];
        [self setupNowPlaying];
    }
    return self;
}

#pragma mark Prefs

- (void)reload {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:VZS_DOMAIN];
    _configs[@"hs"] = [VZSConfig loadPrefix:@"hs" from:d];
    _configs[@"ls"] = [VZSConfig loadPrefix:@"ls" from:d];
    int st = notify_set_state(_enabledTok, (_configs[@"hs"].enabled || _configs[@"ls"].enabled) ? 1 : 0);
    NSLog(@"[VizScreen] SB prefs loaded: hs=%d ls=%d (set_state=%d)", _configs[@"hs"].enabled, _configs[@"ls"].enabled, st);

    BOOL demo = [d boolForKey:@"demo"];
    if (demo && !_demoTimer) {
        __weak VZSHost *ws = self;
        _demoTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) { [ws demoTick]; }];
        [[NSRunLoop mainRunLoop] addTimer:_demoTimer forMode:NSRunLoopCommonModes];
    } else if (!demo && _demoTimer) {
        [_demoTimer invalidate]; _demoTimer = nil;
    }
    [self refreshArt];
    [self applyAll];
}

- (void)applyAll { for (NSString *ctx in _views) [self applyTo:ctx]; }

- (void)applyTo:(NSString *)ctx {
    VZSBarsView *v = _views[ctx]; VZSConfig *cfg = _configs[ctx];
    if (!v || !cfg) return;
    v.hidden = !cfg.enabled;
    v.barCount = cfg.bars;
    v.sensitivity = cfg.sens;
    v.barColor = (cfg.adapt && _artColor) ? _artColor : cfg.color;
    if (v.superview) [self layoutView:v inRoot:v.superview config:cfg];
}

- (void)layoutView:(VZSBarsView *)v inRoot:(UIView *)root config:(VZSConfig *)cfg {
    CGRect b = root.bounds;
    CGFloat h = MIN(cfg.height, floor(b.size.height / 2.0));   // never taller than half of the screen
    v.frame = CGRectMake(0, b.size.height - h, b.size.width, h); // screen bottom, independent of the dock
}

- (void)attachToView:(UIView *)root context:(NSString *)ctx {
    if (!root) return;
    VZSBarsView *v = _views[ctx];
    if (!v) {
        v = [[VZSBarsView alloc] initWithFrame:CGRectZero];
        _views[ctx] = v;
        NSLog(@"[VizScreen] SB created '%@' bars view in %@ (bounds %@)", ctx, NSStringFromClass([root class]), NSStringFromCGRect(root.bounds));
    }
    if ([ctx isEqualToString:@"hs"]) {
        // Home Screen: behind the icons and the dock
        if (v.superview != root || root.subviews.firstObject != v) [root insertSubview:v atIndex:0];
    } else {
        // Lock Screen: on top
        if (v.superview != root || root.subviews.lastObject != v) [root addSubview:v];
    }
    [self applyTo:ctx];
}

#pragma mark Audio frames

- (BOOL)isLocked {
    SBLockScreenManager *m = [NSClassFromString(@"SBLockScreenManager") sharedInstance];
    return [m respondsToSelector:@selector(isUILocked)] ? [m isUILocked] : NO;
}

- (BOOL)appInFront {
    SpringBoard *sb = (SpringBoard *)UIApplication.sharedApplication;
    return [sb respondsToSelector:@selector(_accessibilityFrontMostApplication)] ? ([sb _accessibilityFrontMostApplication] != nil) : NO;
}

- (VZSBarsView *)activeView {
    return [self isLocked] ? _views[@"ls"] : ([self appInFront] ? nil : _views[@"hs"]);
}

- (void)demoTick {
    uint64_t blanked = 0;
    notify_get_state(_blankTok, &blanked);
    if (blanked) return;
    static double ph = 0;
    ph += 0.12;
    for (int i = 0; i < VZS_N_BANDS; i++) {
        double a = 0.5 + 0.5 * sin(ph * 1.3 + i * 0.35);
        double b = 0.6 + 0.4 * sin(ph * 0.7 + i * 0.11);
        _levels[i] = (uint8_t)(MAX(0.0, MIN(1.0, a * b * 1.1)) * 255.0);
    }
    VZSBarsView *target = [self activeView];
    if (target && !target.hidden) [target setLevels:_levels count:VZS_N_BANDS];
}

- (void)onFrame {
    if (_demoTimer) return;
    if (!_loggedFirstFrame) { _loggedFirstFrame = YES; NSLog(@"[VizScreen] SB got first audio frame notification"); }
    uint64_t blanked = 0;
    notify_get_state(_blankTok, &blanked);
    if (blanked) return;

    for (int t = 0; t < VZS_N_TOKENS; t++) {
        uint64_t v = 0;
        notify_get_state(_bandTok[t], &v);
        for (int j = 0; j < 8; j++) _levels[t * 8 + j] = (uint8_t)((v >> (8 * j)) & 0xFF);
    }

    VZSBarsView *target = [self activeView];
    if (target && !target.hidden) [target setLevels:_levels count:VZS_N_BANDS];
}

#pragma mark Now playing artwork

- (void)setupNowPlaying {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!h) return;
    VZSMRRegisterFn reg = (VZSMRRegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    _mrGetInfo = (VZSMRGetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    if (reg) reg(dispatch_get_main_queue());

    __weak VZSHost *ws = self;
    [[NSNotificationCenter defaultCenter] addObserverForName:@"kMRMediaRemoteNowPlayingInfoDidChangeNotification"
                                                      object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *n) { [ws refreshArt]; }];
    [self refreshArt];
}

- (void)refreshArt {
    if (!_mrGetInfo) return;
    if (!(_configs[@"hs"].adapt || _configs[@"ls"].adapt)) return;
    __weak VZSHost *ws = self;
    _mrGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
        NSDictionary *d = (__bridge NSDictionary *)info;
        NSData *art = d[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        UIColor *c = nil;
        if ([art isKindOfClass:[NSData class]] && art.length) c = VZSDominantColor([UIImage imageWithData:art]);
        VZSHost *s = ws; if (!s) return;
        s->_artColor = c;
        [s applyAll];
    });
}
@end
