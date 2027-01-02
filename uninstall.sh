#!/system/bin/sh
# KernelSU / Magisk 卸载时执行：停守护 + 全量还原（v2.2.6 严格归属与回读验证兜底）
MODDIR=${0%/*}
RUNDIR=/data/adb/hyperservo
_fb_node_allowed() {
  case "$1" in
    /*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *..*) return 1 ;;
  esac
  case "$1" in
    /sys/devices/system/cpu/*|/sys/devices/system/cpufreq/*|/sys/block/*|\
    /sys/class/power_supply/*|/sys/class/qcom-battery/*|/sys/class/thermal/*|\
    /sys/class/devfreq/*|/sys/class/kgsl/*|/sys/kernel/*|/sys/module/*|/sys/power/*|\
    /proc/ppm/*|/proc/cpufreq/*|/proc/gpufreq/*|/proc/gpufreqv2/*|\
    /proc/sys/kernel/*|/proc/sys/net/*|/proc/sys/vm/*|\
    /dev/cpuset/*|/dev/cpuctl/*|/dev/cpuctl_ksu/*|/dev/stune/*|/dev/stune_ksu/*|\
    /dev/blkio/*|/dev/memcg/*) return 0 ;;
  esac
  return 1
}

CTL="$MODDIR/bin/ctl.sh"
_restore_pending=0

if [ -f "$CTL" ]; then
  sh "$CTL" daemon-stop >/dev/null 2>&1 || _restore_pending=1
  # v2.2.6：restore 失败必须并入 pending，不能吞掉后把快照当成功删除
  if ! sh "$CTL" restore >/dev/null 2>&1; then
    _restore_pending=1
  fi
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
          else if (t ~ /^[0-9]+$/ && length(t) >= 4) freq = t
        }
        if (freq != "") { print freq; exit 0 }
      }
    ' "$PPM_MAX" 2>/dev/null
  }

  # 实际簇号推导（与 common.sh ppm_cluster_indices 同口径）：PPM 节点行 + ppm.saved + mine.ppm_* 并集，4 簇 idx3 不漏
  _fb_ppm_indices() {
    {
      if [ -r "$PPM_MAX" ]; then
        awk '{
          idx = ""
          if (match($0, /\[[0-9]+\]/)) idx = substr($0, RSTART + 1, RLENGTH - 2)
          else if (match($0, /[Cc]luster[[:space:]]*[0-9]+/)) { s = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", s); idx = s }
          else if (match($0, /^[[:space:]]*[0-9]+/)) { s = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", s); idx = s }
          if (idx != "" && idx + 0 <= 63) print idx + 0
        }' "$PPM_MAX" 2>/dev/null
      fi
      if [ -s "$RUNDIR/ppm.saved" ]; then
        awk '$1 ~ /^[0-9]+$/ && $1 + 0 <= 63 { print $1 + 0 }' "$RUNDIR/ppm.saved" 2>/dev/null
      fi
      for _mf2 in "$RUNDIR"/mine.ppm_*; do
        [ -f "$_mf2" ] || continue
        _mi=${_mf2##*mine.ppm_}
        case "$_mi" in ''|*[!0-9]*) continue ;; esac
        [ "$_mi" -le 63 ] 2>/dev/null && printf '%s\n' "$_mi"
      done
    } | sort -n -u | tr '\n' ' '
  }
  if [ -f "$PPM_MAX" ]; then
    _fb_indices=$(_fb_ppm_indices)
    [ -n "$_fb_indices" ] || _fb_indices='0 1 2'
    for _idx in $_fb_indices; do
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
      sh "$MODDIR/bin/gpu.sh" restore >/dev/null 2>&1 || _restore_pending=1
    else
      # 兜底：无 orig（backup.tsv 原值记录）绝不盲写 -1/顶档；有 orig 且当前值仍等于
      # 我方记录（mine.gpu_max/gpu.state）才写回 orig 并回读，无法确认归属/无 orig 则 pending 保留记录。
      _fb_node_orig() {
        [ -f "$RUNDIR/backup.tsv" ] || return 1
        awk -F'|' -v p="$1" '$1==p {sub(/^[^|]*\|/, ""); printf "%s", $0; f=1; exit} END {exit !f}' "$RUNDIR/backup.tsv" 2>/dev/null
      }
      _gmm=''
      [ -s "$RUNDIR/mine.gpu_max" ] && _gmm=$(cat "$RUNDIR/mine.gpu_max" 2>/dev/null | tr -d '\r\n')
      [ -n "$_gmm" ] || _gmm=$(sed -n 's/^gpu_max=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)
      case "$_gmm" in ''|*[!0-9]*) _gmm='' ;; esac
      _gdevf=''
      for _dd in /sys/class/devfreq/*; do
        [ -d "$_dd" ] || continue
        _dn=$(cat "$_dd/name" 2>/dev/null)
        case "${_dd##*/} ${_dn}" in
          *[Gg][Pp][Uu]*|*[Mm][Aa][Ll][Ii]*|*[Kk][Gg][Ss][Ll]*|*[Aa][Dd][Rr][Ee][Nn][Oo]*|*[Ii][Mm][Mm][Oo][Rr][Tt][Aa][Ll][Ii][Ss]*|*[Xx][Rr][Ii][Nn][Gg]*|*[Pp][Aa][Nn][Tt][Hh][Oo][Rr]*)
            _gdevf="$_dd/max_freq"
            break ;;
        esac
      done
      # v2 索引节点：仅有 orig 索引记录才写回 orig，无 orig 不写 -1/-1 并 pending
      if [ -f /proc/gpufreqv2/fix_target_opp_index ]; then
        _gorig=$(_fb_node_orig /proc/gpufreqv2/fix_target_opp_index 2>/dev/null) || _gorig=''
        if printf '%s' "$_gorig" | grep -qE '^-?[0-9]+/-?[0-9]+$'; then
          printf '%s\n' "$_gorig" > /proc/gpufreqv2/fix_target_opp_index 2>/dev/null || _restore_pending=1
        elif [ -n "$_gmm" ]; then
          _restore_pending=1
        fi
      fi
      for _gf in /proc/gpufreqv2/fix_target_freq /proc/gpufreq/gpufreq_opp_freq /sys/module/ged/parameters/gpu_cust_upbound_freq /sys/class/kgsl/kgsl-3d0/max_gpuclk "$_gdevf"; do
        [ -n "$_gf" ] && [ -f "$_gf" ] || continue
        _gorig=$(_fb_node_orig "$_gf" 2>/dev/null) || _gorig=''
        _gcm=$(_fb_gpu_norm "$(cat "$_gf" 2>/dev/null | tr -d '\r\n')" 2>/dev/null) || _gcm=''
        case "$_gorig" in
          -1) ;;
          ''|*[!0-9]*)
            # 无 orig：当前值确属我方记录时 pending 保留，绝不盲写 -1/顶档
            if [ -n "$_gmm" ] && [ "$_gcm" = "$_gmm" ]; then _restore_pending=1; fi
            continue
            ;;
        esac
        _gom=$(_fb_gpu_norm "$_gorig" 2>/dev/null) || _gom=''
        # 已是原值：无需写
        if [ -n "$_gom" ] && [ "$_gcm" = "$_gom" ]; then continue; fi
        # 归属核对：当前值不等于我方记录则让位不写
        if [ -z "$_gmm" ] || [ "$_gcm" != "$_gmm" ]; then
          continue
        fi
        if ! printf '%s\n' "$_gorig" > "$_gf" 2>/dev/null; then
          _restore_pending=1
          continue
        fi
        _gam=$(_fb_gpu_norm "$(cat "$_gf" 2>/dev/null | tr -d '\r\n')" 2>/dev/null) || _gam=''
        if [ -n "$_gom" ] && [ -n "$_gam" ] && [ "$_gam" != "$_gom" ]; then
          _restore_pending=1
        fi
      done
    fi
  fi
  [ -f "$RUNDIR/backup.tsv" ] && while IFS='|' read -r n v; do
    [ -n "$n" ] && [ -f "$n" ] || continue
    # 白名单校验必须在特殊后缀分支之前：伪造的 */input_suspend 等后缀路径一律拒绝
    if ! _fb_node_allowed "$n"; then
      _restore_pending=1
      continue
    fi
    case "$n" in
      /proc/ppm/policy/hard_userlimit_*|/proc/gpufreqv2/*|/proc/gpufreq/*|/sys/module/ged/parameters/gpu_cust_upbound_freq|/sys/class/devfreq/*/max_freq|/sys/class/kgsl/*/max_gpuclk) continue ;;
      */input_suspend)
        # 写记录原值 v（0/1），无有效记录才默认 0
        case "$v" in 0|1) _chg_tgt=$v ;; *) _chg_tgt=0 ;; esac
        printf '%s\n' "$_chg_tgt" > "$n" 2>/dev/null || _restore_pending=1
        ;;
      */charging_enabled|*/en_power_path)
        case "$v" in 0|1) _chg_tgt=$v ;; *) _chg_tgt=1 ;; esac
        printf '%s\n' "$_chg_tgt" > "$n" 2>/dev/null || _restore_pending=1
        ;;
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
          rm -f "$_mf" "$RUNDIR/mine.floor_${_pol_id}" 2>/dev/null
          continue
        fi
        # v2.2.6：卸载还原写回模块首次写入前原值，不再用硬件满血顶穿原厂上限。
        # 仅当快照非法时才回退 hwmax；快照高于 hwmax 时按 hwmax 截断。
        _target=$v
        _hwf="${_pol_dir}/cpuinfo_max_freq"
        _hwv=''
        [ -r "$_hwf" ] && _hwv=$(cat "$_hwf" 2>/dev/null | tr -d '\r\n')
        case "$_hwv" in ''|*[!0-9]*) _hwv='' ;; esac
        case "$_target" in
          ''|*[!0-9]*)
            if [ -n "$_hwv" ]; then
              _target=$_hwv
            else
              _restore_pending=1; continue
            fi
            ;;
          *)
            if [ -n "$_hwv" ] && [ "$_target" -gt "$_hwv" ]; then _target=$_hwv; fi
            ;;
        esac
        if ! printf '%s\n' "$_target" > "$n" 2>/dev/null; then
          _restore_pending=1
          continue
        fi
        _after=$(cat "$n" 2>/dev/null | tr -d '\r\n')
        if [ "$_after" = "$_target" ]; then
          rm -f "$_mf" "$RUNDIR/mine.floor_${_pol_id}" 2>/dev/null
        else
          _restore_pending=1
        fi
        ;;
      *)
        printf '%s\n' "$v" > "$n" 2>/dev/null || _restore_pending=1
        ;;
    esac
  done < "$RUNDIR/backup.tsv"
  # v2.2.6：兜底恢复 settings，兼容 4 列新格式与 2 列旧格式。
  # 只按 state/orig 精确恢复；仅当前值仍等于 written（或有旧 2 列无 written）时才写。
  _fb_settings_restore() {
    [ -f "$RUNDIR/settings.bak" ] || return 0
    _fbs_tmp="$RUNDIR/settings.bak.keep.$$"
    : > "$_fbs_tmp" 2>/dev/null || return 1
    _fbs_pending=0
    # beta.2：settings.bak 为追加式（同键多行、最后一行最新），先压实为每键最后一行再还原
    _fbs_in="$RUNDIR/settings.bak.dedup.$$"
    if awk -F'|' '$1!="" {line[$1]=$0; ord[$1]=NR} END {for (k in line) print ord[k] "\t" line[k]}' "$RUNDIR/settings.bak" 2>/dev/null \
      | sort -n 2>/dev/null | cut -f2- > "$_fbs_in" 2>/dev/null && [ -s "$_fbs_in" ]; then
      :
    else
      rm -f "$_fbs_in" 2>/dev/null
      _fbs_in="$RUNDIR/settings.bak"
    fi
    while IFS='|' read -r _fbs_key _fbs_a _fbs_b _fbs_c; do
      [ -n "$_fbs_key" ] || continue
      _fbs_ns=${_fbs_key%%:*}
      _fbs_k=${_fbs_key#*:}
      # 与 common.sh _settings_key_allowed 同白名单：伪造 settings.bak 键拒绝写入并保留 pending
      case "$_fbs_key" in
        system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate|system:is_smart_fps|system:speed_mode|secure:speed_mode_enable|system:bypass_charging|system:POWER_PERFORMANCE_MODE_OPEN|global:window_animation_scale|global:transition_animation_scale|global:animator_duration_scale|global:ble_scan_always_available|global:wifi_scan_always_enabled|global:activity_starts_logging_enabled) ;;
        *)
          printf '%s|%s|%s|%s\n' "$_fbs_key" "$_fbs_a" "$_fbs_b" "$_fbs_c" >> "$_fbs_tmp"
          _fbs_pending=1
          continue
          ;;
      esac
      _fbs_state=''; _fbs_orig=''; _fbs_written=''; _fbs_hasw=0
      if [ -n "$_fbs_b" ] || [ -n "$_fbs_c" ]; then
        _fbs_state=$_fbs_a; _fbs_orig=$_fbs_b; _fbs_written=$_fbs_c; _fbs_hasw=1
      else
        case "$_fbs_a" in
          ''|null) _fbs_state=missing; _fbs_orig='' ;;
          *) _fbs_state=val; _fbs_orig=$_fbs_a ;;
        esac
      fi
      _fbs_cst=unknown; _fbs_cur=''
      if _fbs_out=$(settings get "$_fbs_ns" "$_fbs_k" 2>/dev/null); then
        _fbs_out=$(printf '%s' "$_fbs_out" | head -n 1 | tr -d '\r')
        if [ "$_fbs_out" = "null" ]; then
          # beta.2：不 list 整命名空间区分 missing/null_str（原值 empty/null 统一删键还原）
          _fbs_cst=missing
        elif [ -z "$_fbs_out" ]; then
          _fbs_cst=empty
        else
          _fbs_cst=val; _fbs_cur=$_fbs_out
        fi
      fi
      if [ "$_fbs_cst" = "unknown" ]; then
        printf '%s|%s|%s|%s\n' "$_fbs_key" "$_fbs_state" "$_fbs_orig" "$_fbs_written" >> "$_fbs_tmp"
        _fbs_pending=1
        continue
      fi
      # 已经处于原状态（missing/empty/null_str 等价无值）：清理该行
      case "$_fbs_state" in
        missing|empty|null_str)
          case "$_fbs_cst" in missing|empty|null_str) continue ;; esac
          ;;
        val)
          [ "$_fbs_cst" = "val" ] && [ "$_fbs_cur" = "$_fbs_orig" ] && continue
          ;;
      esac
      # 归属核对：当前不等于模块写入值时让位，保留外部修改
      if [ "$_fbs_hasw" = "1" ] && [ -n "$_fbs_written" ]; then
        _fbs_wst=val; _fbs_wv=$_fbs_written
        if [ "$_fbs_written" = "__DELETE__" ]; then _fbs_wst=missing; _fbs_wv=''; fi
        if [ "$_fbs_cst" != "$_fbs_wst" ] || { [ "$_fbs_wst" = "val" ] && [ "$_fbs_cur" != "$_fbs_wv" ]; }; then
          continue
        fi
      fi
      _fbs_rc=1
      case "$_fbs_state" in
        missing|empty|null_str) settings delete "$_fbs_ns" "$_fbs_k" >/dev/null 2>&1 && _fbs_rc=0 ;;
        val) settings put "$_fbs_ns" "$_fbs_k" "$_fbs_orig" >/dev/null 2>&1 && _fbs_rc=0 ;;
        *) _fbs_rc=1 ;;
      esac
      if [ "$_fbs_rc" = "0" ]; then
        _fbs_after=$(settings get "$_fbs_ns" "$_fbs_k" 2>/dev/null | head -n 1 | tr -d '\r')
        _fbs_ok=0
        case "$_fbs_state" in
          missing|empty|null_str) case "$_fbs_after" in null|'') _fbs_ok=1 ;; esac ;;
          val) [ "$_fbs_after" = "$_fbs_orig" ] && _fbs_ok=1 ;;
        esac
        [ "$_fbs_ok" = "1" ] && continue
      fi
      printf '%s|%s|%s|%s\n' "$_fbs_key" "$_fbs_state" "$_fbs_orig" "$_fbs_written" >> "$_fbs_tmp"
      _fbs_pending=1
    done < "$_fbs_in"
    [ "$_fbs_in" != "$RUNDIR/settings.bak" ] && rm -f "$_fbs_in" 2>/dev/null
    if [ -s "$_fbs_tmp" ]; then
      mv -f "$_fbs_tmp" "$RUNDIR/settings.bak" 2>/dev/null || { rm -f "$_fbs_tmp"; return 1; }
    else
      rm -f "$_fbs_tmp" "$RUNDIR/settings.bak" 2>/dev/null
    fi
    return "$_fbs_pending"
  }
  _fb_settings_restore || _restore_pending=1
  if [ -f "$RUNDIR/sf.locked" ]; then
    if service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1; then
      rm -f "$RUNDIR/sf.locked" 2>/dev/null
    else
      _restore_pending=1
    fi
  fi
  # v2.2.6：不再盲写 joyose allow。有 common.sh 就按 joyose.bak 的 orig/written 精确还原；
  # 没有备份/没有 common.sh 时保留现场，不猜原值。
  if [ -f "$RUNDIR/joyose.bak" ] || [ -f "$RUNDIR/joyose.suppressed" ]; then
    if [ -f "$MODDIR/bin/common.sh" ]; then
      ( . "$MODDIR/bin/common.sh"; joyose_restore_common ) </dev/null >/dev/null 2>&1 || _restore_pending=1
    else
      _restore_pending=1
    fi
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

rm -rf "$RUNDIR/apply.lock" "$RUNDIR/config.lock" "$RUNDIR/scened.lock" 2>/dev/null
rm -f "$RUNDIR/fg_probe.ts" "$RUNDIR/fg_probe.val" "$RUNDIR/gpu_ref.cache" "$RUNDIR"/policies.tmp.* 2>/dev/null
# 纯缓存/运行态闩锁不是恢复依据，无论还原是否 pending 都清：joyose 探活缓存、
# 电池过热闩锁（含 Gemini 版 .state 旧名）。qcom_*.active 是恢复标记，仅在
# 还原确认后于下方清除，pending 时保留待重试，绝不假成功清掉。
rm -f "$RUNDIR/joyose_pkg.cache" "$RUNDIR/fence_batt_hot" "$RUNDIR/fence_batt_hot.state" 2>/dev/null

# mine.floor_* 无对应 mine.cpu_* 时是已释放残留，清掉避免恒 pending
for _ff in "$RUNDIR"/mine.floor_*; do
  [ -f "$_ff" ] || continue
  _fpol=${_ff##*mine.floor_}
  [ -f "$RUNDIR/mine.cpu_${_fpol}" ] || rm -f "$_ff" 2>/dev/null
done
# 还原已全部确认时，动画/扫描/降噪/DDR/联动标记的依据已消失，清掉避免恒 pending；
# 还原未确认（pending=1）时保留标记并由下方清单计入 pending
if [ "$_restore_pending" -eq 0 ]; then
  rm -f "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" "$RUNDIR/ktrace.applied" \
        "$RUNDIR/ddr_floor.active" "$RUNDIR/qcom_gpu.active" "$RUNDIR/qcom_bus.active" \
        "$RUNDIR/qcom_corectl.active" "$RUNDIR/hyperos_link.active" "$RUNDIR/dev_therm.active" "$RUNDIR/restore.pending" 2>/dev/null
fi
# 若正常恢复或兜底恢复仍留下任何恢复依据，进入 pending，绝不删除快照与 .active/.applied 标记。
for _mf in "$RUNDIR"/mine.*; do
  [ -f "$_mf" ] || continue
  # mine.boot_id 只是 boot 同步记录、不是恢复依据，不计入未还原（否则恒 pending）
  case "$_mf" in */mine.boot_id) continue ;; esac
  _restore_pending=1
done
for _rf in "$RUNDIR/settings.bak" "$RUNDIR/backup.tsv" "$RUNDIR/ppm.saved" \
           "$RUNDIR/joyose.bak" "$RUNDIR/joyose.suppressed" "$RUNDIR/zram.applied" \
           "$RUNDIR/gpu.state" "$RUNDIR/fast_chg.active" "$RUNDIR/bypass_chg.active" \
           "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" "$RUNDIR/ktrace.applied" \
           "$RUNDIR/ddr_floor.active" "$RUNDIR/qcom_gpu.active" "$RUNDIR/qcom_bus.active" \
           "$RUNDIR/qcom_corectl.active" "$RUNDIR/hyperos_link.active" "$RUNDIR/dev_therm.active" "$RUNDIR/restore.pending" \
           "$RUNDIR/deep_sleep.active" "$RUNDIR/deep_scan.active"; do
  [ -f "$_rf" ] && _restore_pending=1
done
if [ "$_restore_pending" -eq 1 ]; then
  # 只清理运行态/临时标记；settings.bak、backup.tsv、ppm.saved、mine.*、gpu.state、
  # joyose.bak、zram.applied 及 .active/.applied 恢复依据全部保留，供人工排查/后续恢复。
  rm -f "$RUNDIR/scened.pid" "$RUNDIR/disabled" "$RUNDIR/user.disabled" \
        "$RUNDIR/guard.disabled" "$RUNDIR/boot_count" \
        "$RUNDIR/boot.post_fs_id" "$RUNDIR/boot.service_id" "$RUNDIR/boot.completed_id" \
        "$RUNDIR/boot.applied_id" "$RUNDIR/boot.stage" "$RUNDIR/last_apply.ok" \
        "$RUNDIR/joyose_pkg.cache" "$RUNDIR/fence_batt_hot" "$RUNDIR/fence_batt_hot.state" \
        "$RUNDIR/refresh.stamp" "$RUNDIR/state" "$RUNDIR/scene" "$RUNDIR/last_apply" "$RUNDIR/config.cfg.tmp" 2>/dev/null
  echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] ERROR: 部分恢复未确认，已保留 settings/backup/ppm/mine/gpu/joyose/zram/.active 恢复依据供排查" >> "$RUNDIR/log/module.log" 2>/dev/null
  exit 1
else
  rm -f "$RUNDIR/fast_chg.active" "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" \
        "$RUNDIR/bypass_chg.active" "$RUNDIR/ddr_floor.active" "$RUNDIR/ktrace.applied" \
        "$RUNDIR/qcom_gpu.active" "$RUNDIR/qcom_bus.active" "$RUNDIR/qcom_corectl.active" \
        "$RUNDIR/hyperos_link.active" "$RUNDIR/dev_therm.active" "$RUNDIR/fence_batt_hot" "$RUNDIR/fence_batt_hot.state" \
        "$RUNDIR/joyose_pkg.cache" \
        "$RUNDIR/backup.tsv" "$RUNDIR/settings.bak" "$RUNDIR/scened.pid" \
        "$RUNDIR/disabled" "$RUNDIR/user.disabled" "$RUNDIR/guard.disabled" \
        "$RUNDIR/boot_count" "$RUNDIR/boot.post_fs_id" "$RUNDIR/boot.service_id" \
        "$RUNDIR/boot.completed_id" "$RUNDIR/boot.applied_id" "$RUNDIR/boot.stage" \
        "$RUNDIR/last_apply.ok" "$RUNDIR/refresh.stamp" "$RUNDIR/gpu.state" \
        "$RUNDIR/bypass.state" "$RUNDIR/ppm.saved" "$RUNDIR/nodes.state" \
        "$RUNDIR/deep_sleep.active" "$RUNDIR/deep_scan.active" \
        "$RUNDIR/state" "$RUNDIR/scene" "$RUNDIR/last_apply" "$RUNDIR/device.info" "$RUNDIR/config.cfg.tmp" "/data/system/hyperservo_fg" "$RUNDIR"/mine.* 2>/dev/null
  echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] 已还原可确认归属的改动" >> "$RUNDIR/log/module.log" 2>/dev/null
fi
exit 0
