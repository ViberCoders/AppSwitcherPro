// GST.h - shared declarations
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "GSTLayout.h"

#define GST_DOMAIN   @"com.0utlier.appswitcherpro"
#define GST_NOTIFY   "com.0utlier.appswitcherpro/prefs"
#define GST_LOG_DIR  @"/var/mobile/Library/Logs/AppSwitcherPro"

#pragma mark Settings
@interface GSTPrefs : NSObject
@property (nonatomic, readonly) BOOL enabled, wallpaperOnly, multiSide, linear, homeCard, headers, paging, edgeToEdge, resetScroll, panelOnTop;
@property (nonatomic, readonly) NSInteger rows;
@property (nonatomic, readonly) NSString *background;          // none, light, dark
@property (nonatomic, readonly) BOOL quickActions, qaHaptic, qaDark;
@property (nonatomic, readonly) double qaDelay;
@property (nonatomic, readonly) NSArray<NSString *> *qaEnabled;
@property (nonatomic, readonly) BOOL lock, lockNowPlaying, lockIndividually, lockHaptic;
+ (instancetype)shared;
- (void)reload;
- (BOOL)isLocked:(NSString *)bundleID;            // by hand, or because it is playing
- (BOOL)toggleLock:(NSString *)bundleID;          // returns the new state
- (void)unlockAll;
@end

#pragma mark Diagnostics
void GSTLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
void GSTDumpClasses(void);

#pragma mark Safe runtime access
// Every private value is read through these, so a missing method or variable gives nil instead of a crash.
id   GSTIvar(id object, const char *name);
id   GSTGet(id object, NSString *selector);
BOOL GSTBool(id object, NSString *selector);
// Hooks only if the method exists with the same argument layout. Otherwise logs it and returns NO.
BOOL GSTHook(NSString *className, NSString *selector, void *replacement, void **original, const char *types, BOOL mustBeOwnMethod);

#pragma mark State shared by the switcher, the panel and the quick actions
GSTMetrics GSTCurrentMetrics(void);
extern __weak UIViewController *gSwitcher;        // SBFluidSwitcherViewController
BOOL GSTPanelWanted(void);
double GSTPanelHeight(double width);
void GSTSetTileSize(double edge, double gap);     // the phone's real Control Center tile size, once known
NSString *GSTBundleIDForLayout(id appLayout);
NSArray *GSTCards(void);                          // the switcher's app layouts, newest first
void GSTRefreshLocks(void);
void GSTCloseAll(void);
void GSTGoHome(void);
void GSTSetBareWallpaper(BOOL on);
#define GST_HANDOVER 0.45                         // when the Home Screen card gives way to the real Home Screen

// Measured from the original Gesto, frame by frame: a spring without bounce that settles in about 0.35 seconds.
#define GST_SPRING 18.5
static inline UISpringTimingParameters *GSTSpring(double speed, double velocity) {
    return [[UISpringTimingParameters alloc] initWithMass:1 stiffness:speed * speed damping:2 * speed initialVelocity:CGVectorMake(velocity, velocity)];
}

static inline CASpringAnimation *GSTLayerSpring(NSString *path) {
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:path];
    a.mass = 1; a.stiffness = GST_SPRING * GST_SPRING; a.damping = 2 * GST_SPRING;
    a.duration = a.settlingDuration;
    return a;
}

#pragma mark The Home Screen card
@interface GSTHomeCard : NSObject
@property (nonatomic, readonly) BOOL shown;
@property (nonatomic, readonly) CGRect frame;             // in switcher coordinates
@property (nonatomic) BOOL goingHome;                     // set before the switcher closes
+ (instancetype)shared;
- (void)takePicture;                                      // only while the Home Screen is on screen
- (void)show;
- (void)placeWithMetrics:(GSTMetrics)m offset:(CGFloat)offset;
- (void)glideFrom:(CGPoint)center scale:(CGFloat)scale fade:(BOOL)fade;
- (void)leaveOnStage:(UIView *)stage animated:(BOOL)animated;
@end

void GSTTidyMenu(UIViewController *menu, const char *when);  // small tiles never show the parts of their expanded view

#pragma mark The window above the switcher
@interface GSTOverlay : NSObject
@property (nonatomic, readonly) BOOL visible;
+ (instancetype)shared;
- (void)showAnimated:(BOOL)animated;
- (void)hideAnimated:(BOOL)animated;
- (void)controlCenterWillPresent;
- (void)controlCenterDidDismiss;
- (void)makeSureControlCenterHasModules:(id)controlCenterController;
- (void)prefsChanged;
- (void)cardsChanged;
@end

// Slides in from the right while the newest card is pulled left. Not tapped: the finger that pulls also chooses.
@interface GSTQuickActionsView : UIView
@property (nonatomic, readonly) NSInteger count;
- (void)reload;
- (void)updateWithMetrics:(GSTMetrics)m pull:(double)pull finger:(CGFloat)y touching:(BOOL)touching;
- (void)fingerLifted;
@end
