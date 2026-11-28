#!/system/bin/sh
# NON-BLOCKING late_start stage.
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
mkdir -p "$RUNDIR/log" 2>/dev/null

# 能走到 late_start 说明内核/开机链路正常 -> 解除回滚引信
echo 0 > "$RUNDIR/boot_count" 2>/dev/null

[ -f "$RUNDIR/disabled" ] && exit 0
[ -f "$MODDIR/disable" ] && exit 0

CTL="$MODDIR/bin/ctl.sh"
[ -f "$CTL" ] || exit 0

# 先落一层安全的均衡基线（部分 sysfs 节点此时才出现，w() 缺失自动跳过）；
# 守护进程内部会等 sys.boot_completed，这里启动是安全的。
sh "$CTL" apply boot >/dev/null 2>&1
sh "$CTL" daemon-start >/dev/null 2>&1
exit 0
