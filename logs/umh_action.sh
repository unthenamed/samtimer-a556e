#!/system/bin/sh
umask 022
exec >/data/local/tmp/samtimer/umh-kdp.log 2>&1
echo "[umh] start uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null) enf=$(getenforce 2>/dev/null)"
: > /data/local/tmp/samtimer/umh-action.log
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
echo "[umh] outer rc=$?"
