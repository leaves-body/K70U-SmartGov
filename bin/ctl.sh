#!/system/bin/sh
# ==========================================================
#  ctl.sh - 控制入口（CLI / Action 按钮 / WebUI）
#  用法: ctl.sh <command> [args]
# ==========================================================
MODDIR=${0%/*}
export HYPERSERVO_ROOT=$(dirname "$MODDIR")
if [ "${1:-}" = "telemetry" ] && [ "${HYPERSERVO_FORCE_SHELL:-0}" != "1" ] && [ -x "$MODDIR/hyperservod" ]; then
  exec "$MODDIR/hyperservod" telemetry
fi
. "$MODDIR/common.sh"

TUNE="$MODDIR/tune.sh"
SCENED="$MODDIR/scened.sh"
RUSTD="$MODDIR/hyperservod"

_use_rustd() {
  [ "${HYPERSERVO_FORCE_SHELL:-0}" != "1" ] && [ -x "$RUSTD" ]
}

_is_daemon_cmdline() {
  _idc_pid=$1
  [ -r "/proc/$_idc_pid/cmdline" ] || return 1
  tr '\0' ' ' < "/proc/$_idc_pid/cmdline" 2>/dev/null | grep -Eq '((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))'
}

run_tune() {
  if _use_rustd; then
    HYPERSERVO_ROOT="$HYPERSERVO_ROOT" "$RUSTD" apply "$1"
    return $?
  fi
  sh "$TUNE" "$1"
}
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
    printf '机型不匹配（仅支持 Xiaomi / Redmi / POCO 设备），已跳过写入\n' >&2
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
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -Eq '((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))' || return 1
  fi
  printf '%s' "$pid"
  return 0
}

# 停掉已有看门狗并等其真正退出（校验 cmdline 防 PID 复用误杀）。
# pidfile 只由父 shell 写（$!）、只在这里按内容比对后删：旧看门狗退出时
# 无条件 rm 会删掉新看门狗的 pidfile，故子壳内一律不删。
_watchdog_kill_wait() {
  [ -f "$RUNDIR/watchdog.pid" ] || return 0
  _wk_pid=$(head -n 1 "$RUNDIR/watchdog.pid" 2>/dev/null | tr -d '\r')
  case "$_wk_pid" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$_wk_pid" != "$$" ] && [ "$_wk_pid" != "$PPID" ] && _pid_is_alive_non_zombie "$_wk_pid" && [ -r "/proc/$_wk_pid/cmdline" ] && \
     tr '\0' ' ' < "/proc/$_wk_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash)( |$).*ctl\.sh|hyperservo'; then
    kill "$_wk_pid" 2>/dev/null
    _wk_i=0
    while [ "$_wk_i" -lt 30 ] && _pid_is_alive_non_zombie "$_wk_pid"; do
      sleep 0.1
      _wk_i=$((_wk_i + 1))
    done
    if _pid_is_alive_non_zombie "$_wk_pid"; then
      kill -9 "$_wk_pid" 2>/dev/null
      _wk_i=0
      while [ "$_wk_i" -lt 10 ] && _pid_is_alive_non_zombie "$_wk_pid"; do
        sleep 0.1
        _wk_i=$((_wk_i + 1))
      done
    fi
  fi
  # 仅当 pidfile 内容仍是刚停的那个才删，避免误删新看门狗的记录
  _wk_cur=$(head -n 1 "$RUNDIR/watchdog.pid" 2>/dev/null | tr -d '\r')
  [ "$_wk_cur" = "$_wk_pid" ] && rm -f "$RUNDIR/watchdog.pid" 2>/dev/null
  if [ "$_wk_pid" != "$$" ] && [ "$_wk_pid" != "$PPID" ] && _pid_is_alive_non_zombie "$_wk_pid" && [ -r "/proc/$_wk_pid/cmdline" ] && \
     tr '\0' ' ' < "/proc/$_wk_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash)( |$).*ctl\.sh|hyperservo'; then
    return 1
  fi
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
  if ! _use_rustd && [ ! -f "$SCENED" ]; then return 1; fi
  # v2.3.4：启动前清理确认已死进程的残留锁目录，避免 scened.lock/pid 卡死新守护抢锁
  cleanup_stale_locks
  # P1-1: 先停旧看门狗并等其退出，再清除主动停止标记；否则 reload 时
  # 旧看门狗睡醒见标记已清会再拉一个守护，与新看门狗并存竞态
  if ! _watchdog_kill_wait; then
    log warn "旧看门狗未能停止，拒绝启动新守护以免双看门狗"
    return 1
  fi
  rm -f "$RUNDIR/daemon.stopped" 2>/dev/null
  if _use_rustd; then
    # P1-1: 看门狗记录 PID 并检查 intentional-stop（daemon.stopped），主动 stop/restore/disable 绝不复活
    (
      # 子壳内 $$ 是父 shell 的 pid，不能写 pidfile；由父 shell 用 $! 写（见下方）
      trap 'exit 0' TERM INT
      _wd_should_stop() {
        [ -f "$RUNDIR/daemon.stopped" ] || [ -f "$HYPERSERVO_ROOT/remove" ] || [ -f "$HYPERSERVO_ROOT/disable" ] || [ -f "$RUNDIR/user.disabled" ] || [ -f "$RUNDIR/guard.disabled" ] || [ -f "$RUNDIR/disabled" ]
      }
      _wd_try=0
      while [ "$_wd_try" -lt 3 ]; do
        _wd_should_stop && exit 0
        if [ ! -x "$RUSTD" ]; then
          break
        fi
        env HYPERSERVO_ROOT="$HYPERSERVO_ROOT" "$RUSTD" daemon </dev/null >/dev/null 2>&1
        _wd_rc=$?
        [ "$_wd_rc" -eq 0 ] && exit 0
        _wd_should_stop && exit 0
        # 异常退出：先清理可能残留的深睡 force-idle
        if [ -f "$RUNDIR/deep_sleep.active" ]; then
          dumpsys deviceidle unforce >/dev/null 2>&1 && rm -f "$RUNDIR/deep_sleep.active" 2>/dev/null
        fi
        _wd_try=$((_wd_try + 1))
        # 后台 sleep + wait：TERM trap 可立即打断 wait，不必等满 2 秒
        sleep 2 & wait $! 2>/dev/null
        _wd_should_stop && exit 0
      done
      _wd_should_stop && exit 0
      if [ -f "$SCENED" ]; then
        exec sh "$SCENED" </dev/null >/dev/null 2>&1
      fi
    ) </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$RUNDIR/watchdog.pid" 2>/dev/null
  elif command -v nohup >/dev/null 2>&1; then
    nohup sh "$SCENED" </dev/null >/dev/null 2>&1 &
  else
    sh "$SCENED" </dev/null >/dev/null 2>&1 &
  fi
  _ds_i=0
  while [ "$_ds_i" -lt 80 ]; do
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

# 进程存活校验（纯 shell 读 /proc/<pid>/status，将僵尸 Z / 死亡 X 视为已退出）
_pid_is_alive_non_zombie() {
  [ -n "$1" ] || return 1
  kill -0 "$1" 2>/dev/null || return 1
  [ -r "/proc/$1/status" ] || return 0
  while IFS= read -r _st_l; do
    case "$_st_l" in
      State:*)
        case "$_st_l" in *Z*|*X*) return 1 ;; esac
        return 0
        ;;
    esac
  done < "/proc/$1/status"
  return 0
}

# 列出当前存活（非僵尸）的 HyperServo 守护进程 PID：优先 pgrep 避免全量 /proc 逐进程 fork
_list_daemon_pids() {
  _ldp_pat='((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))'
  if command -v pgrep >/dev/null 2>&1; then
    for _pid in $(pgrep -f 'scened\.sh|hyperservod daemon' 2>/dev/null); do
      [ "$_pid" = "$$" ] && continue
      [ "$_pid" = "$PPID" ] && continue
      _pid_is_alive_non_zombie "$_pid" || continue
      [ -r "/proc/$_pid/cmdline" ] || continue
      if tr '\0' ' ' < "/proc/$_pid/cmdline" 2>/dev/null | grep -Eq "$_ldp_pat"; then
        printf '%s\n' "$_pid"
      fi
    done
  else
    for _p in /proc/[0-9]*; do
      _pid=${_p##*/}
      [ "$_pid" = "$$" ] && continue
      [ "$_pid" = "$PPID" ] && continue
      _pid_is_alive_non_zombie "$_pid" || continue
      [ -r "$_p/cmdline" ] || continue
      if tr '\0' ' ' < "$_p/cmdline" 2>/dev/null | grep -Eq "$_ldp_pat"; then
        printf '%s\n' "$_pid"
      fi
    done
  fi
}

# 检查 Rust 守护是否存活且可热重载（Shell 兜底版 scened.sh 不走热重载分支）
_rust_daemon_alive() {
  [ -f "$PIDF" ] || return 1
  _rda_pid=$(head -n 1 "$PIDF" 2>/dev/null | tr -d '\r')
  case "$_rda_pid" in ''|*[!0-9]*) return 1 ;; esac
  _pid_is_alive_non_zombie "$_rda_pid" || return 1
  [ -r "/proc/$_rda_pid/cmdline" ] || return 1
  tr '\0' ' ' < "/proc/$_rda_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)hyperservod daemon( |$)'
}

daemon_stop() {
  # P1-1: 先落盘主动停止标记并停掉看门狗子壳（校验 cmdline 防误杀），防止 2s 后复活守护或并发写节点
  printf '%s\n' "$$" > "$RUNDIR/daemon.stopped" 2>/dev/null
  _watchdog_kill_wait
  _fast_stopped=0
  if [ -f "$PIDF" ]; then
    _old=$(head -n 1 "$PIDF" 2>/dev/null | tr -d '\r')
    case "$_old" in
      ''|*[!0-9]*) ;;
      *)
        # v2.2.0：校验 /proc/$_old/cmdline 确为守护进程再 kill，防止 PID 复用误杀；僵尸进程视作已退出
        if [ "$_old" != "$$" ] && [ "$_old" != "$PPID" ] && _pid_is_alive_non_zombie "$_old" && [ -r "/proc/$_old/cmdline" ]; then
          if tr '\0' ' ' < "/proc/$_old/cmdline" 2>/dev/null | grep -Eq '((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))'; then
            kill "$_old" 2>/dev/null
            _dw_i=0
            while [ "$_dw_i" -lt 30 ]; do
              if ! _pid_is_alive_non_zombie "$_old"; then
                _fast_stopped=1
                break
              fi
              sleep 0.05
              _dw_i=$((_dw_i + 1))
            done
            # v2.3.4：若旧守护正卡在 dumpsys/settings 超过 1.5s 未退出，复核 cmdline 后强杀，防止重载竞态弹 DAEMON_ERR
            if [ "$_fast_stopped" != "1" ] && _pid_is_alive_non_zombie "$_old" && [ -r "/proc/$_old/cmdline" ] && \
               tr '\0' ' ' < "/proc/$_old/cmdline" 2>/dev/null | grep -Eq '((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))'; then
              kill -9 "$_old" 2>/dev/null
              _dw_i=0
              while [ "$_dw_i" -lt 10 ]; do
                if ! _pid_is_alive_non_zombie "$_old"; then
                  _fast_stopped=1
                  break
                fi
                sleep 0.05
                _dw_i=$((_dw_i + 1))
              done
            fi
          fi
        fi
        ;;
    esac
  fi
  if [ "$_fast_stopped" != "1" ]; then
    for _pid in $(_list_daemon_pids); do
      kill "$_pid" 2>/dev/null
    done
    _sw_i=0
    while [ "$_sw_i" -lt 12 ]; do
      _rem=$(_list_daemon_pids)
      [ -z "$_rem" ] && break
      if [ "$_sw_i" -eq 8 ]; then
        for _pid in $_rem; do
          kill -9 "$_pid" 2>/dev/null
        done
      fi
      sleep 0.05
      _sw_i=$((_sw_i + 1))
    done
  fi
  if [ -n "$(_list_daemon_pids)" ]; then
    log warn "守护进程强杀后仍存活，保留 PID/锁并上报失败"
    return 1
  fi
  # 深睡退出兜底：守护被强杀时 trap 来不及跑，daemon-stop 必须解除 force-idle 并还原扫描；
  # 失败保留 stamp 并上报，不假成功。
  if ! deep_sleep_unforce; then
    log warn "守护已停止但 Deep Doze/后台扫描还原未完全成功，保留 stamp 待重试"
    rm -f "$PIDF" "$RUNDIR/scened.lock/pid" 2>/dev/null
    rmdir "$RUNDIR/scened.lock" 2>/dev/null
    return 1
  fi
  rm -f "$PIDF" "$RUNDIR/scened.lock/pid" 2>/dev/null
  rmdir "$RUNDIR/scened.lock" 2>/dev/null
  log info "守护进程已停止"
  return 0
}

REFRESH_STAMP=$RUNDIR/refresh.stamp
apply_refresh() {
  p=$1
  [ "$p" = "deep_sleep" ] && return 0
  # 游戏/性能围栏当前正持有刷新率锁（sf.locked 或 gamefps.stamp）：
  # 省电降刷策略绝不能越权拆掉 perf_fence 的锁与刷新率四键（否则性能档锁帧立刻失效，
  # 且切档失败回滚性能档时也会二次误触刷新率还原导致状态恢复失败）。
  _rf_fence_held=0
  # stamp 带 boot_id：跨重启残留 stamp 不算围栏持有（SF 锁重启即失效），
  # 否则省电降刷会因陈旧 stamp 永久让位、刷新率四键永不还原。
  if _fence_held_fresh; then
    _rf_fence_held=1
  fi
  _ultra_ps=0
  powersave_ultra_active && _ultra_ps=1
  if ! is_on "$(cfg_get REFRESH_ENABLE 0)" && [ "$_ultra_ps" != "1" ]; then
    # 极省已关且不在深睡：先还原后台扫描（关极省后扫描不能残留停用）
    if [ ! -f "$DEEP_SLEEP_STAMP" ]; then
      deep_scan_restore || return 1
    fi
    # 围栏持有期间（且无省电降刷 stamp 残留）直接让位，不碰 sf.locked 与四键
    if [ "$_rf_fence_held" = "1" ]; then
      [ -f "$REFRESH_STAMP" ] && rm -f "$REFRESH_STAMP" 2>/dev/null
      return 0
    fi
    # beta.2：REFRESH_ENABLE=0 且无残留（无 stamp、无 sf 锁、settings.bak 无刷新率四键）
    # 时完全跳过围栏路径——不查系统省电、不发任何 settings 调用。
    _rf_residue=0
    [ -f "$REFRESH_STAMP" ] && _rf_residue=1
    if [ "$_rf_residue" = "0" ] && [ -f "$SBAK" ]; then
      grep -qE '^(system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate)\|' "$SBAK" 2>/dev/null && _rf_residue=1
    fi
    [ "$_rf_residue" = "0" ] && return 0
    # 系统省电期跳过刷新率四键还原（防 60Hz 焊死，保留快照待退出省电后恢复）
    if sys_powersave_on; then
      return 0
    fi
    # 有残留才还原（先还原 HyperOS 主键 user/miui，再还原派生键 peak/min）
    if restore_setting_keys secure:user_refresh_rate secure:miui_refresh_rate system:peak_refresh_rate system:min_refresh_rate; then
      rm -f "$REFRESH_STAMP" 2>/dev/null
      log set "刷新率省电已关闭，已按备份还原刷新率设置"
      return 0
    fi
    log warn "刷新率省电关闭时部分设置还原失败，保留 stamp 待重试"
    return 1
  fi
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  if ! device_ok; then
    log warn "机型不匹配，跳过刷新率策略写入"
    return 0
  fi

  # 极省停后台扫描（真生效路径）：手动锁省电 + POWERSAVE_ULTRA=1 时停扫描；
  # 离开该状态且不在深睡时还原。失败保留 deep_scan stamp 并上报，下轮重试，
  # 且不更新 refresh.stamp 假装本轮已完成。
  if [ "$p" = "powersave" ] && [ "$_ultra_ps" = "1" ]; then
    deep_scan_off || return 1
  elif [ ! -f "$DEEP_SLEEP_STAMP" ]; then
    deep_scan_restore || return 1
  fi

  # 性能/稳帧档（或用户已开启刷新率围栏）优先于系统省电让位：绝不拆用户主动锁定的 SF 刷新率锁
  if [ "$_rf_fence_held" = "1" ]; then
    return 0
  fi

  # 系统省电防 60Hz 焊死（未持有用户刷新率围栏时才让位）
  if sys_powersave_on; then
    if [ -f "$RUNDIR/sf.locked" ]; then
      service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 && rm -f "$RUNDIR/sf.locked" 2>/dev/null
    fi
    return 0
  fi

  _rf_key="${p}:${_ultra_ps}"
  prev=$(head -n 1 "$REFRESH_STAMP" 2>/dev/null | tr -d '\r')
  [ "$prev" = "$_rf_key" ] && return 0

  if [ "$p" = "powersave" ] && [ "$_ultra_ps" = "1" ]; then
    hz=60
  else
    hz=$(num "$(cfg_get REFRESH_POWERSAVE_HZ 90)")
    [ "$hz" -le 0 ] && hz=90
    [ "$hz" -gt 144 ] && hz=144
  fi

  _rf_fail=0
  if [ "$p" = "powersave" ]; then
    # 进入省电降刷前先快照 system 侧高刷键值，防止 HyperOS 联动压低 peak/min 后无法还原
    settings_bak_record system peak_refresh_rate "$hz" >/dev/null 2>&1 || true
    settings_bak_record system min_refresh_rate "__DELETE__" >/dev/null 2>&1 || true
    for k in user_refresh_rate miui_refresh_rate; do
      setg secure "$k" "$hz" || _rf_fail=1
    done
  else
    # 退出省电档：先还原 HyperOS 主键 user/miui，再还原派生键 peak/min
    restore_setting_keys secure:user_refresh_rate secure:miui_refresh_rate system:peak_refresh_rate system:min_refresh_rate || _rf_fail=1
  fi
  if [ "$_rf_fail" != "0" ]; then
    log warn "刷新率策略部分设置失败，未更新 refresh.stamp，等待下次重试"
    return 1
  fi
  # stamp 落盘键与比对键统一为 p:ultra（如 powersave:1），否则永不命中、每轮重走探活
  if ! printf '%s' "$_rf_key" > "$REFRESH_STAMP" 2>/dev/null; then
    log warn "refresh.stamp 写入失败，下轮将重新探活"
    return 1
  fi
  return 0
}

GAME_FPS_STAMP=$RUNDIR/gamefps.stamp
# 围栏 stamp 新鲜度：gamefps.stamp=performance:<boot_id>、
# sf.locked=<idx>:<hz>:<boot_id>。无 boot_id 的旧格式/跨重启残留
# 一律视为已过期不误信，perf_fence 会重新核对 settings 与 SF mode。
_fence_held_fresh() {
  _boot_id_cached
  [ -n "${_BOOT_ID_VAL:-}" ] || return 1
  _fh_gf=$(head -n 1 "$GAME_FPS_STAMP" 2>/dev/null | tr -d '\r\n')
  [ "$_fh_gf" = "performance:$_BOOT_ID_VAL" ] && return 0
  _fh_sf=$(head -n 1 "$RUNDIR/sf.locked" 2>/dev/null | tr -d '\r\n')
  case "$_fh_sf" in
    *:*:"$_BOOT_ID_VAL") return 0 ;;
  esac
  return 1
}
# 从 SurfaceFlinger 探测目标刷新率对应的 0-based config index（与 Scene 锁 120Hz 原理一致）
sf_find_mode_idx() {
  _want=$1
  # 优先读取当前有效屏幕分辨率（Override 优先于 Physical），避免多分辨率机型误锁到错误分辨率模式
  _cur_res=''
  if command -v wm >/dev/null 2>&1; then
    _cur_res=$(wm size 2>/dev/null | awk '
      /Override size:/ { if (match($0, /[0-9]+x[0-9]+/)) ov = substr($0, RSTART, RLENGTH) }
      /Physical size:/ { if (match($0, /[0-9]+x[0-9]+/)) ph = substr($0, RSTART, RLENGTH) }
      END { if (ov != "") print ov; else if (ph != "") print ph }')
  fi
  dmps SurfaceFlinger 2>/dev/null | awk -v hz="$_want" -v want_res="$_cur_res" '
    BEGIN { exact=""; fb=""; active_res=want_res }
    # 若 wm size 未取到，从 SurfaceFlinger activeMode / activeConfig 提取当前分辨率
    active_res == "" && /(activeMode|activeSfDisplayMode|Active mode|activeConfig)/ {
      if (match($0, /[0-9]+[[:space:]]*x[[:space:]]*[0-9]+/)) {
        r = substr($0, RSTART, RLENGTH); gsub(/[[:space:]]+/, "", r)
        active_res = r
      }
    }
    # 兼容两类格式：
    #   A) 经典行：0: 1220x2712, 120.00 fps / config 0: 1220x2712, 120.00 fps
    #   B) 新版 DisplayMode：{id=2, hwcId=2, resolution=1220x2712, vsyncRate=120.00 Hz}
    {
      idx = ""; f = -1; res = ""
      # id 优先于 hwcId：SF 1035 收的是 DisplayMode id，hwcId 是 HWC 侧编号，
      # 两者不一致时用 hwcId 会锁错模式（hwcId 优先无真机证据，已改回 id 优先）
      if (match($0, /\{[[:space:]]*id=[0-9]+/)) {
        s = substr($0, RSTART, RLENGTH); sub(/^.*id=/, "", s); idx = s
      } else if (match($0, /(^|[,[:space:]])id=[0-9]+/)) {
        s = substr($0, RSTART, RLENGTH); sub(/^.*id=/, "", s); idx = s
      } else if (match($0, /hwcId=[0-9]+/)) {
        idx = substr($0, RSTART+6, RLENGTH-6)
      } else if (match($0, /^[[:space:]]*(config[[:space:]]+)?[0-9]+:/)) {
        s = substr($0, RSTART, RLENGTH); sub(/^[[:space:]]*(config[[:space:]]+)?/, "", s); sub(/:.*/, "", s); idx = s
      }
      if (idx == "") next

      if (match($0, /(vsyncRate|fps|refreshRate)=[0-9]+(\.[0-9]+)?/)) {
        s = substr($0, RSTART, RLENGTH); sub(/^(vsyncRate|fps|refreshRate)=/, "", s)
        f = int(s + 0.5)
      } else if (match($0, /[0-9]+(\.[0-9]+)?[[:space:]]*(fps|Hz)/)) {
        s = substr($0, RSTART, RLENGTH); sub(/[[:space:]]*(fps|Hz)/, "", s)
        f = int(s + 0.5)
      }
      if (f != hz + 0) next

      if (match($0, /[0-9]+[[:space:]]*x[[:space:]]*[0-9]+/)) {
        res = substr($0, RSTART, RLENGTH); gsub(/[[:space:]]+/, "", res)
      }
      if (active_res != "" && res != "" && res == active_res) {
        if (exact == "") { exact = idx; exit }
      } else if (fb == "") {
        # fallback 必须赋值：候选分辨率与 active_res 不一致时旧版 else 分支
        # 不执行、fb 恒空，无 exact 就整段无结果；先记首个候选，后续 exact 仍优先
        fb = idx
      }
    }
    END {
      if (exact != "") print exact
      else if (fb != "") print fb
    }'
}

# 读取当前实时屏幕刷新率/帧率（整数 Hz；优先零开销 sysfs，缺失时回退 dumpsys display）
read_live_fps() {
  # 1) 优先从 dumpsys display 读取真实激活渲染帧率（与系统左上角原生刷新率指示器同源），
  #    避免 mSupportedModes 首项 id=1(60Hz) 或静态 sysfs 节点把 120Hz 误报成 60Hz。
  _fv=$(dmps display 2>/dev/null | awk '
    BEGIN { rfr=0; sf=0; aid="" }
    /renderFrameRate[[:space:]=]+[0-9]+/ && rfr==0 {
      if (match($0, /renderFrameRate[[:space:]=]+[0-9]+(\.[0-9]+)?/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^renderFrameRate[[:space:]=]+/, "", s)
        v = int(s + 0.5)
        if (v >= 1 && v <= 240) rfr = v
      }
    }
    /activeSfDisplayMode=/ && sf==0 {
      if (match($0, /(vsyncRate|fps)=[0-9]+(\.[0-9]+)?/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^(vsyncRate|fps)=/, "", s)
        v = int(s + 0.5)
        if (v >= 1 && v <= 240) sf = v
      }
    }
    /(mActiveModeId|activeModeId)=[0-9]+/ && aid=="" {
      if (match($0, /(mActiveModeId|activeModeId)=[0-9]+/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^(mActiveModeId|activeModeId)=/, "", s)
        aid = s
      }
    }
    /id=[0-9]+/ && /fps=[0-9]+/ {
      if (match($0, /id=[0-9]+/)) {
        id = substr($0, RSTART+3, RLENGTH-3)
        if (match($0, /fps=[0-9]+(\.[0-9]+)?/)) {
          f = substr($0, RSTART+4, RLENGTH-4)
          v = int(f + 0.5)
          if (v >= 1 && v <= 240 && !(id in mfps)) mfps[id] = v
        }
      }
    }
    END {
      if (rfr > 0) { printf "%d", rfr; exit }
      if (sf > 0) { printf "%d", sf; exit }
      if (aid != "" && (aid in mfps)) { printf "%d", mfps[aid]; exit }
    }')
  case "$_fv" in ''|*[!0-9]*) _fv=0 ;; esac
  [ "$_fv" -ge 1 ] && [ "$_fv" -le 240 ] && { printf '%s' "$_fv"; return 0; }

  # 2) 次选 SurfaceFlinger 实时刷新率
  _fv=$(dmps SurfaceFlinger 2>/dev/null | awk '
    /refresh-rate[[:space:]]*:/ || /RenderRate[[:space:]]*:/ {
      if (match($0, /[0-9]+(\.[0-9]+)?[[:space:]]*Hz/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/[[:space:]]*Hz/, "", s)
        v = int(s + 0.5)
        if (v >= 1 && v <= 240) { printf "%d", v; exit }
      }
    }')
  case "$_fv" in ''|*[!0-9]*) _fv=0 ;; esac
  [ "$_fv" -ge 1 ] && [ "$_fv" -le 240 ] && { printf '%s' "$_fv"; return 0; }

  # 3) 兜底 sysfs 节点
  for _fn in /sys/class/mi_display/disp-DSI-0/dynamic_fps /sys/devices/virtual/mi_display/disp_feature/disp-DSI-0/dynamic_fps /sys/class/drm/sde-crtc-0/measured_fps /sys/class/drm/card0-DSI-1/dynamic_fps; do
    if [ -r "$_fn" ]; then
      _fv=$(head -n 1 "$_fn" 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)?' | head -n 1)
      if [ -n "$_fv" ]; then
        _fi=$(awk -v v="$_fv" 'BEGIN{printf "%d", v+0.5}' 2>/dev/null)
        case "$_fi" in ''|*[!0-9]*) ;; *)
          [ "$_fi" -ge 1 ] && [ "$_fi" -le 240 ] && { printf '%s' "$_fi"; return 0; }
        ;; esac
      fi
    fi
  done
  printf '0'
  return 1
}

# ---------- 显示策略围栏（v2.1.0：不再反击 CPU/PPM 温控） ----------
# PowerKeeper 会在游戏场景压 CPU 上限（实测 CPU 仅 69°C 也把 X4 压到 600MHz）并暗切 60Hz，
# 我方「只收紧不放宽」原则全盘让位，导致游戏锁 60 帧、Scene 强制 120 也被拉回。
# 对策：温度安全区（<THERMAL_GUARD_C）内顶回 CPU 上限并重申显示刷新率；
# 温度越线立即停手还原，交还 OEM 温控（真热保护不变）。不再使用旧版 SF 1035 硬锁
# （行号与模式配置号不一致，曾把 60Hz 当 120Hz 锁死）。
perf_unfence() {
  # 可选参数 $1=fence_only：仅释刷新率围栏，不触碰 HyperOS 性能联动（供 perf_fence/配置关锁调用）
  _uf_mode=${1:-all}
  prev_gf=$(head -n 1 "$GAME_FPS_STAMP" 2>/dev/null | tr -d '\r\n')
  _uf_fence=0
  case "$prev_gf" in performance|performance:*) _uf_fence=1 ;; esac
  [ -f "$RUNDIR/sf.locked" ] && _uf_fence=1
  _uf_link=0
  if [ "$_uf_mode" != "fence_only" ] && [ -f "$RUNDIR/hyperos_link.active" ]; then
    _uf_link=1
  fi
  # 无围栏无联动残留：零 settings 调用直接返回
  [ "$_uf_fence" = "0" ] && [ "$_uf_link" = "0" ] && return 0
  _uf_fail=0
  if [ "$_uf_fence" = "1" ]; then
    if service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1; then
      rm -f "$RUNDIR/sf.locked" 2>/dev/null
      if [ -f "$RUNDIR/sf.locked" ]; then
        log warn "sf.locked 删除失败，保留标记待重试"
        _uf_fail=1
      fi
    else
      # 解锁调用失败即围栏未确认释放，不因 stamp 缺失就假报成功
      log warn "SurfaceFlinger 1035 解锁失败，保留 sf.locked/快照待重试"
      _uf_fail=1
    fi
  fi
  # beta.2：围栏五键 + HyperOS 联动三键合并为一趟批量还原（settings.bak 只读一次、
  # 成功键统一清行）；先还原 HyperOS 主键 user/miui，再还原派生键 peak/min，避免系统监听回填。
  # 系统省电期跳过刷新率四键还原（保留快照供退出省电后恢复），避免阻塞正常切档。
  _uf_keys=''
  if [ "$_uf_fence" = "1" ]; then
    if sys_powersave_on; then
      log info "系统省电期暂缓还原围栏刷新率四键（已释放 SF 锁并保留快照）"
      _uf_keys="system:POWER_PERFORMANCE_MODE_OPEN"
    else
      _uf_keys="secure:user_refresh_rate secure:miui_refresh_rate system:peak_refresh_rate system:min_refresh_rate system:POWER_PERFORMANCE_MODE_OPEN"
    fi
  fi
  [ "$_uf_link" = "1" ] && _uf_keys="$_uf_keys system:is_smart_fps system:speed_mode secure:speed_mode_enable"
  if [ -n "$_uf_keys" ]; then
    # shellcheck disable=SC2086
    restore_setting_keys $_uf_keys || _uf_fail=1
  fi
  if [ "$_uf_fail" = "0" ]; then
    [ "$_uf_fence" = "1" ] && rm -f "$GAME_FPS_STAMP" 2>/dev/null
    [ "$_uf_link" = "1" ] && rm -f "$RUNDIR/hyperos_link.active" 2>/dev/null
    log set "刷新率围栏已释放"
    return 0
  fi
  log warn "刷新率围栏部分还原失败，已保留快照与标记待重试"
  return 1
}

# Joyose 抑制独立于 perf_fence：SF 锁关闭时 perf_fence 会 perf_unfence，
# 不能连带恢复 joyose；仅由 apply_game_120 按档位+配置决定。
joyose_suppress() {
  [ -f "$RUNDIR/joyose.suppressed" ] && return 0
  joyose_pkg_exists
  _jpe_rc=$?
  if [ "$_jpe_rc" -eq 1 ]; then
    log warn "joyose 包不存在，跳过抑制"
    return 0
  elif [ "$_jpe_rc" -ne 0 ]; then
    log warn "joyose 探活未知（PackageManager 未就绪），跳过抑制待下轮重试"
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
  if sys_powersave_on; then
    log info "系统省电期跳过 HyperOS 性能联动写入"
    return 0
  fi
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
  if restore_setting_keys system:is_smart_fps system:speed_mode secure:speed_mode_enable; then
    rm -f "$RUNDIR/hyperos_link.active" 2>/dev/null
    return 0
  fi
  log warn "HyperOS 性能联动还原失败，保留 hyperos_link.active 与 settings.bak 待重试"
  return 1
}

detect_disp_max_hz() {
  _dmh_cache="$RUNDIR/disp_hz.cache"
  if [ -r "$_dmh_cache" ]; then
    IFS= read -r _dmh_v < "$_dmh_cache" 2>/dev/null || _dmh_v=''
    case "$_dmh_v" in ''|*[!0-9]*) _dmh_v='' ;; esac
    if [ -n "$_dmh_v" ] && [ "$_dmh_v" -ge 60 ] && [ "$_dmh_v" -le 240 ]; then
      printf '%s' "$_dmh_v"
      return 0
    fi
  fi
  _dmh_v=$(
    {
      dumpsys display 2>/dev/null | grep -oE '(vsyncRate|fps|refreshRate|peakRefreshRate)=[0-9]+(\.[0-9]+)?' | sed 's/.*=//'
      dumpsys SurfaceFlinger 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)?[[:space:]]*(fps|Hz)' | sed 's/[[:space:]]*\(fps\|Hz\)//'
    } | awk '{v=int($1+0.5); if(v>=60 && v<=240 && v>m) m=v} END{if(m>0) print m}'
  )
  case "$_dmh_v" in
    ''|*[!0-9]*)
      return 1
      ;;
    *)
      printf '%s\n' "$_dmh_v" > "$_dmh_cache" 2>/dev/null || true
      printf '%s' "$_dmh_v"
      return 0
      ;;
  esac
}

perf_fence() {
  # $1=full / refresh；$2=可选目标刷新率（0=强制不锁，60..165=指定锁帧，空/auto=继承全局配置）
  # 返回非零 = 围栏写入/回读/SF 锁任一未确认，调用方据此报部分失败；
  # stamp 带 boot_id，跨重启残留不误信，重新核对 settings 与 SF mode。
  _pf_mode=${1:-full}
  _pf_req=${2:-}
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  if ! device_ok; then
    log warn "机型不匹配，跳过刷新率围栏写入"
    perf_unfence >/dev/null 2>&1
    return $?
  fi
  # FENCE_BATT_MAX_C 原义（config/README）：电池达门槛只停顶 CPU、只保刷新率，
  # CPU 交原厂温控；绝不整组释放围栏（旧版 perf_unfence 把 SF 锁+刷新率键全拆，
  # 高温游戏直接被暗切 60Hz）。围栏本身不顶 CPU：此处与 scened 每 tick 共用
  # common.sh fence_batt_hot_update 维护回差闩锁（默认 42 触发、40 恢复），
  # scened 消费闩锁真停 performance 周期/切档/亮屏重刷顶 CPU，刷新率防御照常。
  fence_batt_hot_update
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
      if is_on "$(cfg_get GAME_SF_LOCK 1)"; then
        _pf_hz=$(num "$(cfg_get PERF_LOCK_HZ 120)")
        [ "$_pf_hz" -ge 60 ] && [ "$_pf_hz" -le 165 ] && _pf_use_sf=1
      fi
      ;;
  esac
  # 未开启刷新率锁定（或该应用显式配置为不锁/跟随游戏）：立即释放已有 SF 锁与设置，交还游戏自由切帧
  if [ "$_pf_use_sf" != "1" ] || [ "$_pf_hz" -lt 60 ] || [ "$_pf_hz" -gt 165 ]; then
    perf_unfence fence_only
    return $?
  fi
  # 按屏幕硬件上限自动钳制目标刷新率（如 90Hz 屏默认锁 120Hz 时自动钳制为 90Hz，避免反复找不到模式报错）
  _pf_max_hz=$(detect_disp_max_hz 2>/dev/null || true)
  case "$_pf_max_hz" in ''|*[!0-9]*) _pf_max_hz=0 ;; esac
  if [ "$_pf_max_hz" -ge 60 ] && [ "$_pf_hz" -gt "$_pf_max_hz" ]; then
    _pf_hz=$_pf_max_hz
  fi
  _boot_id_cached
  _pf_bid=$_BOOT_ID_VAL
  _pf_fail=0
  # 稳态快检：三键实读已达目标且 stamp 为本次开机写入时跳过写入段；
  # stamp 过期（跨重启/旧格式）必须走下方逐键核对，不能凭残留 stamp
  # 认定 settings/SF mode 仍生效。
  _pf_s1=$(fast_settings get system peak_refresh_rate 2>/dev/null | tr -d '\r'); _pf_s1=${_pf_s1%%.*}
  _pf_s2=$(fast_settings get secure miui_refresh_rate 2>/dev/null | tr -d '\r'); _pf_s2=${_pf_s2%%.*}
  _pf_s3=$(fast_settings get system min_refresh_rate 2>/dev/null | tr -d '\r'); _pf_s3=${_pf_s3%%.*}
  _pf_stamp=$(head -n 1 "$GAME_FPS_STAMP" 2>/dev/null | tr -d '\r\n')
  _pf_stamp_fresh=0
  [ -n "$_pf_bid" ] && [ "$_pf_stamp" = "performance:$_pf_bid" ] && _pf_stamp_fresh=1
  if [ "$_pf_hz" -gt 60 ]; then
    if [ "$_pf_s1" = "$_pf_hz" ] && [ "$_pf_s2" = "$_pf_hz" ] && [ "$_pf_s3" = "$_pf_hz" ]; then
      _pf_values_ok=1
    else
      _pf_values_ok=0
    fi
  else
    if [ "$_pf_s1" = "$_pf_hz" ] && [ "$_pf_s2" = "$_pf_hz" ]; then
      _pf_values_ok=1
    else
      _pf_values_ok=0
    fi
  fi
  _pf_settings_fail=0
  _pf_sys_ps=0
  sys_powersave_on && _pf_sys_ps=1
  if [ "$_pf_sys_ps" = "1" ]; then
    # 用户已开启刷新率锁：系统省电期不再让位；为防把系统省电 60Hz 误记为原值，跳过 settings 写入，直接走下方 SurfaceFlinger 1035 强制锁物理刷新率
    log info "系统省电期保持用户刷新率锁 (${_pf_hz}Hz)，跳过 settings 改写并直接由 SurfaceFlinger 强锁"
  elif [ "$_pf_values_ok" != "1" ] || [ "$_pf_stamp_fresh" != "1" ]; then
    # 逐键写入并回读核对：probe/备份/put/回读任一失败都记 _pf_fail，
    # 不写 stamp、不假报围栏已生效。
    for _pf_k in "system:peak_refresh_rate" "secure:user_refresh_rate" "secure:miui_refresh_rate"; do
      _pf_ns=${_pf_k%%:*}
      _pf_key=${_pf_k#*:}
      if ! settings_probe_key "$_pf_ns" "$_pf_key"; then
        log warn "围栏 settings 探测失败: $_pf_k"
        _pf_fail=1
        continue
      fi
      if _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_pf_hz"; then
        continue
      fi
      if ! settings_bak_record "$_pf_ns" "$_pf_key" "$_pf_hz"; then
        log warn "围栏 settings 备份失败，未写入: $_pf_k"
        _pf_fail=1
        continue
      fi
      if ! fast_settings put "$_pf_ns" "$_pf_key" "$_pf_hz" >/dev/null 2>&1; then
        log warn "围栏 settings 写入失败: $_pf_k -> ${_pf_hz}Hz"
        _pf_fail=1
        continue
      fi
      if settings_probe_key "$_pf_ns" "$_pf_key" && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_pf_hz"; then
        log set "$_pf_key -> ${_pf_hz}Hz（重申）"
      else
        log warn "围栏 settings 回读不符: $_pf_k 期望=${_pf_hz} 实读=${_SP_STATE}:${_SP_VAL}"
        _pf_fail=1
      fi
    done
    if [ "$_pf_hz" -gt 60 ]; then
      # 游戏/高刷强锁：同步锁定 min_refresh_rate 防止 LTPO/PowerKeeper 掉回 60Hz
      if ! settings_probe_key system min_refresh_rate; then
        log warn "围栏 settings 探测失败: system:min_refresh_rate"
        _pf_fail=1
      elif ! _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_pf_hz"; then
        if ! settings_bak_record system min_refresh_rate "$_pf_hz"; then
          log warn "围栏 settings 备份失败，未写入: system:min_refresh_rate"
          _pf_fail=1
        elif ! fast_settings put system min_refresh_rate "$_pf_hz" >/dev/null 2>&1; then
          log warn "围栏 settings 写入失败: system:min_refresh_rate -> ${_pf_hz}Hz"
          _pf_fail=1
        elif settings_probe_key system min_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_pf_hz"; then
          log set "min_refresh_rate -> ${_pf_hz}Hz（重申）"
        else
          log warn "围栏 settings 回读不符: system:min_refresh_rate 期望=${_pf_hz} 实读=${_SP_STATE}:${_SP_VAL}"
          _pf_fail=1
        fi
      fi
    else
      if ! settings_probe_key system min_refresh_rate; then
        log warn "围栏 settings 探测失败: system:min_refresh_rate"
        _pf_fail=1
      elif [ "$_SP_STATE" != "missing" ]; then
        if ! settings_bak_record system min_refresh_rate "__DELETE__"; then
          log warn "围栏 settings 备份失败，未删除: system:min_refresh_rate"
          _pf_fail=1
        elif ! fast_settings delete system min_refresh_rate >/dev/null 2>&1; then
          log warn "围栏 settings 删除失败: system:min_refresh_rate"
          _pf_fail=1
        elif settings_probe_key system min_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "missing" ""; then
          log set "min_refresh_rate 已删除（60Hz 围栏）"
        else
          log warn "围栏 settings 删除回读不符: system:min_refresh_rate 实读=${_SP_STATE}:${_SP_VAL}"
          _pf_fail=1
        fi
      fi
    fi
    if [ "$_pf_fail" = "0" ]; then
      if ! printf 'performance:%s' "$_pf_bid" > "$GAME_FPS_STAMP" 2>/dev/null; then
        log warn "gamefps.stamp 写入失败，围栏状态未记账"
        _pf_fail=1
      fi
    elif [ "$_pf_stamp_fresh" != "1" ]; then
      # 过期 stamp 在核对失败时清掉，避免后续误信围栏仍持有
      rm -f "$GAME_FPS_STAMP" 2>/dev/null
    fi
  fi
  # SurfaceFlinger 1035 模式锁：缓存 idx:hz:boot_id；boot 不符/旧格式
  # 视为未锁重新下发（重启后 SF mode 已重置，残留 stamp 不能证明仍锁定）。
  _pf_locked=$(head -n 1 "$RUNDIR/sf.locked" 2>/dev/null | tr -d '\r\n')
  _pf_locked_idx=''
  _pf_locked_hz=''
  _pf_locked_bid=''
  case "$_pf_locked" in
    *:*:*)
      _pf_locked_idx=${_pf_locked%%:*}
      _pf_locked_rest=${_pf_locked#*:}
      _pf_locked_hz=${_pf_locked_rest%%:*}
      _pf_locked_bid=${_pf_locked_rest#*:}
      ;;
  esac
  if [ -z "$_pf_bid" ] || [ "$_pf_locked_bid" != "$_pf_bid" ]; then
    _pf_locked_idx=''
    _pf_locked_hz=''
  fi
  _pf_sf_ok=0
  if [ "$_pf_locked_hz" != "$_pf_hz" ]; then
    _pf_idx=$(sf_find_mode_idx "$_pf_hz")
    case "$_pf_idx" in ''|*[!0-9]*) _pf_idx='' ;; esac
    if [ -n "$_pf_idx" ] && [ "$_pf_idx" -lt 64 ]; then
      if service call SurfaceFlinger 1035 i32 "$_pf_idx" >/dev/null 2>&1; then
        _pf_sf_ok=1
        if printf '%s:%s:%s' "$_pf_idx" "$_pf_hz" "$_pf_bid" > "$RUNDIR/sf.locked" 2>/dev/null; then
          log set "SurfaceFlinger 模式锁 -> idx $_pf_idx (${_pf_hz}Hz)"
        else
          log warn "sf.locked 写入失败，SF 锁状态未记账: idx $_pf_idx (${_pf_hz}Hz)"
        fi
      else
        log warn "SurfaceFlinger 模式锁写入失败: idx $_pf_idx (${_pf_hz}Hz)"
        _pf_fail=1
      fi
    else
      log warn "SurfaceFlinger 未找到 ${_pf_hz}Hz 模式，围栏 SF 锁未生效"
      _pf_fail=1
    fi
  elif [ "$_pf_hz" -gt 60 ] && [ -n "$_pf_locked_idx" ]; then
    _pf_sf_ok=1
    # 仅在实测刷新率偏离目标（例如下拉状态栏后被系统拉回 60Hz）时重申一次，绝不每 3 秒盲刷 1035 干扰帧节奏
    _cur_sf_fps=$(read_live_fps 2>/dev/null)
    case "$_cur_sf_fps" in ''|*[!0-9]*) _cur_sf_fps=0 ;; esac
    if [ "$_cur_sf_fps" -gt 0 ] && [ "$_cur_sf_fps" -lt $((_pf_hz - 2)) ]; then
      if ! service call SurfaceFlinger 1035 i32 "$_pf_locked_idx" >/dev/null 2>&1; then
        log warn "SurfaceFlinger 模式锁重申失败: idx $_pf_locked_idx (${_pf_hz}Hz)"
        _pf_sf_ok=0
        _pf_fail=1
      fi
    fi
  else
    _pf_sf_ok=1
  fi
  if [ "$_pf_sf_ok" = "1" ]; then
    if [ "$_pf_fail" != "0" ]; then
      log warn "部分刷新率 settings 被系统覆写，但 SurfaceFlinger ${_pf_hz}Hz 物理锁已生效，按成功放行"
      printf 'performance:%s' "$_pf_bid" > "$GAME_FPS_STAMP" 2>/dev/null || true
    fi
    return 0
  fi
  if [ "$_pf_fail" != "0" ]; then
    log warn "刷新率围栏部分失败（settings 回读/SF 锁未确认），返回非零"
    return 1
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
  _ag_hz=${2:-}
  module_disabled && return 0
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 0
  # v2.0.15：game_sustain（游戏高温稳帧档）同样是打游戏，必须继续围栏，
  # 旧版只认 performance，一进 sustain 就还原刷新率交还 60Hz
  _ag_fail=0
  if [ "$p" = "performance" ] || [ "$p" = "game_sustain" ]; then
    perf_fence "" "$_ag_hz" || _ag_fail=1
    apply_profile_link "$p" || _ag_fail=1
  else
    # P2: 非游戏档位：分应用规则（0=强制不锁 / 60-165Hz=指定锁刷）始终优先；
    # 无分应用覆盖时，若 REFRESH_LOCK_SCOPE=global 且开启刷新率锁（非深睡），则全局维持目标刷新率锁
    case "$_ag_hz" in
      0)
        perf_unfence || _ag_fail=1
        joyose_restore || _ag_fail=1
        ;;
      ''|*[!0-9]*)
        if [ "$p" != "deep_sleep" ] && is_on "$(cfg_get GAME_SF_LOCK 1)" && [ "$(cfg_get REFRESH_LOCK_SCOPE game)" = "global" ]; then
          perf_fence "" "" || _ag_fail=1
        else
          perf_unfence || _ag_fail=1
        fi
        joyose_restore || _ag_fail=1
        ;;
      *)
        if [ "$_ag_hz" -ge 60 ] && [ "$_ag_hz" -le 165 ]; then
          perf_fence "" "$_ag_hz" || _ag_fail=1
          joyose_restore || _ag_fail=1
        else
          perf_unfence || _ag_fail=1
          joyose_restore || _ag_fail=1
        fi
        ;;
    esac
  fi
  return "$_ag_fail"
}

apply_fixed_profile() {
  _fp=$1
  device_ok || return 1
  case "$_fp" in balanced|powersave|performance) ;; *) _fp=balanced ;; esac
  run_tune "$_fp" >/dev/null 2>&1 || return 1
  apply_game_120 "$_fp" >/dev/null 2>&1 || return 1
  apply_refresh "$_fp" >/dev/null 2>&1 || return 1
  return 0
}

# v2.4.5：档位切换并发锁与失败完整回滚（配置 + 运行参数）
_PROF_LOCK="$RUNDIR/profile.lock"
_profile_lock_acquire() {
  _pli=0
  while [ "$_pli" -lt 25 ]; do
    if mkdir "$_PROF_LOCK" 2>/dev/null; then
      printf '%s\n' "$$" > "$_PROF_LOCK/pid" 2>/dev/null
      return 0
    fi
    if [ -r "$_PROF_LOCK/pid" ]; then
      _pl_pid=$(head -n 1 "$_PROF_LOCK/pid" 2>/dev/null | tr -cd '0-9')
      if [ -z "$_pl_pid" ] || ! _pid_is_shell "$_pl_pid"; then
        rm -rf "$_PROF_LOCK" 2>/dev/null
        continue
      fi
    else
      _pl_m=$(stat -c %Y "$_PROF_LOCK" 2>/dev/null)
      _pl_n=$(date +%s 2>/dev/null)
      case "$_pl_m:$_pl_n" in
        *[!0-9:]*) ;;
        *) [ $((_pl_n - _pl_m)) -ge 5 ] && { rm -rf "$_PROF_LOCK" 2>/dev/null; continue; } ;;
      esac
    fi
    sleep 0.2 2>/dev/null || sleep 1
    _pli=$((_pli + 1))
  done
  return 1
}
_profile_lock_release() {
  _pl_cur=$(head -n 1 "$_PROF_LOCK/pid" 2>/dev/null | tr -cd '0-9')
  if [ -z "$_pl_cur" ] || [ "$_pl_cur" = "$$" ]; then
    rm -rf "$_PROF_LOCK" 2>/dev/null
  fi
}
_rollback_profile_state() {
  _rb_cfg=$1
  _rb_rt=$2
  _rb_err=''
  if ! cfg_set PROFILE "$_rb_cfg" >/dev/null 2>&1; then
    _rb_err="配置恢复($_rb_cfg)失败"
  fi
  case "$_rb_rt" in
    balanced|powersave|performance|game_sustain) ;;
    *)
      case "$_rb_cfg" in balanced|powersave|performance) _rb_rt=$_rb_cfg ;; *) _rb_rt=balanced ;; esac
      ;;
  esac
  if ! run_tune "$_rb_rt" >/dev/null 2>&1; then
    _rb_err="${_rb_err:+${_rb_err}；}调度参数恢复($_rb_rt)失败"
  fi
  if ! apply_game_120 "$_rb_rt" >/dev/null 2>&1; then
    _rb_err="${_rb_err:+${_rb_err}；}游戏刷新率恢复($_rb_rt)失败"
  fi
  if ! apply_refresh "$_rb_rt" >/dev/null 2>&1; then
    _rb_err="${_rb_err:+${_rb_err}；}刷新率策略恢复($_rb_rt)失败"
  fi
  if [ -n "$_rb_err" ]; then
    printf '%s' "$_rb_err"
    return 1
  fi
  return 0
}
_switch_profile_tx() {
  _sw_tgt=$1
  _sw_mode=${2:-direct}
  if ! _profile_lock_acquire; then
    printf '已有档位切换正在执行，请稍后重试（避免并发状态交叉）\n' >&2
    return 1
  fi
  trap '_profile_lock_release' EXIT
  trap '_profile_lock_release; exit 130' INT
  trap '_profile_lock_release; exit 143' TERM
  trap '_profile_lock_release; exit 129' HUP
  _old_profile=$(cfg_get PROFILE auto)
  _old_runtime=$(cur_profile)
  case "$_old_runtime" in
    balanced|powersave|performance|game_sustain) ;;
    *)
      case "$_old_profile" in balanced|powersave|performance) _old_runtime=$_old_profile ;; *) _old_runtime=balanced ;; esac
      ;;
  esac
  if ! cfg_set PROFILE "$_sw_tgt"; then
    _profile_lock_release
    printf '档位配置写入失败，未切换\n' >&2
    return 1
  fi
  _apply_prof=$_sw_tgt
  [ "$_apply_prof" = "auto" ] && _apply_prof=balanced
  _fail_step=''
  _fail_rc=0
  _sw_t0=$(now_ms)
  timing_log_ms switch cfg_load "${_CFG_LOAD_MS:-0}" 0
  _sw_tt=$(now_ms)
  _apply_out=$(run_tune "$_apply_prof" 2>&1)
  _apply_rc=$?
  timing_log switch tune "$_sw_tt" "$_apply_rc"
  if [ "$_apply_rc" -ne 0 ]; then
    _fail_step="档位应用失败"
    _fail_rc=$_apply_rc
  else
    _sw_ts=$(now_ms)
    _sw_set_rc=0
    if ! apply_game_120 "$_apply_prof"; then
      log warn "切档(${_apply_prof})主调频已生效，但刷新率围栏/联动部分受限（不回滚主档位）"
      _sw_set_rc=1
    elif ! apply_refresh "$_apply_prof"; then
      log warn "切档(${_apply_prof})主调频已生效，但省电刷新率策略部分受限（不回滚主档位）"
      _sw_set_rc=1
    fi
    timing_log switch settings "$_sw_ts" "$_sw_set_rc"
  fi
  timing_log switch total "$_sw_t0" "$_fail_rc"
  if [ -n "$_fail_step" ]; then
    _rb_detail=$(_rollback_profile_state "$_old_profile" "$_old_runtime")
    _rb_rc=$?
    _profile_lock_release
    trap - EXIT INT TERM HUP
    if [ "$_rb_rc" -eq 0 ]; then
      printf '%s，已完整恢复原配置(%s)与运行档位(%s)\n' "$_fail_step" "$_old_profile" "$_old_runtime" >&2
    else
      printf '%s，且状态恢复未完全成功（%s），请手动重试或执行还原\n' "$_fail_step" "$_rb_detail" >&2
    fi
    return "$_fail_rc"
  fi
  [ -n "$_apply_out" ] && printf '%s\n' "$_apply_out"
  _profile_lock_release
  trap - EXIT INT TERM HUP
  return 0
}

# ---------- 保存异步（beta.2）----------
# setbatch/setbatch_reload 落盘成功即返回 ok，daemon 重启/apply 在后台 worker 执行，
# 结果写 $RUNDIR/last_apply 供 App 轮询（切档 _switch_profile_tx 仍保持同步）：
#   state=pending|running|ok|fail|disabled|unsupported
#   ts=<epoch 秒>
#   reason=<ok 或失败原因，单行>
# 失败必须落 state=fail，绝不假成功；last_apply.ok 兼容保留（tune.sh 写入）。
LAST_APPLY=$RUNDIR/last_apply
last_apply_write() {
  _law_state=$1
  _law_reason=$(printf '%s' "${2:-}" | tr -d '\r\n')
  _law_tmp="$LAST_APPLY.tmp.$$"
  {
    printf 'state=%s\n' "$_law_state"
    printf 'ts=%s\n' "$(date +%s 2>/dev/null || echo 0)"
    printf 'reason=%s\n' "$_law_reason"
  } > "$_law_tmp" 2>/dev/null && mv -f "$_law_tmp" "$LAST_APPLY" 2>/dev/null
}
# async_apply_spawn <reload|settings> <unfence 0/1> <do_settings 0/1>
async_apply_spawn() {
  last_apply_write pending queued
  if command -v nohup >/dev/null 2>&1; then
    nohup sh "$MODDIR/ctl.sh" _async_apply "$1" "$2" "$3" </dev/null >/dev/null 2>&1 &
  else
    sh "$MODDIR/ctl.sh" _async_apply "$1" "$2" "$3" </dev/null >/dev/null 2>&1 &
  fi
  _aas_pid=$!
  case "$_aas_pid" in ''|*[!0-9]*)
    last_apply_write fail spawn_failed
    return 1
    ;;
  esac
  return 0
}
# 后台 worker（内部命令 _async_apply）：串行锁防多次保存并发互踩，
# 每轮重读最新 config.cfg，后保存的 worker 以最新配置为准再 apply 一次。
async_apply_worker() {
  _aaw_mode=$1; _aaw_unfence=${2:-0}; _aaw_settings=${3:-0}
  _aaw_lock="$RUNDIR/apply_async.lock"
  _aaw_i=0
  while ! mkdir "$_aaw_lock" 2>/dev/null; do
    if [ -r "$_aaw_lock/pid" ]; then
      _aaw_lp=$(head -n 1 "$_aaw_lock/pid" 2>/dev/null | tr -cd '0-9')
      if [ -z "$_aaw_lp" ] || ! _pid_is_shell "$_aaw_lp"; then
        rm -f "$_aaw_lock/pid" 2>/dev/null
        rmdir "$_aaw_lock" 2>/dev/null
        continue
      fi
    else
      _aaw_m=$(stat -c %Y "$_aaw_lock" 2>/dev/null)
      _aaw_n=$(date +%s 2>/dev/null)
      case "$_aaw_m:$_aaw_n" in
        *[!0-9:]*) ;;
        *) [ $((_aaw_n - _aaw_m)) -ge 5 ] && { rmdir "$_aaw_lock" 2>/dev/null; continue; } ;;
      esac
    fi
    _aaw_i=$((_aaw_i + 1))
    if [ "$_aaw_i" -ge 150 ]; then
      last_apply_write fail apply_lock_timeout
      return 1
    fi
    sleep 0.2 2>/dev/null || sleep 1
  done
  printf '%s\n' "$$" > "$_aaw_lock/pid" 2>/dev/null
  _aaw_release() {
    _aaw_cur=$(head -n 1 "$_aaw_lock/pid" 2>/dev/null | tr -cd '0-9')
    if [ "$_aaw_cur" = "$$" ]; then
      rm -f "$_aaw_lock/pid" 2>/dev/null
      rmdir "$_aaw_lock" 2>/dev/null
    fi
  }
  trap '_aaw_release' EXIT
  trap '_aaw_release; exit 130' INT
  trap '_aaw_release; exit 143' TERM
  trap '_aaw_release; exit 129' HUP
  if module_disabled; then
    last_apply_write disabled module_disabled
    return 0
  fi
  last_apply_write running applying
  _aaw_t0=$(now_ms)
  timing_log_ms save_apply cfg_load "${_CFG_LOAD_MS:-0}" 0
  _aaw_fail=''
  # settings 段：解围栏 + 动画/扫描等系统设置
  _aaw_ts=$(now_ms)
  if [ "$_aaw_unfence" = "1" ]; then
    perf_unfence fence_only >/dev/null 2>&1 || _aaw_fail="${_aaw_fail:+${_aaw_fail},}unfence_failed"
  fi
  if [ "$_aaw_settings" = "1" ]; then
    do_settings >/dev/null 2>&1 || _aaw_fail="${_aaw_fail:+${_aaw_fail},}settings_failed"
  fi
  timing_log save_apply settings "$_aaw_ts" 0
  if [ "$_aaw_mode" = "settings" ]; then
    timing_log save_apply total "$_aaw_t0" 0
    if [ -n "$_aaw_fail" ]; then
      last_apply_write fail "$_aaw_fail"
      return 1
    fi
    last_apply_write ok settings_applied
    return 0
  fi
  # reload 段：Rust 守护存活且开启场景引擎时优先走热重载不重启；否则走完整启停/固定档位 apply
  _aaw_td=$(now_ms)
  rm -f "$RUNDIR/boot.applied_id" "$RUNDIR/last_apply.ok" 2>/dev/null
  _aaw_hot_ok=0
  if is_on "$(cfg_get SCENE_ENABLE 1)" && _rust_daemon_alive; then
    _aaw_tt=$(now_ms)
    printf '%s\n' "$_aaw_tt" > "$RUNDIR/reload.req" 2>/dev/null
    _aaw_w=0
    while [ ! -s "$RUNDIR/last_apply.ok" ] && [ "$_aaw_w" -lt 30 ]; do
      sleep 0.2 2>/dev/null || sleep 1
      _aaw_w=$((_aaw_w + 1))
    done
    if [ -s "$RUNDIR/last_apply.ok" ]; then
      _aaw_hot_ok=1
      timing_log save_apply tune "$_aaw_tt" 0
      timing_log save_apply daemon "$_aaw_td" 0
    fi
  fi
  if [ "$_aaw_hot_ok" != "1" ]; then
    rm -f "$RUNDIR/reload.req" 2>/dev/null
    daemon_stop >/dev/null 2>&1 || true
    if ! is_on "$(cfg_get SCENE_ENABLE 1)"; then
      _aaw_prof=$(cfg_get PROFILE auto)
      case "$_aaw_prof" in balanced|powersave|performance) ;; *) _aaw_prof=balanced ;; esac
      _aaw_tt=$(now_ms)
      if apply_fixed_profile "$_aaw_prof" >/dev/null 2>&1; then
        timing_log save_apply tune "$_aaw_tt" 0
      else
        timing_log save_apply tune "$_aaw_tt" 1
        _aaw_fail="${_aaw_fail:+${_aaw_fail},}fixed_profile_failed"
      fi
      timing_log save_apply daemon "$_aaw_td" 0
    elif daemon_start >/dev/null 2>&1; then
      # 等守护首 tick 真正 apply 落 last_apply.ok（最长 15s），超时如实报 fail 不假成功
      _aaw_tt=$(now_ms)
      _aaw_w=0
      while [ ! -s "$RUNDIR/last_apply.ok" ] && [ "$_aaw_w" -lt 75 ]; do
        sleep 0.2 2>/dev/null || sleep 1
        _aaw_w=$((_aaw_w + 1))
      done
      if [ -s "$RUNDIR/last_apply.ok" ]; then
        timing_log save_apply tune "$_aaw_tt" 0
      else
        timing_log save_apply tune "$_aaw_tt" 1
        _aaw_fail="${_aaw_fail:+${_aaw_fail},}apply_timeout"
      fi
      timing_log save_apply daemon "$_aaw_td" 0
    else
      timing_log save_apply daemon "$_aaw_td" 1
      _aaw_fail="${_aaw_fail:+${_aaw_fail},}daemon_start_failed"
    fi
  fi
  timing_log save_apply total "$_aaw_t0" 0
  if [ -n "$_aaw_fail" ]; then
    last_apply_write fail "$_aaw_fail"
    log warn "保存后台 apply 失败: $_aaw_fail（配置已落盘，可重试重载）"
    return 1
  fi
  last_apply_write ok applied
  return 0
}

do_settings() {
  module_disabled && { printf '模块已停用（%s），跳过系统设置应用\n' "$(disable_reason_label)"; return 0; }
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || { printf 'framework 未就绪，跳过\n'; return 0; }
  if ! device_ok; then printf '机型不匹配，跳过系统设置应用\n'; return 0; fi
  # 逐项查 rc 汇总：任一项失败不写该项 applied 标记、保留原标记待重试，
  # 函数返回非零并如实报部分失败，绝不无条件打印“已应用”。
  _ds_fail=''
  _ds_add_fail() {
    case " $_ds_fail " in *" $1 "*) ;; *) _ds_fail="${_ds_fail:+$_ds_fail }$1" ;; esac
  }
  a=$(cfg_get ANIM_SCALE 0)
  if [ "$a" != "0" ]; then
    _ds_anim_fail=0
    for k in window_animation_scale transition_animation_scale animator_duration_scale; do
      setg global "$k" "$a" >/dev/null 2>&1 || _ds_anim_fail=1
    done
    if [ "$_ds_anim_fail" = "0" ]; then
      printf '1\n' > "$RUNDIR/anim_scale.applied" 2>/dev/null || _ds_anim_fail=1
    fi
    [ "$_ds_anim_fail" = "1" ] && _ds_add_fail "动画缩放"
  elif [ -f "$RUNDIR/anim_scale.applied" ]; then
    # 按 settings.bak 精确还原用户原缩放值，避免抹掉用户原有的 0.5x 等设置
    if restore_setting_keys global:window_animation_scale global:transition_animation_scale global:animator_duration_scale; then
      rm -f "$RUNDIR/anim_scale.applied" 2>/dev/null
      [ -f "$RUNDIR/anim_scale.applied" ] && _ds_add_fail "动画缩放"
    else
      _ds_add_fail "动画缩放"
    fi
  fi
  if is_on "$(cfg_get SCAN_TWEAK 1)"; then
    _ds_scan_fail=0
    for k in wifi_scan_always_enabled ble_scan_always_available; do
      # 先精确探测：服务不可用判失败；仅当前为 1 时才写 0（不给原本
      # missing/0 的键新建值）；setg 内部含回读校验，查其 rc。
      if ! settings_probe_key global "$k"; then
        _ds_scan_fail=1
      elif [ "$_SP_STATE" = "val" ] && [ "$_SP_VAL" = "1" ]; then
        setg global "$k" 0 >/dev/null 2>&1 || _ds_scan_fail=1
      fi
    done
    if [ "$_ds_scan_fail" = "0" ]; then
      printf '1\n' > "$RUNDIR/scan_tweak.applied" 2>/dev/null || _ds_scan_fail=1
    fi
    [ "$_ds_scan_fail" = "1" ] && _ds_add_fail "后台扫描"
  elif [ -f "$RUNDIR/scan_tweak.applied" ]; then
    # 按 settings.bak 精确还原，绝不强行打开用户原本已关闭的扫描开关
    if restore_setting_keys global:wifi_scan_always_enabled global:ble_scan_always_available; then
      rm -f "$RUNDIR/scan_tweak.applied" 2>/dev/null
      [ -f "$RUNDIR/scan_tweak.applied" ] && _ds_add_fail "后台扫描"
    else
      _ds_add_fail "后台扫描"
    fi
  fi
  if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get DEV_ZRAM_ENABLE 0)"; then
    _swp=$(num "$(cfg_get ZRAM_SWAPPINESS 60)")
    [ "$_swp" -lt 10 ] && _swp=10
    [ "$_swp" -gt 100 ] && _swp=100
    _swp_node=/proc/sys/vm/swappiness
    _swp_bak="$RUNDIR/zram.swappiness.bak"
    _ds_zram_fail=0
    if [ -r "$_swp_node" ] && [ -w "$_swp_node" ]; then
      # v2.2.2：优先从 backup.tsv 取进入模块前的真实用户原始值，绝不把场景档改过的 100/80 当成用户原值
      if [ ! -s "$_swp_bak" ]; then
        _swp_orig=$(node_orig "$_swp_node" 2>/dev/null | tr -cd '0-9')
        if [ -z "$_swp_orig" ]; then
          _swp_orig=$(head -n 1 "$_swp_node" 2>/dev/null | tr -cd '0-9')
        fi
        if [ -n "$_swp_orig" ]; then
          printf '%s\n' "$_swp_orig" > "$_swp_bak" 2>/dev/null || _ds_zram_fail=1
        else
          _ds_zram_fail=1
        fi
      fi
      # w 返回 2=回读钳位不符同样算失败；成功后再回读确认才写 applied
      if [ "$_ds_zram_fail" = "0" ] && [ -s "$_swp_bak" ]; then
        if w "$_swp_node" "$_swp" >/dev/null 2>&1; then
          _swp_after=$(head -n 1 "$_swp_node" 2>/dev/null | tr -cd '0-9')
          if [ "$_swp_after" = "$_swp" ]; then
            printf '1\n' > "$RUNDIR/zram.applied" 2>/dev/null || _ds_zram_fail=1
          else
            _ds_zram_fail=1
          fi
        else
          _ds_zram_fail=1
        fi
      else
        _ds_zram_fail=1
      fi
    else
      _ds_zram_fail=1
    fi
    [ "$_ds_zram_fail" = "1" ] && _ds_add_fail "ZRAM(swappiness)"
  elif [ -f "$RUNDIR/zram.applied" ]; then
    _swp_bak="$RUNDIR/zram.swappiness.bak"
    _swp_orig=$(cat "$_swp_bak" 2>/dev/null | tr -d '\r\n')
    case "$_swp_orig" in ''|*[!0-9]*) _swp_orig='' ;; esac
    _ds_zram_fail=1
    if [ -n "$_swp_orig" ] && [ -w /proc/sys/vm/swappiness ] && w /proc/sys/vm/swappiness "$_swp_orig" >/dev/null 2>&1; then
      _swp_after=$(cat /proc/sys/vm/swappiness 2>/dev/null | tr -d '\r\n')
      if [ "$_swp_after" = "$_swp_orig" ]; then
        rm -f "$RUNDIR/zram.applied" "$_swp_bak" 2>/dev/null
        [ -f "$RUNDIR/zram.applied" ] || _ds_zram_fail=0
      fi
    fi
    [ "$_ds_zram_fail" = "1" ] && _ds_add_fail "ZRAM(swappiness)"
  fi
  if is_on "$(cfg_get DEV_MODE 0)" && is_on "$(cfg_get KERNEL_TRACE_OFF 0)"; then
    _ds_kt_fail=0
    for _tr in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on; do
      # 节点不存在=本机不支持不算失败；存在则查 w 的 rc（2=钳位不符亦失败）
      if [ -e "$_tr" ]; then
        w "$_tr" 0 >/dev/null 2>&1 || _ds_kt_fail=1
      fi
    done
    if [ -e /proc/sys/kernel/printk ]; then
      # printk 回读是四元组（console/default/minimum/boot），不能用 w 的
      # 整串回读判定（写 1 读 "1 4 1 7" 恒判钳位）；直写后核首字段。
      node_backup /proc/sys/kernel/printk 2>/dev/null
      if printf '1\n' > /proc/sys/kernel/printk 2>/dev/null; then
        _ds_pk=''
        IFS= read -r _ds_pk < /proc/sys/kernel/printk 2>/dev/null || _ds_pk=''
        case "$_ds_pk" in 1|1\ *) ;; *) _ds_kt_fail=1 ;; esac
      else
        _ds_kt_fail=1
      fi
    fi
    setg global activity_starts_logging_enabled 0 >/dev/null 2>&1 || _ds_kt_fail=1
    if [ "$_ds_kt_fail" = "0" ]; then
      printf '1\n' > "$RUNDIR/ktrace.applied" 2>/dev/null || _ds_kt_fail=1
    fi
    [ "$_ds_kt_fail" = "1" ] && _ds_add_fail "内核降噪(ktrace)"
  elif [ -f "$RUNDIR/ktrace.applied" ]; then
    _ds_kt_fail=0
    for _tr in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on /proc/sys/kernel/printk; do
      # 还原失败（无备份/写失败）保留 applied 待重试，不假报已还原
      if [ -e "$_tr" ]; then
        rw "$_tr" >/dev/null 2>&1 || _ds_kt_fail=1
      fi
    done
    restore_setting_key global activity_starts_logging_enabled >/dev/null 2>&1 || _ds_kt_fail=1
    if [ "$_ds_kt_fail" = "0" ]; then
      rm -f "$RUNDIR/ktrace.applied" 2>/dev/null
      [ -f "$RUNDIR/ktrace.applied" ] && _ds_kt_fail=1
    fi
    [ "$_ds_kt_fail" = "1" ] && _ds_add_fail "内核降噪(ktrace)"
  fi
  if [ -n "$_ds_fail" ]; then
    log warn "系统设置部分应用/还原失败: $_ds_fail（未写对应 applied 标记或保留原标记待重试）"
    printf '系统设置部分失败: %s（详见 module.log）\n' "$_ds_fail" >&2
    return 1
  fi
  printf '系统设置已应用（动画缩放 / 后台扫描 / 内存微调 / 降噪）\n'
  return 0
}

json_esc() {
  printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# 实时遥测 JSON（供 WebUI 使用，不依赖中文正则解析）
# caps 节点判定：root 下 -w 区分度低（只读节点 root 也报可写），改
# 存在 + 权限位非只读（任一写位）+ -w（挡只读挂载）三重判定。
_cap_mode_writable() {
  case "$1" in ''|*[!0-7]*) return 1 ;; esac
  _cmw=$1
  while [ "${#_cmw}" -gt 3 ]; do _cmw=${_cmw#?}; done
  case "$_cmw" in *[2367]*) return 0 ;; esac
  return 1
}
_cap_node_ok() {
  [ -e "$1" ] && [ -w "$1" ] || return 1
  _cap_mode_writable "$(stat -c %a "$1" 2>/dev/null)"
}
# joyose 能力探测（结果入 $_cap_joyose）：pm 探活——joyose 无 package: 时
# 须 pm path android 成功证明 PackageManager 已就绪，才认定包不存在并缓存 0；
# PM 未就绪/pm 失败绝不缓存 0 整 boot，下次 status 重探。缓存只信任阳性与
# 新格式 bid|0|pmready，旧版误缓存的 bid|0 一律重探。
_joyose_cap_probe() {
  _cap_joyose=0
  _joy_cache="$RUNDIR/joyose_pkg.cache"
  _boot_id_cached
  _joy_bid=$_BOOT_ID_VAL
  if [ -r "$_joy_cache" ] && [ -n "$_joy_bid" ]; then
    _jc_line=$(read1 "$_joy_cache" 2>/dev/null) || _jc_line=''
    if [ "$_jc_line" = "${_joy_bid}|1" ]; then
      _cap_joyose=1
      return 0
    fi
    if [ "$_jc_line" = "${_joy_bid}|0|pmready" ]; then
      _cap_joyose=0
      return 0
    fi
  fi
  _joy_pm_ok=0
  if command -v pm >/dev/null 2>&1; then
    _joy_out=$(pm path com.xiaomi.joyose 2>/dev/null)
    case "$_joy_out" in
      package:*)
        _cap_joyose=1
        _joy_pm_ok=1
        ;;
      *)
        _joy_out=$(pm path android 2>/dev/null)
        case "$_joy_out" in
          package:*) _joy_pm_ok=1 ;;
        esac
        ;;
    esac
  fi
  if [ "$_cap_joyose" = "0" ]; then
    # 文件系统兜底：阳性是实证可缓存；阴性只在 pm 探活就绪时才缓存 0
    for _jp in /system/app/Joyose* /system/priv-app/Joyose* /system_ext/app/Joyose* /system_ext/priv-app/Joyose* /product/app/Joyose* /product/priv-app/Joyose* /vendor/app/Joyose*; do
      [ -e "$_jp" ] && { _cap_joyose=1; break; }
    done
  fi
  if [ -n "$_joy_bid" ]; then
    if [ "$_cap_joyose" = "1" ]; then
      printf '%s|1\n' "$_joy_bid" > "$_joy_cache" 2>/dev/null || true
    elif [ "$_joy_pm_ok" = "1" ]; then
      printf '%s|0|pmready\n' "$_joy_bid" > "$_joy_cache" 2>/dev/null || true
    fi
  fi
  return 0
}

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
  _fg_from_lsp=0
  if [ -r /data/system/hyperservo_fg ]; then
    _fp=''; _ft=''
    IFS='|' read -r _fp _ft < /data/system/hyperservo_fg 2>/dev/null || true
    _fp=${_fp%%${_CR}*}; _ft=${_ft%%${_CR}*}
    case "$_fp" in ''|*[!A-Za-z0-9._]*) _fp='' ;; esac
    case "$_ft" in ''|*[!0-9]*) _ft=0 ;; esac
    _now_s=$(date +%s 2>/dev/null); case "$_now_s" in ''|*[!0-9]*) _now_s=0 ;; esac
    _up_s=$(cut -d. -f1 /proc/uptime 2>/dev/null); case "$_up_s" in ''|*[!0-9]*) _up_s=0 ;; esac
    if [ -n "$_fp" ] && [ "$_ft" -gt 0 ] && [ $((_ft / 1000)) -ge $((_now_s - _up_s)) ] && [ $((_now_s - _ft / 1000)) -le 180 ]; then
      fg=$_fp
      _fg_from_lsp=1
    fi
  fi
  if [ "$_fg_from_lsp" -eq 0 ] && [ "$scr" = "on" ]; then
    # LSPosed 通道未生效时，遥测接口每 3s 主动探测实时前台，避免一直卡在守护进程 15s 前的旧缓存
    _fg_now=$(date +%s 2>/dev/null); case "$_fg_now" in ''|*[!0-9]*) _fg_now=0 ;; esac
    _fg_last=$(num "$(head -n 1 "$RUNDIR/fg_probe.ts" 2>/dev/null)")
    if [ $((_fg_now - _fg_last)) -ge 3 ]; then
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
  [ -z "$fg" ] && fg=$(field foreground)
  [ -z "$fg" ] && fg=none
  if [ "$_fg_from_lsp" -eq 1 ]; then
    fgsrc=lsp
  else
    fgsrc=$(field fgsrc); [ -z "$fgsrc" ] && fgsrc=poll
  fi
  night=$(field night); [ -z "$night" ] && night=0
  hold=$(num "$(field game_hold)")
  gpu_b=$(gpu_brief)

  # 读取三簇实时频率
  clusters_json='['
  first_c=1
  for p in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -d "$p" ] || continue
    IFS= read -r cf < "$p/scaling_cur_freq" 2>/dev/null || cf=0; cf=${cf%%${_CR}*}
    IFS= read -r sf < "$p/scaling_max_freq" 2>/dev/null || sf=0; sf=${sf%%${_CR}*}
    IFS= read -r mf < "$p/cpuinfo_max_freq" 2>/dev/null || mf=0; mf=${mf%%${_CR}*}
    IFS= read -r gov < "$p/scaling_governor" 2>/dev/null || gov=''; gov=${gov%%${_CR}*}
    IFS= read -r cs < "$p/related_cpus" 2>/dev/null || cs=''; cs=${cs%%${_CR}*}
    [ -z "$cs" ] && { IFS= read -r cs < "$p/affected_cpus" 2>/dev/null || cs=''; cs=${cs%%${_CR}*}; }
    _ccnt=0
    for _ctok in $(printf '%s' "$cs" | tr ',' ' '); do
      case "$_ctok" in
        *-*) _ca=${_ctok%%-*}; _cb=${_ctok#*-}; case "$_ca:$_cb" in ''|*[!0-9:]*) ;; *) [ "$_cb" -ge "$_ca" ] && _ccnt=$((_ccnt + _cb - _ca + 1)) ;; esac ;;
        ''|*[!0-9]*) ;;
        *) _ccnt=$((_ccnt + 1)) ;;
      esac
    done
    [ "$first_c" = "1" ] && first_c=0 || clusters_json="$clusters_json,"
    clusters_json="$clusters_json{\"id\":\"${p##*/}\",\"cpus\":\"$(json_esc "$cs")\",\"cores\":$_ccnt,\"cur\":$(num "$cf"),\"scale_max\":$(num "$sf"),\"hw_max\":$(num "$mf"),\"gov\":\"$(json_esc "$gov")\"}"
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
  if [ "$gpu_cur" -eq 0 ] && [ -r /sys/class/kgsl/kgsl-3d0/gpuclk ]; then
    IFS= read -r gh < /sys/class/kgsl/kgsl-3d0/gpuclk 2>/dev/null || gh=''
    gh=${gh%%${_CR}*}
    case "$gh" in ''|*[!0-9]*) ;; *) if [ "$gh" -gt 10000000 ]; then gpu_cur=$((gh / 1000000)); elif [ "$gh" -gt 10000 ]; then gpu_cur=$((gh / 1000)); else gpu_cur=$gh; fi ;; esac
  fi
  if [ "$gpu_cur" -eq 0 ]; then
    for gd in /sys/class/devfreq/*; do
      [ -r "$gd/cur_freq" ] || continue
      case "${gd##*/}" in
        *[Gg][Pp][Uu]*|*[Mm][Aa][Ll][Ii]*|*[Kk][Gg][Ss][Ll]*|*[Aa][Dd][Rr][Ee][Nn][Oo]*|*[Ii][Mm][Mm][Oo][Rr][Tt][Aa][Ll][Ii][Ss]*|*[Xx][Rr][Ii][Nn][Gg]*|*[Pp][Aa][Nn][Tt][Hh][Oo][Rr]*)
          IFS= read -r gh < "$gd/cur_freq" 2>/dev/null || gh=''
          gh=${gh%%${_CR}*}
          case "$gh" in ''|*[!0-9]*) ;; *) if [ "$gh" -gt 10000000 ]; then gpu_cur=$((gh / 1000000)); elif [ "$gh" -gt 10000 ]; then gpu_cur=$((gh / 1000)); else gpu_cur=$gh; fi; break ;; esac
          ;;
      esac
    done
  fi
  gpu_max_lock=0
  gpu_lock_src=''
  if [ -f "$RUNDIR/gpu.state" ]; then
    gpu_max_lock=$(num "$(sed -n 's/^gpu_max=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1)")
    gpu_lock_src=$(sed -n 's/^source=//p' "$RUNDIR/gpu.state" 2>/dev/null | head -n 1 | tr -cd 'a-z')
  fi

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
  _mv=$(sed -n 's/^version=v\{0,1\}//p' "$HYPERSERVO_ROOT/module.prop" 2>/dev/null | head -n 1)
  [ -z "$_mv" ] && _mv=3.0.4
  printf '"version":"%s",' "$(json_esc "$_mv")"
  printf '"api_version":%s,' "${HYPERSERVO_API_VERSION:-2}"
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
  _la_state=''; _la_ts=0; _la_reason=''
  if [ -r "$RUNDIR/last_apply" ]; then
    _la_state=$(sed -n 's/^state=//p' "$RUNDIR/last_apply" 2>/dev/null | head -n 1 | tr -cd 'a-z_')
    _la_ts=$(num "$(sed -n 's/^ts=//p' "$RUNDIR/last_apply" 2>/dev/null | head -n 1)")
    _la_reason=$(sed -n 's/^reason=//p' "$RUNDIR/last_apply" 2>/dev/null | head -n 1 | tr -cd 'A-Za-z0-9_,.-')
  fi
  printf '"last_apply_state":"%s","last_apply_ts":%s,"last_apply_reason":"%s",' "$_la_state" "$_la_ts" "$_la_reason"
  printf '"profile":"%s",' "$(json_esc "$prof")"
  printf '"locked":"%s",' "$(json_esc "$lock")"
  printf '"daemon_pid":"%s",' "$(json_esc "$pid")"
  printf '"screen":"%s",' "$(json_esc "$scr")"
  printf '"battery":%s,' "$(num "$cap")"
  printf '"charging":"%s",' "$(json_esc "$chg")"
  printf '"power_mw":%s,' "$pmw"
  _live_fps=$(read_live_fps 2>/dev/null); case "$_live_fps" in ""|*[!0-9]*) _live_fps=0 ;; esac
  printf '"fps":%s,' "$_live_fps"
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
  _cu=$(field cpu_util); case "$_cu" in ''|*[!0-9-]*) _cu=-1 ;; esac
  _gl=$(field gpu_load); case "$_gl" in ''|*[!0-9-]*) _gl=-1 ;; esac
  printf '"cpu_util":%s,"gpu_load":%s,' "$_cu" "$_gl"
  _st_raw=$(field hyperservo_thermal_state)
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
    IFS= read -r _sf < "$_cp/scaling_max_freq" 2>/dev/null || _sf=0; _sf=${_sf%%${_CR}*}
    IFS= read -r _mf < "$_cp/cpuinfo_max_freq" 2>/dev/null || _mf=0; _mf=${_mf%%${_CR}*}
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
  _t_ps_ultra=0; powersave_ultra_active && _t_ps_ultra=1
  _t_deep_slp=0; [ -f "$DEEP_SLEEP_STAMP" ] && _t_deep_slp=1
  printf '"powersave_ultra":%s,' "$_t_ps_ultra"
  printf '"deep_sleep":%s,' "$_t_deep_slp"
  printf '"hyperservo_thermal_state":"%s",' "$(json_esc "$_st_raw")"
  printf '"thermal_stage":"%s",' "$_th_stage"
  printf '"game_stage":"%s",' "$_gm_stage"
  printf '"sys_thermal":"%s",' "$_sys_th"
  printf '"gpu_brief":"%s",' "$(json_esc "$gpu_b")"
  printf '"gpu_cur":%s,' "$gpu_cur"
  printf '"gpu_ref":%s,' "$gpu_ref"
  printf '"gpu_lock":%s,' "$gpu_max_lock"
  printf '"gpu_source":"%s",' "$(json_esc "$gpu_lock_src")"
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
    _swappiness=$(head -n 1 /proc/sys/vm/swappiness 2>/dev/null | tr -cd '0-9'); [ -n "$_swappiness" ] || _swappiness=60
    case "$_swappiness" in ''|*[!0-9]*) _swappiness=60 ;; esac
  fi
  _fc_act=0; [ -f "$RUNDIR/fast_chg.active" ] && _fc_act=1
  printf '"ram_total_mb":%s,"ram_used_mb":%s,"swap_total_mb":%s,"swap_used_mb":%s,"swappiness":%s,"fast_chg_active":%s,' "$_ram_tot" "$_ram_used" "$_sw_tot" "$_sw_used" "$_swappiness" "$_fc_act"
  _soc_name=''; _gpu_name=''
  _hw_cache="$RUNDIR/hw_info.cache"
  if [ -r "$_hw_cache" ]; then
    _soc_name=$(sed -n 's/^SOC_NAME=//p' "$_hw_cache" 2>/dev/null | head -n 1)
    _gpu_name=$(sed -n 's/^GPU_NAME=//p' "$_hw_cache" 2>/dev/null | head -n 1)
    case "$_soc_name" in
      MT6*|mt6*|SM*|sm*|SDM*|sdm*|QCM*|qcm*|O1_*|o1_*|O1|XRING*|xring*|Unknown*) _soc_name=''; _gpu_name='' ;;
    esac
  fi
  if [ -z "$_soc_name" ] || [ -z "$_gpu_name" ]; then
    _soc_raw=$(getprop ro.soc.model 2>/dev/null)
    [ -z "$_soc_raw" ] && _soc_raw=$(getprop ro.board.platform 2>/dev/null)
    [ -z "$_soc_raw" ] && _soc_raw=$(getprop ro.hardware.chipname 2>/dev/null)
    _plat_raw=$(getprop ro.board.platform 2>/dev/null)
    _kgsl_mdl=''
    [ -r /sys/class/kgsl/kgsl-3d0/gpu_model ] && IFS= read -r _kgsl_mdl < /sys/class/kgsl/kgsl-3d0/gpu_model 2>/dev/null
    _kgsl_mdl=${_kgsl_mdl%%${_CR}*}
    case "${_soc_raw}:${_plat_raw}" in
      *SM8975*|*sm8975*) _soc_name='骁龙 8 Elite Gen 6 Pro'; _gpu_name='Adreno GPU' ;;
      *SM8950*|*sm8950*) _soc_name='骁龙 8 Elite Gen 6'; _gpu_name='Adreno GPU' ;;
      *SM8850*|*sm8850*|*:canoe) _soc_name='骁龙 8 Elite Gen 5'; _gpu_name='Adreno 840' ;;
      *SM8750*|*sm8750*|*:sun) _soc_name='骁龙 8 至尊版'; _gpu_name='Adreno 830' ;;
      *XRING*O3*|*xring*o3*) _soc_name='玄戒 O3'; _gpu_name='Immortalis GPU' ;;
      *XRING*O2*|*xring*o2*) _soc_name='玄戒 O2'; _gpu_name='Immortalis GPU' ;;
      *XRING*|*xring*|*Xring*|*O1_asic*|*O1_ASIC*|*o1_asic*|O1:*) _soc_name='玄戒 O1'; _gpu_name='Immortalis-G925' ;;
      *MT6993*|*mt6993*) _soc_name='天玑 9500'; _gpu_name='Mali GPU' ;;
      *SM8650*|*sm8650*|*:pineapple) _soc_name='骁龙 8 Gen 3'; _gpu_name='Adreno 750' ;;
      *SM8635*|*sm8635*|*:cliffs) _soc_name='骁龙 8s Gen 3'; _gpu_name='Adreno 735' ;;
      *SM8550*|*sm8550*|*:kalama) _soc_name='骁龙 8 Gen 2'; _gpu_name='Adreno 740' ;;
      *SM8475*|*sm8475*|*:cape) _soc_name='骁龙 8+ Gen 1'; _gpu_name='Adreno 730' ;;
      *SM8450*|*sm8450*|*:taro) _soc_name='骁龙 8 Gen 1'; _gpu_name='Adreno 730' ;;
      *SM7675*|*sm7675*) _soc_name='骁龙 7+ Gen 3'; _gpu_name='Adreno 732' ;;
      *SM7475*|*sm7475*|*:ukee) _soc_name='骁龙 7+ Gen 2'; _gpu_name='Adreno 725' ;;
      *MT6991*|*mt6991*) _soc_name='天玑 9400'; _gpu_name='Immortalis-G925' ;;
      *MT6989*|*mt6989*)
        if is_k70u; then _soc_name='天玑 9300+'; else _soc_name='天玑 9300'; fi
        _gpu_name='Mali-G720' ;;
      *SM8735*|*sm8735*) _soc_name='骁龙 8s Gen 4'; _gpu_name='Adreno 825' ;;
      *MT6985*|*mt6985*) _soc_name='天玑 9200+'; _gpu_name='Immortalis-G715' ;;
      *MT6983*|*mt6983*) _soc_name='天玑 9000'; _gpu_name='Mali-G710' ;;
      *MT6899*|*mt6899*) _soc_name='天玑 8400-Ultra'; _gpu_name='Mali-G720' ;;
      *MT6897*|*mt6897*) _soc_name='天玑 8300-Ultra'; _gpu_name='Mali-G615' ;;
      *MT6895*|*mt6895*) _soc_name='天玑 8100'; _gpu_name='Mali-G610' ;;
      *SM8350*|*sm8350*|*:lahaina) _soc_name='骁龙 888'; _gpu_name='Adreno 660' ;;
      *SM8250*|*sm8250*|*:kona) _soc_name='骁龙 870 / 865'; _gpu_name='Adreno 650' ;;
      *SM7635*|*sm7635*|*:volcano) _soc_name='骁龙 7s Gen 3'; _gpu_name='Adreno 710' ;;
      *SM7435*|*sm7435*) _soc_name='骁龙 7s Gen 2'; _gpu_name='Adreno 710' ;;
      *SM7325*|*sm7325*) _soc_name='骁龙 778G'; _gpu_name='Adreno 642L' ;;
      *MT6893*|*mt6893*) _soc_name='天玑 1200'; _gpu_name='Mali-G77' ;;
      *MT6886*|*mt6886*) _soc_name='天玑 7200-Ultra'; _gpu_name='Mali-G610' ;;
      *MT6878*|*mt6878*) _soc_name='天玑 7300'; _gpu_name='Mali-G615' ;;
      *MT6877*|*mt6877*) _soc_name='天玑 1080'; _gpu_name='Mali-G68' ;;
      *MT6896*|*mt6896*) _soc_name='天玑 8200-Ultra'; _gpu_name='Mali-G610' ;;
      *MT6855*|*mt6855*) _soc_name='天玑 7025-Ultra'; _gpu_name='IMG BXM' ;;
      *MT6835*|*mt6835*) _soc_name='天玑 6300 / 6100+'; _gpu_name='Mali-G57' ;;
      *MT6833*|*mt6833*) _soc_name='天玑 6080 / 810'; _gpu_name='Mali-G57' ;;
      *MT6789*|*mt6789*) _soc_name='Helio G99-Ultra'; _gpu_name='Mali-G57' ;;
      *SM7550*|*sm7550*|*:crow) _soc_name='骁龙 7 Gen 3'; _gpu_name='Adreno 720' ;;
      *SM7450*|*sm7450*|*:diwali) _soc_name='骁龙 7 Gen 1'; _gpu_name='Adreno 644' ;;
      *SM6450*|*sm6450*) _soc_name='骁龙 6 Gen 1'; _gpu_name='Adreno 710' ;;
      *parrot*|*PARROT*) _soc_name='骁龙 7s Gen 2 / 6 Gen 1'; _gpu_name='Adreno 710' ;;
      *SM6375*|*sm6375*) _soc_name='骁龙 695'; _gpu_name='Adreno 619' ;;
      *SM6225*|*sm6225*) _soc_name='骁龙 685 / 680'; _gpu_name='Adreno 610' ;;
      *SM4450*|*sm4450*) _soc_name='骁龙 4 Gen 2'; _gpu_name='Adreno 613' ;;
      *)
        _soc_name=${_soc_raw:-Unknown SoC}
        if [ -n "$_kgsl_mdl" ]; then _gpu_name="$_kgsl_mdl"
        elif [ -d /proc/gpufreqv2 ] || [ -d /proc/gpufreq ]; then _gpu_name='Mali GPU'
        else _gpu_name='GPU'
        fi ;;
    esac
    if [ -n "$_kgsl_mdl" ] && [ "$_gpu_name" = "GPU" ]; then _gpu_name="$_kgsl_mdl"; fi
    printf 'SOC_NAME=%s\nGPU_NAME=%s\n' "$_soc_name" "$_gpu_name" > "$_hw_cache" 2>/dev/null
  fi
  # caps.mtk：四关键节点全齐且非只读才算有 MTK 调优能力（旧版任一可写即 1，
  # 骁龙机残留节点/root -w 假阳性）；缺任一节点 App 置灰 MTK 行，不假装可用。
  _cap_mtk=1
  for _mn in /sys/module/mtk_fpsgo/parameters/gcc_enable /sys/module/mtk_fpsgo/parameters/boost_affinity /sys/kernel/ged/hal/dvfs_margin_value /sys/module/migt/parameters/perf_mod; do
    _cap_node_ok "$_mn" || { _cap_mtk=0; break; }
  done
  # caps.ppm：节点不存在/不可读/不可写一律报 0（K70U 实测无此节点），
  # App 据此置灰 PPM_LOCK 行；ppm_set_max 同口径让位不计切档失败
  _cap_ppm=0
  if [ -r /proc/ppm/policy/hard_userlimit_max_cpu_freq ] && _cap_node_ok /proc/ppm/policy/hard_userlimit_max_cpu_freq; then
    _cap_ppm=1
  fi
  _cap_ddr=0
  # DDR 地板关键子节点齐全：set_freq 可写 + userspace governor 目录存在
  if _cap_node_ok /sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq && [ -d /sys/class/devfreq/mtk-dvfsrc-devfreq ]; then
    _cap_ddr=1
  fi
  _cap_kgsl=0; _cap_node_ok /sys/class/kgsl/kgsl-3d0/max_gpuclk && _cap_kgsl=1
  _cap_gpu=0
  if [ "$_cap_kgsl" = "1" ] || _cap_node_ok /proc/gpufreqv2/fix_target_opp_index || _cap_node_ok /proc/gpufreqv2/fix_target_freq || _cap_node_ok /proc/gpufreq/gpufreq_opp_freq || _cap_node_ok /sys/module/ged/parameters/gpu_cust_upbound_freq; then
    _cap_gpu=1
  else
    for _gd in /sys/class/devfreq/*; do
      _cap_node_ok "$_gd/max_freq" || continue
      [ -r "$_gd/available_frequencies" ] || continue
      _gd_nm="${_gd##*/}"
      [ -r "$_gd/name" ] && _gd_nm="$_gd_nm $(read1 "$_gd/name" 2>/dev/null)"
      case "$_gd_nm" in *[Gg][Pp][Uu]*|*[Mm][Aa][Ll][Ii]*|*[Kk][Gg][Ss][Ll]*|*[Aa][Dd][Rr][Ee][Nn][Oo]*|*[Ii][Mm][Mm][Oo][Rr][Tt][Aa][Ll][Ii][Ss]*|*[Xx][Rr][Ii][Nn][Gg]*|*[Pp][Aa][Nn][Tt][Hh][Oo][Rr]*) _cap_gpu=1; break ;; esac
    done
  fi
  _joyose_cap_probe
  # P1-2: 旁路供电与充电上限已永久移除，与 Rust 遥测对齐恒报 0
  _cap_bypass=0
  _cap_k70u=0; is_k70u && _cap_k70u=1
  _cap_sconfig=0; _cap_node_ok /sys/class/thermal/thermal_message/sconfig && _cap_sconfig=1
  _cap_ccl=0; _cap_node_ok /sys/class/power_supply/battery/charge_control_limit && _cap_ccl=1
  _cap_xm_power=0; _cap_node_ok /sys/class/xm_power/charger/charger_thermal/wired_thermal_remove && _cap_xm_power=1
  _cap_chg_univ=0
  for _cu in /sys/class/power_supply/battery/constant_charge_current /sys/class/power_supply/battery/night_charging /sys/class/qcom-battery/night_charging; do
    _cap_node_ok "$_cu" && { _cap_chg_univ=1; break; }
  done
  _cap_cpuset=0; _cap_node_ok /dev/cpuset/system-background/cpus && _cap_cpuset=1
  _cap_uprate=0
  for _ur in /sys/devices/system/cpu/cpufreq/policy*/*/up_rate_limit_us; do
    _cap_node_ok "$_ur" && { _cap_uprate=1; break; }
  done
  _cap_miui=0
  if [ -n "$(getprop ro.miui.ui.version.name 2>/dev/null)$(getprop ro.mi.os.version.name 2>/dev/null)" ]; then _cap_miui=1; fi
  _cap_ktrace=0
  for _kt in /sys/kernel/tracing/tracing_on /sys/kernel/debug/tracing/tracing_on /proc/sys/kernel/printk; do
    _cap_node_ok "$_kt" && { _cap_ktrace=1; break; }
  done
  _cap_zram=0; _cap_node_ok /proc/sys/vm/swappiness && _cap_zram=1
  # qcom_gpu：throttling/bus_split/idle_timer 三关键节点全齐才算可用
  _cap_qcom_gpu=1
  for _qg in /sys/class/kgsl/kgsl-3d0/throttling /sys/class/kgsl/kgsl-3d0/bus_split /sys/class/kgsl/kgsl-3d0/idle_timer; do
    _cap_node_ok "$_qg" || { _cap_qcom_gpu=0; break; }
  done
  _cap_qcom_bus=0
  for _qb in /sys/devices/system/cpu/bus_dcvs/DDR/*/min_freq /sys/devices/system/cpu/bus_dcvs/LLCC/*/min_freq; do
    _cap_node_ok "$_qb" || continue
    [ -r "${_qb%/*}/available_frequencies" ] && { _cap_qcom_bus=1; break; }
  done
  _cap_qcom_corectl=0
  for _qc in /sys/devices/system/cpu/cpu*/core_ctl/min_cpus; do
    case "$_qc" in */cpu0/core_ctl/min_cpus) continue ;; esac
    _cap_node_ok "$_qc" || continue
    [ -r "${_qc%/*}/max_cpus" ] && { _cap_qcom_corectl=1; break; }
  done
  _disp_max_hz=$(detect_disp_max_hz 2>/dev/null || true)
  case "$_disp_max_hz" in ''|*[!0-9]*) _disp_max_hz=120 ;; esac
  printf '"soc_name":"%s","gpu_name":"%s","disp_max_hz":%s,' "$(json_esc "$_soc_name")" "$(json_esc "$_gpu_name")" "$_disp_max_hz"
  printf '"caps":{"mtk":%s,"ppm":%s,"ddr":%s,"gpu_ctrl":%s,"kgsl":%s,"joyose":%s,"bypass":%s,"sconfig":%s,"ccl":%s,"xm_power":%s,"chg_univ":%s,"k70u":%s,"cpuset":%s,"uprate":%s,"miui":%s,"ktrace":%s,"zram":%s,"qcom_gpu":%s,"qcom_bus":%s,"qcom_corectl":%s},' \
    "$_cap_mtk" "$_cap_ppm" "$_cap_ddr" "$_cap_gpu" "$_cap_kgsl" "$_cap_joyose" "$_cap_bypass" "$_cap_sconfig" "$_cap_ccl" "$_cap_xm_power" "$_cap_chg_univ" "$_cap_k70u" "$_cap_cpuset" "$_cap_uprate" "$_cap_miui" "$_cap_ktrace" "$_cap_zram" "$_cap_qcom_gpu" "$_cap_qcom_bus" "$_cap_qcom_corectl"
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
  _mv=$(sed -n 's/^version=v\{0,1\}//p' "$HYPERSERVO_ROOT/module.prop" 2>/dev/null | head -n 1)
  [ -z "$_mv" ] && _mv=3.0.4
  printf ' HyperServo  v%s\n' "$_mv"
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
  printf '===== HyperServo 模块自检（只读，不改任何参数）=====\n'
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
    /sys/devices/system/cpu/cpufreq/policy[0-9]*/scaling_max_freq \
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
  _exp_cs=$(cfg_get CPUSET_SYSBG auto)
  _act_cs=$(head -n 1 /dev/cpuset/system-background/cpus 2>/dev/null | tr -d ' \r')
  _orig_cs=$(node_orig /dev/cpuset/system-background/cpus 2>/dev/null) || _orig_cs=''
  if [ -z "$_act_cs" ]; then
    printf 'cpuset sysbg: 配置=%s  实际=n/a  [INFO]\n' "$_exp_cs"
  elif [ "$_exp_cs" = "auto" ] || [ "$_exp_cs" = "$_act_cs" ]; then
    printf 'cpuset sysbg: 配置=%s  实际=%s  [OK]\n' "$_exp_cs" "$_act_cs"
  elif { [ "$_act_prof" = "performance" ] || [ "$_act_prof" = "game_sustain" ]; } && { [ "$_act_cs" = "0-3" ] || { [ -n "$_orig_cs" ] && [ "$_act_cs" = "$_orig_cs" ]; }; }; then
    printf 'cpuset sysbg: 配置=%s  实际=%s（性能/稳帧档保持原厂）  [OK]\n' "$_exp_cs" "$_act_cs"
  elif [ "$_act_cs" = "0-3" ] || { [ -n "$_orig_cs" ] && [ "$_act_cs" = "$_orig_cs" ]; }; then
    printf 'cpuset sysbg: 配置=%s  实际=%s（原厂更窄，按安全策略不放宽）  [OK]\n' "$_exp_cs" "$_act_cs"
  else
    printf 'cpuset sysbg: 配置=%s  实际=%s  [WARN 不一致]\n' "$_exp_cs" "$_act_cs"
  fi
  _exp_sf=$(cfg_get GAME_SF_LOCK 1)
  _exp_hz=$(cfg_get PERF_LOCK_HZ 120)
  _sf_stamp=$( _fence_held_fresh && printf '已激活' || printf '未锁定' )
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
    [ "$_mid" = "hyperservo" ] && continue
    [ -f "$_mdir/disable" ] && continue
    [ -f "$_mdir/remove" ] && continue
    _mprop="$_mdir/module.prop"
    [ -f "$_mprop" ] || continue
    _mname=$(grep -m1 '^name=' "$_mprop" 2>/dev/null | cut -d= -f2- | tr -d '\r')
    _mprop_id=$(grep -m1 '^id=' "$_mprop" 2>/dev/null | cut -d= -f2- | tr -d '\r')
    _hay_id=$(printf '%s %s' "$_mid" "$_mprop_id" | tr 'A-Z' 'a-z')
    _matched=0
    case " $_hay_id " in
      *" uiboost "*|*" fas-rs "*|*" fas_rs "*|*" uperf "*|*" cu-daemon "*|*" cu_daemon "*|*" asopt "*|*" scene "*|*" vtools "*|*" yc-scheduler "*|*" mtk_vest "*|*" hyper_thermal "*|*" encore "*|*" encore_tweaks "*|*" ktweak "*|*" feason "*)
        _matched=1
        ;;
    esac
    if [ "$_matched" = "0" ] && printf '%s' "$_mname" | grep -qiE '(^|[^a-zA-Z0-9])(uiboost|uperf|fas[-_]?rs|cu[-_]?daemon|scene|yc[-_]?sched|asopt|mtk_vest|encore|ktweak|feason)([^a-zA-Z0-9]|$)'; then
      _matched=1
    fi
    if [ "$_matched" = "1" ]; then
      printf '[WARN 冲突风险] %s (%s)\n' "$_mid" "${_mname:-未知名称}"
      _conf_cnt=$((_conf_cnt + 1))
    fi
  done
  _ps_hits=$( (ps -A -o PID,ARGS 2>/dev/null || ps -ef 2>/dev/null) | grep -iE '(^|[^a-zA-Z0-9])(uiboost|uperf|fas[-_]?rs|cu[-_]?daemon|yc[-_]?sched|asopt|mtk_vest|hyper_thermal|encore|ktweak|feason)([^a-zA-Z0-9]|$)' | grep -viE 'hyperservo|ctl\.sh|grep .*uiboost' || true )
  if [ -n "$_ps_hits" ]; then
    while IFS= read -r _pl; do
      [ -n "$_pl" ] || continue
      printf '[WARN 冲突风险] 残留运行中的冲突进程: %s\n' "$_pl"
      _conf_cnt=$((_conf_cnt + 1))
    done <<EOF_PS_DOC
$_ps_hits
EOF_PS_DOC
  fi
  [ "$_conf_cnt" -eq 0 ] && printf '未发现启用中或残留运行的冲突调度/温控模块 [OK]\n'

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
      [ -z "$pkg" ] && { printf '用法: ctl.sh apps set <pkg> <performance|balanced|powersave> [auto|0|60|90|120|144|165]\n'; return 1; }
      printf '%s' "$pkg" | grep -qE '^[A-Za-z0-9._-]+$' || { printf '无效包名: %s\n' "$pkg"; return 1; }
      case "$mode" in
        performance|balanced|powersave) ;;
        *) printf '无效档位: %s\n' "$mode"; return 1 ;;
      esac
      val="$mode"
      case "$hz" in
        ''|auto) ;;
        0|60|90|120|144|165) val="${mode}:${hz}" ;;
        *) printf '无效刷新率: %s（可选 auto/0/60/90/120/144/165）\n' "$hz"; return 1 ;;
      esac
      [ -f "$APPCFG" ] || printf '# HyperServo 分应用档位\n' > "$APPCFG"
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

# 会派生 tune/scened 子进程的命令：先在主 shell 缓存并 export boot_id，
# 子进程继承 HYPERSERVO_BOOT_ID 零 fork（只读命令不预付此开销）
case "$CMD" in
  apply|refresh|auto|balanced|powersave|performance|cycle|setbatch|setbatch_reload|_async_apply|reload|daemon-start|daemon-restart|enable)
    _boot_id_cached
    ;;
esac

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
    _ap_t0=$(now_ms)
    timing_log_ms apply cfg_load "${_CFG_LOAD_MS:-0}" 0
    _ap_tt=$(now_ms)
    run_tune "$p" || {
      _rc=$?
      timing_log apply tune "$_ap_tt" "$_rc"
      timing_log apply total "$_ap_t0" "$_rc"
      printf '档位应用失败（调参脚本退出码 %s），未报告成功\n' "$_rc" >&2
      exit "$_rc"
    }
    timing_log apply tune "$_ap_tt" 0
    _ap_ts=$(now_ms)
    if [ "$3" != "nofence" ]; then
      apply_game_120 "$p" || { timing_log apply settings "$_ap_ts" 1; timing_log apply total "$_ap_t0" 1; printf '游戏刷新率策略应用失败\n' >&2; exit 1; }
    else
      apply_profile_link "$p"
    fi
    apply_refresh "$p" || { timing_log apply settings "$_ap_ts" 1; timing_log apply total "$_ap_t0" 1; printf '刷新率策略应用失败\n' >&2; exit 1; }
    timing_log apply settings "$_ap_ts" 0
    timing_log apply total "$_ap_t0" 0
    ;;

  refresh)
    require_root
    require_device || exit 1
    module_disabled && { printf '模块已停用（%s），请先执行 ctl.sh enable 恢复\n' "$(disable_reason_label)"; exit 1; }
    run_tune "$(cur_profile)" >/dev/null 2>&1 || {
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
    # perf_unfence 已合并联动还原，不再重复调用 hyperos_link_restore
    perf_unfence || _unf_rc=1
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

  link)
    require_root
    require_device || exit 1
    module_disabled && exit 0
    _lnk_p=${ARG:-$(cur_profile)}
    _lnk_hz=${3:-}
    case "$_lnk_p" in balanced|powersave|performance|game_sustain|deep_sleep) ;; *) _lnk_p=balanced ;; esac
    _lnk_rc=0
    apply_game_120 "$_lnk_p" "$_lnk_hz" || _lnk_rc=1
    apply_refresh "$_lnk_p" || _lnk_rc=1
    exit "$_lnk_rc"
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
    _switch_profile_tx "$CMD" direct || exit $?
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
    _switch_profile_tx "$nxt" cycle || exit $?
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
    _sb_t0=$(now_ms)
    if cfg_set_batch "$@"; then
      timing_log save cfg_save "$_sb_t0" 0
      # beta.2：落盘成功即返回 ok；系统设置应用转后台 worker，结果写 last_apply 供轮询
      _sb_settings=0
      case " $* " in *" ANIM_SCALE="*|*" SCAN_TWEAK="*|*" DEV_MODE="*|*" DEV_ZRAM_ENABLE="*|*" ZRAM_SWAPPINESS="*|*" KERNEL_TRACE_OFF="*) _sb_settings=1 ;; esac
      if [ "$_sb_settings" = "1" ]; then
        if async_apply_spawn settings 0 1; then
          printf 'SAVE_STATUS=ok\nAPPLY_STATUS=pending\nCOMMIT_OK %d\n' "$#"
        else
          printf 'SAVE_STATUS=ok\nAPPLY_STATUS=failed\nAPPLY_REASON=后台应用启动失败\nCOMMIT_OK %d\n' "$#"
        fi
      else
        last_apply_write ok config_only
        printf 'SAVE_STATUS=ok\nAPPLY_STATUS=ok\nCOMMIT_OK %d\n' "$#"
      fi
    else
      timing_log save cfg_save "$_sb_t0" 1
      last_apply_write fail cfg_save_failed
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
    _sbr_t0=$(now_ms)
    if cfg_set_batch "$@"; then
      timing_log save cfg_save "$_sbr_t0" 0
      printf 'SAVE_STATUS=ok\nCFG_SAVED %d\n' "$#"
      if module_disabled; then
        _dis_lbl=$(disable_reason_label 2>/dev/null || printf '已停用')
        last_apply_write disabled "module_disabled"
        printf 'APPLY_STATUS=disabled\nAPPLY_REASON=模块当前已停用（%s）\nDAEMON_SKIP disabled\nAPPLY_SKIP disabled\nCOMMIT_OK %d（模块当前已停用，配置已保存未启动守护）\n' "$_dis_lbl" "$#"
      elif ! device_ok; then
        last_apply_write unsupported "device_unsupported"
        printf 'APPLY_STATUS=unsupported\nAPPLY_REASON=当前设备不匹配\nDAEMON_SKIP unsupported\nAPPLY_SKIP unsupported\nCOMMIT_OK %d（机型不匹配，配置已保存但未应用任何参数）\n' "$#"
      else
        # beta.2：落盘即返回，daemon 重启/apply 后台执行，App 轮询 last_apply
        # （state=pending->running->ok/fail）确认最终结果，不再同步等到 TIMEOUT。
        _sbr_unfence=0; _sbr_settings=0
        case " $* " in *" GAME_SF_LOCK=0 "*) _sbr_unfence=1 ;; esac
        case " $* " in *" ANIM_SCALE="*|*" SCAN_TWEAK="*|*" DEV_MODE="*|*" DEV_ZRAM_ENABLE="*|*" ZRAM_SWAPPINESS="*|*" KERNEL_TRACE_OFF="*) _sbr_settings=1 ;; esac
        if async_apply_spawn reload "$_sbr_unfence" "$_sbr_settings"; then
          printf 'APPLY_STATUS=pending\nAPPLY_REASON=后台应用中，请轮询 last_apply\nAPPLY_PENDING\nCOMMIT_OK %d\n' "$#"
        else
          printf 'APPLY_STATUS=failed\nAPPLY_REASON=后台应用启动失败（配置已保存）\nCOMMIT_OK %d\n' "$#"
        fi
      fi
    else
      timing_log save cfg_save "$_sbr_t0" 1
      if [ "${_CFG_TX_ROLLBACK_ERR:-0}" = "1" ]; then
        last_apply_write fail cfg_rollback_failed
        printf 'SAVE_STATUS=rollback_failed\nAPPLY_STATUS=skipped\nAPPLY_REASON=批量配置提交失败且自动回滚未能验证\nROLLBACK_ERR 批量配置提交失败且自动回滚未能验证，已保留备份快照\n'
        exit 3
      else
        last_apply_write fail cfg_save_failed
        printf 'SAVE_STATUS=failed\nAPPLY_STATUS=skipped\nAPPLY_REASON=批量配置校验或提交失败\nCFG_ERR 批量配置校验或提交失败，原配置已保持/回滚\n'
        exit 1
      fi
    fi
    ;;

  _async_apply)
    # 内部后台 worker（async_apply_spawn 拉起）：结果只写 last_apply + module.log
    require_root
    async_apply_worker "$ARG" "$3" "$4"
    exit $?
    ;;

  api-version)
    printf '%s\n' "${HYPERSERVO_API_VERSION:-2}"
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
    _ds_rc=0
    daemon_stop || _ds_rc=1
    bypass_and_fastchg_restore || _ds_rc=1
    if [ "$_ds_rc" -ne 0 ]; then
      printf 'ERROR 守护进程停止或旁路/快充还原未完全成功，已保留状态标记，请查看 module.log\n' >&2
      exit 1
    fi
    printf '守护进程已停止（已还原旁路供电与恒温快充状态）\n'
    ;;

  daemon-restart)
    require_root
    module_disabled && { printf '模块已停用（%s），未启动守护\n' "$(disable_reason_label)"; exit 1; }
    _dr_t0=$(now_ms)
    if ! daemon_stop; then
      timing_log reload daemon "$_dr_t0" 1
      printf '旧守护进程停止失败，未重启\n' >&2
      exit 1
    fi
    # beta.2：daemon_stop 已等旧守护退出确认，不再固定 sleep 1
    if ! daemon_start; then
      timing_log reload daemon "$_dr_t0" 1
      printf '守护进程重启失败\n' >&2
      exit 1
    fi
    timing_log reload daemon "$_dr_t0" 0
    printf '守护进程已重启\n'
    ;;

  restore)
    require_root
    if ! daemon_stop; then
      printf 'ERROR 守护进程未能停止，中止还原以避免并发写冲突\n' >&2
      exit 1
    fi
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
    _dis_ts=$(date '+%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown')
    # P1-1: 先落盘停用标记，阻断看门狗/重载窗口期竞争，再停守护与还原
    {
      printf 'reason=user\n'
      printf 'disabled_at=%s\n' "$_dis_ts"
    } > "$RUNDIR/user.disabled" 2>/dev/null
    touch "$RUNDIR/disabled" 2>/dev/null
    if ! daemon_stop; then
      printf 'ERROR 守护进程未能停止，中止停用还原（停用标记已保留）\n' >&2
      exit 1
    fi
    joyose_restore
    if restore_all; then
      rm -f "$REFRESH_STAMP" 2>/dev/null
      printf '模块已停用并还原（持久化生效，重启保持停用；用 ctl.sh enable 恢复）\n'
    else
      # 即使恢复未完成也停止继续调度；保留备份与归属记录，供排查/重试。
      printf '模块已停止调度，但部分参数未能安全还原（%s）；恢复记录已保留\n' "${_RESTORE_FAIL_SUMMARY:-详见日志}" >&2
      exit 1
    fi
    ;;

  enable)
    require_root
    _prev_reason=$(module_disable_reason)
    rm -f "$RUNDIR/user.disabled" "$RUNDIR/guard.disabled" "$RUNDIR/disabled"           "$HYPERSERVO_ROOT/disable" "$REFRESH_STAMP" "$RUNDIR/boot.applied_id" 2>/dev/null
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
    if ! run_tune "$_en_prof" >/dev/null 2>&1; then
      printf 'ERROR 模块停用标记已清除，但初始档位(%s)应用失败，请检查日志\n' "$_en_prof" >&2
      exit 1
    fi
    _en_aux_fail=''
    apply_game_120 "$_en_prof" >/dev/null 2>&1 || _en_aux_fail="${_en_aux_fail} game_120"
    apply_refresh "$_en_prof" >/dev/null 2>&1 || _en_aux_fail="${_en_aux_fail} refresh"
    do_settings >/dev/null 2>&1 || _en_aux_fail="${_en_aux_fail} settings"
    if [ -n "$_en_aux_fail" ]; then
      printf 'ERROR 初始档位(%s)已应用，但附加设置应用失败:%s\n' "$_en_prof" "$_en_aux_fail" >&2
      exit 1
    fi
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
    out=/sdcard/Download/HyperServo-诊断-$(date +%Y%m%d-%H%M%S).log
    if ! mkdir -p /sdcard/Download 2>/dev/null || ! touch "$out" 2>/dev/null; then
      out=/data/local/tmp/HyperServo-诊断-$(date +%Y%m%d-%H%M%S).log
    fi
    {
      echo "==================== HyperServo 诊断日志 ===================="
      echo "导出时间: $(date '+%Y-%m-%d %H:%M:%S')  开机: $(cat /proc/uptime 2>/dev/null | cut -d' ' -f1)s"
      echo "----------------------- module.prop -----------------------"
      cat "$HYPERSERVO_ROOT/module.prop" 2>/dev/null
      echo
      echo "----------------------- 冲突模块检测 -----------------------"
      _cf_found=0
      for _md in /data/adb/modules/*; do
        [ -d "$_md" ] || continue
        _mb=$(basename "$_md")
        [ "$_mb" = "hyperservo" ] && continue
        [ -f "$_md/disable" ] || [ -f "$_md/remove" ] && continue
        _mid=$(grep -m1 '^id=' "$_md/module.prop" 2>/dev/null | cut -d= -f2- | tr -d '\r')
        _mnm=$(grep -m1 '^name=' "$_md/module.prop" 2>/dev/null | cut -d= -f2- | tr -d '\r')
        _hay=$(printf '%s' "$_mb" | tr 'A-Z' 'a-z')
        _hay_id=$(printf '%s' "$_mid" | tr 'A-Z' 'a-z')
        case " $_hay $_hay_id " in
          *" uiboost "*|*" fas-rs "*|*" fas_rs "*|*" uperf "*|*" cu-daemon "*|*" cu_daemon "*|*" asopt "*|*" scene "*|*" vtools "*|*" yc-scheduler "*|*" mtk_vest "*|*" hyper_thermal "*|*" encore "*|*" encore_tweaks "*|*" ktweak "*|*" feason "*)
            echo "[WARN] 检测到潜在冲突调度/温控模块: ${_mnm:-$_mb} (id=${_mid:-$_mb})"
            _cf_found=1
            ;;
        esac
      done
      _dl_ps_hits=$( (ps -A -o PID,ARGS 2>/dev/null || ps -ef 2>/dev/null) | grep -iE '(^|[^a-zA-Z0-9])(uiboost|uperf|fas[-_]?rs|cu[-_]?daemon|yc[-_]?sched|asopt|mtk_vest|hyper_thermal|encore|ktweak|feason)([^a-zA-Z0-9]|$)' | grep -viE 'hyperservo|ctl\.sh|grep .*uiboost' || true )
      if [ -n "$_dl_ps_hits" ]; then
        while IFS= read -r _pl; do
          [ -n "$_pl" ] || continue
          echo "[WARN] 检测到残留运行中的冲突进程: $_pl"
          _cf_found=1
        done <<EOF_PS_DL
$_dl_ps_hits
EOF_PS_DL
      fi
      [ "$_cf_found" = "0" ] && echo "未检测到已知冲突调度/温控模块或残留进程"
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
      top -b -n 1 -o PID,%CPU,USER,ARGS -s 2 2>/dev/null | head -22 || ps -A -o PID,PCPU,USER,NAME 2>/dev/null | sort -k2 -rn | head -16
      echo
      echo "----------------------- 电池 -----------------------"
      cat /sys/class/power_supply/battery/capacity /sys/class/power_supply/battery/status /sys/class/power_supply/battery/temp 2>/dev/null
      echo
      echo "----------------------- 刷新率/联动实时值与快照（排查切档/还原） -----------------------"
      for _dk in secure:user_refresh_rate secure:miui_refresh_rate system:peak_refresh_rate system:min_refresh_rate system:is_smart_fps global:low_power system:POWER_SAVE_MODE_OPEN system:power_supersave_mode_open; do
        _dns=${_dk%%:*}; _dnm=${_dk#*:}
        printf '%-34s = %s
' "$_dk" "$(fast_settings get "$_dns" "$_dnm" 2>&1 | head -n 1 | tr -d '\r')"
      done
      echo "--- 运行标记 ---"
      for _df in sf.locked gamefps.stamp refresh.stamp hyperos_link.active joyose.suppressed saver.active saver.pre_hz last_apply; do
        if [ -f "$RUNDIR/$_df" ]; then
          printf '%s: %s
' "$_df" "$(tr '\n' ' ' < "$RUNDIR/$_df" 2>/dev/null)"
        fi
      done
      echo "--- settings.bak ---"
      [ -f "$SBAK" ] && cat "$SBAK" 2>/dev/null || echo "(无)"
      echo "--- joyose.bak ---"
      [ -f "$JOYOSE_BAK" ] && cat "$JOYOSE_BAK" 2>/dev/null || echo "(无)"
      if [ -f "$RUNDIR/write.warn" ]; then
        echo "--- write.warn (近30条) ---"
        tail -n 30 "$RUNDIR/write.warn" 2>/dev/null
      fi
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
    printf 'HyperServo v3.0.4\n'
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
