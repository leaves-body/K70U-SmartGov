#!/system/bin/sh
# ==========================================================
#  tune.sh <balanced|powersave|performance|boot>
#  退出封顶时恢复首次写入前快照，避免无条件写硬件最大值覆盖 OEM 当前有效限制。
# ==========================================================
MODDIR=${0%/*}
export K70U_ROOT=$(dirname "$MODDIR")
. "$MODDIR/common.sh"

# v2.1.11：并发应用互斥锁，防止守护进程 apply 与 App 手动切档并发互踩临时文件
_APPLY_LOCK="$RUNDIR/apply.lock"
_APPLY_OWN=0
_al_tries=0
while :; do
  if mkdir "$_APPLY_LOCK" 2>/dev/null; then
    _APPLY_OWN=1
    break
  fi
  if [ -r "$_APPLY_LOCK/pid" ]; then
    _al_pid=$(head -n 1 "$_APPLY_LOCK/pid" 2>/dev/null | tr -cd '0-9')
    if [ -z "$_al_pid" ] || ! _pid_is_shell "$_al_pid"; then
      rm -rf "$_APPLY_LOCK" 2>/dev/null
      continue
    fi
  else
    # 无 pid 文件：可能是 mkdir 后的极短窗口，也可能是崩溃残留；超过 3 秒视为陈旧锁清理
    _al_mt=$(stat -c %Y "$_APPLY_LOCK" 2>/dev/null)
    _al_now=$(date +%s 2>/dev/null)
    case "$_al_mt:$_al_now" in
      *[!0-9:]*) ;;
      *)
        if [ $((_al_now - _al_mt)) -ge 3 ]; then
          rm -rf "$_APPLY_LOCK" 2>/dev/null
          continue
        fi
        ;;
    esac
  fi
  _al_tries=$((_al_tries + 1))
  [ "$_al_tries" -ge 100 ] && break
  sleep 0.1
done
if [ "$_APPLY_OWN" = "1" ]; then
  printf '%s\n' "$$" > "$_APPLY_LOCK/pid" 2>/dev/null || {
    rmdir "$_APPLY_LOCK" 2>/dev/null
    log error "无法记录调参锁所有者，拒绝执行"
    exit 75
  }
  _release_apply_lock() {
    rm -f "$RUNDIR/policies.tmp.$$" "$RUNDIR/policies.tmp.$$.s" "$RUNDIR/nodes.state.tmp.$$" 2>/dev/null
    _lock_pid=$(head -n 1 "$_APPLY_LOCK/pid" 2>/dev/null | tr -cd '0-9')
    [ "$_lock_pid" = "$$" ] && rm -f "$_APPLY_LOCK/pid" 2>/dev/null && rmdir "$_APPLY_LOCK" 2>/dev/null
  }
  trap '_release_apply_lock' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
else
  log warn "apply 互斥锁等待超时，拒绝无锁执行"
  printf '调参任务繁忙，等待超时；本次未修改参数，请稍后重试\n' >&2
  exit 75
fi

P=$1
case "$P" in
  balanced|powersave|performance|game_sustain|boot) ;;
  *) P=balanced ;;
esac
[ "$P" = "boot" ] && P=balanced

module_disabled && { printf '模块已停用，未写入任何参数\n'; exit 0; }
if ! device_ok; then
  log warn "机型不匹配，跳过全部调参（安全降级）"
  printf '机型不匹配：未写入任何参数\n'
  exit 0
fi

# ---- 簇发现与严格拓扑校验（v2.2.6）：要求 3 个不重叠且频点可区分的独立簇 ----
CPUBASE=${SMARTGOV_CPUBASE:-/sys/devices/system/cpu/cpufreq}
PLIST=$RUNDIR/policies.tmp.$$
: > "$PLIST" 2>/dev/null
CPU_TOPO_OK=0
CPU_TOPO_REASON=init
EFF=''
BIG=''
PRI=''

_expand_cpu_list() {
  _raw=$1
  _out=''
  [ -z "$_raw" ] && return 1
  _norm=$(printf '%s' "$_raw" | tr ',' ' ')
  for _tok in $_norm; do
    case "$_tok" in
      *-*)
        _a=${_tok%%-*}; _b=${_tok#*-}
        case "$_a:$_b" in ''|*[!0-9:]*) return 1 ;; esac
        [ -z "$_a" ] || [ -z "$_b" ] || [ "$_a" -gt "$_b" ] || [ "$_b" -gt 128 ] && return 1
        _i=$_a
        while [ "$_i" -le "$_b" ]; do
          _out="$_out $_i"
          _i=$((_i + 1))
        done
        ;;
      *)
        case "$_tok" in ''|*[!0-9]*) return 1 ;; esac
        [ "$_tok" -gt 128 ] && return 1
        _out="$_out $_tok"
        ;;
    esac
  done
  [ -n "$_out" ] || return 1
  printf '%s' "$_out"
  return 0
}

_seen_cpus=' '
_topo_err=''
_pol_cnt=0
for p in "$CPUBASE"/policy[0-9]*; do
  [ -d "$p" ] || continue
  _pol_cnt=$((_pol_cnt + 1))
  IFS= read -r f < "$p/cpuinfo_max_freq" 2>/dev/null || f=''
  f=${f%%$'\r'*}
  case "$f" in
    ''|*[!0-9]*) _topo_err="unreadable_max_freq:${p##*/}"; break ;;
  esac
  [ "$f" -gt 0 ] || { _topo_err="zero_max_freq:${p##*/}"; break; }

  _rcpus=''
  if [ -r "$p/related_cpus" ]; then
    IFS= read -r _rcpus < "$p/related_cpus" 2>/dev/null || _rcpus=''
  fi
  _rcpus=${_rcpus%%$'\r'*}
  if [ -z "$_rcpus" ] && [ -r "$p/affected_cpus" ]; then
    IFS= read -r _rcpus < "$p/affected_cpus" 2>/dev/null || _rcpus=''
    _rcpus=${_rcpus%%$'\r'*}
  fi
  _exp=$(_expand_cpu_list "$_rcpus") || { _topo_err="empty_or_bad_cpus:${p##*/}"; break; }
  for _cid in $_exp; do
    case "$_seen_cpus" in
      *" $_cid "*) _topo_err="overlap_cpu_${_cid}:${p##*/}"; break 2 ;;
    esac
    _seen_cpus="${_seen_cpus}${_cid} "
  done
  printf '%s %s\n' "$f" "$p" >> "$PLIST"
done

if [ -n "$_topo_err" ]; then
  CPU_TOPO_OK=0
  CPU_TOPO_REASON=$_topo_err
elif [ "$_pol_cnt" -ne 3 ]; then
  CPU_TOPO_OK=0
  CPU_TOPO_REASON="policy_count_${_pol_cnt}_expect_3"
else
  sort -n "$PLIST" > "$PLIST.s" 2>/dev/null && mv -f "$PLIST.s" "$PLIST"
  _f1=$(sed -n '1p' "$PLIST" 2>/dev/null | awk '{print $1}')
  EFF=$(sed -n '1p' "$PLIST" 2>/dev/null | awk '{print $2}')
  _f2=$(sed -n '2p' "$PLIST" 2>/dev/null | awk '{print $1}')
  BIG=$(sed -n '2p' "$PLIST" 2>/dev/null | awk '{print $2}')
  _f3=$(sed -n '3p' "$PLIST" 2>/dev/null | awk '{print $1}')
  PRI=$(sed -n '3p' "$PLIST" 2>/dev/null | awk '{print $2}')
  if [ -z "$EFF" ] || [ -z "$BIG" ] || [ -z "$PRI" ] || [ "$EFF" = "$BIG" ] || [ "$BIG" = "$PRI" ] || [ "$EFF" = "$PRI" ]; then
    CPU_TOPO_OK=0
    CPU_TOPO_REASON="duplicate_or_missing_policy"
  elif [ "${_f1:-0}" -ge "${_f2:-0}" ] || [ "${_f2:-0}" -ge "${_f3:-0}" ]; then
    CPU_TOPO_OK=0
    CPU_TOPO_REASON="indistinguishable_freq:${_f1:-0}_${_f2:-0}_${_f3:-0}"
  else
    CPU_TOPO_OK=1
    CPU_TOPO_REASON="ok:${EFF##*/}/${BIG##*/}/${PRI##*/}"
  fi
fi

if [ "$CPU_TOPO_OK" != "1" ]; then
  EFF=''; BIG=''; PRI=''
  warn_always "CPU 拓扑校验失败($CPU_TOPO_REASON): 跳过 CPU 限频、A720 地板与 cpuset 绑定（不猜簇、不误写）"
fi

if ! is_on "$(cfg_get PPM_LOCK 1)"; then
  if [ -s "$RUNDIR/ppm.saved" ] || mine_get "ppm.0" >/dev/null 2>&1 || mine_get "ppm.1" >/dev/null 2>&1 || mine_get "ppm.2" >/dev/null 2>&1; then
    ppm_restore
  fi
fi

freq_list() {
  tr ' ' '\n' < "$1" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | uniq
}

# v2.2.6：判断 cpuset 列表 a 是否为 b 的子集（用于只允许收紧、不允许放宽）
_cpuset_subset() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    n = split(a, p, ",")
    for (i = 1; i <= n; i++) {
      if (p[i] ~ /^[0-9]+$/) { A[p[i] + 0] = 1 }
      else if (p[i] ~ /^[0-9]+-[0-9]+$/) {
        split(p[i], r, "-")
        for (j = r[1] + 0; j <= r[2] + 0; j++) A[j] = 1
      } else exit 2
    }
    m = split(b, q, ",")
    for (i = 1; i <= m; i++) {
      if (q[i] ~ /^[0-9]+$/) { B[q[i] + 0] = 1 }
      else if (q[i] ~ /^[0-9]+-[0-9]+$/) {
        split(q[i], s, "-")
        for (j = s[1] + 0; j <= s[2] + 0; j++) B[j] = 1
      } else exit 2
    }
    for (x in A) if (!(x in B)) exit 1
    exit 0
  }' 2>/dev/null
}

# cap_pct：按百分比封顶，向下吸附到实际频点（来自 Soc智能限频 的精确算法）
#   pct=100 -> 解除封顶还原原值；pct<100 -> 吸附频点后只降不升
cap_pct() {
  p=$1; pct=$2; floor_khz=${3:-0}
  [ "$pct" -ge 100 ] && { release_cap "$p"; return 0; }
  [ "$pct" -le 0 ] && return 0
  IFS= read -r hwmax < "$p/cpuinfo_max_freq" 2>/dev/null || return 0
  hwmax=${hwmax%%$'\r'*}
  case "$hwmax" in ''|*[!0-9]*) return 0 ;; esac
  target=$((hwmax * pct / 100))
  [ "$floor_khz" -gt 0 ] && [ "$target" -lt "$floor_khz" ] && target=$floor_khz
  af=$p/scaling_available_frequencies
  if [ -f "$af" ]; then
    best=0
    for f in $(freq_list "$af"); do
      [ "$f" -le "$target" ] && [ "$f" -gt "$best" ] && best=$f
    done
    [ "$best" -gt 0 ] && target=$best
  fi
  IFS= read -r cur < "$p/scaling_max_freq" 2>/dev/null || return 0
  cur=${cur%%$'\r'*}
  case "$cur" in ''|*[!0-9]*) return 0 ;; esac
  [ "$target" -gt "$hwmax" ] && target=$hwmax
  _mkey="cpu.${p##*/}"
  _mine=$(mine_get "$_mkey")
  if [ "$cur" = "$target" ]; then
    # v2.1.11：仅当原本已有我方归属记录（或处于硬件满血）时才续记，绝不冒领原厂温控恰好压到同频点的限制
    if [ -n "$_mine" ] || [ "$cur" = "$hwmax" ]; then
      mine_set "$_mkey" "$target"
    fi
    return 0
  fi
  # v2.1.6 严格归属判断（与 PPM 口径统一）：
  # 当前上限低于目标时，仅当 cur == _mine（确由本模块省电/低档设下）才允许抬升；
  # 否则（无记录或原厂已改写为其他低频）严格让位返回 2。
  if [ "$cur" -gt 0 ] && [ "$cur" -lt "$target" ]; then
    if [ -z "$_mine" ] || [ "$cur" != "$_mine" ]; then
      warn_always "CPU 让位: ${p##*/} 当前 $((cur / 1000))MHz 非我方记录(${_mine:-无})且低于目标 $((target / 1000))MHz，保持原厂限制"
      return 2
    fi
  fi
  if w "$p/scaling_max_freq" "$target"; then
    mine_set "$_mkey" "$target"
    return 0
  fi
  return 1
}

gov_dir() {
  _p=$1
  IFS= read -r _g < "$_p/scaling_governor" 2>/dev/null || _g=''
  _g=${_g%%$'\r'*}
  for _d in "$_p/$_g" "$_p/sugov_ext" "$_p/schedutil" "$_p/sched_pixel"; do
    [ -n "$_d" ] && [ -d "$_d" ] && { printf '%s' "$_d"; return 0; }
  done
  return 1
}

# release_cap：解除本模块施加的封顶（恢复到硬件上限 cpuinfo_max_freq，不再写回陈旧 backup.tsv）
# 参数: $1=policy路径  $2=1 表示刚才清除了本模块施加的 PPM 锁（允许放行恢复）
release_cap() {
  _p=$1
  _force_ppm=${2:-0}
  _rkey="cpu.${_p##*/}"
  IFS= read -r _rcur < "$_p/scaling_max_freq" 2>/dev/null || _rcur=''
  _rcur=${_rcur%%$'\r'*}
  IFS= read -r _rhw < "$_p/cpuinfo_max_freq" 2>/dev/null || _rhw=''
  _rhw=${_rhw%%$'\r'*}
  _rmine=$(mine_get "$_rkey" 2>/dev/null) || _rmine=''
  if [ -n "$_rmine" ]; then
    if [ -z "$_rcur" ] || [ "$_rcur" != "$_rmine" ]; then
      warn_always "放宽让位: ${_p##*/} 当前(${_rcur:-不可读})与我方记录($_rmine)不一致，原厂限制优先"
      mine_del "$_rkey"
      return 0
    fi
  elif [ "$_force_ppm" != "1" ] && [ -n "$_rcur" ]; then
    case "$_rcur:$_rhw" in *[!0-9:]*) ;; *)
      if [ -n "$_rhw" ] && [ "$_rcur" -gt 0 ] && [ "$_rcur" -lt "$_rhw" ]; then
        warn_always "放宽跳过: ${_p##*/} 存在非我方限制 $((_rcur / 1000))MHz，保持不动"
        return 0
      fi
      ;;
    esac
  fi
  # v2.2.6：释放目标写回首次写入前原值，而不是硬件满血。
  # 用 hwmax 会越过原厂/系统当时的上限；只有原值快照缺失/非法时才回退 hwmax。
  _rtgt=$(node_orig "$_p/scaling_max_freq" 2>/dev/null) || _rtgt=''
  case "$_rtgt" in
    ''|*[!0-9]*)
      _rtgt=$_rhw
      case "$_rtgt" in
        ''|*[!0-9]*)
          warn_always "放宽失败: ${_p##*/} 缺少有效原值快照且硬件上限不可读，保留归属记录"
          return 1
          ;;
        *) warn_always "放宽回退: ${_p##*/} 缺少有效原值快照，使用硬件满血 $_rtgt" ;;
      esac
      ;;
    *)
      # 快照高于当前硬件上限时截断到硬件上限，绝不写入超过 hwmax 的值。
      if [ -n "$_rhw" ] && [ "$_rtgt" -gt "$_rhw" ] 2>/dev/null; then
        _rtgt=$_rhw
      fi
      ;;
  esac
  case "$_rtgt" in ''|*[!0-9]*) return 1 ;; esac
  # 释放只允许上调/不变，绝不把当前值反向下调（例如 A720 地板高于原值）
  if [ -n "$_rcur" ] && [ "$_rtgt" -lt "$_rcur" ] 2>/dev/null; then
    warn_always "放宽跳过: ${_p##*/} 目标 $_rtgt 低于当前 $_rcur，避免反向下调"
    return 0
  fi
  w "$_p/scaling_max_freq" "$_rtgt"
  _rel_wrc=$?
  if [ "$_rel_wrc" -ne 0 ]; then
    warn_always "放宽写入失败: ${_p##*/} 目标 $_rtgt (rc=$_rel_wrc)，保留归属记录以便重试"
    return 1
  fi
  mine_del "$_rkey"
  return 0
}

# 兼容旧接口
uncap_freq() { release_cap "$1"; }

# ---- 1. CPU：分簇 rate limit（仅省电档）+ 软性频率封顶 ----
apply_pol() {
  p=$1
  role=$2
  # 百分比封顶（天玑9300+ 全大核实测调校，来自 Soc 能效曲线数据）
  # v2.0.7 流畅度回调：v2.0.6 封顶太狠（BIG 55%/PRI 50%），打字键盘都卡——
  # 输入弹字、自动补全都是突发负载，1.5GHz 吃不住。回调到中间值：
  # 比 v2.0.5 省电（仍收 8-35%），比 v2.0.6 流畅（多留 300-500MHz 余量）。
  case "$P:$role" in
    game_sustain:eff)   PCT=$(num "$(cfg_get GAME_SUSTAIN_LITTLE_PCT 100)") ;;
    game_sustain:big)   PCT=$(num "$(cfg_get GAME_SUSTAIN_MID_PCT 95)") ;;
    game_sustain:prime) PCT=$(num "$(cfg_get GAME_SUSTAIN_BIG_PCT 90)") ;;
    balanced:eff)     PCT=$(num "$(cfg_get BAL_PCT_LITTLE 92)") ;;
    balanced:big)     PCT=$(num "$(cfg_get BAL_PCT_MID 65)") ;;
    balanced:prime)   PCT=$(num "$(cfg_get BAL_PCT_BIG 60)") ;;
    powersave:eff)    PCT=$(num "$(cfg_get POW_PCT_LITTLE 80)") ;;
    powersave:big)    PCT=$(num "$(cfg_get POW_PCT_MID 50)") ;;
    powersave:prime)  PCT=$(num "$(cfg_get POW_PCT_BIG 45)") ;;
    *)                PCT=100 ;;
  esac

  d=$(gov_dir "$p")
  if [ -n "$d" ]; then
    up=$d/up_rate_limit_us
    down=$d/down_rate_limit_us
    if [ "$P" = "powersave" ]; then
      target=$(num "$(cfg_get POWERSAVE_UP_RATE_US 0)")
      if [ "$target" -gt 0 ] && [ -f "$up" ]; then
        node_backup "$up"
        IFS= read -r cur_up < "$up" 2>/dev/null || cur_up=''
        cur_up=${cur_up%%$'\r'*}
        if [ "$cur_up" != "$target" ]; then
          printf '%s\n' "$target" > "$up" 2>/dev/null
          IFS= read -r got < "$up" 2>/dev/null || got=''
          got=${got%%$'\r'*}
          if [ "$got" != "$target" ]; then
            log warn "rate limit 回读不符(写 $target 读 $got)，还原原值"
            rw "$up"
          else
            log set "$up = $target"
          fi
        fi
      elif [ -f "$up" ]; then
        # 0 = 不限速升频：还原备份值，清除旧版 8000us 限速残留（限速拖慢升频反而掉帧更耗电）
        rw "$up"
      fi
    else
      [ -f "$up" ] && rw "$up"
    fi
    [ -f "$down" ] && rw "$down"
    [ -f "$d/rate_limit_us" ] && rw "$d/rate_limit_us"
  fi

  case "$role" in
    eff)   cidx=0 ;;
    big)   cidx=1 ;;
    prime) cidx=2 ;;
    *)     cidx=0 ;;
  esac

  _eff_floor=0
  if [ "$role" = "eff" ] && [ "$P" != "performance" ]; then
    _eff_floor=$(num "$(cfg_get CPU_FLOOR_MHZ 1400)")
    [ "$_eff_floor" -gt 0 ] && _eff_floor=$((_eff_floor * 1000)) || _eff_floor=0
  fi

  if [ "$PCT" -lt 100 ]; then
    if cap_pct "$p" "$PCT" "$_eff_floor"; then
      # v2.1.2：ppm_set_max 内部执行单簇备份、原厂让位检测与 mine.ppm.<cidx> 记账
      if is_on "$(cfg_get PPM_LOCK 1)"; then
        _pm=$(mine_get "cpu.${p##*/}")
        case "$_pm" in ''|*[!0-9]*) ;; *)
          ppm_set_max "$cidx" "$_pm"
          ;;
        esac
      fi
    else
      _cap_rc=$?
      # 2=原厂限制优先，属于正常让位；1=写入/校验失败，必须上报，不能静默当成功。
      [ "$_cap_rc" -ne 2 ] && _TUNE_FAIL=1
      # cap_pct 让位或未写入：若之前我方在该簇加过 PPM 锁，按归属安全解除以免阻挡原厂恢复
      if is_on "$(cfg_get PPM_LOCK 1)" && mine_get "ppm.$cidx" >/dev/null 2>&1; then
        ppm_restore_max "$cidx"
      fi
    fi
  else
    # v2.0.14/v2.1.2：必须先按归属解除本模块 PPM 锁，再恢复 scaling_max_freq
    _had_ppm=0
    if is_on "$(cfg_get PPM_LOCK 1)"; then
      mine_get "ppm.$cidx" >/dev/null 2>&1 && _had_ppm=1
      ppm_restore_max "$cidx"
    fi
    release_cap "$p" "$_had_ppm" || _TUNE_FAIL=1
  fi
}

_TUNE_FAIL=0
if [ "$CPU_TOPO_OK" = "1" ]; then
  apply_pol "$EFF" eff
  apply_pol "$BIG" big
  apply_pol "$PRI" prime
fi

# A720 硬下限保护（v2.1.2：适配频点向上吸附 + PPM 让位检查 + 写后回读检测）
FLOOR=$(num "$(cfg_get CPU_FLOOR_MHZ 1400)")
_floor_status="disabled|off"
if [ "$CPU_TOPO_OK" != "1" ]; then
  _floor_status="skipped|topology_invalid:$CPU_TOPO_REASON"
elif [ "$FLOOR" -gt 0 ] && [ -d "$EFF" ]; then
  _floor_khz=$((FLOOR * 1000))
  _eff_hw=$(read1 "$EFF/cpuinfo_max_freq" 2>/dev/null) || _eff_hw=0
  case "$_eff_hw" in ''|*[!0-9]*) _eff_hw=0 ;; esac
  [ "$_eff_hw" -gt 0 ] && [ "$_floor_khz" -gt "$_eff_hw" ] && _floor_khz=$_eff_hw
  if [ -f "$EFF/scaling_available_frequencies" ]; then
    _fbest=0
    for _ff in $(freq_list "$EFF/scaling_available_frequencies"); do
      if [ "$_ff" -ge "$_floor_khz" ]; then
        _fbest=$_ff
        break
      fi
    done
    [ "$_fbest" -gt 0 ] && _floor_khz=$_fbest
  fi
  if [ "$P" = "performance" ]; then
    _floor_status="ok|perf_unrestricted"
  else
    IFS= read -r mx < "$EFF/scaling_max_freq" 2>/dev/null || mx=0
    mx=${mx%%$'\r'*}
    case "$mx" in ''|*[!0-9]*) mx=0 ;; esac
    if [ "$mx" -ge "$_floor_khz" ]; then
      _floor_status="ok|$((mx / 1000))MHz"
    elif [ "$mx" -gt 0 ]; then
      _cmine=$(mine_get "cpu.${EFF##*/}")
      if [ -n "$_cmine" ] && [ "$mx" -ge "$_cmine" ]; then
        _ppm_rc=0
        if is_on "$(cfg_get PPM_LOCK 1)" && [ -f "$PPM_MAX" ]; then
          ppm_set_max 0 "$_floor_khz"
          _ppm_rc=$?
        fi
        if [ "$_ppm_rc" -eq 2 ]; then
          _floor_status="yield|ppm_oem"
          warn_always "A720 地板让位: PPM 存在原厂限制，跳过抬频"
        elif [ "$_ppm_rc" -ne 0 ]; then
          _floor_status="failed|ppm_err"
          warn_always "A720 地板跳过: PPM 写入校验失败(rc=$_ppm_rc)，未强行抬频"
        else
          w "$EFF/scaling_max_freq" "$_floor_khz"
          _got_mx=$(read1 "$EFF/scaling_max_freq" 2>/dev/null) || _got_mx=0
          case "$_got_mx" in ''|*[!0-9]*) _got_mx=0 ;; esac
          if [ "$_got_mx" -ge "$_floor_khz" ]; then
            mine_set "floor.${EFF##*/}" "$_got_mx"
            mine_set "cpu.${EFF##*/}" "$_got_mx"
            _floor_status="ok|$((_got_mx / 1000))MHz"
            log set "A720 floor: ${EFF##*/} -> $((_got_mx / 1000))MHz"
          else
            _floor_status="mismatch|want=$((_floor_khz / 1000))MHz,got=$((_got_mx / 1000))MHz"
            warn_always "A720 地板写入未生效: ${EFF##*/} 期望 $((_floor_khz / 1000))MHz 实读 $((_got_mx / 1000))MHz"
          fi
        fi
      else
        _floor_status="yield|oem_$((mx / 1000))MHz"
        warn_always "A720 地板让位: ${EFF##*/} 当前 $((mx / 1000))MHz 低于地板 $((_floor_khz / 1000))MHz，原厂限制优先"
      fi
    else
      _floor_status="unsupported|unreadable"
    fi
  fi
fi

case "$_floor_status" in
  failed*|mismatch*) _TUNE_FAIL=1 ;;
esac

# v2.0.18：uclamp 写入回读验证。实测 doctor 里 uclamp 全为 0/max/lat0，
# 旧版 w() 写完不回读，内核拒绝或被其他模块（ZenCore/UIboost）改回都无感知。
# 先写整数格式，回读不符再试小数格式（cpu.uclamp.* 回读为 0.00 形式），
# 仍不符写 guard 日志，便于定位是内核拒绝还是外部改回。
uclamp_w() {
  _uw_f=$1; _uw_v=$2
  [ -f "$_uw_f" ] || return 0
  w "$_uw_f" "$_uw_v" >/dev/null 2>&1
  IFS= read -r _uw_got < "$_uw_f" 2>/dev/null || _uw_got=''
  _uw_got=${_uw_got%%$'\r'*}
  case "$_uw_got" in "$_uw_v"|"$_uw_v.00"|"$_uw_v.0") return 0 ;; esac
  case "$_uw_v" in
    ''|*[!0-9]*) ;;
    *)
      w "$_uw_f" "$_uw_v.00" >/dev/null 2>&1
      IFS= read -r _uw_got < "$_uw_f" 2>/dev/null || _uw_got=''
      _uw_got=${_uw_got%%$'\r'*}
      case "$_uw_got" in "$_uw_v"|"$_uw_v.00"|"$_uw_v.0") return 0 ;; esac
      ;;
  esac
  warn_always "uclamp 写入未生效: $_uw_f 写 $_uw_v 回读 ${_uw_got:-空}（内核拒绝或被其他模块改回）"
  return 1
}

# ---- 2. Scheduler / cgroup ----
case "$P" in
  # uclamp 分级控功耗（v2.0.7 流畅度回调）：
  #   system-background 限 SBMAX 防系统服务满血跑
  #   background 限 BMAX 防后台霸占大核
  #   top-app 用 TMIN/LAT=1 保 UI 响应 + race-to-idle
  #   v2.0.7: TMIN 10->28——打字键盘卡的主因，uclamp.min=10 让调度器
  #   觉得前台"不需要性能"，弹字/补全都拿不到足够算力。28 保证输入秒响应。
  # v2.0.14 修复：GKI 6.1 cpu.uclamp.max 为 0-100 百分比标度或 max，旧版写 500 会 EINVAL 失败，
  # 导致性能档 background/system-background 残留省电档 80 限流。
  game_sustain) TMIN=48; BMAX=60;  BOOST=5;  LAT=1; SBMAX=80 ;;
  balanced)     TMIN=28; BMAX=50;  BOOST=0;  LAT=1; SBMAX=75 ;;
  powersave)    TMIN=10; BMAX=30;  BOOST=0;  LAT=1; SBMAX=50 ;;
  performance)  TMIN=64; BMAX=max; BOOST=15; LAT=1; SBMAX=max ;;
esac

for base in /dev/cpuctl /dev/cpuctl_ksu; do
  [ -d "$base" ] || continue
  for g in top-app foreground background system-background; do
    d=$base/$g
    [ -d "$d" ] || continue
    case "$g" in
      top-app)
        [ -f "$d/cpu.uclamp.max" ] && uclamp_w "$d/cpu.uclamp.max" max
        [ -f "$d/cpu.uclamp.min" ] && uclamp_w "$d/cpu.uclamp.min" "$TMIN"
        [ -f "$d/cpu.uclamp.latency_sensitive" ] && uclamp_w "$d/cpu.uclamp.latency_sensitive" "$LAT"
        ;;
      foreground)
        [ -f "$d/cpu.uclamp.max" ] && uclamp_w "$d/cpu.uclamp.max" max
        ;;
      background)
        [ -f "$d/cpu.uclamp.min" ] && uclamp_w "$d/cpu.uclamp.min" 0
        [ -f "$d/cpu.uclamp.max" ] && uclamp_w "$d/cpu.uclamp.max" "$BMAX"
        ;;
      system-background)
        [ -f "$d/cpu.uclamp.max" ] && uclamp_w "$d/cpu.uclamp.max" "$SBMAX"
        [ -f "$d/cpu.uclamp.min" ] && uclamp_w "$d/cpu.uclamp.min" 0
        ;;
    esac
  done
done

for base in /dev/stune /dev/stune_ksu; do
  [ -d "$base" ] || continue
  for g in top-app foreground background; do
    d=$base/$g
    [ -d "$d" ] || continue
    [ -f "$d/schedtune.boost" ] && w "$d/schedtune.boost" "$BOOST"
    [ -f "$d/schedtune.prefer_idle" ] && w "$d/schedtune.prefer_idle" 0
  done
done

apply_cpuset() {
  IFS= read -r eff_cpus < "$EFF/related_cpus" 2>/dev/null || eff_cpus=''
  eff_cpus=${eff_cpus%%$'\r'*}
  [ -z "$eff_cpus" ] && { IFS= read -r eff_cpus < "$EFF/affected_cpus" 2>/dev/null || eff_cpus=''; eff_cpus=${eff_cpus%%$'\r'*}; }
  printf '%s' "$eff_cpus" | grep -qE '^[0-9 -]+$' || return 0
  [ -z "$eff_cpus" ] && return 0
  set -- $eff_cpus
  first=$1; last=$1; cnt=0
  for c in "$@"; do last=$c; cnt=$((cnt + 1)); done
  if [ "$cnt" -eq 1 ]; then range="$first"; else range="$first-$last"; fi

  for g in background system-background restricted; do
    f=/dev/cpuset/$g/cpus
    [ -f "$f" ] || continue
    case "$g" in
      background)
        if [ "$P" = "performance" ] || [ "$P" = "game_sustain" ]; then
          rw "$f"
        else
          IFS= read -r _bcur < "$f" 2>/dev/null || _bcur=''
          _bcur=$(printf '%s' "$_bcur" | tr -d ' \r')
          if [ "$_bcur" = "$range" ]; then
            :
          else
            _borig=$(node_orig "$f" 2>/dev/null) || _borig=''
            if { [ -n "$_borig" ] && [ "$_borig" = "$range" ]; } || _cpuset_subset "$range" "$_bcur"; then
              node_backup "$f"
              w "$f" "$range"
            else
              log warn "background cpuset 非我方原值(${_borig:-无})且目标不比当前更窄，跳过放宽"
            fi
          fi
        fi
        ;;
      system-background)
        dflt=$(cfg_get CPUSET_SYSBG "0-6")
        IFS= read -r cur < "$f" 2>/dev/null || cur=''
        cur=$(printf '%s' "$cur" | tr -d ' \r')
        if [ "$P" = "performance" ] || [ "$P" = "game_sustain" ]; then
          rw "$f"
        elif [ "$cur" != "$dflt" ]; then
          # v2.2.6：只有 backup.tsv 记录的原厂值就是 dflt 时才允许恢复，
          # 避免原厂/其他温控模块收窄 cpuset 后被本模块重新放宽。
          _cset_orig=$(node_orig "$f" 2>/dev/null) || _cset_orig=''
          if [ -n "$_cset_orig" ] && [ "$_cset_orig" = "$dflt" ]; then
            node_backup "$f"
            w "$f" "$dflt"
          elif _cpuset_subset "$dflt" "$cur"; then
            # 目标比当前更窄：允许收紧，不允许把原厂收窄的 cpuset 放宽
            node_backup "$f"
            w "$f" "$dflt"
          else
            log warn "system-background cpuset 非我方原值(${_cset_orig:-无})且目标不比当前更窄，跳过放宽"
          fi
        fi
        ;;
      *)
        rw "$f"
        ;;
    esac
  done
}
[ "$CPU_TOPO_OK" = "1" ] && apply_cpuset

# ---- 3. Memory / writeback ----
case "$P" in
  game_sustain) SW=100; DWB=1500; DE=3000; VFS=100; RA=128 ;;
  balanced)    SW=100; DWB=1500; DE=3000; VFS=100; RA=128 ;;
  powersave)   SW=80;  DWB=3000; DE=6000; VFS=120; RA=64 ;;
  performance) SW=100; DWB=500;  DE=1500; VFS=80;  RA=256 ;;
esac
# 开发者 ZRAM 微调接管期间，场景档不得覆盖用户明确设置的 swappiness。
if ! { is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DEV_ZRAM_ENABLE 0)"; }; then
  w /proc/sys/vm/swappiness "$SW"
fi
w /proc/sys/vm/dirty_writeback_centisecs "$DWB"
w /proc/sys/vm/dirty_expire_centisecs "$DE"
w /proc/sys/vm/vfs_cache_pressure "$VFS"

# ---- 4. Storage / network ----
for q in /sys/block/*/queue; do
  b=${q%/queue}
  b=${b##*/}
  case "$b" in loop*|ram*|zram*|dm-*) continue ;; esac
  [ -f "$q/add_random" ] && w "$q/add_random" 0
  [ -f "$q/read_ahead_kb" ] && w "$q/read_ahead_kb" "$RA"
done
w /proc/sys/net/ipv4/tcp_moderate_rcvbuf 1
# v2.1.1：不再压低 tcp_rmem/tcp_wmem（5G/Wi-Fi 7 下压小窗口会拉长射频工作时间反而更耗电），
# 若旧版曾备份过这两个节点则顺手还原为系统默认。
rw /proc/sys/net/ipv4/tcp_rmem >/dev/null 2>&1
rw /proc/sys/net/ipv4/tcp_wmem >/dev/null 2>&1

# ---- 4b. MT6989 FPSGO / GED 余量 / MIgT 联动（v2.1.2：写入回读验证 + 节点状态落盘）----
NODES_STATE=$RUNDIR/nodes.state
NODES_TMP=$RUNDIR/nodes.state.tmp.$$
: > "$NODES_TMP" 2>/dev/null
if [ "$CPU_TOPO_OK" = "1" ]; then
  printf 'cpu_topology=ok|%s\n' "$CPU_TOPO_REASON" >> "$NODES_TMP" 2>/dev/null
else
  printf 'cpu_topology=invalid|%s\n' "$CPU_TOPO_REASON" >> "$NODES_TMP" 2>/dev/null
fi
printf 'a720_floor=%s\n' "$_floor_status" >> "$NODES_TMP" 2>/dev/null

mtk_val_match() {
  _mv_want=$1; _mv_got=$2
  [ "$_mv_got" = "$_mv_want" ] && return 0
  case "$_mv_want:$_mv_got" in
    1:Y|1:y|0:N|0:n) return 0 ;;
  esac
  return 1
}

mtk_node_w() {
  _mn_key=$1; _mn_path=$2; _mn_want=$3
  if [ ! -f "$_mn_path" ]; then
    printf '%s=unsupported|missing\n' "$_mn_key" >> "$NODES_TMP" 2>/dev/null
    return 1
  fi
  if ! w "$_mn_path" "$_mn_want"; then
    _mn_got=$(read1 "$_mn_path" 2>/dev/null) || _mn_got=''
    printf '%s=failed|write_err:%s\n' "$_mn_key" "${_mn_got:-na}" >> "$NODES_TMP" 2>/dev/null
    warn_always "MTK 节点写入失败: $_mn_path 期望=$_mn_want 实读=${_mn_got:-空}"
    return 1
  fi
  _mn_got=$(read1 "$_mn_path" 2>/dev/null) || _mn_got=''
  if mtk_val_match "$_mn_want" "$_mn_got"; then
    printf '%s=ok|%s\n' "$_mn_key" "$_mn_got" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  printf '%s=mismatch|want=%s,got=%s\n' "$_mn_key" "$_mn_want" "${_mn_got:-empty}" >> "$NODES_TMP" 2>/dev/null
  warn_always "MTK 节点回读不符: $_mn_path 写 $_mn_want 读 ${_mn_got:-空}（内核拒绝或参数语义不同）"
  return 1
}

mtk_node_off() {
  _mo_key=$1; _mo_path=$2
  if [ ! -f "$_mo_path" ]; then
    printf '%s=unsupported|missing\n' "$_mo_key" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  _mo_orig=$(node_orig "$_mo_path" 2>/dev/null) || _mo_orig=''
  if [ -z "$_mo_orig" ]; then
    _mo_cur=$(read1 "$_mo_path" 2>/dev/null) || _mo_cur=na
    printf '%s=disabled|untouched:%s\n' "$_mo_key" "$_mo_cur" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  rw "$_mo_path" >/dev/null 2>&1
  _mo_cur=$(read1 "$_mo_path" 2>/dev/null) || _mo_cur=''
  if mtk_val_match "$_mo_orig" "$_mo_cur"; then
    printf '%s=restored|%s\n' "$_mo_key" "$_mo_cur" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  printf '%s=restore_failed|want=%s,got=%s\n' "$_mo_key" "$_mo_orig" "${_mo_cur:-empty}" >> "$NODES_TMP" 2>/dev/null
  warn_always "MTK 节点还原失败: $_mo_path 期望 $_mo_orig 实读 ${_mo_cur:-空}"
  return 1
}

if is_on "$(cfg_get MTK_GAME_TUNE 1)"; then
  case "$P" in
    performance|game_sustain)
      _fg_gcc=1; _fg_aff=1; _ged_m=599; _migt_m=2
      ;;
    *)
      _fg_gcc=0; _fg_aff=0; _ged_m=520; _migt_m=1
      ;;
  esac
  mtk_node_w fpsgo_gcc  /sys/module/mtk_fpsgo/parameters/gcc_enable     "$_fg_gcc"
  mtk_node_w fpsgo_aff  /sys/module/mtk_fpsgo/parameters/boost_affinity "$_fg_aff"
  mtk_node_w ged_margin /sys/kernel/ged/hal/dvfs_margin_value           "$_ged_m"
  mtk_node_w migt_perf  /sys/module/migt/parameters/perf_mod            "$_migt_m"
else
  mtk_node_off fpsgo_gcc  /sys/module/mtk_fpsgo/parameters/gcc_enable
  mtk_node_off fpsgo_aff  /sys/module/mtk_fpsgo/parameters/boost_affinity
  mtk_node_off ged_margin /sys/kernel/ged/hal/dvfs_margin_value
  mtk_node_off migt_perf  /sys/module/migt/parameters/perf_mod
fi
mv -f "$NODES_TMP" "$NODES_STATE" 2>/dev/null

# ---- 5. GPU：仅省电档限频，均衡/性能档快速解除 ----
GPUSH="$MODDIR/gpu.sh"
if [ -f "$GPUSH" ]; then
  if ! sh "$GPUSH" apply "$P" >/dev/null 2>&1; then
    log warn "GPU 档位应用失败: profile=$P；未将失败误报为成功"
    _TUNE_FAIL=1
  fi
fi


# ---- 开发者模式：天玑 9300 DDR 内存总线地板 (mtk-dvfsrc-devfreq) ----
_DDR_NODE=/sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq
if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DDR_FLOOR_BOOST 0)" && [ -w "$_DDR_NODE" ]; then
  if [ "$P" = "performance" ] || [ "$P" = "game_sustain" ]; then
    node_backup "$_DDR_NODE" 2>/dev/null
    w "$_DDR_NODE" 5500000000 >/dev/null 2>&1 && printf '1\n' > "$RUNDIR/ddr_floor.active" 2>/dev/null
  else
    rw "$_DDR_NODE" >/dev/null 2>&1 || true
    rm -f "$RUNDIR/ddr_floor.active" 2>/dev/null
  fi
elif [ -f "$RUNDIR/ddr_floor.active" ]; then
  rw "$_DDR_NODE" >/dev/null 2>&1 || true
  rm -f "$RUNDIR/ddr_floor.active" 2>/dev/null
fi

if [ "$_TUNE_FAIL" = "1" ]; then
  rm -f "$RUNDIR/last_apply.ok" 2>/dev/null
  log warn "profile $P 部分参数应用失败，保留恢复记录并返回非 0"
  printf '档位 %s 部分参数应用失败，已保留恢复记录（详见 module.log）\n' "$P" >&2
  exit 1
fi
printf '%s\n' "$P" > "$STATE" 2>/dev/null
printf '%s|%s\n' "$P" "$(date +%s 2>/dev/null || echo 0)" > "$RUNDIR/last_apply.ok" 2>/dev/null
log profile "applied $P (topo=$CPU_TOPO_OK eff=${EFF:-skip} big=${BIG:-skip} prime=${PRI:-skip})"
if [ "$CPU_TOPO_OK" = "1" ]; then
  printf '已应用档位: %s | 簇: %s / %s / %s\n' "$P" "${EFF##*/}" "${BIG##*/}" "${PRI##*/}"
else
  printf '已应用档位: %s | CPU 簇校验失败已安全跳过 (%s)\n' "$P" "$CPU_TOPO_REASON"
fi
exit 0
