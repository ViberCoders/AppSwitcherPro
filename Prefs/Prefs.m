// Prefs.m - Settings > AppSwitcherPro
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

static CFStringRef const kDomain = CFSTR("com.0utlier.appswitcherpro");
static CFStringRef const kNotify = CFSTR("com.0utlier.appswitcherpro/prefs");

@interface GSTListController : PSListController
- (NSString *)plist;
@end
@implementation GSTListController
- (NSString *)plist { return nil; }
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:self.plist target:self];
        for (PSSpecifier *s in _specifiers) {
            NSString *name = [s propertyForKey:@"symbol"];
            UIImage *i = name ? [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19]] : nil;
            if (i) [s setProperty:[i imageWithTintColor:UIColor.systemBlueColor renderingMode:UIImageRenderingModeAlwaysOriginal] forKey:@"iconImage"];
        }
    }
    return _specifiers;
}
- (void)open:(NSString *)url { [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil]; }
@end

@interface GSTRootController15 : GSTListController @end
@implementation GSTRootController15
- (NSString *)plist { return @"Root"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    // Icon and name together in the title bar.
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"icon" inBundle:[NSBundle bundleForClass:self.class] compatibleWithTraitCollection:nil]];
    [icon.widthAnchor constraintEqualToConstant:29].active = YES;
    [icon.heightAnchor constraintEqualToConstant:29].active = YES;
    UILabel *name = [UILabel new];
    name.text = @"AppSwitcherPro";
    name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    name.adjustsFontSizeToFitWidth = YES; name.minimumScaleFactor = 0.7;
    name.accessibilityTraits = UIAccessibilityTraitHeader;
    UIStackView *title = [[UIStackView alloc] initWithArrangedSubviews:@[icon, name]];
    title.spacing = 7; title.alignment = UIStackViewAlignmentCenter;
    self.navigationItem.titleView = title;
}
// Three cards: side by side for linear, overlapping for the deck.
static UIImage *switcherIcon(BOOL linear) {
    CGSize size = CGSizeMake(29, 29);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        for (int i = 0; i < 3; i++) {
            CGRect r = linear ? CGRectMake(1.5 + i * 9.25, 7, 7.5, 15) : CGRectMake(3 + i * 5, 8.5 - i * 1.5, 13, 12 + i * 3);
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:linear ? 1.8 : 2.4];
            if (!linear && i) {                 // a clear edge keeps the stacked cards apart
                CGContextSetBlendMode(x.CGContext, kCGBlendModeClear);
                [[UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, -1.4, -1.4) cornerRadius:3.6] fill];
                CGContextSetBlendMode(x.CGContext, kCGBlendModeNormal);
            }
            [[UIColor.systemBlueColor colorWithAlphaComponent:linear ? 1 : 0.45 + i * 0.275] setFill];
            [p fill];
        }
    }];
}
- (NSArray *)specifiers {
    BOOL fresh = !_specifiers;
    NSArray *all = [super specifiers];
    // "1.0.0~beta10" reads better as "1.0.0 beta 10".
    NSString *version = [@GST_VERSION stringByReplacingOccurrencesOfString:@"~beta" withString:@" beta "];
    if (fresh) for (PSSpecifier *s in all) {
        NSString *foot = [s propertyForKey:@"footerText"];
        if ([foot containsString:@"VERSION"]) [s setProperty:[foot stringByReplacingOccurrencesOfString:@"VERSION" withString:version] forKey:@"footerText"];
    }
    if (fresh) for (PSSpecifier *s in all) if ([[s propertyForKey:@"key"] isEqual:@"linear"])
        [s setProperty:switcherIcon([[self readPreferenceValue:s] boolValue]) forKey:@"iconImage"];
    return all;
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)s {
    [super setPreferenceValue:value specifier:s];
    if (![[s propertyForKey:@"key"] isEqual:@"linear"]) return;
    UIImage *icon = switcherIcon([value boolValue]);
    [s setProperty:icon forKey:@"iconImage"];
    // Swap the picture without reloading the row, so the switch keeps its animation.
    NSIndexPath *path = [self indexPathForSpecifier:s];
    UITableViewCell *c = path ? [self.table cellForRowAtIndexPath:path] : nil;
    if (c.imageView) [UIView transitionWithView:c.imageView duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ c.imageView.image = icon; } completion:nil];
}
- (void)respring {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Respring now?" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDefault handler:^(id x) {
        const char *args[] = {"sbreload", NULL}; pid_t pid;
        if (posix_spawn(&pid, "/var/jb/usr/bin/sbreload", NULL, NULL, (char *const *)args, NULL) != 0) {
            const char *kill[] = {"killall", "SpringBoard", NULL};
            posix_spawn(&pid, "/var/jb/usr/bin/killall", NULL, NULL, (char *const *)kill, NULL);
        }
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)shareDiagnostics:(PSSpecifier *)s {
    NSString *dir = @"/var/mobile/Library/Logs/AppSwitcherPro";
    NSMutableString *text = [NSMutableString new];
    for (NSString *f in @[@"log.txt", @"log-previous.txt"]) {
        NSString *body = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:f] encoding:NSUTF8StringEncoding error:nil];
        if (body) [text appendFormat:@"===== %@ =====\n%@\n", f, body];
    }
    if (!text.length) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"No diagnostics yet" message:@"Respring, open the app switcher once, then come back." preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    NSURL *out = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"AppSwitcherPro-diagnostics.txt"]];
    [text writeToURL:out atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIActivityViewController *v = [[UIActivityViewController alloc] initWithActivityItems:@[out] applicationActivities:nil];
    v.popoverPresentationController.sourceView = self.view;
    [self presentViewController:v animated:YES completion:nil];
}
@end

@interface GSTMultiSideController : GSTListController @end
@implementation GSTMultiSideController
- (NSString *)plist { return @"MultiSide"; }
- (void)openControlCenter { [self open:@"App-prefs:ControlCenter"]; }
@end
@interface GSTQuickActionsController : GSTListController @end
@implementation GSTQuickActionsController
- (NSString *)plist { return @"QuickActions"; }
@end
@interface GSTLockController : GSTListController @end
@implementation GSTLockController
- (NSString *)plist { return @"Lock"; }
@end

#pragma mark - Manage Quick Actions: drag between Enabled and Disabled

@interface GSTManageController : PSViewController <UITableViewDataSource, UITableViewDelegate> @end
@implementation GSTManageController { UITableView *_table; NSMutableArray<NSMutableArray *> *_lists; }
static NSDictionary *names(void) { return @{ @"play": @"Play", @"closeall": @"Close All", @"respring": @"Respring", @"unlockall": @"Unlock All", @"cc": @"Control Center", @"battery": @"Battery" }; }
static id value(CFStringRef key) { CFPreferencesAppSynchronize(kDomain); return CFBridgingRelease(CFPreferencesCopyAppValue(key, kDomain)); }
- (NSInteger)max { id m = value(CFSTR("multiSide")); return (m ? [m boolValue] : YES) ? 4 : 5; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Manage Quick Actions";
    id saved = value(CFSTR("qaEnabled"));
    NSMutableArray *on = [NSMutableArray new], *off = [NSMutableArray new];
    for (id a in [saved isKindOfClass:NSArray.class] ? saved : @[@"play", @"closeall"]) if (names()[a] && ![on containsObject:a]) [on addObject:a];
    for (id a in @[@"play", @"closeall", @"respring", @"unlockall", @"cc", @"battery"]) if (![on containsObject:a]) [off addObject:a];
    _lists = [@[on, off] mutableCopy];
    _table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _table.dataSource = self; _table.delegate = self; _table.editing = YES;
    [self.view addSubview:_table];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _lists[s].count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s ? @"Disabled" : @"Enabled"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return s ? @"Battery turns Low Power Mode on or off." : [NSString stringWithFormat:@"Drag to reorder. Up to %ld.", (long)self.max]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    c.textLabel.text = names()[_lists[p.section][p.row]];
    return c;
}
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return YES; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p { return NO; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)a toProposedIndexPath:(NSIndexPath *)b {
    return a.section == 1 && b.section == 0 && (NSInteger)_lists[0].count >= self.max ? a : b;
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)a toIndexPath:(NSIndexPath *)b {
    id x = _lists[a.section][a.row];
    [_lists[a.section] removeObjectAtIndex:a.row]; [_lists[b.section] insertObject:x atIndex:b.row];
    CFPreferencesSetAppValue(CFSTR("qaEnabled"), (__bridge CFArrayRef)_lists[0], kDomain);
    CFPreferencesAppSynchronize(kDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kNotify, NULL, NULL, YES);
}
@end
