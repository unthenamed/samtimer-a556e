#!/system/bin/sh
umask 022
exec >/data/local/tmp/samtimer/umh-kdp.log 2>&1
echo "[umh] start uid=$(id -u) ctx=$(cat /proc/self/attr/current 2>/dev/null) enf=$(getenforce 2>/dev/null)"
: > /data/local/tmp/samtimer/umh-action.log
echo -n u:r:init:s0 > /proc/self/attr/current 2>/dev/null
unshare -m sh -c '
  mount --bind /data/local/tmp/samtimer/ksud /system/bin/logcat || { echo mount_failed; exit 11; }
  echo "[umh] bind mounted kdp"
  /system/bin/logcat --version
  exec sh /data/local/tmp/ksu_stage.sh
'
echo "[umh] outer rc=$?"
