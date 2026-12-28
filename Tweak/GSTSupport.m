// GSTSupport.m - settings, logging and guarded access to private API
#import "GST.h"
#import <substrate.h>

#pragma mark - Settings

@implementation GSTPrefs {
    NSDictionary *_v;
    NSMutableSet<NSString *> *_locked;
}
+ (instancetype)shared { static GSTPrefs *p; static dispatch_once_t t; dispatch_once(&t, ^{ p = [self new]; [p bringOldSettings]; [p reload]; }); return p; }

// AppSwitcherPro was called Gesto15 until beta 9. Take the settings from there along, once.
- (void)bringOldSettings {
    CFStringRef now = (__bridge CFStringRef)GST_DOMAIN, old = CFSTR("com.0utlier.gesto15");
    if (CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("broughtOldSettings"), now))) return;
    NSArray *keys = CFBridgingRelease(CFPreferencesCopyKeyList(old, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    for (NSString *k in keys) {
        id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, old)), mine = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, now));
        if (value && !mine) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)value, now);
    }
    CFPreferencesSetAppValue(CFSTR("broughtOldSettings"), kCFBooleanTrue, now);
    CFPreferencesAppSynchronize(now);
    if (keys.count) GSTLog(@"settings: brought %lu over from Gesto15", (unsigned long)keys.count);
}

- (void)reload {
    CFStringRef d = (__bridge CFStringRef)GST_DOMAIN;
    CFPreferencesAppSynchronize(d);
    CFArrayRef keys = CFPreferencesCopyKeyList(d, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *v = nil;
    if (keys) {
        v = CFBridgingRelease(CFPreferencesCopyMultiple(keys, d, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        CFRelease(keys);
    }
    _v = v ?: @{};
    id locked = _v[@"lockedApps"];
    _locked = [NSMutableSet setWithArray:[locked isKindOfClass:NSArray.class] ? locked : @[]];
}
- (BOOL)b:(NSString *)k d:(BOOL)d { id x = _v[k]; return [x respondsToSelector:@selector(boolValue)] ? [x boolValue] : d; }
- (NSString *)s:(NSString *)k d:(NSString *)d { id x = _v[k]; return [x isKindOfClass:NSString.class] ? x : d; }
- (BOOL)enabled      { return [self b:@"enabled" d:YES]; }
- (BOOL)wallpaperOnly { return [self b:@"wallpaperOnly" d:YES]; }
- (BOOL)multiSide    { return [self b:@"multiSide" d:YES]; }
- (BOOL)linear       { return [self b:@"linear" d:YES]; }
- (BOOL)homeCard     { return [self b:@"homeCard" d:YES]; }
- (BOOL)headers      { return [self b:@"headers" d:YES]; }
- (BOOL)paging       { return [self b:@"paging" d:YES]; }
- (BOOL)edgeToEdge   { return [self b:@"edgeToEdge" d:NO]; }
- (BOOL)resetScroll  { return [self b:@"resetScroll" d:YES]; }
- (BOOL)panelOnTop   { return [[self s:@"position" d:@"bottom"] isEqualToString:@"top"]; }
- (NSString *)background { return [self s:@"background" d:@"none"]; }
- (NSInteger)rows    { id x = _v[@"rows"]; NSInteger r = [x respondsToSelector:@selector(integerValue)] ? [x integerValue] : 2; return MIN(MAX(r, 1), 5); }
- (BOOL)quickActions { return [self b:@"quickActions" d:YES]; }
- (BOOL)qaHaptic     { return [self b:@"qaHaptic" d:YES]; }
- (BOOL)qaDark       { return [self b:@"qaDark" d:YES]; }
- (double)qaDelay    { id x = _v[@"qaDelay"]; return [x respondsToSelector:@selector(doubleValue)] ? MIN(MAX([x doubleValue], 0), 3) : 0; }
- (NSArray *)qaEnabled {
    id x = _v[@"qaEnabled"];
    NSArray *all = [x isKindOfClass:NSArray.class] ? x : @[@"play", @"closeall"];
    NSUInteger max = self.multiSide ? 4 : 5;
    return all.count > max ? [all subarrayWithRange:NSMakeRange(0, max)] : all;
}
- (BOOL)lock             { return [self b:@"lock" d:NO]; }
- (BOOL)lockNowPlaying   { return [self b:@"lockNowPlaying" d:YES]; }
- (BOOL)lockIndividually { return [self b:@"lockIndividually" d:YES]; }
- (BOOL)lockHaptic       { return [self b:@"lockHaptic" d:YES]; }

- (BOOL)isLocked:(NSString *)b {
    if (!self.enabled || !self.lock || !b.length) return NO;
    if ([_locked containsObject:b]) return YES;
    if (!self.lockNowPlaying) return NO;
    id media = GSTGet(NSClassFromString(@"SBMediaController"), @"sharedInstance");
    return GSTBool(media, @"isPlaying") && [GSTGet(GSTGet(media, @"nowPlayingApplication"), @"bundleIdentifier") isEqual:b];
}
- (void)saveLocked {
    CFPreferencesSetAppValue(CFSTR("lockedApps"), (__bridge CFArrayRef)_locked.allObjects, (__bridge CFStringRef)GST_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)GST_DOMAIN);
}
- (BOOL)toggleLock:(NSString *)b {
    if (!b.length) return NO;
    BOOL now = ![_locked containsObject:b];
    if (now) [_locked addObject:b]; else [_locked removeObject:b];
    [self saveLocked];
    return now;
}
- (void)unlockAll { [_locked removeAllObjects]; [self saveLocked]; }
@end

#pragma mark - Log

void GSTLog(NSString *format, ...) {
    va_list a; va_start(a, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:a];
    va_end(a);
    static dispatch_queue_t q; static dispatch_once_t t;
    dispatch_once(&t, ^{ q = dispatch_queue_create("com.0utlier.appswitcherpro.log", DISPATCH_QUEUE_SERIAL); });
    NSDate *now = [NSDate date];
    dispatch_async(q, ^{
        static NSFileHandle *h; static NSDateFormatter *f; static NSUInteger written;
        if (!f) {
            f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss.SSS";
            [NSFileManager.defaultManager createDirectoryAtPath:GST_LOG_DIR withIntermediateDirectories:YES attributes:nil error:nil];
            NSString *p = [GST_LOG_DIR stringByAppendingPathComponent:@"log.txt"];
            NSString *old = [GST_LOG_DIR stringByAppendingPathComponent:@"log-previous.txt"];
            [NSFileManager.defaultManager removeItemAtPath:old error:nil];
            [NSFileManager.defaultManager moveItemAtPath:p toPath:old error:nil];
            [NSFileManager.defaultManager createFileAtPath:p contents:nil attributes:nil];
            h = [NSFileHandle fileHandleForWritingAtPath:p];
        }
        if (written > 400000) return;           // never grow without limit
        NSData *d = [[NSString stringWithFormat:@"%@  %@\n", [f stringFromDate:now], line] dataUsingEncoding:NSUTF8StringEncoding];
        written += d.length;
        [h writeData:d error:nil];
    });
}

// Writes the real method list of the classes this tweak depends on. It makes a bug report from any iOS version useful.
void GSTDumpClasses(void) {
    NSArray *names = @[@"SBGridLayoutSwitcherModifier", @"SBGridSwitcherModifier", @"SBDeckSwitcherModifier", @"SBSwitcherModifier",
        @"SBChainableModifier", @"SBMainSwitcherRootSwitcherModifier", @"SBFullScreenFluidSwitcherRootSwitcherModifier", @"SBAppSwitcherSettings",
        @"SBFluidSwitcherViewController", @"SBFluidSwitcherItemContainer", @"SBFluidSwitcherSpaceUnderlayAccessoryView",
        @"SBFluidSwitcherItemContainerHeaderView", @"SBMainSwitcherViewController", @"SBControlCenterController",
        @"CCUIModularControlCenterViewController", @"CCUIModularControlCenterOverlayViewController", @"CCUIModuleCollectionViewController",
        @"CCUIModuleCollectionView", @"CCUILayoutView"];
    NSMutableString *out = [NSMutableString stringWithFormat:@"iOS %@\n", UIDevice.currentDevice.systemVersion];
    for (NSString *n in names) {
        Class c = NSClassFromString(n);
        [out appendFormat:@"\n@interface %@ : %@\n", n, c ? NSStringFromClass(class_getSuperclass(c)) : @"MISSING"];
        for (int meta = 1; c && meta >= 0; meta--) {
            unsigned k = 0; Method *m = class_copyMethodList(meta ? object_getClass(c) : c, &k);
            for (unsigned i = 0; i < k; i++) [out appendFormat:@"%c%s  %s\n", meta ? '+' : '-', sel_getName(method_getName(m[i])), method_getTypeEncoding(m[i]) ?: ""];
            free(m);
        }
    }
    [NSFileManager.defaultManager createDirectoryAtPath:GST_LOG_DIR withIntermediateDirectories:YES attributes:nil error:nil];
    [out writeToFile:[GST_LOG_DIR stringByAppendingPathComponent:@"classes.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

#pragma mark - Runtime

id GSTIvar(id o, const char *name) {
    if (!o) return nil;
    Ivar i = class_getInstanceVariable(object_getClass(o), name);
    const char *t = i ? ivar_getTypeEncoding(i) : NULL;
    return t && t[0] == '@' ? object_getIvar(o, i) : nil;
}
id GSTGet(id o, NSString *selector) {
    SEL s = NSSelectorFromString(selector);
    return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil;
}
BOOL GSTBool(id o, NSString *selector) {
    SEL s = NSSelectorFromString(selector);
    return [o respondsToSelector:s] ? ((BOOL (*)(id, SEL))objc_msgSend)(o, s) : NO;
}

static const char *skipQualifiers(const char *t) { while (*t && strchr("rnNoORV", *t)) t++; return t; }
static int kindOf(const char *t) {                   // 1: float register, 2: aggregate, 3: general register
    t = skipQualifiers(t);
    return (*t == 'd' || *t == 'f') ? 1 : (*t == '{' ? 2 : 3);
}
static BOOL sameShape(const char *a, const char *b) {
    a = skipQualifiers(a); b = skipQualifiers(b);
    if (kindOf(a) != kindOf(b)) return NO;
    NSUInteger x = 0, y = 0;
    if (*a == 'v' || *b == 'v') return *a == *b;
    NSGetSizeAndAlignment(a, &x, NULL); NSGetSizeAndAlignment(b, &y, NULL);
    return x == y;
}
BOOL GSTHook(NSString *className, NSString *selector, void *replacement, void **original, const char *types, BOOL own) {
    Class c = NSClassFromString(className);
    SEL s = NSSelectorFromString(selector);
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { GSTLog(@"skip  %@ %@ (%@)", className, selector, c ? @"no such method" : @"no such class"); return NO; }
    if (own && class_getSuperclass(c) && m == class_getInstanceMethod(class_getSuperclass(c), s)) {
        GSTLog(@"skip  %@ %@ (inherited)", className, selector); return NO;
    }
    @try {
        NSMethodSignature *have = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
        NSMethodSignature *want = [NSMethodSignature signatureWithObjCTypes:types];
        BOOL ok = have.numberOfArguments == want.numberOfArguments && sameShape(have.methodReturnType, want.methodReturnType);
        for (NSUInteger i = 2; ok && i < want.numberOfArguments; i++) ok = sameShape([have getArgumentTypeAtIndex:i], [want getArgumentTypeAtIndex:i]);
        if (!ok) { GSTLog(@"skip  %@ %@ (signature is %s)", className, selector, method_getTypeEncoding(m)); return NO; }
    } @catch (NSException *e) { GSTLog(@"skip  %@ %@ (%@)", className, selector, e.reason); return NO; }
    MSHookMessageEx(c, s, (IMP)replacement, (IMP *)original);
    GSTLog(@"hook  %@ %@", className, selector);
    return YES;
}
