#!/system/bin/sh
# ==========================================================
#  tune.sh <balanced|powersave|performance|boot>
#  退出封顶时恢复首次写入前快照，避免无条件写硬件最大值覆盖 OEM 当前有效限制。
# ==========================================================
MODDIR=${0%/*}
export HYPERSERVO_ROOT=$(dirname "$MODDIR")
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
  balanced|powersave|performance|game_sustain|deep_sleep|boot) ;;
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
CPUBASE=${HYPERSERVO_CPUBASE:-/sys/devices/system/cpu/cpufreq}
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
  f=${f%%${_CR}*}
  case "$f" in
    ''|*[!0-9]*) _topo_err="unreadable_max_freq:${p##*/}"; break ;;
  esac
  [ "$f" -gt 0 ] || { _topo_err="zero_max_freq:${p##*/}"; break; }

  _rcpus=''
  if [ -r "$p/related_cpus" ]; then
    IFS= read -r _rcpus < "$p/related_cpus" 2>/dev/null || _rcpus=''
  fi
  _rcpus=${_rcpus%%${_CR}*}
  if [ -z "$_rcpus" ] && [ -r "$p/affected_cpus" ]; then
    IFS= read -r _rcpus < "$p/affected_cpus" 2>/dev/null || _rcpus=''
    _rcpus=${_rcpus%%${_CR}*}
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

# v2.4.5：支持 2/3/4 簇自适应拓扑（兼容骁龙 8 Elite 双簇、天玑 9300+/9400 三簇、骁龙 8 Gen 3 四簇）
if [ -n "$_topo_err" ]; then
  CPU_TOPO_OK=0
  CPU_TOPO_REASON=$_topo_err
elif [ "$_pol_cnt" -lt 2 ] || [ "$_pol_cnt" -gt 4 ]; then
  CPU_TOPO_OK=0
  CPU_TOPO_REASON="policy_count_${_pol_cnt}_expect_2_to_4"
else
  sort -n "$PLIST" > "$PLIST.s" 2>/dev/null && mv -f "$PLIST.s" "$PLIST"
  _f_low=$(sed -n '1p' "$PLIST" 2>/dev/null | awk '{print $1}')
  EFF=$(sed -n '1p' "$PLIST" 2>/dev/null | awk '{print $2}')
  _f_high=$(sed -n "${_pol_cnt}p" "$PLIST" 2>/dev/null | awk '{print $1}')
  PRI=$(sed -n "${_pol_cnt}p" "$PLIST" 2>/dev/null | awk '{print $2}')
  BIG=''
  if [ "$_pol_cnt" -eq 3 ]; then
    BIG=$(sed -n '2p' "$PLIST" 2>/dev/null | awk '{print $2}')
  elif [ "$_pol_cnt" -eq 4 ]; then
    _b1=$(sed -n '2p' "$PLIST" 2>/dev/null | awk '{print $2}')
    _b2=$(sed -n '3p' "$PLIST" 2>/dev/null | awk '{print $2}')
    BIG="$_b1 $_b2"
  fi
  if [ -z "$EFF" ] || [ -z "$PRI" ] || [ "$EFF" = "$PRI" ]; then
    CPU_TOPO_OK=0
    CPU_TOPO_REASON="duplicate_or_missing_policy"
  elif [ "${_f_low:-0}" -ge "${_f_high:-0}" ]; then
    CPU_TOPO_OK=0
    CPU_TOPO_REASON="indistinguishable_freq:${_f_low:-0}_${_f_high:-0}"
  else
    CPU_TOPO_OK=1
    CPU_TOPO_REASON="ok(${_pol_cnt}c):${EFF##*/}/${PRI##*/}"
  fi
fi

if [ "$CPU_TOPO_OK" != "1" ]; then
  EFF=''; BIG=''; PRI=''
  warn_always "CPU 拓扑校验失败($CPU_TOPO_REASON): 跳过 CPU 限频、A720 地板与 cpuset 绑定（不猜簇、不误写）"
fi

_pol_cidx() {
  _pc_p=$1
  _pc_i=0
  if [ -f "$PLIST" ]; then
    while read -r _pc_f _pc_dir; do
      if [ "$_pc_dir" = "$_pc_p" ]; then
        printf '%s' "$_pc_i"
        return 0
      fi
      _pc_i=$((_pc_i + 1))
    done < "$PLIST"
  fi
  return 1
}

# 切档失败总账提前初始化：PPM_LOCK 关闭时的解除失败也要计入本趟结果，
# 不能被下方 apply_pol 段的初始化清掉后假报成功。
_TUNE_FAIL=0
if ! is_on "$(cfg_get PPM_LOCK 1)"; then
  if [ -s "$RUNDIR/ppm.saved" ] || mine_get "ppm.0" >/dev/null 2>&1 || mine_get "ppm.1" >/dev/null 2>&1 || mine_get "ppm.2" >/dev/null 2>&1 || mine_get "ppm.3" >/dev/null 2>&1; then
    ppm_restore
    _ppm_rc=$?
    # rc=2 节点不存在/不可读让位（已每 boot 只记一次），不计切档失败
    if [ "$_ppm_rc" -ne 0 ] && [ "$_ppm_rc" -ne 2 ]; then
      warn_always "PPM_LOCK 关闭但 PPM 硬锁解除未确认（pending，保留 mine/快照待重试），本趟切档记部分失败"
      _TUNE_FAIL=1
    fi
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
  hwmax=${hwmax%%${_CR}*}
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
  cur=${cur%%${_CR}*}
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
  if [ "${_DEV_THERM_OVR:-0}" != "1" ] && [ "$cur" -gt 0 ] && [ "$cur" -lt "$target" ]; then
    if [ -z "$_mine" ] || [ "$cur" != "$_mine" ]; then
      log_yield "原厂优先(正常): ${p##*/} 系统当前上限 $((cur / 1000))MHz 低于模块目标 $((target / 1000))MHz，保持原厂限制"
      return 2
    fi
  fi
  _wrc=0
  w "$p/scaling_max_freq" "$target" || _wrc=$?
  if [ "$_wrc" -eq 0 ]; then
    mine_set "$_mkey" "$target"
    return 0
  elif [ "$_wrc" -eq 2 ]; then
    # 内核钳位：若实读值有效且确实比写前降低了（说明是我方写入后被内核吸附），按实读值记账归属防止焊死；
    # 若与写前相同或已被原厂压得更低，则按让位返回 2 不冒领归属。
    case "$_W_GOT" in
      ''|*[!0-9]*) return 2 ;;
    esac
    if [ "$_W_GOT" -gt 0 ] && [ "$_W_GOT" -lt "$cur" ]; then
      mine_set "$_mkey" "$_W_GOT"
      return 0
    fi
    return 2
  fi
  # v2.4.5：节点不可写/受原厂温控或 SELinux 保护时按让位处理，绝不卡死切档导致锁死在性能档
  warn_always "CPU 节点不可写/受系统保护(${p##*/}): 当前上限 $((cur / 1000))MHz，请排查是否与其他调度或温控模块冲突"
  return 2
}

gov_dir() {
  _p=$1
  IFS= read -r _g < "$_p/scaling_governor" 2>/dev/null || _g=''
  _g=${_g%%${_CR}*}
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
  _rcur=${_rcur%%${_CR}*}
  IFS= read -r _rhw < "$_p/cpuinfo_max_freq" 2>/dev/null || _rhw=''
  _rhw=${_rhw%%${_CR}*}
  _rmine=$(mine_get "$_rkey" 2>/dev/null) || _rmine=''
  if [ "${_DEV_THERM_OVR:-0}" = "1" ]; then
    :
  elif [ -n "$_rmine" ]; then
    if [ -z "$_rcur" ] || [ "$_rcur" != "$_rmine" ]; then
      log_yield "原厂优先(正常): ${_p##*/} 放宽时系统上限(${_rcur:-不可读})与上次记录($_rmine)不一致，保持原厂限制"
      mine_del "$_rkey"; mine_del "floor.${_p##*/}"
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
  if [ "${_DEV_THERM_OVR:-0}" = "1" ] && [ -n "$_rhw" ]; then
    _rtgt=$_rhw
  else
    _rtgt=$(node_orig "$_p/scaling_max_freq" 2>/dev/null) || _rtgt=''
  fi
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
  _rel_wrc=0
  w "$_p/scaling_max_freq" "$_rtgt" || _rel_wrc=$?
  if [ "$_rel_wrc" -eq 2 ]; then
    case "$_W_GOT" in
      ''|*[!0-9]*)
        warn_always "放宽钳位: ${_p##*/} 目标 $_rtgt 被内核钳位且回读无效，保留原归属记录"
        ;;
      *)
        mine_set "$_rkey" "$_W_GOT"
        warn_always "放宽钳位: ${_p##*/} 目标 $_rtgt 被内核钳位至 $_W_GOT，已同步归属记录"
        ;;
    esac
    return 0
  elif [ "$_rel_wrc" -ne 0 ]; then
    warn_always "放宽让位: ${_p##*/} 目标 $_rtgt 写入受限 (rc=$_rel_wrc)，保持当前上限与归属记录"
    return 0
  fi
  mine_del "$_rkey"; mine_del "floor.${_p##*/}"
  return 0
}

# 兼容旧接口
uncap_freq() { release_cap "$1"; }

# ---- 1. CPU：分簇 rate limit（仅省电档）+ 软性频率封顶 ----
# ultra 状态整趟只判一次（cfg_get 子 shell 不在每簇重复跑）
_ULTRA_PS=0
powersave_ultra_active && _ULTRA_PS=1
_DEV_THERM_OVR=0
is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DEV_THERM_ENABLE 0)" && _DEV_THERM_OVR=1
# A720 floor 豁免谓词：deep_sleep / powersave_ultra 全路径豁免（apply_pol 内
# floor 与下方独立硬下限块共用同一口径，防第二路径把深睡 eff 抬回 1.4GHz）
_floor_exempt() {
  [ "$P" = "deep_sleep" ] || [ "${_ULTRA_PS:-0}" = "1" ]
}
# 各簇封顶百分比（结果入 $_PCT_ROLE）：apply_pol 与跨簇护栏上限表共用，
# 保证护栏算的上限与实际下发的 PCT 永远同口径。
# 百分比封顶（天玑9300+ 全大核实测调校，来自 Soc 能效曲线数据）
# v2.0.7 流畅度回调：v2.0.6 封顶太狠（BIG 55%/PRI 50%），打字键盘都卡——
# 输入弹字、自动补全都是突发负载，1.5GHz 吃不住。回调到中间值：
# 比 v2.0.5 省电（仍收 8-35%），比 v2.0.6 流畅（多留 300-500MHz 余量）。
_pct_for_role() {
  case "$P:$1" in
    game_sustain:eff)
      # 2 簇芯片（如骁龙 8 Elite 6+2）无传统小核簇，低频簇实为性能大核簇，按中核比例控频避免倒挂
      if [ "$_pol_cnt" -eq 2 ] && [ "${_f_low:-0}" -ge 2600000 ]; then _PCT_ROLE=$(num "$(cfg_get GAME_SUSTAIN_MID_PCT 95)"); else _PCT_ROLE=$(num "$(cfg_get GAME_SUSTAIN_LITTLE_PCT 100)"); fi
      ;;
    game_sustain:big)   _PCT_ROLE=$(num "$(cfg_get GAME_SUSTAIN_MID_PCT 95)") ;;
    game_sustain:prime) _PCT_ROLE=$(num "$(cfg_get GAME_SUSTAIN_BIG_PCT 90)") ;;
    balanced:eff)
      if [ "$_pol_cnt" -eq 2 ] && [ "${_f_low:-0}" -ge 2600000 ]; then _PCT_ROLE=$(num "$(cfg_get BAL_PCT_MID 65)"); else _PCT_ROLE=$(num "$(cfg_get BAL_PCT_LITTLE 92)"); fi
      ;;
    balanced:big)     _PCT_ROLE=$(num "$(cfg_get BAL_PCT_MID 65)") ;;
    balanced:prime)   _PCT_ROLE=$(num "$(cfg_get BAL_PCT_BIG 60)") ;;
    deep_sleep:eff)   _PCT_ROLE=30 ;;
    deep_sleep:big)   _PCT_ROLE=1 ;;
    deep_sleep:prime) _PCT_ROLE=1 ;;
    powersave:eff)
      if [ "$_pol_cnt" -eq 2 ] && [ "${_f_low:-0}" -ge 2600000 ]; then
        if [ "$_ULTRA_PS" = "1" ]; then _PCT_ROLE=40; else _PCT_ROLE=$(num "$(cfg_get POW_PCT_MID 50)"); fi
      else
        if [ "$_ULTRA_PS" = "1" ]; then _PCT_ROLE=60; else _PCT_ROLE=$(num "$(cfg_get POW_PCT_LITTLE 80)"); fi
      fi
      ;;
    powersave:big)
      if [ "$_ULTRA_PS" = "1" ]; then _PCT_ROLE=40; else _PCT_ROLE=$(num "$(cfg_get POW_PCT_MID 50)"); fi
      ;;
    powersave:prime)
      if [ "$_ULTRA_PS" = "1" ]; then _PCT_ROLE=35; else _PCT_ROLE=$(num "$(cfg_get POW_PCT_BIG 45)"); fi
      ;;
    *)                _PCT_ROLE=100 ;;
  esac
  case "$_PCT_ROLE" in ''|*[!0-9]*) _PCT_ROLE=100 ;; esac
  [ "$_PCT_ROLE" -gt 100 ] && _PCT_ROLE=100
  return 0
}
# 跨簇护栏上限表：按 PLIST 顺序（hwmax 升序）算每簇封顶 kHz，存 "idx:cap" 串。
# PCT>=100 或 PCT<=0（不限封）按 hwmax 计；deep_sleep 不建表（eff 是深睡唯一
# 留守簇、big/prime 压到 1% 是有意倒挂，护栏不适用）。
_CLUSTER_CAPS=''
_cluster_caps_build() {
  _CLUSTER_CAPS=''
  [ "$P" = "deep_sleep" ] && return 0
  [ "$CPU_TOPO_OK" = "1" ] && [ -f "$PLIST" ] || return 0
  _cc_i=0
  while read -r _cc_hw _cc_dir; do
    case "$_cc_hw" in ''|*[!0-9]*) _cc_i=$((_cc_i + 1)); continue ;; esac
    if [ "$_cc_i" -eq 0 ]; then _cc_role=eff
    elif [ "$_cc_i" -eq $((_pol_cnt - 1)) ]; then _cc_role=prime
    else _cc_role=big
    fi
    _pct_for_role "$_cc_role"
    if [ "$_PCT_ROLE" -gt 0 ] && [ "$_PCT_ROLE" -lt 100 ]; then
      _cc_cap=$((_cc_hw * _PCT_ROLE / 100))
    else
      _cc_cap=$_cc_hw
    fi
    _CLUSTER_CAPS="${_CLUSTER_CAPS} ${_cc_i}:${_cc_cap}"
    _cc_i=$((_cc_i + 1))
  done < "$PLIST"
  return 0
}
# 高于 idx 的所有簇封顶最小值入 $_CAP_CEILING（0=无更高簇/无表）
_cap_ceiling_for() {
  _CAP_CEILING=0
  for _ce in $_CLUSTER_CAPS; do
    _ce_i=${_ce%%:*}
    _ce_c=${_ce#*:}
    case "$_ce_i:$_ce_c" in *[!0-9:]*) continue ;; esac
    if [ "$_ce_i" -gt "$1" ]; then
      if [ "$_CAP_CEILING" -eq 0 ] || [ "$_ce_c" -lt "$_CAP_CEILING" ]; then
        _CAP_CEILING=$_ce_c
      fi
    fi
  done
  return 0
}
# 护栏纯逻辑：my_hw/my_pct 的封顶不得超过 ceiling，结果入 $_GUARD_PCT。
# PCT=100 同样受护栏（旧版整段跳过，eff 满血可反超 prime 封顶）；只降不升。
cluster_guard_pct() {
  _GUARD_PCT=$2
  case "$1:$2:$3" in *[!0-9:]*) return 0 ;; esac
  [ "$1" -gt 0 ] && [ "$2" -gt 0 ] && [ "$3" -gt 0 ] || return 0
  _gp_pct=$2
  [ "$_gp_pct" -gt 100 ] && _gp_pct=100
  if [ $(($1 * _gp_pct / 100)) -gt "$3" ]; then
    _gp_max=$(($3 * 100 / $1))
    [ "$_gp_max" -lt 1 ] && _gp_max=1
    [ "$_gp_max" -lt "$_GUARD_PCT" ] && _GUARD_PCT=$_gp_max
  fi
  return 0
}
apply_pol() {
  p=$1
  role=$2
  _my_idx=${3:-}
  _pct_for_role "$role"
  PCT=$_PCT_ROLE

  # 跨簇频率顺序护栏：簇间两两比对，保证封顶 prime>=big>=eff 单调，
  # PCT=100 不再整段跳过（防 2 簇 8 Elite / 4 簇 8 Gen 3 非超大核反超）。
  _my_ceiling=0
  case "$_my_idx" in
    ''|*[!0-9]*) ;;
    *)
      _cap_ceiling_for "$_my_idx"
      _my_ceiling=$_CAP_CEILING
      if [ "$_my_ceiling" -gt 0 ]; then
        IFS= read -r _cur_pmax < "$p/cpuinfo_max_freq" 2>/dev/null || _cur_pmax=''
        _cur_pmax=${_cur_pmax%%${_CR}*}
        case "$_cur_pmax" in ''|*[!0-9]*) _cur_pmax=0 ;; esac
        if [ "$_cur_pmax" -gt 0 ]; then
          cluster_guard_pct "$_cur_pmax" "$PCT" "$_my_ceiling"
          PCT=$_GUARD_PCT
        fi
      fi
      ;;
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
        cur_up=${cur_up%%${_CR}*}
        if [ "$cur_up" != "$target" ]; then
          printf '%s\n' "$target" > "$up" 2>/dev/null
          IFS= read -r got < "$up" 2>/dev/null || got=''
          got=${got%%${_CR}*}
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

  case "$_my_idx" in
    ''|*[!0-9]*)
      cidx=$(_pol_cidx "$p" 2>/dev/null) || {
        case "$role" in
          eff)   cidx=0 ;;
          big)   cidx=1 ;;
          prime) if [ "$_pol_cnt" -gt 1 ]; then cidx=$((_pol_cnt - 1)); else cidx=2; fi ;;
          *)     cidx=0 ;;
        esac
      }
      ;;
    *) cidx=$_my_idx ;;
  esac

  _eff_floor=0
  if is_k70u && [ "$role" = "eff" ] && [ "$P" != "performance" ] && ! _floor_exempt; then
    _eff_floor=$(num "$(cfg_get CPU_FLOOR_MHZ 1400)")
    [ "$_eff_floor" -gt 0 ] && _eff_floor=$((_eff_floor * 1000)) || _eff_floor=0
    # floor 不得顶穿跨簇护栏天花板（big/prime 封顶更低时 eff 地板同步收敛）
    if [ "${_my_ceiling:-0}" -gt 0 ] && [ "$_eff_floor" -gt "$_my_ceiling" ]; then
      _eff_floor=$_my_ceiling
    fi
  fi

  if [ "$PCT" -lt 100 ]; then
    if cap_pct "$p" "$PCT" "$_eff_floor"; then
      # v2.1.2：ppm_set_max 内部执行单簇备份、原厂让位检测与 mine.ppm.<cidx> 记账
      if is_on "$(cfg_get PPM_LOCK 1)"; then
        _pm=$(mine_get "cpu.${p##*/}")
        case "$_pm" in ''|*[!0-9]*) ;; *)
          ppm_set_max "$cidx" "$_pm"
          _ppm_rc=$?
          # rc=2 是正常让位（节点不存在/不可读每 boot 只记一次，或原厂限制
          # 优先），不算失败；其余非零是节点存在但写入/回读/快照失败，
          # 必须计入切档结果不假成功。
          if [ "$_ppm_rc" -ne 0 ] && [ "$_ppm_rc" -ne 2 ]; then
            warn_always "PPM 写入失败: cluster $cidx rc=$_ppm_rc，本趟切档记部分失败"
            _TUNE_FAIL=1
          fi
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
        _ppm_rc=$?
        # rc=2 节点不存在/不可读让位，不计失败；其余非零才记部分失败
        if [ "$_ppm_rc" -ne 0 ] && [ "$_ppm_rc" -ne 2 ]; then
          warn_always "PPM 解除失败: cluster $cidx（pending，保留归属记录待重试），本趟切档记部分失败"
          _TUNE_FAIL=1
        fi
      fi
    fi
  else
    # v2.0.14/v2.1.2：必须先按归属解除本模块 PPM 锁，再恢复 scaling_max_freq
    _had_ppm=0
    if is_on "$(cfg_get PPM_LOCK 1)"; then
      _had_ppm_mine=0
      mine_get "ppm.$cidx" >/dev/null 2>&1 && _had_ppm_mine=1
      ppm_restore_max "$cidx"
      _ppm_rc=$?
      if [ "$_ppm_rc" -eq 0 ]; then
        # 只有确认解除才允许 release_cap 按“已清 PPM”放行恢复
        _had_ppm=$_had_ppm_mine
      elif [ "$_ppm_rc" -ne 2 ]; then
        warn_always "PPM 解除失败: cluster $cidx（pending，保留归属记录待重试），本趟切档记部分失败"
        _TUNE_FAIL=1
      fi
      # rc=2 节点不存在/不可读让位：不计失败，_had_ppm 保持 0，
      # release_cap 仍按 cpu 归属/原厂限制口径判定，不借 PPM 名义放宽
    fi
    release_cap "$p" "$_had_ppm" || _TUNE_FAIL=1
  fi
}

# _TUNE_FAIL 已在 PPM_LOCK 关闭解除段初始化，此处不重置
if [ "$CPU_TOPO_OK" = "1" ]; then
  _cluster_caps_build
  apply_pol "$EFF" eff 0
  _bp_i=1
  for _bp in $BIG; do
    if [ -n "$_bp" ]; then
      apply_pol "$_bp" big "$_bp_i"
      _bp_i=$((_bp_i + 1))
    fi
  done
  apply_pol "$PRI" prime $((_pol_cnt - 1))
fi

# A720 硬下限保护（v2.4.5：仅 K70U 全大核 A720 启用 1400MHz 甜点地板，其他小米机型默认不强抬小核）
if is_k70u; then
  FLOOR=$(num "$(cfg_get CPU_FLOOR_MHZ 1400)")
else
  FLOOR=0
fi
_floor_status="disabled|off"
if [ "$CPU_TOPO_OK" != "1" ]; then
  _floor_status="skipped|topology_invalid:$CPU_TOPO_REASON"
elif [ "$FLOOR" -gt 0 ] && [ -d "$EFF" ]; then
  _floor_khz=$((FLOOR * 1000))
  _eff_hw=$(read1 "$EFF/cpuinfo_max_freq" 2>/dev/null) || _eff_hw=0
  case "$_eff_hw" in ''|*[!0-9]*) _eff_hw=0 ;; esac
  [ "$_eff_hw" -gt 0 ] && [ "$_floor_khz" -gt "$_eff_hw" ] && _floor_khz=$_eff_hw
  # floor 同样不得顶穿跨簇护栏天花板（eff 之上簇封顶更低时收敛到天花板）
  _cap_ceiling_for 0
  if [ "$_CAP_CEILING" -gt 0 ] && [ "$_floor_khz" -gt "$_CAP_CEILING" ]; then
    _floor_khz=$_CAP_CEILING
  fi
  if [ -f "$EFF/scaling_available_frequencies" ]; then
    _fbest=0
    for _ff in $(freq_list "$EFF/scaling_available_frequencies"); do
      if [ "$_ff" -ge "$_floor_khz" ]; then
        _fbest=$_ff
        break
      fi
    done
    # 吸附到可用频点后仍不得越过护栏天花板，越过则保留天花板值交内核吸附
    if [ "$_fbest" -gt 0 ]; then
      if [ "$_CAP_CEILING" -le 0 ] || [ "$_fbest" -le "$_CAP_CEILING" ]; then
        _floor_khz=$_fbest
      fi
    fi
  fi
  if [ "$P" = "performance" ]; then
    _floor_status="ok|perf_unrestricted"
  elif _floor_exempt; then
    # deep_sleep / powersave_ultra 全路径豁免：不写 ppm_set_max、不写
    # scaling_max_freq，绝不把深睡/ultra 的 eff 封顶抬回地板
    _floor_status="skipped|exempt_${P}"
  else
    IFS= read -r mx < "$EFF/scaling_max_freq" 2>/dev/null || mx=0
    mx=${mx%%${_CR}*}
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
          # ppm_set_max 已记让位原因（节点不可用每 boot 只记一次），不重复刷
          _floor_status="yield|ppm_yield"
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
        log_yield "原厂优先(正常): ${EFF##*/} 当前上限 $((mx / 1000))MHz 低于地板 $((_floor_khz / 1000))MHz，保持原厂限制"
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
  _w_read_trim "$_uw_f"
  _uw_cur=$_W_READ_VAL
  if [ -n "$_uw_cur" ] && _w_norm_eq "$_uw_cur" "$_uw_v"; then
    return 0
  fi
  w "$_uw_f" "$_uw_v" >/dev/null 2>&1
  _w_read_trim "$_uw_f"
  _uw_got=$_W_READ_VAL
  if [ -n "$_uw_got" ] && _w_norm_eq "$_uw_got" "$_uw_v"; then return 0; fi
  case "$_uw_v" in
    ''|*[!0-9]*) ;;
    *)
      w "$_uw_f" "$_uw_v.00" >/dev/null 2>&1
      _w_read_trim "$_uw_f"
      _uw_got=$_W_READ_VAL
      if [ -n "$_uw_got" ] && _w_norm_eq "$_uw_got" "$_uw_v"; then return 0; fi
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
  game_sustain) TMIN=15; BMAX=60;  BOOST=0;  LAT=1; SBMAX=80 ;;
  balanced)     TMIN=28; BMAX=50;  BOOST=0;  LAT=1; SBMAX=75 ;;
  deep_sleep)   TMIN=0;  BMAX=10;  BOOST=0;  LAT=0; SBMAX=20 ;;
  powersave)
    if [ "$_ULTRA_PS" = "1" ]; then
      TMIN=0; BMAX=15; BOOST=0; LAT=1; SBMAX=30
    else
      TMIN=10; BMAX=30; BOOST=0; LAT=1; SBMAX=50
    fi
    ;;
  performance)  TMIN=25; BMAX=max; BOOST=5;  LAT=1; SBMAX=max ;;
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
  eff_cpus=${eff_cpus%%${_CR}*}
  [ -z "$eff_cpus" ] && { IFS= read -r eff_cpus < "$EFF/affected_cpus" 2>/dev/null || eff_cpus=''; eff_cpus=${eff_cpus%%${_CR}*}; }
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
        # v2.4.5：按实际 CPU 拓扑自动推导避超大核范围（8核2簇 0-5 / 8核3-4簇 0-6 / 10核玄戒 0-7）
        _pri_cpus=''
        if [ -n "$PRI" ]; then
          IFS= read -r _pri_cpus < "$PRI/related_cpus" 2>/dev/null || _pri_cpus=''
          _pri_cpus=${_pri_cpus%%${_CR}*}
          [ -z "$_pri_cpus" ] && { IFS= read -r _pri_cpus < "$PRI/affected_cpus" 2>/dev/null || _pri_cpus=''; _pri_cpus=${_pri_cpus%%${_CR}*}; }
        fi
        _pri_first=''
        for _pc in $_pri_cpus; do
          case "$_pc" in ''|*[!0-9]*) ;; *) _pri_first=$_pc; break ;; esac
        done
        if [ -n "$_pri_first" ] && [ "$_pri_first" -gt 1 ]; then
          _auto_sysbg="0-$((_pri_first - 1))"
        elif [ -n "$_pri_first" ] && [ "$_pri_first" -eq 1 ]; then
          _auto_sysbg="0"
        else
          _auto_sysbg="0-6"
        fi
        dflt=$(cfg_get CPUSET_SYSBG "auto")
        if [ -z "$dflt" ] || [ "$dflt" = "auto" ]; then
          dflt="$_auto_sysbg"
        elif [ "$dflt" = "0-6" ] && [ -n "$_pri_first" ] && [ "$_pri_first" -le 6 ]; then
          # 兼容旧配置 0-6：在 8核2簇（超大核为 6-7）机型上自动收紧到 0-5，避免后台泄露至超大核
          dflt="$_auto_sysbg"
        fi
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
  deep_sleep)  SW=60;  DWB=6000; DE=12000; VFS=130; RA=32 ;;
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

MTK_RO_CACHE="$RUNDIR/mtk_ro.cache"
_mtk_ro_cached() {
  [ -f "$MTK_RO_CACHE" ] && grep -Fxq "$1" "$MTK_RO_CACHE" 2>/dev/null
}
mtk_node_w() {
  _mn_key=$1; _mn_path=$2; _mn_want=$3
  if [ ! -f "$_mn_path" ]; then
    # 可选节点不存在（FPSGO/GED/MIGT）让位(2)：记 unsupported，不计切档失败
    printf '%s=unsupported|missing\n' "$_mn_key" >> "$NODES_TMP" 2>/dev/null
    return 2
  fi
  _w_read_trim "$_mn_path"
  _mn_cur=$_W_READ_VAL
  if [ -n "$_mn_cur" ] && _w_norm_eq "$_mn_cur" "$_mn_want"; then
    printf '%s=ok|%s\n' "$_mn_key" "$_mn_cur" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  if _mtk_ro_cached "$_mn_path"; then
    printf '%s=unsupported|readonly:%s\n' "$_mn_key" "${_mn_cur:-na}" >> "$NODES_TMP" 2>/dev/null
    return 0
  fi
  if ! w "$_mn_path" "$_mn_want"; then
    _w_read_trim "$_mn_path"
    _mn_got=$_W_READ_VAL
    if [ -n "$_mn_got" ] && _w_norm_eq "$_mn_got" "$_mn_want"; then
      printf '%s=ok|%s\n' "$_mn_key" "$_mn_got" >> "$NODES_TMP" 2>/dev/null
      return 0
    fi
    printf '%s\n' "$_mn_path" >> "$MTK_RO_CACHE" 2>/dev/null
    printf '%s=unsupported|readonly:%s\n' "$_mn_key" "${_mn_got:-na}" >> "$NODES_TMP" 2>/dev/null
    log info "MTK 节点只读/内核不支持，本次开机自动跳过: $_mn_path 期望=$_mn_want 实读=${_mn_got:-空}"
    return 0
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
      mtk_node_w fpsgo_gcc  /sys/module/mtk_fpsgo/parameters/gcc_enable     1
      mtk_node_w fpsgo_aff  /sys/module/mtk_fpsgo/parameters/boost_affinity 1
      mtk_node_w ged_margin /sys/kernel/ged/hal/dvfs_margin_value           599
      mtk_node_w migt_perf  /sys/module/migt/parameters/perf_mod            2
      ;;
    powersave|deep_sleep)
      # 深睡走省电 MTK 节点（关 FPSGO/GED 余量），绝不落默认分支还原放宽
      mtk_node_w fpsgo_gcc  /sys/module/mtk_fpsgo/parameters/gcc_enable     0
      mtk_node_w fpsgo_aff  /sys/module/mtk_fpsgo/parameters/boost_affinity 0
      mtk_node_w ged_margin /sys/kernel/ged/hal/dvfs_margin_value           520
      mtk_node_w migt_perf  /sys/module/migt/parameters/perf_mod            1
      ;;
    *)
      # 均衡档不再强行关闭 FPSGO/GED，还原系统原值，避免未入库游戏或小窗场景出现帧率负优化
      mtk_node_off fpsgo_gcc  /sys/module/mtk_fpsgo/parameters/gcc_enable
      mtk_node_off fpsgo_aff  /sys/module/mtk_fpsgo/parameters/boost_affinity
      mtk_node_off ged_margin /sys/kernel/ged/hal/dvfs_margin_value
      mtk_node_off migt_perf  /sys/module/migt/parameters/perf_mod
      ;;
  esac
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
  sh "$GPUSH" apply "$P" >/dev/null 2>&1
  _gpu_rc=$?
  # rc=2 无可用 GPU 后端节点（gpufreqv2 等不存在）让位，gpu.sh 已每 boot
  # 只记一次，不刷屏、不计切档失败；其余非零降级跳过但记日志
  if [ "$_gpu_rc" -ne 0 ] && [ "$_gpu_rc" -ne 2 ]; then
    warn_always "GPU 档位应用降级跳过 ($P)，继续完成切档"
  fi
fi


# 严格还原单节点：节点不存在=无可还原(0)；存在但缺原值备份/写失败/回读不符=1，
# 调用方保留 .active 标记待重试，绝不 ||true 吞失败假报成功。
_strict_restore_node() {
  [ -e "$1" ] || return 0
  _sr_orig=$(node_orig "$1" 2>/dev/null) || return 1
  [ -n "$_sr_orig" ] || return 1
  rw "$1" >/dev/null 2>&1 || return 1
  _w_read_trim "$1"
  [ -n "$_W_READ_VAL" ] && _w_norm_eq "$_W_READ_VAL" "$_sr_orig"
}

# ---- 开发者模式：天玑 9300 DDR 内存总线地板 (mtk-dvfsrc-devfreq) ----
_DDR_NODE=/sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq
if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DDR_FLOOR_BOOST 0)" && [ -w "$_DDR_NODE" ] && { [ "$P" = "performance" ] || [ "$P" = "game_sustain" ]; }; then
  _ddr_wrc=0
  w "$_DDR_NODE" 5500000000 >/dev/null 2>&1 || _ddr_wrc=$?
  if [ "$_ddr_wrc" -eq 0 ] || [ "$_ddr_wrc" -eq 2 ]; then
    printf '1\n' > "$RUNDIR/ddr_floor.active" 2>/dev/null
  fi
elif [ -f "$RUNDIR/ddr_floor.active" ]; then
  if _strict_restore_node "$_DDR_NODE"; then
    rm -f "$RUNDIR/ddr_floor.active" 2>/dev/null
  else
    warn_always "DDR 地板还原未确认（缺备份/写失败/回读不符），保留 ddr_floor.active"
    _TUNE_FAIL=1
  fi
fi

# ---- 高通骁龙独占 1：Adreno GPU 场景调优 (kgsl-3d0) ----
# qcom_gpu.active 记录本模块实际写过的节点名清单（旧版内容 "1"=三节点都可能
# 写过，按全集处理）。写入/清理闭环：本趟结束按仍处于我方写入态的节点重写
# 标记，全部还原确认才删标记；缺备份/写失败保留标记并报 _TUNE_FAIL。
_Q_KGSL=/sys/class/kgsl/kgsl-3d0
_qg_prev=''
if [ -f "$RUNDIR/qcom_gpu.active" ]; then
  IFS= read -r _qg_prev < "$RUNDIR/qcom_gpu.active" 2>/dev/null || _qg_prev=''
  _qg_prev=${_qg_prev%%${_CR}*}
  [ "$_qg_prev" = "1" ] && _qg_prev='throttling bus_split idle_timer'
fi
_qg_now=''
_qg_fail=0
_qg_was_touched() {
  case " $_qg_prev " in *" $1 "*) return 0 ;; esac
  return 1
}
_qg_write() {
  # $1=节点名 $2=值
  if [ -w "$_Q_KGSL/$1" ]; then
    _qgw_rc=0
    w "$_Q_KGSL/$1" "$2" >/dev/null 2>&1 || _qgw_rc=$?
    if [ "$_qgw_rc" -eq 0 ] || [ "$_qgw_rc" -eq 2 ]; then
      _qg_now="$_qg_now $1"
      return 0
    fi
    _qg_fail=1
  fi
  # 写失败/不可写：此前写过则旧值可能仍在，保留记账；未写过则不冒领
  if _qg_was_touched "$1"; then
    _qg_now="$_qg_now $1"
    _qg_fail=1
  fi
  return 1
}
_qg_restore() {
  # $1=节点名；只还原此前确由本模块写过的节点（touched 清单口径不变）
  _qg_was_touched "$1" || return 0
  [ -e "$_Q_KGSL/$1" ] || return 0
  _qg_orig=$(node_orig "$_Q_KGSL/$1" 2>/dev/null) || _qg_orig=''
  if [ -z "$_qg_orig" ]; then
    # 缺原值备份但当前值已是原厂默认（throttling/bus_split=1）= 已回默认态，
    # 放行清标记避免恒 pending；非默认/不可读仍保留标记判失败。idle_timer
    # 无可信默认不放行。有备份时走下方严格写回+回读，写失败不借默认放行。
    case "$1" in
      throttling|bus_split)
        if [ -r "$_Q_KGSL/$1" ]; then
          _w_read_trim "$_Q_KGSL/$1"
          if [ -n "$_W_READ_VAL" ] && _w_norm_eq "$_W_READ_VAL" "1"; then
            return 0
          fi
        fi
        ;;
    esac
    warn_always "Adreno 节点缺原值备份且当前值非默认: $_Q_KGSL/$1，保留 qcom_gpu.active"
    _qg_now="$_qg_now $1"
    _qg_fail=1
    return 1
  fi
  if _strict_restore_node "$_Q_KGSL/$1"; then
    return 0
  fi
  warn_always "Adreno 节点还原未确认: $_Q_KGSL/$1（写失败/回读不符），保留 qcom_gpu.active"
  _qg_now="$_qg_now $1"
  _qg_fail=1
  return 1
}
if is_on "$(cfg_get QCOM_GPU_TUNE 1)" && [ -d "$_Q_KGSL" ]; then
  if [ "$P" = "performance" ]; then
    # 安全门控：throttling=0 / bus_split=0 / idle_timer=80 三项激进值同口径，
    # 仅 DEV_MODE=1 且电池温度低于持续游戏温控阈值时允许；超温/未开开发者
    # 模式三项全部走严格还原，恢复原厂节流与总线策略。
    _qg_allow_perf=0
    if is_on "$(cfg_get DEV_MODE 0)" && batt_temp_valid; then
      _qg_tmax=$(num "$(cfg_get GAME_BATT_SUSTAIN_C 45)")
      [ "$_qg_tmax" -le 0 ] && _qg_tmax=43
      _qg_bt=$(num "$(batt_temp_c)")
      [ "$_qg_bt" -lt "$_qg_tmax" ] && _qg_allow_perf=1
    fi
    if [ "$_qg_allow_perf" = "1" ]; then
      _qg_write throttling 0
      _qg_write bus_split 0
      _qg_write idle_timer 80
    else
      _qg_restore throttling
      _qg_restore bus_split
      _qg_restore idle_timer
    fi
  elif [ "$P" = "powersave" ]; then
    _qg_restore throttling
    _qg_write bus_split 1
    _qg_write idle_timer 48
  elif [ "$P" = "balanced" ]; then
    _qg_restore throttling
    _qg_write bus_split 1
    _qg_restore idle_timer
  else
    _qg_restore throttling
    _qg_restore bus_split
    _qg_restore idle_timer
  fi
elif [ -n "$_qg_prev" ]; then
  # 父开关关/节点目录消失：按标记清单严格还原，缺备份保留标记不假成功
  _qg_restore throttling
  _qg_restore bus_split
  _qg_restore idle_timer
fi
_qg_now=${_qg_now# }
if [ -n "$_qg_now" ]; then
  printf '%s\n' "$_qg_now" > "$RUNDIR/qcom_gpu.active" 2>/dev/null
else
  rm -f "$RUNDIR/qcom_gpu.active" 2>/dev/null
fi
[ "$_qg_fail" = "1" ] && _TUNE_FAIL=1

# ---- 高通骁龙独占 2/3 共用记账：bus_dcvs / core_ctl ----
# .active 标记记录本模块实际写过的节点路径清单（旧版内容 "1"=写过哪些
# 不可知）。还原只碰清单内节点，绝不再扫全部 glob 节点逐个严格还原——
# 没写过的域/簇缺原值备份会恒失败、拖住每次切档。清单内节点缺备份时：
# 当前值已回原厂默认（bus min_freq=available 最低频 / core min_cpus=0）
# 放行清标记，非默认保留标记判部分失败待重试。旧版 "1" 标记无法区分
# 哪些节点是我方写的，只还原有原值备份的节点，无备份的跳过不恒 pending。
_qdev_read_prev() {
  # $1=标记文件；结果入 $_QDEV_PREV（'' / 1 / 路径清单）
  _QDEV_PREV=''
  if [ -f "$1" ]; then
    IFS= read -r _QDEV_PREV < "$1" 2>/dev/null || _QDEV_PREV=''
    _QDEV_PREV=${_QDEV_PREV%%${_CR}*}
  fi
}
_qdev_mark() {
  # $1=标记文件 $2=本趟实际写过的节点清单；与旧清单取并集落盘
  _qdm_file=$1
  _qdev_read_prev "$_qdm_file"
  if [ "$_QDEV_PREV" = "1" ]; then
    printf '1\n' > "$_qdm_file" 2>/dev/null
    return $?
  fi
  _qdm_union=$_QDEV_PREV
  for _qdm_n in $2; do
    case " $_qdm_union " in
      *" $_qdm_n "*) ;;
      *) _qdm_union="${_qdm_union:+$_qdm_union }$_qdm_n" ;;
    esac
  done
  if [ -n "$_qdm_union" ]; then
    printf '%s\n' "$_qdm_union" > "$_qdm_file" 2>/dev/null
    return $?
  fi
  rm -f "$_qdm_file" 2>/dev/null
  return 0
}
_qdev_default_ok() {
  # $1=bus|core $2=节点；当前值是否已是原厂默认
  [ -r "$2" ] || return 1
  _w_read_trim "$2"
  case "$1" in
    core)
      [ -n "$_W_READ_VAL" ] && _w_norm_eq "$_W_READ_VAL" "0"
      ;;
    bus)
      _qdo_dir=${2%/*}
      [ -r "$_qdo_dir/available_frequencies" ] || return 1
      _qdo_min=$(tr ' ' '\n' < "$_qdo_dir/available_frequencies" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | head -n 1)
      case "$_qdo_min" in ''|*[!0-9]*) return 1 ;; esac
      [ -n "$_W_READ_VAL" ] && _w_norm_eq "$_W_READ_VAL" "$_qdo_min"
      ;;
    *) return 1 ;;
  esac
}
_qdev_restore() {
  # $1=标记文件 $2=bus|core $3=日志名；其余参数=旧版 "1" 标记的候选 glob
  _qdr_file=$1; _qdr_kind=$2; _qdr_label=$3; shift 3
  _qdev_read_prev "$_qdr_file"
  if [ -z "$_QDEV_PREV" ]; then
    rm -f "$_qdr_file" 2>/dev/null
    return 0
  fi
  _qdr_legacy=0
  if [ "$_QDEV_PREV" = "1" ]; then
    _qdr_legacy=1
    _qdr_nodes="$*"
  else
    _qdr_nodes=$_QDEV_PREV
  fi
  _qdr_fail_list=''
  for _qdr_n in $_qdr_nodes; do
    # 清单路径白名单校验，防标记文件被污染后还原任意节点
    case "$_qdr_kind:$_qdr_n" in
      bus:/sys/devices/system/cpu/bus_dcvs/*/min_freq|bus:/sys/devices/system/cpu/bus_dcvs/*/boost_freq) ;;
      core:/sys/devices/system/cpu/cpu*/core_ctl/min_cpus)
        case "$_qdr_n" in */cpu0/core_ctl/min_cpus) continue ;; esac
        ;;
      *) _qdr_fail_list="${_qdr_fail_list:+$_qdr_fail_list }$_qdr_n"; continue ;;
    esac
    [ -e "$_qdr_n" ] || continue
    _qdr_orig=$(node_orig "$_qdr_n" 2>/dev/null) || _qdr_orig=''
    if [ -n "$_qdr_orig" ]; then
      if ! _strict_restore_node "$_qdr_n"; then
        _qdr_fail_list="${_qdr_fail_list:+$_qdr_fail_list }$_qdr_n"
      fi
    elif [ "$_qdr_legacy" = "1" ]; then
      # 旧标记无备份节点无法确认是我方写的，跳过（不恒 pending 拖切档）
      continue
    elif _qdev_default_ok "$_qdr_kind" "$_qdr_n"; then
      continue
    else
      warn_always "$_qdr_label 节点缺原值备份且当前值非默认: $_qdr_n，保留标记"
      _qdr_fail_list="${_qdr_fail_list:+$_qdr_fail_list }$_qdr_n"
    fi
  done
  if [ -n "$_qdr_fail_list" ]; then
    printf '%s\n' "$_qdr_fail_list" > "$_qdr_file" 2>/dev/null
    warn_always "$_qdr_label 还原未确认，保留标记待重试"
    return 1
  fi
  rm -f "$_qdr_file" 2>/dev/null
  return 0
}

# ---- 高通骁龙独占 2：开发者模式 bus_dcvs DDR/LLCC 带宽地板 ----
if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get QCOM_BUS_BOOST 0)" && { [ "$P" = "performance" ] || [ "$P" = "game_sustain" ]; }; then
  _qb_touched=''
  _qb_wfail=0
  for _qbn in /sys/devices/system/cpu/bus_dcvs/DDR/*/min_freq /sys/devices/system/cpu/bus_dcvs/LLCC/*/min_freq; do
    [ -w "$_qbn" ] || continue
    _qbd="${_qbn%/*}"
    _qbf=''
    if [ -r "$_qbd/available_frequencies" ]; then
      _qbf=$(tr ' ' '\n' < "$_qbd/available_frequencies" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | awk '{a[++n]=$1} END{if(n>1){i=int((n*55+99)/100); if(i<1)i=1; if(i>=n)i=n-1; print a[i]}}')
    fi
    if [ -n "$_qbf" ] && [ "$_qbf" -gt 0 ] 2>/dev/null; then
      # 写前先备份原值（当前值恰等于目标时 w 会早退不备份，还原时无据）
      node_backup "$_qbn" 2>/dev/null
      _qb_wrc=0
      w "$_qbn" "$_qbf" >/dev/null 2>&1 || _qb_wrc=$?
      if [ "$_qb_wrc" -eq 0 ] || [ "$_qb_wrc" -eq 2 ]; then
        _qb_touched="${_qb_touched:+$_qb_touched }$_qbn"
      else
        _qb_wfail=1
      fi
    fi
  done
  _qdev_mark "$RUNDIR/qcom_bus.active" "$_qb_touched" || _qb_wfail=1
  if [ "$_qb_wfail" = "1" ]; then
    warn_always "bus_dcvs 地板部分写入/记账失败，本趟切档记部分失败"
    _TUNE_FAIL=1
  fi
elif [ -f "$RUNDIR/qcom_bus.active" ]; then
  _qdev_restore "$RUNDIR/qcom_bus.active" bus "bus_dcvs 地板" \
    /sys/devices/system/cpu/bus_dcvs/DDR/*/min_freq \
    /sys/devices/system/cpu/bus_dcvs/LLCC/*/min_freq || _TUNE_FAIL=1
fi

# ---- 高通骁龙独占 3：开发者模式 core_ctl 大核防掉核 ----
if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get QCOM_CORE_CTL 0)" && [ "$P" = "performance" ]; then
  _qc_touched=''
  _qc_wfail=0
  for _qcn in /sys/devices/system/cpu/cpu*/core_ctl/min_cpus; do
    [ -w "$_qcn" ] || continue
    case "$_qcn" in */cpu0/core_ctl/min_cpus) continue ;; esac
    _qcd="${_qcn%/*}"
    _qmx=0
    [ -r "$_qcd/max_cpus" ] && _qmx=$(num "$(head -n 1 "$_qcd/max_cpus" 2>/dev/null)")
    if [ "$_qmx" -ge 1 ]; then
      _qfl=$(( (_qmx + 1) / 2 ))
      [ "$_qfl" -lt 1 ] && _qfl=1
      node_backup "$_qcn" 2>/dev/null
      _qc_wrc=0
      w "$_qcn" "$_qfl" >/dev/null 2>&1 || _qc_wrc=$?
      if [ "$_qc_wrc" -eq 0 ] || [ "$_qc_wrc" -eq 2 ]; then
        _qc_touched="${_qc_touched:+$_qc_touched }$_qcn"
      else
        _qc_wfail=1
      fi
    fi
  done
  _qdev_mark "$RUNDIR/qcom_corectl.active" "$_qc_touched" || _qc_wfail=1
  if [ "$_qc_wfail" = "1" ]; then
    warn_always "core_ctl 部分写入/记账失败，本趟切档记部分失败"
    _TUNE_FAIL=1
  fi
elif [ -f "$RUNDIR/qcom_corectl.active" ]; then
  _qdev_restore "$RUNDIR/qcom_corectl.active" core "core_ctl" \
    /sys/devices/system/cpu/cpu*/core_ctl/min_cpus || _TUNE_FAIL=1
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
  _big_lbl=''
  for _bp in $BIG; do [ -n "$_bp" ] && _big_lbl="${_big_lbl:+${_big_lbl}+}${_bp##*/}"; done
  printf '已应用档位: %s | 簇(%sc): %s / %s / %s\n' "$P" "${_pol_cnt:-3}" "${EFF##*/}" "${_big_lbl:--}" "${PRI##*/}"
else
  printf '已应用档位: %s | CPU 簇校验失败已安全跳过 (%s)\n' "$P" "$CPU_TOPO_REASON"
fi
exit 0
