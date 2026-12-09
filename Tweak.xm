#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// iOS 17.0 only. EXPERIMENTAL: this cannot prove that muting a bulletin here
// prevents the sound of a banner already being presented. Logging is on by
// default; suppression is on for the listed app unless Enabled=false is configured.
static NSString *const kPrefsPath =
    @"/var/mobile/Library/Preferences/org.alarmapp.unlockreplayguard.plist";

static id URGCall(id object, SEL selector) {
    if (!object || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static void URGSet(id object, SEL selector, id argument) {
    if (!object || ![object respondsToSelector:selector]) return;
    ((void (*)(id, SEL, id))objc_msgSend)(object, selector, argument);
}

static NSDictionary *URGPrefs(void) {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    return [dict isKindOfClass:NSDictionary.class] ? dict : @{};
}

static void URGLog(NSString *text) {
    NSLog(@"[UnlockReplayGuard] %@", text);
}

static BOOL URGIsUnlocked(void) {
    Class cls = NSClassFromString(@"SBLockScreenManager");
    if (!cls) return NO; // Fail open: never suppress when lock state is unknown.
    id manager = URGCall((id)cls, NSSelectorFromString(@"sharedInstance"));
    if (!manager) return NO;
    NSArray<NSString *> *selectors = @[@"isUILocked", @"isLocked"];
    for (NSString *name in selectors) {
        SEL s = NSSelectorFromString(name);
        if ([manager respondsToSelector:s]) {
            BOOL locked = ((BOOL (*)(id, SEL))objc_msgSend)(manager, s);
            return !locked;
        }
    }
    return NO;
}

static NSString *URGSection(id request, id bulletin) {
    id value = URGCall(request, NSSelectorFromString(@"sectionIdentifier"));
    if (![value isKindOfClass:NSString.class]) {
        value = URGCall(bulletin, NSSelectorFromString(@"sectionID"));
    }
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSDate *URGTime(id request, id bulletin) {
    for (id source in @[bulletin ?: NSNull.null, request ?: NSNull.null]) {
        if (source == NSNull.null) continue;
        for (NSString *key in @[@"date", @"publicationDate", @"creationDate"]) {
            id found = URGCall(source, NSSelectorFromString(key));
            if ([found isKindOfClass:NSDate.class]) return found;
        }
    }
    return nil;
}

static BOOL URGShouldSuppress(id request, NSString *stage, BOOL canMute) {
    if (!request) {
        URGLog([NSString stringWithFormat:@"%@ no request; fail open", stage]);
        return NO;
    }
    id bulletin = URGCall(request, NSSelectorFromString(@"bulletin"));
    NSString *section = URGSection(request, bulletin);
    NSDate *date = URGTime(request, bulletin);
    NSTimeInterval age = date ? [NSDate.date timeIntervalSinceDate:date] : -1;
    NSDictionary *prefs = URGPrefs();
    NSArray *targets = prefs[@"TargetBundleIDs"];
    if (![targets isKindOfClass:NSArray.class]) targets = @[@"com.xiaohaoxinxi.nz.hy"];
    BOOL matching = [section isKindOfClass:NSString.class] && [targets containsObject:section];
    BOOL unlocked = URGIsUnlocked();
    id enabledOption = prefs[@"Enabled"];
    BOOL enabled = enabledOption ? [enabledOption boolValue] : YES; // default ON, only allowlisted apps
    double minimumAge = [prefs[@"MinimumAgeSeconds"] doubleValue];
    if (minimumAge < 10 || minimumAge > 3600) minimumAge = 20.0;
    BOOL stale = (age >= minimumAge && age < 24 * 3600);

    URGLog([NSString stringWithFormat:
        @"%@ section=%@ age=%.1fs unlocked=%d target=%d stale=%d enabled=%d "
         "bulletin=%@",
        stage, section ?: @"(unknown)", age, unlocked, matching, stale, enabled,
        URGCall(bulletin, NSSelectorFromString(@"bulletinID")) ?: @"(unknown)"]);

    // Guard every condition. A guessed private API, missing date or unknown lock
    // state cannot suppress the alert.
    if (!(enabled && matching && unlocked && stale)) return NO;
    if (canMute && bulletin &&
        [bulletin respondsToSelector:NSSelectorFromString(@"setSound:")]) {
        URGSet(bulletin, NSSelectorFromString(@"setSound:"), nil);
        URGLog(@"EXPERIMENT: set bulletin sound to nil at delayed presentation "
               "(might be too late to prevent re-alert)");
    }
    return YES;
}

// On some iOS releases this constructor path is earlier than view appearance.
// Method existence is checked before installing the hook.
%group URGEarly
%hook NCNotificationShortLookViewController
- (id)_initWithNotificationRequest:(id)request
    revealingAdditionalContentOnPresentation:(BOOL)reveal {
    URGShouldSuppress(request, @"early-init", YES);
    return %orig;
}
%end
%end

// Known notification UI controller in available iOS 17 tweak references.
// The fallback is intentionally visual-only; it cannot guarantee sound muting.
// Restore a controller's original visibility if reused for a non-target alert.
static char kURGOriginalViewStateKey;
%group URGAppearance
%hook NCNotificationShortLookViewController
- (void)viewWillAppear:(BOOL)animated {
    id req = URGCall(self, NSSelectorFromString(@"notificationRequest"));
    BOOL suppress = URGShouldSuppress(req, @"viewWillAppear", YES);
    %orig;
    UIView *view = ((UIViewController *)self).view;
    NSDictionary *prior = objc_getAssociatedObject(self, &kURGOriginalViewStateKey);
    if (suppress) {
        if (!prior) {
            prior = @{@"hidden": @(view.hidden),
                      @"interaction": @(view.userInteractionEnabled)};
            objc_setAssociatedObject(self, &kURGOriginalViewStateKey, prior,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        view.hidden = YES;
        view.userInteractionEnabled = NO;
        URGLog(@"EXPERIMENT: stale banner hidden; second sound still unverified.");
    } else if (prior) {
        view.hidden = [prior[@"hidden"] boolValue];
        view.userInteractionEnabled = [prior[@"interaction"] boolValue];
        objc_setAssociatedObject(self, &kURGOriginalViewStateKey, nil,
                                 OBJC_ASSOCIATION_ASSIGN);
    }
}
%end
%end

%ctor {
    @autoreleasepool {
        NSString *os = UIDevice.currentDevice.systemVersion;
        if (![os hasPrefix:@"17.0"]) {
            URGLog([NSString stringWithFormat:@"iOS %@ is not 17.0; not loading", os]);
            return;
        }
        Class controller = NSClassFromString(@"NCNotificationShortLookViewController");
        if (!controller) {
            URGLog(@"NCNotificationShortLookViewController absent; no hooks installed");
            return;
        }
        if (class_getInstanceMethod(controller, @selector(viewWillAppear:))) {
            %init(URGAppearance);
            URGLog(@"appearance observer installed (targeted suppression enabled by default)");
        }
        SEL early = NSSelectorFromString(
            @"_initWithNotificationRequest:revealingAdditionalContentOnPresentation:");
        if (class_getInstanceMethod(controller, early)) {
            %init(URGEarly);
            URGLog(@"early-init observer installed");
        } else {
            URGLog(@"early-init private selector absent; sound suppression unverified");
        }
    }
}
