# SamTimer

**SamTimer port for Samsung Galaxy A55 5G (SM-A556E / a55x / S5E8845)**

Target kernel: **6.1.162-android14-11** · firmware **A556EXXUIEZJ1**.
Everything in this repo targets the **stock OSS/Kleaf kernel** from the
main OSS source tree (`unthenamed/A556EXXUIEZJ1`, `workspace/kernel`,
Samsung a55x / S5E8845).
All previous retail/stock-device offsets, profiles, and duplicated copies
have been removed.
The chain is **CVE-2026-98260** (posix-cpu-timers UAF) → pipe kernel r/w →
fake `work_struct` → `call_usermodehelper` → `ksud` late-load
(KernelSU-Next LKM), **without** fake-cred/KDP.

Both LKMs (`kernelsu.ko` and `susfs_guard_lkm.ko`) are compiled from this
same OSS tree and embedded in `assets/ksud`; the late-load path loads
KernelSU and then SUSFS automatically, in one shot.

## 🎯 Status

| Component | Status |
|-----------|--------|
| Exploit chain (umhpipe) | ✅ Working (~15s) |
| Root access | ✅ `uid=0`, `context=u:r:ksu:s0` |
| SELinux | ✅ Enforcing (restored) |
| Kernel modules | ✅ `kernelsu` + `susfs_guard_lkm` (auto) |
| Manager | ✅ `Updates` (`qgocah.klayxz.oiujyt`) |
| Persistence | ❌ Per-boot only (reboot = re-run) |

## 📁 Structure

```
samtimer/
├── timer.c                    # Payload (umhpipe mode)
├── offsets.h                  # OSS/Kleaf offsets (link-time VA)
├── Makefile                   # NDK build (OSS offsets)
├── stage.sh                   # Deploy + test script
├── samtimer                   # Stripped binary (arm64/Android 21)
└── assets/
    ├── ksud                   # custom ksud + embedded kernelsu/susfs LKM
    └── a556e-manager.apk      # renamed manager (label "Updates")
```

`assets/ksud` embeds `android14-6.1_kernelsu.ko` and
`android14-6.1_susfs_guard_lkm.ko`, both built from
`workspace/kernel` with its own `.config`/`Module.symvers`
(KMI `6.1.162-android14-11`).

## 🔨 Build

```bash
export ANDROID_NDK_HOME=$HOME/downloads/android-ndk-r27c
make                 # -> ./samtimer (OSS/Kleaf offsets)
```

All offsets come from the main OSS kernel build's `System.map` and BTF;
see [`offsets.h`](offsets.h).

## 🚀 Usage

```bash
# 1. Push & verify gate
sh stage.sh gate

# 2. Full chain (root + KernelSU + SUSFS late-load, manager auto-install)
sh stage.sh umhpipe

# 3. Verify
adb shell 'su -c id; getenforce; cat /proc/modules | grep -E "kernelsu|susfs"'
# uid=0(root) gid=0(root) context=u:r:ksu:s0
# Enforcing
# kernelsu 512000 1 - Live 0x0000000000000000 (O)
# susfs_guard_lkm 16384 0 - Live 0x0000000000000000 (O)
```

`stage.sh` installs `a556e-manager.apk` before running the chain, so the
kernel sees the manager as soon as the module loads. SUSFS is loaded by
`ksud late-load` itself; no host-side `ksud susfs load` step is required.
The manager is signed with its own key; its certificate hash/size are the
ones compiled into `kernelsu.ko`.

**Stage modes:**

| Mode | Description |
|------|-------------|
| `gate` | Page event discovery + tracefs writability check |
| `leak` | Cred leak test (cred mode) |
| `umhread` | Pipe bootstrap + wq/pwq/pool read (dry run) |
| `umhpipe` | **Full chain**: pipe r/w → UMH → ksud late-load |

## 📋 Key offsets (link-time, +KASLR slide at runtime)

| Constant | Value |
|----------|-------|
| `STATIC_TIMER_SITE` | `0xffffffc008194f00` |
| `SELINUX_STATE_STATIC` | `0xffffffc00a5c9318` |
| `SYSTEM_UNBOUND_WQ_STATIC` | `0xffffffc00a2cac60` |
| `UMH_EXEC_WORK_STATIC` | `0xffffffc0080d4554` |
| `ANON_PIPE_BUF_OPS_STATIC` | `0xffffffc00920d1d0` |
| `CREDS_FAST_HASH_STATIC` | `0xffffffc00a64d868` |
| `VMEMMAP_BASE` | `0xfffffffe00000000` |
| `MEMSTART_ADDR` | `0x80000000` |
| `OFF_TASK_CRED` / `OFF_TASK_LOGINUID` | `0x838` / `0x8F8` |

KASLR slide is leaked at runtime via `sched_blocked_reason` (event 106).

## 🧬 Kernel build profile

The offsets target the A556E kernel built from the main OSS source:

| Item | Value |
|------|-------|
| Kernel release | `6.1.162-android14-11` |
| Firmware | `A556EXXUIEZJ1` |
| Kleaf target | `//projects/s5e8845:s5e8845_user_dist` |
| Toolchain | Android clang r487747c (17.0.2), LLD 17.0.2 |
| Config | main OSS kernel (Kleaf `//projects/s5e8845:s5e8845_user_dist`) |
| Config sha256 | `cc77290abeda380633b176279cfecbfa76658fbe693a38b72baf890a6459304d` |
| Symbols | main OSS kernel `System.map` (generated at build time) |
| System.map sha256 | `add768120aa7f6919fac074b881339445fecca27895120b294fc405ed57c60b0` |

The exact `.config` and `System.map` stay in the OSS kernel build tree and
are not duplicated in this repo.

The build has `CONFIG_CFI_CLANG=y`, `CONFIG_SHADOW_CALL_STACK=y`,
`CONFIG_LTO_NONE=y`, `CONFIG_MODVERSIONS=y` and
`CONFIG_MODULE_SIG_PROTECT=y` (module signature not forced).

All addresses in `offsets.h` are taken from this exact OSS/Kleaf build.
There is no retail-device fallback or variant switch; the OSS/Kleaf build
is the only target.

## ✅ Results (SM-A556E, A556EXXUIEZJ1 OSS/Kleaf)

```
uid=0(root) gid=0(root) context=u:r:ksu:s0
Enforcing
kernelsu 512000 1 - Live 0x0000000000000000 (O)
```

- **Time**: ~15s (0 zombies, SELinux Enforcing)
- **Manager**: KernelSU-Next v3.4.2 (33355), package `com.rifsxd.ksunext`, uapi 5
- **ksud**: custom v3.2.0-438-g3375322a / version 33567
- **SELinux**: Restored to Enforcing via helper
- **Module**: `kernelsu` loaded, Live

## ⚠️ Notes

- **Temproot only**: module gone after reboot → re-run `umhpipe`
- **Custom ksud**: embeds `android14-6.1_kernelsu.ko` compiled against the
  OSS/Kleaf kernel; no retail-device module or prebuilt asset is used
- **Banking apps**: use KernelSU Hide Root + PlayIntegrityFix
- **Not for production devices**: per-boot temporary root

## 🔧 Custom ksud + LKM

Bundled `assets/ksud`:

- built from `pascua28/KernelSU-Next-Samsung` (commit `3375322a`,
  `v3.2.0-438-g3375322a`, version 33567)
- LKM compiled against the main OSS/Kleaf kernel, embedded as
  `android14-6.1_kernelsu.ko`
- vermagic `6.1.162-android14-11 SMP preempt mod_unload modversions aarch64`
- embedded module: 604312 bytes,
  sha256 `3995de7e2dac918aa7795225efdddb5559f7492d5378dce860bd0b3dd1f5608e`
- all 253 undefined module symbols resolve against the A556 `System.map`
- Samsung options: `KDP`, `RKP`, `DEFEX`, `NO_PATCH_TEXT`
- ksud sha256: `38cc7581048c99cc95a5edcd8543471db091a5fd3ee3b1cb4ce7fc5a8d0d02f4`

Late-load:

```sh
/data/local/tmp/samtimer/ksud late-load --allow-shell --kmi android14-6.1
```

The default manager package is `com.rifsxd.ksunext`.

### Manager APK

Use **KernelSU-Next v3.4.2 (33355) normal release**:

- package: `com.rifsxd.ksunext`
- uapi: `5` (matches the module)
- APK certificate size `0x3e6` (998), sha256
  `79e590113c4c4c0c222978e413a5faa801666957b1212a328e46c00c69821bf7`
- this is the exact size/hash embedded in `kernelsu.ko`

Do **not** use v3.4.0 or older (uapi 4), and do **not** let the manager
update the LKM from its bundled GKI module.

### Rebuild (manual, OSS/Kleaf only)

No GitHub Actions workflow is included.  Everything is built manually
against the OSS/Kleaf kernel:

1. Build the kernel from the main OSS source
   (`unthenamed/A556EXXUIEZJ1`, `workspace/kernel`); disable `CONFIG_LOCALVERSION_AUTO` so
   the release stays `6.1.162-android14-11`.
2. Build the Samsung LKM from `KernelSU-Next-Samsung` at commit
   `3375322a` with `KDP`, `RKP`, `DEFEX` and `NO_PATCH_TEXT`.
3. `llvm-strip -d kernelsu.ko`, then copy it to
   `userspace/ksud/bin/aarch64/android14-6.1_kernelsu.ko`.
4. Build `ksud` with NDK r27c:
   `cargo build --target aarch64-linux-android --release`.
5. Replace `assets/ksud` with the resulting binary.

The committed `assets/ksud` is the verified build made with NDK r27c; its
embedded LKM was built with the Samsung OSS clang r487747c toolchain.

## 📚 Credits

- Original SamTimer: `yoro1836/SamTimer`
- KernelSU-Next Samsung: `pascua28/KernelSU-Next-Samsung`
- CVE-2026-98260: posix-cpu-timers UAF

## ⚖️ License

Educational/research purposes only. **Not for production use.** Root is
temporary (per-boot). Not responsible for device damage or policy
violations.
