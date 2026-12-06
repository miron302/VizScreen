#import "VZSBarsView.h"
#import "VZSShared.h"
#import <QuartzCore/QuartzCore.h>

@implementation VZSBarsView {
    CAShapeLayer *_shape;
    CADisplayLink *_link;
    float _target[VZS_N_BANDS];
    float _cur[VZS_N_BANDS];
    float _vel[VZS_N_BANDS];
    CFTimeInterval _lastData;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        _barCount = 32; _sensitivity = 1.0; _barColor = UIColor.whiteColor;

        _shape = [CAShapeLayer layer];
        _shape.fillColor = _barColor.CGColor;
        _shape.actions = @{ @"path": [NSNull null], @"fillColor": [NSNull null], @"position": [NSNull null], @"bounds": [NSNull null] };
        [self.layer addSublayer:_shape];

        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        _link.paused = YES;
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    return self;
}

// never swallow touches meant for the icons underneath
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }

- (void)layoutSubviews {
    [super layoutSubviews];
    _shape.frame = self.bounds;
}

- (void)setBarColor:(UIColor *)barColor {
    _barColor = barColor ?: UIColor.whiteColor;
    _shape.fillColor = _barColor.CGColor;
}

- (void)setLevels:(const uint8_t *)levels count:(NSInteger)count {
    NSInteger n = MIN(count, VZS_N_BANDS);
    for (NSInteger i = 0; i < n; i++) _target[i] = levels[i] / 255.0f;
    _lastData = CACurrentMediaTime();
    _link.paused = NO;
}

- (void)step:(CADisplayLink *)l {
    BOOL stale = (CACurrentMediaTime() - _lastData) > 0.25;
    float k = (float)MIN(MAX(l.targetTimestamp - l.timestamp, 0.001), 0.05) * 60.0f;
    int n = (int)MAX(4, MIN(VZS_N_BANDS, _barCount));
    float sens = (float)_sensitivity, peak = 0;

    for (int i = 0; i < n; i++) {
        int a = i * VZS_N_BANDS / n, b = MAX(a + 1, (i + 1) * VZS_N_BANDS / n);
        float m = 0;
        for (int j = a; j < b && j < VZS_N_BANDS; j++) m = MAX(m, _target[j]);
        float t = stale ? 0 : MIN(1.0f, m * sens);

        if (t > _cur[i]) {                       // fast attack
            _cur[i] += (t - _cur[i]) * MIN(1.0f, 0.7f * k);
            _vel[i] = 0;
        } else {                                 // cava-style gravity fall-off
            _vel[i] += 0.0015f * k;
            _cur[i] = MAX(t, _cur[i] - _vel[i] * k);
        }
        peak = MAX(peak, _cur[i]);
    }
    [self redraw:n];

    if (stale && peak < 0.01f) {
        memset(_cur, 0, sizeof(_cur)); memset(_vel, 0, sizeof(_vel));
        _shape.path = NULL;
        _link.paused = YES;
    }
}

// 8-bit look: discrete square-ish blocks, pixel-snapped, no smoothing.
- (void)redraw:(int)n {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    if (W < 1 || H < 1) return;
    CGFloat s = UIScreen.mainScreen.scale;

    CGFloat gx = MIN(MAX(W / n * 0.2, 1.0), 5.0);
    CGFloat bw = (W - gx * (n - 1)) / n;
    CGFloat gy = 1.0;
    int rows = (int)MAX(6, MIN(48, round(H / 5.0)));
    CGFloat bh = (H - gy * (rows - 1)) / rows;

    CGMutablePathRef p = CGPathCreateMutable();
    for (int i = 0; i < n; i++) {
        int lit = _cur[i] < 0.03f ? 0 : MIN(rows, (int)ceilf(_cur[i] * rows));
        CGFloat x = round(i * (bw + gx) * s) / s;
        CGFloat w = MAX(1.0 / s, round(bw * s) / s);
        for (int r = 0; r < lit; r++) {
            CGFloat y = H - (r + 1) * bh - r * gy;
            CGPathAddRect(p, NULL, CGRectMake(x, round(y * s) / s, w, round(bh * s) / s));
        }
    }
    _shape.path = p;
    CGPathRelease(p);
}
@end
