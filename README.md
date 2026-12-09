# 17.0-AlarmBugfix / UnlockReplayGuard v0.3.0

**Experimental RootHide tweak for exactly iOS 17.0.** This is **not yet a verified solution**.

## Your requested behavior

- Hourly alarm app Lock Screen notifications **OFF**
- Banners **ON**, sound **ON**, style **Temporary**
- One hourly sound while the iPhone is locked
- **No delayed old banner or repeated sound** when returning to the Home screen
- Leave all other apps' notifications unchanged

## What changed from v0.2

The v0.2 `NCNotificationShortLookViewController viewWillAppear:` hook was too late (or not called / not given sufficient data). The iOS 17 headers show **earlier notification paths**:

- `NCNotificationDispatcher postNotificationWithRequest:`
- `SBNotificationBannerDestination postNotificationRequest:`

v0.3 intercepts both. A queued notification is discarded **only if all conditions are met**:

1. Its `sectionIdentifier` matches the allowlist (default **`com.xiaohaoxinxi.nz.hy`**).
2. Its original `NCNotificationRequest.timestamp` (fallback bulletin date) is **at least 20 seconds old**.
3. `SBLockScreenManager` confirms **`isUILocked == NO` and `isLockScreenVisible == NO`**.
4. Blocking is enabled (default YES).

Any missing/unknown condition => it passes through untouched. This preserves fresh alarms and non-target notifications. The check only runs when notification presentation goes through one of the known paths. It **does not guarantee** the second sound is prevented if iOS plays it on a different path.

**Source basis:** iOS 17.0.3 runtime headers [SBNotificationBannerDestination](https://github.com/MTACS/iOS-17-Runtime-Headers/blob/main/PrivateFrameworks/SpringBoard.framework/SBNotificationBannerDestination.h), [NCNotificationDispatcher](https://github.com/MTACS/iOS-17-Runtime-Headers/blob/main/PrivateFrameworks/UserNotificationsKit.framework/NCNotificationDispatcher.h), [NCNotificationRequest](https://github.com/MTACS/iOS-17-Runtime-Headers/blob/main/PrivateFrameworks/UserNotificationsKit.framework/NCNotificationRequest.h). Method use also appears in [NotchBanners](https://github.com/ginsudev/NotchBanners).

## Build and install

The **Build iOS 17 RootHide DEB** GitHub Actions workflow produces a RootHide `iphoneos-arm64e` package. Download its **AlarmBugfix-iOS17-RootHide-DEB** artifact, unzip and install `org.alarmapp.unlockreplayguard_0.3.0_iphoneos-arm64e.deb` using your RootHide-compatible package manager. Ensure RootHide's SpringBoard tweak injection is enabled, then respring.

Build from source with RootHide Theos:

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```

## Test

Keep the original app notifications **Allow ON, Sounds ON, Banners ON, Lock Screen OFF, Notification Center OFF, Badges OFF**.

1. Lock 1–2 minutes before the hour.
2. Verify the **first hourly sound** while locked.
3. Unlock 2–3 minutes after the hour.
4. Check whether the **old banner** and **second sound** appear.
5. Open the alarm app separately and check whether older alerts are dumped then.

Read logs:

```sh
log show --last 15m --style compact \
  --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "UnlockReplayGuard"'
```

Expected markers: `v0.3.0 loaded`, `dispatcher` or `bannerDestination`, and `DROP` only for an old matching alarm while fully unlocked. If these markers never appear, SpringBoard injection may not be active or the alternate notification path needs investigation.

## Disable and rollback

To turn off suppression, create `/var/mobile/Library/Preferences/org.alarmapp.unlockreplayguard.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>Enabled</key><false/>
</dict></plist>
```

The tweak reads settings for every target notification. To reenable, remove the file or set `Enabled` to `true`. Existing installations can be upgraded by the same package ID.

**Safety:** Hooks run in SpringBoard. Back up your current setup, and know how to disable/remove a tweak from safe mode. Stop testing if SpringBoard instability or loss of original alarm sound occurs. This is a targeted experimental approach, not an OS-wide bug fix.

Other recent alarm apps require their **verified Bundle IDs** added to `TargetBundleIDs` in the preferences file.
