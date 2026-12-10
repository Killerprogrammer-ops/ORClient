# ORClient - ultra-light OpenRouter client for iOS 12 (iPhone 6, A8)
# Build on Arch Linux with Theos + iOS 12.x SDK.
#
#   export THEOS=~/theos
#   make package
#   make package install THEOS_DEVICE_IP=192.168.x.x

TARGET := iphone:clang:latest:12.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES = ORClient

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ORClient

ORClient_FILES = $(wildcard Sources/*.m)
ORClient_FRAMEWORKS = UIKit Foundation CoreGraphics Security
ORClient_LIBRARIES = sqlite3
ORClient_CFLAGS = -fobjc-arc -ISources -Wno-deprecated-declarations
ORClient_CODESIGN_FLAGS = -Sentitlements.plist -Ivip.encrize.orclient

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache -p /Applications/ORClient.app"
