# 17.0-AlarmBugfix — RootHide v0.2.0

**Goal:** With the hourly alarm app's Lock Screen notifications **OFF**, keep the first hourly sound while locked, but prevent an old notification from showing its banner and playing a second sound after unlock.

## This version

- **Experimental suppression is ON by default**, unlike v0.1.1's observation-only behavior.
- Only the known hourly alarm bundle **`com.xiaohaoxinxi.nz.hy`** is targeted by default, not all apps. Other recent alarm apps are not yet covered because their bundle IDs have not been established.
- Applies only if SpringBoard can identify (1) target app, (2) unlocked state, and (3) an original notification at least 20 seconds old. Missing facts = leave alert untouched.
- Attempts to remove the old bulletin sound and hide the delayed banner in `NCNotificationShortLookViewController`.
- **Not yet verified as a fix.** The banner may be hidden but iOS may already have played the second sound before this hook runs. Successful compilation does not prove the problem is solved.
- iOS **17.0 only**, RootHide scheme `roothide`, `iphoneos-arm64e` DEB. SpringBoard tweak injection must be enabled in your RootHide environment.

## Build / download

Under GitHub **Actions → Build iOS 17 RootHide DEB**, choose the latest successful run and its `AlarmBugfix-iOS17-RootHide-DEB` artifact.

Expected DEB: `org.alarmapp.unlockreplayguard_0.2.0_iphoneos-arm64e.deb`

Build locally using [RootHide Theos](https://github.com/roothide/theos):

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
```

## Settings / test

Use **Allow Notifications ON, Sounds ON, Banners ON, Lock Screen OFF, Notification Center OFF, Badges OFF**, with Temporary banner style.

1. Install via a RootHide package manager, ensure SpringBoard injection is allowed, then respring.
2. Wait for the next hour while the phone is locked. Check that **one** sound still plays.
3. Two or three minutes later, unlock. Record whether **the delayed banner** and **second sound** appear.
4. Verify unrelated apps' alerts are unaffected.

If the first sound disappears, SpringBoard enters safe mode, or another app's notifications change, **disable/uninstall this experimental tweak**.

## Disable the experimental block

Create `/var/mobile/Library/Preferences/org.alarmapp.unlockreplayguard.plist` with:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Enabled</key><false/>
</dict></plist>
```

Settings are read for each notification. You can alternatively uninstall from the RootHide package manager. To re-enable, set `Enabled` to `true` or delete the file.

## Targeting another alarm app

Only after confirming its exact Bundle ID, add it to the `TargetBundleIDs` array in the plist, for example:

```xml
<key>TargetBundleIDs</key><array>
  <string>com.xiaohaoxinxi.nz.hy</string>
  <!-- <string>verified.second.app.id</string> -->
</array>
```

## Logs

```sh
log show --last 15m --style compact \
  --predicate 'process == "SpringBoard" AND eventMessage CONTAINS "UnlockReplayGuard"'
```

At the second presentation, look for `target=1`, `unlocked=1`, `stale=1`, `enabled=1` and the `EXPERIMENT` log. The underlying iOS 17.0 private APIs are not validated on-device. The sound may be triggered upstream of this UI hook. Backup before testing and keep a safe-mode removal path.
