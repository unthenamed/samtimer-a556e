# Build SamTimer (umhpipe chain) untuk SM-A556E / a55x.
NDK  ?= $(HOME)/downloads/android-ndk-r29
HOST := linux-x86_64
CC   := $(NDK)/toolchains/llvm/prebuilt/$(HOST)/bin/aarch64-linux-android21-clang
CFLAGS := -O2 -Wall -Wextra -pthread -s

# VARIANT=stock : retail A556EXXUIEZJ1 device image (default, tested)
# VARIANT=oss   : kernel built from reference/a556e_defconfig (Kleaf)
VARIANT ?= stock
ifeq ($(VARIANT),oss)
CFLAGS += -DA556_OSS_KERNEL
endif

all: samtimer

samtimer: timer.c offsets.h
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f samtimer

.PHONY: all clean
