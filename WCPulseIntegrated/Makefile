TARGET := iphone:clang:16.5:15.0
ARCHS = arm64
PACKAGE_VERSION = 2.7.0-ctg031

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WCPulseReplica
PACKAGE_NAME = com.example.wechat.wcpulsereplica
PACKAGE_ARCH = iphoneos-arm64
WCPulseReplica_FILES = Plugin.m
WCPulseReplica_FRAMEWORKS = Foundation UIKit QuartzCore
WCPulseReplica_CFLAGS = -fobjc-arc -fblocks -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/tweak.mk
