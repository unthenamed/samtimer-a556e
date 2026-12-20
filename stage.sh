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

adb $SER wait-for-device

# Host-side guard: never push/run this chain against another firmware.
# timer.c repeats the check on-device before it touches anything.
TARGET_KERNEL=6.1.162-android14-11
TARGET_FW=A556EXXUIEZJ1
KREL=$(adb $SER shell uname -r 2>/dev/null | tr -d '\r')
FP=$(adb $SER shell getprop ro.build.fingerprint 2>/dev/null | tr -d '\r')
INC=$(adb $SER shell getprop ro.build.version.incremental 2>/dev/null | tr -d '\r')
case "$KREL" in
    *"$TARGET_KERNEL"*) ;;
    *) echo "[!] refuse: kernel '$KREL' != '$TARGET_KERNEL'" >&2; exit 1 ;;
esac
case "$FP:$INC" in
    *"$TARGET_FW"*) ;;
    *) echo "[!] refuse: firmware '$FP' / '$INC' != '$TARGET_FW'" >&2; exit 1 ;;
esac

adb $SER shell "mkdir -p $UMH; chmod 755 $UMH"
# Single production binary (already stripped via -s flag in Makefile)
adb $SER push "$HERE/samtimer" "$BIN" >/dev/null
adb $SER push "$HERE/assets/ksud" "$KSUD" >/dev/null
adb $SER shell "chmod 755 $BIN $KSUD"
echo "[*] pushed $(adb $SER shell ls -l $BIN | tr -d '\r')"
# Manager dipasang sebelum rantai supaya KernelSU langsung mengenalinya saat
# module dimuat (paket acak dari scripts/a556e-spoof.env, label "Permission").
if [ -f "$APK" ]; then
    adb $SER install -r "$APK" 2>&1 | tail -2
fi

case "${1:-gate}" in
dump)
    # Get root via the same chain, but stop before loading kernelsu: saves
    # /proc/last_kmsg + pstore from the PREVIOUS crash so it can be pulled
    # without risking another reboot.
    if ! adb $SER shell "touch $UMH/dump_only"; then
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
umhpipe)
    # A real run must load KSU even if an earlier dump left its marker behind.
    adb $SER shell "rm -f $UMH/dump_only" || true
    timeout 300 adb $SER shell "$BIN umhpipe" 2>&1 | tee /tmp/samtimer-umhpipe.log | tail -80
    echo "[*] log: /tmp/samtimer-umhpipe.log"
    # kernelsu.ko + susfs_guard_lkm.ko dimuat oleh ksud late-load (assets
    # sudah tertanam di ksud), jadi tidak ada langkah tambahan di sini.
    ;;
*)
    echo "pakai: $0 [gate|leak|umhread|umhpipe|dump]"
    ;;
esac
