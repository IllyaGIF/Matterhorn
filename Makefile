SHELL := /bin/bash
.DEFAULT_GOAL := all
.DELETE_ON_ERROR:

THEOS ?= $(HOME)/theos
TOOLCHAIN := $(THEOS)/toolchain/linux/iphone
BUILD_DIR := $(abspath build)
comma := ,
JOBS ?= 10
ARCHS := armv7 arm64
SLICES := armv6 $(ARCHS)

DEPLOYMENT_armv7 := 4.3
DEPLOYMENT_arm64 := 7.0
SDK_armv7 := $(THEOS)/sdks/iPhoneOS6.1.sdk
SDK_arm64 := $(THEOS)/sdks/iPhoneOS10.3.sdk
INSTRUCTION_SET_armv7 := -mthumb

FRAMEWORKS := Foundation UIKit CoreGraphics QuartzCore CoreMedia CoreVideo AVFoundation AudioToolbox CoreFoundation \
    CFNetwork Security SystemConfiguration MediaPlayer OpenGLES ImageIO
LIBRARIES := stdc++ xml2 z sqlite3 objc icucore
APP_SOURCES := $(sort $(wildcard browser/*.mm))
APP_FLAGS := -O2 -fblocks -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    -std=c++20 -fno-exceptions -fno-rtti -nostdinc++ -Ibrowser -Iengine -Iapp -Ithird_party -Ithird_party/lexbor/include \
    -DLEXBOR_STATIC=
LINK_TIME_FLAGS_armv7 := -flto=thin
LINK_TIME_LINKER_FLAGS_armv7 := -flto=thin -Wl,-mllvm,-threads=$(JOBS)
LINK_TIME_FLAGS_armv6 := $(LINK_TIME_FLAGS_armv7)
LINK_TIME_LINKER_FLAGS_armv6 := $(LINK_TIME_LINKER_FLAGS_armv7)
BUNDLE := $(BUILD_DIR)/Payload/Matterhorn.app
RESOURCES := $(filter-out %.svg,$(wildcard resources/*))
BLOCKED_HOSTS := $(BUILD_DIR)/blocked_hosts.bin
AD_HOSTS := third_party/adaway/hosts.txt
AD_RULES := third_party/ruadlist/adservers.txt

export LD_LIBRARY_PATH := $(TOOLCHAIN)/lib:$(LD_LIBRARY_PATH)

.PHONY: all engine clean
all: $(BUILD_DIR)/Matterhorn.ipa

engine: $(addprefix engine-,$(SLICES))

define architecture_rules
.PHONY: engine-$(1)
engine-$(1):
	python3 tools/v8/build_v8.py --arch $(1) --sdk "$$(SDK_$(1))" --toolchain "$(TOOLCHAIN)" \
	    --deployment $$(DEPLOYMENT_$(1)) --host "$(BUILD_DIR)/v8/host" --tools "$(BUILD_DIR)/tools" \
	    --output "$(BUILD_DIR)/v8/$(1)" --jobs $(JOBS)
	$$(MAKE) --no-print-directory -f engine.mk objects BUILD_DIR="$(BUILD_DIR)/$(1)/engine" ARCH=$(1) DEPLOYMENT=$$(DEPLOYMENT_$(1)) \
	    SDK="$$(SDK_$(1))" TOOLCHAIN="$(TOOLCHAIN)" V8_BUILD="$(BUILD_DIR)/v8/$(1)/v8" LINK_TIME_FLAGS="$$(LINK_TIME_FLAGS_$(1))"

$(BUILD_DIR)/$(1)/engine/objects.list: engine-$(1)
	@test -f "$$@"

$(BUILD_DIR)/$(1)/browser/%.mm.o: browser/%.mm Makefile
	@mkdir -p "$$(@D)"
	"$(TOOLCHAIN)/bin/clang++" -target $(1)-apple-ios$$(DEPLOYMENT_$(1)) -isysroot "$$(SDK_$(1))" $$(INSTRUCTION_SET_$(1)) $(APP_FLAGS) \
	    -MMD -MP -c "$$<" -o "$$@"

$(BUILD_DIR)/$(1)/Matterhorn: $(BUILD_DIR)/$(1)/engine/objects.list $(patsubst browser/%,$(BUILD_DIR)/$(1)/browser/%.o,$(APP_SOURCES)) Makefile
	"$(TOOLCHAIN)/bin/clang++" -target $(1)-apple-ios$$(DEPLOYMENT_$(1)) -isysroot "$$(SDK_$(1))" -nostdlib++ -Wl,-dead_strip \
	    $$(LINK_TIME_LINKER_FLAGS_$(1)) \
	    -Wl,-filelist,"$(BUILD_DIR)/$(1)/engine/objects.list" $$(filter %.mm.o,$$^) "$(BUILD_DIR)/v8/$(1)/v8/libv8.a" \
	    $(addprefix -framework ,$(FRAMEWORKS)) $(addprefix -l,$(LIBRARIES)) third_party/compiler-rt/libclang_rt.ios.a -o "$$@"
	"$(TOOLCHAIN)/bin/strip" "$$@"

-include $(wildcard $(BUILD_DIR)/$(1)/browser/*.d)
endef
$(foreach architecture,$(ARCHS),$(eval $(call architecture_rules,$(architecture))))

DEPLOYMENT_armv6 := 2.0
SDK_armv6 := $(THEOS)/sdks/iPhoneOS6.1.sdk
LINK_SDK_armv6 := $(THEOS)/sdks/iPhoneOS3.1.3.sdk
LATER_FRAMEWORKS_armv6 := AVFoundation CoreMedia CoreVideo ImageIO Security UIKit Foundation
FRAMEWORKS_armv6 := CoreGraphics AudioToolbox CFNetwork Security SystemConfiguration OpenGLES

.PHONY: engine-armv6
engine-armv6:
	$(MAKE) --no-print-directory -f engine.mk objects BUILD_DIR="$(BUILD_DIR)/armv6/engine" ARCH=armv6 DEPLOYMENT=$(DEPLOYMENT_armv6) \
	    SDK="$(SDK_armv6)" TOOLCHAIN="$(TOOLCHAIN)" LINK_TIME_FLAGS="$(LINK_TIME_FLAGS_armv6)"

$(BUILD_DIR)/armv6/engine/objects.list: engine-armv6
	@test -f "$@"

$(BUILD_DIR)/armv6/browser/%.mm.o: browser/%.mm Makefile
	@mkdir -p "$(@D)"
	"$(TOOLCHAIN)/bin/clang++" -target armv6-apple-ios$(DEPLOYMENT_armv6) -isysroot "$(SDK_armv6)" -marm -ffixed-r9 $(APP_FLAGS) \
	    -include app/armv6/system_classes.h -MMD -MP -c "$<" -o "$@"

$(BUILD_DIR)/armv6/Matterhorn: $(BUILD_DIR)/armv6/engine/objects.list $(patsubst browser/%,$(BUILD_DIR)/armv6/browser/%.o,$(APP_SOURCES)) $(wildcard tools/armv6/*.tbd) Makefile
	"$(TOOLCHAIN)/bin/clang++" -target armv6-apple-ios$(DEPLOYMENT_armv6) -isysroot "$(LINK_SDK_armv6)" -nostdlib++ -Wl,-dead_strip $(LINK_TIME_LINKER_FLAGS_armv6) \
	    -Wl,-filelist,"$(BUILD_DIR)/armv6/engine/objects.list" $(filter %.mm.o,$^) -lSystem -lobjc -framework CoreFoundation -framework Foundation \
	    $(patsubst %,-Wl$(comma)-weak_library$(comma)tools/armv6/%.tbd,$(LATER_FRAMEWORKS_armv6)) -weak_framework UIKit -weak_framework QuartzCore \
	    $(addprefix -framework ,$(FRAMEWORKS_armv6)) "$(LINK_SDK_armv6)/usr/lib/libstdc++.6.dylib" tools/armv6/libxml2.tbd \
	    -lz -lsqlite3 -licucore -lgcc_s.1 -o "$@"
	"$(TOOLCHAIN)/bin/strip" "$@"

-include $(wildcard $(BUILD_DIR)/armv6/browser/*.d)

$(BLOCKED_HOSTS): $(AD_HOSTS) $(AD_RULES) tools/blocking/build_blocked_hosts.py
	python3 tools/blocking/build_blocked_hosts.py --hosts $(AD_HOSTS) --rules $(AD_RULES) --output "$@"

$(BUILD_DIR)/Matterhorn.ipa: $(foreach architecture,$(SLICES),$(BUILD_DIR)/$(architecture)/Matterhorn) $(RESOURCES) $(wildcard resources/*.lproj/*) $(BLOCKED_HOSTS) entitlements.plist Makefile
	rm -rf "$(BUILD_DIR)/Payload" "$@"
	mkdir -p "$(BUNDLE)"
	cp -R $(RESOURCES) $(BLOCKED_HOSTS) "$(BUNDLE)/"
	"$(TOOLCHAIN)/bin/lipo" -create $(foreach architecture,$(SLICES),"$(BUILD_DIR)/$(architecture)/Matterhorn") -output "$(BUNDLE)/Matterhorn"
	chmod 755 "$(BUNDLE)/Matterhorn"
	"$(TOOLCHAIN)/bin/ldid" -Sentitlements.plist "$(BUNDLE)/Matterhorn"
	cd "$(BUILD_DIR)" && zip -qr9 Matterhorn.ipa Payload

clean:
	rm -rf "$(BUILD_DIR)"
