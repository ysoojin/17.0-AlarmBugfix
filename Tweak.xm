#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// iOS 17.0 / RootHide experimental fix.
// Stop delayed re-presentation at a notification dispatch/banner destination,
// not after a banner's UIView has already appeared.

static NSString *const kURPrefs =
    @"/var/mobile/Library/Preferences/org.alarmapp.unlockreplayguard.plist";
static NSString *const kOriginalAlarmBundle = @"com.xiaohaoxinxi.nz.hy";

static id URCall(id obj, NSString *selectorName) {
    SEL sel = NSSelectorFromString(selectorName);
    if (!obj || ![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static BOOL URBool(id obj, NSString *name, BOOL *known) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || ![obj respondsToSelector:sel]) {
        *known = NO;
        return NO;
    }
    *known = YES;
    return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSDictionary *URPrefs(void) {
    NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:kURPrefs];
    return [p isKindOfClass:[NSDictionary class]] ? p : @{};
}

// Return YES only if the iPhone is fully back in an unlocked interface.
// Face ID authentication while still showing the lock screen is not enough.
static BOOL URFullyUnlocked(void) {
    Class lockClass = NSClassFromString(@"SBLockScreenManager");
    id manager = URCall((id)lockClass, @"sharedInstance");
    BOOL haveLocked = NO, haveVisible = NO;
    BOOL locked = URBool(manager, @"isUILocked", &haveLocked);
    BOOL visible = URBool(manager, @"isLockScreenVisible", &haveVisible);
    return haveLocked && haveVisible && !locked && !visible;
}

static NSString *URSection(id request) {
    id section = URCall(request, @"sectionIdentifier");
    if (![section isKindOfClass:[NSString class]]) {
        section = URCall(URCall(request, @"bulletin"), @"sectionID");
    }
    return [section isKindOfClass:[NSString class]] ? section : nil;
}

// NCNotificationRequest.timestamp exists in the iOS 17 dump. The earlier
// prototype omitted it, making missing bulletin dates a likely fail-open path.
static NSDate *UROriginalDate(id request) {
    id t = URCall(request, @"timestamp");
    if ([t isKindOfClass:[NSDate class]]) return t;
    id bulletin = URCall(request, @"bulletin");
    for (NSString *name in @[@"date", @"publicationDate", @"recencyDate"]) {
        t = URCall(bulletin, name);
        if ([t isKindOfClass:[NSDate class]]) return t;
    }
    return nil;
}

static BOOL URShouldDrop(id request, NSString *stage) {
    NSString *section = URSection(request);
    if (![section isKindOfClass:[NSString class]]) return NO;

    NSDictionary *prefs = URPrefs();
    NSArray *allowed = prefs[@"TargetBundleIDs"];
    if (![allowed isKindOfClass:[NSArray class]]) {
        allowed = @[kOriginalAlarmBundle];
    }
    if (![allowed containsObject:section]) return NO;

    id option = prefs[@"Enabled"];
    BOOL enabled = option ? [option boolValue] : YES; // opt-out

    NSDate *time = UROriginalDate(request);
    NSTimeInterval age = time ? [NSDate.date timeIntervalSinceDate:time] : -1;
    double minAge = [prefs[@"MinimumAgeSeconds"] doubleValue];
    if (minAge < 10 || minAge > 3600) minAge = 20;
    BOOL stale = (age >= minAge && age < 86400);
    BOOL home = URFullyUnlocked();

    NSLog(@"[UnlockReplayGuard] %@ bundle=%@ age=%.1fs stale=%d "
          @"fullyUnlocked=%d enabled=%d timestamp=%@",
          stage, section, age, stale, home, enabled,
          time ?: @"(unavailable)");

    if (!(enabled && stale && home)) return NO;
    NSLog(@"[UnlockReplayGuard] DROP %@ bundle=%@ age=%.1fs",
          stage, section, age);
    return YES;
}

// Highest-level observed SpringBoard notification dispatch. If queued old
// requests re-enter the dispatcher when unlocking, stop them before alerting.
%group URDispatcher
%hook NCNotificationDispatcher
- (void)postNotificationWithRequest:(id)request {
    if (URShouldDrop(request, @"dispatcher")) return;
    %orig;
}
%end
%end

// iOS 17 verified banner destination entry point. Unlike the old
// NCNotificationShortLookViewController viewWillAppear hook, skipping %orig
// happens before the banner presentation flow proceeds. The sound may still
// originate elsewhere; only device testing can confirm sound suppression.
%group URBanner
%hook SBNotificationBannerDestination
- (void)postNotificationRequest:(id)request {
    if (URShouldDrop(request, @"bannerDestination")) return;
    %orig;
}
%end
%end

%ctor {
    @autoreleasepool {
        NSString *version = UIDevice.currentDevice.systemVersion;
        if (![version isEqualToString:@"17.0"]) return;

        BOOL bannerReady = NO, dispatcherReady = NO;
        Class banner = NSClassFromString(@"SBNotificationBannerDestination");
        SEL bannerSelector = NSSelectorFromString(@"postNotificationRequest:");
        if (banner && class_getInstanceMethod(banner, bannerSelector)) {
            %init(URBanner);
            bannerReady = YES;
        }

        Class dispatcher = NSClassFromString(@"NCNotificationDispatcher");
        SEL dispatcherSelector = NSSelectorFromString(@"postNotificationWithRequest:");
        if (dispatcher && class_getInstanceMethod(dispatcher, dispatcherSelector)) {
            %init(URDispatcher);
            dispatcherReady = YES;
        }

        NSLog(@"[UnlockReplayGuard] v0.3.0 loaded iOS=%@ "
              @"bannerHook=%d dispatcherHook=%d",
              version, bannerReady, dispatcherReady);
    }
}
