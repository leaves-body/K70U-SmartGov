#!/system/bin/sh
# KernelSU / Magisk 卸载时执行：停守护 + 全量还原
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
CTL="$MODDIR/bin/ctl.sh"

if [ -f "$CTL" ]; then
  sh "$CTL" daemon-stop >/dev/null 2>&1
  sh "$CTL" restore >/dev/null 2>&1
else
  # 模块目录已部分删除时的兜底：直接按备份文件还原（保护充电节点与 PPM）
  [ -f "$RUNDIR/backup.tsv" ] && while IFS='|' read -r n v; do
    [ -n "$n" ] && [ -f "$n" ] || continue
    case "$n" in
      */input_suspend) printf '0\n' > "$n" 2>/dev/null ;;
      */charging_enabled|*/en_power_path) printf '1\n' > "$n" 2>/dev/null ;;
      *) printf '%s\n' "$v" > "$n" 2>/dev/null ;;
    esac
  done < "$RUNDIR/backup.tsv"
  if [ -f /proc/ppm/policy/hard_userlimit_max_cpu_freq ]; then
    for _idx in 0 1 2; do
      printf '%s -1\n' "$_idx" > /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
    done
  fi
  [ -f "$RUNDIR/settings.bak" ] && while IFS='|' read -r key v; do
    ns=${key%%:*}
    k=${key#*:}
    if [ "$v" = "null" ]; then
      settings delete "$ns" "$k" >/dev/null 2>&1
    else
      settings put "$ns" "$k" "$v" >/dev/null 2>&1
    fi
  done < "$RUNDIR/settings.bak"
fi

rm -f "$RUNDIR/backup.tsv" "$RUNDIR/settings.bak" "$RUNDIR/scened.pid" \
      "$RUNDIR/disabled" "$RUNDIR/boot_count" "$RUNDIR/refresh.stamp" \
      "$RUNDIR/gpu.state" "$RUNDIR/bypass.state" "$RUNDIR/ppm.saved" 2>/dev/null
echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] 已还原全部改动" >> "$RUNDIR/log/module.log" 2>/dev/null
exit 0
