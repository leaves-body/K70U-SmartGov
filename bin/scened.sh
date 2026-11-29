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

# --- 单实例 ---
if [ -f "$PIDF" ]; then
  old=$(head -n 1 "$PIDF" 2>/dev/null | tr -d '\r')
  if [ -n "$old" ] && kill -0 "$old" 2>/dev/null && \
     [ -r "/proc/$old/cmdline" ] && grep -q scened "/proc/$old/cmdline" 2>/dev/null; then
    exit 0
  fi
fi
echo $$ > "$PIDF" 2>/dev/null
trap 'bypass_active && bypass_set off >/dev/null 2>&1; rm -f "$PIDF" 2>/dev/null; exit 0' TERM INT HUP

# --- 等 framework（late_start 拉起）---
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
  sleep 2
  i=$((i + 1))
done
if [ "$i" -gt 0 ]; then sleep 15; else sleep 3; fi
slog "守护启动 pid=$$"

# 前台应用：优先 dumpsys window（轻），失败退回 activity dump（重）
fg_pkg() {
  # 优先轻量 displays 查询，拿不到再退回完整 dump（降低每 15s 后台开销）
  p=$(dmps window displays \
    | grep -m1 -E 'mCurrentFocus|mFocusedApp' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  p=$(dmps window \
    | grep -m1 -E 'mCurrentFocus|mFocusedApp' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1)
  [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  dmps activity activities \
    | grep -m1 -E 'topResumedActivity|mResumedActivity' \
    | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
    | head -n 1 | cut -d/ -f1
}

# 分应用策略查询：先查 app_profiles.cfg，再查 GAME_PKGS / game_pkgs.txt
app_rule() {
  pkg=$1
  [ -z "$pkg" ] && return 1
  if [ -f "$APPCFG" ]; then
    r=$(awk -F'=' -v p="$pkg" '$1==p {v=$2} END {print v}' "$APPCFG" 2>/dev/null | tr -d '\r ')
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

is_charging() {
  case "$1" in
    Charging|charging|Full|full|"Not charging") return 0 ;;
    *) return 1 ;;
  esac
}

# decide 直接写全局 TARGET
decide() {
  TARGET=balanced
  locked=$(cfg_get PROFILE auto)
  case "$locked" in
    balanced|powersave|performance) TARGET=$locked; return 0 ;;
  esac

  # 1) 绝对温度兜底（全量传感器）
  hard=$(num "$(cfg_get HARD_THERMAL_C 80)")
  if [ "$hard" -gt 0 ] && [ "$t_hard" -ge "$hard" ]; then TARGET=powersave; return 0; fi

  # 2) 游戏/性能应用（含粘滞期）
  if [ "$scr" = "on" ] && [ "$game_hold" -gt 0 ]; then TARGET=performance; return 0; fi

  # 3) CPU 温度保护（带 3°C 回差防抖，杜绝阈值附近反复切档导致帧率乱跳）
  #    & 充电电池温控保护（带 4°C 回差防抖，防充电发热反复切档）
  guard=$(num "$(cfg_get THERMAL_GUARD_C 72)")
  if [ "$guard" -gt 0 ]; then
    if [ "$t_cpu" -ge "$guard" ]; then
      guard_hot=1
    elif [ "$t_cpu" -le $((guard - 3)) ]; then
      guard_hot=0
    fi
    if [ "${guard_hot:-0}" = "1" ]; then TARGET=powersave; return 0; fi
  else
    guard_hot=0
  fi

  cth=$(num "$(cfg_get CHG_THERMAL_C 42)")
  if [ "$cth" -gt 0 ] && is_charging "$chg"; then
    if [ "$t_batt" -ge "$cth" ]; then
      chg_hot=1
    elif [ "$t_batt" -le $((cth - 4)) ]; then
      chg_hot=0
    fi
    if [ "${chg_hot:-0}" = "1" ]; then TARGET=powersave; return 0; fi
  else
    chg_hot=0
  fi

  # 4) 分应用显式策略（省电/均衡）
  if [ "$scr" = "on" ] && [ -n "$fg_rule" ]; then
    case "$fg_rule" in
      powersave|balanced) TARGET=$fg_rule; return 0 ;;
    esac
  fi

  # 5) 充电
  if is_charging "$chg"; then
    cp=$(cfg_get CHARGE_PROFILE balanced)
    case "$cp" in
      balanced|powersave|performance) TARGET=$cp ;;
      *) TARGET=balanced ;;
    esac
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
    if [ "${low_hit:-0}" = "1" ]; then TARGET=powersave; return 0; fi
  else
    low_hit=0
  fi

  # 7) 息屏 / 夜间
  if [ "$scr" = "off" ] && is_on "$(cfg_get SCREEN_OFF_POWERSAVE 1)"; then
    TARGET=powersave; return 0
  fi
  if is_on "$(cfg_get NIGHT_ENABLE 1)" && in_night_window; then
    TARGET=powersave; return 0
  fi
  TARGET=balanced
}

GSTICK=$(num "$(cfg_get GAME_STICKY_S 120)")
[ "$GSTICK" -lt 30 ] && GSTICK=30
REAP=$(num "$(cfg_get REAPPLY_TICKS 20)")
[ "$REAP" -lt 4 ] && REAP=20

tick=0
last=''
game_hold=0
fg=''
fg_rule=''
t_cpu=0
t_hard=0
t_batt=0
chg_hot=0
guard_hot=0
low_hit=0
scr_last=''
force_reapply=0
last_maint=0

while :; do
  [ -f "$RUNDIR/disabled" ] && {
    bypass_active && bypass_set off >/dev/null 2>&1
    slog "模块停用，守护退出"
    rm -f "$PIDF"
    exit 0
  }

  scr=$(screen_state)
  cap=$(num "$(battery_cap)")
  chg=$(battery_status)

  # 亮屏瞬间 = 新会话：重置温度/电量闩锁，防止昨晚闩住的省电档被陈旧值带进白天
  if [ "$scr" = "on" ] && [ "$scr_last" != "on" ]; then
    guard_hot=0; low_hit=0; chg_hot=0
    force_reapply=1
    slog "屏幕点亮，重置温度/电量闩锁"
  fi
  scr_last=$scr

  # 温度：每 tick 单次遍历采样（<5ms）。绝不能只在亮屏采——
  # 否则息屏期间 t_cpu 冻结在睡前高温旧值，早晨被闩锁卡死在省电档（v1.1.3 根因修复）
  tr_out=$(temp_report)
  t_cpu=$(num "${tr_out%% *}")
  t_hard=$(num "${tr_out##* }")
  t_batt=$(num "$(batt_temp_c)")

  # 前台应用与分应用策略
  if [ "$scr" = "on" ]; then
    fg=$(fg_pkg)
    fg_rule=$(app_rule "$fg" 2>/dev/null)
    if [ "$fg_rule" = "performance" ]; then
      if [ "$game_hold" -le 0 ]; then slog "识别到性能/游戏前台: $fg"; fi
      game_hold=$GSTICK
    fi
  else
    fg=''
    fg_rule=''
  fi

  decide
  target=$TARGET

  # 旁路供电联动：仅在开启 BYPASS_CHG=1、亮屏、充电中、性能/游戏态且电量处于安全区间时启用
  if is_on "$(cfg_get BYPASS_CHG 0)"; then
    bmin=$(num "$(cfg_get BYPASS_MIN_BATT 20)")
    bmax=$(num "$(cfg_get BYPASS_MAX_BATT 95)")
    if [ "$scr" = "on" ] && [ "$target" = "performance" ] && is_charging "$chg" && \
       [ "$cap" -ge "$bmin" ] && [ "$cap" -le "$bmax" ]; then
      if ! bypass_active; then
        bypass_set on >/dev/null 2>&1 && slog "旁路供电已开启 (batt=${cap}% fg=${fg:-none})"
      fi
    else
      if bypass_active; then
        bypass_set off >/dev/null 2>&1 && slog "旁路供电已关闭，恢复充电 (batt=${cap}%)"
      fi
    fi
  elif bypass_active; then
    bypass_set off >/dev/null 2>&1
  fi

  # 息屏轻量 Doze 维护（可选，冷却 7200s）
  if [ "$scr" = "off" ] && is_on "$(cfg_get SCREEN_OFF_MAINT 0)" && ! is_charging "$chg"; then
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
  byp=0
  bypass_active && byp=1

  if [ $((tick % 2)) -eq 0 ] || [ "$target" != "$last" ]; then
    {
      printf 'profile=%s\n' "$target"
      printf 'screen=%s\n' "$scr"
      printf 'battery=%s\n' "$cap"
      printf 'charging=%s\n' "$chg"
      printf 'temp=%s\n' "$t_cpu"
      printf 'temp_hard=%s\n' "$t_hard"
      printf 'temp_batt=%s\n' "$t_batt"
      printf 'foreground=%s\n' "${fg:-none}"
      printf 'fg_rule=%s\n' "${fg_rule:-none}"
      printf 'night=%s\n' "$night"
      printf 'game=%s\n' "$game"
      printf 'game_hold=%s\n' "$game_hold"
      printf 'bypass=%s\n' "$byp"
      printf 'locked=%s\n' "$(cfg_get PROFILE auto)"
      printf 'updated=%s\n' "$(date '+%m-%d %H:%M:%S')"
    } > "$SCENE.tmp" 2>/dev/null && mv -f "$SCENE.tmp" "$SCENE"
  fi

  if [ "$target" != "$last" ]; then
    slog "切档 ${last:-init} -> $target | screen=$scr batt=${cap}% chg=$chg cpu=${t_cpu}C battT=${t_batt}C fg=${fg:-none} hold=$game_hold"
    if sh "$CTL" apply "$target" >/dev/null 2>&1; then last=$target; fi
    force_reapply=0
  elif [ "$last" != "" ] && [ "$force_reapply" = "1" ]; then
    # 亮屏瞬间强制重刷一次：清理息屏期被系统覆盖的写入，代替息屏时的定期重刷
    sh "$CTL" apply "$target" >/dev/null 2>&1
    force_reapply=0
    slog "亮屏重刷参数 $target"
  elif [ "$last" != "" ] && [ "$scr" = "on" ] && [ $((tick % REAP)) -eq 0 ]; then
    sh "$CTL" apply "$target" >/dev/null 2>&1
  fi

  if [ "$scr" = "on" ]; then
    iv=$(num "$(cfg_get POLL_SCREEN_ON 15)")
    [ "$iv" -lt 5 ] && iv=15
    sleep "$iv"
  else
    iv=$(num "$(cfg_get POLL_SCREEN_OFF 120)")
    [ "$iv" -lt 30 ] && iv=120
    # 息屏分片睡眠：每 10s 醒一次看屏幕，屏幕一亮立即重判定（消除早晨最长 2 分钟切档延迟）
    left=$iv
    while [ "$left" -gt 0 ]; do
      step=$left
      [ "$step" -gt 10 ] && step=10
      sleep "$step"
      left=$((left - step))
      [ "$(screen_state)" = "on" ] && break
    done
  fi

  [ "$game_hold" -gt 0 ] && game_hold=$((game_hold - iv))
  [ "$game_hold" -lt 0 ] && game_hold=0
  tick=$((tick + 1))
done
