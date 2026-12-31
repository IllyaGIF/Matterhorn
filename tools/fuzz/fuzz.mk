SANITIZE ?= address,undefined,fuzzer-no-link
BUILD_DIR ?= build/fuzz
include tools/host/host.mk
COMMON_FLAGS += -DMH_DEBUG

TARGETS := $(filter-out %.h,$(notdir $(basename $(wildcard tools/fuzz/*.cpp))))
ENGINE_OBJECTS := $(filter-out $(OUTPUT)/tools/host/main.cpp.o,$(OBJECTS))
FUZZERS := $(addprefix $(OUTPUT)/fuzz_,$(TARGETS))

.PHONY: fuzzers
fuzzers: $(FUZZERS)

.SECONDARY: $(addprefix $(OUTPUT)/tools/fuzz/,$(addsuffix .cpp.o,$(TARGETS)))

$(OUTPUT)/fuzz_%: $(OUTPUT)/tools/fuzz/%.cpp.o $(ENGINE_OBJECTS) $(V8_HOST)/libv8.a
	clang++ $(subst fuzzer-no-link,fuzzer,$(SANITIZER_FLAGS)) $< $(ENGINE_OBJECTS) $(V8_HOST)/libv8.a -lm -pthread -ldl -lxml2 -licui18n -licuuc -lEGL -lGLESv2 -o $@

-include $(addprefix $(OUTPUT)/tools/fuzz/,$(addsuffix .cpp.d,$(TARGETS)))
