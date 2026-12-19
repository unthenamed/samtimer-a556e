#!/system/bin/sh
umask 022
UMH=/data/local/tmp/samtimer
echo "[ksu] begin uid=$(id -u) enf=$(getenforce) orig=$(cat $UMH/enforce_orig 2>/dev/null)"
echo "[ksu] ctx=$(cat /proc/self/attr/current 2>/dev/null)"
echo "[ksu] ts=$(date +%Y%m%d-%H%M%S 2>/dev/null) uptime=$(cat /proc/uptime 2>/dev/null)"
mark() { echo "[step] $(date +%H:%M:%S) $*" >> $UMH/step.log; sync; }
SAMPLER=
FINALIZED=0
. $UMH/restore_state.sh
finish() {
  restore_state
  if [ "$FINALIZED" = 0 ]; then
    echo refused > $UMH/cleanup.ok 2>/dev/null
    FINALIZED=1
  fi
}
trap finish EXIT
trap 'restore_state; exit 130' HUP INT TERM
save_prev() {
  for s in /proc/last_kmsg; do
    [ -r "$s" ] || continue
    cat "$s" > $UMH/prev_kmsg.log 2>/dev/null
  done
  if [ -d /sys/fs/pstore ]; then
    ls -la /sys/fs/pstore > $UMH/pstore_list.txt 2>&1
    for s in /sys/fs/pstore/*; do
      [ -f "$s" ] || continue
      cat "$s" > "$UMH/prev_pstore_${s##*/}.log" 2>/dev/null
    done
  fi
  cat /proc/uptime > $UMH/uptime.txt 2>/dev/null
  cat /proc/reset_reason > $UMH/reset_reason.txt 2>/dev/null
  sync
  chmod 644 $UMH/prev_* $UMH/pstore_list.txt $UMH/uptime.txt $UMH/reset_reason.txt 2>/dev/null
  echo "[ksu] saved previous boot log: $(ls $UMH/prev_* 2>/dev/null | tr '\n' ' ')"
}
save_prev
if [ -e $UMH/dump_only ]; then
  echo '[ksu] dump_only: previous boot log saved, KSU not loaded'
  dmesg > $UMH/dmesg_root.log 2>&1
  chmod 644 $UMH/dmesg_root.log 2>/dev/null
  mark dump_only
  restore_state
  FINALIZED=1
  echo done > $UMH/cleanup.ok
  echo "[ksu] enf=$(getenforce) panic_on_warn=$(cat /proc/sys/kernel/panic_on_warn 2>/dev/null)"
  exit 0
fi
echo pending > $UMH/cleanup.ok
rm -f $UMH/lateload_trace.log $UMH/lateload_exit
PF=/data/user_de/0/com.timer.a55x/shared_prefs/settings.xml
[ -r "$PF" ] || PF=/data/user/0/com.timer.a55x/shared_prefs/settings.xml
[ -r "$PF" ] || PF=/data/user/0/com.roottimer.app/shared_prefs/roottimer_prefs.xml
if [ -r "$PF" ] && grep -q 'safe_mode' "$PF" 2>/dev/null; then
  if grep -q '<boolean name="safe_mode" value="true"' "$PF"; then
    STATE=/data/adb/.samtimer-disabled-modules
    touch "$STATE" 2>/dev/null
    if [ -d /data/adb/modules ]; then
      for d in /data/adb/modules/*/; do
        id=${d%/}; id=${id##*/}
        [ "$id" = kernelsu ] && continue
        [ -e "${d}disable" ] && continue
        touch "${d}disable" 2>/dev/null || continue
        echo "$id" >> "$STATE" || { rm -f "${d}disable"; continue; }
        echo "[safe] module disabled: $id"
      done
    fi
    for s in post-fs-data.d service.d; do
      [ -d "/data/adb/$s" ] || continue
      [ -e "/data/adb/$s.disabled-by-samtimer" ] && continue
      mv "/data/adb/$s" "/data/adb/$s.disabled-by-samtimer" && echo "[safe] $s parked"
    done
    echo '[safe] modules + script dirs blocked'
  elif grep -q '<boolean name="safe_mode"' "$PF"; then
    STATE=/data/adb/.samtimer-disabled-modules
    if [ -f "$STATE" ]; then
      while IFS= read -r id; do
        [ -n "$id" ] || continue
        rm -f "/data/adb/modules/$id/disable"
      done < "$STATE"
      rm -f "$STATE"
    fi
    for s in post-fs-data.d service.d; do
      [ -d "/data/adb/$s.disabled-by-samtimer" ] || continue
      if [ -d "/data/adb/$s" ]; then
        cp -r "/data/adb/$s.disabled-by-samtimer/." "/data/adb/$s/"
        rm -rf "/data/adb/$s.disabled-by-samtimer"
      else
        mv "/data/adb/$s.disabled-by-samtimer" "/data/adb/$s"
      fi
      echo "[safe] $s restored"
    done
    echo '[safe] modules + script dirs restored'
  fi
fi
sync 2>/dev/null
KSUD=$UMH/ksud
[ -x "$KSUD" ] || KSUD=/data/local/tmp/ksud
if [ ! -x "$KSUD" ]; then echo '[ksu] ksud missing'; exit 1; fi
echo "[ksu] ksud=$KSUD size=$(stat -c %s "$KSUD" 2>/dev/null)"
KSU_PKG=gksglg.xqqehj.rfznpe
if [ ! -d /data/data/$KSU_PKG ]; then KSU_PKG=com.rifsxd.ksunext; fi
if [ ! -d /data/data/$KSU_PKG ]; then
  for P in $(pm list packages --user 0 2>/dev/null | sed 's/^package://'); do
    D=$(ls -d /data/app/*/$P-* 2>/dev/null | head -1)
    [ -n "$D" ] || continue
    if [ -e "$D/lib/arm64/libksud.so" ]; then KSU_PKG=$P; break; fi
  done
fi
echo "[ksu] pkg=$KSU_PKG"
mark pkg=$KSU_PKG
mkdir -p /data/adb/modules
cd /data/local/tmp || exit 9
ls -la /data/adb > $UMH/adb_ls.log 2>&1
touch /data/adb/.samtimer-probe 2>/dev/null && echo '[ksu] adb-write-ok' || echo '[ksu] adb-write-FAIL'
/system/bin/logcat --help > $UMH/ksud_help.txt 2>&1
/system/bin/logcat late-load --help > $UMH/ksud_latehelp.txt 2>&1
# ksud stage_daemon() runs before daemonize and atomically replaces
# /data/adb/ksud via /data/adb/ksud.stage; nothing is pre-staged here.
ls -la /data/adb/ksud /data/adb/ksud.stage > $UMH/ksud_stage_before.txt 2>&1
ls -la /data/adb >> $UMH/adb_ls.log 2>&1
df /data/local/tmp /data/adb > $UMH/df.log 2>&1
mount | grep -E ' /data' >> $UMH/df.log 2>&1
ls -la /data/local/tmp > $UMH/tmp_ls.log 2>&1
mark stage_cp
i=0; while [ $i -lt 300 ]; do dmesg 2>/dev/null | tail -n 1500 > $UMH/dmesg_live.log; sync; i=$((i+1)); sleep 0.3; done &
SAMPLER=$!
mark late_load_start
V=$(/system/bin/logcat --version 2>/dev/null | head -1)
case "$V" in *ksud*|*kernelsu*) echo "[ksu] version=$V" ;; esac
ksu_live() { grep -q '^kernelsu [^ ]* [^ ]* [^ ]* Live' /proc/modules 2>/dev/null; }
LIVE=no
i=0
while [ $i -lt 10 ]; do
  if ksu_live; then LIVE=yes; break; fi
  i=$((i+1)); sleep 0.1
done
echo "[ksu] live_initial=$LIVE"
if [ "$LIVE" = yes ]; then
  echo '[ksu] already_live'
  mark already_live
  RC=0
else
  if /system/bin/logcat --version 2>/dev/null | grep -qiE 'ksud|kernelsu'; then
    echo '[ksu] bind mount active, exec via logcat path'
    ( RUST_LOG=trace RUST_BACKTRACE=full /system/bin/logcat late-load --package-name "$KSU_PKG" 2>&1; echo $? > $UMH/lateload_exit ) | tee $UMH/lateload_trace.log
    RC=$(cat $UMH/lateload_exit 2>/dev/null)
    [ -n "$RC" ] || RC=1
  else
    echo '[ksu] no bind mount; direct exec (KDP may kill)'
    RUST_LOG=trace RUST_BACKTRACE=full "$KSUD" late-load --package-name "$KSU_PKG" > $UMH/lateload_trace.log 2>&1
    RC=$?
    echo "$RC" > $UMH/lateload_exit
  fi
fi
mark late_load_done rc=$RC
echo "[ksu] late-load rc=$RC"
i=0
while [ $i -lt 600 ]; do
  if ksu_live; then break; fi
  i=$((i+1)); sleep 0.1
done
if ksu_live; then echo '[ksu] module live'; else echo '[ksu] module NOT live'; fi
grep '^kernelsu ' /proc/modules 2>/dev/null | head -1
mark module_live
ls -la /data/adb/ksud /data/adb/ksud.stage > $UMH/ksud_stage_after.txt 2>&1
if [ -f /data/adb/ksud ] && cmp -s "$KSUD" /data/adb/ksud 2>/dev/null; then
  echo '[ksu] /data/adb/ksud matches bundled ksud'
fi
echo '[ksu] cleanup: forged-cred sweep'
for p in $(pidof ksud 2>/dev/null); do
  C=$(cat /proc/$p/attr/current 2>/dev/null)
  echo "[ksu] ksud pid=$p ctx=$C"
  case "$C" in kernel)
    kill -9 $p 2>/dev/null ;;
  esac
done
sleep 1
BAD=0
for p in $(pidof ksud 2>/dev/null); do
  C=$(cat /proc/$p/attr/current 2>/dev/null)
  echo "[ksu] survivor pid=$p ctx=$C"
  case "$C" in kernel) BAD=1 ;; esac
done
if [ $BAD = 0 ]; then echo '[ksu] no forged-cred holders'; else echo '[ksu] WARN: forged-cred holder remains'; fi
echo "[ksu] enforce=$(cat /sys/fs/selinux/enforce 2>/dev/null)"
echo 1 > /proc/sys/kernel/panic_on_warn 2>/dev/null
echo "[ksu] panic_on_warn=$(cat /proc/sys/kernel/panic_on_warn 2>/dev/null)"
dmesg | tail -n 4000 > $UMH/dmesg_after_load.log 2>&1
chmod 644 $UMH/*.log $UMH/*.txt $UMH/cleanup.ok 2>/dev/null
echo "[ksu] dmesg hazards=$(dmesg | grep -aciE 'Oops|BUG:|Unable to handle')"
if ksu_live; then
  mark setro_start
  RO=$(sh /data/local/tmp/set_ro_blocks.sh 2>/dev/null)
  echo "[ro] read-only partitions=$RO"
  mark setro_done
fi
if [ -n "$SAMPLER" ]; then kill "$SAMPLER" 2>/dev/null; SAMPLER=; fi
mark cleanup bad=$BAD
restore_state
echo "[ksu] restored enforce=$(cat /sys/fs/selinux/enforce 2>/dev/null) panic_on_warn=$(cat /proc/sys/kernel/panic_on_warn 2>/dev/null)"
if [ $BAD = 0 ]; then
  echo done > $UMH/cleanup.ok
else
  echo refused > $UMH/cleanup.ok
fi
FINALIZED=1
