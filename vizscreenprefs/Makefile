BUNDLE_NAME = VizScreenPrefs
VizScreenPrefs_FILES = VZSRootListController.m VZSContextListController.m VZSAboutListController.m
VizScreenPrefs_FRAMEWORKS = UIKit
# Your SDK has no Preferences.framework stub, so resolve the PS* classes at load time
# (Preferences.app already has the framework loaded).
VizScreenPrefs_LDFLAGS = -undefined dynamic_lookup
VizScreenPrefs_INSTALL_PATH = /Library/PreferenceBundles
VizScreenPrefs_CFLAGS = -fobjc-arc -I../shared -Wno-deprecated-declarations

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/bundle.mk
