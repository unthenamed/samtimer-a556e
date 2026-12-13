# Build SamTimer (umhpipe chain) untuk SM-A556E / a55x.
# Offsets target the A556EXXUIEZJ1 OSS/Kleaf kernel from the main
# a55x-kernel-oss source tree (see offsets.h).
NDK  ?= $(ANDROID_NDK_HOME)
ifeq ($(strip $(NDK)),)
NDK  := $(HOME)/downloads/android-ndk-r27c
endif
HOST := linux-x86_64
CC   := $(NDK)/toolchains/llvm/prebuilt/$(HOST)/bin/aarch64-linux-android21-clang
CFLAGS := -O2 -Wall -Wextra -pthread -s

all: samtimer

samtimer: timer.c offsets.h
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f samtimer

.PHONY: all clean
