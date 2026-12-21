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
| SELinux | ✅ Enforcing (safe restore when `kernelsu` is Live or absent) |
| Kernel modules | ✅ `kernelsu` (SUSFS guard skipped on Samsung EL2) |
| Manager | ✅ `Updates` (`ghfdwt.iiitmu.iyvczp`) |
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

# Optional: save previous-boot kernel log without loading kernelsu
sh stage.sh dump

# 3. Verify
adb shell 'su -c id; getenforce; cat /proc/modules | grep -E "kernelsu|susfs"; cat /sys/fs/selinux/enforce; cat /proc/sys/kernel/panic_on_warn'
# uid=0(root) gid=0(root) context=u:r:ksu:s0
# Enforcing
# kernelsu 536576 4 - Live 0x0000000000000000 (O)
# 1
# 1
# (no susfs_guard_lkm on Samsung: its fixmap .rodata patching is refused)
```

Expected markers in `/tmp/samtimer-umhpipe.log` and the device log:
`late_load_done`, `[ksu] module live`, `module_live`, `cleanup`,
`[ksu] restored enforce=1 panic_on_warn=1`, `KSU_LOADED`,
`[+] final enforce=1`, and **no** `KSU_MISSING` / `module NOT live`.
An already-live module takes the `already_live` branch (no second
late-load), still runs cleanup, and still restores Enforcing.

Before each test `stage.sh` removes stale old manager packages
(`com.unthenamed.a55x`, `gksglg.xqqehj.rfznpe`, `qgocah.klayxz.oiujyt`,
`com.rifsxd.ksunext`), snapshots `pm list packages -U` before/after
install and after the run, and captures Adiraku launch+force-stop state
and logcat both before and after root. The live stage also writes an
app-UID probe (`app_uid_probe.log`: `/proc/modules`, `/proc/kallsyms`,
taint, `/sys/module/kernelsu`, and diagnostic-dir readability) run via
`setuidgid` under the Adiraku UID. `stage.sh` installs
`a556e-manager.apk` before running the chain, so the kernel sees the
manager as soon as the module loads. `ksud late-load`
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
| `umhpipe` | **Full chain**: pipe r/w → UMH → ksud late-load + Adiraku/app-UID diagnostics |
| `dump` | Get root, save the **previous** boot's kernel log (`/proc/last_kmsg` + pstore), then exit **without loading kernelsu** |

### Pull logs

From the machine with adb access to the phone:

```bash
./pull-logs.sh            # default output: samtimer/logs/
```

This pulls `umh-kdp.log`, `lateload_trace.log`, `dmesg_after_load.log`,
`dmesg_live.log`, `step.log` (fsync'd breadcrumbs), `cleanup.ok`,
`enforce_orig`, `prev_kmsg.log` / `prev_pstore_*.log` (previous boot),
`app_uid_probe.log`, the `pm_list_packages_*` snapshots, Adiraku
pre/post `launch+force-stop` state and logcat captures, `dmesg`/`logcat`
tail, pstore attempts, and the archived previous runs under
`logs/runs/<timestamp>/`. Post-load cleanup deletes the temporary
staging files (`ksud`, `samtimer-bin`, probe marker, generated stage
scripts), so those scripts are only pulled if still present; the
diagnostic logs remain pullable until `pull-logs.sh` collects them.

Diagnostics are shell-owned (`2000:2000`) under a `0700` directory, with
`0600` files (`0700` for generated scripts), written with `umask 077`.
App UIDs (`>=10000`) cannot traverse or read them, while `adb shell`
(uid 2000) and `pull-logs.sh` can retrieve them after a reboot without
any `su -c chmod` helper. Legacy root-owned logs from older runs are
chowned back to shell during the new chain's cleanup. Keep `logs/` out
of git (never commit device logs, and never gitignore the directory);
share the pulled logs out-of-band when diagnosing a run, then remove
them from the working tree after analysis.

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
- **SELinux restore is safe and idempotent.** `umhpipe` saves the observed
  pre-zero value in `/data/local/tmp/samtimer/enforce_orig`. The shared
  `restore_state()` trap writes `/sys/fs/selinux/enforce` only when
  `kernelsu` is absent or finished (`/proc/modules` state `Live`, or sysfs
  `initstate` `live`), never while it is `Loading`/`Coming` — writing
  during module init raced `kernelsu_init` and crashed `system_server` on
  OneUI 8. A fresh load also enforces at the end of `kernelsu_init`.
  If an earlier interrupted run left the device Permissive
  (`enforce_orig=0`), cleanup normalizes it back to Enforcing=1. Every
  path (`done`, `dump_only`, `already_live`, error/signal) restores
  `panic_on_warn=1` and kills the dmesg sampler.
- **Module-live checks use `/proc/modules`.** With `CONFIG_KSU_DEBUG`
  unset, `kernelsu.ko` calls `kobject_del(&THIS_MODULE->mkobj.kobj)` at
  the end of init, removing `/sys/module/kernelsu/initstate` while the
  module is actually Live. All C and shell checks therefore test
  `^kernelsu ... Live` in `/proc/modules`, so live runs no longer report
  false `KSU_MISSING` / `module NOT live` and `set_ro_blocks.sh` runs.
- **Daemonize parent exits.** `ksud`'s `daemonize_with()` restores the
  original parent's `_exit(0)` after the intermediate daemon setup child
  exits. The old `setsid()`/ignore-SIGHUP path let the original parent
  continue `late-load` beside the grandchild, holding the `| tee` pipeline
  open and duplicating work; now the pipeline returns immediately while
  the detached grandchild loads `kernelsu.ko`.
- **Do not `kill -9`/force-stop** the `samtimer` process while it is
  parked. It intentionally holds zombies/spray pages to avoid a kernel
  UAF; let it park until reboot.
- **Per-run log archival/rotation.** Before a new run truncates its
  logs, `umh_action.sh` copies the previous run's files (including
  `umh-kdp.log`, `step.log`, `lateload_trace.log`, dmesg snapshots,
  `cleanup.ok`, `enforce_orig` is kept top-level as the current pre-zero
  sample) into `/data/local/tmp/samtimer/runs/<previous-run-ts>/`, keeping
  the newest 8 runs. `step.log` is cleared for the new run after
  archiving, and `dump_only` preserves the previous report instead of
  erasing it. `pull-logs.sh` pulls `runs/` recursively.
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
kernelsu 536576 4 - Live 0x0000000000000000 (O)
```

- **Time**: ~15s (0 zombies, SELinux Enforcing)
- **Manager**: `Updates` (`ghfdwt.iiitmu.iyvczp`), v3.2.0-a556e (33569), uapi 5
- **ksud**: custom, version 33575 (`34867be5`, uapi 5), spoofed manager defaults to `ghfdwt.iiitmu.iyvczp`
- **SELinux**: Restored to Enforcing safely after `kernelsu` is Live
  (and on already-live/absent paths); never written while module loads.
  The post-load stage switches through `init` while Permissive and then
  enters `u:r:ksu:s0` for Enforcing-safe writes/deletes. The old invalid
  `init proc_attr` allow rule was removed; kernel/toolbox UMH helpers now
  transition to `init` before opening or redirecting any log, so no
  kernel-labeled fd is inherited by toolbox children. The reboot-magic
  driver-fd backdoor only accepts root or the crowned manager UID.
- **Post-load cleanup**: Removes temporary staging files and the
  `/data/adb/.samtimer-probe` marker, while preserving `/data/adb/ksud`,
  `/data/adb/ksu` state and pullable logs. Diagnostics stay shell-owned
  `0700`/`0600` (`0700` scripts); app UIDs cannot read or traverse them.
- **Soft reboot fix**: The Home menu has a single userspace reboot entry
  (`reason="soft-reboot"`). The manager's root shell is created strictly
  through `ksud debug su [-g]` with no `su`/`sh` fallback, and
  `ksud soft-reboot` rejects UAPI mismatch and propagates required-step
  failures instead of swallowing them; manager failure reports via toast.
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
  (`v3.2.0` + A556E changes, including the Samsung SUSFS guard skip,
  fixmap guard, parent-exit daemonize fix, and app-UID kprobe trace
  hiding for `/proc/modules`, `/proc/kallsyms`, and the OOT taint bit).
  Bundled build prints version `33575` / `34867be5 (uapi: 5)`;
  version_code is `30000 + commit count`
- embeds both modules from our OSS objtree (the guard is embedded but
  skipped on Samsung EL2):
  - `android14-6.1_kernelsu.ko`: 617824 bytes,
    sha256 `fb88abe7a9701b758f74e30c3c2846270633dc6ec9a4ee2636ce6bf2ee3f6d3b`
  - `android14-6.1_susfs_guard_lkm.ko`: 888856 bytes,
    sha256 `ca19434375238895afb7dc32e14789dff82b1e6f02a91d84ceab355350e6a2f6`
- vermagic for both:
  `6.1.162-android14-11 SMP preempt mod_unload modversions aarch64`
- Samsung options: `KDP`, `RKP`, `DEFEX`, `NO_PATCH_TEXT`
- manager identity baked into `kernelsu.ko`: package
  `ghfdwt.iiitmu.iyvczp`, cert size `0x178`
  (`fb0cd35df99a51a134c5bd84c50a82a4958ee087e87649a7dd1dfa734fc29efa`)
- ksud sha256 (4696752 bytes):
  `5ad078ebb61063fb833245c548a0d0eb7280ace5678a9e1c66137a35d4af1a56`

Late-load (also what the exploit chain executes):

```sh
/data/local/tmp/samtimer/ksud late-load --allow-shell --kmi android14-6.1
```

After loading `kernelsu.ko`, the same process tries the SUSFS guard, but
on Samsung it logs a skip and continues. The default manager package is
`ghfdwt.iiitmu.iyvczp`.

### Manager APK

`assets/a556e-manager.apk`:

- package: `ghfdwt.iiitmu.iyvczp`, launcher label **Updates** in every locale
- versionName `v3.2.0-a556e`, versionCode `33569`, uapi 5
- minSdk 26, target/compile SDK 36, arm64-v8a only
- manifest-visible metadata neutralized in the build copy: application
  class `RuntimeApplication`, archive aliases `ArchiveOpener` /
  `ArchiveLegacy`, styles `Theme.Runtime*`
- native libraries are neutrally named: `libappcore.so` (JNI),
  `libapphelper.so` (adb-root helper), and `libappexec.so` (bundled ksud;
  `ksud install` still copies it to the kernel-required runtime path
  `/data/adb/ksu/lib/libadbroot.so` as appropriate)
- APK sha256 (7726491 bytes):
  `3d2dadab8a5ca98751ab9581da4dda81fe56151a5e88c66d60eec950564a1582`
- `lib/arm64-v8a/libappexec.so` is the bundled ksud (re-stripped by AGP)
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
