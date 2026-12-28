ARCHS ?= arm64
include $(THEOS)/makefiles/common.mk

GST_VERSION := $(shell sed -n 's/^Version: //p' ../control)

BUNDLE_NAME = AppSwitcherProPrefs
AppSwitcherProPrefs_FILES = Prefs.m
AppSwitcherProPrefs_CFLAGS = -fobjc-arc -DGST_VERSION='"$(GST_VERSION)"'
AppSwitcherProPrefs_FRAMEWORKS = UIKit
AppSwitcherProPrefs_PRIVATE_FRAMEWORKS = Preferences
AppSwitcherProPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
