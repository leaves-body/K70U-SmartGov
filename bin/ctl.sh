#!/system/bin/sh
# ==========================================================
#  ctl.sh - 控制入口（CLI / Action 按钮 / WebUI）
#  用法: ctl.sh <command> [args]
# ==========================================================
MODDIR=${0%/*}
export K70U_ROOT=$(dirname "$MODDIR")
. "$MODDIR/common.sh"

TUNE="$MODDIR/tune.sh"
SCENED="$MODDIR/scened.sh"
GPUSH="$MODDIR/gpu.sh"
CMD=${1:-status}
ARG=${2:-}

field() {
  sed -n "s/^$1=//p" "$SCENE" 2>/dev/null | head -n 1
}

gpu_brief() {
  is_on "$(cfg_get GPU_CTRL 1)" || { printf '已关闭'; return 0; }
  if [ -f "$RUNDIR/gpu.state" ]; then
    m=$(sed -n 's/^gpu_max=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)
    b=$(sed -n 's/^backend=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)
    if [ -n "$m" ]; then printf '上限 %sMHz / %s' "$m" "$b"; return 0; fi
  fi
  printf '未锁定'
}

cur_profile() {
  p=$(head -n 1 "$STATE" 2>/dev/null | tr -d '\r')
  [ -z "$p" ] && p=balanced
  printf '%s' "$p"
}

require_root() {
  _uid=$(id -u 2>/dev/null)
  case "$_uid" in
    0) return 0 ;;
    *)
      printf '错误: 权限不足（当前 uid=%s），请使用 root (su -c) 执行此操作\n' "${_uid:-unknown}" >&2
      exit 1
      ;;
  esac
}

require_device() {
  if ! device_ok; then
    printf '机型不匹配（仅支持 rothko / K70 Ultra / 14T Pro），已跳过写入\n' >&2
    return 1
  fi
  return 0
}

disable_reason_label() {
  case "$(module_disable_reason)" in
    user)           printf '用户主动停用' ;;
    manager)        printf '管理器开关停用' ;;
    bootloop_guard) printf 'Bootloop 自动保护触发' ;;
    remove)         printf '等待卸载' ;;
    *)              printf '启用' ;;
  esac
}

daemon_running() {
  [ -f "$PIDF" ] || return 1
  pid=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
  [ -n "$pid" ] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  # v2.2.2：校验 /proc/$pid/cmdline 确为 scened.sh，杜绝 PID 复用导致的状态误判
  if [ -r "/proc/$pid/cmdline" ]; then
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)' || return 1
  fi
  printf '%s' "$pid"
  return 0
}

daemon_start() {
  module_disabled && return 1
  if ! device_ok; then
    log warn "机型不匹配，拒绝启动场景守护"
    return 1
  fi
  is_on "$(cfg_get SCENE_ENABLE 1)" || return 0
  if daemon_running >/dev/null 2>&1; then return 0; fi
  [ -f "$SCENED" ] || return 1
  if command -v nohup >/dev/null 2>&1; then
    nohup sh "$SCENED" </dev/null >/dev/null 2>&1 &
  else
    sh "$SCENED" </dev/null >/dev/null 2>&1 &
  fi
  _ds_i=0
  while [ "$_ds_i" -lt 40 ]; do
    if daemon_running >/dev/null 2>&1; then
      log info "守护进程已拉起"
      return 0
    fi
    sleep 0.05
    _ds_i=$((_ds_i + 1))
  done
  log warn "守护进程拉起失败或启动超时"
  return 1
}

daemon_stop() {
  _fast_stopped=0
  if [ -f "$PIDF" ]; then
    _old=$(head -n 1 "$PIDF" 2>/dev/null | tr -d '\r')
    case "$_old" in
      ''|*[!0-9]*) ;;
      *)
        # v2.2.0：校验 /proc/$_old/cmdline 确为 scened.sh 再 kill，防止 PID 被系统复用后误杀无辜进程
        if [ "$_old" != "$$" ] && [ "$_old" != "$PPID" ] && [ -r "/proc/$_old/cmdline" ]; then
          if tr '\0' ' ' < "/proc/$_old/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)'; then
            kill "$_old" 2>/dev/null
            _dw_i=0
            while [ "$_dw_i" -lt 12 ]; do
              if ! kill -0 "$_old" 2>/dev/null; then
                _fast_stopped=1
                break
              fi
              sleep 0.05
              _dw_i=$((_dw_i + 1))
            done
          fi
        fi
        ;;
    esac
  fi
  if [ "$_fast_stopped" != "1" ]; then
    if command -v pgrep >/dev/null 2>&1; then
      for _pid in $(pgrep -f 'scened\.sh' 2>/dev/null); do
        [ "$_pid" = "$$" ] && continue
        [ "$_pid" = "$PPID" ] && continue
        [ -r "/proc/$_pid/cmdline" ] || continue
        if tr '\0' ' ' < "/proc/$_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)'; then
          kill "$_pid" 2>/dev/null
        fi
      done
    else
      for _p in /proc/[0-9]*; do
        _pid=${_p##*/}
        [ "$_pid" = "$$" ] && continue
        [ "$_pid" = "$PPID" ] && continue
        [ -r "$_p/cmdline" ] || continue
        if tr '\0' ' ' < "$_p/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)'; then
          kill "$_pid" 2>/dev/null
        fi
      done
    fi
  fi
  rm -f "$PIDF" 2>/dev/null
  rmdir "$RUNDIR/scened.lock" 2>/dev/null
  log info "守护进程已停止"
}

REFRESH_STAMP=$RUNDIR/refresh.stamp
apply_refresh() {
  p=$1
  if ! is_on "$(cfg_get REFRESH_ENABLE 0)"; then
    if [ -f "$REFRESH_STAMP" ]; then
      _rf_fail=0
      restore_setting_key system peak_refresh_rate || _rf_fail=1
      restore_setting_key secure user_refresh_rate || _rf_fail=1
      restore_setting_key secure miui_refresh_rate || _rf_fail=1
      if [ "$_rf_fail" = "0" ]; then
        rm -f "$REFRESH_STAMP" 2>/dev/null
        log set "刷新率省电已关闭，已按备份还原刷新率设置"
      else
        log warn "刷新率省电关闭时部分设置还原失败，保留 stamp 待重试"
        return 1
      fi
    fi
    return 0
  fi
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  if ! device_ok; then
    log warn "机型不匹配，跳过刷新率策略写入"
    return 0
  fi

  prev=$(head -n 1 "$REFRESH_STAMP" 2>/dev/null | tr -d '\r')
  [ "$prev" = "$p" ] && return 0

  hz=$(num "$(cfg_get REFRESH_POWERSAVE_HZ 90)")
  [ "$hz" -le 0 ] && hz=90
  [ "$hz" -gt 144 ] && hz=144

  _rf_fail=0
  for k in user_refresh_rate miui_refresh_rate; do
    if [ "$p" = "powersave" ]; then
      # setg 内部包含探测/备份/写入/回读校验，失败不会继续写 stamp
      setg secure "$k" "$hz" || _rf_fail=1
    else
      restore_setting_key secure "$k" || _rf_fail=1
    fi
  done
  if [ "$_rf_fail" != "0" ]; then
    log warn "刷新率策略部分设置失败，未更新 refresh.stamp，等待下次重试"
    return 1
  fi
  printf '%s' "$p" > "$REFRESH_STAMP" 2>/dev/null
  return 0
}

GAME_FPS_STAMP=$RUNDIR/gamefps.stamp
# 从 SurfaceFlinger 探测目标刷新率对应的 0-based config index（与 Scene 锁 120Hz 原理一致）
sf_find_mode_idx() {
  _want=$1
  dmps SurfaceFlinger 2>/dev/null | awk -v hz="$_want" '
    /^[[:space:]]*[0-9]+:/ && /fps/ {
      idx = $1; sub(/:.*/, "", idx)
      if (match($0, /[0-9]+(\.[0-9]+)?[[:space:]]*fps/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/[[:space:]]*fps/, "", s)
        f = int(s + 0.5)
        if (f == hz + 0) { print idx; exit }
      }
    }'
}

# ---------- 显示策略围栏（v2.1.0：不再反击 CPU/PPM 温控） ----------
# PowerKeeper 会在游戏场景压 CPU 上限（实测 CPU 仅 69°C 也把 X4 压到 600MHz）并暗切 60Hz，
# 我方「只收紧不放宽」原则全盘让位，导致游戏锁 60 帧、Scene 强制 120 也被拉回。
# 对策：温度安全区（<THERMAL_GUARD_C）内顶回 CPU 上限并重申显示刷新率；
# 温度越线立即停手还原，交还 OEM 温控（真热保护不变）。不再使用旧版 SF 1035 硬锁
# （行号与模式配置号不一致，曾把 60Hz 当 120Hz 锁死）。
perf_unfence() {
  prev_gf=$(head -n 1 "$GAME_FPS_STAMP" 2>/dev/null | tr -d '\r\n')
  if [ "$prev_gf" = "performance" ] || [ -f "$RUNDIR/sf.locked" ]; then
    _uf_fail=0
    if [ -f "$RUNDIR/sf.locked" ]; then
      if service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1; then
        rm -f "$RUNDIR/sf.locked" 2>/dev/null
      else
        log warn "SurfaceFlinger 1035 解锁失败，保留 sf.locked"
        _uf_fail=1
      fi
    fi
    restore_setting_key system min_refresh_rate || _uf_fail=1
    restore_setting_key system peak_refresh_rate || _uf_fail=1
    restore_setting_key system POWER_PERFORMANCE_MODE_OPEN || _uf_fail=1
    restore_setting_key secure user_refresh_rate || _uf_fail=1
    restore_setting_key secure miui_refresh_rate || _uf_fail=1
    hyperos_link_restore || _uf_fail=1
    if [ "$_uf_fail" = "0" ]; then
      rm -f "$GAME_FPS_STAMP" 2>/dev/null
      log set "刷新率围栏已释放"
      return 0
    fi
    log warn "刷新率围栏部分还原失败，已保留快照与标记待重试"
    return 1
  fi
}

# Joyose 抑制独立于 perf_fence：SF 锁关闭时 perf_fence 会 perf_unfence，
# 不能连带恢复 joyose；仅由 apply_game_120 按档位+配置决定。
joyose_suppress() {
  [ -f "$RUNDIR/joyose.suppressed" ] && return 0
  if ! joyose_pkg_exists; then
    log warn "joyose 包不存在，跳过抑制"
    return 0
  fi
  _jok=0
  for _jop in RUN_IN_BACKGROUND RUN_ANY_IN_BACKGROUND; do
    _jorig=$(joyose_op_get "$_jop") || { log warn "joyose 原状态读取失败($_jop)，跳过不猜测"; continue; }
    if [ "$_jorig" = "ignore" ]; then
      log info "joyose $_jop 原状态已是 ignore，无需修改"
      continue
    fi
    if cmd appops set com.xiaomi.joyose "$_jop" ignore >/dev/null 2>&1; then
      _jaft=$(joyose_op_get "$_jop" 2>/dev/null) || _jaft=''
      if [ "$_jaft" = "ignore" ]; then
        _jb_tmp="$JOYOSE_BAK.tmp.$$"
        [ -f "$JOYOSE_BAK" ] && awk -F'|' -v p="$_jop" '$1!=p' "$JOYOSE_BAK" > "$_jb_tmp" 2>/dev/null || : > "$_jb_tmp"
        printf '%s|%s|%s\n' "$_jop" "$_jorig" "ignore" >> "$_jb_tmp" 2>/dev/null
        mv -f "$_jb_tmp" "$JOYOSE_BAK" 2>/dev/null
        _jok=1
      fi
    fi
  done
  if [ "$_jok" = "1" ]; then
    printf '1\n' > "$RUNDIR/joyose.suppressed" 2>/dev/null
    log set "joyose 后台已抑制（已记录原状态）"
  fi
}
joyose_restore() {
  [ -f "$RUNDIR/joyose.suppressed" ] || [ -f "$JOYOSE_BAK" ] || return 0
  joyose_restore_common
}

# ---- HyperOS 增强联动：性能/游戏档开启 speed_mode / 关闭智能动态刷新率，切回自动还原 ----
hyperos_link_apply() {
  _hl_changed=0
  _hl_fail=0
  if is_on "$(cfg_get SMART_FPS_OFF 1)"; then
    if setg system is_smart_fps 0 >/dev/null 2>&1; then _hl_changed=1; else _hl_fail=1; fi
  fi
  if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get SPEED_MODE_LINK 0)"; then
    if setg system speed_mode 1 >/dev/null 2>&1; then _hl_changed=1; else _hl_fail=1; fi
    if setg secure speed_mode_enable 1 >/dev/null 2>&1; then _hl_changed=1; else _hl_fail=1; fi
  fi
  [ "$_hl_changed" = "1" ] && printf '1\n' > "$RUNDIR/hyperos_link.active" 2>/dev/null
  if [ "$_hl_fail" = "1" ]; then
    log warn "HyperOS 性能联动部分写入失败，已保留标记/快照待重试"
    return 1
  fi
  return 0
}
hyperos_link_restore() {
  [ -f "$RUNDIR/hyperos_link.active" ] || return 0
  _hlr_fail=0
  restore_setting_key system is_smart_fps || _hlr_fail=1
  restore_setting_key system speed_mode || _hlr_fail=1
  restore_setting_key secure speed_mode_enable || _hlr_fail=1
  if [ "$_hlr_fail" = "0" ]; then
    rm -f "$RUNDIR/hyperos_link.active" 2>/dev/null
    return 0
  fi
  log warn "HyperOS 性能联动还原失败，保留 hyperos_link.active 与 settings.bak 待重试"
  return 1
}

perf_fence() {
  # $1=full / refresh；$2=可选目标刷新率（0=强制不锁，60..165=指定锁帧，空/auto=继承全局配置）
  _pf_mode=${1:-full}
  _pf_req=${2:-}
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  # v2.3.1：系统省电模式强制 60 期间让位不硬顶，且不备份刷新率键（防 60 脏值入档）
  if sys_saver_on; then
    if [ -f "$RUNDIR/sf.locked" ]; then
      service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 && rm -f "$RUNDIR/sf.locked" 2>/dev/null
    fi
    return 0
  fi
  if ! device_ok; then
    log warn "机型不匹配，跳过刷新率围栏写入"
    perf_unfence >/dev/null 2>&1 || true
    return 0
  fi
  _pf_hz=0
  _pf_use_sf=0
  case "$_pf_req" in
    0)
      _pf_hz=0
      _pf_use_sf=0
      ;;
    [0-9]*)
      _pf_hz=$(num "$_pf_req")
      [ "$_pf_hz" -ge 60 ] && [ "$_pf_hz" -le 165 ] && _pf_use_sf=1
      ;;
    *)
      if is_on "$(cfg_get GAME_SF_LOCK 0)"; then
        _pf_hz=$(num "$(cfg_get PERF_LOCK_HZ 0)")
        [ "$_pf_hz" -ge 60 ] && [ "$_pf_hz" -le 165 ] && _pf_use_sf=1
      fi
      ;;
  esac
  # 未开启刷新率锁定（或该应用显式配置为不锁/跟随游戏）：立即释放已有 SF 锁与设置，交还游戏自由切帧
  if [ "$_pf_use_sf" != "1" ] || [ "$_pf_hz" -lt 60 ] || [ "$_pf_hz" -gt 165 ]; then
    perf_unfence
    return 0
  fi
  _pf_s1=$(fast_settings get system peak_refresh_rate 2>/dev/null | tr -d '\r'); _pf_s1=${_pf_s1%%.*}
  _pf_s2=$(fast_settings get secure miui_refresh_rate 2>/dev/null | tr -d '\r'); _pf_s2=${_pf_s2%%.*}
  if [ "$_pf_s1" = "$_pf_hz" ] && [ "$_pf_s2" = "$_pf_hz" ] && [ -f "$GAME_FPS_STAMP" ]; then
    _pf_settings_ok=1
  else
    _pf_settings_ok=0
  fi
  if [ "$_pf_settings_ok" != "1" ]; then
    for _pf_k in "system:peak_refresh_rate" "secure:user_refresh_rate" "secure:miui_refresh_rate"; do
      _pf_ns=${_pf_k%%:*}
      _pf_key=${_pf_k#*:}
      settings_probe_key "$_pf_ns" "$_pf_key" || continue
      if ! _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_pf_hz"; then
        settings_bak_record "$_pf_ns" "$_pf_key" "$_pf_hz" || continue
        if fast_settings put "$_pf_ns" "$_pf_key" "$_pf_hz" >/dev/null 2>&1; then
          log set "$_pf_key -> ${_pf_hz}Hz（重申）"
        fi
      fi
    done
    if settings_probe_key system min_refresh_rate && [ "$_SP_STATE" != "missing" ]; then
      settings_bak_record system min_refresh_rate "__DELETE__" &&         fast_settings delete system min_refresh_rate >/dev/null 2>&1
    fi
  fi
  printf 'performance' > "$GAME_FPS_STAMP" 2>/dev/null
  # SurfaceFlinger 1035 模式锁：记录 idx:hz，仅在未锁或目标 Hz 变化时动态探测并切换
  _pf_locked=$(head -n 1 "$RUNDIR/sf.locked" 2>/dev/null | tr -d '\r\n')
  _pf_locked_hz=''
  case "$_pf_locked" in
    *:*) _pf_locked_hz=${_pf_locked#*:} ;;
  esac
  if [ "$_pf_locked_hz" != "$_pf_hz" ]; then
    _pf_idx=$(sf_find_mode_idx "$_pf_hz")
    case "$_pf_idx" in ''|*[!0-9]*) _pf_idx='' ;; esac
    if [ -n "$_pf_idx" ] && [ "$_pf_idx" -lt 16 ]; then
      if service call SurfaceFlinger 1035 i32 "$_pf_idx" >/dev/null 2>&1; then
        printf '%s:%s' "$_pf_idx" "$_pf_hz" > "$RUNDIR/sf.locked" 2>/dev/null
        log set "SurfaceFlinger 模式锁 -> idx $_pf_idx (${_pf_hz}Hz)"
      else
        log warn "SurfaceFlinger 模式锁写入失败: idx $_pf_idx (${_pf_hz}Hz)"
      fi
    fi
  fi
  return 0
}

apply_profile_link() {
  p=$1
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  if ! device_ok; then
    # 非目标机型只允许还原既有标记，绝不新增联动/抑制
    hyperos_link_restore >/dev/null 2>&1 || true
    joyose_restore >/dev/null 2>&1 || true
    return 0
  fi
  _link_fail=0
  if [ "$p" = "performance" ] || [ "$p" = "game_sustain" ]; then
    hyperos_link_apply || _link_fail=1
    if is_on "$(cfg_get GAME_SUPPRESS_JOYOSE 0)"; then joyose_suppress || _link_fail=1; else joyose_restore || _link_fail=1; fi
  else
    hyperos_link_restore || _link_fail=1
    joyose_restore || _link_fail=1
  fi
  return "$_link_fail"
}

apply_game_120() {
  p=$1
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  # v2.0.15：game_sustain（游戏高温稳帧档）同样是打游戏，必须继续围栏，
  # 旧版只认 performance，一进 sustain 就还原刷新率交还 60Hz
  if [ "$p" = "performance" ] || [ "$p" = "game_sustain" ]; then
    perf_fence
    apply_profile_link "$p"
  else
    perf_unfence
    apply_profile_link "$p"
  fi
  return 0
}

apply_fixed_profile() {
  _fp=$1
  device_ok || return 1
  case "$_fp" in balanced|powersave|performance) ;; *) _fp=balanced ;; esac
  sh "$TUNE" "$_fp" >/dev/null 2>&1 || return 1
  apply_game_120 "$_fp" >/dev/null 2>&1 || return 1
  apply_refresh "$_fp" >/dev/null 2>&1 || return 1
  return 0
}

do_settings() {
  module_disabled && { printf '模块已停用（%s），跳过系统设置应用\n' "$(disable_reason_label)"; return 0; }
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || { printf 'framework 未就绪，跳过\n'; return 0; }
  if ! device_ok; then printf '机型不匹配，跳过系统设置应用\n'; return 0; fi
  a=$(cfg_get ANIM_SCALE 0)
  if [ "$a" != "0" ]; then
    for k in window_animation_scale transition_animation_scale animator_duration_scale; do
      setg global "$k" "$a"
    done
    printf '1\n' > "$RUNDIR/anim_scale.applied" 2>/dev/null
  elif [ -f "$RUNDIR/anim_scale.applied" ]; then
    # 按 settings.bak 精确还原用户原缩放值，避免抹掉用户原有的 0.5x 等设置
    for k in window_animation_scale transition_animation_scale animator_duration_scale; do
      restore_setting_key global "$k"
    done
    rm -f "$RUNDIR/anim_scale.applied" 2>/dev/null
  fi
  if is_on "$(cfg_get SCAN_TWEAK 1)"; then
    for k in wifi_scan_always_enabled ble_scan_always_available; do
      [ "$(getg global "$k")" = "1" ] && setg global "$k" 0
    done
    printf '1\n' > "$RUNDIR/scan_tweak.applied" 2>/dev/null
  elif [ -f "$RUNDIR/scan_tweak.applied" ]; then
    # 按 settings.bak 精确还原，绝不强行打开用户原本已关闭的扫描开关
    for k in wifi_scan_always_enabled ble_scan_always_available; do
      restore_setting_key global "$k"
    done
    rm -f "$RUNDIR/scan_tweak.applied" 2>/dev/null
  fi
  if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DEV_ZRAM_ENABLE 0)"; then
    _swp=$(num "$(cfg_get ZRAM_SWAPPINESS 60)")
    [ "$_swp" -lt 10 ] && _swp=10
    [ "$_swp" -gt 100 ] && _swp=100
    _swp_node=/proc/sys/vm/swappiness
    _swp_bak="$RUNDIR/zram.swappiness.bak"
    if [ -r "$_swp_node" ] && [ -w "$_swp_node" ]; then
      # v2.2.2：优先从 backup.tsv 取进入模块前的真实用户原始值，绝不把场景档改过的 100/80 当成用户原值
      if [ ! -s "$_swp_bak" ]; then
        _swp_orig=$(node_orig "$_swp_node" 2>/dev/null | tr -cd '0-9')
        if [ -z "$_swp_orig" ]; then
          _swp_orig=$(head -n 1 "$_swp_node" 2>/dev/null | tr -cd '0-9')
        fi
        [ -n "$_swp_orig" ] && printf '%s\n' "$_swp_orig" > "$_swp_bak" 2>/dev/null
      fi
      if [ -s "$_swp_bak" ] && w "$_swp_node" "$_swp" >/dev/null 2>&1; then
        printf '1\n' > "$RUNDIR/zram.applied" 2>/dev/null
      fi
    fi
  elif [ -f "$RUNDIR/zram.applied" ]; then
    _swp_bak="$RUNDIR/zram.swappiness.bak"
    _swp_orig=$(cat "$_swp_bak" 2>/dev/null | tr -d '\r\n')
    case "$_swp_orig" in ''|*[!0-9]*) _swp_orig='' ;; esac
    if [ -n "$_swp_orig" ] && [ -w /proc/sys/vm/swappiness ] && w /proc/sys/vm/swappiness "$_swp_orig" >/dev/null 2>&1; then
      _swp_after=$(cat /proc/sys/vm/swappiness 2>/dev/null | tr -d '\r\n')
      if [ "$_swp_after" = "$_swp_orig" ]; then
        rm -f "$RUNDIR/zram.applied" "$_swp_bak" 2>/dev/null
      fi
    fi
  fi
  if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get KERNEL_TRACE_OFF 0)"; then
    for _tr in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on; do
      if [ -w "$_tr" ]; then node_backup "$_tr" 2>/dev/null; w "$_tr" 0 >/dev/null 2>&1 || true; fi
    done
    if [ -w /proc/sys/kernel/printk ]; then
      node_backup /proc/sys/kernel/printk 2>/dev/null
      w /proc/sys/kernel/printk 1 >/dev/null 2>&1 || true
    fi
    setg global activity_starts_logging_enabled 0 >/dev/null 2>&1 || true
    printf '1\n' > "$RUNDIR/ktrace.applied" 2>/dev/null
  elif [ -f "$RUNDIR/ktrace.applied" ]; then
    for _tr in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on /proc/sys/kernel/printk; do
      rw "$_tr" >/dev/null 2>&1 || true
    done
    restore_setting_key global activity_starts_logging_enabled >/dev/null 2>&1 || true
    rm -f "$RUNDIR/ktrace.applied" 2>/dev/null
  fi
  printf '系统设置已应用（动画缩放 / 后台扫描 / 内存微调 / 降噪）\n'
}

json_esc() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\r\n'
}

# 实时遥测 JSON（供 WebUI 使用，不依赖中文正则解析）
do_telemetry() {
  enabled=true
  module_disabled && enabled=false
  pid=$(daemon_running 2>/dev/null || printf '')
  lock=$(cfg_get PROFILE auto)
  prof=$(cur_profile)
  scr=$(screen_state)
  cap=$(battery_cap)
  chg=$(battery_status)
  tr_det=$(temp_report_detail)
  set -- $tr_det
  t_cpu=${1:--1}
  t_hard=${2:--1}
  t_valid=${3:-0}
  t_zone=${4:-unknown}
  case "$t_cpu" in -1) ;; ''|*[!0-9]*) t_cpu=-1; t_valid=0 ;; esac
  case "$t_hard" in -1) ;; ''|*[!0-9]*) t_hard=-1 ;; esac
  t_batt=$(num "$(batt_temp_c)")
  pmw=$(num "$(batt_power_mw)")
  fg=''
  if [ -r /data/system/smartgov_fg ]; then
    IFS= read -r _fl < /data/system/smartgov_fg 2>/dev/null || _fl=''
    _fp=${_fl%%|*}
    _ft=${_fl##*|}
    case "$_fp" in ''|*[!A-Za-z0-9._]*) _fp='' ;; esac
    case "$_ft" in ''|*[!0-9]*) _ft=0 ;; esac
    _now_s=$(date +%s 2>/dev/null); case "$_now_s" in ''|*[!0-9]*) _now_s=0 ;; esac
    _up_s=$(cut -d. -f1 /proc/uptime 2>/dev/null); case "$_up_s" in ''|*[!0-9]*) _up_s=0 ;; esac
    if [ -n "$_fp" ] && [ "$_ft" -gt 0 ] && [ $((_ft / 1000)) -ge $((_now_s - _up_s)) ] && [ $((_now_s - _ft / 1000)) -le 180 ]; then
      fg=$_fp
    fi
  fi
  [ -z "$fg" ] && fg=$(field foreground)
  if { [ -z "$fg" ] || [ "$fg" = "none" ]; } && [ "$scr" = "on" ]; then
    _fg_now=$(date +%s 2>/dev/null); case "$_fg_now" in ''|*[!0-9]*) _fg_now=0 ;; esac
    _fg_last=$(num "$(head -n 1 "$RUNDIR/fg_probe.ts" 2>/dev/null)")
    if [ $((_fg_now - _fg_last)) -ge 20 ]; then
      printf '%s\n' "$_fg_now" > "$RUNDIR/fg_probe.ts" 2>/dev/null
      _live_fg=$(dmps window displays \
        | grep -E 'mFocusedApp|mCurrentFocus' \
        | grep -oE '[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+' \
        | head -n 1 | cut -d/ -f1)
      [ -n "$_live_fg" ] && { fg=$_live_fg; printf '%s\n' "$_live_fg" > "$RUNDIR/fg_probe.val" 2>/dev/null; }
    elif [ -r "$RUNDIR/fg_probe.val" ]; then
      _live_fg=$(head -n 1 "$RUNDIR/fg_probe.val" 2>/dev/null | tr -d '\r')
      [ -n "$_live_fg" ] && fg=$_live_fg
    fi
  fi
  [ -z "$fg" ] && fg=none
  fgsrc=$(field fgsrc); [ -z "$fgsrc" ] && fgsrc=poll
  night=$(field night); [ -z "$night" ] && night=0
  hold=$(num "$(field game_hold)")
  gpu_b=$(gpu_brief)

  # 读取三簇实时频率
  clusters_json='['
  first_c=1
  for p in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -d "$p" ] || continue
    IFS= read -r cf < "$p/scaling_cur_freq" 2>/dev/null || cf=0; cf=${cf%%$'\r'*}
    IFS= read -r sf < "$p/scaling_max_freq" 2>/dev/null || sf=0; sf=${sf%%$'\r'*}
    IFS= read -r mf < "$p/cpuinfo_max_freq" 2>/dev/null || mf=0; mf=${mf%%$'\r'*}
    IFS= read -r gov < "$p/scaling_governor" 2>/dev/null || gov=''; gov=${gov%%$'\r'*}
    IFS= read -r cs < "$p/affected_cpus" 2>/dev/null || cs=''; cs=${cs%%$'\r'*}
    [ "$first_c" = "1" ] && first_c=0 || clusters_json="$clusters_json,"
    clusters_json="$clusters_json{\"id\":\"${p##*/}\",\"cpus\":\"$(json_esc "$cs")\",\"cur\":$(num "$cf"),\"scale_max\":$(num "$sf"),\"hw_max\":$(num "$mf"),\"gov\":\"$(json_esc "$gov")\"}"
  done
  clusters_json="$clusters_json]"

  # GPU 实时频率（直接读 sysfs/procfs，不触发 gpu.sh OPP 全表解析）
  gpu_cur=0
  if [ -r /proc/gpufreqv2/gpufreq_status ]; then
    gc=$(grep -m1 'GPU.*OPP' /proc/gpufreqv2/gpufreq_status 2>/dev/null | grep -oE 'Freq:[[:space:]]*[0-9]+' | grep -oE '[0-9]+')
    [ -n "$gc" ] && gpu_cur=$((gc / 1000))
  fi
  # v2.2.0：动态参考频率（带缓存，避免每 2s 轮询反复派生 gpu.sh 子进程）
  gpu_ref=0
  if [ -r "$RUNDIR/gpu_ref.cache" ]; then
    gpu_ref=$(num "$(head -n 1 "$RUNDIR/gpu_ref.cache" 2>/dev/null)")
  fi
  if [ "$gpu_ref" -le 0 ] && [ -f "$GPUSH" ]; then
    gpu_ref=$(num "$(sh "$GPUSH" ref 2>/dev/null | head -n 1)")
    [ "$gpu_ref" -gt 0 ] && printf '%s\n' "$gpu_ref" > "$RUNDIR/gpu_ref.cache" 2>/dev/null
  fi
  [ "$gpu_ref" -le 0 ] && gpu_ref=1300
  if [ "$gpu_cur" -eq 0 ]; then
    for gd in /sys/class/devfreq/*; do
      [ -r "$gd/cur_freq" ] || continue
      case "${gd##*/}" in
        *[Gg][Pp][Uu]*|*[Mm][Aa][Ll][Ii]*)
          IFS= read -r gh < "$gd/cur_freq" 2>/dev/null || gh=''
          gh=${gh%%$'\r'*}
          case "$gh" in ''|*[!0-9]*) ;; *) if [ "$gh" -gt 10000000 ]; then gpu_cur=$((gh / 1000000)); elif [ "$gh" -gt 10000 ]; then gpu_cur=$((gh / 1000)); else gpu_cur=$gh; fi; break ;; esac
          ;;
      esac
    done
  fi
  gpu_max_lock=0
  [ -f "$RUNDIR/gpu.state" ] && gpu_max_lock=$(num "$(sed -n 's/^gpu_max=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)")

  bak_n=0
  [ -f "$BAK" ] && bak_n=$(wc -l < "$BAK" 2>/dev/null)

  # v2.1.2：MTK 节点与 A720 地板实测验证状态（供 WebUI 诊断展示）
  _node_st() {
    _nk=$1
    if [ -f "$RUNDIR/nodes.state" ]; then
      _nv=$(awk -F'=' -v k="$_nk" '$1==k {print substr($0, length(k)+2); exit}' "$RUNDIR/nodes.state" 2>/dev/null)
      [ -n "$_nv" ] && { printf '%s' "$_nv"; return 0; }
    fi
    printf 'unknown|pending'
  }
  nodes_json="{"
  nodes_json="${nodes_json}\"fpsgo_gcc\":\"$(json_esc "$(_node_st fpsgo_gcc)")\","
  nodes_json="${nodes_json}\"fpsgo_aff\":\"$(json_esc "$(_node_st fpsgo_aff)")\","
  nodes_json="${nodes_json}\"ged_margin\":\"$(json_esc "$(_node_st ged_margin)")\","
  nodes_json="${nodes_json}\"migt_perf\":\"$(json_esc "$(_node_st migt_perf)")\","
  nodes_json="${nodes_json}\"a720_floor\":\"$(json_esc "$(_node_st a720_floor)")\""
  nodes_json="${nodes_json}}"

  _dis_reason=$(module_disable_reason)
  _b_stage=$(read1 "$RUNDIR/boot.stage" 2>/dev/null) || _b_stage=unknown
  _b_cnt=$(num "$(read1 "$RUNDIR/boot_count" 2>/dev/null)")
  _app_ok=0
  if [ "$enabled" = "true" ] && [ -s "$RUNDIR/last_apply.ok" ]; then
    _app_ok=1
  fi
  printf '{'
  _mv=$(sed -n 's/^version=v\{0,1\}//p' "$K70U_ROOT/module.prop" 2>/dev/null | head -n 1)
  [ -z "$_mv" ] && _mv=2.2.6
  printf '"version":"%s",' "$_mv"
  printf '"api_version":%s,' "${SMARTGOV_API_VERSION:-2}"
  _dev_name=$(read_device_field DEVICE_NAME)
  _dev_code=$(read_device_field DEVICE_CODENAME)
  _dev_model=$(read_device_field DEVICE_MODEL)
  printf '"device_name":"%s",' "$(json_esc "$_dev_name")"
  printf '"device_codename":"%s",' "$(json_esc "$_dev_code")"
  printf '"device_model":"%s",' "$(json_esc "$_dev_model")"
  printf '"enabled":%s,' "$enabled"
  printf '"disable_reason":"%s",' "$(json_esc "$_dis_reason")"
  printf '"boot_stage":"%s",' "$(json_esc "$_b_stage")"
  printf '"boot_count":%s,' "$_b_cnt"
  printf '"applied_ok":%s,' "$_app_ok"
  printf '"profile":"%s",' "$(json_esc "$prof")"
  printf '"locked":"%s",' "$(json_esc "$lock")"
  printf '"daemon_pid":"%s",' "$(json_esc "$pid")"
  printf '"screen":"%s",' "$(json_esc "$scr")"
  printf '"battery":%s,' "$(num "$cap")"
  printf '"charging":"%s",' "$(json_esc "$chg")"
  printf '"power_mw":%s,' "$pmw"
  printf '"temp_cpu":%s,' "$t_cpu"
  printf '"temp_hard":%s,' "$t_hard"
  printf '"temp_valid":%s,' "$t_valid"
  printf '"temp_zone":"%s",' "$(json_esc "$t_zone")"
  printf '"temp_batt":%s,' "$t_batt"
  printf '"foreground":"%s",' "$(json_esc "$fg")"
  printf '"fgsrc":"%s",' "$(json_esc "$fgsrc")"
  printf '"night":%s,' "$(num "$night")"
  printf '"game_hold":%s,' "$hold"
  printf '"reason":"%s",' "$(json_esc "$(field reason)")"
  _st_raw=$(field smartgov_thermal_state)
  _rsn=$(field reason)
  _th_stage=normal
  case "$_st_raw" in
    protection) _th_stage=protect ;;
    game_sustain) _th_stage=warn ;;
    sensor_unknown) _th_stage=sensor_unknown ;;
    *)
      _gd=$(num "$(cfg_get THERMAL_GUARD_C 78)")
      if [ "$t_valid" != "1" ]; then _th_stage=sensor_unknown
      elif [ "$_gd" -gt 0 ] && [ "$t_cpu" -ge "$_gd" ]; then _th_stage=protect
      elif [ "$t_batt" -ge 43 ]; then _th_stage=warn
      fi
      ;;
  esac
  _gm_stage=idle
  if [ "$hold" -gt 0 ] || [ "$prof" = "performance" ] || [ "$prof" = "game_sustain" ]; then
    if [ "$_st_raw" = "protection" ]; then _gm_stage=protect
    elif [ "$prof" = "game_sustain" ] || [ "$_st_raw" = "game_sustain" ]; then _gm_stage=steady
    else _gm_stage=normal
    fi
  fi
  _sys_th=active
  _oem_thr=0
  for _cp in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -d "$_cp" ] || continue
    IFS= read -r _sf < "$_cp/scaling_max_freq" 2>/dev/null || _sf=0; _sf=${_sf%%$'\r'*}
    IFS= read -r _mf < "$_cp/cpuinfo_max_freq" 2>/dev/null || _mf=0; _mf=${_mf%%$'\r'*}
    _cm=$(mine_get "cpu.${_cp##*/}" 2>/dev/null || printf '')
    case "$_sf" in ''|*[!0-9]*) _sf=0 ;; esac
    case "$_mf" in ''|*[!0-9]*) _mf=0 ;; esac
    if [ "$_sf" -gt 0 ] && [ "$_mf" -gt 0 ]; then
      if [ -n "$_cm" ]; then
        [ "$_sf" -lt "$_cm" ] && _oem_thr=1
      elif [ "$_sf" -lt $((_mf * 95 / 100)) ]; then
        _oem_thr=1
      fi
    fi
  done
  [ "$_oem_thr" = "1" ] && _sys_th=throttling
  printf '"smartgov_thermal_state":"%s",' "$(json_esc "$_st_raw")"
  printf '"thermal_stage":"%s",' "$_th_stage"
  printf '"game_stage":"%s",' "$_gm_stage"
  printf '"sys_thermal":"%s",' "$_sys_th"
  printf '"gpu_brief":"%s",' "$(json_esc "$gpu_b")"
  printf '"gpu_cur":%s,' "$gpu_cur"
  printf '"gpu_ref":%s,' "$gpu_ref"
  printf '"gpu_lock":%s,' "$gpu_max_lock"
  printf '"backup_count":%s,' "$(num "$bak_n")"
  printf '"nodes":%s,' "$nodes_json"
  _ram_tot=0; _ram_avail=0; _sw_tot=0; _sw_free=0; _swappiness=60
  if [ -r /proc/meminfo ]; then
    while IFS=': ' read -r _mk _mv _mu; do
      case "$_mv" in ''|*[!0-9]*) continue ;; esac
      case "$_mk" in
        MemTotal) _ram_tot=$(( _mv / 1024 )) ;;
        MemAvailable) _ram_avail=$(( _mv / 1024 )) ;;
        SwapTotal) _sw_tot=$(( _mv / 1024 )) ;;
        SwapFree) _sw_free=$(( _mv / 1024 )) ;;
      esac
    done < /proc/meminfo
  fi
  _ram_used=$(( _ram_tot - _ram_avail )); [ "$_ram_used" -lt 0 ] && _ram_used=0
  _sw_used=$(( _sw_tot - _sw_free )); [ "$_sw_used" -lt 0 ] && _sw_used=0
  if [ -r /proc/sys/vm/swappiness ]; then
    IFS= read -r _swappiness < /proc/sys/vm/swappiness 2>/dev/null || _swappiness=60
    case "$_swappiness" in ''|*[!0-9]*) _swappiness=60 ;; esac
  fi
  _fc_act=0; [ -f "$RUNDIR/fast_chg.active" ] && _fc_act=1
  printf '"ram_total_mb":%s,"ram_used_mb":%s,"swap_total_mb":%s,"swap_used_mb":%s,"swappiness":%s,"fast_chg_active":%s,' "$_ram_tot" "$_ram_used" "$_sw_tot" "$_sw_used" "$_swappiness" "$_fc_act"
  printf '"clusters":%s' "$clusters_json"
  printf '}\n'
}

do_status() {
  dev="$(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null) / $(getprop ro.board.platform 2>/dev/null)"
  if module_disabled; then
    enabled="停用（$(disable_reason_label)）"
  else
    enabled=启用
  fi
  _st_stage=$(read1 "$RUNDIR/boot.stage" 2>/dev/null) || _st_stage=unknown
  _st_bcnt=$(num "$(read1 "$RUNDIR/boot_count" 2>/dev/null)")
  pid=$(daemon_running) || pid='未运行'
  n=0
  [ -f "$BAK" ] && n=$(wc -l < "$BAK" 2>/dev/null)
  lock=$(cfg_get PROFILE auto)
  case "$lock" in
    auto) locknote='自动（场景引擎判定）' ;;
    *)    locknote="已锁定 $lock —— 游戏自动切档在此状态下不生效" ;;
  esac
  printf '==========================================\n'
  _mv=$(sed -n 's/^version=v\{0,1\}//p' "$K70U_ROOT/module.prop" 2>/dev/null | head -n 1)
  [ -z "$_mv" ] && _mv=2.2.6
  printf ' K70U 智能省电流畅调度  v%s\n' "$_mv"
  printf '==========================================\n'
  printf ' 机型      : %s\n' "$dev"
  printf ' 模块状态  : %s\n' "$enabled"
  printf ' 启动阶段  : %s（启动失败计数: %s）\n' "$_st_stage" "$_st_bcnt"
  printf ' 当前档位  : %s\n' "$(cur_profile)"
  printf ' 配置档位  : %s\n' "$locknote"
  printf ' 场景守护  : %s\n' "$pid"
  printf ' 屏幕/电量 : %s / %s%% (%s)\n' "$(field screen)" "$(field battery)" "$(field charging)"
  printf ' 温度/前台 : CPU %s°C / 电池 %s°C / %s\n' "$(field temp)" "$(field temp_batt)" "$(field foreground)"
  printf ' 夜间/游戏 : %s / %s（保持 %ss）\n' "$(field night)" "$(field game)" "$(field game_hold)"
  printf ' GPU 控制  : %s\n' "$(gpu_brief)"
  printf ' 已备份节点: %s 项（可一键还原）\n' "$n"
  printf ' 日志      : %s\n' "$LOG"
  printf '==========================================\n'
}

do_doctor() {
  printf '===== K70U 模块自检（只读，不改任何参数）=====\n'
  printf '机型: %s\n' "$(getprop ro.product.model 2>/dev/null)"
  printf '设备: %s / vendor:%s\n' "$(getprop ro.product.device 2>/dev/null)" "$(getprop ro.product.vendor.device 2>/dev/null)"
  printf '平台: %s / 硬件:%s / API:%s\n' "$(getprop ro.board.platform 2>/dev/null)" "$(getprop ro.hardware 2>/dev/null)" "$(getprop ro.build.version.sdk 2>/dev/null)"
  printf '内核: %s\n' "$(uname -r 2>/dev/null)"

  printf '\n--- CPU 簇 / governor ---\n'
  for p in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -d "$p" ] || continue
    g=$(head -n 1 "$p/scaling_governor" 2>/dev/null | tr -d '\r')
    mx=$(head -n 1 "$p/cpuinfo_max_freq" 2>/dev/null | tr -d '\r')
    smx=$(head -n 1 "$p/scaling_max_freq" 2>/dev/null | tr -d '\r')
    cur=$(head -n 1 "$p/scaling_cur_freq" 2>/dev/null | tr -d '\r')
    cs=$(head -n 1 "$p/affected_cpus" 2>/dev/null | tr -d '\r')
    printf '%s  gov=%s  cur=%s  scale_max=%s  hw_max=%s  cpus=%s\n' "${p##*/}" "$g" "$cur" "$smx" "$mx" "$cs"
    for d in "$p/$g" "$p/sugov_ext" "$p/schedutil" "$p/sched_pixel"; do
      [ -d "$d" ] || continue
      printf '        tunables: %s  up=%s down=%s\n' "${d}" \
        "$(head -n 1 "$d/up_rate_limit_us" 2>/dev/null | tr -d '\r')" \
        "$(head -n 1 "$d/down_rate_limit_us" 2>/dev/null | tr -d '\r')"
      break
    done
  done

  printf '\n--- cgroup uclamp / cpuset ---\n'
  for base in /dev/cpuctl /dev/cpuctl_ksu; do
    [ -d "$base" ] || continue
    for g in top-app foreground background system-background; do
      d=$base/$g
      [ -d "$d" ] || continue
      printf '%s/%s  min=%s max=%s latency=%s\n' "$base" "$g" \
        "$(head -n 1 "$d/cpu.uclamp.min" 2>/dev/null | tr -d '\r')" \
        "$(head -n 1 "$d/cpu.uclamp.max" 2>/dev/null | tr -d '\r')" \
        "$(head -n 1 "$d/cpu.uclamp.latency_sensitive" 2>/dev/null | tr -d '\r')"
    done
  done
  f=/dev/cpuset/system-background/cpus
  if [ -f "$f" ]; then
    cur=$(head -n 1 "$f" 2>/dev/null | tr -d ' \r')
    printf '/dev/cpuset/system-background/cpus = %s（期望 0-6，收窄会导致下拉卡）\n' "$cur"
  fi

  printf '\n--- 温度与电源 ---\n'
  tr_out=$(temp_report)
  printf 'CPU 口径: %s°C | 全量最高: %s°C | 电池: %s°C | 功率: %s mW\n' \
    "${tr_out%% *}" "${tr_out##* }" "$(batt_temp_c)" "$(batt_power_mw)"

  printf '\n--- GPU ---\n'
  [ -f "$GPUSH" ] && sh "$GPUSH" status

  printf '\n--- PPM 硬锁 ---\n'
  if [ -r /proc/ppm/policy/hard_userlimit_max_cpu_freq ]; then
    cat /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
  else
    printf 'n/a\n'
  fi

  printf '\n--- MT6989 FPSGO / GED / MIgT / A720 地板（含写后回读状态）---\n'
  _d_gcc=$(read1 /sys/module/mtk_fpsgo/parameters/gcc_enable 2>/dev/null) || _d_gcc=不支持
  _d_aff=$(read1 /sys/module/mtk_fpsgo/parameters/boost_affinity 2>/dev/null) || _d_aff=不支持
  _d_ged=$(read1 /sys/kernel/ged/hal/dvfs_margin_value 2>/dev/null) || _d_ged=不支持
  _d_migt=$(read1 /sys/module/migt/parameters/perf_mod 2>/dev/null) || _d_migt=不支持
  printf 'fpsgo gcc_enable=%s  boost_affinity=%s\n' "$_d_gcc" "$_d_aff"
  printf 'ged dvfs_margin_value=%s  migt perf_mod=%s\n' "$_d_ged" "$_d_migt"
  if [ -f "$RUNDIR/nodes.state" ]; then
    printf '实测验证状态:\n'
    cat "$RUNDIR/nodes.state" 2>/dev/null
  fi

  printf '\n--- 刷新率设置 ---\n'
  printf 'user_refresh_rate = %s\n' "$(getg secure user_refresh_rate)"
  printf 'miui_refresh_rate = %s\n' "$(getg secure miui_refresh_rate)"
  printf 'peak_refresh_rate = %s\n' "$(getg system peak_refresh_rate)"
  printf 'min_refresh_rate  = %s\n' "$(getg system min_refresh_rate)"
  printf 'POWER_PERFORMANCE_MODE_OPEN = %s\n' "$(getg system POWER_PERFORMANCE_MODE_OPEN)"

  printf '\n--- 关键节点权限检查（存在/可读/可写）---\n'
  for _np in \
    /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq \
    /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq \
    /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq \
    /dev/cpuctl/top-app/cpu.uclamp.min \
    /dev/cpuset/system-background/cpus \
    /proc/ppm/policy/hard_userlimit_max_cpu_freq \
    /sys/module/mtk_fpsgo/parameters/gcc_enable \
    /sys/kernel/ged/hal/dvfs_margin_value \
    "$CFG"; do
    if [ ! -e "$_np" ]; then
      printf '[MISS] %s\n' "$_np"
    elif [ -r "$_np" ] && [ -w "$_np" ]; then
      printf '[INFO exists+r+w; 未验证实际生效] %s\n' "$_np"
    elif [ -r "$_np" ]; then
      printf '[RO r--] %s\n' "$_np"
    else
      printf '[DENY ---] %s\n' "$_np"
    fi
  done

  printf '\n--- 期望 vs 实际状态回读一致性 ---\n'
  _exp_prof=$(cfg_get PROFILE auto)
  _act_prof=$(cur_profile)
  _dpid=$(daemon_running 2>/dev/null)
  if [ "$_exp_prof" = "auto" ]; then
    if [ -n "$_dpid" ]; then
      printf '档位策略: 配置=auto  当前=%s  守护=PID %s  [OK]\n' "$_act_prof" "$_dpid"
    else
      printf '档位策略: 配置=auto  当前=%s  守护=未运行  [WARN 需重载或启用模块]\n' "$_act_prof"
    fi
  elif [ "$_exp_prof" = "$_act_prof" ]; then
    printf '档位策略: 配置=%s  当前=%s  [OK]\n' "$_exp_prof" "$_act_prof"
  else
    printf '档位策略: 配置=%s  当前=%s  [WARN 状态漂移]\n' "$_exp_prof" "$_act_prof"
  fi
  _exp_cs=$(cfg_get CPUSET_SYSBG 0-6)
  _act_cs=$(head -n 1 /dev/cpuset/system-background/cpus 2>/dev/null | tr -d ' \r')
  if [ -z "$_act_cs" ]; then
    printf 'cpuset sysbg: 配置=%s  实际=n/a  [INFO]\n' "$_exp_cs"
  elif [ "$_exp_cs" = "$_act_cs" ]; then
    printf 'cpuset sysbg: 配置=%s  实际=%s  [OK]\n' "$_exp_cs" "$_act_cs"
  else
    printf 'cpuset sysbg: 配置=%s  实际=%s  [WARN 不一致]\n' "$_exp_cs" "$_act_cs"
  fi
  _exp_sf=$(cfg_get GAME_SF_LOCK 0)
  _exp_hz=$(cfg_get PERF_LOCK_HZ 0)
  _sf_stamp=$( [ -f "$RUNDIR/sf.locked" ] && printf '已激活' || printf '未锁定' )
  printf 'SF 刷率围栏: 配置=%s(%sHz)  围栏状态=%s\n' "$_exp_sf" "$_exp_hz" "$_sf_stamp"
  _exp_gpu=$(cfg_get GPU_CTRL 1)
  _act_gpu=$( [ -f "$RUNDIR/gpu.state" ] && cat "$RUNDIR/gpu.state" 2>/dev/null | tr '\n' ' ' || printf 'auto' )
  printf 'GPU 控制: 配置=%s  状态=%s\n' "$_exp_gpu" "$_act_gpu"

  printf '\n--- 配置事务残留检查 ---\n'
  _tx_left=0
  for _txf in "$CFG".tx.bak.*; do
    [ -f "$_txf" ] || continue
    printf '[WARN] 发现事务备份：%s（请先检查配置与日志，不要直接删除）\n' "$_txf"
    _tx_left=$((_tx_left + 1))
  done
  [ "$_tx_left" -eq 0 ] && printf '[OK] 未发现遗留事务备份\n'

  printf '\n--- 潜在冲突调度/温控模块扫描 ---\n'
  _conf_cnt=0
  for _mdir in /data/adb/modules/*; do
    [ -d "$_mdir" ] || continue
    _mid=${_mdir##*/}
    [ "$_mid" = "k70u_smartgov" ] && continue
    [ -f "$_mdir/disable" ] && continue
    [ -f "$_mdir/remove" ] && continue
    _mprop="$_mdir/module.prop"
    [ -f "$_mprop" ] || continue
    _mname=$(grep -m1 '^name=' "$_mprop" 2>/dev/null | cut -d= -f2-)
    _mdesc=$(grep -m1 '^description=' "$_mprop" 2>/dev/null | cut -d= -f2-)
    if printf '%s %s %s' "$_mid" "$_mname" "$_mdesc" | grep -qiE 'uperf|fas[-_]?rs|scene|yc[-_]?sched|thermal|joyose|feason|sched|governor|fpsgo|copper|asopt|dimensity|mtk.*tweak|cpu.*boost'; then
      printf '[WARN 冲突风险] %s (%s)\n' "$_mid" "${_mname:-未知名称}"
      _conf_cnt=$((_conf_cnt + 1))
    fi
  done
  [ "$_conf_cnt" -eq 0 ] && printf '未发现启用中的冲突调度/温控模块 [OK]\n'

  printf '\n===== 自检结束 =====\n'
}

do_apps() {
  sub=${ARG:-list}
  pkg=$3
  mode=$4
  case "$sub" in
    list)
      [ -f "$APPCFG" ] && grep -vE '^[[:space:]]*(#|$)' "$APPCFG" 2>/dev/null || true
      ;;
    pkgs)
      pm list packages -3 2>/dev/null | sed 's/^package://' | sort
      ;;
    set)
      hz=$5
      [ -z "$pkg" ] && { printf '用法: ctl.sh apps set <pkg> <performance|balanced|powersave> [auto|0|60|90|120|144]\n'; return 1; }
      printf '%s' "$pkg" | grep -qE '^[A-Za-z0-9._-]+$' || { printf '无效包名: %s\n' "$pkg"; return 1; }
      case "$mode" in
        performance|balanced|powersave) ;;
        *) printf '无效档位: %s\n' "$mode"; return 1 ;;
      esac
      val="$mode"
      case "$hz" in
        ''|auto) ;;
        0|60|90|120|144) val="${mode}:${hz}" ;;
        *) printf '无效刷新率: %s（可选 auto/0/60/90/120/144）\n' "$hz"; return 1 ;;
      esac
      [ -f "$APPCFG" ] || printf '# K70U SmartGov 分应用档位\n' > "$APPCFG"
      awk -F'=' -v p="$pkg" '$1!=p {print}' "$APPCFG" > "$APPCFG.tmp" 2>/dev/null && mv -f "$APPCFG.tmp" "$APPCFG"
      printf '%s=%s\n' "$pkg" "$val" >> "$APPCFG"
      chmod 0644 "$APPCFG" 2>/dev/null
      printf '%s=%s 已保存\n' "$pkg" "$val"
      ;;
    del)
      [ -z "$pkg" ] && return 1
      printf '%s' "$pkg" | grep -qE '^[A-Za-z0-9._-]+$' || return 1
      [ -f "$APPCFG" ] || return 0
      awk -F'=' -v p="$pkg" '$1!=p {print}' "$APPCFG" > "$APPCFG.tmp" 2>/dev/null && mv -f "$APPCFG.tmp" "$APPCFG"
      printf '已移除 %s 的独立策略\n' "$pkg"
      ;;
  esac
}

case "$CMD" in
  status)     do_status ;;
  telemetry)  do_telemetry ;;
  doctor)     do_doctor ;;

  gpu)
    shift
    [ -f "$GPUSH" ] || { printf 'gpu.sh 不存在\n'; exit 1; }
    case "${1:-status}" in
      status|ref) ;;
      *) require_root ;;
    esac
    if [ $# -eq 0 ]; then sh "$GPUSH" status; else sh "$GPUSH" "$@"; fi
    ;;

  apps)
    do_apps "$@"
    ;;

  apply)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    case "$ARG" in
      auto|boot|'') p=balanced ;;
      *) p=$ARG ;;
    esac
    sh "$TUNE" "$p" || {
      _rc=$?
      printf '档位应用失败（调参脚本退出码 %s），未报告成功\n' "$_rc" >&2
      exit "$_rc"
    }
    if [ "$3" != "nofence" ]; then
      apply_game_120 "$p" || { printf '游戏刷新率策略应用失败\n' >&2; exit 1; }
    else
      apply_profile_link "$p"
    fi
    apply_refresh "$p" || { printf '刷新率策略应用失败\n' >&2; exit 1; }
    ;;

  refresh)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    sh "$TUNE" "$(cur_profile)" >/dev/null 2>&1 || {
      _rc=$?
      printf '重新应用失败（退出码 %s）\n' "$_rc" >&2
      exit "$_rc"
    }
    printf '已重新应用当前档位\n'
    ;;

  fence)
    require_root
    require_device || exit 1
    # ctl.sh fence [full|refresh] [hz]
    perf_fence "$ARG" "$3"
    ;;
  unfence)
    require_root
    _unf_rc=0
    perf_unfence || _unf_rc=1
    hyperos_link_restore || _unf_rc=1
    joyose_restore || _unf_rc=1
    if [ "$_unf_rc" = "0" ]; then
      printf '已解除游戏刷新率锁定\n'
    else
      printf '刷新率/联动还原未完全完成，已保留快照待重试\n' >&2
      exit 1
    fi
    ;;

  display)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    _disp_p=$(cur_profile)
    case "$_disp_p" in balanced|powersave|performance) ;; *) _disp_p=balanced ;; esac
    apply_profile_link "$_disp_p" || { printf '性能联动策略应用失败\n' >&2; exit 1; }
    apply_refresh "$_disp_p" || { printf '刷新率策略应用失败\n' >&2; exit 1; }
    ;;

  settings)
    require_root
    require_device || exit 1
    do_settings
    ;;

  auto|balanced|powersave|performance)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    _old_profile=$(cfg_get PROFILE auto)
    cfg_set PROFILE "$CMD" || { printf '档位配置写入失败\n' >&2; exit 1; }
    _apply_prof=$CMD
    [ "$_apply_prof" = "auto" ] && _apply_prof=balanced
    _apply_out=$(sh "$TUNE" "$_apply_prof" 2>&1)
    _apply_rc=$?
    [ -n "$_apply_out" ] && printf '%s\n' "$_apply_out"
    if [ "$_apply_rc" -ne 0 ]; then
      cfg_set PROFILE "$_old_profile" >/dev/null 2>&1
      printf '档位应用失败，已尝试恢复原配置 %s\n' "$_old_profile" >&2
      exit "$_apply_rc"
    fi
    apply_game_120 "$_apply_prof" || { cfg_set PROFILE "$_old_profile" >/dev/null 2>&1; printf '游戏刷新率策略应用失败\n' >&2; exit 1; }
    apply_refresh "$_apply_prof" || { cfg_set PROFILE "$_old_profile" >/dev/null 2>&1; printf '刷新率策略应用失败\n' >&2; exit 1; }
    printf '配置档位已锁定为: %s\n' "$CMD"
    if [ "$CMD" != "auto" ]; then
      printf '注意: 锁定档位后「前台游戏/分应用自动切档」不再生效，需要自动请切回 auto\n'
    fi
    ;;

  cycle)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    p=$(cfg_get PROFILE auto)
    case "$p" in
      auto)        nxt=powersave ;;
      powersave)   nxt=balanced ;;
      balanced)    nxt=performance ;;
      performance) nxt=auto ;;
      *)           nxt=auto ;;
    esac
    _old_profile=$p
    cfg_set PROFILE "$nxt" || { printf '档位配置写入失败，未切换\n' >&2; exit 1; }
    _apply_profile=$nxt
    [ "$_apply_profile" = "auto" ] && _apply_profile=balanced
    if sh "$TUNE" "$_apply_profile"; then
      :
    else
      _rc=$?
      cfg_set PROFILE "$_old_profile" >/dev/null 2>&1
      printf '切档失败，已尝试恢复原配置档位 %s\n' "$_old_profile" >&2
      exit "$_rc"
    fi
    if ! apply_game_120 "$_apply_profile" || ! apply_refresh "$_apply_profile"; then
      cfg_set PROFILE "$_old_profile" >/dev/null 2>&1
      printf '切档的显示策略应用失败，已尝试恢复原配置档位 %s\n' "$_old_profile" >&2
      exit 1
    fi
    if [ "$nxt" = "auto" ]; then
      printf '已切回: auto（场景自动，守护进程会按需调档）\n'
    else
      printf '已切换档位: %s\n' "$nxt"
    fi
    printf '说明: auto -> powersave -> balanced -> performance -> auto\n'
    printf '当前配置: PROFILE=%s\n' "$nxt"
    ;;

  set)
    require_root
    key=$ARG
    val=$3
    if [ -z "$key" ] || [ -z "$val" ]; then
      printf '用法: ctl.sh set KEY VALUE\n'
    else
      if cfg_set "$key" "$val"; then
        case "$key" in ANIM_SCALE|SCAN_TWEAK|DEV_MODE|DEV_ZRAM_ENABLE|ZRAM_SWAPPINESS|KERNEL_TRACE_OFF) do_settings >/dev/null 2>&1 ;; esac
        printf 'OK %s=%s\n' "$key" "$val"
      else
        printf 'ERROR 配置写入失败: %s\n' "$key" >&2
        exit 1
      fi
    fi
    ;;

  setbatch)
    require_root
    shift
    if [ $# -eq 0 ]; then
      printf '用法: ctl.sh setbatch KEY1=VAL1 [KEY2=VAL2 ...]\n' >&2
      exit 1
    fi
    if cfg_set_batch "$@"; then
      case " $* " in *" ANIM_SCALE="*|*" SCAN_TWEAK="*|*" DEV_MODE="*|*" DEV_ZRAM_ENABLE="*|*" ZRAM_SWAPPINESS="*|*" KERNEL_TRACE_OFF="*) do_settings >/dev/null 2>&1 ;; esac
      printf 'COMMIT_OK %d\n' "$#"
    else
      printf 'ROLLBACK_ERR 批量配置事务失败；请检查日志确认回滚状态，失败时备份会保留\n' >&2
      exit 1
    fi
    ;;

  setbatch_reload)
    require_root
    shift
    if [ $# -eq 0 ]; then
      printf '用法: ctl.sh setbatch_reload KEY1=VAL1 [KEY2=VAL2 ...]\n' >&2
      exit 1
    fi
    if cfg_set_batch "$@"; then
      printf 'CFG_SAVED %d\n' "$#"
      case " $* " in *" GAME_SF_LOCK=0 "*) ( perf_unfence ) </dev/null >/dev/null 2>&1 & ;; esac
      case " $* " in *" ANIM_SCALE="*|*" SCAN_TWEAK="*|*" DEV_MODE="*|*" DEV_ZRAM_ENABLE="*|*" ZRAM_SWAPPINESS="*|*" KERNEL_TRACE_OFF="*) ( do_settings ) </dev/null >/dev/null 2>&1 & ;; esac
      if module_disabled; then
        printf 'DAEMON_SKIP disabled\nAPPLY_SKIP disabled\nCOMMIT_OK %d（模块当前已停用，配置已保存未启动守护）\n' "$#"
      elif ! device_ok; then
        printf 'DAEMON_SKIP unsupported\nAPPLY_SKIP unsupported\nAPPLY_PENDING\nCOMMIT_OK %d（机型不匹配，配置已保存但未应用任何参数）\n' "$#"
      else
        rm -f "$RUNDIR/boot.applied_id" "$RUNDIR/last_apply.ok" 2>/dev/null
        daemon_stop || true
        if ! is_on "$(cfg_get SCENE_ENABLE 1)"; then
          _sbr_prof=$(cfg_get PROFILE auto)
          case "$_sbr_prof" in balanced|powersave|performance) ;; *) _sbr_prof=balanced ;; esac
          if ! apply_fixed_profile "$_sbr_prof"; then
            printf 'DAEMON_SKIP scene_disabled\n'
            printf 'APPLY_ERR fixed_profile_failed\n'
            exit 4
          fi
          printf 'DAEMON_SKIP scene_disabled\n'
          if [ -s "$RUNDIR/last_apply.ok" ]; then printf 'APPLY_OK\n'; else printf 'APPLY_PENDING\n'; fi
          printf 'COMMIT_OK %d\n' "$#"
        elif daemon_start; then
          _dpid=$(daemon_running 2>/dev/null || echo 0)
          printf 'DAEMON_OK %s\n' "$_dpid"
          if [ -s "$RUNDIR/last_apply.ok" ]; then
            printf 'APPLY_OK\n'
          else
            printf 'APPLY_PENDING\n'
          fi
          printf 'COMMIT_OK %d\n' "$#"
        else
          printf 'DAEMON_ERR 配置已保存但守护启动失败（未回滚配置，可重试重载或还原）\n'
          exit 2
        fi
      fi
    else
      if [ "${_CFG_TX_ROLLBACK_ERR:-0}" = "1" ]; then
        printf 'ROLLBACK_ERR 批量配置提交失败且自动回滚未能验证，已保留备份快照\n'
        exit 3
      else
        printf 'CFG_ERR 批量配置校验或提交失败，原配置已保持/回滚\n'
        exit 1
      fi
    fi
    ;;

  api-version)
    printf '%s\n' "${SMARTGOV_API_VERSION:-2}"
    ;;

  config)
    cat "$CFG" 2>/dev/null
    ;;

  reload)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    rm -f "$RUNDIR/boot.applied_id" 2>/dev/null
    daemon_stop || exit 1
    if ! is_on "$(cfg_get SCENE_ENABLE 1)"; then
      _reload_prof=$(cfg_get PROFILE auto)
      case "$_reload_prof" in balanced|powersave|performance) ;; *) _reload_prof=balanced ;; esac
      if apply_fixed_profile "$_reload_prof"; then
        printf 'OK 场景引擎已关闭，固定档位 %s 已应用\n' "$_reload_prof"
      else
        printf 'ERROR 固定档位应用失败\n' >&2
        exit 1
      fi
    elif daemon_start; then
      printf 'OK 配置已重载，场景守护已重启\n'
    else
      printf 'ERROR 场景守护启动失败\n' >&2
      exit 1
    fi
    ;;

  daemon-start)
    require_root
    if module_disabled; then
      printf '模块已停用（%s），未启动守护\n' "$(disable_reason_label)"
      exit 1
    fi
    if ! daemon_start; then
      printf '守护进程启动失败\n' >&2
      exit 1
    fi
    printf '守护进程: %s\n' "$(daemon_running || printf '未启动')"
    ;;

  daemon-stop)
    require_root
    daemon_stop
    printf '守护进程已停止\n'
    ;;

  daemon-restart)
    require_root
    module_disabled && { printf '模块已停用（%s），未启动守护\n' "$(disable_reason_label)"; exit 1; }
    daemon_stop
    sleep 1
    if ! daemon_start; then
      printf '守护进程重启失败\n' >&2
      exit 1
    fi
    printf '守护进程已重启\n'
    ;;

  restore)
    require_root
    daemon_stop
    joyose_restore
    if restore_all; then
      rm -f "$REFRESH_STAMP" 2>/dev/null
      printf '已还原全部可确认归属的内核节点与系统设置（调度守护已停止，随时可重新启动）\n'
    else
      printf 'ERROR 部分参数未能安全还原（%s）；已保留恢复记录，请查看 module.log\n' "${_RESTORE_FAIL_SUMMARY:-详见日志}" >&2
      exit 1
    fi
    ;;

  disable)
    require_root
    daemon_stop
    joyose_restore
    _dis_ts=$(date '+%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown')
    if restore_all; then
      rm -f "$REFRESH_STAMP" 2>/dev/null
      {
        printf 'reason=user\n'
        printf 'disabled_at=%s\n' "$_dis_ts"
      } > "$RUNDIR/user.disabled" 2>/dev/null
      touch "$RUNDIR/disabled" 2>/dev/null
      printf '模块已停用并还原（持久化生效，重启保持停用；用 ctl.sh enable 恢复）\n'
    else
      # 即使恢复未完成也停止继续调度；保留备份与归属记录，供排查/重试。
      {
        printf 'reason=user\n'
        printf 'disabled_at=%s\n' "$_dis_ts"
      } > "$RUNDIR/user.disabled" 2>/dev/null
      touch "$RUNDIR/disabled" 2>/dev/null
      printf '模块已停止调度，但部分参数未能安全还原（%s）；恢复记录已保留\n' "${_RESTORE_FAIL_SUMMARY:-详见日志}" >&2
      exit 1
    fi
    ;;

  enable)
    require_root
    _prev_reason=$(module_disable_reason)
    rm -f "$RUNDIR/user.disabled" "$RUNDIR/guard.disabled" "$RUNDIR/disabled"           "$K70U_ROOT/disable" "$REFRESH_STAMP" "$RUNDIR/boot.applied_id" 2>/dev/null
    printf '0\n' > "$RUNDIR/boot_count" 2>/dev/null
    cleanup_stale_locks
    if ! device_ok; then
      printf '机型不匹配：已清除停用标记，但未应用任何参数\n' >&2
      exit 1
    fi
    _en_prof=$(cfg_get PROFILE auto)
    case "$_en_prof" in
      balanced|powersave|performance) ;;
      *) _en_prof=balanced ;;
    esac
    if ! sh "$TUNE" "$_en_prof" >/dev/null 2>&1; then
      printf 'ERROR 模块停用标记已清除，但初始档位(%s)应用失败，请检查日志\n' "$_en_prof" >&2
      exit 1
    fi
    apply_game_120 "$_en_prof" >/dev/null 2>&1 || true
    apply_refresh "$_en_prof" >/dev/null 2>&1 || true
    do_settings >/dev/null 2>&1 || true
    if is_on "$(cfg_get SCENE_ENABLE 1)"; then
      daemon_start || {
        printf 'ERROR 档位已应用，但场景守护启动失败\n' >&2
        exit 1
      }
    fi
    log info "用户显式恢复启用模块（原状态: $_prev_reason，档位: $_en_prof）"
    printf '模块已启用（档位: %s，守护: %s）\n' "$_en_prof" "$(daemon_running || printf '未启用')"
    ;;

  dumplog)
    # 一键导出诊断日志：日志+状态+配置+温度+频率+进程 打包成单文件，方便发给作者分析
    out=/sdcard/Download/K70U-SmartGov-诊断-$(date +%Y%m%d-%H%M%S).log
    if ! mkdir -p /sdcard/Download 2>/dev/null || ! touch "$out" 2>/dev/null; then
      out=/data/local/tmp/K70U-SmartGov-诊断-$(date +%Y%m%d-%H%M%S).log
    fi
    {
      echo "==================== K70U SmartGov 诊断日志 ===================="
      echo "导出时间: $(date '+%Y-%m-%d %H:%M:%S')  开机: $(cat /proc/uptime 2>/dev/null | cut -d' ' -f1)s"
      echo "----------------------- module.prop -----------------------"
      cat "$K70U_ROOT/module.prop" 2>/dev/null
      echo
      echo "----------------------- 当前状态 -----------------------"
      do_status 2>/dev/null
      echo
      echo "----------------------- 配置 config.cfg -----------------------"
      cat "$RUNDIR/config.cfg" 2>/dev/null
      echo
      echo "----------------------- 分应用策略 -----------------------"
      cat "$APPCFG" 2>/dev/null
      echo "----------------------- 温度传感器（全量，排查隐藏高温） -----------------------"
      for z in /sys/class/thermal/thermal_zone*; do
        [ -r "$z/temp" ] || continue
        printf '%-28s %s\n' "$(cat "$z/type" 2>/dev/null)" "$(cat "$z/temp" 2>/dev/null)"
      done 2>/dev/null
      echo
      echo "----------------------- CPU 频率/governor -----------------------"
      for p in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$p" ] || continue
        printf '%s cur=%s min=%s max=%s gov=%s\n' "${p##*/}" \
          "$(cat "$p/scaling_cur_freq" 2>/dev/null)" \
          "$(cat "$p/scaling_min_freq" 2>/dev/null)" \
          "$(cat "$p/scaling_max_freq" 2>/dev/null)" \
          "$(cat "$p/scaling_governor" 2>/dev/null)"
      done 2>/dev/null
      echo
      echo "----------------------- uclamp / PPM（限频来源定位） -----------------------"
      for cg in /dev/cpuctl/*/cpu.uclamp.max; do
        [ -f "$cg" ] || continue
        d=$(dirname "$cg")
        echo "${d}: max=$(cat "$cg" 2>/dev/null) min=$(cat "$d/cpu.uclamp.min" 2>/dev/null)"
      done 2>/dev/null
      echo "PPM max: $(cat /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null || echo n/a)"
      echo
      echo "----------------------- 内存/Swap（排查交换抖动） -----------------------"
      grep -E 'MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree|Cached|Dirty' /proc/meminfo 2>/dev/null
      echo
      echo "----------------------- CPU 占用 TOP15 -----------------------"
      top -b -n 1 -o %CPU -s 15 2>/dev/null | head -25 || ps -A -o PID,PCPU,NAME 2>/dev/null | sort -k2 -rn | head -16
      echo
      echo "----------------------- 电池 -----------------------"
      cat /sys/class/power_supply/battery/capacity /sys/class/power_supply/battery/status /sys/class/power_supply/battery/temp 2>/dev/null
      echo
      echo "==================== 模块日志（近200条） ===================="
      tail -n 200 "$LOG" 2>/dev/null
      echo
      echo "==================== 场景日志（近200条） ===================="
      tail -n 200 "$SLOG" 2>/dev/null
    } > "$out" 2>&1
    chmod 644 "$out" 2>/dev/null
    printf '已导出: %s\n提示：分享诊断文件前请确认不含个人敏感信息。\n' "$out"
    ;;

  log)
    case "$ARG" in
      scene) tail -n 60 "$SLOG" 2>/dev/null ;;
      *)     tail -n 60 "$LOG" 2>/dev/null ;;
    esac
    ;;

  *)
    printf 'K70U 智能省电流畅调度 v2.3.1\n'
    printf '用法: ctl.sh <command>\n'
    printf '  status              查看完整状态\n'
    printf '  telemetry           输出 JSON 实时遥测\n'
    printf '  doctor              自检：打印本机实际节点/governor/温度口径\n'
    printf '  gpu [set <MHz>|pct <0-100>|release|status]  GPU 限频\n'
    printf '  apps [list|pkgs|set <pkg> <mode>|del <pkg>] 分应用策略\n'
    printf '  cycle               循环切换档位（Action 按钮调用）\n'
    printf '  auto|balanced|powersave|performance   锁定档位\n'
    printf '  apply <profile>     应用档位（不修改配置）\n'
    printf '  display             重新应用刷新率策略与性能联动（不重跑调参）\n'
    printf '  set KEY VALUE       修改配置项\n'
  printf '  setbatch K=V ...    原子批量修改配置（失败自动回滚）\n'
    printf '  config              打印当前配置\n'
    printf '  settings            应用动画/扫描设置\n'
    printf '  reload              重载配置并重启守护\n'
    printf '  daemon-start|daemon-stop|daemon-restart\n'
    printf '  restore             还原全部改动\n'
    printf '  enable|disable      启用/停用模块\n'
    printf '  log [scene|module]  查看日志\n'
    printf '  dumplog             导出诊断日志到 /sdcard/Download（发给作者分析）\n'
    ;;
esac
_ctl_rc=$?
exit $_ctl_rc
