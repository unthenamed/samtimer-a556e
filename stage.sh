#!/system/bin/sh
# SamTimer-a55x: uji gate & jalankan rantai UMH untuk SM-A556E/A556EXXUIEZJ1.
# Pakai:  sh stage.sh [gate|leak|umhread|umhpipe|dump]
# Catatan: alur manual ini memakai workdir /data/local/tmp/samtimer/ (sama dengan
# APK SamTimer/Shizuku), tapi binary dinamai samtimer-bin agar tidak menimpa
# direktori workdir milik app. Jangan jalankan dua rantai bersamaan.
set -u
SER=""
[ -n "${ANDROID_SERIAL:-}" ] && SER="-s $ANDROID_SERIAL"
BIN=/data/local/tmp/samtimer-bin
KSUD=/data/local/tmp/samtimer/ksud
UMH=/data/local/tmp/samtimer
HERE="$(cd "$(dirname "$0")" && pwd)"
APK="$HERE/assets/a556e-manager.apk"
LOGS=${LOGS:-$HERE/logs}
MODE=${1:-gate}

# Old manager package identities from earlier builds; remove them before a
# test so a stale manager cannot expose the install or confuse Adiraku.
OLD_MANAGER_PKGS="com.unthenamed.a55x gksglg.xqqehj.rfznpe qgocah.klayxz.oiujyt com.rifsxd.ksunext"

die() { echo "error: $*" >&2; exit 1; }

adb $SER wait-for-device || die "no adb device"

# Host-side guard: never push/run this chain against another firmware.
# timer.c repeats the check on-device before it touches anything.
TARGET_KERNEL=6.1.162-android14-11
TARGET_FW=A556EXXUIEZJ1
KREL=$(adb $SER shell uname -r 2>/dev/null | tr -d '\r')
FP=$(adb $SER shell getprop ro.build.fingerprint 2>/dev/null | tr -d '\r')
INC=$(adb $SER shell getprop ro.build.version.incremental 2>/dev/null | tr -d '\r')
case "$KREL" in
    *"$TARGET_KERNEL"*) ;;
    *) die "refuse: kernel '$KREL' != '$TARGET_KERNEL'" ;;
esac
case "$FP:$INC" in
    *"$TARGET_FW"*) ;;
    *) die "refuse: firmware '$FP' / '$INC' != '$TARGET_FW'" ;;
esac

mkdir -p "$LOGS" || die "cannot create host log dir $LOGS"

# Keep diagnostics and generated scripts shell-owned and restricted:
# 0700 directory, 0600 files, 0700 scripts.  adb shell is uid 2000, so it can
# manage these; app UIDs (>=10000) cannot traverse or read them.
echo "[*] preparing shell-owned 0700 $UMH"
adb $SER shell "umask 077; rm -f $UMH/ksud $UMH/dump_only $UMH/cleanup.ok $UMH/umh_action.sh $UMH/restore_state.sh /data/local/tmp/ksu_stage.sh /data/local/tmp/set_ro_blocks.sh /data/local/tmp/ksud /data/local/tmp/samtimer-bin 2>/dev/null; mkdir -p $UMH; chmod 700 $UMH 2>/dev/null; true" >/dev/null 2>&1 || true
OWNER=$(adb $SER shell "stat -c %u:%g $UMH" 2>/dev/null | tr -d '\r')
[ "$OWNER" = "2000:2000" ] || die "$UMH is not shell-owned (owner=$OWNER); cannot safely stage"
MODE_OK=$(adb $SER shell "[ -w $UMH ] && [ -x $UMH ] && echo yes" 2>/dev/null | tr -d '\r')
[ "$MODE_OK" = "yes" ] || die "$UMH is not writable/executable by adb shell"

# Single production binary (already stripped via -s flag in Makefile)
adb $SER push "$HERE/samtimer" "$BIN" >/dev/null || die "push samtimer failed"
adb $SER push "$HERE/assets/ksud" "$KSUD" >/dev/null || die "push ksud failed"
adb $SER shell "chmod 700 $BIN $KSUD" || die "chmod staged binaries failed"
echo "[*] pushed $(adb $SER shell ls -l $BIN | tr -d '\r')"

# Remove stale old manager packages, then snapshot the installed package list.
for pkg in $OLD_MANAGER_PKGS; do
    if adb $SER shell "pm path $pkg >/dev/null 2>&1" >/dev/null 2>&1; then
        echo "[*] removing stale manager package: $pkg"
        adb $SER shell "pm uninstall --user 0 $pkg" >/dev/null 2>&1 || \
            adb $SER shell "pm uninstall $pkg" >/dev/null 2>&1 || true
        if adb $SER shell "pm path $pkg >/dev/null 2>&1" >/dev/null 2>&1; then
            echo "[!] warning: package still present: $pkg"
        fi
    fi
done

pm_snapshot() {
    tag=$1
    adb $SER shell "umask 077; pm list packages -U > $UMH/pm_list_packages_${tag}.txt 2>&1" || true
    adb $SER pull "$UMH/pm_list_packages_${tag}.txt" "$LOGS/pm_list_packages_${tag}.txt" >/dev/null 2>&1 || true
}
pm_snapshot before

# Manager dipasang sebelum rantai supaya KernelSU langsung mengenalinya saat
# module dimuat (paket/label dari scripts/a556e-spoof.env: ghfdwt.iiitmu.iyvczp
# / Updates).
if [ -f "$APK" ]; then
    adb $SER install -r "$APK" 2>&1 | tail -2
fi
pm_snapshot after_install

# Capture Adiraku's real launch + force-stop logcat into the restricted device
# dir (and a host copy under logs/).  The tag distinguishes baseline/after-root.
capture_adiraku() {
    tag=$1
    adb $SER shell "umask 077; am force-stop id.co.adiraku.idaraku >/dev/null 2>&1; logcat -c >/dev/null 2>&1; true" || true
    adb $SER shell "umask 077; monkey -p id.co.adiraku.idaraku -c android.intent.category.LAUNCHER 1" >/dev/null 2>&1 || \
        adb $SER shell "umask 077; am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p id.co.adiraku.idaraku" >/dev/null 2>&1 || true
    sleep 4
    adb $SER shell "umask 077; { echo '== adiraku $tag state =='; date -u +%Y-%m-%dT%H:%M:%SZ; echo -n 'pid_before_stop='; pidof id.co.adiraku.idaraku 2>/dev/null || true; echo; echo -n 'force_stop_rc='; am force-stop id.co.adiraku.idaraku; echo \$?; sleep 1; echo -n 'pid_after_stop='; pidof id.co.adiraku.idaraku 2>/dev/null || true; echo; } > $UMH/adiraku_${tag}_state.txt 2>&1" || true
    sleep 1
    adb $SER shell "umask 077; logcat -d -v threadtime > $UMH/adiraku_${tag}_logcat.log; logcat -c" || true
    adb $SER pull "$UMH/adiraku_${tag}_state.txt" "$LOGS/adiraku_${tag}_state.txt" >/dev/null 2>&1 || true
    adb $SER pull "$UMH/adiraku_${tag}_logcat.log" "$LOGS/adiraku_${tag}_logcat.log" >/dev/null 2>&1 || true
}

case "$MODE" in
dump)
    # Get root via the same chain, but stop before loading kernelsu: saves
    # /proc/last_kmsg + pstore from the PREVIOUS crash so it can be pulled
    # without risking another reboot.
    if ! adb $SER shell "umask 077; touch $UMH/dump_only"; then
        echo "[!] cannot create $UMH/dump_only (dir not writable by shell)" >&2
        exit 1
    fi
    echo "[*] dump-only: saving previous boot kernel log; kernelsu NOT loaded"
    timeout 300 adb $SER shell "$BIN umhpipe" 2>&1 | tee /tmp/samtimer-dump.log | tail -60
    adb $SER shell "rm -f $UMH/dump_only" || true
    echo "[*] log: /tmp/samtimer-dump.log"
    echo "[*] now run ./pull-logs.sh; keep samtimer/logs/ untracked and remove after analysis"
    ;;
gate)
    echo "== mode ids (page event discovery) =="
    timeout 120 adb $SER shell "$BIN ids" 2>&1 | tail -20
    echo "== tracefs gate =="
    adb $SER shell 'ls -l /sys/kernel/tracing/events/kmem/rss_stat/trigger 2>&1; echo x > /sys/kernel/tracing/events/kmem/rss_stat/trigger 2>&1; echo write_rc=$?'
    ;;
leak)
    timeout 180 adb $SER shell "$BIN leak" 2>&1 | tail -30
    ;;
umhread)
    timeout 240 adb $SER shell "$BIN umhread" 2>&1 | tail -60
    ;;
umhpipe|umh)
    # Baseline Adiraku launch/force-stop before root is loaded.
    capture_adiraku pre

    # A real run must load KSU even if an earlier dump left its marker behind.
    adb $SER shell "rm -f $UMH/dump_only" || true
    timeout 300 adb $SER shell "$BIN umhpipe" 2>&1 | tee /tmp/samtimer-umhpipe.log | tail -80
    echo "[*] log: /tmp/samtimer-umhpipe.log"

    # Live Adiraku launch/force-stop while the temporary root is active, plus
    # the app-UID visibility probe written by the stage script.
    capture_adiraku post
    pm_snapshot after
    echo "[*] app-UID visibility probe (from device):"
    adb $SER shell "cat $UMH/app_uid_probe.log 2>/dev/null" | tr -d '\r' | sed 's/^/    /'
    adb $SER pull "$UMH/app_uid_probe.log" "$LOGS/app_uid_probe.log" >/dev/null 2>&1 || true
    echo "[*] host snapshots/logs in $LOGS"
    # kernelsu.ko + susfs_guard_lkm.ko dimuat oleh ksud late-load (assets
    # sudah tertanam di ksud), jadi tidak ada langkah tambahan di sini.
    ;;
*)
    echo "pakai: $0 [gate|leak|umhread|umhpipe|dump]"
    ;;
esac
