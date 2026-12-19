#!/system/bin/sh
partitions="boot dtbo init_boot vendor_boot vbmeta vbmeta_system"
partitions="${partitions} super bootloader ldfw tzsw tz uh"
count=0
mounted() { grep -q "/dev/block/by-name/$1" /proc/mounts 2>/dev/null; }
for p in ${partitions}; do
  mounted "$p" || mounted "${p}_a" || mounted "${p}_b" && continue
  [ -e "/dev/block/by-name/${p}" ] && blockdev --setro "/dev/block/by-name/${p}" 2>/dev/null && count=$((count+1))
  [ -e "/dev/block/by-name/${p}_a" ] && blockdev --setro "/dev/block/by-name/${p}_a" 2>/dev/null && count=$((count+1))
  [ -e "/dev/block/by-name/${p}_b" ] && blockdev --setro "/dev/block/by-name/${p}_b" 2>/dev/null && count=$((count+1))
done
echo ${count}
