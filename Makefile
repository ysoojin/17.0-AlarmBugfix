TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := roothide

INSTALL_TARGET_PROCESSES = SpringBoard
TWEAK_NAME = UnlockReplayGuard

UnlockReplayGuard_FILES = Tweak.xm
UnlockReplayGuard_CFLAGS = -fobjc-arc
UnlockReplayGuard_FRAMEWORKS = Foundation UIKit

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
