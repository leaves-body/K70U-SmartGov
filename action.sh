#!/system/bin/sh
# KernelSU Manager -> module -> Action 按钮：循环切换档位
MODDIR=${0%/*}
sh "$MODDIR/bin/ctl.sh" cycle
exit 0
