#!/system/bin/sh
# KernelSU / Magisk 卸载时执行：停守护 + 全量还原（v2.2.6 严格归属与回读验证兜底）
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
CTL="$MODDIR/bin/ctl.sh"
_restore_pending=0

if [ -f "$CTL" ]; then
  sh "$CTL" daemon-stop >/dev/null 2>&1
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
      /proc/ppm/policy/hard_userlimit_*|/proc/gpufreqv2/*|/proc/gpufreq/*|/sys/module/ged/parameters/gpu_cust_upbound_freq|/sys/class/devfreq/*/max_freq) continue ;;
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
          rm -f "$_mf" 2>/dev/null
        else
          _restore_pending=1
        fi
        ;;
      *) printf '%s\n' "$v" > "$n" 2>/dev/null ;;
    esac
  done < "$RUNDIR/backup.tsv"
  # v2.2.6：兜底恢复 settings，兼容 4 列新格式与 2 列旧格式。
  # 只按 state/orig 精确恢复；仅当前值仍等于 written（或有旧 2 列无 written）时才写。
  _fb_settings_restore() {
    [ -f "$RUNDIR/settings.bak" ] || return 0
    _fbs_tmp="$RUNDIR/settings.bak.keep.$$"
    : > "$_fbs_tmp" 2>/dev/null || return 1
    _fbs_pending=0
    while IFS='|' read -r _fbs_key _fbs_a _fbs_b _fbs_c; do
      [ -n "$_fbs_key" ] || continue
      _fbs_ns=${_fbs_key%%:*}
      _fbs_k=${_fbs_key#*:}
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
          if settings list "$_fbs_ns" 2>/dev/null | grep -Fqx "${_fbs_k}=null"; then
            _fbs_cst=null_str; _fbs_cur='null'
          else
            _fbs_cst=missing
          fi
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
      # 已经处于原状态：清理该行
      if [ "$_fbs_cst" = "$_fbs_state" ] && { [ "$_fbs_state" != "val" ] || [ "$_fbs_cur" = "$_fbs_orig" ]; }; then
        continue
      fi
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
        missing) settings delete "$_fbs_ns" "$_fbs_k" >/dev/null 2>&1 && _fbs_rc=0 ;;
        empty) settings put "$_fbs_ns" "$_fbs_k" "" >/dev/null 2>&1 && _fbs_rc=0 ;;
        null_str) settings put "$_fbs_ns" "$_fbs_k" "null" >/dev/null 2>&1 && _fbs_rc=0 ;;
        val) settings put "$_fbs_ns" "$_fbs_k" "$_fbs_orig" >/dev/null 2>&1 && _fbs_rc=0 ;;
        *) _fbs_rc=1 ;;
      esac
      if [ "$_fbs_rc" = "0" ]; then
        _fbs_after=$(settings get "$_fbs_ns" "$_fbs_k" 2>/dev/null | head -n 1 | tr -d '\r')
        _fbs_ok=0
        case "$_fbs_state" in
          missing) [ "$_fbs_after" = "null" ] && ! settings list "$_fbs_ns" 2>/dev/null | grep -Fqx "${_fbs_k}=null" && _fbs_ok=1 ;;
          empty) [ -z "$_fbs_after" ] && _fbs_ok=1 ;;
          null_str) [ "$_fbs_after" = "null" ] && _fbs_ok=1 ;;
          val) [ "$_fbs_after" = "$_fbs_orig" ] && _fbs_ok=1 ;;
        esac
        [ "$_fbs_ok" = "1" ] && continue
      fi
      printf '%s|%s|%s|%s\n' "$_fbs_key" "$_fbs_state" "$_fbs_orig" "$_fbs_written" >> "$_fbs_tmp"
      _fbs_pending=1
    done < "$RUNDIR/settings.bak"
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

# 独立标记不依赖 Joyose 抑制状态，避免条件嵌套造成卸载残留。
rm -rf "$RUNDIR/apply.lock" "$RUNDIR/config.lock" "$RUNDIR/scened.lock" 2>/dev/null
rm -f "$RUNDIR/fast_chg.active" "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" \
      "$RUNDIR/bypass_chg.active" "$RUNDIR/ddr_floor.active" "$RUNDIR/ktrace.applied" \
      "$RUNDIR/hyperos_link.active" "$RUNDIR/fg_probe.ts" "$RUNDIR/fg_probe.val" "$RUNDIR/gpu_ref.cache" 2>/dev/null

# 若正常恢复或兜底恢复仍留下任何恢复依据，进入 pending，绝不删除快照。
for _mf in "$RUNDIR"/mine.*; do
  [ -f "$_mf" ] && _restore_pending=1
done
for _rf in "$RUNDIR/settings.bak" "$RUNDIR/backup.tsv" "$RUNDIR/ppm.saved" \
           "$RUNDIR/joyose.bak" "$RUNDIR/zram.applied" "$RUNDIR/gpu.state"; do
  [ -f "$_rf" ] && _restore_pending=1
done
if [ "$_restore_pending" -eq 1 ]; then
  # 只清理运行态/临时标记；settings.bak、backup.tsv、ppm.saved、mine.*、gpu.state、
  # joyose.bak、zram.applied 等恢复依据全部保留，供人工排查/后续恢复。
  rm -f "$RUNDIR/scened.pid" "$RUNDIR/disabled" "$RUNDIR/user.disabled" \
        "$RUNDIR/guard.disabled" "$RUNDIR/boot_count" \
        "$RUNDIR/boot.post_fs_id" "$RUNDIR/boot.service_id" "$RUNDIR/boot.completed_id" \
        "$RUNDIR/boot.applied_id" "$RUNDIR/boot.stage" "$RUNDIR/last_apply.ok" \
        "$RUNDIR/refresh.stamp" "$RUNDIR/state" "$RUNDIR/scene" 2>/dev/null
  echo "[$(date '+%m-%d %H:%M:%S')] [uninstall] 部分恢复未确认，已保留 settings/backup/ppm/mine/gpu/joyose/zram 恢复依据供排查" >> "$RUNDIR/log/module.log" 2>/dev/null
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
