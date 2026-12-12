# SamTimer-a55x

**SamTimer port for Samsung Galaxy A55 5G (SM-A556E / a55x / S5E8845)**

Target kernel: **6.1.162-android14-11** · firmware **A556EXXUIEZJ1**.
The chain is **CVE-2026-98260** (posix-cpu-timers UAF) → pipe kernel r/w →
fake `work_struct` → `call_usermodehelper` → `ksud` late-load
(KernelSU-Next LKM), **without** fake-cred/KDP.

## 🎯 Status

| Component | Status |
|-----------|--------|
| Exploit chain (umhpipe) | ✅ Working (~15s) |
| Root access | ✅ `uid=0`, `context=u:r:ksu:s0` |
| SELinux | ✅ Enforcing (restored) |
| Kernel module | ✅ Loaded (`kernelsu`) |
| Persistence | ❌ Per-boot only (reboot = re-run) |

## 📁 Structure

```
samtimer-a55x/
├── timer.c                    # Payload (umhpipe mode)
├── offsets.h                  # Device-exact offsets (link-time VA)
├── Makefile                   # NDK build; VARIANT=stock|oss
├── stage.sh                   # Deploy + test script
├── samtimer                   # Stripped binary (arm64/Android 21)
├── assets/
│   └── ksud                   # Custom ksud + embedded A556 LKM
├── reference/
│   ├── a556e_defconfig        # Exact kernel .config (our build)
│   ├── a556e-profile.h        # OSS/Kleaf VA + BTF struct profile
│   └── a556e-System.map.symbols
└── .github/workflows/
    └── build-ksud.yml         # Build kernel + LKM + custom ksud
```

## 🔨 Build

```bash
export ANDROID_NDK_HOME=$HOME/downloads/android-ndk-r29

make                 # default: retail A556EXXUIEZJ1 device image
make VARIANT=oss     # kernel built from reference/a556e_defconfig
```

`VARIANT=oss` only changes build-specific data symbols (currently
`anon_pipe_buf_ops`); see [`offsets.h`](offsets.h).

## 🚀 Usage

```bash
# 1. Push & verify gate
sh stage.sh gate

# 2. Full chain (root + KernelSU late-load)
sh stage.sh umhpipe

# 3. Verify
adb shell 'su -c id; getenforce; cat /proc/modules | grep kernelsu'
# uid=0(root) gid=0(root) context=u:r:ksu:s0
# Enforcing
# kernelsu 512000 1 - Live 0x0000000000000000 (O)
```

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
| `ANON_PIPE_BUF_OPS_STATIC` | retail `0xffffffc00920d190` · OSS `0xffffffc00920d1d0` |
| `CREDS_FAST_HASH_STATIC` | `0xffffffc00a64d868` |
| `VMEMMAP_BASE` | `0xfffffffe00000000` |
| `MEMSTART_ADDR` | `0x80000000` |
| `OFF_TASK_CRED` / `OFF_TASK_LOGINUID` | `0x838` / `0x8F8` |

KASLR slide is leaked at runtime via `sched_blocked_reason` (event 106).

## 🧬 Kernel build profile

The reference files match the A556E kernel built in this workspace:

| Item | Value |
|------|-------|
| Kernel release | `6.1.162-android14-11` |
| Firmware | `A556EXXUIEZJ1` |
| Kleaf target | `//projects/s5e8845:s5e8845_user_dist` |
| Toolchain | Android clang r487747c (17.0.2), LLD 17.0.2 |
| Config | [`reference/a556e_defconfig`](reference/a556e_defconfig) |
| Config sha256 | `cc77290abeda380633b176279cfecbfa76658fbe693a38b72baf890a6459304d` |
| Symbols | [`reference/a556e-System.map.symbols`](reference/a556e-System.map.symbols) |
| System.map sha256 | `add768120aa7f6919fac074b881339445fecca27895120b294fc405ed57c60b0` |

The build has `CONFIG_CFI_CLANG=y`, `CONFIG_SHADOW_CALL_STACK=y`,
`CONFIG_LTO_NONE=y`, `CONFIG_MODVERSIONS=y` and
`CONFIG_MODULE_SIG_PROTECT=y` (module signature not forced).

The retail device image and the OSS/Kleaf build differ by `+0x40` in a few
data symbols (`anon_pipe_buf_ops`, `uhid_fops`, `memstart_addr`,
`kimage_voffset`, `module_alloc_base`, `kmalloc_caches`,
`selinux_blob_sizes`).  `offsets.h` defaults to the retail values; use
`make VARIANT=oss` for the OSS/Kleaf build.

## ✅ Results (SM-A556E, A556EXXUIEZJ1)

```
uid=0(root) gid=0(root) context=u:r:ksu:s0
Enforcing
kernelsu 512000 1 - Live 0x0000000000000000 (O)
```

- **Time**: ~15s (0 zombies, SELinux Enforcing)
- **Manager**: KernelSU-Next v3.4.2 (33355), package `com.rifsxd.ksunext`, uapi 5
- **ksud**: custom v3.2.0 / version 33129
- **SELinux**: Restored to Enforcing via helper
- **Module**: `kernelsu` loaded, Live

## ⚠️ Notes

- **Temproot only**: module gone after reboot → re-run `umhpipe`
- **Custom ksud**: embeds `android14-6.1_kernelsu.ko` built from this kernel;
  no corrupt-`.ko` workaround needed
- **Banking apps**: use KernelSU Hide Root + PlayIntegrityFix
- **Not for production devices**: per-boot temporary root

## 🔧 Custom ksud + LKM

Bundled `assets/ksud`:

- built from `pascua28/KernelSU-Next-Samsung` (`dev`, v3.2.0, version 33129)
- embedded `android14-6.1_kernelsu.ko`, vermagic
  `6.1.162-android14-11 SMP preempt mod_unload modversions aarch64`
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

### Rebuild

The GitHub Actions workflow builds the kernel from
`reference/a556e_defconfig`, builds the external Samsung LKM, embeds it as
`userspace/ksud/bin/aarch64/android14-6.1_kernelsu.ko`, and builds `ksud`.
It disables `CONFIG_LOCALVERSION_AUTO` so the module keeps the stock
`6.1.162-android14-11` vermagic.  The committed `assets/ksud` is the
verified build made with the Samsung OSS clang r487747c toolchain; the
workflow is a convenience rebuild and may not be byte-identical if the
runner uses a different clang.

## 📚 References

- Original SamTimer: `yoro1836/SamTimer`
- KernelSU-Next Samsung: `pascua28/KernelSU-Next-Samsung`
- CVE-2026-98260: posix-cpu-timers UAF

## ⚖️ License

Educational/research purposes only. **Not for production use.** Root is
temporary (per-boot). Not responsible for device damage or policy
violations.
