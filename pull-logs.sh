#!/usr/bin/env bash
# Pull SamTimer diagnostics from a connected device into ./logs/.
# Run this on the machine that has adb access to the phone.
#
# Usage:
#   ./pull-logs.sh [output-dir]
#
# Default output is samtimer/logs/.  Keep the directory untracked (and never
# gitignored); share the logs out-of-band for remote analysis and delete them
# from the working tree afterwards.  Set ANDROID_SERIAL if more than one
# device is attached.
#
# Diagnostics are shell-owned (uid 2000) under a 0700 directory with 0600
# files and 0700 generated scripts, so adb shell can read them directly while
# app UIDs cannot traverse or read them.  No `su`/`chmod` helper is required.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SER=""
[ -n "${ANDROID_SERIAL:-}" ] && SER="-s $ANDROID_SERIAL"
REMOTE=/data/local/tmp/samtimer
OUT=${1:-${OUT:-$HERE/logs}}

die() { echo "error: $*" >&2; exit 1; }

command -v adb >/dev/null 2>&1 || die "adb not found in PATH"
mkdir -p "$OUT" || die "cannot create output dir: $OUT"
adb $SER wait-for-device || die "no adb device"

echo "[*] pulling $REMOTE from device -> $OUT"

{
	echo "== collected (UTC) =="
	date -u +"%Y-%m-%dT%H:%M:%SZ"
	echo "== device =="
	adb $SER shell 'getprop ro.product.device; getprop ro.build.fingerprint; getprop ro.build.version.incremental; getprop ro.boot.slot_suffix' 2>&1
	echo "== kernel / selinux / panic_on_warn =="
	adb $SER shell 'uname -a; echo -n "enforce="; cat /sys/fs/selinux/enforce 2>&1; echo; echo -n "panic_on_warn="; cat /proc/sys/kernel/panic_on_warn 2>&1; echo' 2>&1
	echo "== /system/bin/logcat =="
	adb $SER shell 'ls -l /system/bin/logcat 2>&1; grep " /system/bin/logcat " /proc/self/mountinfo 2>&1' 2>&1
	echo "== /proc/modules =="
	adb $SER shell 'cat /proc/modules 2>&1' 2>&1
	echo "== manager/adiraku packages =="
	adb $SER shell 'pm list packages -U 2>&1 | grep -E "ghfdwt|unthenamed|rifsxd|qgocah|gksglg|idaraku"' 2>&1
} | tr -d '\r' > "$OUT/device-info.txt"

adb $SER shell "ls -la $REMOTE 2>&1" | tr -d '\r' > "$OUT/listing.txt"
adb $SER shell "stat -c '%a:%u:%g %n' $REMOTE 2>&1" | tr -d '\r' > "$OUT/remote-perms.txt"

FILES=(
	umh-kdp.log
	lateload_trace.log
	lateload_exit
	dmesg_after_load.log
	dmesg_live.log
	step.log
	cleanup.ok
	enforce_orig
	umh-action.log
	adb_ls.log
	df.log
	tmp_ls.log
	ksud_help.txt
	ksud_latehelp.txt
	ksud_stage_before.txt
	ksud_stage_after.txt
	umh_action.sh
	restore_state.sh
	run_ts
	prev_kmsg.log
	dmesg_root.log
	pstore_list.txt
	uptime.txt
	reset_reason.txt
	app_uid_probe.log
	pm_list_packages_before.txt
	pm_list_packages_after_install.txt
	pm_list_packages_after.txt
	adiraku_pre_state.txt
	adiraku_pre_logcat.log
	adiraku_post_state.txt
	adiraku_post_logcat.log
)

pulled=0
missing=""
for f in "${FILES[@]}"; do
	state=$(adb $SER shell \
		"[ -r $REMOTE/$f ] && echo readable || { [ -e $REMOTE/$f ] && echo denied || echo absent; }" \
		2>/dev/null | tr -d '\r')
	case "$state" in
	readable)
		if adb $SER pull "$REMOTE/$f" "$OUT/$f" >/dev/null 2>&1 && [ -f "$OUT/$f" ]; then
			pulled=$((pulled + 1))
		else
			rm -f "$OUT/$f"
			missing="$missing $f(pull-failed)"
		fi
		;;
	denied)
		missing="$missing $f(permission-denied)"
		;;
	*)
		missing="$missing $f(absent)"
		;;
	esac
done

# The generated stage scripts live in /data/local/tmp, not in $REMOTE.
for f in ksu_stage.sh set_ro_blocks.sh; do
	[ "$(adb $SER shell "[ -r /data/local/tmp/$f ] && echo yes" 2>/dev/null | tr -d '\r')" = yes ] || continue
	adb $SER pull "/data/local/tmp/$f" "$OUT/$f" >/dev/null 2>&1 && pulled=$((pulled + 1)) || true
done

# Per-run archived logs: umh_action.sh rotates previous logs into
# runs/<previous-run-ts>/ before a new run truncates them.
if [ "$(adb $SER shell "[ -d $REMOTE/runs ] && echo yes" 2>/dev/null | tr -d '\r')" = yes ]; then
	rm -rf "$OUT/runs"
	if adb $SER pull "$REMOTE/runs" "$OUT/runs" >/dev/null 2>&1 && [ -d "$OUT/runs" ]; then
		pulled=$((pulled + 1))
	else
		rm -rf "$OUT/runs"
		missing="$missing runs(pull-failed)"
	fi
fi

# Pull any extra regular files present in the remote directory.
extra=$(adb $SER shell "ls -1 $REMOTE 2>/dev/null" | tr -d '\r')
for f in $extra; do
	case " ${FILES[*]} " in *" $f "*) continue ;; esac
	[ "$f" = runs ] && continue
	# Skip directories / weird names.
	case "$f" in */*|.*) continue ;; esac
	[ "$(adb $SER shell "[ -r $REMOTE/$f ] && echo yes" 2>/dev/null | tr -d '\r')" = yes ] || continue
	adb $SER pull "$REMOTE/$f" "$OUT/$f" >/dev/null 2>&1 && pulled=$((pulled + 1)) || true
done

# Best-effort current logs.
adb $SER shell 'dmesg 2>&1 | tail -n 5000' | tr -d '\r' > "$OUT/dmesg_now.log"
adb $SER shell 'cat /proc/last_kmsg 2>&1 | tail -n 5000' | tr -d '\r' > "$OUT/last_kmsg.log"
adb $SER logcat -d -v threadtime -t 5000 2>&1 | tr -d '\r' > "$OUT/logcat_tail.log"
adb $SER shell 'ls -la /sys/fs/pstore 2>&1' | tr -d '\r' > "$OUT/pstore-listing.txt"
for p in console-ramoops console-ramoops-0 pmsg-ramoops-0; do
	tmp="$OUT/pstore-$p.txt"
	if adb $SER shell "cat /sys/fs/pstore/$p 2>/dev/null" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
		:
	else
		rm -f "$tmp"
	fi
done

echo "[*] collected files:"
find "$OUT" -maxdepth 1 -type f -printf '%f\t%s bytes\n' | sort
if [ -d "$OUT/runs" ]; then
	echo "[*] archived runs:"
	find "$OUT/runs" -maxdepth 2 -type f -printf '%P\t%s bytes\n' | sort | head -200
fi
if [ -n "$missing" ]; then
	echo "note: not collected:$missing"
	echo "      absent            = never written (the run stopped before that step)"
	echo "      permission-denied = legacy root-owned log from an old run; the"
	echo "                          updated chain chowns diagnostics back to shell"
	echo "                          (0700 dirs / 0600 files) during cleanup; run a"
	echo "                          fresh chain or fix ownership once from root."
fi
if [ -f "$OUT/prev_kmsg.log" ] && [ -s "$OUT/prev_kmsg.log" ]; then
	echo "note: prev_kmsg.log contains the kernel log of the previous boot"
	echo "      (the crash we are chasing)."
fi
echo "[*] done: $OUT"
