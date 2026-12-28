export THEOS_PACKAGE_SCHEME = rootless
export TARGET = iphone:clang:15.6:15.0
# arm64 runs on A8 to A11 phones, such as the iPhone SE (1st generation).
# For A12 and newer, build on a Mac with Xcode:  make package ARCHS="arm64 arm64e"
export ARCHS ?= arm64
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

GST_VERSION := $(shell sed -n 's/^Version: //p' control)

TWEAK_NAME = AppSwitcherPro
AppSwitcherPro_FILES = Tweak/Tweak.m Tweak/GSTSupport.m Tweak/GSTOverlay.m Tweak/GSTQuickActions.m Tweak/GSTHomeCard.m
AppSwitcherPro_CFLAGS = -fobjc-arc -Wall -Wno-undeclared-selector -DGST_VERSION='"$(GST_VERSION)"'
AppSwitcherPro_FRAMEWORKS = UIKit QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

test:
	cc -Wall tests/layout_test.c -lm -o /tmp/appswitcherpro-layout-test && /tmp/appswitcherpro-layout-test
