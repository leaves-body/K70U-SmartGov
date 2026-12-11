#!/system/bin/sh
# BLOCKING stage — 正常启动只计数；达到 bootloop 阈值时仅按归属记录安全回滚。
# 内核节点由 service.sh / 守护进程在 late_start 之后再写。
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
mkdir -p "$RUNDIR/log" 2>/dev/null

# 仅当上次实际修改过内核节点（存在 backup.tsv）时才做回滚计数，避免临时 Root 误触发停用
[ -f "$RUNDIR/backup.tsv" ] || exit 0

CNT=$RUNDIR/boot_count
n=0
[ -f "$CNT" ] && n=$(cat "$CNT" 2>/dev/null)
case "$n" in
  ''|*[!0-9]*) n=0 ;;
esac
n=$((n + 1))
echo "$n" > "$CNT" 2>/dev/null

# service.sh 在 late_start 成功时清零。连续 5 次未进入 late_start 才自动停用。
if [ "$n" -ge 5 ]; then
  echo "[$(date '+%m-%d %H:%M:%S')] [guard] 连续 5 次未进入 late_start，自动停用并还原内核参数" >> "$RUNDIR/log/module.log" 2>/dev/null
  touch "$MODDIR/disable" 2>/dev/null
  touch "$RUNDIR/disabled" 2>/dev/null
  # 此阶段 framework 未就绪（不能用 settings），只还原内核节点；
  # settings.bak 保留，开机后 ctl.sh restore 可补还原。
  if [ -f "$RUNDIR/backup.tsv" ]; then
    while IFS='|' read -r node val; do
      [ -n "$node" ] && [ -f "$node" ] || continue
      case "$node" in
        */input_suspend) printf '0\n' > "$node" 2>/dev/null ;;
        */charging_enabled|*/en_power_path) printf '1\n' > "$node" 2>/dev/null ;;
        */scaling_max_freq)
          _pol_dir=${node%/*}
          _pol_id=${_pol_dir##*/}
          _mf="$RUNDIR/mine.cpu_${_pol_id}"
          [ -f "$_mf" ] || continue
          _mine=$(cat "$_mf" 2>/dev/null | tr -d '\r\n')
          _cur=$(cat "$node" 2>/dev/null | tr -d '\r\n')
          case "$_mine:$_cur" in *[!0-9:]*) continue ;; esac
          # 仅当当前值仍严格属于模块时回滚，避免覆盖原厂动态限频。
          [ -n "$_mine" ] && [ "$_cur" = "$_mine" ] || continue
          # v2.1.6 完善（bug #5，与 restore_all 口径统一）：还原目标优先硬件满血
          # cpuinfo_max_freq——快照可能抓到开机/温控瞬时残血值，写回等于替系统
          # 永久限频；满血不可读时才兜底快照值。
          _target=$val
          _hwf="${_pol_dir}/cpuinfo_max_freq"
          _hwv=''
          [ -r "$_hwf" ] && _hwv=$(cat "$_hwf" 2>/dev/null | tr -d '\r\n')
          case "$_hwv" in ''|*[!0-9]*) ;; *) _target=$_hwv ;; esac
          case "$_target" in ''|*[!0-9]*) continue ;; esac
          printf '%s\n' "$_target" > "$node" 2>/dev/null || continue
          _after=$(cat "$node" 2>/dev/null | tr -d '\r\n')
          [ "$_after" = "$_target" ] || echo "guard CPU restore verify failed: $_pol_id" >> "$RUNDIR/log/module.log"
          ;;
        *) printf '%s\n' "$val" > "$node" 2>/dev/null ;;
      esac
    done < "$RUNDIR/backup.tsv"
  fi
  # v2.0.12：保存只读现场快照，便于事后定位（不写任何内核节点）
  {
    echo "=== guard 触发 $(date '+%m-%d %H:%M:%S') boot_count=$n ==="
    echo "--- uptime ---"; cat /proc/uptime 2>/dev/null
    echo "--- dmesg tail ---"; dmesg 2>/dev/null | tail -n 60
    echo "--- ppm hard_userlimit ---"; cat /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
    echo "--- cpufreq ---"
    for _gp in /sys/devices/system/cpu/cpufreq/policy*; do
      [ -d "$_gp" ] || continue
      printf '%s max=%s hw=%s gov=%s\n' "${_gp##*/}" \
        "$(cat "$_gp/scaling_max_freq" 2>/dev/null)" \
        "$(cat "$_gp/cpuinfo_max_freq" 2>/dev/null)" \
        "$(cat "$_gp/scaling_governor" 2>/dev/null)"
    done
    echo "--- module dir ---"; ls -la "$MODDIR" 2>/dev/null
    echo "--- recent module.log ---"; tail -n 40 "$RUNDIR/log/module.log" 2>/dev/null
  } > "$RUNDIR/log/guard-snapshot.log" 2>&1
  echo 0 > "$CNT" 2>/dev/null
fi
exit 0
