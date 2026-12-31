SHELL := /bin/sh
.DEFAULT_GOAL := all
.DELETE_ON_ERROR:

BUILD_DIR ?= build/host
SANITIZE ?=
PROFILE ?=
V8_SOURCE ?= build/v8/host/source
V8_HOST ?= build/host/v8
SCRIPT_ENGINE ?= v8
CC := ccache clang
CXX := ccache clang++
export CCACHE_BASEDIR := $(CURDIR)
export CCACHE_NOHASHDIR := 1
export CCACHE_FILECLONE := 1

OUTPUT := $(BUILD_DIR)/$(if $(PROFILE),profile,$(if $(SANITIZE),$(SANITIZE),release))
SANITIZER_FLAGS := $(if $(SANITIZE),-fsanitize=$(SANITIZE))
INCLUDE_DIRS := engine app third_party third_party/mbedtls/include third_party/zlib \
    third_party/brotli/include third_party/nghttp2/lib/includes third_party/lexbor/include \
    third_party/jpeg/src third_party/webp third_party/gif/include \
    third_party/freetype/include third_party/harfbuzz/src
DEFINITIONS := SPNG_STATIC Z_PREFIX NGHTTP2_STATICLIB HAVE_ARPA_INET_H HAVE_NETINET_IN_H \
    LEXBOR_STATIC= HAVE_FREETYPE MH_AVIF _GNU_SOURCE
V8_DEFINITIONS := V8_TARGET_ARCH_X64 V8_TYPED_ARRAY_MAX_SIZE_IN_HEAP=64 V8_LOGGING_LEVEL=0 V8_USE_METAGEN=0 BUILTIN_BLOCK_POSITION \
    V8_ATOMIC_OBJECT_FIELD_WRITES V8_ENABLE_LAZY_SOURCE_POSITIONS V8_ENABLE_REGEXP_INTERPRETER_THREADED_DISPATCH \
    V8_ENABLE_SPARKPLUG V8_ENABLE_MAGLEV V8_ENABLE_TURBOFAN V8_ENABLE_CONTINUATION_PRESERVED_EMBEDDER_DATA \
    V8_ALLOCATION_FOLDING V8_ALLOCATION_SITE_TRACKING V8_ADVANCED_BIGINT_ALGORITHMS V8_ENABLE_TDZ_HOLE \
    V8_ENABLE_MAGLEV_KNA_BTREE V8_ENABLE_EXTENSIBLE_RO_SNAPSHOT V8_ENABLE_BLACK_ALLOCATED_PAGES V8_ENABLE_UNDEFINED_DOUBLE \
    V8_ARRAY_BUFFER_INTERNAL_FIELD_COUNT=0 V8_ARRAY_BUFFER_VIEW_INTERNAL_FIELD_COUNT=0 V8_PROMISE_INTERNAL_FIELD_COUNT=0 \
    V8_USE_DEFAULT_HASHER_SECRET=true CPPGC_SLIM_WRITE_BARRIER CPPGC_ALLOW_ALLOCATIONS_IN_PREFINALIZERS \
    LIBC_NAMESPACE=__llvm_libc_v8 NDEBUG
V8_INCLUDES := . include third_party/abseil-cpp third_party/fp16/src/include third_party/highway/src third_party/simdutf \
    third_party/dragonbox/src/include third_party/fast_float/src/include third_party/llvm-libc/src
COMMON_FLAGS := -O2 -g1 -gz -fno-omit-frame-pointer -fdebug-compilation-dir=. -w $(SANITIZER_FLAGS) \
    $(addprefix -I,$(INCLUDE_DIRS)) $(addprefix -D,$(DEFINITIONS)) \
    '-DMBEDTLS_CONFIG_FILE="net/mbedtls_config.h"' \
    '-DFT_CONFIG_OPTIONS_H="text/freetype_options.h"' \
    '-DFT_CONFIG_MODULES_H="text/freetype_modules.h"' \
    '-DHB_CONFIG_OVERRIDE_H="text/harfbuzz_config.h"'
CXX_FLAGS := -std=c++20 -fno-exceptions -fno-rtti -I/usr/include/libxml2
V8_INTERNAL_FLAGS := -std=c++20 -O1 -fno-exceptions -fno-rtti -fvisibility=hidden -w -D_GNU_SOURCE \
    $(addprefix -D,$(V8_DEFINITIONS)) '-DV8_EMBEDDER_STRING=""' -I. -Iengine \
    $(addprefix -isystem $(V8_SOURCE)/,$(V8_INCLUDES)) -isystem $(V8_HOST)/generated

ifeq ($(SCRIPT_ENGINE),v8)
V8_LIBRARY := $(V8_HOST)/libv8.a
SOURCE_LISTS := $(filter-out third_party/quickjs.sources,$(sort $(wildcard third_party/*.sources)))
SCRIPT_SOURCES := engine/js/v8_access.cc engine/js/v8_unicode.cc third_party/quickjs/libunicode.c
OTHER_SOURCES := engine/js/quickjs_% engine/script/script_memory.cpp
else
SOURCE_LISTS := $(sort $(wildcard third_party/*.sources))
OTHER_SOURCES := engine/js/v8_%
endif
SOURCES := $(filter-out $(OTHER_SOURCES),$(sort $(wildcard engine/*/*.cpp app/*.cpp))) \
    $(SCRIPT_SOURCES) \
    $(shell cat $(SOURCE_LISTS)) tools/host/main.cpp tools/host/webgl_egl.cpp $(if $(PROFILE),tools/host/profile_writer.c)
OBJECTS := $(addprefix $(OUTPUT)/,$(addsuffix .o,$(sort $(SOURCES))))
AV1_OBJECTS := $(filter $(OUTPUT)/third_party/dav1d/%,$(OBJECTS))
AV1_DEEP_OBJECTS := $(patsubst %_tmpl.c.o,%_tmpl.16.c.o,$(filter %_tmpl.c.o,$(AV1_OBJECTS)))
OBJECTS += $(AV1_DEEP_OBJECTS)
LIBRARIES := -lm -latomic -pthread -ldl -lxml2 -licui18n -licuuc -lEGL -lGLESv2
TEST_ROOT ?= $(HOME)/.cache/wpt/tools/certs/cacert.pem
TEST_OBJECTS := $(filter-out $(OUTPUT)/engine/net/root_store%,$(OBJECTS)) $(OUTPUT)/tools/host/test_root_store.cpp.o

.PHONY: all
all: $(OUTPUT)/matterhorn

.PHONY: tests
tests: $(OUTPUT)/matterhorn-tests

$(OUTPUT)/test_root.inc: tools/host/embed_root.py $(TEST_ROOT)
	@mkdir -p $(@D)
	python3 $< $(TEST_ROOT) > $@

$(OUTPUT)/tools/host/test_root_store.cpp.o: $(OUTPUT)/test_root.inc
$(OUTPUT)/tools/host/test_root_store.cpp.o: SOURCE_FLAGS := -I$(OUTPUT)
$(OUTPUT)/engine/js/v8_backend.cpp.o: SOURCE_FLAGS := $(addprefix -D,$(filter V8_%,$(V8_DEFINITIONS))) -isystem $(V8_SOURCE)/include
$(filter $(OUTPUT)/third_party/quickjs/quickjs%,$(OBJECTS)): SOURCE_FLAGS := -DNDEBUG
$(filter $(OUTPUT)/third_party/freetype/%,$(OBJECTS)): SOURCE_FLAGS := -DFT2_BUILD_LIBRARY

AV1_FLAGS := -Ithird_party/dav1d -Ithird_party/dav1d/include -Ithird_party/dav1d/include/dav1d -DNDEBUG
$(AV1_OBJECTS): SOURCE_FLAGS := $(AV1_FLAGS)
$(filter %_tmpl.c.o,$(AV1_OBJECTS)): SOURCE_FLAGS := $(AV1_FLAGS) -DBITDEPTH=8
$(AV1_DEEP_OBJECTS): SOURCE_FLAGS := $(AV1_FLAGS) -DBITDEPTH=16

$(OUTPUT)/engine/js/v8_%.cc.o: engine/js/v8_%.cc tools/host/host.mk
	@mkdir -p $(@D)
	$(CXX) $(V8_INTERNAL_FLAGS) -MMD -MP -c $< -o $@

$(OUTPUT)/%.c.o: %.c tools/host/host.mk
	@mkdir -p $(@D)
	$(CC) -std=gnu11 $(COMMON_FLAGS) $(SOURCE_FLAGS) -MMD -MP -c $< -o $@

$(AV1_DEEP_OBJECTS): $(OUTPUT)/%.16.c.o: %.c tools/host/host.mk
	@mkdir -p $(@D)
	$(CC) -std=gnu11 $(COMMON_FLAGS) $(SOURCE_FLAGS) -MMD -MP -c $< -o $@

$(OUTPUT)/%.cpp.o: %.cpp tools/host/host.mk
	@mkdir -p $(@D)
	$(CXX) $(CXX_FLAGS) $(COMMON_FLAGS) $(SOURCE_FLAGS) -MMD -MP -c $< -o $@

$(OUTPUT)/%.cc.o: %.cc tools/host/host.mk
	@mkdir -p $(@D)
	$(CXX) $(CXX_FLAGS) $(COMMON_FLAGS) $(SOURCE_FLAGS) -MMD -MP -c $< -o $@

$(OUTPUT)/matterhorn: $(OBJECTS) $(V8_LIBRARY)
	clang++ $(SANITIZER_FLAGS) $(OBJECTS) $(V8_LIBRARY) $(LIBRARIES) -o $@

$(OUTPUT)/matterhorn-tests: $(TEST_OBJECTS) $(V8_LIBRARY)
	clang++ $(SANITIZER_FLAGS) $(TEST_OBJECTS) $(V8_LIBRARY) $(LIBRARIES) -o $@

ifneq ($(SCRIPT_ENGINE),v8)
include tools/builtins.mk
$(OUTPUT)/engine/js/quickjs_backend.cpp.o: $(BUILTINS)
$(OUTPUT)/engine/js/quickjs_backend.cpp.o: SOURCE_FLAGS := -I$(dir $(BUILTINS))
endif

-include $(OBJECTS:.o=.d) $(OUTPUT)/tools/host/test_root_store.cpp.d

ifneq ($(PROFILE),)
export LD_LIBRARY_PATH := $(PROFILE)/lib:$(LD_LIBRARY_PATH)
COUNTED := $(filter-out engine/js/v8_% engine/platform/collation.cpp engine/platform/intl_format.cpp tools/%,$(SOURCES))
COUNTED_OBJECTS := $(patsubst %,$(OUTPUT)/%.o,$(COUNTED))
COUNTING_FLAGS := -target x86_64-unknown-linux-gnu -fprofile-instr-generate -mllvm -disable-vp=true -include tools/host/darwin_math.h
$(COUNTED_OBJECTS): CC := ccache $(PROFILE)/bin/clang $(COUNTING_FLAGS)
$(COUNTED_OBJECTS): CXX := ccache $(PROFILE)/bin/clang++ $(COUNTING_FLAGS) -nostdinc++
$(filter $(OUTPUT)/third_party/harfbuzz/%,$(OBJECTS)): SOURCE_FLAGS := -isystem engine/stdlib
endif
