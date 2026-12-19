#!/system/bin/sh
umask 022
UMH=/data/local/tmp/samtimer
# Archive the previous run's logs before anything below truncates them.
TS=$(date +%Y%m%d-%H%M%S 2>/dev/null)
[ -n "$TS" ] || TS=unknown
PREV=$(cat "$UMH/run_ts" 2>/dev/null)
[ -n "$PREV" ] || PREV=$TS
RUN="$UMH/runs/$PREV"
mkdir -p "$RUN" 2>/dev/null
copied=0
for f in umh-kdp.log lateload_trace.log lateload_exit dmesg_live.log \
         dmesg_root.log dmesg_after_load.log step.log cleanup.ok \
         umh-action.log adb_ls.log df.log tmp_ls.log \
         ksud_help.txt ksud_latehelp.txt ksud_stage_before.txt \
         ksud_stage_after.txt reset_reason.txt uptime.txt \
         prev_kmsg.log pstore_list.txt; do
  if [ -f "$UMH/$f" ]; then
    cp -f "$UMH/$f" "$RUN/$f" 2>/dev/null && copied=$((copied + 1))
  fi
done
for p in "$UMH"/prev_pstore_*.log; do
  [ -f "$p" ] || continue
  cp -f "$p" "$RUN/${p##*/}" 2>/dev/null && copied=$((copied + 1))
done
if [ "$copied" -gt 0 ]; then
  chmod 755 "$UMH/runs" "$RUN" 2>/dev/null
  chmod 644 "$RUN"/* 2>/dev/null
  ls -1dt "$UMH"/runs/* 2>/dev/null | tail -n +9 | while IFS= read -r d; do
    [ "$d" = "$RUN" ] && continue
    rm -rf "$d" 2>/dev/null
  done
else
  rmdir "$RUN" 2>/dev/null
fi
: > "$UMH/step.log"
echo "$TS" > "$UMH/run_ts"
chmod 644 "$UMH/run_ts" 2>/dev/null
exec >"$UMH/umh-kdp.log" 2>&1
echo "[umh] run=$TS prev_archive=$PREV files=$copied"
SAMPLER=
. "$UMH/restore_state.sh"
trap restore_state EXIT
trap 'restore_state; exit 130' HUP INT TERM
echo "[umh] start uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null) enf=$(getenforce 2>/dev/null)"
: > "$UMH/umh-action.log"
if grep -q ' /system/bin/logcat ' /proc/self/mountinfo 2>/dev/null; then
  echo '[umh] clearing stale /system/bin/logcat bind mount'
  umount /system/bin/logcat 2>&1 || umount -l /system/bin/logcat 2>&1
fi
echo -n u:r:init:s0 > /proc/self/attr/current 2>/dev/null
unshare -m sh -c '
  mount -o rprivate none / 2>&1 || echo "[umh] mount rprivate failed"
  if grep -q " shared:" /proc/self/mountinfo 2>/dev/null; then
    echo "[umh] refuse: mount namespace still shared"
    grep " shared:" /proc/self/mountinfo 2>/dev/null | head -3
    exit 12
  fi
  echo "[umh] mount namespace private"
  mount --bind /data/local/tmp/samtimer/ksud /system/bin/logcat || { echo mount_failed; exit 11; }
  echo "[umh] bind mounted kdp"
  /system/bin/logcat --version
  exec sh /data/local/tmp/ksu_stage.sh
'
rc=$?
echo "[umh] outer rc=$rc"
if [ "$rc" -ne 0 ]; then
  if ! grep -qE '^(done|refused)' "$UMH/cleanup.ok" 2>/dev/null; then
    restore_state
    echo refused > "$UMH/cleanup.ok" 2>/dev/null
  fi
fi
