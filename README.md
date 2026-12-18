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
same OSS tree and embedded in `assets/ksud`. On this Samsung device
(RKP/KDP at EL2) late-load loads **KernelSU only**: the SUSFS guard's LSM
layers patch `.rodata` (`security_hook_heads` / `selinux_hooks`) through
fixmap, which EL2 rejects and resets the device. `susfsd::load()` skips the
guard on Samsung, and the guard's `patch_memory.c` also refuses fixmap
writes with `-EOPNOTSUPP` so a direct `ksud susfs load` fails cleanly
instead of rebooting. KernelSU keeps working (kprobe/no-text-patch
Samsung build); SUSFS kernel hiding stays off until the guard gets a
non-fixmap fallback.

## 🎯 Status

| Component | Status |
|-----------|--------|
| Exploit chain (umhpipe) | ✅ Working (~15s) |
| Root access | ✅ `uid=0`, `context=u:r:ksu:s0` |
| SELinux | ✅ Enforcing (restored by `kernelsu.ko`) |
| Kernel modules | ✅ `kernelsu` (SUSFS guard skipped on Samsung EL2) |
| Manager | ✅ `Updates` (`gksglg.xqqehj.rfznpe`) |
| Persistence | ❌ Per-boot only (reboot = re-run) |

## 📁 Structure

```
samtimer/
├── timer.c                    # Payload (umhpipe mode)
├── offsets.h                  # OSS/Kleaf offsets (link-time VA)
├── Makefile                   # NDK build (OSS offsets)
├── stage.sh                   # Deploy + test script
├── pull-logs.sh               # Pull device diagnostics into ./logs/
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

# 2. Full chain (root + KernelSU late-load, manager auto-install)
sh stage.sh umhpipe

# 3. Verify
adb shell 'su -c id; getenforce; cat /proc/modules | grep -E "kernelsu|susfs"'
# uid=0(root) gid=0(root) context=u:r:ksu:s0
# Enforcing
# kernelsu 512000 1 - Live 0x0000000000000000 (O)
# (no susfs_guard_lkm on Samsung: its fixmap .rodata patching is refused)
```

`stage.sh` installs `a556e-manager.apk` before running the chain, so the
kernel sees the manager as soon as the module loads. `ksud late-load`
itself skips the SUSFS guard on Samsung EL2 and simply logs the skip; no
host-side `ksud susfs load` step is required. The manager is signed with
its own key; its certificate hash/size are the ones compiled into
`kernelsu.ko`.

On the first run, open the **Updates** app once and grant superuser
access; KernelSU keeps its own allowlist, so `su` from the shell (and the
verify command above) only works after that grant.

**Stage modes:**

| Mode | Description |
|------|-------------|
| `gate` | Page event discovery + tracefs writability check |
| `leak` | Cred leak test (cred mode) |
| `umhread` | Pipe bootstrap + wq/pwq/pool read (dry run) |
| `umhpipe` | **Full chain**: pipe r/w → UMH → ksud late-load |
| `dump` | Get root, save the **previous** boot's kernel log (`/proc/last_kmsg` + pstore), then exit **without loading kernelsu** |

### Pull logs

From the machine with adb access to the phone:

```bash
./pull-logs.sh            # default output: samtimer/logs/
```

This pulls `umh-kdp.log`, `lateload_trace.log`, `dmesg_after_load.log`,
`dmesg_live.log`, `step.log` (fsync'd breadcrumbs), `cleanup.ok`, the
generated stage scripts, `prev_kmsg.log` / `prev_pstore_*.log` (previous
boot), `dmesg`/`logcat` tail, and pstore attempts. New stage runs create
their diagnostics with `umask 022` (`0644`), so they stay readable by
`adb shell` after a reboot. Commit the `logs/` directory and push it when
diagnosing a run; remove it from the repo once analysis is done.

After a late-load crash the device reboots and temp root is gone, so
`/proc/last_kmsg` and pstore can no longer be read. `sh stage.sh dump`
gets root again and copies them out *without* loading kernelsu (no second
crash), so the failed run's kernel log can be pulled.

## 🛡️ Safety guards (temp root, locked bootloader)

- **Exact target only.** `stage.sh` and `timer.c` both check the running
  kernel (`6.1.162-android14-11`) and firmware
  (`A556EXXUIEZJ1`, `a55x*`); the payload aborts before touching memory on
  any other build.
- **KDP bind mount stays namespace-local.** If an older build leaked a
  `/system/bin/logcat` bind mount into init's namespace, `umh_action.sh`
  unmounts that stale entry first (it would otherwise point at a deleted
  ksud inode and make the next bind fail with `ENOENT`). Inside
  `unshare -m` it sets `mount -o rprivate none /` (Android toybox mount
  has no `--make-rprivate`) and aborts if any `shared:` mount remains
  *before* binding ksud over `/system/bin/logcat`, so the namespace dies
  without leaving the system path hijacked.
- **No boot-partition writes.** The chain never writes `boot`, `dtbo`,
  `init_boot`, `vendor_boot`, `vbmeta`, or `super`; the LKMs live only in
  RAM. A normal reboot returns to the stock kernel even after a panic.
- **Boot-chain partitions are set read-only automatically.** After
  `kernelsu` is live, `umhpipe` always runs `blockdev --setro` on the
  partitions whose corruption would prevent boot:
  `boot`, `dtbo`, `init_boot`, `vendor_boot`, `vbmeta`,
  `vbmeta_system`, `super`, `bootloader`, `ldfw`, `tz`, `tzsw`, `uh`.
  Mounted partitions are skipped automatically.
  - This is runtime state only; a reboot clears it.
  - `super` is included because a corrupt system/vendor prevents boot;
    OTA/remount writes will fail until reboot.
  - Deliberately **excluded**: `misc`/`slotinfo` (reboot/slot
    bookkeeping), `metadata`, `prism`, `optics`, `omr`, `radio`,
    `cp_debug`, `efs`, `persist` (mounted RW or not boot-critical).
- **Cleanup marker is reset** before every run, so a stale `done` from an
  earlier session cannot authorise freeing the spray pool early.
- **SELinux restore is owned by `kernelsu.ko`.** The userspace chain never
  writes `selinux_state.enforcing` after late-load (doing it before module
  init finishes raced `kernelsu_init` and crashed `system_server` on OneUI
  8); the `EXIT`/signal trap only restores enforcing when the module never
  loaded, and always restores `panic_on_warn`.
- **Do not `kill -9`/force-stop** the `samtimer` process while it is
  parked. It intentionally holds zombies/spray pages to avoid a kernel
  UAF; let it park until reboot.
- **Logs are truncated per run** (`lateload_trace.log`), so repeated runs
  do not grow `/data/local/tmp` without bound.
- **Safe mode tracks what it disabled.** It only removes `disable` flags
  it created (`/data/adb/.samtimer-disabled-modules`), leaving modules the
  user disabled on purpose alone.
- **Recovery:** force a reboot first. If the device still loops, use
  recovery to wipe cache/data. The bootloader stays locked; recovery and
  official firmware flashing are still available.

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
- **Manager**: `Updates` (`gksglg.xqqehj.rfznpe`), v3.2.0-a556e (33569), uapi 5
- **ksud**: custom, version 33571, spoofed manager defaults
- **SELinux**: Restored to Enforcing by `kernelsu.ko` at end of late-load
- **Modules**: `kernelsu` Live; `susfs_guard_lkm` intentionally skipped on
  Samsung EL2 (its fixmap `.rodata` writes would reset the device)

## ⚠️ Notes

- **Temproot only**: modules gone after reboot → re-run `umhpipe`
- **Custom ksud**: embeds both `android14-6.1_kernelsu.ko` and
  `android14-6.1_susfs_guard_lkm.ko`, compiled against the OSS/Kleaf
  kernel; no retail-device module or foreign prebuilt is used
- **Late-load**: loads KernelSU; on Samsung it logs a skip for the SUSFS
  guard instead of writing RKP/KDP-protected `.rodata`, so the device does
  not reboot; `stage.sh` installs the manager APK before the chain starts
- **SUSFS status**: kernel-side SUSFS hiding is **not active** on Samsung
  (guard skipped/fails cleanly); manager/KernelSU modules still work
- **Kernel exploit**: a failed run can still panic the kernel; reboot
  restores the stock kernel because nothing boot-critical is modified.
  A UAF write during a panic is the remaining low-probability path to
  `/data` corruption, so keep backups and use recovery if a reboot loops.
- **Not for production devices**: per-boot temporary root

## 🔧 Custom ksud + LKMs

Bundled `assets/ksud`:

- built from `unthenamed/KernelSU-Next-Samsung` branch `a556e`
  (`v3.2.0` + A556E changes, including the Samsung SUSFS guard skip and
  fixmap guard), version 33571 (30000 + commit count)
- embeds both modules from our OSS objtree (the guard is embedded but
  skipped on Samsung EL2):
  - `android14-6.1_kernelsu.ko`: 604728 bytes,
    sha256 `0f3559ab55a7815e4251663eef9c76820f1236f3a5f35b1aac5d6dcd2072a098`
  - `android14-6.1_susfs_guard_lkm.ko`: 888856 bytes,
    sha256 `70e7b2cd77c281865638eb3cb984f24434f9930fbc566720ce432f99e099019d`
- vermagic for both:
  `6.1.162-android14-11 SMP preempt mod_unload modversions aarch64`
- Samsung options: `KDP`, `RKP`, `DEFEX`, `NO_PATCH_TEXT`
- manager identity baked into `kernelsu.ko`: package
  `gksglg.xqqehj.rfznpe`, cert size `0x178`
  (`fb0cd35df99a51a134c5bd84c50a82a4958ee087e87649a7dd1dfa734fc29efa`)
- ksud sha256 (4694160 bytes):
  `0a682b22bc50c6af6f9a7f8ddbf6e255343c757ccc3447b491237d8004e79b0b`

Late-load (also what the exploit chain executes):

```sh
/data/local/tmp/samtimer/ksud late-load --allow-shell --kmi android14-6.1
```

After loading `kernelsu.ko`, the same process tries the SUSFS guard, but
on Samsung it logs a skip and continues. The default manager package is
`gksglg.xqqehj.rfznpe`.

### Manager APK

`assets/a556e-manager.apk`:

- package: `gksglg.xqqehj.rfznpe`, launcher label **Updates**
- versionName `v3.2.0-a556e`, versionCode `33569`, uapi 5
- minSdk 26, target/compile SDK 36, arm64-v8a only
- APK sha256 (7724075 bytes):
  `36c6b372d80e51f8c4dad2671c2ddbf7fbfe9f27c5cb8dcc031fbedd6352b6d3`
- `lib/arm64-v8a/libksud.so` is the bundled ksud (re-stripped by AGP)
- APK certificate size `0x178` (376), sha256
  `fb0cd35df99a51a134c5bd84c50a82a4958ee087e87649a7dd1dfa734fc29efa`
  — exactly the size/hash compiled into `kernelsu.ko`
- signed with the A556E key; the certificate, keystore, and passwords are
  public in the main repo under `scripts/certs/` for reproducible builds

Do **not** let the manager replace the module with a bundled GKI image;
the LKM must stay the one built from our OSS tree.

### Rebuild (OSS/Kleaf only)

No GitHub Actions workflow is included. Everything is rebuilt from the
main repo `unthenamed/A556EXXUIEZJ1` after the Kleaf kernel build:

```bash
cd A556EXXUIEZJ1
./scripts/build_kernelsu_lkm.sh   # kernelsu.ko + manager cert/package
./scripts/build_susfs_lkm.sh      # susfs_guard_lkm.ko
./scripts/build_ksud.sh           # ksud with both assets
./scripts/build_manager.sh        # a556e-manager.apk
# copy the two deliverables into samtimer/assets/ and commit
```

`build_ksud.sh` stages the two LKMs from `out/dist/a556e-user/` only for
the duration of the compile, then removes them; the KernelSU tree keeps
no built `.ko` files.

The scripts seed the real Kleaf objtree (`.config`, generated headers,
`Module.symvers`) and never use a foreign prebuilt module.

## 📚 Credits

- Original SamTimer: `yoro1836/SamTimer`
- KernelSU-Next Samsung: `pascua28/KernelSU-Next-Samsung`
- CVE-2026-98260: posix-cpu-timers UAF

## ⚖️ License

Educational/research purposes only. **Not for production use.** Root is
temporary (per-boot). Not responsible for device damage or policy
violations.
