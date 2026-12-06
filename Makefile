TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
# rootless (Dopamine / palera1n rootless). For rootful, delete the next line.
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

SUBPROJECTS = vizscreen vizscreentap vizscreenprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
