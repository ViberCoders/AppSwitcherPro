// Tweak.m - AppSwitcherPro: linear app switcher with Control Center underneath, for iOS 15 rootless
// An independent, open source rebuild of the idea behind Gesto by Gabriele Filipponi (development)
// and Alessandro Chiarlitti (design). No code or artwork from the original is used.
//
// How the linear switcher works: iOS already has a grid switcher (the iPad one). AppSwitcherPro asks for that
// style and answers its layout questions with a single row. Opening, closing and snapshots stay Apple's.
#import "GST.h"
#import <dlfcn.h>

__weak UIViewController *gSwitcher;
static GSTPrefs *P;                 // shared settings

#define LINEAR (P.enabled && P.linear)
#define ORIG_GUARD if (!LINEAR || sPass)

#pragma mark - Shared helpers

BOOL GSTPanelWanted(void) {
    if (!P.enabled || !P.multiSide) return NO;
    CGSize s = UIScreen.mainScreen.bounds.size;
    return s.height > s.width;
}
static double sTile, sGap;
void GSTSetTileSize(double edge, double gap) { sTile = edge; sGap = gap; }
double GSTPanelHeight(double w) {
    double edge = sTile > 0 ? sTile : (w <= 320 ? 66 : 69), gap = sTile > 0 ? sGap : (w <= 320 ? 8 : 15);
    return P.rows * edge + (P.rows - 1) * gap;
}
static GSTMetrics metricsFor(CGSize size, long count) {
    GSTMetrics m = {0};
    m.width = size.width; m.height = size.height; m.count = count;
    BOOL notch = MAX(size.width, size.height) > 2 * MIN(size.width, size.height);     // phones without a Home button
    BOOL panel = GSTPanelWanted() && size.height > size.width;
    m.topInset = notch ? 47 : 12.5;
    m.bottomInset = notch ? 34 : 8.5;
    m.panelHeight = panel ? GSTPanelHeight(size.width) : 0;
    m.panelOnTop = P.panelOnTop;
    m.headersBelow = P.headers && P.linear;
    m.home = P.homeCard && LINEAR && size.height > size.width;
    m.tail = P.quickActions && P.qaEnabled.count && size.height > size.width ? GST_QA_ROOM : 0;
    return m;
}
GSTMetrics GSTCurrentMetrics(void) {
    CGSize s = gSwitcher.isViewLoaded ? gSwitcher.view.bounds.size : CGSizeZero;
    return metricsFor(s.width > 0 ? s : UIScreen.mainScreen.bounds.size, (long)GSTCards().count);
}
NSArray *GSTCards(void) {
    id a = GSTGet(gSwitcher, @"appLayouts");
    return [a isKindOfClass:NSArray.class] ? a : @[];
}
NSString *GSTBundleIDForLayout(id layout) {
    id items = GSTGet(layout, @"allItems");
    return [items isKindOfClass:NSArray.class] ? GSTGet([items firstObject], @"bundleIdentifier") : nil;
}

#pragma mark - Linear switcher: SBGridLayoutSwitcherModifier

static BOOL sPass;                  // lets a hook reach Apple's own answer while measuring
// Measured on iOS 15.1: frameForIndex: is in screen space, so it moves against the scroll offset (-1).
// The private variant that does not ignore the offset is in content space (0).
// If a version ever does it differently, checkCards() below sees it on screen and changes the first factor.
static double sFrameShift = -1;
static double sRawShift = 0;
static BOOL sMeasured;

typedef CGPoint (*PointFn)(id, SEL); typedef CGRect (*RectFn)(id, SEL);
// Modifiers answer some questions by forwarding them up a chain, so respondsToSelector: alone is not enough.
static BOOL answers(id m, SEL s) { return [m respondsToSelector:s] || [m methodSignatureForSelector:s] != nil; }

static CGPoint offsetOf(id m) {
    SEL s = NSSelectorFromString(@"scrollViewContentOffset");
    @try { if (answers(m, s)) return ((PointFn)objc_msgSend)(m, s); } @catch (NSException *e) {}
    UIScrollView *v = GSTIvar(gSwitcher, "_scrollView");
    return v ? v.contentOffset : CGPointZero;
}
static NSArray *layoutsOf(id m) {
    SEL s = NSSelectorFromString(@"appLayouts");
    @try { if (answers(m, s)) { id a = ((id (*)(id, SEL))objc_msgSend)(m, s); if ([a isKindOfClass:NSArray.class]) return a; } } @catch (NSException *e) {}
    return GSTCards();
}
static GSTMetrics metricsOf(id m) {
    CGSize size = CGSizeZero;
    SEL s = NSSelectorFromString(@"containerViewBounds");
    @try { if (answers(m, s)) size = ((RectFn)objc_msgSend)(m, s).size; } @catch (NSException *e) {}
    // The panel is laid out from the switcher's own view. Use the same size, only follow a rotation.
    CGSize real = gSwitcher.isViewLoaded ? gSwitcher.view.bounds.size : UIScreen.mainScreen.bounds.size;
    BOOL turned = fabs(size.width - real.height) < 1 && fabs(size.height - real.width) < 1;
    return metricsFor(turned ? size : real, (long)layoutsOf(m).count);
}

static CGRect (*o_frame)(id, SEL, NSUInteger);
static CGRect (*o_frameRaw)(id, SEL, NSUInteger, BOOL);
static double (*o_scale)(id, SEL, NSUInteger);
static CGPoint (*o_restCentered)(id, SEL, NSUInteger, BOOL);
static CGPoint (*o_restAligned)(id, SEL, NSUInteger, long long);
static CGPoint (*o_resting)(id, SEL, CGPoint, CGPoint);
static CGPoint (*o_adjusted)(id, SEL, CGPoint, CGPoint, CGPoint, CGPoint, double *, double *);
static id (*o_attributes)(id, SEL);
static id (*o_visible)(id, SEL);
static BOOL (*o_isVisible)(id, SEL, NSUInteger);
static NSRange (*o_range)(id, SEL, CGPoint);
static CGSize (*o_contentSize)(id, SEL);
static CGSize (*o_fitted)(id, SEL);
static CGSize (*o_cardSize)(id, SEL);
static void (*o_attach)(id, SEL, id);

static BOOL sStartHome, sAiming;     // opened from the Home Screen, so its card comes first
static CGPoint restOf(id self, NSUInteger i) {
    GSTMetrics g = metricsOf(self);
    return CGPointMake(sAiming && sStartHome && g.home && i == 0 ? GSTHomeOffset(g) : GSTOffsetForIndex(g, (long)i), 0);
}
static void measure(id m, NSUInteger i, CGPoint offset) {
    if (sMeasured || !o_frameRaw || !o_frame || fabs(offset.x) < 20) return;
    sMeasured = YES; sPass = YES;
    @try {
        SEL raw = NSSelectorFromString(@"_frameForIndex:ignoringScrollOffset:");
        CGRect f = o_frame(m, NSSelectorFromString(@"frameForIndex:"), i), yes = o_frameRaw(m, raw, i, YES), no = o_frameRaw(m, raw, i, NO);
        double k = round((no.origin.x - yes.origin.x) / offset.x);
        if (fabs(sFrameShift + k) <= 1) sRawShift = sFrameShift + k;
        GSTLog(@"measured: card %lu offset %.1f frame %@ ignoring %@ using %@ shift %.0f", (unsigned long)i, offset.x, NSStringFromCGRect(f), NSStringFromCGRect(yes), NSStringFromCGRect(no), k);
    } @catch (NSException *e) { GSTLog(@"measure failed: %@", e); }
    sPass = NO;
}
static CGRect linearFrame(id m, NSUInteger i, double shift) {
    GSTMetrics g = metricsOf(m);
    CGPoint off = offsetOf(m);
    measure(m, i, off);
    // Full size frame around the card's centre. scaleForIndex: shrinks it about that centre.
    double cx = GSTCardCenterX(g, (long)i, 0) + shift * off.x;
    return CGRectMake(cx - g.width / 2, GSTCardCenterY(g) - g.height / 2, g.width, g.height);
}
static CGRect h_frame(id self, SEL c, NSUInteger i)                 { ORIG_GUARD return o_frame(self, c, i); return linearFrame(self, i, sFrameShift); }
static CGRect h_frameRaw(id self, SEL c, NSUInteger i, BOOL ignore) { ORIG_GUARD return o_frameRaw(self, c, i, ignore); return linearFrame(self, i, ignore ? sFrameShift : sRawShift); }
static double h_scale(id self, SEL c, NSUInteger i)                 { ORIG_GUARD return o_scale(self, c, i); return GSTScale(metricsOf(self)); }
static CGSize h_cardSize(id self, SEL c) { ORIG_GUARD return o_cardSize(self, c); GSTMetrics g = metricsOf(self); return CGSizeMake(GSTCardWidth(g), GSTCardHeight(g)); }
static CGPoint h_restCentered(id self, SEL c, NSUInteger i, BOOL ctr)    { ORIG_GUARD return o_restCentered(self, c, i, ctr); return restOf(self, i); }
static CGPoint h_restAligned(id self, SEL c, NSUInteger i, long long al) { ORIG_GUARD return o_restAligned(self, c, i, al);   return restOf(self, i); }
static CGPoint h_resting(id self, SEL c, CGPoint target, CGPoint velocity) {
    ORIG_GUARD return o_resting(self, c, target, velocity);
    return CGPointMake(GSTRestingOffset(metricsOf(self), offsetOf(self).x, target.x, velocity.x), 0);
}
static CGPoint h_adjusted(id self, SEL c, CGPoint o, CGPoint t, CGPoint s, CGPoint l, double *hv, double *vv) {
    ORIG_GUARD return o_adjusted(self, c, o, t, s, l, hv, vv);
    return o;
}
static CGSize contentSizeOf(id self) { GSTMetrics g = metricsOf(self); return CGSizeMake(GSTContentWidth(g), g.height); }
static CGSize h_contentSize(id self, SEL c) { ORIG_GUARD return o_contentSize(self, c); return contentSizeOf(self); }
static CGSize h_fitted(id self, SEL c)      { ORIG_GUARD return o_fitted(self, c);      return contentSizeOf(self); }
static id h_attributes(id self, SEL c) {
    id a = o_attributes(self, c);
    ORIG_GUARD return a;
    SEL s = @selector(setContentSize:), page = NSSelectorFromString(@"setScrollViewPagingEnabled:");
    id b = [a respondsToSelector:s] ? a : [a mutableCopy];
    if ([b respondsToSelector:s]) ((void (*)(id, SEL, CGSize))objc_msgSend)(b, s, contentSizeOf(self));
    if ([b respondsToSelector:page]) ((void (*)(id, SEL, BOOL))objc_msgSend)(b, page, NO);
    return b;
}
static id h_visible(id self, SEL c) {
    id apple = o_visible(self, c);
    ORIG_GUARD return apple;
    GSTMetrics g = metricsOf(self); double x = offsetOf(self).x;
    NSArray *all = layoutsOf(self); NSMutableArray *see = [NSMutableArray new];
    for (NSUInteger i = 0; i < all.count; i++) if (GSTIsVisible(g, (long)i, x, 40)) [see addObject:all[i]];
    if ([apple isKindOfClass:NSOrderedSet.class]) return [NSOrderedSet orderedSetWithArray:see];
    if ([apple isKindOfClass:NSArray.class]) return see;
    return [NSSet setWithArray:see];
}
static BOOL h_isVisible(id self, SEL c, NSUInteger i) { ORIG_GUARD return o_isVisible(self, c, i); return GSTIsVisible(metricsOf(self), (long)i, offsetOf(self).x, 40); }
static NSRange h_range(id self, SEL c, CGPoint o) {
    ORIG_GUARD return o_range(self, c, o);
    GSTMetrics g = metricsOf(self); NSUInteger first = NSNotFound, n = 0;
    for (long i = 0; i < g.count; i++) if (GSTIsVisible(g, i, o.x, 40)) { if (first == NSNotFound) first = (NSUInteger)i; n++; }
    return first == NSNotFound ? NSMakeRange(0, 0) : NSMakeRange(first, n);
}
static void setNumber(id o, const char *ivar, double value) {
    Ivar v = class_getInstanceVariable(object_getClass(o), ivar);
    const char *t = v ? ivar_getTypeEncoding(v) : NULL;
    if (!t) return;
    char *at = (char *)(__bridge void *)o + ivar_getOffset(v);
    if (*t == 'd') *(double *)at = value;
    else if (*t == 'Q' || *t == 'q') *(long long *)at = (long long)value;
}
static void h_attach(id self, SEL c, id parent) {
    if (LINEAR) setNumber(self, "_fixedGroupingSize", 1);       // one row
    o_attach(self, c, parent);
}

#pragma mark - Which switcher style iOS builds

static long long (*o_style)(id, SEL), (*o_style2)(id, SEL);
static long long h_style(id self, SEL c)  { return LINEAR ? 2 : o_style(self, c); }     // 0 automatic, 1 deck, 2 grid
static long long h_style2(id self, SEL c) { return LINEAR ? 2 : o_style2(self, c); }
static Class (*o_class)(id, SEL);
static Class styleClass(Class c) {
    static BOOL once; if (!once) { once = YES; GSTLog(@"switcher class from iOS: %@", NSStringFromClass(c)); }
    Class grid = NSClassFromString(@"SBGridSwitcherModifier"), deck = NSClassFromString(@"SBDeckSwitcherModifier");
    return LINEAR && grid && c == deck ? grid : c;
}
static Class h_class(id self, SEL c)  { return styleClass(o_class(self, c)); }

#pragma mark - Card stack (Linear Switcher off): only make room for the panel

static double (*o_deckScale)(id, SEL);
static double h_deckScale(id self, SEL c) { return P.enabled && !P.linear && GSTPanelWanted() ? GSTScale(GSTCurrentMetrics()) : o_deckScale(self, c); }
static CGRect (*o_deckFrame)(id, SEL, NSUInteger);
static CGRect h_deckFrame(id self, SEL c, NSUInteger i) {
    CGRect f = o_deckFrame(self, c, i);
    if (P.enabled && !P.linear && GSTPanelWanted()) f.origin.y = GSTCardCenterY(GSTCurrentMetrics()) - f.size.height / 2;
    return f;
}

#pragma mark - Icon and name
// Apple's label is made for the card stack and grows with the linear layout, so it is hidden
// and GSTOverlay draws the icon and name at normal size instead.

static double (*o_titleIcon)(id, SEL, NSUInteger), (*o_title)(id, SEL, NSUInteger);
static double h_titleIcon(id self, SEL c, NSUInteger i) { return LINEAR ? 0 : o_titleIcon(self, c, i); }
static double h_title(id self, SEL c, NSUInteger i)     { return LINEAR ? 0 : o_title(self, c, i); }
static void hideHeader(UIView *space) {
    UIView *header = GSTIvar(space, "_headerView");
    if ([header isKindOfClass:UIView.class]) header.hidden = LINEAR;
}
static void (*o_spaceLayout)(UIView *, SEL); static void (*o_spaceHeader)(UIView *, SEL, BOOL);
static void h_spaceLayout(UIView *self, SEL c)               { o_spaceLayout(self, c); hideHeader(self); }
static void h_spaceHeader(UIView *self, SEL c, BOOL animated) { o_spaceHeader(self, c, animated); hideHeader(self); }

#pragma mark - App Lock

@interface GSTLockGestures : NSObject <UIGestureRecognizerDelegate> @end
@implementation GSTLockGestures
+ (instancetype)shared { static id s; static dispatch_once_t t; dispatch_once(&t, ^{ s = [self new]; }); return s; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { return YES; }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g { return P.enabled && P.lock && GSTOverlay.shared.visible; }
- (void)down:(UISwipeGestureRecognizer *)g {
    NSString *b = GSTBundleIDForLayout(GSTGet(g.view, @"appLayout"));
    if (!b) return;
    BOOL locked = [P toggleLock:b];
    GSTLog(@"%@ %@", locked ? @"lock" : @"unlock", b);
    if (P.lockHaptic) [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:locked ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeWarning];
    GSTRefreshLocks();
}
@end

static const NSInteger kBadge = 0x4C4F43;
static void (*o_setKillable)(UIView *, SEL, BOOL);
static char kWanted;                        // what iOS last asked for, so unlocking restores it

static BOOL mayKill(UIView *card) {
    // "Close Apps Individually" on: a lock only protects from Close All.
    return P.lockIndividually || ![P isLocked:GSTBundleIDForLayout(GSTGet(card, @"appLayout"))];
}
static void refreshCard(UIView *card);
static void h_setKillable(UIView *self, SEL c, BOOL killable) {
    objc_setAssociatedObject(self, &kWanted, @(killable), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    o_setKillable(self, c, killable && mayKill(self));
    if (P.enabled && P.lock) refreshCard(self);
}
static void refreshCard(UIView *card) {
    static char key;
    if (P.lock && !objc_getAssociatedObject(card, &key)) {
        UISwipeGestureRecognizer *s = [[UISwipeGestureRecognizer alloc] initWithTarget:GSTLockGestures.shared action:@selector(down:)];
        s.direction = UISwipeGestureRecognizerDirectionDown; s.delegate = GSTLockGestures.shared;
        [card addGestureRecognizer:s];
        objc_setAssociatedObject(card, &key, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL locked = [P isLocked:GSTBundleIDForLayout(GSTGet(card, @"appLayout"))];
    UIView *badge = [card viewWithTag:kBadge];
    if (locked && !badge) {
        badge = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 60, 60)];
        badge.tag = kBadge; badge.userInteractionEnabled = NO;
        badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6]; badge.layer.cornerRadius = 30; badge.layer.zPosition = 1000;
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26]]];
        icon.tintColor = UIColor.whiteColor; icon.center = CGPointMake(30, 30);
        [badge addSubview:icon]; [card addSubview:badge];
    }
    badge.hidden = !locked;
    badge.center = CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMaxY(card.bounds) - 54);
    NSNumber *wanted = objc_getAssociatedObject(card, &kWanted);
    if (o_setKillable && wanted) o_setKillable(card, NSSelectorFromString(@"setKillable:"), wanted.boolValue && mayKill(card));
}
static NSArray *visibleCards(void) {
    id cards = GSTGet(gSwitcher, @"visibleItemContainers");
    if ([cards isKindOfClass:NSDictionary.class]) cards = [cards allValues];
    else if ([cards isKindOfClass:NSMapTable.class]) cards = [[cards objectEnumerator] allObjects];
    else if ([cards isKindOfClass:NSSet.class]) cards = [cards allObjects];
    if (![cards isKindOfClass:NSArray.class]) return @[];
    return [cards filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id v, id b) { return [v isKindOfClass:UIView.class]; }]];
}
void GSTRefreshLocks(void) { for (UIView *card in visibleCards()) refreshCard(card); }
static void (*o_setLayout)(UIView *, SEL, id);
static void h_setLayout(UIView *self, SEL c, id layout) {
    o_setLayout(self, c, layout);
    if (P.enabled && P.lock) refreshCard(self);
}

void GSTCloseAll(void) {
    Class c = NSClassFromString(@"SBMainSwitcherViewController");
    id main = GSTGet(c, @"sharedInstanceIfExists") ?: GSTGet(c, @"sharedInstance");
    SEL del = NSSelectorFromString(@"_deleteAppLayoutsMatchingBundleIdentifier:");
    NSArray *all = GSTGet(main, @"recentAppLayouts");
    if (![main respondsToSelector:del] || ![all isKindOfClass:NSArray.class]) { GSTLog(@"close all: not available"); return; }
    NSUInteger kept = 0;
    for (id layout in [all copy]) {
        NSString *b = GSTBundleIDForLayout(layout);
        if (!b || [P isLocked:b]) { kept++; continue; }
        ((void (*)(id, SEL, id))objc_msgSend)(main, del, b);
    }
    SEL leave = NSSelectorFromString(@"dismissMainSwitcherNoninteractivelyAnimated:");
    if (!kept && [main respondsToSelector:leave]) ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(main, leave, YES);
}

void GSTGoHome(void) {
    Class c = NSClassFromString(@"SBMainSwitcherViewController");
    id main = GSTGet(c, @"sharedInstanceIfExists") ?: GSTGet(c, @"sharedInstance"), home = GSTGet(NSClassFromString(@"SBAppLayout"), @"homeScreenAppLayout");
    SEL to = NSSelectorFromString(@"_dismissSwitcherNoninteractivelyToAppLayout:dismissFloatingSwitcher:animated:"), press = NSSelectorFromString(@"handleHomeButtonSinglePressUp");
    BOOL done = NO;
    @try {
        if (home && [main respondsToSelector:to]) done = ((BOOL (*)(id, SEL, id, BOOL, BOOL))objc_msgSend)(main, to, home, YES, YES);
        GSTLog(@"home card: tapped, layout %d, accepted %d", home != nil, done);
        if (!done && [main respondsToSelector:press]) ((BOOL (*)(id, SEL))objc_msgSend)(main, press);
    } @catch (NSException *e) { GSTLog(@"home card: go home failed: %@", e); }
}

#pragma mark - Only the wallpaper behind the switcher
// iOS tells SBMainSwitcherViewController how visible, blurred and dimmed the Home Screen should be. While the
// switcher is open those three are answered with 0. What iOS asked for is remembered and put back on the way
// out, so the Home Screen can never stay hidden.

typedef void (*FadeFn)(id, SEL, id, double, long long, id);
typedef struct { FadeFn orig; const char *sel; double wanted; long long mode; BOOL seen; } Fade;
static Fade sFade[3] = {
    { NULL, "switcherContentController:setHomeScreenAlpha:withAnimationMode:completion:" },
    { NULL, "switcherContentController:setHomeScreenBackdropBlurProgress:withAnimationMode:completion:" },
    { NULL, "switcherContentController:setHomeScreenDimmingAlpha:withAnimationMode:completion:" },
};
static BOOL sBare;
static __weak id sFadeOwner, sFadeSender;

static void fade(int i, id self, SEL c, id sender, double v, long long mode, id done) {
    sFade[i].wanted = v; sFade[i].mode = mode; sFade[i].seen = YES;
    sFadeOwner = self; sFadeSender = sender;
    sFade[i].orig(self, c, sender, sBare ? 0 : v, mode, done);
}
static void h_fade0(id s, SEL c, id a, double v, long long m, id b) { fade(0, s, c, a, v, m, b); }
static void h_fade1(id s, SEL c, id a, double v, long long m, id b) { fade(1, s, c, a, v, m, b); }
static void h_fade2(id s, SEL c, id a, double v, long long m, id b) { fade(2, s, c, a, v, m, b); }

static void (*o_wallStyle)(id, SEL, id, long long);
static long long sWallWanted; static BOOL sWallSeen;
static long long clearStyle(long long fallback) {
    static long long found = -1; static dispatch_once_t t;
    dispatch_once(&t, ^{
        NSString *(*name)(long long) = (NSString *(*)(long long))dlsym(RTLD_DEFAULT, "SBStringForSwitcherWallpaperStyle");
        for (long long i = 0; name && i < 6; i++) {
            NSString *n = name(i).lowercaseString;
            GSTLog(@"wallpaper style %lld = %@", i, n);
            if (found < 0 && ([n containsString:@"normal"] || [n containsString:@"none"] || [n containsString:@"unblurred"])) found = i;
        }
    });
    return found >= 0 ? found : fallback;
}
static void h_wallStyle(id self, SEL c, id sender, long long style) {
    sWallWanted = style; sWallSeen = YES; sFadeOwner = self; sFadeSender = sender;
    o_wallStyle(self, c, sender, sBare ? clearStyle(style) : style);
}
// iOS takes its time to fade the Home Screen, so blurred icons linger behind the cards on the way in, and the real
// icons show up around the Home Screen card on the way out. A mask on the Home Screen's window hides it at once.
// iOS never uses that mask, so nothing it does to the window is disturbed, and removing it restores everything.
static __weak UIWindow *sMasked;
static NSUInteger sMaskTurn;
static BOOL sHandover;                  // the mask stays a moment longer while the switcher closes
static void showHome(void) { sMaskTurn++; sHandover = NO; sMasked.layer.mask = nil; sMasked = nil; }
static void hideHome(void) {
    sMaskTurn++; sHandover = NO;
    id icons = GSTGet(NSClassFromString(@"SBIconController"), @"sharedInstance");
    UIWindow *w = [icons isKindOfClass:UIViewController.class] && [icons isViewLoaded] ? [icons view].window : nil;
    if (!w || w == gSwitcher.viewIfLoaded.window || ![NSStringFromClass(w.class) containsString:@"Home"]) {
        static BOOL once; if (!once) { once = YES; GSTLog(@"home: not hidden, icons are in %@", NSStringFromClass(w.class)); }
        return;
    }
    if (sMasked == w && w.layer.mask) return;
    showHome();
    CALayer *mask = [CALayer layer];
    mask.frame = CGRectInset(w.layer.bounds, -w.bounds.size.height, -w.bounds.size.height);
    mask.backgroundColor = UIColor.blackColor.CGColor;
    mask.opacity = 0;
    CABasicAnimation *out = [CABasicAnimation animationWithKeyPath:@"opacity"];
    out.fromValue = @1; out.toValue = @0; out.duration = 0.1;
    [mask addAnimation:out forKey:@"gst.out"];
    w.layer.mask = mask;
    sMasked = w;
}
static void showHomeSoon(void) {
    if (!sMasked || sHandover) return;
    sHandover = YES;
    NSUInteger turn = ++sMaskTurn;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(GST_HANDOVER * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (turn == sMaskTurn) showHome(); });
}
void GSTSetBareWallpaper(BOOL on) {
    sBare = on && P.enabled && P.wallpaperOnly;
    if (sBare) hideHome(); else if (!on) showHomeSoon(); else showHome();
    id owner = sFadeOwner, sender = sFadeSender;
    if (!owner) return;
    for (int i = 0; i < 3; i++) if (sFade[i].orig && sFade[i].seen)
        sFade[i].orig(owner, sel_registerName(sFade[i].sel), sender, sBare ? 0 : sFade[i].wanted, sFade[i].mode, ^{});
    if (o_wallStyle && sWallSeen) o_wallStyle(owner, NSSelectorFromString(@"switcherContentController:setWallpaperStyle:"), sender, sBare ? clearStyle(sWallWanted) : sWallWanted);
}
// A second blur can live inside the switcher itself.
static BOOL (*o_wantsBlur)(id, SEL); static double (*o_dim)(id, SEL);
static BOOL h_wantsBlur(id self, SEL c) { return sBare ? NO : o_wantsBlur(self, c); }
static double h_dim(id self, SEL c)     { return sBare ? 0 : o_dim(self, c); }

#pragma mark - When the switcher opens and closes

typedef enum { GSTModeOther, GSTModeHome, GSTModeSwitcher, GSTModeApp } GSTMode;
static GSTMode modeOf(id context, NSString *key) {
    SEL s = NSSelectorFromString(@"unlockedEnvironmentMode");
    id state = GSTGet(context, key);
    if (![state respondsToSelector:s]) return GSTModeOther;
    long long mode = ((long long (*)(id, SEL))objc_msgSend)(state, s);
    // Ask iOS for the name of the mode, so the number does not have to be guessed.
    static NSString *(*name)(long long); static dispatch_once_t t;
    dispatch_once(&t, ^{
        name = (NSString *(*)(long long))dlsym(RTLD_DEFAULT, "SBStringForUnlockedEnvironmentMode");
        for (long long i = 0; name && i < 5; i++) GSTLog(@"mode %lld = %@", i, name(i));
    });
    NSString *n = name ? name(mode).lowercaseString : nil;
    if (n ? [n containsString:@"switcher"] : mode == 2) return GSTModeSwitcher;
    if (n ? [n containsString:@"home"] : mode == 1) return GSTModeHome;
    if (n ? [n containsString:@"application"] : mode == 3) return GSTModeApp;
    return GSTModeOther;
}
static BOOL isSwitcher(id context) { return modeOf(context, @"toLayoutState") == GSTModeSwitcher; }
static BOOL sOpening;
static UIScrollView *cardScroll(void) {
    id v = GSTGet(gSwitcher, @"scrollView") ?: GSTIvar(gSwitcher, "_scrollView");
    return [v isKindOfClass:UIScrollView.class] ? v : nil;
}
static void relayout(void) {
    SEL s = NSSelectorFromString(@"_updateLayoutWithCompletion:");
    if ([gSwitcher respondsToSelector:s]) ((void (*)(id, SEL, void (^)(void)))objc_msgSend)(gSwitcher, s, ^{});
}
// Start with the newest card in the middle, or the Home Screen card when coming from there, before anything is on screen.
static void aimAtNewest(void) {
    UIScrollView *v = cardScroll();
    GSTMetrics m = GSTCurrentMetrics();
    if (!v || (m.count < 1 && !m.home)) return;
    CGSize size = CGSizeMake(GSTContentWidth(m), m.height);
    if (!CGSizeEqualToSize(v.contentSize, size)) v.contentSize = size;
    CGPoint want = CGPointMake(sStartHome && m.home ? GSTHomeOffset(m) : GSTOffsetForIndex(m, 0), 0);
    if (fabs(v.contentOffset.x - want.x) > 1) [v setContentOffset:want animated:NO];
}
// Compare where the cards really are with where they should be, and repair the difference.
static void checkCards(BOOL opened, int round) {
    UIScrollView *v = cardScroll();
    GSTMetrics m = GSTCurrentMetrics();
    if (!LINEAR || !GSTOverlay.shared.visible || !v || m.count < 1 || v.isDragging || v.isDecelerating) return;
    double x = v.contentOffset.x;
    NSArray *layouts = GSTCards(), *cards = visibleCards();
    BOOL onScreen = NO; double worst = 0;
    for (UIView *card in cards) {
        NSUInteger i = [layouts indexOfObject:GSTGet(card, @"appLayout") ?: NSNull.null];
        if (i == NSNotFound) continue;
        CGPoint c = [card convertPoint:CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMidY(card.bounds)) toView:gSwitcher.view];
        double err = c.x - GSTCardCenterX(m, (long)i, x);
        if (fabs(err) > fabs(worst)) worst = err;
        if (c.x > 0 && c.x < m.width) onScreen = YES;
        if (round == 0) GSTLog(@"  card %lu at %.0f,%.0f, wanted %.0f,%.0f, in %@", (unsigned long)i, c.x, c.y, GSTCardCenterX(m, (long)i, x), GSTCardCenterY(m), NSStringFromClass(card.superview.class));
    }
    GSTLog(@"check %d: offset %.0f of %.0f, content %.0f, %lu of %ld cards, on screen %d, error %.0f", round, x, GSTMaxOffset(m), v.contentSize.width, (unsigned long)cards.count, m.count, onScreen, worst);
    BOOL again = NO;
    if (fabs(worst) > 8 && fabs(x) > 20) {
        double k = GSTClamp(sFrameShift - rint(worst / x), -1, 1);
        // Right after opening, iOS may simply not have placed the cards for this offset yet. Look again first.
        if (!round) again = YES;
        else if (k != sFrameShift) { GSTLog(@"check: frame shift %.0f -> %.0f", sFrameShift, k); sFrameShift = k; again = YES; }
    }
    long near = GSTNearestIndex(m, x);
    if (m.home && fabs(GSTHomeCenterX(m, x) - m.width / 2) < m.width / 2) onScreen = YES;
    BOOL missedHome = opened && sStartHome && m.home && fabs(x - GSTHomeOffset(m)) > 2;
    if (x < -1 || x > GSTMaxOffset(m) + 1 || !onScreen || (opened && near > 1) || missedHome) {
        GSTLog(@"check: centering the %@", sStartHome && m.home ? @"Home Screen card" : @"newest card");
        aimAtNewest(); again = YES;
    }
    if (again && round < 3) {
        relayout();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ checkCards(NO, round + 1); });
    }
    [GSTOverlay.shared cardsChanged];
}
#pragma mark - Cards glide into place
// iOS has no animation for this layout: the moment the finger lifts, every card is already at its final place, in a
// single frame. So remember where the cards were on screen, let iOS place them, and spring them from there.

static NSMapTable<UIView *, NSValue *> *sBefore;
static CFTimeInterval sBeforeAt, sBeganAt;
static BOOL sFromApp, sClosing;

static CGRect shownRect(UIView *card, BOOL live) {      // the picture of the card, in switcher coordinates
    UIView *root = gSwitcher.view, *page = GSTGet(card, @"_pageView");
    CGRect best = CGRectNull;
    for (int i = 0; i < 2; i++) {
        UIView *v = i ? page : card;
        if (![v isKindOfClass:UIView.class]) continue;
        CALayer *a = live ? v.layer.presentationLayer : nil, *b = live ? root.layer.presentationLayer : nil;
        CGRect r = a && b ? [b convertRect:a.bounds fromLayer:a] : [root convertRect:v.bounds fromView:v];
        if (!isfinite(r.origin.x) || !isfinite(r.origin.y) || !(r.size.width > 1)) continue;
        if (CGRectIsNull(best) || r.size.width < best.size.width) best = r;
    }
    return best;
}
static void rememberCards(void) {
    if (!LINEAR || !gSwitcher.isViewLoaded) return;
    sBefore = [NSMapTable weakToStrongObjectsMapTable];
    sBeforeAt = CACurrentMediaTime();
    CGRect screen = gSwitcher.view.bounds;
    for (UIView *card in visibleCards()) {
        CGRect r = shownRect(card, YES);
        if (!card.hidden && card.alpha > 0.05 && !CGRectIsNull(r) && CGRectIntersectsRect(r, screen)) [sBefore setObject:[NSValue valueWithCGRect:r] forKey:card];
    }
}
// Leftovers of following the finger. iOS has already reported that nothing is being animated any more.
static void settleLayer(CALayer *l) {
    for (NSString *k in l.animationKeys)
        if ([k hasPrefix:@"position"] || [k hasPrefix:@"transform"] || [k hasPrefix:@"bounds"]) [l removeAnimationForKey:k];
}
static CGPoint mid(CGRect r) { return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }
// Where a card will be. While opening iOS may not have moved it there yet, but the place is already known.
static CGRect placeOf(UIView *card, NSUInteger i, BOOL opening) {
    UIScrollView *v = cardScroll();
    if (!opening || i == NSNotFound || !v) return shownRect(card, NO);
    GSTMetrics m = GSTCurrentMetrics();
    double w = GSTCardWidth(m), h = GSTCardHeight(m);
    return CGRectMake(GSTCardCenterX(m, (long)i, v.contentOffset.x) - w / 2, GSTCardCenterY(m) - h / 2, w, h);
}
static void glide(BOOL opening) {
    if (!LINEAR || !sBefore || !gSwitcher.isViewLoaded) return;
    UIView *root = gSwitcher.view;
    CGRect screen = root.bounds;
    NSArray *cards = visibleCards(), *layouts = GSTCards();
    // The card everything else lines up with: the newest one that was on screen before.
    UIView *lead = nil; NSUInteger leadIndex = NSNotFound; int moved = 0;
    for (UIView *card in cards) {
        NSUInteger i = [layouts indexOfObject:GSTGet(card, @"appLayout") ?: NSNull.null];
        if (i != NSNotFound && i < leadIndex && ([sBefore objectForKey:card] || (opening && i == 0))) { lead = card; leadIndex = i; }
    }
    CGRect leadNew = lead ? placeOf(lead, leadIndex, opening) : CGRectNull;
    CGRect leadOld = [[sBefore objectForKey:lead] CGRectValue];
    BOOL seenLead = lead && [sBefore objectForKey:lead];
    GSTHomeCard *home = GSTHomeCard.shared;
    // From the Home Screen: its card shrinks from the full screen, exactly as an app does, and the row follows it.
    BOOL viaHome = opening && sStartHome && home.shown;
    if (viaHome) { leadNew = home.frame; leadOld = screen; seenLead = YES; }
    if (CGRectIsNull(leadNew)) return;
    if (!seenLead) leadOld = sFromApp ? screen : CGRectOffset(leadNew, -screen.size.width, 0);
    double leadScale = leadOld.size.width / leadNew.size.width;
    if (fabs(leadScale - 1) < 0.02 && hypot(mid(leadOld).x - mid(leadNew).x, mid(leadOld).y - mid(leadNew).y) < 4) return;    // it did not move
    for (UIView *card in cards) {
        NSUInteger i = [layouts indexOfObject:GSTGet(card, @"appLayout") ?: NSNull.null];
        BOOL known = opening && i != NSNotFound;
        CGRect now = placeOf(card, i, opening);
        if (CGRectIsNull(now) || !CGRectIntersectsRect(now, CGRectInset(screen, -screen.size.width, 0))) continue;
        NSValue *seen = [sBefore objectForKey:card];
        if (!seen && !opening && card != lead) continue;
        double k = leadScale;
        CGPoint from = CGPointMake(mid(leadOld).x + (mid(now).x - mid(leadNew).x) * k, mid(leadOld).y + (mid(now).y - mid(leadNew).y) * k);
        if (seen) { k = seen.CGRectValue.size.width / now.size.width; from = mid(seen.CGRectValue); }
        k = GSTClamp(k, 0.1, 4);
        // The scale works around the container's own centre, which need not be the centre of the picture.
        CGPoint c = known ? mid(now) : [root convertPoint:CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMidY(card.bounds)) fromView:card];
        CGPoint start = CGPointMake(from.x - k * (mid(now).x - c.x), from.y - k * (mid(now).y - c.y));
        CGPoint a = [card.superview convertPoint:start fromView:root], b = [card.superview convertPoint:c fromView:root];
        settleLayer(card.layer);
        CASpringAnimation *move = GSTLayerSpring(@"position"), *size = GSTLayerSpring(@"transform");
        move.additive = YES;
        move.fromValue = [NSValue valueWithCGPoint:CGPointMake(a.x - b.x, a.y - b.y)]; move.toValue = [NSValue valueWithCGPoint:CGPointZero];
        size.fromValue = [NSValue valueWithCATransform3D:CATransform3DScale(card.layer.transform, k, k, 1)];
        size.toValue = [NSValue valueWithCATransform3D:card.layer.transform];
        [card.layer addAnimation:move forKey:@"gst.move"]; [card.layer addAnimation:size forKey:@"gst.size"];
        moved++;
    }
    if (opening && home.shown) {
        CGPoint c = mid(home.frame);
        [home glideFrom:CGPointMake(mid(leadOld).x + (c.x - mid(leadNew).x) * leadScale, mid(leadOld).y + (c.y - mid(leadNew).y) * leadScale) scale:GSTClamp(leadScale, 0.1, 4) fade:viaHome];
    }
    GSTLog(@"glide: %d cards, first from %.0f,%.0f width %.0f to %.0f,%.0f width %.0f", moved, mid(leadOld).x, mid(leadOld).y, leadOld.size.width, mid(leadNew).x, mid(leadNew).y, leadNew.size.width);
    sBefore = nil;
}
static void safeGlide(BOOL opening) { @try { glide(opening); } @catch (NSException *e) { sBefore = nil; GSTLog(@"glide failed: %@", e); } }
// The Home Screen card needs a picture from a moment when the Home Screen is on screen and at rest.
static CFTimeInterval sLastMove, sPicture;
static BOOL homeIsShowing(void) {
    SEL front = NSSelectorFromString(@"_accessibilityFrontMostApplication");
    UIApplication *sb = UIApplication.sharedApplication;
    return !GSTOverlay.shared.visible && [sb respondsToSelector:front] && !GSTGet(sb, @"_accessibilityFrontMostApplication");
}
static void pictureOfHome(void) {
    CFTimeInterval now = CACurrentMediaTime();
    sPicture = now;                      // even when skipped: later in the same swipe the Home Screen is already moving
    if (!P.homeCard || !LINEAR || now - sLastMove < 0.7) return;
    [GSTHomeCard.shared takePicture];
}
static void (*o_gestureBegin)(id, SEL, id);
static void h_gestureBegin(id self, SEL c, id gesture) {
    if (self == gSwitcher) @try { sPicture = 0; if (!GSTOverlay.shared.visible && !sHandover) showHome(); if (homeIsShowing()) pictureOfHome(); } @catch (NSException *e) {}
    o_gestureBegin(self, c, gesture);
}
static void (*o_gestureEnd)(id, SEL, id);
static void h_gestureEnd(id self, SEL c, id gesture) {
    // The last moment before iOS moves anything.
    if (self == gSwitcher) @try { rememberCards(); } @catch (NSException *e) { sBefore = nil; }
    o_gestureEnd(self, c, gesture);
}

static void transition(id context, BOOL ended) {
    @try {
        if (ended && GSTBool(context, @"isInterrupted")) return;
        BOOL open = isSwitcher(context);
        if (!ended) { sOpening = open && !GSTOverlay.shared.visible; sClosing = !open && GSTOverlay.shared.visible; }
        if (open) { [GSTOverlay.shared showAnimated:YES]; if (ended) GSTRefreshLocks(); }
        else { GSTHomeCard.shared.goingHome = modeOf(context, @"toLayoutState") == GSTModeHome; [GSTOverlay.shared hideAnimated:!ended]; }
        // A transition that ends at once was not animated by iOS. A later end means it was, and there is nothing to add.
        if (ended) {
            double took = CACurrentMediaTime() - sBeganAt;
            if (!sOpening && !sClosing) sBefore = nil;       // closing one card, or going Home without the switcher: all Apple's
            else if (took < 0.45) safeGlide(open); else { sBefore = nil; GSTLog(@"transition took %.0f ms by itself", took * 1000); }
        }
        if (!open && ended) GSTSetBareWallpaper(NO);       // once more, now that nothing is moving
        if (!open || !ended) return;
        checkCards(sOpening, 0);
        sOpening = NO;
        static BOOL dumped; if (dumped) return;     // once per respring, with everything loaded
        dumped = YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ GSTDumpClasses(); });
        GSTMetrics m = GSTCurrentMetrics();
        GSTLog(@"open: %.0fx%.0f, %ld cards, scale %.3f, card top %.1f, panel top %.1f height %.1f", m.width, m.height, m.count, GSTScale(m), GSTCardTop(m), GSTPanelTop(m), m.panelHeight);
    } @catch (NSException *e) { GSTLog(@"transition failed: %@", e); }
}
static void (*o_began)(id, SEL, id, id), (*o_ended)(id, SEL, id, id);
static void findSwitcher(id main) {
    UIViewController *v = GSTIvar(main, "_contentViewController");
    if ([v isKindOfClass:UIViewController.class]) gSwitcher = v;
    else if (!gSwitcher && [main isKindOfClass:NSClassFromString(@"SBFluidSwitcherViewController")]) gSwitcher = main;
}
static void h_began(id self, SEL c, id coordinator, id context) {
    findSwitcher(self);
    sBeganAt = CACurrentMediaTime();
    @try {
        // Home button and other ways in have no gesture that ends, so look now.
        if (!sBefore || sBeganAt - sBeforeAt > 0.5) rememberCards();
        id from = GSTGet(context, @"fromLayoutState");
        sFromApp = [GSTGet(from, @"elements") count] > 0;
        GSTMode was = modeOf(context, @"fromLayoutState");
        BOOL fromHome = was == GSTModeHome || (was != GSTModeApp && !sFromApp && homeIsShowing());
        // A gesture has taken its picture when it began. By now the Home Screen has already moved with the finger.
        if (fromHome && !GSTOverlay.shared.visible && !sPicture) pictureOfHome();
        sPicture = 0;
        if (isSwitcher(context) && !GSTOverlay.shared.visible) { sStartHome = fromHome; sAiming = YES; }
    } @catch (NSException *e) { sBefore = nil; }
    @try { GSTSetBareWallpaper(isSwitcher(context)); } @catch (NSException *e) { sBare = NO; GSTLog(@"wallpaper failed: %@", e); }
    if (GSTOverlay.shared.visible && modeOf(context, @"toLayoutState") == GSTModeHome) {
        // Going Home. Only the Home Screen card can cover the change. Without it the icons come back the usual way.
        GSTHomeCard *card = GSTHomeCard.shared;
        BOOL covers = card.shown && CGRectIntersectsRect(card.frame, gSwitcher.view.bounds);
        if (!covers) showHome();
        else if (!sMasked) { hideHome(); showHomeSoon(); }
    }
    @try { if (LINEAR && !GSTOverlay.shared.visible && isSwitcher(context)) aimAtNewest(); } @catch (NSException *e) { GSTLog(@"aim failed: %@", e); }
    o_began(self, c, coordinator, context); transition(context, NO);
}
static void h_ended(id self, SEL c, id coordinator, id context) { o_ended(self, c, coordinator, context); transition(context, YES); sAiming = NO; sLastMove = CACurrentMediaTime();
    if (!GSTOverlay.shared.visible) showHomeSoon();        // whatever happened, the Home Screen never stays hidden
}

static void (*o_loaded)(UIViewController *, SEL);
static void h_loaded(UIViewController *self, SEL c) { o_loaded(self, c); if (!gSwitcher) gSwitcher = self; }
static void (*o_changed)(id, SEL);
static void h_changed(id self, SEL c) {
    o_changed(self, c);
    if (self == gSwitcher) dispatch_async(dispatch_get_main_queue(), ^{ [GSTOverlay.shared cardsChanged]; });
}
static void (*o_menuLayout)(UIViewController *, SEL), (*o_menuWindow)(UIViewController *, SEL, id, BOOL);
static void h_menuLayout(UIViewController *self, SEL c) { o_menuLayout(self, c); if (P.enabled) GSTTidyMenu(self, "layout"); }
static void h_menuWindow(UIViewController *self, SEL c, id window, BOOL appear) { o_menuWindow(self, c, window, appear); if (P.enabled && window) GSTTidyMenu(self, "moved"); }
static void (*o_ccWill)(id, SEL), (*o_ccDid)(id, SEL);
static void h_ccWill(id self, SEL c) { [GSTOverlay.shared controlCenterWillPresent]; o_ccWill(self, c); [GSTOverlay.shared makeSureControlCenterHasModules:self]; }
static void h_ccDid(id self, SEL c)  { o_ccDid(self, c); [GSTOverlay.shared controlCenterDidDismiss]; }

#pragma mark - Start

static void prefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef i) {
    dispatch_async(dispatch_get_main_queue(), ^{ [P reload]; [GSTOverlay.shared prefsChanged]; if (sBare) GSTSetBareWallpaper(YES); });
}
static void locked(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef i) {
    dispatch_async(dispatch_get_main_queue(), ^{ [GSTOverlay.shared hideAnimated:NO]; GSTSetBareWallpaper(NO); showHome(); });
}

// If SpringBoard dies three times within 20 seconds of starting, stay out of the way for one start, so the phone stays usable.
static BOOL crashedRepeatedly(void) {
    NSString *f = [GST_LOG_DIR stringByAppendingPathComponent:@"starts"];
    [NSFileManager.defaultManager createDirectoryAtPath:GST_LOG_DIR withIntermediateDirectories:YES attributes:nil error:nil];
    int n = [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil].intValue + 1;
    [@(n > 3 ? 0 : n).stringValue writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [@"0" writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:nil];
    });
    return n > 3;
}

#define HOOK(cls, sel, fn, types, own) GSTHook(@cls, @sel, (void *)h_##fn, (void **)&o_##fn, types, own)
#define R "{CGRect={CGPoint=dd}{CGSize=dd}}"
#define PT "{CGPoint=dd}"
#define SZ "{CGSize=dd}"

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]) return;
        P = GSTPrefs.shared;
        GSTLog(@"AppSwitcherPro " GST_VERSION " on iOS %@", NSProcessInfo.processInfo.operatingSystemVersionString);
        CFNotificationCenterRef d = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(d, NULL, prefsChanged, CFSTR(GST_NOTIFY), NULL, CFNotificationSuspensionBehaviorCoalesce);
        CFNotificationCenterAddObserver(d, NULL, locked, CFSTR("com.apple.springboard.lockcomplete"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        if (crashedRepeatedly()) { GSTLog(@"SpringBoard crashed repeatedly at start, not loading this time"); return; }
        if (!P.enabled) { GSTLog(@"disabled in settings"); return; }

        // Linear switcher
        BOOL frame = HOOK("SBGridLayoutSwitcherModifier", "frameForIndex:", frame, R "@:Q", YES);
        BOOL scale = HOOK("SBGridLayoutSwitcherModifier", "scaleForIndex:", scale, "d@:Q", YES);
        if (frame && scale) {
            HOOK("SBGridLayoutSwitcherModifier", "_frameForIndex:ignoringScrollOffset:", frameRaw, R "@:QB", YES);
            HOOK("SBGridLayoutSwitcherModifier", "contentOffsetForIndex:centered:", restCentered, PT "@:QB", YES);
            HOOK("SBGridLayoutSwitcherModifier", "contentOffsetForIndex:alignment:", restAligned, PT "@:Qq", YES);
            HOOK("SBGridLayoutSwitcherModifier", "restingOffsetForScrollOffset:velocity:", resting, PT "@:" PT PT, YES);
            HOOK("SBGridLayoutSwitcherModifier", "adjustedOffsetForOffset:translation:startPoint:locationInView:horizontalVelocity:verticalVelocity:", adjusted, PT "@:" PT PT PT PT "^d^d", YES);
            HOOK("SBGridLayoutSwitcherModifier", "scrollViewAttributes", attributes, "@@:", YES);
            HOOK("SBGridLayoutSwitcherModifier", "visibleAppLayouts", visible, "@@:", YES);
            HOOK("SBGridLayoutSwitcherModifier", "_isIndexVisible:", isVisible, "B@:Q", YES);
            if (!HOOK("SBGridLayoutSwitcherModifier", "_visibleAppLayoutRangeForContentOffset:", range, "{_NSRange=QQ}@:" PT, YES))
                HOOK("SBGridLayoutSwitcherModifier", "visibleAppLayoutRangeForContentOffset:", range, "{_NSRange=QQ}@:" PT, YES);
            HOOK("SBGridLayoutSwitcherModifier", "_contentSize", contentSize, SZ "@:", YES);
            HOOK("SBGridLayoutSwitcherModifier", "_fittedContentSize", fitted, SZ "@:", YES);
            HOOK("SBGridLayoutSwitcherModifier", "_scaledCardSize", cardSize, SZ "@:", YES);
            HOOK("SBGridLayoutSwitcherModifier", "didMoveToParentModifier:", attach, "v@:@", YES);
            // Ask iOS for the grid only when its layout is really ours to answer.
            HOOK("SBAppSwitcherSettings", "effectiveSwitcherStyle", style, "q@:", YES);
            HOOK("SBAppSwitcherSettings", "switcherStyle", style2, "q@:", YES);
            HOOK("SBFullScreenFluidSwitcherRootSwitcherModifier", "_defaultMultitaskingModifierClass", class, "#@:", YES);
        }
        // Card stack with room for the panel
        HOOK("SBAppSwitcherSettings", "deckSwitcherPageScale", deckScale, "d@:", YES);
        HOOK("SBDeckSwitcherModifier", "frameForIndex:", deckFrame, R "@:Q", YES);
        // Names
        HOOK("SBGridLayoutSwitcherModifier", "titleAndIconOpacityForIndex:", titleIcon, "d@:Q", YES);
        HOOK("SBGridLayoutSwitcherModifier", "titleOpacityForIndex:", title, "d@:Q", YES);
        HOOK("SBFluidSwitcherSpaceUnderlayAccessoryView", "layoutSubviews", spaceLayout, "v@:", YES);
        HOOK("SBFluidSwitcherSpaceUnderlayAccessoryView", "_updateHeaderAnimated:", spaceHeader, "v@:B", YES);
        // Wallpaper only
        void *fades[] = { (void *)h_fade0, (void *)h_fade1, (void *)h_fade2 };
        for (int i = 0; i < 3; i++) GSTHook(@"SBMainSwitcherViewController", @(sFade[i].sel), fades[i], (void **)&sFade[i].orig, "v@:@dq@?", YES);
        HOOK("SBMainSwitcherViewController", "switcherContentController:setWallpaperStyle:", wallStyle, "v@:@q", YES);
        HOOK("_SBGridFloorSwitcherModifier", "wantsSwitcherBackdropBlur", wantsBlur, "B@:", YES);
        HOOK("_SBGridFloorSwitcherModifier", "switcherDimmingAlpha", dim, "d@:", YES);
        // App Lock
        HOOK("SBFluidSwitcherItemContainer", "setKillable:", setKillable, "v@:B", YES);
        HOOK("SBFluidSwitcherItemContainer", "setAppLayout:", setLayout, "v@:@", YES);
        // Opening and closing
        HOOK("SBFluidSwitcherViewController", "viewDidLoad", loaded, "v@:", YES);
        for (NSString *owner in @[@"SBMainSwitcherViewController", @"SBFluidSwitcherViewController"]) {
            if (!GSTHook(owner, @"layoutStateTransitionCoordinator:transitionDidBeginWithTransitionContext:", (void *)h_began, (void **)&o_began, "v@:@@", YES)) continue;
            GSTHook(owner, @"layoutStateTransitionCoordinator:transitionDidEndWithTransitionContext:", (void *)h_ended, (void **)&o_ended, "v@:@@", YES);
            break;                                  // one of them is enough
        }
        HOOK("SBFluidSwitcherViewController", "handleGestureDidBegin:", gestureBegin, "v@:@", YES);
        HOOK("SBFluidSwitcherViewController", "handleGestureDidEnd:", gestureEnd, "v@:@", YES);
        HOOK("SBFluidSwitcherViewController", "noteAppLayoutsDidChange", changed, "v@:", YES);
        HOOK("CCUIMenuModuleViewController", "viewWillLayoutSubviews", menuLayout, "v@:", YES);
        HOOK("CCUIMenuModuleViewController", "viewDidMoveToWindow:shouldAppearOrDisappear:", menuWindow, "v@:@B", YES);
        HOOK("SBControlCenterController", "_willPresent", ccWill, "v@:", YES);
        HOOK("SBControlCenterController", "_didDismiss", ccDid, "v@:", YES);
    }
}
