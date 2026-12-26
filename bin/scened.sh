#!/system/bin/sh
# ==========================================================
#  scened.sh - 场景引擎（轻量守护进程）
#  判定依据：时段 / 屏幕 / 电量 / 充电 / 温度(CPU+电池) / 分应用策略 / 前台游戏
#  档位优先级：
#    锁定档 > 绝对温度兜底 > 游戏/性能应用(粘滞) > CPU/电池温度保护 >
#    分应用(省电/均衡) > 充电 > 低电量 > 息屏/夜间 > 均衡
# ==========================================================
MODDIR=${0%/*}
export K70U_ROOT=$(dirname "$MODDIR")
. "$MODDIR/common.sh"
CTL="$MODDIR/ctl.sh"

# v2.2.2：启动前先校验停用标记，避免停用状态下仍等待开机或创建锁
module_disabled && exit 0

# v2.2.6：非目标机型不启动守护（所有场景写入一并跳过）
if ! device_ok; then
  slog "机型不匹配，场景守护退出（未写入任何参数）"
  exit 0
fi

# --- 严格原子单实例（杜绝多守护并发打架）---
LOCKD=$RUNDIR/scened.lock
_scened_alive() {
  [ -n "$1" ] && kill -0 "$1" 2>/dev/null && [ -r "/proc/$1/cmdline" ] && \
    tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)'
}
if ! mkdir "$LOCKD" 2>/dev/null; then
  _tries=0
  while [ "$_tries" -lt 20 ]; do
    old=$(head -n 1 "$LOCKD/pid" 2>/dev/null | tr -cd '0-9')
    [ -n "$old" ] || old=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
    if [ -n "$old" ]; then
      _scened_alive "$old" && exit 0
      break
    fi
    _lm=$(stat -c %Y "$LOCKD" 2>/dev/null)
    _ln=$(date +%s 2>/dev/null)
    case "$_lm:$_ln" in
      *[!0-9:]*) break ;;
      *) [ $((_ln - _lm)) -ge 3 ] && break ;;
    esac
    sleep 0.1
    _tries=$((_tries + 1))
  done
  old=$(head -n 1 "$LOCKD/pid" 2>/dev/null | tr -cd '0-9')
  [ -n "$old" ] || old=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
  _scened_alive "$old" && exit 0
  rmdir "$LOCKD" 2>/dev/null
  mkdir "$LOCKD" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$LOCKD/pid" 2>/dev/null || { rmdir "$LOCKD" 2>/dev/null; exit 0; }
printf '%s\n' "$$" > "$PIDF" 2>/dev/null
_scened_cleanup() {
  _cur_pid=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
  _lock_pid=$(head -n 1 "$LOCKD/pid" 2>/dev/null | tr -cd '0-9')
  if [ "$_cur_pid" = "$$" ] || [ "$_lock_pid" = "$$" ] || { [ -z "$_cur_pid" ] && [ -z "$_lock_pid" ]; }; then
    rm -f "$PIDF" "$LOCKD/pid" 2>/dev/null
    rmdir "$LOCKD" 2>/dev/null
  fi
}
trap '_scened_cleanup; exit 0' TERM INT HUP EXIT

# --- 等 framework（late_start 拉起）---
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
  module_disabled && exit 0
  sleep 2
  i=$((i + 1))
done
module_disabled && exit 0
if [ "$i" -gt 0 ]; then sleep 15; else sleep 3; fi
slog "守护启动 pid=$$"

# 前台应用：优先 LSP 实时通道（Xposed FgHook 直写文件，毫秒级、零 dumpsys），
# 文件非本次开机写入或不存在时回退 dumpsys 轮询（v2.0.8 路径不变，完全向后兼容）
LSP_FG=/data/system/smartgov_fg

# 读 LSP 前台文件（格式: 包名|毫秒时间戳）。
# 有效性口径 = 本次开机以来写入（ts >= 开机时刻）：
# 模块停用/卸载/重启后残留的旧文件自动失效，安全回退 dumpsys，绝不会拿陈旧包名误判。
lsp_fg() {
  [ -r "$LSP_FG" ] || return 1
  _line=$(cat "$LSP_FG" 2>/dev/null | tr -d '\r\n')
  _p=${_line%%|*}
  _ts=${_line##*|}
  case "$_p" in ''|*[!A-Za-z0-9._]*) return 1 ;; esac
  case "$_ts" in ''|*[!0-9]*) return 1 ;; esac
  _now=$(date +%s 2>/dev/null)
  case "$_now" in ''|*[!0-9]*) return 1 ;; esac
  _up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
  case "$_up" in ''|*[!0-9]*) _up=0 ;; esac
  _ts_s=$((_ts / 1000))
  [ "$_ts_s" -ge $((_now - _up)) ] || return 1
  # v2.1.11：新鲜度校验（超过 180s 未刷新则视为通道陈旧/失效，自动回退 dumpsys，防止 FgHook 失效后长期卡死性能档）
  _age=$((_now - _ts_s))
  [ "$_age" -lt 0 ] && _age=0
  [ "$_age" -le 180 ] || return 1
  printf '%s' "$_p"
}

# 校验指定包名进程是否仍在运行（防止息屏后游戏被杀、解锁桌面未触发 activityResumed 时误判）
pkg_alive() {
  [ -n "$1" ] || return 1
  if command -v pidof >/dev/null 2>&1; then
    pidof "$1" >/dev/null 2>&1 && return 0
  fi
  ps -A -o ARGS 2>/dev/null | grep -Fqx "$1"
}

fg_pkg() {
  # 1) LSP 实时通道：FgHook 在 activityResumed 时直写，免 binder/dumpsys（传 dumpsys_only 时跳过）
  if [ "$1" != "dumpsys_only" ]; then
    p=$(lsp_fg 2>/dev/null) || p=''
    [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  fi
  # 2) 优先 mFocusedApp 再退回 mCurrentFocus，防止游戏侧边栏/悬浮窗抢焦点
  p=$(dmps window displays \
    | grep -E 'mFocusedApp' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  p=$(dmps window displays \
    | grep -E 'mCurrentFocus' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  p=$(dmps window \
    | grep -E 'mCurrentFocus|mFocusedApp' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  p=$(dmps activity activities \
    | grep -E 'topResumedActivity|mResumedActivity' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  dmps activity top \
    | grep -E 'ACTIVITY ' \
    | tail -n 1 \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1
}

# 分应用策略查询：先查 app_profiles.cfg，再查 GAME_PKGS / game_pkgs.txt
app_rule() {
  pkg=$1
  [ -z "$pkg" ] && return 1
  if [ -f "$APPCFG" ]; then
    r=$(awk -F'=' -v p="$pkg" '$1==p {v=$2} END {print v}' "$APPCFG" 2>/dev/null | tr -d '\r ')
    r=${r%%:*}
    case "$r" in
      performance|balanced|powersave) printf '%s' "$r"; return 0 ;;
    esac
  fi
  if is_on "$(cfg_get GAME_BOOST 1)"; then
    list=$(cfg_get GAME_PKGS '')
    if [ -f "$RUNDIR/game_pkgs.txt" ]; then
      extra=$(tr '\n' ',' < "$RUNDIR/game_pkgs.txt" | tr -d '\r')
      list="$list,$extra"
    fi
    case ",$list," in
      *",$pkg,"*) printf 'performance'; return 0 ;;
    esac
  fi
  return 1
}

# 分应用刷新率策略查询：返回 0（强制不锁）/ 60|90|120|144 / 空（继承全局）
app_hz_rule() {
  pkg=$1
  [ -z "$pkg" ] && return 1
  [ -f "$APPCFG" ] || return 1
  _raw=$(awk -F'=' -v p="$pkg" '$1==p {v=$2} END {print v}' "$APPCFG" 2>/dev/null | tr -d '\r ')
  case "$_raw" in
    *:*)
      _hz=${_raw#*:}
      case "$_hz" in
        0|60|90|120|144) printf '%s' "$_hz"; return 0 ;;
      esac
      ;;
  esac
  return 1
}


# ---- 开发者模式：恒温充电加速（电池温度闭环，超温/拔线/进游戏/关开发者模式立即还原）----
FAST_CHG_SCONFIG=/sys/class/thermal/thermal_message/sconfig
fast_chg_active=0
fast_chg_hot=0

fast_chg_restore() {
  if [ "${fast_chg_active:-0}" = "1" ] || [ -f "$RUNDIR/fast_chg.active" ]; then
    if [ -w "$FAST_CHG_SCONFIG" ]; then
      _orig_sc=$(node_orig "$FAST_CHG_SCONFIG" 2>/dev/null)
      case "$_orig_sc" in ''|*[!0-9-]*) _orig_sc=0 ;; esac
      printf '%s\n' "$_orig_sc" > "$FAST_CHG_SCONFIG" 2>/dev/null || true
    fi
    fast_chg_active=0
    rm -f "$RUNDIR/fast_chg.active" 2>/dev/null
  fi
}


# ---- 开发者模式：游戏旁路供电 & 充电上限保护（支持 input_suspend / charge_disable 等节点）----
bypass_find_node() {
  for _bn in     /sys/class/power_supply/battery/input_suspend     /sys/class/power_supply/battery/charge_disable     /sys/class/power_supply/battery/charging_enabled     /sys/class/power_supply/battery/battery_charging_enabled; do
    [ -w "$_bn" ] && { printf '%s' "$_bn"; return 0; }
  done
  return 1
}

bypass_write_state() {
  _bw_on=$1
  _bw_node=$(bypass_find_node) || _bw_node=''
  if [ "$_bw_on" = "1" ]; then
    if [ -n "$_bw_node" ]; then
      # 仅在节点真实可写且写入成功时标记生效，避免不支持的机型误报已开启
      case "$_bw_node" in
        *charging_enabled) _bw_val=0 ;;
        *) _bw_val=1 ;;
      esac
      node_backup "$_bw_node" 2>/dev/null
      if w "$_bw_node" "$_bw_val" >/dev/null 2>&1; then
        setg system bypass_charging 1 >/dev/null 2>&1 || true
        printf '1\n' > "$RUNDIR/bypass_chg.active" 2>/dev/null
      fi
    fi
  else
    if [ -f "$RUNDIR/bypass_chg.active" ]; then
      if [ -n "$_bw_node" ]; then
        _bo=$(node_orig "$_bw_node" 2>/dev/null)
        case "$_bo" in ''|*[!0-9-]*)
          case "$_bw_node" in *charging_enabled) _bo=1 ;; *) _bo=0 ;; esac ;;
        esac
        w "$_bw_node" "$_bo" >/dev/null 2>&1 || true
      fi
      restore_setting_key system bypass_charging >/dev/null 2>&1 || true
      rm -f "$RUNDIR/bypass_chg.active" 2>/dev/null
    fi
  fi
}

bypass_chg_hot=0
bypass_chg_tick() {
  _bc_chg=$1; _bc_cap=$2; _bc_game=$3
  if ! is_on "$(cfg_get DEV_MODE 0)"; then
    bypass_chg_hot=0
    bypass_write_state 0
    return 0
  fi
  _bc_on=$(cfg_get BYPASS_CHARGE 0)
  _bc_lim=$(num "$(cfg_get CHARGE_LIMIT_PCT 0)")
  if ! is_plugged "$_bc_chg"; then
    bypass_chg_hot=0
    bypass_write_state 0
    return 0
  fi
  _want_bp=0
  if is_on "$_bc_on" && [ "${_bc_game:-0}" = "1" ]; then
    _want_bp=1
  fi
  if [ "$_bc_lim" -ge 70 ] && [ "$_bc_lim" -le 98 ]; then
    _bc_c=$(num "$_bc_cap")
    if [ "$_bc_c" -ge "$_bc_lim" ]; then
      bypass_chg_hot=1
    elif [ "$bypass_chg_hot" = "1" ] && [ "$_bc_c" -le $((_bc_lim - 2)) ]; then
      bypass_chg_hot=0
    fi
    [ "$bypass_chg_hot" = "1" ] && _want_bp=1
  else
    bypass_chg_hot=0
  fi
  bypass_write_state "$_want_bp"
}

fast_chg_tick() {
  _fc_chg=$1; _fc_tb=$2; _fc_game=$3
  if ! is_on "$(cfg_get DEV_MODE 0)" || ! is_on "$(cfg_get FAST_CHG_ENABLE 0)"; then
    fast_chg_hot=0
    fast_chg_restore
    return 0
  fi
  if ! is_plugged "$_fc_chg"; then
    fast_chg_hot=0
    fast_chg_restore
    return 0
  fi
  if [ "$_fc_game" = "1" ]; then
    fast_chg_hot=0
    fast_chg_restore
    return 0
  fi
  _fc_tb=$(num "$_fc_tb")
  if [ "$_fc_tb" -le 0 ]; then
    fast_chg_hot=0
    fast_chg_restore
    return 0
  fi
  _fmax=$(num "$(cfg_get FAST_CHG_MAX_C 42)")
  [ "$_fmax" -lt 38 ] && _fmax=38
  [ "$_fmax" -gt 46 ] && _fmax=46
  if [ "$_fc_tb" -ge "$_fmax" ]; then
    fast_chg_hot=1
    fast_chg_restore
    return 0
  elif [ "$_fc_tb" -le $((_fmax - 2)) ]; then
    fast_chg_hot=0
  fi
  if [ "${fast_chg_hot:-0}" = "0" ]; then
    # 先强制备份原值（w 在 当前值==目标值时直接返回、不落备份；若不备份，恢复时会误写成 0）
    node_backup "$FAST_CHG_SCONFIG" 2>/dev/null
    # 仅在节点可写且写入成功时才标记激活，避免节点缺失时误报已开启并空跑省电档
    if [ -w "$FAST_CHG_SCONFIG" ] && w "$FAST_CHG_SCONFIG" 6 >/dev/null 2>&1; then
      fast_chg_active=1
    fi
    [ "${fast_chg_active:-0}" = "1" ] && printf '1\n' > "$RUNDIR/fast_chg.active" 2>/dev/null
  fi
}

is_charging() {
  case "$1" in
    Charging|charging|Full|full|"Not charging") return 0 ;;
    *) return 1 ;;
  esac
}

# v2.2.6：是否接入电源（不再只看 battery status）。
# input_suspend/charge_disable 暂停充电时 status 可能变成 Not charging/Discharging，
# 只看 status 会让旁路/充电上限在阈值附近反复通断。
is_plugged() {
  is_charging "$1" && return 0
  for f in /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online /sys/class/power_supply/wireless/online; do
    [ -r "$f" ] || continue
    IFS= read -r _pl < "$f" 2>/dev/null || continue
    [ "${_pl%%$'\r'*}" = "1" ] && return 0
  done
  return 1
}

# decide 直接写全局 TARGET
decide() {
  TARGET=balanced
  REASON=auto
  locked=$(cfg_get PROFILE auto)
  locked_target=''
  case "$locked" in
    balanced|powersave|performance) locked_target=$locked ;;
  esac

  # 1a) 真安全兜底（全量传感器 100°C，防烧，无回差）——正常永远打不到，
  #     PA/充电IC 误报（80-90°C）不再能触发降档
  allh=$(num "$(cfg_get HARD_THERMAL_ALL_C 100)")
  if [ "$allh" -gt 0 ] && [ "$t_hard" -ge "$allh" ]; then TARGET=powersave; REASON=hotall; return 0; fi

  # 充电辅助（恒温快充/旁路供电）先执行，保证手动锁档时也能正常响应旁路与充电上限
  is_game_pre=0
  [ "$scr" = "on" ] && { [ "$fg_rule" = "performance" ] || [ "$game_hold" -gt 0 ] || [ "$locked_target" = "performance" ]; } && is_game_pre=1
  fast_chg_tick "$chg" "$t_batt" "$is_game_pre"
  bypass_chg_tick "$chg" "$cap" "$is_game_pre"

  # 1b) CPU 口径硬温控（带 3°C 回差防抖；手动锁档亦受硬温控与充电温控保护防过热）
  #     根因修复（v2.0.2）：旧版拿 t_hard（全量传感器，含 5G modem PA/充电IC）跟 80°C 比——
  #     PA 在 5G 下常年 80°C+，导致亮屏后每 tick 被拍回省电（切不回均衡）、
  #     卡省电档任务拖长平均功耗反升。现在只看 CPU/SoC/GPU 口径（t_cpu）。
  #     游戏中放宽到 HARD_THERMAL_GAME_C + 退出后 60s 宽限（防阈值跳变误触发）
  hard=$(num "$(cfg_get HARD_THERMAL_C 85)")
  _now_s=$(date +%s 2>/dev/null)
  case "$_now_s" in ''|*[!0-9]*) _now_s=0 ;; esac
  if [ "$game_hold" -gt 0 ]; then
    [ "$_now_s" -gt 0 ] && last_game_ts=$_now_s
    gh=$(num "$(cfg_get HARD_THERMAL_GAME_C 90)")
    [ "$gh" -gt 0 ] && hard=$gh
  elif [ "${last_game_ts:-0}" -gt 0 ] && [ "$_now_s" -gt 0 ] && [ $((_now_s - last_game_ts)) -lt 60 ]; then
    # 退出游戏后按真实时间保持 60s 放宽，不再按 tick 数（POLL_SCREEN_ON 可变）
    gh=$(num "$(cfg_get HARD_THERMAL_GAME_C 90)")
    [ "$gh" -gt 0 ] && hard=$gh
  fi
  if [ "$hard" -gt 0 ]; then
    if [ "${t_valid:-0}" = "1" ] && [ "$t_cpu" -ge 0 ]; then
      if [ "$t_cpu" -ge "$hard" ]; then
        hard_hot=1
      elif [ "$t_cpu" -le $((hard - 3)) ]; then
        hard_hot=0
      fi
    fi
    # v2.2.5: t_valid=0 时绝不清除已有 hard_hot 闩锁
    if [ "${hard_hot:-0}" = "1" ]; then TARGET=powersave; REASON=hot; return 0; fi
  else
    hard_hot=0
  fi

  # 2) 充电电池温控：边充边玩电池过 46°C 很常见，旧版直接拍进省电档
  #    (CPU 50%/GPU 55%)，120 帧游戏被压到 60 上下（v2.0.15 修复）。
  #    游戏中改为 game_sustain 温和限频；电池 >=CHG_THERMAL_GAME_C(默认50)
  #    仍进 sustain，>=55°C 真危险才进省电档。非游戏保持原保护不变。
  cth=$(num "$(cfg_get CHG_THERMAL_C 46)")
  if [ "$cth" -gt 0 ] && is_plugged "$chg"; then
    if [ "${t_batt_valid:-0}" = "1" ]; then
      if [ "$t_batt" -ge "$cth" ]; then
        chg_hot=1
      elif [ "$t_batt" -le $((cth - 2)) ]; then
        chg_hot=0
      fi
    fi
    if [ "${chg_hot:-0}" = "1" ]; then
      _ctg=$(num "$(cfg_get CHG_THERMAL_GAME_C 50)")
      [ "$_ctg" -le 0 ] && _ctg=50
      if [ "${t_batt_valid:-0}" != "1" ]; then
        # 无法确认电池温度时保持保守保护，绝不按“冷”处理
        TARGET=powersave; REASON=chgheat_unknown; return 0
      fi
      if [ "$is_game_pre" = "1" ] && [ "$t_batt" -lt $((_ctg + 5)) ] && is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
        TARGET=game_sustain; REASON=chgheat_game; return 0
      fi
      TARGET=powersave; REASON=chgheat; return 0
    fi
  else
    chg_hot=0
  fi

  # 普通温度保护回差（4°C）：提前计算，供手动锁档与自动场景共享，避免 77↔78°C 震荡切档
  guard=$(num "$(cfg_get THERMAL_GUARD_C 78)")
  if [ "$guard" -gt 0 ]; then
    if [ "${t_valid:-0}" = "1" ] && [ "$t_cpu" -ge 0 ]; then
      if [ "$t_cpu" -ge "$guard" ]; then guard_hot=1
      elif [ "$t_cpu" -le $((guard - 4)) ]; then guard_hot=0
      fi
    fi
    # v2.2.5: t_valid=0 时绝不清除已有 guard_hot 闩锁
  else
    guard_hot=0
  fi

  # 游戏电池温度前置稳帧门（2°C 回差，默认 46°C 触发 / 44°C 退出）
  gbs=$(num "$(cfg_get GAME_BATT_SUSTAIN_C 46)")
  if [ "$gbs" -gt 0 ]; then
    if [ "${t_batt_valid:-0}" = "1" ]; then
      if [ "$t_batt" -ge "$gbs" ]; then batt_sustain_hot=1
      elif [ "$t_batt" -le $((gbs - 2)) ]; then batt_sustain_hot=0
      fi
    fi
  else
    batt_sustain_hot=0
  fi

  # 手动锁档同样受温度保护约束（硬温控与充电温控已在上方优先执行）；
  # 手锁 performance 达 78°C CPU 或 46°C 电池时先走温和 game_sustain 而不是骤降 powersave。
  if [ -n "$locked_target" ]; then
    if [ "${guard_hot:-0}" = "1" ] && [ "$locked_target" != "powersave" ]; then
      if [ "$locked_target" = "performance" ] && is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
        TARGET=game_sustain; REASON=game_thermal; return 0
      fi
      TARGET=powersave; REASON=heat_locked; return 0
    fi
    if [ "${batt_sustain_hot:-0}" = "1" ] && [ "$locked_target" = "performance" ] && is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
      TARGET=game_sustain; REASON=game_thermal; return 0
    fi
    if [ "${t_valid:-0}" != "1" ] && [ "$locked_target" = "performance" ]; then
      if is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
        TARGET=game_sustain; REASON=sensor_unknown; return 0
      fi
      TARGET=balanced; REASON=sensor_unknown; return 0
    fi
    TARGET=$locked_target; REASON=locked; return 0
  fi

  # 3) 游戏/性能应用：普通温度阈值触发温和 game_sustain，而不是骤降到 powersave。
  #    仍由上面的硬温控与原厂 Thermal HAL 保留最终安全控制权。
  is_game=0
  [ "$scr" = "on" ] && { [ "$fg_rule" = "performance" ] || [ "$game_hold" -gt 0 ]; } && is_game=1
  if [ "$is_game" = "1" ]; then
    if [ "${t_valid:-0}" != "1" ]; then
      if is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
        TARGET=game_sustain; REASON=sensor_unknown; return 0
      fi
      TARGET=balanced; REASON=sensor_unknown; return 0
    fi
    if [ "${guard_hot:-0}" = "1" ]; then
      if is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
        TARGET=game_sustain; REASON=game_thermal; return 0
      fi
      # 关闭稳帧档后，普通温度保护阈值仍必须优先于游戏性能档
      TARGET=powersave; REASON=game_heat; return 0
    fi
    if [ "${batt_sustain_hot:-0}" = "1" ] && is_on "$(cfg_get GAME_SUSTAIN_ENABLE 1)"; then
      TARGET=game_sustain; REASON=game_thermal; return 0
    fi
    TARGET=performance; REASON=game; return 0
  fi
  if [ "${guard_hot:-0}" = "1" ]; then TARGET=powersave; REASON=heat; return 0; fi

  # 4) 分应用显式策略（省电/均衡）
  if [ "$scr" = "on" ] && [ -n "$fg_rule" ]; then
    case "$fg_rule" in
      powersave|balanced) TARGET=$fg_rule; REASON=app; return 0 ;;
    esac
  fi

  # 5) 充电
  if is_plugged "$chg"; then
    if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get FAST_CHG_ENABLE 0)" && [ "${fast_chg_active:-0}" = "1" ] && [ "${fast_chg_hot:-0}" = "0" ]; then
      TARGET=powersave; REASON=fastchg; return 0
    fi
    cp=$(cfg_get CHARGE_PROFILE balanced)
    case "$cp" in
      balanced|powersave|performance) TARGET=$cp ;;
      *) TARGET=balanced ;;
    esac
    REASON=charge
    return 0
  fi

  # 6) 低电量（带 3% 回差：≤阈值进省电，≥阈值+3 恢复，防止临界电量反复切档）
  low=$(num "$(cfg_get LOW_BATTERY 20)")
  if [ "$low" -gt 0 ]; then
    if [ "$cap" -le "$low" ]; then
      low_hit=1
    elif [ "$cap" -ge $((low + 3)) ]; then
      low_hit=0
    fi
    if [ "${low_hit:-0}" = "1" ]; then TARGET=powersave; REASON=lowbatt; return 0; fi
  else
    low_hit=0
  fi

  # 7) 息屏 / 夜间
  if [ "$scr" = "off" ] && is_on "$(cfg_get SCREEN_OFF_POWERSAVE 1)"; then
    TARGET=powersave; REASON=screen; return 0
  fi
  if is_on "$(cfg_get NIGHT_ENABLE 1)" && in_night_window; then
    TARGET=powersave; REASON=night; return 0
  fi
  TARGET=balanced
  REASON=normal
}

# v2.0.17：检测到停用（管理器拨开关 / ctl.sh disable / 待卸载）先全量还原
# 再退出。直接调 restore_all 而不走 ctl.sh restore，避免 daemon_stop 把
# 守护自己杀掉导致还原中断。还原是幂等的，重复执行无副作用。
shutdown_restore() {
  slog "检测到模块停用，还原全部改动后守护退出"
  fast_chg_restore
  bypass_write_state 0
  # v2.2.6：不再在此处无条件写 joyose allow（会覆盖用户原值并把精确还原变成“让位”）。
  # 统一交给 restore_all -> restore_settings -> joyose_restore_common 按 orig/written 归属还原。
  if restore_all >/dev/null 2>&1; then
    rm -f "$RUNDIR/refresh.stamp" "$RUNDIR/gpu.state" 2>/dev/null
  else
    slog "停用还原未完全成功，保留 refresh.stamp / gpu.state / settings.bak 等恢复依据"
  fi
  rm -f "$PIDF" 2>/dev/null
  exit 0
}

GSTICK=120
REAP=20

tick=0
last=''
game_hold=0
fg=''
fg_rule=''
t_cpu=-1
t_hard=0
t_batt=0
t_batt_valid=0
t_valid=0
last_game_ts=0
t_zone=none
_sensor_warned=0
chg_hot=0
guard_hot=0
batt_sustain_hot=0
low_hit=0
scr_last=''
hard_hot=0
REASON=auto
force_reapply=0
last_maint=0

while :; do
  module_disabled && shutdown_restore

  # v2.3.1：系统省电模式沿监控（省电期暂停刷新率写入/备份，退出沿自动恢复防 60 焊死）
  saver_watch

  # 每轮重读配置：WebUI/ctl.sh 改配置后立即生效，不再残留旧的 BYPASS_CHG 等值
  cfg_load
  if ! is_on "$(cfg_get SCENE_ENABLE 1)"; then
    # v2.2.6：场景引擎关闭后固定到 PROFILE 档并退出，不再继续自动切档
    _fixed_prof=$(cfg_get PROFILE auto)
    case "$_fixed_prof" in
      balanced|powersave|performance) ;;
      *) _fixed_prof=balanced ;;
    esac
    sh "$CTL" apply "$_fixed_prof" >/dev/null 2>&1 || true
    slog "SCENE_ENABLE=0，已应用固定档位($_fixed_prof)并退出"
    exit 0
  fi
  GSTICK=$(num "$(cfg_get GAME_STICKY_S 60)")
  [ "$GSTICK" -lt 0 ] && GSTICK=0
  REAP=$(num "$(cfg_get REAPPLY_TICKS 20)")
  [ "$REAP" -lt 4 ] && REAP=20

  scr=$(screen_state)
  cap=$(num "$(battery_cap)")
  chg=$(battery_status)

  # 亮屏瞬间 = 新会话：重置温度/电量闩锁，防止昨晚闩住的省电档被陈旧值带进白天
  if [ "$scr" = "on" ] && [ "$scr_last" != "on" ]; then
    guard_hot=0; batt_sustain_hot=0; low_hit=0; chg_hot=0; hard_hot=0
    force_reapply=1
    slog "屏幕点亮，重置温度/电量闩锁"
  fi
  scr_last=$scr

  # 温度：每 tick 单次遍历采样（<5ms）。绝不能只在亮屏采——
  # 否则息屏期间 t_cpu 冻结在睡前高温旧值，早晨被闩锁卡死在省电档（v1.1.3 根因修复）
  tr_out=$(temp_report_detail)
  set -- $tr_out
  t_cpu=${1:--1}
  t_hard=$(num "${2:-0}")
  t_valid=$(num "${3:-0}")
  t_zone=${4:-none}
  case "$t_cpu" in
    -1) t_valid=0 ;;
    ''|*[!0-9]*) t_cpu=-1; t_valid=0 ;;
  esac
  if [ "$t_valid" = "1" ] && [ "$t_cpu" -gt 0 ]; then
    temp_trend=stable
    if [ "${prev_cpu:-0}" -gt 0 ]; then
      if [ "$t_cpu" -ge $((prev_cpu + 2)) ]; then temp_trend=rising
      elif [ "$t_cpu" -le $((prev_cpu - 2)) ]; then temp_trend=falling
      fi
    fi
    prev_cpu=$t_cpu
    if [ "${_sensor_warned:-0}" = "1" ]; then
      _sensor_warned=0
      slog "CPU 温度传感器已恢复: ${t_cpu}C (zone=$t_zone)"
    fi
  else
    temp_trend=unknown
    if [ "${_sensor_warned:-0}" != "1" ]; then
      _sensor_warned=1
      slog "CPU 温度传感器不可用(zone=$t_zone)，保留现有温控闩锁并阻止激进拉升"
    fi
  fi
  t_batt=$(num "$(batt_temp_c)")
  if batt_temp_valid; then t_batt_valid=1; else t_batt_valid=0; fi

  # 前台应用与分应用策略
  if [ "$scr" = "on" ]; then
    # 两级识别：LSP 毫秒级通道优先，拿不到再走 ps 预筛 + dumpsys 兜底（fgsrc 供遥测/管理器显示）
    fg=$(lsp_fg 2>/dev/null) || fg=''
    if [ -n "$fg" ]; then
      fgsrc=lsp
      fg_rule=$(app_rule "$fg" 2>/dev/null)
      # v2.2.4：若 LSP 残留包名命中任意分应用档位/刷新率规则但进程已被杀，降级回 dumpsys 核实
      _lsp_hz=$(app_hz_rule "$fg" 2>/dev/null)
      if { [ -n "$fg_rule" ] || [ -n "$_lsp_hz" ]; } && ! pkg_alive "$fg"; then
        fg=''
        fg_rule=''
      fi
    fi
    if [ -z "$fg" ]; then
      fg=$(fg_pkg dumpsys_only)
      if [ -n "$fg" ]; then
        fgsrc=poll
      else
        fg=''
        fgsrc=idle
      fi
      fg_rule=$(app_rule "$fg" 2>/dev/null)
    fi
    if [ "$fg_rule" = "performance" ]; then
      if [ "$game_hold" -le 0 ]; then slog "识别到性能/游戏前台: $fg"; fi
      game_hold=$GSTICK
    fi
  else
    fg=''
    fg_rule=''
    fgsrc=off
  fi

  decide
  target=$TARGET

  # 息屏轻量 Doze 维护（可选，冷却 7200s）
  if [ "$scr" = "off" ] && is_on "$(cfg_get SCREEN_OFF_MAINT 0)" && ! is_plugged "$chg"; then
    now_s=$(date +%s 2>/dev/null)
    case "$now_s" in ''|*[!0-9]*) now_s=0 ;; esac
    if [ "$now_s" -gt 0 ] && [ $((now_s - last_maint)) -ge 7200 ]; then
      last_maint=$now_s
      sync 2>/dev/null
      dumpsys deviceidle step >/dev/null 2>&1
      slog "息屏轻量维护已执行"
    fi
  fi

  night=0
  in_night_window && night=1
  game=0
  [ "$game_hold" -gt 0 ] && game=1

  if [ "$scr" = "on" ] || [ $((tick % 2)) -eq 0 ] || [ "$target" != "$last" ]; then
    {
      printf 'profile=%s\n' "$target"
      printf 'screen=%s\n' "$scr"
      printf 'battery=%s\n' "$cap"
      printf 'charging=%s\n' "$chg"
      printf 'temp=%s\n' "$t_cpu"
      printf 'temp_valid=%s\n' "$t_valid"
      printf 'temp_zone=%s\n' "$t_zone"
      printf 'temp_hard=%s\n' "$t_hard"
      printf 'temp_batt=%s\n' "$t_batt"
      printf 'foreground=%s\n' "${fg:-none}"
      printf 'fgsrc=%s\n' "${fgsrc:-poll}"
      printf 'fg_rule=%s\n' "${fg_rule:-none}"
      printf 'night=%s\n' "$night"
      printf 'game=%s\n' "$game"
      printf 'game_hold=%s\n' "$game_hold"
      printf 'locked=%s\n' "$(cfg_get PROFILE auto)"
      printf 'reason=%s\n' "${REASON:-auto}"
      case "$REASON" in hot|hotall|heat|heat_locked|chgheat|chgheat_unknown|game_heat) _thstate=protection ;; game_thermal|chgheat_game) _thstate=game_sustain ;; sensor_unknown) _thstate=sensor_unknown ;; *) _thstate=normal ;; esac
      printf 'smartgov_thermal_state=%s\n' "$_thstate"
      printf 'temp_trend=%s\n' "$temp_trend"
      printf 'updated=%s\n' "$(date '+%m-%d %H:%M:%S')"
    } > "$SCENE.tmp" 2>/dev/null && mv -f "$SCENE.tmp" "$SCENE"
  fi

  # v2.2.2：消除开机阶段与手动切档后的重复 apply
  if [ -z "$last" ] && [ -r "$STATE" ]; then
    _cur_st=$(read1 "$STATE" 2>/dev/null) || _cur_st=''
    _app_bid=$(read1 "$RUNDIR/boot.applied_id" 2>/dev/null) || _app_bid=''
    if [ "$_cur_st" = "$target" ] && [ "$_app_bid" = "$(boot_id_get)" ]; then
      last=$target
      slog "开机初始档位($target)已由启动阶段应用，跳过重复调参"
    fi
  elif [ "$target" != "$last" ] && [ "$REASON" = "locked" ] && [ -r "$STATE" ]; then
    _cur_st=$(read1 "$STATE" 2>/dev/null) || _cur_st=''
    if [ "$_cur_st" = "$target" ]; then
      last=$target
      slog "同步手动锁定档位($target)，跳过重复调参"
    fi
  fi

  if [ "$target" != "$last" ]; then
    slog "切档 ${last:-init} -> $target($REASON) | screen=$scr batt=${cap}% chg=$chg cpu=${t_cpu}C hardT=${t_hard}C battT=${t_batt}C fg=${fg:-none} hold=$game_hold"
    if sh "$CTL" apply "$target" nofence >/dev/null 2>&1; then last=$target; fi
    force_reapply=0
  elif [ "$last" != "" ] && [ "$force_reapply" = "1" ]; then
    # 亮屏瞬间强制重刷一次：清理息屏期被系统覆盖的写入，代替息屏时的定期重刷
    sh "$CTL" apply "$target" nofence >/dev/null 2>&1
    force_reapply=0
    slog "亮屏重刷参数 $target"
  elif [ "$last" != "" ] && [ "$scr" = "on" ] && [ $((tick % REAP)) -eq 0 ]; then
    sh "$CTL" apply "$target" nofence >/dev/null 2>&1
  fi

  # 性能/游戏围栏：每周期顶回 PowerKeeper 压频/暗切 60Hz。
  # v2.0.15：game_sustain 档同样围栏（旧版只认 performance，高温进 sustain
  # 就停手，正是游戏锁 60 帧主因之一）
  _eff_hz=0
  if [ "$scr" = "on" ]; then
    _app_hz=$(app_hz_rule "$fg" 2>/dev/null)
    if [ -n "$_app_hz" ]; then
      _eff_hz=$_app_hz
    elif is_on "$(cfg_get GAME_SF_LOCK 0)"; then
      _rl_scope=$(cfg_get REFRESH_LOCK_SCOPE game)
      if [ "$_rl_scope" = "global" ] || [ "$target" = "performance" ] || [ "$target" = "game_sustain" ]; then
        _eff_hz=$(num "$(cfg_get PERF_LOCK_HZ 0)")
      fi
    fi
  fi
  if [ "$_eff_hz" -ge 60 ] && [ "$_eff_hz" -le 165 ]; then
    if [ "$fg_rule" = "performance" ]; then
      sh "$CTL" fence full "$_eff_hz" >/dev/null 2>&1
    else
      sh "$CTL" fence refresh "$_eff_hz" >/dev/null 2>&1
    fi
  elif [ -f "$RUNDIR/sf.locked" ] || [ -f "$RUNDIR/gamefps.stamp" ]; then
    sh "$CTL" unfence >/dev/null 2>&1
  fi

  slept=0
  if [ "$scr" = "on" ]; then
    iv=$(num "$(cfg_get POLL_SCREEN_ON 15)")
    [ "$iv" -lt 5 ] && iv=15
    if { [ "$_eff_hz" -ge 60 ] && [ "$_eff_hz" -le 165 ]; } || { [ "$game_hold" -gt 0 ] && { [ "$target" = "performance" ] || [ "$target" = "game_sustain" ]; }; }; then
      # v2.2.4：分应用刷新率锁生效时缩短检查步长至 3s，切出应用立即跳出释放围栏，避免继续重申旧 Hz；
      # 且 <=60Hz 降刷省电场景无需每片重申围栏子进程，减少刷视频唤醒开销
      _slice_cap=5
      [ -n "$_app_hz" ] && _slice_cap=3
      left=$iv
      while [ "$left" -gt 0 ]; do
        step=$left
        [ "$step" -gt "$_slice_cap" ] && step=$_slice_cap
        sleep "$step"
        left=$((left - step))
        slept=$((slept + step))
        module_disabled && shutdown_restore
        [ "$(screen_state_fast)" != "on" ] && [ "$(screen_state)" != "on" ] && break
        if [ -n "$fg" ] && [ -n "$_app_hz" ]; then
          ! pkg_alive "$fg" && break
          _fg_now=$(fg_pkg 2>/dev/null)
          [ -n "$_fg_now" ] && [ "$_fg_now" != "$fg" ] && break
        fi
        if [ "$_eff_hz" -gt 60 ] && [ "$_eff_hz" -le 165 ]; then
          if [ "$fg_rule" = "performance" ]; then
            sh "$CTL" fence full "$_eff_hz" >/dev/null 2>&1
          else
            sh "$CTL" fence refresh "$_eff_hz" >/dev/null 2>&1
          fi
        fi
      done
    else
      # v2.0.17：分片睡眠，每 5s 查一次停用标记，拨开关后最迟 5s 还原
      left=$iv
      while [ "$left" -gt 0 ]; do
        step=$left
        [ "$step" -gt 5 ] && step=5
        sleep "$step"
        left=$((left - step))
        slept=$((slept + step))
        module_disabled && shutdown_restore
      done
    fi
  else
    iv=$(num "$(cfg_get POLL_SCREEN_OFF 120)")
    [ "$iv" -lt 30 ] && iv=120
    # 息屏分片睡眠（v2.1.1）：每 20s 醒一次并用 screen_state_fast 纯读 sysfs 背光（零 dumpsys），
    # 亮屏瞬间背光 >0 立刻跳出重判定，避免整晚每 10s 调一次 dumpsys power 产生无谓唤醒。
    left=$iv
    while [ "$left" -gt 0 ]; do
      step=$left
      [ "$step" -gt 20 ] && step=20
      sleep "$step"
      left=$((left - step))
      slept=$((slept + step))
      module_disabled && shutdown_restore
      [ "$(screen_state_fast)" = "on" ] && break
    done
  fi

  # v2.0.18：游戏不在前台时粘滞 3 倍速衰减——60s 粘滞在日常应用里约 20s
  # 就退回均衡档降温，切小窗/回个消息再回游戏仍来得及，不再把性能档
  # 顶满整个粘滞期（实测 240s 粘滞是日常发热+高功耗尖峰的主因之一）。
  if [ "$game_hold" -gt 0 ]; then
    if [ "$scr" = "on" ] && [ "$fg_rule" != "performance" ]; then
      game_hold=$((game_hold - slept * 3))
    else
      game_hold=$((game_hold - slept))
    fi
  fi
  [ "$game_hold" -lt 0 ] && game_hold=0
  tick=$((tick + 1))
done
