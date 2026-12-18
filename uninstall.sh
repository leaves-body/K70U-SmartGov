#!/system/bin/sh
# KernelSU / Magisk 卸载时执行：停守护 + 全量还原（v2.1.5 严格归属与回读验证兜底）
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
CTL="$MODDIR/bin/ctl.sh"
_restore_pending=0

if [ -f "$CTL" ]; then
  sh "$CTL" daemon-stop >/dev/null 2>&1
  sh "$CTL" restore >/dev/null 2>&1
else
  # 模块目录已部分删除时的兜底：与 common.sh 保持同等严格的 PPM 归属核对，
  # 必须确认当前 PPM 节点值严格等于 mine.ppm_<idx> 才还原，无法确认归属时绝不写回。
  PPM_MAX=/proc/ppm/policy/hard_userlimit_max_cpu_freq
  _fb_ppm_read() {
    _fi=$1
    [ -r "$PPM_MAX" ] || return 1
    awk -v target="$_fi" '
      {
        gsub(/\r/, "")
        idx = ""
        if (match($0, /\[[0-9]+\]/)) {
          idx = substr($0, RSTART + 1, RLENGTH - 2)
        } else if (match($0, /[Cc]luster[[:space:]]*[0-9]+/)) {
          s = substr($0, RSTART, RLENGTH)
          gsub(/[^0-9]/, "", s)
          idx = s
        } else if (match($0, /^[[:space:]]*[0-9]+/)) {
          s = substr($0, RSTART, RLENGTH)
          gsub(/[^0-9]/, "", s)
          idx = s
        }
        if (idx != target) next
        freq = ""
        n = split($0, a, /[[:space:]]+/)
        for (i = 1; i <= n; i++) {
          t = a[i]
          gsub(/^[:,]+|[:,]+$/, "", t)
          sub(/^.*:/, "", t)
          if (t == "-1") freq = "-1"
          else if (t ~ /^[0-9]{4,}$/) freq = t
        }
        if (freq != "") { print freq; exit 0 }
      }
    ' "$PPM_MAX" 2>/dev/null
  }

  if [ -f "$PPM_MAX" ]; then
    for _idx in 0 1 2; do
      _mf="$RUNDIR/mine.ppm_${_idx}"
      [ -f "$_mf" ] || continue
      _mine=$(cat "$_mf" 2>/dev/null | tr -d '\r\n')
      case "$_mine" in ''|*[!0-9]*) continue ;; esac
      _cur=$(_fb_ppm_read "$_idx" 2>/dev/null) || _cur=''
      # 不可读时保留恢复依据；值已变化则视为其他控制器接管，删除我方归属标记后让位。
      if [ -z "$_cur" ]; then
        _restore_pending=1
        continue
      fi
      if [ "$_cur" != "$_mine" ]; then
        rm -f "$_mf" 2>/dev/null
        continue
      fi
      _orig=''
      [ -s "$RUNDIR/ppm.saved" ] && _orig=$(awk -v idx="$_idx" '$1==idx {v=$2} END {if (v!="") print v}' "$RUNDIR/ppm.saved" 2>/dev/null)
      # 缺少有效原始快照时绝不猜测写入 -1，保留记录供人工/后续恢复。
      case "$_orig" in
        -1) ;;
        ''|*[!0-9]*) _restore_pending=1; continue ;;
      esac
      if ! printf '%s %s\n' "$_idx" "$_orig" > "$PPM_MAX" 2>/dev/null; then
        _restore_pending=1
        continue
      fi
      _after=$(_fb_ppm_read "$_idx" 2>/dev/null) || _after=''
      if [ "$_after" != "$_orig" ]; then
        _restore_pending=1
        continue
      fi
      rm -f "$_mf" 2>/dev/null
    done
  fi
  # 兜底辅助：GPU 频率归一化到 MHz（自动识别 Hz/kHz/MHz 量纲，非正整数拒绝）
  _fb_gpu_norm() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ "$1" -gt 0 ] 2>/dev/null || return 1
    if [ "$1" -gt 10000000 ]; then printf '%s' $(( $1 / 1000000 ))
    elif [ "$1" -gt 10000 ]; then printf '%s' $(( $1 / 1000 ))
    else printf '%s' "$1"
    fi
    return 0
  }
  if [ -f "$RUNDIR/gpu.state" ]; then
    # v2.1.6 完善：优先委托 gpu.sh 归属让位释放（覆盖 v2/v2freq/v1/GED/devfreq 全部
    # 后端节点，只重置仍等于我方记录的节点，他方改写的保留）；gpu.sh 已删除时走兜底。
    if [ -f "$MODDIR/bin/gpu.sh" ]; then
      sh "$MODDIR/bin/gpu.sh" restore >/dev/null 2>&1
    else
      # 兜底：按归属记录清理残锁（当前值归一到 MHz 比对；记录缺失视为我方残锁全清）。
      # GED/devfreq 重置值取 OPP 顶档，探测不到顶档时跳过（backup.tsv 循环会写回原值，
      # 且 GPU 节点属内核运行态，重启即自清）。
      _gmm=''
      [ -s "$RUNDIR/mine.gpu_max" ] && _gmm=$(cat "$RUNDIR/mine.gpu_max" 2>/dev/null | tr -d '\r\n')
      [ -n "$_gmm" ] || _gmm=$(sed -n 's/^gpu_max=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)
      case "$_gmm" in ''|*[!0-9]*) _gmm='' ;; esac
      _gtop=''; _gdevf=''
      for _dd in /sys/class/devfreq/*; do
        [ -d "$_dd" ] || continue
        _dn=$(cat "$_dd/name" 2>/dev/null)
        case "${_dd##*/} ${_dn}" in
          *[Gg][Pp][Uu]*|*[Mm][Aa][Ll][Ii]*)
            _gdevf="$_dd/max_freq"
            [ -r "$_dd/available_frequencies" ] && \
              _gtop=$(tr ' ' '\n' < "$_dd/available_frequencies" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | tail -n 1)
            break ;;
        esac
      done
      _gtopm=$(_fb_gpu_norm "$_gtop" 2>/dev/null) || _gtopm=''
      # v2 索引节点无法离线换算 MHz，仅在无归属记录时清理残锁
      if [ -z "$_gmm" ] && [ -f /proc/gpufreqv2/fix_target_opp_index ]; then
        printf '%s\n' "-1/-1" > /proc/gpufreqv2/fix_target_opp_index 2>/dev/null
      fi
      for _gf in /proc/gpufreqv2/fix_target_freq /proc/gpufreq/gpufreq_opp_freq /sys/module/ged/parameters/gpu_cust_upbound_freq; do
        [ -f "$_gf" ] || continue
        if [ -n "$_gmm" ]; then
          _gcm=$(_fb_gpu_norm "$(cat "$_gf" 2>/dev/null | tr -d '\r\n')" 2>/dev/null) || continue
          [ "$_gcm" = "$_gmm" ] || continue
        fi
        case "$_gf" in
          */gpu_cust_upbound_freq)
            [ -n "$_gtopm" ] && printf '%s\n' "$((_gtopm * 1000))" > "$_gf" 2>/dev/null
            ;;
          *)
            printf '%s\n' "-1" > "$_gf" 2>/dev/null
            ;;
        esac
      done
      if [ -n "$_gdevf" ] && [ -f "$_gdevf" ] && [ -n "$_gtopm" ]; then
        _do=1
        if [ -n "$_gmm" ]; then
          _gcm=$(_fb_gpu_norm "$(cat "$_gdevf" 2>/dev/null | tr -d '\r\n')" 2>/dev/null) || _gcm=''
          [ "$_gcm" = "$_gmm" ] || _do=0
        fi
        [ "$_do" = "1" ] && printf '%s\n' "$((_gtopm * 1000000))" > "$_gdevf" 2>/dev/null
      fi
    fi
  fi
  [ -f "$RUNDIR/backup.tsv" ] && while IFS='|' read -r n v; do
    [ -n "$n" ] && [ -f "$n" ] || continue
    case "$n" in
      */input_suspend) printf '0\n' > "$n" 2>/dev/null ;;
      */charging_enabled|*/en_power_path) printf '1\n' > "$n" 2>/dev/null ;;
      */scaling_max_freq)
        _pol_dir=${n%/*}
        _pol_id=${_pol_dir##*/}
        _mf="$RUNDIR/mine.cpu_${_pol_id}"
        [ -f "$_mf" ] || continue
        _mv=$(cat "$_mf" 2>/dev/null | tr -d '\r\n')
        _cv=$(cat "$n" 2>/dev/null | tr -d '\r\n')
        # 不可读时保留恢复依据；值已变化则交还原厂/其他控制器。
        case "$_mv" in
          ''|*[!0-9]*) _restore_pending=1; continue ;;
        esac
        if [ -z "$_cv" ]; then
          _restore_pending=1
          continue
        fi
        case "$_cv" in *[!0-9]*) _restore_pending=1; continue ;; esac
        if [ "$_cv" != "$_mv" ]; then
          rm -f "$_mf" 2>/dev/null
          continue
        fi
        # v2.1.6 完善（bug #5，与 restore_all 口径统一）：还原目标优先硬件满血
        # cpuinfo_max_freq——快照可能抓到开机/温控瞬时残血值（v2.0.14 实测
        # 1600/1500/600MHz 焊死教训），写回快照低值等于替系统永久限频；
        # 满血不可读时才兜底快照值。
        _target=$v
        _hwf="${_pol_dir}/cpuinfo_max_freq"
        _hwv=''
        [ -r "$_hwf" ] && _hwv=$(cat "$_hwf" 2>/dev/null | tr -d '\r\n')
        case "$_hwv" in ''|*[!0-9]*) ;; *) _target=$_hwv ;; esac
        case "$_target" in ''|*[!0-9]*) _restore_pending=1; continue ;; esac
        if ! printf '%s\n' "$_target" > "$n" 2>/dev/null; then
          _restore_pending=1
          continue
        fi
        _after=$(cat "$n" 2>/dev/null | tr -d '\r\n')
        if [ "$_after" = "$_target" ]; then
          rm -f "$_mf" 2>/dev/null
        else
          _restore_pending=1
        fi
        ;;
      *) printf '%s\n' "$v" > "$n" 2>/dev/null ;;
    esac
  done < "$RUNDIR/backup.tsv"
  [ -f "$RUNDIR/settings.bak" ] && while IFS='|' read -r key v; do
    [ -n "$key" ] || continue
    ns=${key%%:*}
    k=${key#*:}
    case "$k" in
      min_refresh_rate|peak_refresh_rate|user_refresh_rate|miui_refresh_rate)
        _vi=${v%%.*}
        case "$_vi" in ''|*[!0-9]*) _vi=0 ;; esac
        if [ "$v" = "null" ] || [ "$_vi" -le 60 ]; then
          settings delete "$ns" "$k" >/dev/null 2>&1
        else
          settings put "$ns" "$k" "$v" >/dev/null 2>&1
        fi
        ;;
      *)
        if [ "$v" = "null" ]; then
          settings delete "$ns" "$k" >/dev/null 2>&1
        else
          settings put "$ns" "$k" "$v" >/dev/null 2>&1
        fi
        ;;
    esac
  done < "$RUNDIR/settings.bak"
  if [ -f "$RUNDIR/sf.locked" ]; then
    service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1
    rm -f "$RUNDIR/sf.locked" 2>/dev/null
  fi
  if [ -f "$RUNDIR/joyose.suppressed" ]; then
    cmd appops set com.xiaomi.joyose RUN_IN_BACKGROUND allow >/dev/null 2>&1
    cmd appops set com.xiaomi.joyose RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1
    rm -f "$RUNDIR/joyose.suppressed" 2>/dev/null
  fi
fi

# ZRAM swappiness 独立于 Joyose：无论 Joyose 是否曾被抑制，卸载时都尝试精确恢复。
if [ -f "$RUNDIR/zram.applied" ]; then
  _zram_bak="$RUNDIR/zram.swappiness.bak"
  _zram_orig=$(cat "$_zram_bak" 2>/dev/null | tr -d '\r\n')
  case "$_zram_orig" in ''|*[!0-9]*) _zram_orig='' ;; esac
  if [ -n "$_zram_orig" ] && [ -w /proc/sys/vm/swappiness ]; then
    printf '%s\n' "$_zram_orig" > /proc/sys/vm/swappiness 2>/dev/null
    _zram_after=$(cat /proc/sys/vm/swappiness 2>/dev/null | tr -d '\r\n')
    if [ "$_zram_after" = "$_zram_orig" ]; then
      rm -f "$RUNDIR/zram.applied" "$_zram_bak" 2>/dev/null
    else
      _restore_pending=1
    fi
  else
    _restore_pending=1
  fi
fi

# 独立标记不依赖 Joyose 抑制状态，避免条件嵌套造成卸载残留。
rm -rf "$RUNDIR/apply.lock" "$RUNDIR/config.lock" "$RUNDIR/scened.lock" 2>/dev/null
rm -f "$RUNDIR/fast_chg.active" "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" \
      "$RUNDIR/bypass_chg.active" "$RUNDIR/ddr_floor.active" "$RUNDIR/ktrace.applied" \
      "$RUNDIR/hyperos_link.active" "$RUNDIR/fg_probe.ts" "$RUNDIR/fg_probe.val" "$RUNDIR/gpu_ref.cache" 2>/dev/null

# 若正常恢复或兜底恢复仍留下归属记录，保留快照与记录，避免卸载时丢失恢复依据。
for _mf in "$RUNDIR"/mine.ppm_* "$RUNDIR"/mine.cpu_*; do
  [ -f "$_mf" ] && _restore_pending=1
done
if [ "$_restore_pending" -eq 1 ]; then
  rm -f "$RUNDIR/settings.bak" "$RUNDIR/scened.pid" "$RUNDIR/disabled" \
        "$RUNDIR/user.disabled" "$RUNDIR/guard.disabled" "$RUNDIR/boot_count" \
        "$RUNDIR/boot.post_fs_id" "$RUNDIR/boot.service_id" "$RUNDIR/boot.completed_id" \
        "$RUNDIR/boot.applied_id" "$RUNDIR/boot.stage" "$RUNDIR/last_apply.ok" \
        "$RUNDIR/refresh.stamp" "$RUNDIR/gpu.state" "$RUNDIR/bypass.state" \
        "$RUNDIR/nodes.state" "$RUNDIR/state" "$RUNDIR/scene" 2>/dev/null
  echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] 部分恢复未确认，已保留 backup.tsv / ppm.saved / mine.* 供排查" >> "$RUNDIR/log/module.log" 2>/dev/null
else
  rm -f "$RUNDIR/backup.tsv" "$RUNDIR/settings.bak" "$RUNDIR/scened.pid" \
        "$RUNDIR/disabled" "$RUNDIR/user.disabled" "$RUNDIR/guard.disabled" \
        "$RUNDIR/boot_count" "$RUNDIR/boot.post_fs_id" "$RUNDIR/boot.service_id" \
        "$RUNDIR/boot.completed_id" "$RUNDIR/boot.applied_id" "$RUNDIR/boot.stage" \
        "$RUNDIR/last_apply.ok" "$RUNDIR/refresh.stamp" "$RUNDIR/gpu.state" \
        "$RUNDIR/bypass.state" "$RUNDIR/ppm.saved" "$RUNDIR/nodes.state" \
        "$RUNDIR/state" "$RUNDIR/scene" "$RUNDIR"/mine.* 2>/dev/null
  echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] 已还原可确认归属的改动" >> "$RUNDIR/log/module.log" 2>/dev/null
fi
exit 0
