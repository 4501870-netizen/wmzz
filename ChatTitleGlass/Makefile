TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
PACKAGE_VERSION = 0.2.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ChatTitleGlass
PACKAGE_NAME = com.huami.chattitleglass
ChatTitleGlass_FILES = ChatTitleGlass.xm
ChatTitleGlass_FRAMEWORKS = UIKit
ChatTitleGlass_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
