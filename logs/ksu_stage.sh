#!/system/bin/sh
umask 022
echo "[ksu] begin uid=$(id -u) enf=$(getenforce)"
echo "[ksu] ctx=$(cat /proc/self/attr/current 2>/dev/null)"
mark() { echo "[step] $(date +%H:%M:%S) $*" >> /data/local/tmp/samtimer/step.log; sync; }
save_prev() {
  for s in /proc/last_kmsg; do
    [ -r "$s" ] || continue
    cat "$s" > /data/local/tmp/samtimer/prev_kmsg.log 2>/dev/null
  done
  if [ -d /sys/fs/pstore ]; then
    ls -la /sys/fs/pstore > /data/local/tmp/samtimer/pstore_list.txt 2>&1
    for s in /sys/fs/pstore/*; do
      [ -f "$s" ] || continue
      cat "$s" > "/data/local/tmp/samtimer/prev_pstore_${s##*/}.log" 2>/dev/null
    done
  fi
  cat /proc/uptime > /data/local/tmp/samtimer/uptime.txt 2>/dev/null
  cat /proc/reset_reason > /data/local/tmp/samtimer/reset_reason.txt 2>/dev/null
  sync
  chmod 644 /data/local/tmp/samtimer/prev_* /data/local/tmp/samtimer/pstore_list.txt /data/local/tmp/samtimer/uptime.txt /data/local/tmp/samtimer/reset_reason.txt 2>/dev/null
  echo "[ksu] saved previous boot log: $(ls /data/local/tmp/samtimer/prev_* 2>/dev/null | tr '\n' ' ')"
}
save_prev
echo pending > /data/local/tmp/samtimer/cleanup.ok
restore_state() { if ! grep -q '^kernelsu ' /proc/modules 2>/dev/null; then echo 1 > /sys/fs/selinux/enforce 2>/dev/null; fi; echo 1 > /proc/sys/kernel/panic_on_warn 2>/dev/null; }
trap restore_state EXIT
trap 'restore_state; exit 130' HUP INT TERM
if [ -e /data/local/tmp/samtimer/dump_only ]; then
  echo '[ksu] dump_only: previous boot log saved, KSU not loaded'
  dmesg > /data/local/tmp/samtimer/dmesg_root.log 2>&1
  chmod 644 /data/local/tmp/samtimer/dmesg_root.log 2>/dev/null
  mark dump_only
  echo done > /data/local/tmp/samtimer/cleanup.ok
  exit 0
fi
rm -f /data/local/tmp/samtimer/lateload_trace.log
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
KSUD=/data/local/tmp/samtimer/ksud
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
ls -la /data/adb > /data/local/tmp/samtimer/adb_ls.log 2>&1
touch /data/adb/.samtimer-probe 2>/dev/null && echo '[ksu] adb-write-ok' || echo '[ksu] adb-write-FAIL'
/system/bin/logcat --help > /data/local/tmp/samtimer/ksud_help.txt 2>&1
/system/bin/logcat late-load --help > /data/local/tmp/samtimer/ksud_latehelp.txt 2>&1
cp "$KSUD" /data/local/tmp/.ksud-stage && chmod 755 /data/local/tmp/.ksud-stage && echo '[ksu] stage cp ok' || echo '[ksu] stage cp FAIL'
ls -la /data/adb >> /data/local/tmp/samtimer/adb_ls.log 2>&1
df /data/local/tmp /data/adb > /data/local/tmp/samtimer/df.log 2>&1
mount | grep -E ' /data' >> /data/local/tmp/samtimer/df.log 2>&1
ls -la /data/local/tmp > /data/local/tmp/samtimer/tmp_ls.log 2>&1
mark stage_cp
i=0; while [ $i -lt 300 ]; do dmesg 2>/dev/null | tail -n 1500 > /data/local/tmp/samtimer/dmesg_live.log; sync; i=$((i+1)); sleep 0.3; done &
SAMPLER=$!
mark late_load_start
V=$(/system/bin/logcat --version 2>/dev/null | head -1)
case "$V" in *ksud*|*kernelsu*) echo "[ksu] version=$V" ;; esac
live() { sleep 1; grep -qi kernelsu /proc/modules 2>/dev/null && echo yes || echo no; }
LIVE=$(live)
echo "[ksu] live_initial=$LIVE"
if [ "$LIVE" = yes ]; then
  echo '[ksu] already_live'
  echo "[ksu] enforce=$(cat /sys/fs/selinux/enforce 2>/dev/null)"
  echo done > /data/local/tmp/samtimer/cleanup.ok
  exit 0
fi
if /system/bin/logcat --version 2>/dev/null | grep -qiE 'ksud|kernelsu'; then
  echo '[ksu] bind mount active, exec via logcat path'
  RUST_LOG=trace RUST_BACKTRACE=full /system/bin/logcat late-load --package-name $KSU_PKG 2>&1 | tee /data/local/tmp/samtimer/lateload_trace.log
  RC=$?
else
  echo '[ksu] no bind mount; direct exec (KDP may kill)'
  "$KSUD" late-load --package-name $KSU_PKG
  RC=$?
fi
mark late_load_done rc=$RC
echo "[ksu] late-load rc=$RC"
i=0
while [ $i -lt 50 ]; do
  grep -q '^kernelsu ' /proc/modules && grep -q '^live$' /sys/module/kernelsu/initstate 2>/dev/null && break
  i=$((i+1)); sleep 0.1
done
if grep -q '^live$' /sys/module/kernelsu/initstate 2>/dev/null; then echo '[ksu] module live'; else echo '[ksu] module NOT live'; fi
mark module_live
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
dmesg | tail -n 4000 > /data/local/tmp/samtimer/dmesg_after_load.log 2>&1
chmod 644 /data/local/tmp/samtimer/*.log /data/local/tmp/samtimer/*.txt /data/local/tmp/samtimer/cleanup.ok 2>/dev/null
echo "[ksu] dmesg hazards=$(dmesg | grep -aciE 'Oops|BUG:|Unable to handle')"
echo "[ksu] enf=$(getenforce)"
if grep -q '^live$' /sys/module/kernelsu/initstate 2>/dev/null; then mark setro_start; RO=$(sh /data/local/tmp/set_ro_blocks.sh 2>/dev/null); echo "[ro] read-only partitions=$RO"; mark setro_done; fi
kill $SAMPLER 2>/dev/null
mark cleanup bad=$BAD
if [ $BAD = 0 ]; then echo done > /data/local/tmp/samtimer/cleanup.ok; else echo refused > /data/local/tmp/samtimer/cleanup.ok; fi
