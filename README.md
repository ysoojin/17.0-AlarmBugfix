# UnlockReplayGuard — iOS 17.0 experimental prototype

**Purpose**: Preserve an alarm's first sound while locked; investigate and optionally attempt to suppress the **stale banner + second alert** on unlock. This is a *system-side experiment*, not a proven fix.

## Important safety boundaries

- **OFF by default**: the tweak logs only; it does not alter notification display or sound unless you explicitly create the configuration and set `Enabled = YES`.
- Scope is restricted to allowlisted bundle IDs (default: `com.xiaohaoxinxi.nz.hy`); it does **not** globally silence all notifications.
- No private API signature is assumed to exist. Unknown lock state, missing bulletin date, nonmatching app, or original notification age under 20 seconds => **fail open** (normal behavior).
- iOS **17.0 only**; no hooks are installed on other versions.
- The `NCNotificationShortLookViewController` hooks have an iOS 17 precedent in [Velvet3](https://github.com/belubruh123/Velvet3). The optional early init route derives from older [NotiBlock](https://github.com/eclair4151/NotiBlock), **not independently validated on iOS 17.0**.
- Hiding a view is **not the same as preventing the second sound**. Setting the bulletin's `sound` to nil at presentation time may be too late to prevent sound. This experiment needs device tests before it is a solution.
- Injecting into SpringBoard can cause safe mode or UI instability. Back up before installing; uninstall from safe mode if necessary.

## Build

This repository is a **Theos RootHide tweak** (iOS 17.0).

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```

For CI, see **Build iOS 17 RootHide DEB** under Actions. Download the artifact named `AlarmBugfix-iOS17-RootHide-DEB`. The original LegacyAlarmOneTest app remains unchanged in its own repository.

## 1. Observe only (default)

1. Install the `iphoneos-arm64e` RootHide DEB using your RootHide jailbreak package manager.
2. Respring.
3. Keep original alarm app notifications: notification permission ON, sound ON, banner ON, lock screen OFF, notification center OFF, badge OFF.
4. Let one alarm sound while locked, leave the device locked 2 minutes, and then unlock.
5. View SpringBoard logs:

```sh
log show --last 15m --style compact \
  --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "UnlockReplayGuard"'
```

Expected log example: `viewWillAppear section=com.xiaohaoxinxi.nz.hy age=140.0s unlocked=1 ...`. Missing information or wrong ages mean that the private selector/date path needs adjustment **before enabling suppression**.

## 2. Optional experimental suppression

Only after observing a reliable section ID, time and unlocked state for the *second* banner, create this file **on the device**:

`/var/mobile/Library/Preferences/org.alarmapp.unlockreplayguard.plist`

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Enabled</key><true/>
<key>MinimumAgeSeconds</key><real>20</real>
<key>TargetBundleIDs</key><array>
<string>com.xiaohaoxinxi.nz.hy</string>
</array>
</dict></plist>
```

This mode tries to set the **old** bulletin's sound to nil and hide its **delayed** banner when the device is unlocked. It cannot reliably stop the sound if iOS plays it earlier in its own pipeline. Use it as an *experiment*, not a confirmed solution. Add a second alarm app bundle ID only after verifying it.

Return to observation mode by setting `Enabled` to `false` (or deleting the plist), then respring.

## What we need to confirm

- Does a banner observation contain the correct app section and an age greater than 20 s on unlock?
- Is the first alarm heard while locked?
- In experimental mode, are both the **later banner and second sound** gone?
- Are other apps and fresh notifications unaffected?

If the banner is gone but the second sound remains, the next step is to trace an *earlier sound presentation route*. We must not call this a fix until that is verified.


## RootHide build details

- Built with the [RootHide Theos fork](https://github.com/roothide/theos) and `THEOS_PACKAGE_SCHEME=roothide`, not the ordinary rootless scheme.
- The DEB architecture must be `iphoneos-arm64e`. The GitHub Action verifies this before uploading artifacts.
- This is a **prototype only**: installation and iOS 17.0 injection are not yet device-verified, and actual second-sound prevention is not established.
- For RootHide Bootstrap, SpringBoard tweak injection may require enabling injection through your RootHide setup; simply installing the DEB cannot guarantee the tweak is loaded.
