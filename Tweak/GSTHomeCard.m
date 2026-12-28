// GSTHomeCard.m - the Home Screen as a card, to the right of the newest app
//
// The idea comes from SBCard by Julio Verne. SBCard adds a made-up app to iOS's own list of recent apps. On iOS 15
// that list feeds scenes, snapshots and saved state, so AppSwitcherPro leaves it alone: this card is an ordinary view in a
// place of its own, and only the scrolling range of the switcher knows about it.
#import "GST.h"

@interface GSTHomeCard () <UIGestureRecognizerDelegate> @end

@implementation GSTHomeCard {
    UIView *_card, *_picture;
    CGFloat _lift;                        // how far it has been pulled up
    BOOL _shown;
    NSUInteger _generation;
    CFTimeInterval _pictureAt;
}
+ (instancetype)shared { static GSTHomeCard *h; static dispatch_once_t t; dispatch_once(&t, ^{ h = [self new]; }); return h; }
- (BOOL)shown { return _shown; }

#pragma mark Picture

static UIWindow *windowOfClass(NSString *name) {
    SEL all = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if (![UIWindow respondsToSelector:all]) return nil;
    NSArray *windows = ((id (*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, all, YES, NO);
    for (UIWindow *w in windows) if ([w isKindOfClass:NSClassFromString(name)] && w.screen == UIScreen.mainScreen) return w;
    return nil;
}
static BOOL covered(void) {               // lock screen, Notification Center or an open folder
    return GSTBool(GSTGet(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance"), @"isUILocked")
        || GSTBool(GSTGet(NSClassFromString(@"SBCoverSheetPresentationManager"), @"sharedInstance"), @"isVisible")
        || GSTBool(GSTGet(NSClassFromString(@"SBIconController"), @"sharedInstance"), @"hasOpenFolder");
}
- (void)usePicture:(UIView *)v {
    [_picture removeFromSuperview];
    _picture = v;
    v.userInteractionEnabled = NO;
    [_card insertSubview:v atIndex:0];
    v.frame = _card.bounds;
}
// Call while the Home Screen is on screen and nothing is moving. It copies what the screen already shows, so blur,
// widgets and folders look right and it costs next to nothing.
- (void)takePicture {
    CGRect full = UIScreen.mainScreen.bounds;
    if (full.size.width > full.size.height || covered()) return;
    @try {
        CFTimeInterval t = CACurrentMediaTime();
        UIView *shot = [UIScreen.mainScreen snapshotViewAfterScreenUpdates:NO];
        if (!shot) { GSTLog(@"home card: no snapshot"); return; }
        UIView *v = [[UIView alloc] initWithFrame:full];
        shot.frame = full;
        [v addSubview:shot];
        // The clock in the status bar would be old by the time it is seen again. Cover that strip with wallpaper.
        UIView *wall = [windowOfClass(@"_SBWallpaperWindow") snapshotViewAfterScreenUpdates:NO];
        if (wall) {
            UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0, 0, full.size.width, full.size.height > 2 * full.size.width ? 44 : 20)];
            strip.clipsToBounds = YES; wall.frame = full;
            [strip addSubview:wall]; [v addSubview:strip];
        }
        [self build];
        [self usePicture:v];
        _pictureAt = t;
        static BOOL once; if (!once) { once = YES; GSTLog(@"home card: picture taken in %.0f ms, wallpaper strip %d", (CACurrentMediaTime() - t) * 1000, wall != nil); }
    } @catch (NSException *e) { GSTLog(@"home card: picture failed: %@", e); }
}
// Nothing seen since the respring, for example when an app was opened from the lock screen: draw it instead.
- (void)drawPicture {
    CGRect full = UIScreen.mainScreen.bounds;
    UIWindow *wall = windowOfClass(@"_SBWallpaperWindow");
    id icons = GSTGet(NSClassFromString(@"SBIconController"), @"sharedInstance");
    UIView *home = [icons isKindOfClass:UIViewController.class] && [icons isViewLoaded] ? [icons view] : windowOfClass(@"SBHomeScreenWindow");
    GSTLog(@"home card: drawing the picture, wallpaper %d, icons %d", wall != nil, home != nil);
    @try {
        UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithSize:full.size] imageWithActions:^(UIGraphicsImageRendererContext *x) {
            [wall.layer renderInContext:x.CGContext];
            [home.layer renderInContext:x.CGContext];
        }];
        [self usePicture:[[UIImageView alloc] initWithImage:i]];
    } @catch (NSException *e) { GSTLog(@"home card: drawing failed: %@", e); }
}

#pragma mark Card

static BOOL roundScreen(void) { CGSize s = UIScreen.mainScreen.bounds.size; return s.height > 2 * s.width; }
// The same corners as the app cards. Some tweaks change those, so ask a card instead of assuming.
- (void)matchCorners {
    SEL radius = NSSelectorFromString(@"effectivePageViewPresentationCornerRadius");
    for (UIView *v in _card.superview.subviews) {
        if (![v isKindOfClass:NSClassFromString(@"SBFluidSwitcherItemContainer")] || ![v respondsToSelector:radius]) continue;
        double r = ((double (*)(id, SEL))objc_msgSend)(v, radius);
        UIView *page = GSTGet(v, @"_pageView");
        static BOOL once; if (!once) { once = YES; GSTLog(@"home card: app cards have corners of %.1f, page %.1f", r, page.layer.cornerRadius); }
        if (r >= 0 && r <= 60) _card.layer.cornerRadius = r;
        return;
    }
}
- (void)build {
    if (_card) return;
    _card = [[UIView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    _card.clipsToBounds = YES;
    _card.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1];
    _card.layer.cornerRadius = roundScreen() ? 39 : 10;       // until an app card shows the exact value
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.isAccessibilityElement = YES; _card.accessibilityLabel = @"Home Screen"; _card.accessibilityTraits = UIAccessibilityTraitButton;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
    UIPanGestureRecognizer *pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)];
    tap.delegate = pull.delegate = self;
    [_card addGestureRecognizer:tap]; [_card addGestureRecognizer:pull];
}
// The cards' own container, so scrolling that starts on this card works as on any other.
static UIView *containerOfCards(void) {
    UIView *v = GSTIvar(gSwitcher, "_contentView");
    return [v isKindOfClass:UIView.class] && [v isDescendantOfView:gSwitcher.view] ? v : gSwitcher.view;
}
- (void)show {
    GSTMetrics m = GSTCurrentMetrics();
    if (!m.home || !gSwitcher.isViewLoaded) { [self remove]; return; }
    [self build];
    if (!_picture) [self drawPicture];
    _generation++; _lift = 0; _shown = YES;
    [_card.layer removeAllAnimations];
    _card.alpha = 1; _card.hidden = NO; _card.userInteractionEnabled = YES;
    UIView *c = containerOfCards();
    if (_card.superview != c) [c addSubview:_card];
    [self matchCorners];
    NSUInteger g = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (g == self->_generation && self->_shown) [self matchCorners]; });
    static BOOL once; if (!once) { once = YES; GSTLog(@"home card: shown in %@", NSStringFromClass(c.class)); }
}
- (void)remove { _shown = NO; _generation++; [_card.layer removeAllAnimations]; [_card removeFromSuperview]; }
- (void)placeWithMetrics:(GSTMetrics)m offset:(CGFloat)offset {
    if (!_shown) return;
    if (!m.home) { [self remove]; return; }
    CGFloat s = GSTScale(m);
    _card.transform = CGAffineTransformMakeScale(s, s);
    _card.center = [_card.superview convertPoint:CGPointMake(GSTHomeCenterX(m, offset), GSTCardCenterY(m) + _lift) fromView:gSwitcher.view];
}
- (CGRect)frame { return _shown ? [gSwitcher.view convertRect:_card.bounds fromView:_card] : CGRectNull; }

#pragma mark Moving

- (void)glideFrom:(CGPoint)from scale:(CGFloat)k fade:(BOOL)fade {
    if (!_shown) return;
    CGPoint a = [_card.superview convertPoint:from fromView:gSwitcher.view], b = _card.center;
    CATransform3D now = _card.layer.transform;
    CASpringAnimation *move = GSTLayerSpring(@"position"), *size = GSTLayerSpring(@"transform");
    move.additive = YES;
    move.fromValue = [NSValue valueWithCGPoint:CGPointMake(a.x - b.x, a.y - b.y)]; move.toValue = [NSValue valueWithCGPoint:CGPointZero];
    size.fromValue = [NSValue valueWithCATransform3D:CATransform3DScale(now, k, k, 1)]; size.toValue = [NSValue valueWithCATransform3D:now];
    [_card.layer addAnimation:move forKey:@"gst.move"]; [_card.layer addAnimation:size forKey:@"gst.size"];
    if (!fade) return;
    CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
    in.fromValue = @0; in.toValue = @1; in.duration = 0.1;
    [_card.layer addAnimation:in forKey:@"gst.in"];
}
- (void)leaveOnStage:(UIView *)stage animated:(BOOL)animated {
    if (!_shown) return;
    CGRect r = self.frame, screen = gSwitcher.view.bounds;
    _shown = NO;
    NSUInteger g = ++_generation;
    BOOL seen = CGRectIntersectsRect(r, screen) && _card.alpha > 0;
    if (!animated || !seen || !stage) { [self remove]; return; }
    _card.userInteractionEnabled = NO;
    BOOL grow = self.goingHome;
    CGPoint start = [stage convertPoint:_card.center fromView:_card.superview];
    if (grow) {
        // Grow until it matches the real Home Screen underneath, then let that take over. AppSwitcherPro's own window is
        // used for this because iOS may hide the switcher right away.
        CGAffineTransform t = _card.transform;
        [_card.layer removeAllAnimations];
        [stage insertSubview:_card atIndex:0];
        _card.transform = t; _card.center = start;
    }
    UIViewPropertyAnimator *a = [[UIViewPropertyAnimator alloc] initWithDuration:0 timingParameters:GSTSpring(GST_SPRING, 0)];
    UIView *card = _card;
    [a addAnimations:^{
        if (grow) { if (!roundScreen()) card.layer.cornerRadius = 0; card.transform = CGAffineTransformIdentity; card.center = CGPointMake(CGRectGetMidX(stage.bounds), CGRectGetMidY(stage.bounds)); }
        else { card.center = CGPointMake(card.center.x + screen.size.width, card.center.y); card.alpha = 0; }
    }];
    [a startAnimation];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((grow ? GST_HANDOVER + 0.02 : 0.33) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (g != self->_generation) return;
        [UIView animateWithDuration:0.12 animations:^{ card.alpha = 0; } completion:^(BOOL f) { if (g == self->_generation) [self remove]; }];
    });
}

#pragma mark Touch

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (![g isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    CGPoint v = [(UIPanGestureRecognizer *)g velocityInView:gSwitcher.view];
    return v.y < 0 && fabs(v.y) > fabs(v.x);           // sideways belongs to the switcher
}
// iOS closes the switcher when empty space is tapped. This is not empty space.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)o {
    return [g isKindOfClass:UITapGestureRecognizer.class] && [o isKindOfClass:UITapGestureRecognizer.class] && o.view != _card;
}
- (void)tapped { GSTGoHome(); }
- (BOOL)accessibilityActivate { GSTGoHome(); return YES; }
// Swiped away: close every app, as in SBCard. Locked apps stay, and then the card comes back.
- (void)pulled:(UIPanGestureRecognizer *)g {
    GSTMetrics m = GSTCurrentMetrics();
    CGFloat y = [g translationInView:gSwitcher.view].y, v = [g velocityInView:gSwitcher.view].y, x = GSTHomeOffset(m);
    UIScrollView *cards = GSTIvar(gSwitcher, "_scrollView");
    if ([cards isKindOfClass:UIScrollView.class]) x = cards.contentOffset.x;
    if (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged) { _lift = MIN(y, 0); [self placeWithMetrics:m offset:x]; return; }
    BOOL away = g.state == UIGestureRecognizerStateEnded && (v < -900 || (-_lift > GSTCardHeight(m) * 0.35 && v < 200));
    NSUInteger gen = _generation;
    UIViewPropertyAnimator *a = [[UIViewPropertyAnimator alloc] initWithDuration:0 timingParameters:GSTSpring(GST_SPRING, 0)];
    _lift = away ? -(GSTCardCenterY(m) + GSTCardHeight(m)) : 0;
    [a addAnimations:^{ [self placeWithMetrics:m offset:x]; }];
    [a startAnimation];
    if (!away) return;
    GSTLog(@"home card: swiped away, closing apps");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ GSTCloseAll(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (gen != self->_generation || !self->_shown) return;      // the switcher has closed
        self->_lift = 0; self->_card.alpha = 0;
        [GSTOverlay.shared cardsChanged];
        [UIView animateWithDuration:0.25 animations:^{ self->_card.alpha = 1; }];
    });
}
@end
