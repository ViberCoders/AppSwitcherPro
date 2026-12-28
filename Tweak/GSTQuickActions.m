// GSTQuickActions.m - round buttons that slide in while the newest card is pulled left
#import "GST.h"

@interface GSTActionButton : UIView
@property (nonatomic, copy) NSString *action;
@property (nonatomic, strong) UIVisualEffectView *circle;
@property (nonatomic, strong) UIView *tint;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *label;
@end
@implementation GSTActionButton @end

static const CGFloat kSize = 50;

static NSString *symbolFor(NSString *a) {
    if ([a isEqual:@"play"]) return GSTBool(GSTGet(NSClassFromString(@"SBMediaController"), @"sharedInstance"), @"isPlaying") ? @"pause.fill" : @"play.fill";
    return @{ @"next": @"forward.fill", @"closeall": @"xmark", @"respring": @"arrow.clockwise", @"unlockall": @"lock.open.fill", @"cc": @"switch.2", @"battery": @"battery.25" }[a];
}
static NSString *nameFor(NSString *a) {
    if ([a isEqual:@"play"]) return [symbolFor(a) hasPrefix:@"pause"] ? @"PAUSE" : @"PLAY";
    return @{ @"next": @"NEXT", @"closeall": @"CLOSE ALL", @"respring": @"RESPRING", @"unlockall": @"UNLOCK ALL", @"cc": @"CONTROL CENTER", @"battery": @"LOW POWER" }[a];
}
static UIImage *imageFor(NSString *a) {
    NSString *s = symbolFor(a);
    return s ? [UIImage systemImageNamed:s withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]] : nil;
}

@implementation GSTQuickActionsView {
    NSMutableArray<GSTActionButton *> *_buttons;
    NSInteger _chosen;
    BOOL _next;                     // pulled far enough for Next instead of Play
    CFTimeInterval _since;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) { self.userInteractionEnabled = NO; _chosen = -1; _buttons = [NSMutableArray new]; }
    return self;
}
- (NSInteger)count { return _buttons.count; }

- (void)reload {
    [_buttons makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [_buttons removeAllObjects];
    _chosen = -1; _next = NO;
    GSTPrefs *p = GSTPrefs.shared;
    if (!p.quickActions) return;
    for (NSString *a in p.qaEnabled) {
        if (!imageFor(a)) continue;
        GSTActionButton *b = [[GSTActionButton alloc] initWithFrame:CGRectMake(0, 0, kSize, kSize)];
        b.action = a;
        b.circle = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:p.qaDark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight]];
        b.circle.frame = b.bounds; b.circle.layer.cornerRadius = kSize / 2; b.circle.clipsToBounds = YES;
        [b addSubview:b.circle];
        b.tint = [[UIView alloc] initWithFrame:b.bounds];
        b.tint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55]; b.tint.layer.cornerRadius = kSize / 2; b.tint.alpha = 0;
        [b addSubview:b.tint];
        b.icon = [[UIImageView alloc] initWithFrame:b.bounds];
        b.icon.contentMode = UIViewContentModeCenter; b.icon.image = imageFor(a);
        [b addSubview:b.icon];
        b.label = [[UILabel alloc] initWithFrame:CGRectMake(kSize / 2 - 55, kSize + 4, 110, 14)];
        b.label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]; b.label.textAlignment = NSTextAlignmentCenter;
        b.label.textColor = UIColor.whiteColor; b.label.text = nameFor(a); b.label.alpha = 0;
        b.label.layer.shadowOpacity = 0.5; b.label.layer.shadowRadius = 2; b.label.layer.shadowOffset = CGSizeZero;
        [b addSubview:b.label];
        b.layer.shadowColor = UIColor.systemRedColor.CGColor; b.layer.shadowRadius = 12; b.layer.shadowOffset = CGSizeZero; b.layer.shadowOpacity = 0;
        b.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:b.bounds].CGPath;
        b.hidden = YES;
        [self addSubview:b]; [_buttons addObject:b];
        [self paint:b red:NO];
    }
}
- (void)paint:(GSTActionButton *)b red:(BOOL)red {
    BOOL dark = GSTPrefs.shared.qaDark;
    b.icon.tintColor = red ? UIColor.systemRedColor : (dark ? UIColor.whiteColor : UIColor.blackColor);
    b.tint.alpha = red ? 1 : 0;
    b.label.alpha = red ? 1 : 0;
    b.layer.shadowOpacity = red ? 0.8 : 0;
    b.transform = red ? CGAffineTransformMakeScale(1.12, 1.12) : CGAffineTransformIdentity;
}
- (void)updateWithMetrics:(GSTMetrics)m pull:(double)pull finger:(CGFloat)y touching:(BOOL)touching {
    int n = (int)_buttons.count;
    double reveal = GSTReveal(pull);
    NSInteger want = touching ? GSTActionAt(m, n, pull, y) : -1;
    BOOL next = want >= 0 && [_buttons[want].action isEqual:@"play"] && pull >= GST_QA_NEXT;
    for (int i = 0; i < n; i++) {
        _buttons[i].hidden = reveal <= 0;                     // fully off screen until the card is pulled
        _buttons[i].center = CGPointMake(GSTActionX(m.width, reveal), GSTActionY(m, i, n));
    }
    if (want == _chosen && next == _next) return;
    NSInteger old = _chosen;
    _chosen = want; _since = CACurrentMediaTime();
    if (next != _next) {
        _next = next;
        for (GSTActionButton *b in _buttons) if ([b.action isEqual:@"play"]) { NSString *a = next ? @"next" : @"play"; b.icon.image = imageFor(a); b.label.text = nameFor(a); }
    }
    if (want >= 0 && GSTPrefs.shared.qaHaptic) [[UISelectionFeedbackGenerator new] selectionChanged];
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        if (old >= 0 && old < n) [self paint:self->_buttons[old] red:NO];
        if (want >= 0) [self paint:self->_buttons[want] red:YES];
    } completion:nil];
}
- (void)fingerLifted {
    if (_chosen < 0 || _chosen >= (NSInteger)_buttons.count) return;
    double held = CACurrentMediaTime() - _since, need = MAX(GSTPrefs.shared.qaDelay, 0.12);     // a quick flick past never triggers
    NSString *a = _next ? @"next" : _buttons[_chosen].action;
    if (held < need) { GSTLog(@"action %@ held %.2f of %.2f, ignored", a, held, need); return; }
    [self run:a];
}

- (void)run:(NSString *)a {
    if (GSTPrefs.shared.qaHaptic) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    GSTLog(@"action %@", a);
    id media = GSTGet(NSClassFromString(@"SBMediaController"), @"sharedInstance");
    @try {
        if ([a isEqual:@"play"]) {
            SEL s = NSSelectorFromString(@"togglePlayPauseForEventSource:");
            if ([media respondsToSelector:s]) ((BOOL (*)(id, SEL, long long))objc_msgSend)(media, s, 0);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self reload]; GSTRefreshLocks(); });
        } else if ([a isEqual:@"next"]) {
            SEL s = NSSelectorFromString(@"changeTrack:eventSource:");
            if ([media respondsToSelector:s]) ((BOOL (*)(id, SEL, int, long long))objc_msgSend)(media, s, 1, 0);
        } else if ([a isEqual:@"closeall"]) GSTCloseAll();
        else if ([a isEqual:@"unlockall"]) { [GSTPrefs.shared unlockAll]; GSTRefreshLocks(); }
        else if ([a isEqual:@"cc"]) {
            id cc = GSTGet(NSClassFromString(@"SBControlCenterController"), @"sharedInstance");
            SEL s = NSSelectorFromString(@"presentAnimated:");
            if ([cc respondsToSelector:s]) ((void (*)(id, SEL, BOOL))objc_msgSend)(cc, s, YES);
        } else if ([a isEqual:@"respring"]) {
            id system = GSTGet(NSClassFromString(@"FBSystemService"), @"sharedInstance");
            SEL s = NSSelectorFromString(@"exitAndRelaunch:");
            if ([system respondsToSelector:s]) ((void (*)(id, SEL, BOOL))objc_msgSend)(system, s, YES);
        } else if ([a isEqual:@"battery"]) {
            [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/LowPowerMode.framework"] load];
            id mode = GSTGet(NSClassFromString(@"_PMLowPowerMode"), @"sharedInstance");
            SEL s = NSSelectorFromString(@"setPowerMode:fromSource:");
            if ([mode respondsToSelector:s]) ((BOOL (*)(id, SEL, long long, id))objc_msgSend)(mode, s, NSProcessInfo.processInfo.lowPowerModeEnabled ? 0 : 1, @"SpringBoard");
            else GSTLog(@"action battery: not available");
        }
    } @catch (NSException *e) { GSTLog(@"action %@ failed: %@", a, e); }
}
@end
