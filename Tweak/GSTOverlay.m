// GSTOverlay.m - the live Control Center under the switcher cards
//
// iOS keeps ONE shared grid of Control Center modules and moves it between hosts: whichever
// CCUIModularControlCenterViewController calls -_reparentAndBecomeActive gets it. AppSwitcherPro makes a small
// subclass that hosts the grid inside a paging scroll view. Every module is the real one, with its own
// state, long press and expanded view, and the normal Control Center takes the grid back when it opens.
#import "GST.h"

static const NSInteger kPassThrough = 0x475354;   // tag for views that never take touches
static const CGFloat kSideMargin = 16, kSpacing = 8;

#pragma mark - Views

@interface GSTOverlay (Diagnostics)
- (void)logTilesUnder:(UITouch *)touch;
@end

@interface GSTWindow : UIWindow @end
@implementation GSTWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    // Empty areas belong to the switcher below.
    if (v == self || v.tag == kPassThrough) return nil;
    return v;
}
- (BOOL)_canShowWhileLocked { return NO; }
- (BOOL)_canBecomeKeyWindow { return NO; }
- (void)sendEvent:(UIEvent *)e {
    // The first touches after a respring go into the log, to see which view gets them.
    static int logged;
    if (e.type == UIEventTypeTouches && logged < 12) for (UITouch *t in [e touchesForWindow:self]) if (t.phase == UITouchPhaseBegan) {
        NSMutableArray *chain = [NSMutableArray new];
        for (UIView *v = t.view; v && v != self && chain.count < 14; v = v.superview)
            [chain addObject:[NSStringFromClass(v.class) stringByAppendingString:v.userInteractionEnabled ? @"" : @"(off)"]];
        logged++;
        GSTLog(@"touch %@: %@", NSStringFromCGPoint([t locationInView:self]), [chain componentsJoinedByString:@" < "]);
        if (logged <= 4) [GSTOverlay.shared logTilesUnder:t];
    }
    [super sendEvent:e];
}
@end

@interface GSTRootController : UIViewController @end
@implementation GSTRootController
- (void)loadView { self.view = [UIView new]; self.view.tag = kPassThrough; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (BOOL)shouldAutorotate { return NO; }
- (BOOL)_canShowWhileLocked { return NO; }
@end

@interface GSTPanelScrollView : UIScrollView
- (NSString *)describe:(CGPoint)p;
@property (nonatomic, copy) void (^touched)(void);     // a new finger is about to land
@end
@implementation GSTPanelScrollView
static BOOL inSlider(UIView *view, UIView *stop) {
    for (UIView *v = view; v && v != stop; v = v.superview)
        if ([v isKindOfClass:UISlider.class] || [NSStringFromClass(v.class) containsString:@"Slider"]) return YES;
    return NO;
}
// The deepest control under a point. It only trusts the control's own size: some iOS versions keep tiles inside
// containers that are smaller than what they show, and UIKit's own search gives up at those.
static UIView *controlAt(UIView *v, CGPoint p) {
    if (v.hidden) return nil;
    for (UIView *s in v.subviews.reverseObjectEnumerator) { UIView *c = controlAt(s, [s convertPoint:p fromView:v]); if (c) return c; }
    return [v isKindOfClass:UIControl.class] && ((UIControl *)v).enabled && v.alpha > 0.01 && CGRectContainsPoint(v.bounds, p) ? v : nil;
}
static BOOL shows(UIView *v, UIView *stop) {            // nothing on the way up is faded out
    for (; v && v != stop; v = v.superview) if (v.hidden || v.alpha < 0.01) return NO;
    return YES;
}
- (UIView *)grid { for (UIView *v in self.subviews) if ([NSStringFromClass(v.class) hasPrefix:@"CCUI"]) return v; return nil; }
- (UIView *)tileAt:(CGPoint)p {
    UIView *grid = self.grid; CGPoint q = [grid convertPoint:p fromView:self];
    for (UIView *t in grid.subviews) if (!t.hidden && t.bounds.size.width > 20 && CGRectContainsPoint(t.frame, q)) return t;
    return nil;
}
// The strips just above and below the tiles can be dragged too.
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return CGRectContainsPoint(CGRectInset(self.bounds, 0, -10), p); }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    if (e && self.touched && [self pointInside:p withEvent:e]) self.touched();
    UIView *v = [super hitTest:p withEvent:e], *grid = self.grid;
    if (!v || (v != self && v != grid)) return v;
    // UIKit found no tile. If there is one, hand it the touch. Otherwise it is empty space, which drags the pages.
    UIView *tile = [self tileAt:p];
    if (!tile) return self;
    UIView *c = controlAt(tile, [tile convertPoint:p fromView:self]);
    return c && shows(c, self) ? c : tile;
}
- (NSString *)describe:(CGPoint)p {
    UIView *g = self.grid, *t = [self tileAt:p];
    NSMutableString *s = [NSMutableString stringWithFormat:@"grid %@ bounds %@ alpha %.2f hidden %d touch %d", NSStringFromCGRect(g.frame), NSStringFromCGRect(g.bounds), g.alpha, g.hidden, g.userInteractionEnabled];
    for (int i = 0; t && i < 8; i++) {
        [s appendFormat:@"\n      %@ %@ alpha %.2f hidden %d touch %d", NSStringFromClass(t.class), NSStringFromCGRect(t.frame), t.alpha, t.hidden, t.userInteractionEnabled];
        t = t.subviews.lastObject;
    }
    return s;
}
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return !inSlider(view, self); }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (g == self.panGestureRecognizer) {
        // A drag that starts on brightness or volume belongs to that slider and never turns the page.
        CGPoint p = [g locationInView:self], t = [self.panGestureRecognizer translationInView:self];
        if (inSlider([self hitTest:CGPointMake(p.x - t.x, p.y - t.y) withEvent:nil], self)) return NO;
    }
    return [super gestureRecognizerShouldBegin:g];
}
@end

#pragma mark - Host controller, subclassed at run time from CCUIModularControlCenterViewController

@interface GSTOverlay () <UIScrollViewDelegate>
@property (nonatomic, strong) GSTPanelScrollView *scroll;
@property (nonatomic, strong) UIView *parking;      // gives the status label a hidden home
- (void)setModuleExpanded:(BOOL)expanded;
- (void)attachToHostView:(UIView *)view;
- (void)tidyTiles;
@end

// UIKit insists that these containers are inside the host's own view, so they are attached the moment iOS asks.
static id host_modules(UIViewController *self, SEL _cmd) { [GSTOverlay.shared attachToHostView:self.view]; return GSTOverlay.shared.scroll; }
static id host_labels(UIViewController *self, SEL _cmd)  { [GSTOverlay.shared attachToHostView:self.view]; return GSTOverlay.shared.parking; }
static BOOL host_locked(id self, SEL _cmd) { return NO; }
static void callSuper(id self, SEL cmd, id a, id b) {
    Class sup = class_getSuperclass(objc_lookUpClass("GSTControlCenterHost"));
    if (class_getInstanceMethod(sup, cmd)) ((void (*)(id, SEL, id, id))class_getMethodImplementation(sup, cmd))(self, cmd, a, b);
}
static void host_willOpen(id self, SEL cmd, id a, id b)  { [GSTOverlay.shared setModuleExpanded:YES]; callSuper(self, cmd, a, b); }
static void host_didOpen(id self, SEL cmd, id a, id b)  { callSuper(self, cmd, a, b); [GSTOverlay.shared tidyTiles]; }
static void host_didClose(id self, SEL cmd, id a, id b) { callSuper(self, cmd, a, b); [GSTOverlay.shared tidyTiles]; }
static void host_willClose(id self, SEL cmd, id a, id b) { [GSTOverlay.shared setModuleExpanded:NO];  callSuper(self, cmd, a, b); }
static void host_dismissCC(id self, SEL cmd, id ctx) {
    // A module asked Control Center to close, for example to open an app. iOS leaves the switcher by itself then.
    GSTLog(@"module asked to dismiss");
}

static Class hostClass(void) {
    Class made = objc_lookUpClass("GSTControlCenterHost");
    if (made) return made;
    Class base = NSClassFromString(@"CCUIModularControlCenterViewController");
    if (!base) { GSTLog(@"panel: no CCUIModularControlCenterViewController"); return Nil; }
    Class c = objc_allocateClassPair(base, "GSTControlCenterHost", 0);
    if (!c) return Nil;
    class_addMethod(c, NSSelectorFromString(@"_moduleCollectionViewContainerView"), (IMP)host_modules, "@@:");
    class_addMethod(c, NSSelectorFromString(@"_statusLabelViewContainerView"), (IMP)host_labels, "@@:");
    class_addMethod(c, NSSelectorFromString(@"_canShowWhileLocked"), (IMP)host_locked, "B@:");
    class_addMethod(c, NSSelectorFromString(@"moduleCollectionViewController:willOpenExpandedModule:"), (IMP)host_willOpen, "v@:@@");
    class_addMethod(c, NSSelectorFromString(@"moduleCollectionViewController:willCloseExpandedModule:"), (IMP)host_willClose, "v@:@@");
    class_addMethod(c, NSSelectorFromString(@"moduleCollectionViewController:didOpenExpandedModule:"), (IMP)host_didOpen, "v@:@@");
    class_addMethod(c, NSSelectorFromString(@"moduleCollectionViewController:didCloseExpandedModule:"), (IMP)host_didClose, "v@:@@");
    class_addMethod(c, NSSelectorFromString(@"dismissControlCenterForContentModuleContext:"), (IMP)host_dismissCC, "v@:@");
    objc_registerClassPair(c);
    return c;
}

#pragma mark - Overlay

@implementation GSTOverlay {
    GSTWindow *_window;
    UIView *_content;                 // panel and quick actions, fades as one
    UIVisualEffectView *_background, *_dim;
    UIViewController *_host;
    GSTQuickActionsView *_actions;
    NSMutableDictionary<NSString *, UIView *> *_names;     // icon and name per app
    CGFloat _edge, _spacing, _dragStart;
    BOOL _owning, _failed;
    NSUInteger _generation;
    NSMapTable<UIView *, NSArray *> *_revealed;            // tile contents that iOS had left invisible
    BOOL _gridTouch, _gridScroll, _touching;
    CGFloat _fingerY;
    double _stops[32]; int _stopCount;
    UIScrollView *_cards;             // the switcher's scroll view, watched while visible
    UIView *_labels;                  // holds the icons and names
    UIImageView *_house;              // under the Home Screen card
    UIView *_catcher;                 // in the switcher's own window, under the panel
    CGFloat _caughtAt;
    UIViewPropertyAnimator *_slide, *_settle;
    NSTimer *_watch; int _looks, _repairs;
}
+ (instancetype)shared { static GSTOverlay *o; static dispatch_once_t t; dispatch_once(&t, ^{ o = [self new]; }); return o; }

- (UIWindow *)switcherWindow { return gSwitcher.isViewLoaded ? gSwitcher.view.window : nil; }

- (BOOL)build {
    if (_window) return YES;
    UIWindow *below = self.switcherWindow;
    UIWindowScene *scene = below.windowScene;
    if (!scene) for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)s).screen == UIScreen.mainScreen) { scene = (UIWindowScene *)s; break; }
    if (!scene) { GSTLog(@"overlay: no window scene"); return NO; }

    _window = [[GSTWindow alloc] initWithWindowScene:scene];
    _window.frame = UIScreen.mainScreen.bounds;
    _window.windowLevel = (below ? below.windowLevel : UIWindowLevelNormal) + 1;
    _window.backgroundColor = UIColor.clearColor;
    _window.rootViewController = [GSTRootController new];
    GSTLog(@"overlay: switcher window %@ level %.1f", NSStringFromClass(below.class), below.windowLevel);

    UIView *root = _window.rootViewController.view;
    _content = [[UIView alloc] initWithFrame:root.bounds];
    _content.tag = kPassThrough;
    _content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root addSubview:_content];
    _labels = [[UIView alloc] initWithFrame:root.bounds];
    _labels.userInteractionEnabled = NO;
    _labels.autoresizingMask = _content.autoresizingMask;
    [_content addSubview:_labels];

    _background = [[UIVisualEffectView alloc] initWithEffect:nil];
    _background.layer.cornerCurve = kCACornerCurveContinuous;
    _background.clipsToBounds = YES;
    _background.userInteractionEnabled = NO;

    _scroll = [GSTPanelScrollView new];
    _scroll.delegate = self;
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = YES;
    _scroll.delaysContentTouches = NO;             // toggles and sliders react at once
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;

    // iOS decides which window gets a touch by what is drawn there. Empty panel space draws nothing, so touches went
    // to the switcher below. Mark the panel as solid, and give it a tint far too faint to see.
    _scroll.backgroundColor = [UIColor colorWithWhite:0 alpha:0.02];
    SEL solid = NSSelectorFromString(@"setHitTestsAsOpaque:");
    if ([_scroll.layer respondsToSelector:solid]) ((void (*)(id, SEL, BOOL))objc_msgSend)(_scroll.layer, solid, YES);
    else GSTLog(@"panel: no hitTestsAsOpaque");
    __weak GSTOverlay *me = self;
    _scroll.touched = ^{ [me holdPage]; };

    _parking = [UIView new];
    _parking.hidden = YES;

    _actions = [[GSTQuickActionsView alloc] initWithFrame:root.bounds];
    _actions.autoresizingMask = _content.autoresizingMask;
    [_content addSubview:_actions];

    _dim = [[UIVisualEffectView alloc] initWithEffect:nil];
    _dim.frame = root.bounds;
    _dim.autoresizingMask = _content.autoresizingMask;
    _dim.userInteractionEnabled = NO;
    [root addSubview:_dim];
    return YES;
}

// Second net for the empty space: a clear view in the switcher itself, exactly under the panel. If a touch still
// falls through, it lands here and moves the pages, instead of moving the cards.
- (void)placeCatcher {
    UIView *home = gSwitcher.isViewLoaded ? gSwitcher.view : nil;
    if (!home || !GSTPanelWanted()) { _catcher.hidden = YES; return; }
    if (!_catcher) {
        _catcher = [UIView new];
        [_catcher addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(caught:)]];
    }
    if (_catcher.superview != home) [home addSubview:_catcher];
    [home bringSubviewToFront:_catcher];
    _catcher.frame = [home convertRect:_scroll.frame fromView:nil];
    _catcher.hidden = NO;
}
- (void)caught:(UIPanGestureRecognizer *)g {
    CGFloat top = -_scroll.contentInset.top, end = MAX(top, _scroll.contentSize.height + _scroll.contentInset.bottom - _scroll.bounds.size.height);
    if (g.state == UIGestureRecognizerStateBegan) {
        static BOOL once; if (!once) { once = YES; GSTLog(@"panel: empty space caught below the panel"); }
        [self stopSettling];
        _caughtAt = _scroll.contentOffset.y; _dragStart = _caughtAt - top;
    }
    CGFloat y = _caughtAt - [g translationInView:_window].y, v = -[g velocityInView:_window].y / 1000;     // points per ms, as in UIScrollView
    if (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged)
        _scroll.contentOffset = CGPointMake(0, GSTRubber(y, top, end, _scroll.bounds.size.height));
    else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        CGFloat aim = GSTClamp(y + v * 180, top, end);
        if (GSTPrefs.shared.paging) aim = GSTPanelRest(_stops, _stopCount, _dragStart, aim - top, v) + top;
        [self settleAt:aim velocity:v * 1000];
    }
}
// Pages come to rest on the same kind of spring, starting with the speed of the finger.
- (void)settleAt:(CGFloat)y velocity:(CGFloat)v {
    [self stopSettling];
    [_scroll setContentOffset:_scroll.contentOffset animated:NO];      // ends UIKit's own glide or bounce
    CGFloat way = y - _scroll.contentOffset.y;
    if (fabs(way) < 0.5) { _scroll.contentOffset = CGPointMake(0, y); return; }
    _settle = [[UIViewPropertyAnimator alloc] initWithDuration:0 timingParameters:GSTSpring(15, GSTClamp(v / way, -30, 30))];
    __weak UIScrollView *s = _scroll;
    [_settle addAnimations:^{ s.contentOffset = CGPointMake(0, y); }];
    __weak GSTOverlay *me = self; __weak UIViewPropertyAnimator *mine = _settle;
    [_settle addCompletion:^(UIViewAnimatingPosition p) { GSTOverlay *o = me; if (o && o->_settle == mine) o->_settle = nil; }];
    [_settle startAnimation];
}
// A finger landed while a page was still moving: hold it there. If that was only a tap, finish the page afterwards.
- (void)holdPage {
    if (_settle.state != UIViewAnimatingStateActive) return;
    [self stopSettling];
    if (GSTPrefs.shared.paging) [self finishPageSoon];
}
- (void)finishPageSoon {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!self->_visible || self->_settle || self->_scroll.isDragging) return;
        if (self->_scroll.isTracking) { [self finishPageSoon]; return; }
        CGFloat top = -self->_scroll.contentInset.top, at = self->_scroll.contentOffset.y - top;
        [self settleAt:GSTPanelRest(self->_stops, self->_stopCount, at, at, 0) + top velocity:0];
    });
}
- (void)stopSettling {
    if (_settle.state == UIViewAnimatingStateActive) [_settle stopAnimation:YES];      // stays where it is on screen
    _settle = nil;
}

- (void)attachToHostView:(UIView *)view {
    if (_scroll.superview == view) return;
    for (UIView *v in @[_background, _scroll, _parking]) [view addSubview:v];
}
- (UIViewController *)hostController {
    if (_host || _failed) return _host;
    @try {
        id cc = GSTGet(NSClassFromString(@"SBControlCenterController"), @"sharedInstance");
        id agent = GSTGet(cc, @"systemAgent") ?: GSTIvar(cc, "_systemAgent");
        Class c = hostClass();
        SEL init = NSSelectorFromString(@"initWithSystemAgent:");
        if (!c || !agent || ![c instancesRespondToSelector:init]) {
            GSTLog(@"panel: cannot create host (class %d, agent %d)", c != Nil, agent != nil);
            _failed = YES; return nil;
        }
        _host = ((id (*)(id, SEL, id))objc_msgSend)([c alloc], init, agent);
        _host.view.tag = kPassThrough;
        _host.view.frame = _content.bounds;
        _host.view.backgroundColor = UIColor.clearColor;
        _host.view.autoresizingMask = _content.autoresizingMask;
        [_window.rootViewController addChildViewController:_host];
        [_content insertSubview:_host.view belowSubview:_actions];
        // The panel lives inside the host's view, so modules find the right controller up the responder chain.
        [self attachToHostView:_host.view];
        [_host didMoveToParentViewController:_window.rootViewController];
    } @catch (NSException *e) { GSTLog(@"panel: host failed: %@", e); _host = nil; _failed = YES; }
    return _host;
}

- (UIViewController *)modules { return GSTGet(_host, @"moduleCollectionViewController"); }

#pragma mark Taking and giving back the modules

- (void)setModulesVisible:(BOOL)visible {
    UIViewController *m = self.modules;
    SEL state = NSSelectorFromString(@"_appearState");
    if (![m respondsToSelector:state]) return;
    int s = ((int (*)(id, SEL))objc_msgSend)(m, state);       // 0 gone, 1 appearing, 2 visible, 3 disappearing
    if (visible ? s != 0 : s != 2) return;
    [m beginAppearanceTransition:visible animated:NO];
    [m endAppearanceTransition];
}
- (void)takeModules {
    if (_owning || !self.hostController) return;
    @try {
        SEL take = NSSelectorFromString(@"_reparentAndBecomeActive");
        if (![_host respondsToSelector:take]) { GSTLog(@"panel: no _reparentAndBecomeActive"); _failed = YES; return; }
        ((void (*)(id, SEL))objc_msgSend)(_host, take);
        UIViewController *m = self.modules;
        if (!m) { GSTLog(@"panel: no module controller"); return; }
        if (![m.view isDescendantOfView:_scroll]) {
            GSTLog(@"panel: grid landed in %@, moving it", NSStringFromClass(m.view.superview.class));
            [_scroll addSubview:m.view];
        }
        _owning = YES;
        // Control Center switches its grid off while it is closed. Remember that, and switch it on for the panel.
        _gridTouch = m.view.userInteractionEnabled; m.view.userInteractionEnabled = YES;
        if ([m.view isKindOfClass:UIScrollView.class]) { _gridScroll = ((UIScrollView *)m.view).scrollEnabled; ((UIScrollView *)m.view).scrollEnabled = NO; }
        _host.view.userInteractionEnabled = YES;
        [self setModulesVisible:YES];
        [self revealTiles:YES];
        [self layoutPanel];
        [self tidyTiles];
        static BOOL once; if (!once) { once = YES; GSTLog(@"panel: touch was %d, %lu modules, tile %.1f gap %.1f, content %@", _gridTouch, (unsigned long)m.view.subviews.count, _edge, _spacing, NSStringFromCGSize(_scroll.contentSize)); }
    } @catch (NSException *e) { GSTLog(@"panel: take failed: %@", e); }
}
- (void)giveBackModules {
    if (!_owning) return;
    _owning = NO;
    @try {
        SEL dismiss = NSSelectorFromString(@"dismissExpandedModuleAnimated:completion:");
        SEL count = NSSelectorFromString(@"expandedModuleCount");
        UIViewController *m = self.modules;
        BOOL expanded = [m respondsToSelector:count] && ((NSUInteger (*)(id, SEL))objc_msgSend)(m, count) > 0;
        if (expanded && [_host respondsToSelector:dismiss]) ((void (*)(id, SEL, BOOL, id))objc_msgSend)(_host, dismiss, NO, nil);
        [self setModuleExpanded:NO];
        [self setModulesVisible:NO];
        [self unrevealTiles];
        m.view.userInteractionEnabled = _gridTouch;
        if ([m.view isKindOfClass:UIScrollView.class]) ((UIScrollView *)m.view).scrollEnabled = _gridScroll;
        SEL resign = NSSelectorFromString(@"_resignActive");
        if ([_host respondsToSelector:resign]) ((void (*)(id, SEL))objc_msgSend)(_host, resign);
        [self tidyTiles:"returned"];
    } @catch (NSException *e) { GSTLog(@"panel: give back failed: %@", e); }
}

#pragma mark Invisible tiles
// When the real Control Center closes, iOS leaves the contents of every tile transparent and at 80 percent size, ready
// for its next opening animation. It does so on a wrapper around each tile, just inside the grid and outside the tile's
// own view controller, so the search starts at the grid. The panel borrows the tiles in that state, so show the contents again. What iOS had
// set is put back when the tiles are returned.

static void findContents(UIView *v, int depth, NSMutableArray *out) {
    if ([NSStringFromClass(v.class) isEqualToString:@"CCUIContentModuleContentContainerView"]) { [out addObject:v]; return; }
    if (depth < 8) for (UIView *s in v.subviews) findContents(s, depth + 1, out);
}
// always: also undo a leftover size. The regular look only cares about tiles that cannot be seen, so that it never
// disturbs one that is being pressed.
- (void)revealTiles:(BOOL)always {
    if (!_owning) return;
    if (!_revealed) _revealed = [NSMapTable weakToStrongObjectsMapTable];
    for (UIViewController *tile in self.modules.childViewControllers) if (GSTBool(tile, @"isExpanded") || GSTBool(tile, @"isTransitioning")) return;
    UIView *grid = self.modules.view; int fixed = 0, stuck = 0;
    for (UIView *tile in grid.subviews) {
        NSMutableArray *contents = [NSMutableArray new];
        findContents(tile, 0, contents);
        for (UIView *content in contents) for (UIView *v = content; v && v != grid; v = v.superview) {
            // An animation that has ended but was never taken away can keep a view hidden, whatever its own value says.
            if (!always && _looks > 3 && v.alpha > 0.5 && v.layer.animationKeys.count && v.layer.presentationLayer.opacity < 0.05) { [v.layer removeAllAnimations]; stuck++; }
            if (always ? v.alpha > 0.99 && CGAffineTransformIsIdentity(v.transform) : v.alpha > 0.5) continue;
            if (![_revealed objectForKey:v]) [_revealed setObject:@[@(v.alpha), [NSValue valueWithCGAffineTransform:v.transform]] forKey:v];
            [UIView performWithoutAnimation:^{ v.alpha = 1; v.transform = CGAffineTransformIdentity; }];
            fixed++;
        }
    }
    if ((fixed || stuck) && _repairs++ < 40) GSTLog(@"panel: made %d hidden tiles visible again, %d stuck animations, look %d", fixed, stuck, _looks);
}
- (void)unrevealTiles {
    for (UIView *v in _revealed.keyEnumerator.allObjects) { NSArray *was = [_revealed objectForKey:v]; v.alpha = [was[0] doubleValue]; v.transform = [was[1] CGAffineTransformValue]; }
    [_revealed removeAllObjects];
}

// Control Center can change or reclaim the tiles later, for example when it finishes closing after the switcher has
// opened. So keep an eye on the panel for as long as it is open. It is a quick look at a few views.
- (void)watchPanel:(BOOL)on {
    [_watch invalidate]; _watch = nil; _looks = 0;
    if (!on || !GSTPanelWanted()) return;
    __weak GSTOverlay *me = self;
    _watch = [NSTimer timerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t) { GSTOverlay *o = me; if (o) [o lookAfterPanel]; else [t invalidate]; }];
    [NSRunLoop.mainRunLoop addTimer:_watch forMode:NSRunLoopCommonModes];
}
- (void)lookAfterPanel {
    if (!_visible || _window.hidden) return;                 // hidden: the real Control Center is open on top
    id cc = GSTGet(NSClassFromString(@"SBControlCenterController"), @"sharedInstance");
    if (GSTBool(cc, @"isPresented")) return;      // open: the tiles are its own
    if (_scroll.isTracking) return;
    _looks++;
    @try {
        UIViewController *m = self.modules;
        SEL count = NSSelectorFromString(@"expandedModuleCount");
        if ([m respondsToSelector:count] && ((NSUInteger (*)(id, SEL))objc_msgSend)(m, count) > 0) return;
        if (_owning && ![m.view isDescendantOfView:_scroll]) {
            if (_repairs++ < 40) GSTLog(@"panel: the tiles went to %@, taking them back, look %d", NSStringFromClass(m.view.superview.class), _looks);
            _owning = NO; [_revealed removeAllObjects];
        }
        if (!_owning) [self takeModules];
        if (!_owning) return;
        if (m.view.hidden || m.view.alpha < 0.99) {
            if (_repairs++ < 40) GSTLog(@"panel: the grid was hidden %d alpha %.2f, look %d", m.view.hidden, m.view.alpha, _looks);
            m.view.hidden = NO; m.view.alpha = 1;
        }
        m.view.userInteractionEnabled = YES;
        [self revealTiles:NO];
        [self tidyTiles];
        if (_slide.state != UIViewAnimatingStateActive && !CGAffineTransformIsIdentity(_host.view.transform)) {
            if (_repairs++ < 40) GSTLog(@"panel: it was still out of place, look %d", _looks);
            _host.view.transform = CGAffineTransformIdentity;
        }
        if (_looks == 5) [self logPanel];
    } @catch (NSException *e) { [self watchPanel:NO]; GSTLog(@"panel: look failed: %@", e); }
}
// One line per opening that says whether the tiles can really be seen.
- (void)logPanel {
    UIView *grid = self.modules.view; int seen = 0, all = 0; NSString *odd = @"";
    for (UIView *tile in grid.subviews) {
        NSMutableArray *contents = [NSMutableArray new];
        findContents(tile, 0, contents);
        if (!contents.count) continue;
        float shown = contents.count ? 1 : 0;
        for (UIView *v = contents.firstObject; v && v != _window; v = v.superview) {
            CALayer *l = v.layer.presentationLayer ?: v.layer;
            if (l.hidden) shown = 0; else shown *= l.opacity;
            if (shown < 0.5 && !odd.length) odd = [NSString stringWithFormat:@", hidden by %@ alpha %.2f on screen %.2f animations %@", NSStringFromClass(v.class), v.alpha, l.opacity, v.layer.animationKeys];
        }
        all++; if (shown > 0.5) seen++;
    }
    GSTLog(@"panel: %d of %d tiles can be seen, grid %@ in %@, scroll %@ at %.0f, panel moved %.0f%@", seen, all, NSStringFromCGRect(grid.frame), NSStringFromClass(grid.superview.class),
        NSStringFromCGRect(_scroll.frame), _scroll.contentOffset.y, ((CALayer *)(_host.view.layer.presentationLayer ?: _host.view.layer)).affineTransform.ty, odd);
}

#pragma mark Small tiles
// Screen Recording, Camera and other menu tiles, also from other tweaks, carry a title and dividers that belong to their
// expanded view only. iOS keeps them transparent in a small tile, but only expects its tiles to live in one window.
// Moving them to the panel and back can leave these parts switched on, squeezed into the tile. So whenever such a tile
// is laid out or changes windows, make sure they match its size.

static UIViewController *tileOf(UIViewController *content) {
    Class c = NSClassFromString(@"CCUIContentModuleContainerViewController");
    for (UIViewController *v = content.parentViewController; v; v = v.parentViewController) if ([v isKindOfClass:c]) return v;
    return nil;
}
static NSArray<UIView *> *expandedParts(UIViewController *menu) {
    NSMutableArray *a = [NSMutableArray new];
    for (NSString *n in @[@"_titleLabel", @"_subtitleLabel", @"_headerSeparatorView", @"_footerSeparatorView"]) {
        UIView *v = GSTIvar(menu, n.UTF8String);
        if ([v isKindOfClass:UIView.class]) [a addObject:v];
    }
    return a;
}
static BOOL anyShown(NSArray<UIView *> *views) { for (UIView *v in views) if (v.alpha > 0.01) return YES; return NO; }
void GSTTidyMenu(UIViewController *menu, const char *when) {
    static BOOL busy; static int logged; static char hiddenByUs;
    UIViewController *tile = tileOf(menu);
    if (busy || !tile || !menu.isViewLoaded || GSTBool(tile, @"isTransitioning")) return;
    busy = YES;
    @try {
        SEL fade = NSSelectorFromString(@"_fadeViewsForExpandedState:");     // iOS's own switch between the two looks
        BOOL can = [menu respondsToSelector:fade], open = GSTBool(tile, @"isExpanded");
        NSArray *parts = expandedParts(menu);
        if (open) {
            // iOS shows them itself. Only what had to be hidden by hand, and is still hidden, is brought back by hand.
            NSMapTable *forced = objc_getAssociatedObject(menu, &hiddenByUs);
            for (UIView *v in forced.keyEnumerator.allObjects) if (v.alpha < 0.01) v.alpha = [[forced objectForKey:v] doubleValue];
            objc_setAssociatedObject(menu, &hiddenByUs, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (anyShown(parts)) {
            NSMutableString *was = [NSMutableString new];
            for (UIView *v in parts) [was appendFormat:@" %.1f", v.alpha];
            if (can) [UIView performWithoutAnimation:^{ ((void (*)(id, SEL, BOOL))objc_msgSend)(menu, fade, NO); }];
            BOOL enough = !anyShown(parts);
            NSMapTable *forced = objc_getAssociatedObject(menu, &hiddenByUs) ?: [NSMapTable weakToStrongObjectsMapTable];
            if (!enough) for (UIView *v in parts) if (v.alpha > 0.01) { [forced setObject:@(v.alpha) forKey:v]; v.alpha = 0; }
            objc_setAssociatedObject(menu, &hiddenByUs, forced, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (logged++ < 30) GSTLog(@"tile %@: expanded parts were shown (%s, in %@, alpha%@), iOS routine %d, enough %d", NSStringFromClass(menu.class), when, NSStringFromClass(menu.view.window.class), was, can, enough);
        }
    } @catch (NSException *e) { if (logged++ < 30) GSTLog(@"tile %@: tidy failed: %@", NSStringFromClass(menu.class), e); }
    busy = NO;
}
- (void)tidyTiles:(const char *)when {
    // There is one shared grid, also before the panel has ever been opened.
    UIViewController *m = self.modules ?: GSTGet(NSClassFromString(@"CCUIModularControlCenterViewController"), @"_sharedCollectionViewController");
    Class menu = NSClassFromString(@"CCUIMenuModuleViewController");
    if (menu && [m isKindOfClass:UIViewController.class]) for (UIViewController *tile in m.childViewControllers) {
        id content = GSTGet(tile, @"contentViewController");
        if ([content isKindOfClass:menu]) GSTTidyMenu(content, when);
    }
}
- (void)tidyTiles { [self tidyTiles:"panel"]; }

#pragma mark Layout

- (void)readTileSize {
    id o = GSTGet(self.modules, @"_currentLayoutOptions");
    SEL e = @selector(itemEdgeSize), s = @selector(itemSpacing);
    CGFloat w = _window.bounds.size.width;
    _edge = (w - 2 * kSideMargin - 3 * kSpacing) / 4; _spacing = kSpacing;
    if ([o respondsToSelector:e] && [o respondsToSelector:s]) {
        double a = ((double (*)(id, SEL))objc_msgSend)(o, e), b = ((double (*)(id, SEL))objc_msgSend)(o, s);
        if (a > 20 && a < w / 3 && b >= 0 && b < 40) { _edge = a; _spacing = b; GSTSetTileSize(a, b); }
    }
}
- (void)layoutPanel {
    GSTPrefs *p = GSTPrefs.shared;
    [self readTileSize];
    GSTMetrics m = GSTCurrentMetrics();
    CGFloat w = _window.bounds.size.width, h = GSTPanelHeight(w), y = GSTPanelTop(m), slack = _spacing / 2;
    // A few points of slack so tile corners and press animations are not cut off.
    _scroll.frame = CGRectMake(0, y - slack, w, h + 2 * slack);
    _scroll.contentInset = UIEdgeInsetsMake(slack, 0, slack, 0);

    UIView *grid = self.modules.view;
    if (grid && _owning) {
        // Lay the grid out at its own size, then measure where the tiles really are.
        CGSize fit = [grid sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
        if (!(fit.width > 1 && fit.width <= w * 1.5)) fit.width = w;
        if (!(fit.height > 1 && fit.height < 20000)) fit.height = MAX(self.modules.preferredContentSize.height, h);
        grid.transform = CGAffineTransformIdentity;
        grid.frame = CGRectMake(0, 0, fit.width, fit.height);
        [grid setNeedsLayout]; [grid layoutIfNeeded];
        CGRect box = CGRectNull;
        for (int pass = 0; pass < 2; pass++) {
            box = CGRectNull;
            for (UIView *t in grid.subviews) if (!t.hidden && t.bounds.size.width > 20 && t.bounds.size.height > 20) box = CGRectUnion(box, t.frame);
            if (CGRectIsNull(box)) { box = grid.bounds; break; }
            // Touches only reach tiles inside the grid's own bounds, so make sure it is as large as what it shows.
            CGSize need = CGSizeMake(MAX(fit.width, CGRectGetMaxX(box)), MAX(fit.height, CGRectGetMaxY(box)));
            if (CGSizeEqualToSize(need, fit)) break;
            GSTLog(@"panel: grid grows from %@ to %@", NSStringFromCGSize(fit), NSStringFromCGSize(need));
            fit = need;
            grid.frame = CGRectMake(0, 0, fit.width, fit.height);
            [grid setNeedsLayout]; [grid layoutIfNeeded];
        }
        grid.frame = CGRectMake((w - box.size.width) / 2 - box.origin.x, -box.origin.y, fit.width, fit.height);
        double tops[64], bottoms[64]; int n = 0;
        for (UIView *t in grid.subviews) if (n < 64 && !t.hidden && t.bounds.size.width > 20 && t.bounds.size.height > 20) {
            tops[n] = CGRectGetMinY(t.frame) - box.origin.y; bottoms[n++] = CGRectGetMaxY(t.frame) - box.origin.y;
        }
        CGFloat page = p.rows * (_edge + _spacing);
        _stopCount = GSTPageStops(tops, bottoms, n, page, _stops, 32);
        CGFloat full = p.paging && _stopCount > 1 ? _stops[_stopCount - 1] + h : 0;
        _scroll.contentSize = CGSizeMake(w, MAX(box.size.height, full));
    }
    CGFloat pad = p.edgeToEdge ? 0 : 6;
    CGRect tiles = CGRectMake(0, y, w, h);
    if (p.edgeToEdge) _background.frame = p.panelOnTop ? CGRectMake(0, 0, w, CGRectGetMaxY(tiles) + kSpacing) : CGRectMake(0, y - kSpacing, w, _window.bounds.size.height - y + kSpacing);
    else _background.frame = CGRectInset(tiles, pad, -pad + 0.5);
    _background.layer.cornerRadius = p.edgeToEdge ? 0 : 24;
    BOOL light = [p.background isEqualToString:@"light"], dark = [p.background isEqualToString:@"dark"];
    _background.effect = light ? [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialLight] : dark ? [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark] : nil;
}

// Key-value observing works the same on every iOS version, whatever the private scroll callback is called.
- (void)watchCards:(BOOL)on {
    [_cards removeObserver:self forKeyPath:@"contentOffset"];
    [_cards.panGestureRecognizer removeTarget:self action:@selector(cardsPanned:)];
    _touching = NO;
    id v = on ? GSTIvar(gSwitcher, "_scrollView") : nil;
    _cards = [v isKindOfClass:UIScrollView.class] ? v : nil;
    [_cards addObserver:self forKeyPath:@"contentOffset" options:0 context:NULL];
    [_cards.panGestureRecognizer addTarget:self action:@selector(cardsPanned:)];
}
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    if (o == _cards) [self switcherDidScroll:_cards.contentOffset.x];
}
- (void)logTilesUnder:(UITouch *)t { GSTLog(@"    %@", [_scroll describe:[t locationInView:_scroll]]); }
- (void)cardsChanged { if (_visible) [self switcherDidScroll:_cards ? _cards.contentOffset.x : 0]; }

- (UIView *)nameViewFor:(NSString *)bundle width:(CGFloat)width {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 30)];
    v.userInteractionEnabled = NO;
    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(14, 0.5, 29, 29)];
    SEL s = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:s])
        icon.image = ((UIImage *(*)(id, SEL, id, int, double))objc_msgSend)(UIImage.class, s, bundle, 2, UIScreen.mainScreen.scale);
    [v addSubview:icon];
    id apps = GSTGet(NSClassFromString(@"SBApplicationController"), @"sharedInstance"), app = nil;
    SEL find = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    if ([apps respondsToSelector:find]) app = ((id (*)(id, SEL, id))objc_msgSend)(apps, find, bundle);
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(51, 0, MAX(width - 59, 20), 30)];
    l.text = GSTGet(app, @"displayName");
    l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    l.textColor = UIColor.whiteColor;
    l.layer.shadowColor = UIColor.blackColor.CGColor; l.layer.shadowOpacity = 0.45; l.layer.shadowRadius = 3; l.layer.shadowOffset = CGSizeMake(0, 1);
    [v addSubview:l];
    return v;
}
- (void)layoutNames:(GSTMetrics)m offset:(CGFloat)offset {
    if (!_names) _names = [NSMutableDictionary new];
    NSMutableSet *used = [NSMutableSet new];
    NSArray *cards = GSTPrefs.shared.linear ? GSTCards() : @[];
    CGFloat w = GSTCardWidth(m), y = m.headersBelow ? GSTCardTop(m) + GSTCardHeight(m) + 25.5 : GSTCardTop(m) - 24;
    for (long i = 0; i < (long)cards.count; i++) {
        if (!GSTIsVisible(m, i, offset, 20)) continue;
        NSString *b = GSTBundleIDForLayout(cards[i]);
        if (!b || [used containsObject:b]) continue;
        [used addObject:b];
        UIView *v = _names[b];
        if (!v || fabs(v.bounds.size.width - w) > 1) {
            [v removeFromSuperview];
            _names[b] = v = [self nameViewFor:b width:w];
            [_labels addSubview:v];
        }
        v.hidden = NO;
        v.center = CGPointMake(GSTCardCenterX(m, i, offset), y);
    }
    for (NSString *b in _names) if (![used containsObject:b]) _names[b].hidden = YES;
    // The Home Screen card has a house and no words.
    if (!_house) {
        UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
        _house = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"house" withConfiguration:c]];
        _house.tintColor = UIColor.whiteColor;
        _house.layer.shadowColor = UIColor.blackColor.CGColor; _house.layer.shadowOpacity = 0.45; _house.layer.shadowRadius = 3; _house.layer.shadowOffset = CGSizeMake(0, 1);
        [_labels addSubview:_house];
    }
    _house.hidden = !GSTHomeCard.shared.shown;
    _house.center = CGPointMake(GSTHomeCenterX(m, offset), y);
}
- (void)switcherDidScroll:(CGFloat)offset {
    if (!_visible) return;
    GSTMetrics m = GSTCurrentMetrics();
    [self layoutNames:m offset:offset];
    [GSTHomeCard.shared placeWithMetrics:m offset:offset];
    BOOL on = m.tail > 0 && m.count > 0 && GSTPrefs.shared.linear;
    [_actions updateWithMetrics:m pull:on ? GSTPull(m, offset) : 0 finger:_fingerY touching:_touching];
}
// The same drag that pulls the card also chooses the action.
- (void)cardsPanned:(UIPanGestureRecognizer *)g {
    _fingerY = [g locationInView:_window].y;
    _touching = g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged;
    if (g.state == UIGestureRecognizerStateEnded) [_actions fingerLifted];
    [self cardsChanged];
}

#pragma mark Showing and hiding

// How far the panel is from its place while it is out of sight.
- (CGAffineTransform)away {
    GSTMetrics m = GSTCurrentMetrics();
    CGFloat h = _window.bounds.size.height, top = GSTPanelTop(m);
    return CGAffineTransformMakeTranslation(0, GSTPrefs.shared.panelOnTop ? -(top + m.panelHeight + 24) : h - top + 24);
}
- (void)slide:(BOOL)animated to:(void (^)(void))go then:(void (^)(void))end {
    if (_slide.state == UIViewAnimatingStateActive) [_slide stopAnimation:YES];        // turn around from wherever it is
    _slide = nil;
    if (!animated) { go(); if (end) end(); return; }
    _slide = [[UIViewPropertyAnimator alloc] initWithDuration:0 timingParameters:GSTSpring(GST_SPRING, 0)];
    [_slide addAnimations:go];
    if (end) [_slide addCompletion:^(UIViewAnimatingPosition p) { end(); }];
    [_slide startAnimation];
}
- (void)showAnimated:(BOOL)animated {
    if (_visible || !GSTPrefs.shared.enabled) return;
    UIWindow *w = self.switcherWindow;
    BOOL portrait = !w || w.bounds.size.height >= w.bounds.size.width;
    if (!portrait || ![self build]) return;
    CFTimeInterval began = CACurrentMediaTime();
    BOOL returning = !_window.hidden && _owning;       // the panel was still on its way out
    _visible = YES; _generation++;
    _window.hidden = NO; _window.userInteractionEnabled = YES;
    [_actions reload];
    BOOL panel = GSTPanelWanted();
    _scroll.hidden = _background.hidden = !panel;
    if (panel) {
        [self takeModules];
        if (GSTPrefs.shared.resetScroll) [self scrollToTop];
    }
    [self watchCards:YES];
    [GSTHomeCard.shared show];
    [self switcherDidScroll:_cards ? _cards.contentOffset.x : 0];
    [self placeCatcher];
    if (!returning) { _host.view.transform = self.away; _labels.alpha = 0; }
    GSTLog(@"overlay: shown, panel wanted %d, modules here %d, took %.0f ms", panel, _owning, (CACurrentMediaTime() - began) * 1000);
    [self slide:animated to:^{ self->_host.view.transform = CGAffineTransformIdentity; self->_labels.alpha = 1; } then:nil];
    [self watchPanel:YES];
}
- (void)hideAnimated:(BOOL)animated {
    if (!_visible) return;
    _visible = NO;
    NSUInteger g = ++_generation;
    [self watchCards:NO];
    [self watchPanel:NO];
    [self stopSettling];
    _catcher.hidden = YES;
    _window.userInteractionEnabled = NO;
    [GSTHomeCard.shared leaveOnStage:_window.rootViewController.view animated:animated];
    [_actions updateWithMetrics:GSTCurrentMetrics() pull:0 finger:0 touching:NO];
    // The tiles leave with the panel. Control Center gets them back once they are out of sight.
    [self slide:animated to:^{ self->_host.view.transform = self.away; self->_labels.alpha = 0; } then:^{
        if (g != self->_generation) return;
        [self giveBackModules];
        if (!animated) { self->_window.hidden = YES; return; }
        // The Home Screen card may still be handing over to the real Home Screen in this window.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (g == self->_generation) self->_window.hidden = YES; });
    }];
}
- (void)scrollToTop { _scroll.contentOffset = CGPointMake(0, -_scroll.contentInset.top); }

- (void)setModuleExpanded:(BOOL)expanded {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_dim.effect = expanded ? [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark] : nil;
    } completion:nil];
}

// The full Control Center can open on top of the switcher. It needs the grid, so step aside and come back after.
- (void)controlCenterWillPresent { GSTLog(@"control center: opens, panel visible %d, owns tiles %d", _visible, _owning); if (_visible || _owning) { [self giveBackModules]; _window.hidden = YES; } }
// iOS moves the grid by itself when Control Center opens. Check that it did, so Control Center can never be empty.
- (void)makeSureControlCenterHasModules:(id)cc {
    for (NSNumber *t in @[@0, @0.1, @0.4, @1]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self tidyTiles:"control center"]; });
    if (!_host) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_owning || ![self.modules.view isDescendantOfView:self->_scroll]) return;
        UIViewController *owner = GSTGet(cc, @"viewController") ?: GSTIvar(cc, "_viewController");
        SEL take = NSSelectorFromString(@"_reparentAndBecomeActive");
        GSTLog(@"panel: returning the modules to Control Center by hand");
        @try {
            if ([owner respondsToSelector:take]) ((void (*)(id, SEL))objc_msgSend)(owner, take);
            [owner.view setNeedsLayout];
        } @catch (NSException *e) { GSTLog(@"panel: return failed: %@", e); }
    });
}
- (void)controlCenterDidDismiss {
    GSTLog(@"control center: closed");
    if (!_visible) return;
    _window.hidden = NO;
    if (GSTPanelWanted()) [self takeModules];
}
- (void)prefsChanged {
    [_names.allValues makeObjectsPerformSelector:@selector(removeFromSuperview)]; [_names removeAllObjects];
    _failed = NO;
    if (_visible) [self hideAnimated:NO];
}

#pragma mark Vertical paging

- (void)scrollViewWillBeginDragging:(UIScrollView *)s { [self stopSettling]; _dragStart = s.contentOffset.y + s.contentInset.top; }
- (void)scrollViewWillEndDragging:(UIScrollView *)s withVelocity:(CGPoint)v targetContentOffset:(inout CGPoint *)target {
    if (!GSTPrefs.shared.paging) return;
    CGFloat inset = s.contentInset.top, y = GSTPanelRest(_stops, _stopCount, _dragStart, target->y + inset, v.y) - inset;
    // Stop UIKit where the finger left, and let the spring carry the page from there.
    *target = s.contentOffset;
    NSUInteger g = _generation;
    dispatch_async(dispatch_get_main_queue(), ^{ if (g == self->_generation && !s.isTracking) [self settleAt:y velocity:v.y * 1000]; });
}
@end
