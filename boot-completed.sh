#!/system/bin/sh
# ACTION_BOOT_COMPLETED 之后执行：framework(settings/dumpsys) 可用。
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
echo 0 > "$RUNDIR/boot_count" 2>/dev/null

[ -f "$RUNDIR/disabled" ] && exit 0
[ -f "$MODDIR/disable" ] && exit 0

CTL="$MODDIR/bin/ctl.sh"
[ -f "$CTL" ] || exit 0

sh "$CTL" settings >/dev/null 2>&1
sh "$CTL" daemon-start >/dev/null 2>&1
sh "$CTL" refresh >/dev/null 2>&1
exit 0
