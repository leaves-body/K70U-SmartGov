#!/system/bin/sh
# ==========================================================
#  post-fs-data.sh - BLOCKING 阶段（v2.2.2）
#  职责：
#    1) 若模块已停用（用户停用/管理器停用/启动保护停用/待卸载），直接退出；
#    2) 按内核 boot_id 保证同一次开机最多计数一次，并清理上次开机遗留的陈旧锁；
#    3) 连续 5 次未进入 late_start 时触发 Bootloop 保护：
#       写入独立 guard.disabled + disabled + $MODDIR/disable 并安全回滚内核节点。
#  说明：此阶段不写任何性能调参，也不启动守护进程。
# ==========================================================
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
mkdir -p "$RUNDIR/log" 2>/dev/null

# 1) 已停用或已处于 Bootloop 保护状态：严禁重复计数或改动任何节点
if [ -f "$MODDIR/remove" ] || [ -f "$MODDIR/disable" ] ||    [ -f "$RUNDIR/guard.disabled" ] || [ -f "$RUNDIR/user.disabled" ] ||    [ -f "$RUNDIR/disabled" ]; then
  exit 0
fi

# 读取本次开机唯一标识（冷/热重启必然变化）
_boot_id=''
if [ -r /proc/sys/kernel/random/boot_id ]; then
  IFS= read -r _boot_id < /proc/sys/kernel/random/boot_id 2>/dev/null || _boot_id=''
  _boot_id=${_boot_id%%$'\r'*}
fi
[ -z "$_boot_id" ] && _boot_id="fallback_$(date +%s 2>/dev/null || echo 0)"

# 2) 同一次开机幂等守卫：防止 post-fs-data 被重复调用导致 boot_count 误增
_prev_pfs=''
[ -r "$RUNDIR/boot.post_fs_id" ] && IFS= read -r _prev_pfs < "$RUNDIR/boot.post_fs_id" 2>/dev/null
_prev_pfs=${_prev_pfs%%$'\r'*}
if [ -n "$_prev_pfs" ] && [ "$_prev_pfs" = "$_boot_id" ]; then
  exit 0
fi
printf '%s\n' "$_boot_id" > "$RUNDIR/boot.post_fs_id" 2>/dev/null
printf 'post_fs_data\n' > "$RUNDIR/boot.stage" 2>/dev/null

# 3) 新开机清理上次关机/崩溃遗留的陈旧锁与 PID，避免卡死启动流程
rm -rf "$RUNDIR/apply.lock" "$RUNDIR/config.lock" "$RUNDIR/scened.lock" 2>/dev/null
rm -f "$RUNDIR/scened.pid" "$RUNDIR/boot.applied_id" "$RUNDIR/boot.service_id" "$RUNDIR/boot.completed_id" 2>/dev/null

# 仅当模块曾经应用过调参（存在 backup.tsv 或 state）时才累计启动失败计数，避免首次安装/空跑误判
if [ ! -f "$RUNDIR/backup.tsv" ] && [ ! -f "$RUNDIR/state" ]; then
  exit 0
fi

CNT=$RUNDIR/boot_count
n=0
[ -r "$CNT" ] && IFS= read -r n < "$CNT" 2>/dev/null
n=${n%%$'\r'*}
case "$n" in
  ''|*[!0-9]*) n=0 ;;
esac
n=$((n + 1))
printf '%s\n' "$n" > "$CNT" 2>/dev/null

# service.sh 进入 late_start 后清零 boot_count。连续 5 次未进入 late_start 触发 Bootloop 保护。
if [ "$n" -ge 5 ]; then
  _ts=$(date '+%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown')
  echo "[$_ts] [guard] 连续 $n 次未进入 late_start，触发 Bootloop 自动保护并回滚内核参数" >> "$RUNDIR/log/module.log" 2>/dev/null
  # 独立 Bootloop 保护标记（禁止启动脚本自动清除，仅允许用户显式 ctl.sh enable 恢复）
  {
    printf 'reason=bootloop_guard\n'
    printf 'boot_count=%s\n' "$n"
    printf 'boot_id=%s\n' "$_boot_id"
    printf 'triggered_at=%s\n' "$_ts"
  } > "$RUNDIR/guard.disabled" 2>/dev/null
  touch "$MODDIR/disable" 2>/dev/null
  touch "$RUNDIR/disabled" 2>/dev/null
  printf 'guard_triggered\n' > "$RUNDIR/boot.stage" 2>/dev/null

  # 此阶段 framework 未就绪（不能用 settings），仅按归属安全回滚内核节点；
  # settings.bak 保留，开机后用户执行 ctl.sh restore 可补还原。
  # A) PPM 归属回滚
  _ppm_max=/proc/ppm/policy/hard_userlimit_max_cpu_freq
  if [ -f "$_ppm_max" ] && [ -s "$RUNDIR/ppm.saved" ]; then
    for _pidx in 0 1 2; do
      _pmf="$RUNDIR/mine.ppm_${_pidx}"
      [ -r "$_pmf" ] || continue
      _pmine=$(head -n 1 "$_pmf" 2>/dev/null | tr -cd '0-9')
      [ -n "$_pmine" ] || continue
      _porig=$(awk -v idx="$_pidx" '$1==idx {v=$2} END {if (v!="") print v}' "$RUNDIR/ppm.saved" 2>/dev/null)
      # PPM 原值 -1 表示不限频，是合法原值，必须与其他数字原值一样写回
      if [ "$_porig" != "-1" ]; then
        case "$_porig" in ''|*[!0-9]*) continue ;; esac
      fi
      printf '%s %s\n' "$_pidx" "$_porig" > "$_ppm_max" 2>/dev/null && rm -f "$_pmf" 2>/dev/null
    done
  fi

  # B) ZRAM swappiness 原值回滚
  if [ -f "$RUNDIR/zram.applied" ] && [ -s "$RUNDIR/zram.swappiness.bak" ] && [ -w /proc/sys/vm/swappiness ]; then
    _zorig=$(head -n 1 "$RUNDIR/zram.swappiness.bak" 2>/dev/null | tr -cd '0-9')
    if [ -n "$_zorig" ]; then
      printf '%s\n' "$_zorig" > /proc/sys/vm/swappiness 2>/dev/null
      _zafter=$(head -n 1 /proc/sys/vm/swappiness 2>/dev/null | tr -cd '0-9')
      [ "$_zafter" = "$_zorig" ] && rm -f "$RUNDIR/zram.applied" "$RUNDIR/zram.swappiness.bak" 2>/dev/null
    fi
  fi

  # C) backup.tsv 内核节点归属回滚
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
          _mine=$(head -n 1 "$_mf" 2>/dev/null | tr -d '\r\n')
          _cur=$(head -n 1 "$node" 2>/dev/null | tr -d '\r\n')
          case "$_mine:$_cur" in *[!0-9:]*) continue ;; esac
          # 仅当当前值仍严格属于模块时回滚，避免覆盖原厂动态限频。
          [ -n "$_mine" ] && [ "$_cur" = "$_mine" ] || continue
          _target=$val
          _hwf="${_pol_dir}/cpuinfo_max_freq"
          _hwv=''
          [ -r "$_hwf" ] && _hwv=$(head -n 1 "$_hwf" 2>/dev/null | tr -d '\r\n')
          case "$_hwv" in ''|*[!0-9]*) ;; *) _target=$_hwv ;; esac
          case "$_target" in ''|*[!0-9]*) continue ;; esac
          printf '%s\n' "$_target" > "$node" 2>/dev/null || continue
          _after=$(head -n 1 "$node" 2>/dev/null | tr -d '\r\n')
          if [ "$_after" = "$_target" ]; then
            rm -f "$_mf" 2>/dev/null
          else
            echo "guard CPU restore verify failed: $_pol_id" >> "$RUNDIR/log/module.log" 2>/dev/null
          fi
          ;;
        *) printf '%s\n' "$val" > "$node" 2>/dev/null ;;
      esac
    done < "$RUNDIR/backup.tsv"
  fi

  # 保存只读现场快照，便于事后定位（不写任何内核节点）
  {
    echo "=== guard 触发 $_ts boot_count=$n boot_id=$_boot_id ==="
    echo "--- uptime ---"; cat /proc/uptime 2>/dev/null
    echo "--- dmesg tail ---"; dmesg 2>/dev/null | tail -n 60
    echo "--- ppm hard_userlimit ---"; cat /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
    echo "--- cpufreq ---"
    for _gp in /sys/devices/system/cpu/cpufreq/policy*; do
      [ -d "$_gp" ] || continue
      printf '%s max=%s hw=%s gov=%s\n' "${_gp##*/}"         "$(cat "$_gp/scaling_max_freq" 2>/dev/null)"         "$(cat "$_gp/cpuinfo_max_freq" 2>/dev/null)"         "$(cat "$_gp/scaling_governor" 2>/dev/null)"
    done
    echo "--- module dir ---"; ls -la "$MODDIR" 2>/dev/null
    echo "--- recent module.log ---"; tail -n 40 "$RUNDIR/log/module.log" 2>/dev/null
  } > "$RUNDIR/log/guard-snapshot.log" 2>&1
fi
exit 0
