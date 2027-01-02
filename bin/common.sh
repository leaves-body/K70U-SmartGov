#!/system/bin/sh
# ==========================================================
#  common.sh - 公共函数库（被 source，不直接执行）
#  优化：全程优先使用 shell 内建 read / case，大幅减少 fork 开销
# ==========================================================
: "${HYPERSERVO_ROOT:=/data/adb/modules/hyperservo}"
HYPERSERVO_API_VERSION=2

RUNDIR=/data/adb/hyperservo
CFG=$RUNDIR/config.cfg
APPCFG=$RUNDIR/app_profiles.cfg
BAK=$RUNDIR/backup.tsv
SBAK=$RUNDIR/settings.bak
LOG=$RUNDIR/log/module.log
SLOG=$RUNDIR/log/scene.log
STATE=$RUNDIR/state
SCENE=$RUNDIR/scene
PIDF=$RUNDIR/scened.pid
mkdir -p "$RUNDIR/log" 2>/dev/null
[ -f "$CFG" ] || cp "$HYPERSERVO_ROOT/config.cfg" "$CFG" 2>/dev/null
[ -f "$APPCFG" ] || printf '# HyperServo 分应用档位配置 (包名=performance|balanced|powersave)\n' > "$APPCFG" 2>/dev/null

_CR=$(printf '\r')
_NL=$(printf '\nX'); _NL=${_NL%X}

# ---------- 分段计时（beta.2：apply/保存链打点写 module.log）----------
# now_ms 用 /proc/uptime 内建 read（10ms 分辨率、零 fork）；不可用时回退 date。
now_ms() {
  _nm_s=''; _nm_f=''
  if IFS='. ' read -r _nm_s _nm_f _nm_r < /proc/uptime 2>/dev/null; then
    case "$_nm_s" in ''|*[!0-9]*) _nm_s='' ;; esac
    case "$_nm_f" in ''|*[!0-9]*) _nm_f=0 ;; esac
    if [ -n "$_nm_s" ]; then
      # 小数部分补齐/截断到 2 位（厘秒）
      case "${#_nm_f}" in 1) _nm_f="${_nm_f}0" ;; esac
      _nm_f=$(printf '%s' "$_nm_f" | cut -c1-2)
      # 去前导零防算术按八进制解析（08/09 非法）
      _nm_f=${_nm_f#0}
      [ -n "$_nm_f" ] || _nm_f=0
      printf '%s' $((_nm_s * 1000 + _nm_f * 10))
      return 0
    fi
  fi
  _nm_d=$(date +%s 2>/dev/null)
  case "$_nm_d" in ''|*[!0-9]*) printf '0' ;; *) printf '%s' $((_nm_d * 1000)) ;; esac
}
# timing_log <chain> <stage> <start_ms> [rc]：始终落 module.log（不受 LOG_ENABLE 影响，
# 仅 apply/保存链调用，频率低）；格式: [timing] chain=X stage=Y ms=N rc=R
timing_log_ms() {
  # timing_log_ms <chain> <stage> <ms> [rc]
  _tl_ms=$3
  case "$_tl_ms" in ''|*[!0-9-]*) _tl_ms=0 ;; esac
  [ "$_tl_ms" -lt 0 ] && _tl_ms=0
  printf '%s [timing] chain=%s stage=%s ms=%s rc=%s\n' \
    "$(date '+%m-%d %H:%M:%S' 2>/dev/null)" "$1" "$2" "$_tl_ms" "${4:-0}" >> "$LOG" 2>/dev/null
  _tl_sz=$(wc -c < "$LOG" 2>/dev/null)
  case "$_tl_sz" in ''|*[!0-9]*) _tl_sz=0 ;; esac
  if [ "$_tl_sz" -gt 262144 ]; then
    tail -n 400 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
  return 0
}
timing_log() {
  # timing_log <chain> <stage> <start_ms> [rc]
  timing_log_ms "$1" "$2" $(($(now_ms) - $3)) "${4:-0}"
}

# 内建快速读首行（/proc/sys/* 走整块读取，避免 Linux 5.10 proc_dointvec 在 mksh 单字节 read 下截断成 1 位）
read1() {
  [ -r "$1" ] || return 1
  _r1=''
  case "$1" in
    /proc/sys/*)
      _r1=$(head -n 1 "$1" 2>/dev/null | tr -d '\r')
      [ -n "$_r1" ] || return 1
      ;;
    *)
      IFS= read -r _r1 < "$1" 2>/dev/null || [ -n "$_r1" ] || return 1
      _r1=${_r1%%${_CR}*}
      ;;
  esac
  printf '%s' "$_r1"
}

# Config lock with owner PID. Never remove a live owner's lock; recover only
# when the recorded PID is gone, or an ownerless mkdir window is stale.
# boot_id 进程内缓存：热路径（mine_get 等）直接调 _boot_id_cached 读 $_BOOT_ID_VAL，
# 不走 $(boot_id_get) 子 shell 重跑 head/tr。boot_id 本次开机内不变，缓存安全；
# fallback 口径（开机时刻分钟数）缓存后反而更稳，不会跨分钟边界漂移误判换 boot。
# 跨子进程：算出后 export HYPERSERVO_BOOT_ID，子进程（scened->ctl->tune 等）
# 直接继承零 fork；父进程须在主 shell 调 _boot_id_cached（$(boot_id_get) 子 shell
# 内的 export 带不回来）。继承值只认 UUID/fallback 形态，畸形环境值重算覆盖。
_BOOT_ID_VAL=''
_boot_id_cached() {
  [ -n "${_BOOT_ID_VAL:-}" ] && return 0
  case "${HYPERSERVO_BOOT_ID:-}" in
    ''|*[!A-Za-z0-9_-]*) ;;
    *)
      _BOOT_ID_VAL=$HYPERSERVO_BOOT_ID
      return 0
      ;;
  esac
  _bid=''
  if [ -r /proc/sys/kernel/random/boot_id ]; then
    _bid=$(head -n 1 /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '\r')
    _bid=${_bid%%${_CR}*}
  fi
  if [ -z "$_bid" ]; then
    _now=$(date +%s 2>/dev/null)
    _up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
    case "$_now:$_up" in
      *[!0-9:]*) _bid="fallback_0" ;;
      *) _bid="fallback_$(( (_now - _up) / 60 ))" ;;
    esac
  fi
  _BOOT_ID_VAL=$_bid
  HYPERSERVO_BOOT_ID=$_bid
  export HYPERSERVO_BOOT_ID
  return 0
}
boot_id_get() {
  _boot_id_cached
  printf '%s' "$_BOOT_ID_VAL"
}

_pid_is_shell() {
  _ps_pid=$1
  case "$_ps_pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_ps_pid" 2>/dev/null || return 1
  [ -r "/proc/$_ps_pid/cmdline" ] || return 0
  tr '\0' ' ' < "/proc/$_ps_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash|hyperservod)( |$)'
}

cleanup_stale_locks() {
  for _lk in "$RUNDIR/config.lock" "$RUNDIR/apply.lock" "$RUNDIR/profile.lock" "$RUNDIR/apply_async.lock"; do
    [ -d "$_lk" ] || continue
    if [ -r "$_lk/pid" ]; then
      _lp=$(head -n 1 "$_lk/pid" 2>/dev/null | tr -cd '0-9')
      if [ -z "$_lp" ] || ! _pid_is_shell "$_lp"; then
        rm -f "$_lk/pid" 2>/dev/null
        rmdir "$_lk" 2>/dev/null
      fi
    else
      _lm=$(stat -c %Y "$_lk" 2>/dev/null)
      _ln=$(date +%s 2>/dev/null)
      case "$_lm:$_ln" in
        *[!0-9:]*) ;;
        *) [ $((_ln - _lm)) -ge 5 ] && rmdir "$_lk" 2>/dev/null ;;
      esac
    fi
  done
  if [ -d "$RUNDIR/scened.lock" ]; then
    _sp=$(head -n 1 "$RUNDIR/scened.lock/pid" 2>/dev/null | tr -cd '0-9')
    [ -n "$_sp" ] || _sp=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
    _sp_alive=0
    if [ -n "$_sp" ] && kill -0 "$_sp" 2>/dev/null && [ -r "/proc/$_sp/cmdline" ]; then
      tr '\0' ' ' < "/proc/$_sp/cmdline" 2>/dev/null | grep -Eq '((^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)|(^|/)hyperservod daemon( |$))' && _sp_alive=1
    fi
    if [ "$_sp_alive" = "0" ]; then
      # 刚 mkdir、尚未写入 owner 的极短窗口不要抢锁；超过 5 秒才视为陈旧锁。
      _slm=$(stat -c %Y "$RUNDIR/scened.lock" 2>/dev/null)
      _sln=$(date +%s 2>/dev/null)
      case "$_slm:$_sln" in
        *[!0-9:]*) ;;
        *)
          if [ $((_sln - _slm)) -ge 5 ]; then
            rm -f "$PIDF" "$RUNDIR/scened.lock/pid" 2>/dev/null
            rmdir "$RUNDIR/scened.lock" 2>/dev/null
          fi
          ;;
      esac
    fi
  fi
}

cfg_lock_acquire() {
  _cl_dir="$RUNDIR/config.lock"
  _cl_tries=0
  while ! mkdir "$_cl_dir" 2>/dev/null; do
    if [ -r "$_cl_dir/pid" ]; then
      _cl_pid=$(head -n 1 "$_cl_dir/pid" 2>/dev/null | tr -cd '0-9')
      if [ -z "$_cl_pid" ] || ! _pid_is_shell "$_cl_pid"; then
        rm -f "$_cl_dir/pid" 2>/dev/null
        rmdir "$_cl_dir" 2>/dev/null
        continue
      fi
    else
      _cl_mtime=$(stat -c %Y "$_cl_dir" 2>/dev/null)
      _cl_now=$(date +%s 2>/dev/null)
      case "$_cl_mtime:$_cl_now" in
        *[!0-9:]*) ;;
        *)
          if [ $((_cl_now - _cl_mtime)) -ge 5 ]; then
            rmdir "$_cl_dir" 2>/dev/null
            continue
          fi
          ;;
      esac
    fi
    _cl_tries=$((_cl_tries + 1))
    [ "$_cl_tries" -ge 50 ] && { log warn "配置写入锁超时"; return 1; }
    sleep 0.1
  done
  printf '%s\n' "$$" > "$_cl_dir/pid" 2>/dev/null || {
    rmdir "$_cl_dir" 2>/dev/null
    return 1
  }
  return 0
}
cfg_lock_release() {
  _cl_dir="$RUNDIR/config.lock"
  _cl_pid=$(head -n 1 "$_cl_dir/pid" 2>/dev/null | tr -cd '0-9')
  if [ "$_cl_pid" = "$$" ]; then
    rm -f "$_cl_dir/pid" 2>/dev/null
    rmdir "$_cl_dir" 2>/dev/null
  fi
}

# ---------- config ----------
CFG_KEYS='PROFILE SCENE_ENABLE NIGHT_ENABLE NIGHT_START NIGHT_END LOW_BATTERY CHARGE_PROFILE SCREEN_OFF_POWERSAVE SCREEN_OFF_MAINT GAME_BOOST GAME_STICKY_S GAME_PKGS THERMAL_GUARD_C HARD_THERMAL_C HARD_THERMAL_GAME_C HARD_THERMAL_ALL_C CHG_THERMAL_C BAL_PCT_BIG BAL_PCT_MID BAL_PCT_LITTLE POW_PCT_BIG POW_PCT_MID POW_PCT_LITTLE CPU_FLOOR_MHZ PPM_LOCK POWERSAVE_UP_RATE_US GAME_UNLOCK_120 GAME_SUPPRESS_JOYOSE GAME_REFRESH_HZ PERF_LOCK_HZ GAME_SF_LOCK REFRESH_LOCK_SCOPE CHG_THERMAL_GAME_C REFRESH_ENABLE REFRESH_POWERSAVE_HZ ANIM_SCALE SCAN_TWEAK LOG_ENABLE POLL_SCREEN_ON POLL_SCREEN_OFF CPUSET_SYSBG REAPPLY_TICKS GAME_SUSTAIN_ENABLE GAME_SUSTAIN_BIG_PCT GAME_SUSTAIN_MID_PCT GAME_SUSTAIN_LITTLE_PCT GAME_SUSTAIN_GPU_PCT FENCE_BATT_MAX_C GPU_CTRL GPU_POWERSAVE_PCT GPU_BALANCED_PCT GPU_GAME_MAX_MHZ MTK_GAME_TUNE GAME_BATT_SUSTAIN_C DEV_MODE FAST_CHG_ENABLE FAST_CHG_MAX_C DEV_THERM_ENABLE DEV_CPU_ENABLE DEV_ZRAM_ENABLE ZRAM_SWAPPINESS BYPASS_CHARGE CHARGE_LIMIT_PCT SPEED_MODE_LINK SMART_FPS_OFF DDR_FLOOR_BOOST QCOM_GPU_TUNE QCOM_BUS_BOOST QCOM_CORE_CTL KERNEL_TRACE_OFF DAEMON_SETTLE_S AUTO_GPU_GAME AUTO_BURST_BOOST NIGHT_SMART_ACTIVE AUTO_SCENE_SENSE AUTO_IDLE_DOWN SCREEN_OFF_DEEP SCREEN_OFF_DEEP_CHG SCREEN_OFF_DEEP_DELAY_S SCREEN_OFF_DEEP_CHG_DELAY_S POWERSAVE_ULTRA'
cfg_key_allowed() {
  case " $CFG_KEYS " in
    *" $1 "*) return 0 ;;
  esac
  return 1
}

# beta.2：cfg_load 进程内缓存。指纹 = inode|mtime(纳秒优先)|size，任一变化（含手改、
# cfg_set/batch 的原子替换）即失效全量重验；未变只重放上次校验结果（export + unset 清单），
# 防护不削弱：未知/非法/越界键仍在首次校验时拒绝并记录 unset，MODDIR 等受保护变量不可覆盖。
_CFG_CACHE_FP=''
_CFG_CACHE_DATA=''
_CFG_CACHE_UNSET=''
_CFG_LOAD_MS=0
_CFG_CACHE_HIT=0
_cfg_fingerprint() {
  _cfp=$(stat -c '%i|%y|%s' "$CFG" 2>/dev/null)
  case "$_cfp" in
    *'|'[0-9][0-9][0-9][0-9]-*) ;;
    *) _cfp=$(stat -c '%i|%Y|%s' "$CFG" 2>/dev/null) ;;
  esac
  case "$_cfp" in ''|*%*) return 1 ;; esac
  printf '%s' "$_cfp"
}
cfg_cache_invalidate() {
  _CFG_CACHE_FP=''
  _CFG_CACHE_DATA=''
  _CFG_CACHE_UNSET=''
}
cfg_load() {
  _cl_t0=$(now_ms)
  _CFG_CACHE_HIT=0
  # 先清掉全部受管键的旧导出：删键/改名后重读不残留旧值，未写键回落 cfg_get 默认值
  for _ck in $CFG_KEYS; do unset "$_ck" 2>/dev/null || true; done
  if [ ! -f "$CFG" ]; then
    cfg_cache_invalidate
    _CFG_LOAD_MS=$(($(now_ms) - _cl_t0))
    return 1
  fi
  _cl_fp=$(_cfg_fingerprint) || _cl_fp=''
  if [ -n "$_cl_fp" ] && [ "$_cl_fp" = "$_CFG_CACHE_FP" ]; then
    # 缓存命中：只重放已校验结果，不再逐键 cfg_validate_kv
    for _ck in $_CFG_CACHE_UNSET; do unset "$_ck" 2>/dev/null || true; done
    _cl_rest=$_CFG_CACHE_DATA
    while [ -n "$_cl_rest" ]; do
      case "$_cl_rest" in
        *"$_NL"*) _cl_pair=${_cl_rest%%"$_NL"*}; _cl_rest=${_cl_rest#*"$_NL"} ;;
        *) _cl_pair=$_cl_rest; _cl_rest='' ;;
      esac
      [ -n "$_cl_pair" ] && export "$_cl_pair"
    done
    _CFG_CACHE_HIT=1
    _CFG_LOAD_MS=$(($(now_ms) - _cl_t0))
    return 0
  fi
  _cl_data=''
  _cl_unset=''
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line=${_line%%${_CR}*}
    case "$_line" in
      ''|'#'*) continue ;;
      *=*)
        _k=${_line%%=*}
        case "$_k" in
          *' '*|*'	'*) _k=$(printf '%s' "$_k" | tr -d ' \t') ;;
        esac
        case "$_k" in
          MODDIR|RUNDIR|PATH|HYPERSERVO_ROOT|CFG|APPCFG|BAK|SBAK|LOG|SLOG|STATE|SCENE|PIDF|JOYOSE_BAK|PPM_MAX|_CFG_CACHE_FP|_CFG_CACHE_DATA|_CFG_CACHE_UNSET|_CFG_LOAD_MS|_CFG_CACHE_HIT|_SPO_CACHE_TS|_SPO_CACHE_VAL|HYPERSERVO_BOOT_ID|_BOOT_ID_VAL|_MINE_BOOT_SYNCED) continue ;;
        esac
        if ! cfg_key_allowed "$_k"; then
          # 未知键同样清旧导出（仅合法标识符名，防 unset 注入）；受保护变量已在上方跳过
          case "$_k" in
            [A-Za-z_]*)
              case "$_k" in
                *[!A-Za-z0-9_]*) ;;
                *) unset "$_k" 2>/dev/null || true; _cl_unset="$_cl_unset $_k" ;;
              esac
              ;;
          esac
          continue
        fi
        _v=${_line#*=}
        # 拒绝换行/Shell 元字符/空白，并清除非法/越界键的旧环境值，防止污染延续
        case "$_v" in
          ''|*[!A-Za-z0-9_.,:/+-]*)
            unset "$_k" 2>/dev/null || true
            _cl_unset="$_cl_unset $_k"
            continue
            ;;
        esac
        if ! cfg_validate_kv "$_k" "$_v" >/dev/null 2>&1; then
          unset "$_k" 2>/dev/null || true
          _cl_unset="$_cl_unset $_k"
          continue
        fi
        export "$_k=$_v"
        # 同键重复行以最后一行为准：缓存重放顺序与文件一致，后者覆盖前者
        _cl_data="${_cl_data}${_k}=${_v}${_NL}"
        ;;
    esac
  done < "$CFG"
  if [ -n "$_cl_fp" ]; then
    _CFG_CACHE_FP=$_cl_fp
    _CFG_CACHE_DATA=$_cl_data
    _CFG_CACHE_UNSET=$_cl_unset
  else
    cfg_cache_invalidate
  fi
  _CFG_LOAD_MS=$(($(now_ms) - _cl_t0))
  return 0
}

# v2.0.17：统一停用判定。管理器拨开关关模块只在模块目录生成 disable 文件
# （卸载待执行是 remove），旧版只认 ctl.sh disable 写的 $RUNDIR/disabled，
# 拨开关后守护照常运行、频率上限无人还原，软重启后残留焊死（2026-12-05 实测）。
# v2.2.2：区分停用原因（remove / bootloop_guard / user / manager / none）
module_disable_reason() {
  if [ -f "$HYPERSERVO_ROOT/remove" ]; then
    printf 'remove'
  elif [ -f "$RUNDIR/guard.disabled" ]; then
    printf 'bootloop_guard'
  elif [ -f "$RUNDIR/user.disabled" ]; then
    printf 'user'
  elif [ -f "$HYPERSERVO_ROOT/disable" ]; then
    printf 'manager'
  elif [ -f "$RUNDIR/disabled" ]; then
    printf 'user'
  else
    printf 'none'
  fi
}

module_disabled() {
  [ -f "$HYPERSERVO_ROOT/remove" ] || [ -f "$RUNDIR/guard.disabled" ] ||   [ -f "$RUNDIR/user.disabled" ] || [ -f "$HYPERSERVO_ROOT/disable" ] ||   [ -f "$RUNDIR/disabled" ]
}

cfg_get() {
  case "$1" in
    [A-Z]*)
      case "$1" in *[!A-Z0-9_]*) printf '%s' "$2"; return 0 ;; esac
      ;;
    *) printf '%s' "$2"; return 0 ;;
  esac
  eval "v=\${$1:-}"
  if [ -n "$v" ]; then printf '%s' "$v"; else printf '%s' "$2"; fi
}

cfg_validate_kv() {
  k=$1
  raw=${2-}
  case "$k" in
    PROFILE|SCENE_ENABLE|NIGHT_ENABLE|NIGHT_START|NIGHT_END|LOW_BATTERY|CHARGE_PROFILE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|GAME_STICKY_S|GAME_PKGS|THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|BAL_PCT_BIG|BAL_PCT_MID|BAL_PCT_LITTLE|POW_PCT_BIG|POW_PCT_MID|POW_PCT_LITTLE|CPU_FLOOR_MHZ|PPM_LOCK|POWERSAVE_UP_RATE_US|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_REFRESH_HZ|PERF_LOCK_HZ|GAME_SF_LOCK|REFRESH_LOCK_SCOPE|CHG_THERMAL_GAME_C|REFRESH_ENABLE|REFRESH_POWERSAVE_HZ|ANIM_SCALE|SCAN_TWEAK|LOG_ENABLE|POLL_SCREEN_ON|POLL_SCREEN_OFF|CPUSET_SYSBG|REAPPLY_TICKS|GAME_SUSTAIN_ENABLE|GAME_SUSTAIN_BIG_PCT|GAME_SUSTAIN_MID_PCT|GAME_SUSTAIN_LITTLE_PCT|GAME_SUSTAIN_GPU_PCT|FENCE_BATT_MAX_C|GPU_CTRL|GPU_POWERSAVE_PCT|GPU_BALANCED_PCT|GPU_GAME_MAX_MHZ|MTK_GAME_TUNE|GAME_BATT_SUSTAIN_C|DEV_MODE|FAST_CHG_ENABLE|FAST_CHG_MAX_C|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE|ZRAM_SWAPPINESS|BYPASS_CHARGE|CHARGE_LIMIT_PCT|SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|QCOM_GPU_TUNE|QCOM_BUS_BOOST|QCOM_CORE_CTL|KERNEL_TRACE_OFF|DAEMON_SETTLE_S|AUTO_GPU_GAME|AUTO_BURST_BOOST|NIGHT_SMART_ACTIVE|AUTO_SCENE_SENSE|AUTO_IDLE_DOWN|SCREEN_OFF_DEEP|SCREEN_OFF_DEEP_CHG|SCREEN_OFF_DEEP_DELAY_S|SCREEN_OFF_DEEP_CHG_DELAY_S|POWERSAVE_ULTRA) ;;
    *) log warn "拒绝未知配置键: $k"; return 1 ;;
  esac
  # 配置值不允许换行、等号、Shell 元字符或空白，避免写入损坏/命令注入。
  case "$raw" in *[!A-Za-z0-9_.,:/+-]*) log warn "拒绝非法配置值: $k"; return 1 ;; esac
  v=$raw
  [ -n "$v" ] || { log warn "拒绝空配置值: $k"; return 1; }

  # v2.1.0：配置值按字段校验，避免 WebUI/手工配置写入越界参数。
  _cfg_int_range() {
    case "$v" in ''|*[!0-9]*) return 1 ;; esac
    [ "$v" -ge "$1" ] 2>/dev/null && [ "$v" -le "$2" ] 2>/dev/null
  }
  case "$k" in
    PROFILE|CHARGE_PROFILE)
      case "$v" in auto|balanced|powersave|performance) ;; *) log warn "配置档位无效: $k=$v"; return 1 ;; esac
      ;;
    SCENE_ENABLE|NIGHT_ENABLE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|PPM_LOCK|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_SF_LOCK|REFRESH_ENABLE|SCAN_TWEAK|LOG_ENABLE|GAME_SUSTAIN_ENABLE|GPU_CTRL|MTK_GAME_TUNE|DEV_MODE|FAST_CHG_ENABLE|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE|AUTO_GPU_GAME|AUTO_BURST_BOOST|NIGHT_SMART_ACTIVE|AUTO_SCENE_SENSE|AUTO_IDLE_DOWN|SCREEN_OFF_DEEP|SCREEN_OFF_DEEP_CHG|POWERSAVE_ULTRA)
      case "$v" in 0|1) ;; *) log warn "配置开关必须为 0/1: $k=$v"; return 1 ;; esac
      ;;
    LOW_BATTERY) _cfg_int_range 0 100 || { log warn "配置超出范围: $k=$v"; return 1; } ;;
    NIGHT_START|NIGHT_END)
      case "$v" in ???? ) ;; *) log warn "时间必须为四位 HHMM: $k=$v"; return 1 ;; esac
      _cfg_int_range 0 2359 || { log warn "时间格式应为 HHMM: $k=$v"; return 1; }
      _cfg_min=${v#??}
      [ "$_cfg_min" -lt 60 ] || { log warn "分钟必须小于 60: $k=$v"; return 1; }
      ;;
    BAL_PCT_BIG|BAL_PCT_MID|BAL_PCT_LITTLE|POW_PCT_BIG|POW_PCT_MID|POW_PCT_LITTLE|GAME_SUSTAIN_BIG_PCT|GAME_SUSTAIN_MID_PCT|GAME_SUSTAIN_LITTLE_PCT|GAME_SUSTAIN_GPU_PCT|GPU_POWERSAVE_PCT|GPU_BALANCED_PCT)
      _cfg_int_range 0 100 || { log warn "百分比必须在 0-100: $k=$v"; return 1; } ;;
    FAST_CHG_MAX_C) _cfg_int_range 38 46 || { log warn "配置超出范围: $k=$v"; return 1; } ;;
    ZRAM_SWAPPINESS) _cfg_int_range 10 100 || { log warn "ZRAM swappiness 必须在 10-100: $k=$v"; return 1; } ;;
    BYPASS_CHARGE|CHARGE_LIMIT_PCT)
      # 旁路供电/充电上限已移除，两键仅作契约占位恒 0，旧配置导入也不得写回非 0
      case "$v" in 0) ;; *) log warn "旁路供电/充电上限已移除，必须为 0: $k=$v"; return 1 ;; esac ;;
    SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|QCOM_GPU_TUNE|QCOM_BUS_BOOST|QCOM_CORE_CTL|KERNEL_TRACE_OFF)
      case "$v" in 0|1) ;; *) log warn "配置开关必须为 0/1: $k=$v"; return 1 ;; esac ;;
    THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|CHG_THERMAL_GAME_C|FENCE_BATT_MAX_C|GAME_BATT_SUSTAIN_C)
      _cfg_int_range 0 120 || { log warn "温度阈值必须在 0-120: $k=$v"; return 1; } ;;
    GAME_STICKY_S) _cfg_int_range 0 600 || { log warn "游戏粘滞秒数必须在 0-600: $k=$v"; return 1; } ;;
    REFRESH_LOCK_SCOPE)
      case "$v" in game|global) ;; *) log warn "REFRESH_LOCK_SCOPE 仅支持 game/global: $v"; return 1 ;; esac ;;
    PERF_LOCK_HZ|GAME_REFRESH_HZ|REFRESH_POWERSAVE_HZ) _cfg_int_range 0 240 || { log warn "刷新率必须在 0-240: $k=$v"; return 1; } ;;
    CPU_FLOOR_MHZ|GPU_GAME_MAX_MHZ) _cfg_int_range 0 5000 || { log warn "频率值必须在 0-5000MHz: $k=$v"; return 1; } ;;
    DAEMON_SETTLE_S) _cfg_int_range 0 15 || { log warn "守护启动等待必须在 0-15 秒: $k=$v"; return 1; } ;;
    POLL_SCREEN_ON) _cfg_int_range 3 120 || { log warn "亮屏轮询间隔必须在 3-120 秒: $k=$v"; return 1; } ;;
    POLL_SCREEN_OFF) _cfg_int_range 10 600 || { log warn "息屏轮询间隔必须在 10-600 秒: $k=$v"; return 1; } ;;
    SCREEN_OFF_DEEP_DELAY_S|SCREEN_OFF_DEEP_CHG_DELAY_S) _cfg_int_range 60 7200 || { log warn "息屏深睡延迟必须在 60-7200 秒: $k=$v"; return 1; } ;;
    REAPPLY_TICKS) _cfg_int_range 1 120 || { log warn "重应用间隔必须在 1-120: $k=$v"; return 1; } ;;
    POWERSAVE_UP_RATE_US) _cfg_int_range 0 1000000 || { log warn "升频间隔超出范围: $k=$v"; return 1; } ;;
    ANIM_SCALE)
      # v2.1.2：拦截多小数点（如 1..2 / 1.2.3）及越界值（允许 0 ~ 10）
      case "$v" in ''|*[!0-9.]*|.*|*.|*.*.*) log warn "动画缩放值无效: $k=$v"; return 1 ;; esac
      _as_int=${v%%.*}
      [ "$_as_int" -le 10 ] 2>/dev/null || { log warn "动画缩放值超出范围(0-10): $k=$v"; return 1; }
      if [ "$_as_int" -eq 10 ]; then
        case "$v" in
          10|10.0|10.00) ;;
          *) log warn "动画缩放值超出范围(0-10): $k=$v"; return 1 ;;
        esac
      fi
      ;;
    GAME_PKGS)
      # 逗号分隔 Android 包名，禁止空段或非法包名。
      # beta.2：纯 shell case 模式校验（等价旧正则 ^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_-]+)+$），
      # 去掉每包一次 grep fork（默认 44 包 = 44 次 fork，是 cfg_load 慢的主因之一）。
      case ",$v," in *,,*) log warn "游戏包名列表含空项: $k"; return 1 ;; esac
      _oldIFS=$IFS; IFS=','; set -f
      for _gp in $v; do
        _gp_bad=0
        case "$_gp" in
          [A-Za-z]*) ;;
          *) _gp_bad=1 ;;
        esac
        case "$_gp" in
          *.*) ;;
          *) _gp_bad=1 ;;
        esac
        case "$_gp" in
          *[!A-Za-z0-9_.-]*|.*|*.|*..*) _gp_bad=1 ;;
        esac
        _gp_first=${_gp%%.*}
        case "$_gp_first" in
          *[!A-Za-z0-9_]*) _gp_bad=1 ;;
        esac
        if [ "$_gp_bad" = "1" ]; then
          IFS=$_oldIFS; set +f
          log warn "游戏包名格式无效: $_gp"
          return 1
        fi
      done
      IFS=$_oldIFS; set +f
      ;;
    CPUSET_SYSBG)
      # v2.4.5：支持 auto（按多核拓扑自动避开超大核）及 Linux cpuset 列表格式（如 0-5/0-6/0-7/0-9，且 0<=a<=b<=15）
      if [ "$v" = "auto" ]; then
        return 0
      fi
      case ",$v," in *,,*) log warn "cpuset 格式无效: $k=$v"; return 1 ;; esac
      _oldIFS=$IFS; IFS=','; set -f
      for _cs in $v; do
        case "$_cs" in
          *-*)
            _c1=${_cs%%-*}; _c2=${_cs#*-}
            case "$_c1:$_c2" in ''|*[!0-9:]*) IFS=$_oldIFS; set +f; log warn "cpuset 范围无效: $_cs"; return 1 ;; esac
            if [ -z "$_c1" ] || [ -z "$_c2" ] || [ "$_c1" -gt "$_c2" ] || [ "$_c2" -gt 15 ]; then
              IFS=$_oldIFS; set +f; log warn "cpuset 核号越界: $_cs"; return 1
            fi
            ;;
          *)
            case "$_cs" in ''|*[!0-9]*) IFS=$_oldIFS; set +f; log warn "cpuset 核号无效: $_cs"; return 1 ;; esac
            if [ "$_cs" -gt 15 ]; then
              IFS=$_oldIFS; set +f; log warn "cpuset 核号越界: $_cs"; return 1
            fi
            ;;
        esac
      done
      IFS=$_oldIFS; set +f
      ;;
  esac

  return 0
}
cfg_load

cfg_set() {
  k=$1
  v=${2-}
  cfg_validate_kv "$k" "$v" || return 1
  mkdir -p "$RUNDIR" 2>/dev/null || return 1
  lock="$RUNDIR/config.lock"
  cfg_lock_acquire || { log warn "配置写入锁超时: $k"; return 1; }
  tmp="$CFG.tmp.$$"
  cleanup_cfg_lock() { rm -f "$tmp" 2>/dev/null; cfg_lock_release; }

  if [ ! -f "$CFG" ]; then
    { printf '# HyperServo config\n'; printf '%s=%s\n' "$k" "$v"; } > "$tmp" || { cleanup_cfg_lock; return 1; }
  else
    : > "$tmp" || { cleanup_cfg_lock; return 1; }
    awk -v k="$k" -v v="$v" '
      BEGIN { done=0 }
      /^[[:space:]]*#/ || /^[[:space:]]*$/ { print; next }
      {
        pos=index($0,"=")
        if (pos > 0 && substr($0,1,pos-1)==k) {
          if (!done) { print k "=" v; done=1 }
          next
        }
        print
      }
      END { if (!done) print k "=" v }
    ' "$CFG" > "$tmp" || { cleanup_cfg_lock; return 1; }
  fi

  chmod 0644 "$tmp" 2>/dev/null || { cleanup_cfg_lock; return 1; }
  mv -f "$tmp" "$CFG" || { cleanup_cfg_lock; return 1; }
  grep -Fqx "$k=$v" "$CFG" || { cleanup_cfg_lock; return 1; }
  cleanup_cfg_lock
  cfg_cache_invalidate
  eval "export $k=\"\$v\"" 2>/dev/null || return 1
  log info "配置已写入: $k=$v"
  return 0
}


# v2.1.10：原子批量配置提交与失败回滚保护（全量预校验 -> 快照 -> 临时文件写入 -> 原子替换 -> 回读验证，失败自动回滚）
cfg_set_batch() {
  _CFG_TX_ROLLBACK_ERR=0
  [ "$#" -gt 0 ] || { log warn "批量配置为空"; return 1; }
  for _pair in "$@"; do
    case "$_pair" in
      *=*) ;;
      *) log warn "批量配置格式无效: $_pair"; return 1 ;;
    esac
    _bk=${_pair%%=*}
    _bv=${_pair#*=}
    cfg_validate_kv "$_bk" "$_bv" || return 1
  done

  mkdir -p "$RUNDIR" 2>/dev/null || return 1
  _tx_lock="$RUNDIR/config.lock"
  cfg_lock_acquire || { log warn "批量配置写入锁超时"; return 1; }
  _tx_bak="$CFG.tx.bak.$$"
  _tx_tmp="$CFG.tx.tmp.$$"
  _tx_stg="$CFG.tx.stg.$$"
  _tx_restore="$CFG.tx.restore.$$"
  _tx_had_cfg=0
  _tx_files_equal() {
    if command -v cmp >/dev/null 2>&1; then
      cmp -s "$1" "$2" 2>/dev/null
    else
      [ -f "$1" ] && [ -f "$2" ] && [ "$(wc -c < "$1" 2>/dev/null)" = "$(wc -c < "$2" 2>/dev/null)" ]
    fi
  }
  _tx_cleanup() {
    rm -f "$_tx_tmp" "$_tx_stg" "$_tx_restore" 2>/dev/null
    [ "${1:-0}" = "1" ] && rm -f "$_tx_bak" 2>/dev/null
    cfg_lock_release
  }
  _tx_rollback() {
    _tx_restore_ok=0
    if [ "$_tx_had_cfg" -eq 1 ]; then
      if [ -f "$_tx_bak" ] && { cp -p "$_tx_bak" "$_tx_restore" 2>/dev/null || cp "$_tx_bak" "$_tx_restore" 2>/dev/null; }; then
        chmod 0644 "$_tx_restore" 2>/dev/null
        if mv -f "$_tx_restore" "$CFG" 2>/dev/null && _tx_files_equal "$_tx_bak" "$CFG"; then
          _tx_restore_ok=1
        fi
      fi
    else
      if rm -f "$CFG" 2>/dev/null && [ ! -e "$CFG" ]; then
        _tx_restore_ok=1
      fi
    fi

    if [ "$_tx_restore_ok" -eq 1 ]; then
      _CFG_TX_ROLLBACK_ERR=0
      warn_always "批量配置事务失败，原配置已恢复并验证"
      _tx_cleanup 1
    else
      _CFG_TX_ROLLBACK_ERR=1
      warn_always "严重：批量配置回滚未能验证；保留备份 $_tx_bak，请勿手动删除"
      _tx_cleanup 0
    fi
    return 1
  }

  if [ -f "$CFG" ]; then
    _tx_had_cfg=1
    cp -p "$CFG" "$_tx_bak" 2>/dev/null || cp "$CFG" "$_tx_bak" 2>/dev/null || { _tx_cleanup 0; return 1; }
    _tx_files_equal "$CFG" "$_tx_bak" || { warn_always "配置快照校验失败"; _tx_cleanup 0; return 1; }
    cp "$CFG" "$_tx_tmp" 2>/dev/null || { _tx_cleanup 0; return 1; }
  else
    printf '# HyperServo config\n' > "$_tx_tmp" || { _tx_cleanup 0; return 1; }
  fi

  for _pair in "$@"; do
    _bk=${_pair%%=*}
    _bv=${_pair#*=}
    awk -v k="$_bk" -v v="$_bv" '
      BEGIN { done=0 }
      /^[[:space:]]*#/ || /^[[:space:]]*$/ { print; next }
      {
        pos=index($0,"=")
        if (pos > 0 && substr($0,1,pos-1)==k) {
          if (!done) { print k "=" v; done=1 }
          next
        }
        print
      }
      END { if (!done) print k "=" v }
    ' "$_tx_tmp" > "$_tx_stg" || { _tx_rollback; return 1; }
    mv -f "$_tx_stg" "$_tx_tmp" || { _tx_rollback; return 1; }
  done

  chmod 0644 "$_tx_tmp" 2>/dev/null || { _tx_rollback; return 1; }
  mv -f "$_tx_tmp" "$CFG" || { _tx_rollback; return 1; }

  for _pair in "$@"; do
    _bk=${_pair%%=*}
    _bv=${_pair#*=}
    grep -Fqx "$_bk=$_bv" "$CFG" || { _tx_rollback; return 1; }
  done

  for _pair in "$@"; do
    _bk=${_pair%%=*}
    _bv=${_pair#*=}
    eval "export $_bk=\"\$_bv\"" 2>/dev/null
  done
  _tx_cleanup 1
  cfg_cache_invalidate
  log info "事务配置已提交并回读验证 ($# 项)"
  return 0
}

# ---------- logging（轮转）----------
# v2.0.12：安全事件（让位/拒绝/跳过）始终落盘，不依赖 LOG_ENABLE 开关
warn_always() {
  printf '%s [guard] %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null
  sz=$(wc -c < "$LOG" 2>/dev/null)
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$sz" -gt 262144 ]; then
    tail -n 400 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
}
log_yield() {
  [ "${LOG_ENABLE:-0}" = "1" ] || return 0
  printf '%s [yield] %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null
  sz=$(wc -c < "$LOG" 2>/dev/null)
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$sz" -gt 262144 ]; then
    tail -n 400 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
}

# v2.0.12：我方写入记录（用于判断「当前值是否被他人压低」）
# key 形如 cpu.policy0；值存 kHz 整数
_MINE_BOOT_OK=0
_mine_sync_boot() {
  [ "${_MINE_BOOT_OK:-0}" = "1" ] && return 0
  _boot_id_cached
  _mb_cur=$_BOOT_ID_VAL
  [ -n "$_mb_cur" ] || { _MINE_BOOT_OK=1; return 0; }
  # 父进程已对同一 boot_id 同步过 mine.boot_id 并 export 标记：子进程零文件
  # IO 直接放行（mine 路径计算仍纯 shell 零 fork）；标记与 boot_id 不符不信。
  if [ "${_MINE_BOOT_SYNCED:-}" = "$_mb_cur" ] && [ "${HYPERSERVO_BOOT_ID:-}" = "$_mb_cur" ]; then
    _MINE_BOOT_OK=1
    return 0
  fi
  _mb_f="$RUNDIR/mine.boot_id"
  _mb_old=''
  if [ -r "$_mb_f" ]; then
    IFS= read -r _mb_old < "$_mb_f" 2>/dev/null || _mb_old=''
    _mb_old=${_mb_old%%${_CR}*}
  fi
  if [ -z "$_mb_old" ]; then
    # 无 boot_id 记录（旧版升级首跑/记录丢失）：mine.* 可能正是本次开机内
    # 正在生效的归属记录，只补写当前 boot_id，绝不删 mine/ppm.saved。
    printf '%s\n' "$_mb_cur" > "$_mb_f" 2>/dev/null || true
  elif [ "$_mb_old" != "$_mb_cur" ]; then
    # boot_id 明确不同 = 已重启，旧 boot 的归属记录全部作废清理
    for _mbf in "$RUNDIR"/mine.*; do
      [ -f "$_mbf" ] || continue
      case "$_mbf" in */mine.boot_id) continue ;; esac
      rm -f "$_mbf" 2>/dev/null
    done
    rm -f "$RUNDIR/ppm.saved" 2>/dev/null
    printf '%s\n' "$_mb_cur" > "$_mb_f" 2>/dev/null || true
  fi
  _MINE_BOOT_OK=1
  _MINE_BOOT_SYNCED=$_mb_cur
  export _MINE_BOOT_SYNCED
  return 0
}
# mine 路径纯 shell 计算（结果入 $_MINE_PATH），热路径不 fork tr/printf 子 shell；
# 键中 '/' 与 '.' 一律换 '_'，与旧 tr '/.' '__' 口径一致。
_MINE_PATH=''
_mine_path() {
  _mk=$1
  _mo=''
  while :; do
    case "$_mk" in
      */*|*.*)
        _ma=${_mk%%/*}
        _mb=${_mk%%.*}
        if [ "${#_ma}" -le "${#_mb}" ]; then
          _mo="${_mo}${_ma}_"
          _mk=${_mk#*/}
        else
          _mo="${_mo}${_mb}_"
          _mk=${_mk#*.}
        fi
        ;;
      *) break ;;
    esac
  done
  _MINE_PATH="$RUNDIR/mine.${_mo}${_mk}"
}
_mine_file() {
  _mine_path "$1"
  printf '%s' "$_MINE_PATH"
}
mine_get() {
  _mine_sync_boot
  _mine_path "$1"
  _mf=$_MINE_PATH
  [ -f "$_mf" ] || return 1
  IFS= read -r _mv < "$_mf" 2>/dev/null || return 1
  _mv=${_mv%%${_CR}*}
  case "$_mv" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s' "$_mv"
}
mine_set() {
  _mine_sync_boot
  _mine_path "$1"
  _mf=$_MINE_PATH
  case "$2" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$2" > "$_mf" 2>/dev/null
}
mine_del() {
  _mine_path "$1"
  rm -f "$_MINE_PATH" 2>/dev/null
}

log() {
  [ "${LOG_ENABLE:-0}" = "1" ] || return 0
  tag=$1
  shift
  printf '%s [%s] %s\n' "$(date '+%m-%d %H:%M:%S')" "$tag" "$*" >> "$LOG" 2>/dev/null
  sz=$(wc -c < "$LOG" 2>/dev/null)
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$sz" -gt 262144 ]; then
    tail -n 400 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
}

slog() {
  [ "${LOG_ENABLE:-0}" = "1" ] || return 0
  printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$SLOG" 2>/dev/null
  sz=$(wc -c < "$SLOG" 2>/dev/null)
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  if [ "$sz" -gt 131072 ]; then
    tail -n 200 "$SLOG" > "$SLOG.tmp" 2>/dev/null && mv -f "$SLOG.tmp" "$SLOG"
  fi
}

# ---------- 机型守卫（小米系通用 + K70U 专属识别）----------
is_k70u() {
  _k70_hay="$(getprop ro.product.device 2>/dev/null) $(getprop ro.product.vendor.device 2>/dev/null) $(getprop ro.product.system.device 2>/dev/null) $(getprop ro.build.product 2>/dev/null) $(getprop ro.product.name 2>/dev/null) $(getprop ro.product.model 2>/dev/null)"
  case "$_k70_hay" in
    *[Rr][Oo][Tt][Hh][Kk][Oo]*|*2407[Ff][Rr][Kk]8[Ee][Cc]*|*[Kk]70*[Uu][Ll][Tt][Rr][Aa]*|*14[Tt]*[Pp][Rr][Oo]*) return 0 ;;
  esac
  return 1
}
# 最低支持线：骁龙 7s Gen 2 (SM7435/parrot) / 天玑 7200-Ultra (MT6886, Note 13 Pro/Pro+) / 天玑 8100 (MT6895) 及以上
soc_supported() {
  is_k70u && return 0
  _s_mod=$(getprop ro.soc.model 2>/dev/null)
  _s_plat=$(getprop ro.board.platform 2>/dev/null)
  _s_hw=$(getprop ro.hardware.chipname 2>/dev/null)
  _s_dev=$(getprop ro.product.device 2>/dev/null)
  case "$(printf '%s' "$_s_dev" | tr '[:upper:]' '[:lower:]')" in dijun|jinghu|lhasa) return 0 ;; esac
  _s_all=$(printf '%s %s %s' "$_s_mod" "$_s_plat" "$_s_hw" | tr '[:lower:]' '[:upper:]')
  [ -z "$(printf '%s' "$_s_all" | tr -d ' 	
')" ] && return 1
  case "$_s_all" in
    # 联发科：天玑 7200-Ultra(MT6886, Note 13 Pro+)、8100(MT6895)/8200(MT6896)、8300(MT6897)、8400(MT6899)、9000(MT6983)、9200(MT6985)、9300(MT6989)、9400(MT6991) 及后续
    *MT6886*|*MT6895*|*MT6896*|*MT6897*|*MT6899*|*MT6983*|*MT6985*|*MT6989*|*MT699[0-9]*|*MT7[0-9][0-9][0-9]*) return 0 ;;
    # 高通：骁龙 8 Gen 1(SM8450/taro)、8+ Gen 1(SM8475/cape)、8 Gen 2(SM8550/kalama)、8s Gen 3(SM8635/cliffs)、8 Gen 3(SM8650/pineapple)、8 Elite(SM8750/sun) 及后续
    *SM8450*|*SM8475*|*SM8550*|*SM8635*|*SM8650*|*SM8735*|*SM8750*|*SM8[89][0-9][0-9]*|*SM9[0-9][0-9][0-9]*) return 0 ;;
    *TARO*|*CAPE*|*KALAMA*|*PINEAPPLE*|*CLIFFS*|*SUN*|*CANOE*) return 0 ;;
    # 小米自研玄戒：XRING O1 及后续
    *XRING*|*X-RING*) return 0 ;;
    # 高通 7s Gen 2 及以上：7s Gen 2(SM7435/parrot)、7s Gen 3(SM7635)、7 Gen 1(SM7450/diwali)、7 Gen 3(SM7550/crow)、7+ Gen 2/3(SM7475/SM7675/ukee)
    *SM7435*|*PARROT*|*SM7635*|*VOLCANO*|*SM7450*|*DIWALI*|*SM7550*|*CROW*|*SM7475*|*SM7675*|*UKEE*) return 0 ;;
  esac
  return 1
}
device_ok() {
  is_k70u && return 0
  _mi_ok=0
  _mi_brand="$(getprop ro.product.brand 2>/dev/null) $(getprop ro.product.manufacturer 2>/dev/null) $(getprop ro.product.vendor.brand 2>/dev/null) $(getprop ro.product.vendor.manufacturer 2>/dev/null) $(getprop ro.product.system.brand 2>/dev/null)"
  case "$_mi_brand" in
    *[Xx][Ii][Aa][Oo][Mm][Ii]*|*[Rr][Ee][Dd][Mm][Ii]*|*[Pp][Oo][Cc][Oo]*) _mi_ok=1 ;;
  esac
  [ "$_mi_ok" = "0" ] && [ -n "$(getprop ro.mi.os.version.name 2>/dev/null)" ] && _mi_ok=1
  [ "$_mi_ok" = "0" ] && [ -n "$(getprop ro.miui.ui.version.name 2>/dev/null)" ] && _mi_ok=1
  [ "$_mi_ok" = "1" ] || return 1
  soc_supported
}

# ---------- 写入白名单：仅允许写入受支持的内核节点（P0 加固）----------
node_allowed() {
  _na=$1
  # 必须绝对路径且不含 ..
  case "$_na" in
    /*) ;;
    *) return 1 ;;
  esac
  case "$_na" in
    *..*) return 1 ;;
  esac
  case "$_na" in
    /sys/devices/system/cpu/*) return 0 ;;
    /sys/devices/system/cpufreq/*) return 0 ;;
    /sys/block/*) return 0 ;;
    /sys/class/power_supply/*) return 0 ;;
    /sys/class/qcom-battery/*) return 0 ;;
    /sys/class/xm_power/*) return 0 ;;
    /sys/class/thermal/*) return 0 ;;
    /sys/class/devfreq/*) return 0 ;;
    /sys/class/kgsl/*) return 0 ;;
    /sys/kernel/*) return 0 ;;
    /sys/module/*) return 0 ;;
    /sys/power/*) return 0 ;;
    /proc/ppm/*) return 0 ;;
    /proc/cpufreq/*) return 0 ;;
    # v2.1.6 完善：GPU v2/v1 后端节点必须在白名单内，否则 gpu_lock_v2/v2_freq/v1
    # 经 w() 写入会被 node_allowed 拒绝，三个后端全部失效（仅剩 devfreq/ged 可用）。
    /proc/gpufreq/*) return 0 ;;
    /proc/gpufreqv2/*) return 0 ;;
    /proc/sys/kernel/*) return 0 ;;
    /proc/sys/net/*) return 0 ;;
    /proc/sys/vm/*) return 0 ;;
    /dev/cpuset/*) return 0 ;;
    /dev/cpuctl/*) return 0 ;;
    /dev/cpuctl_ksu/*) return 0 ;;
    /dev/stune/*) return 0 ;;
    /dev/stune_ksu/*) return 0 ;;
    /dev/blkio/*) return 0 ;;
    /dev/memcg/*) return 0 ;;
  esac
  return 1
}

# ---------- sysfs / procfs 写入（写前备份原值，零 awk 热路径）----------
node_orig() {
  [ -f "$BAK" ] || return 1
  # 无匹配必须非零退出：旧版 awk 无匹配也 exit 0，只看 rc 的调用方会假判已恢复
  awk -F'|' -v p="$1" '$1==p {sub(/^[^|]*\|/, ""); printf "%s", $0; f=1; exit} END {exit !f}' "$BAK" 2>/dev/null
}

node_backup() {
  _bn=$1
  [ -f "$_bn" ] || return 1
  _w_is_writeonly "$_bn" && return 0
  if [ -f "$BAK" ] && awk -F'|' -v k="$_bn" '$1 == k { f=1; exit } END { exit !f }' "$BAK" 2>/dev/null; then
    return 0
  fi
  _w_read_trim "$_bn"
  _bv=$_W_READ_VAL
  [ -n "$_bv" ] || return 0
  printf '%s|%s\n' "$_bn" "$_bv" >> "$BAK" 2>/dev/null
}

node_backup_force() {
  _fn=$1
  _fv=$2
  if [ ! -f "$BAK" ]; then
    printf '%s|%s\n' "$_fn" "$_fv" >> "$BAK" 2>/dev/null
    return 0
  fi
  if awk -F'|' -v p="$_fn" '$1==p {f=1; exit} END{exit !f}' "$BAK" 2>/dev/null; then
    _nb_tmp="$BAK.tmp.$$"
    if awk -F'|' -v p="$_fn" -v nv="$_fv" 'BEGIN{OFS="|"} $1==p{$2=nv} {print}' "$BAK" > "$_nb_tmp" 2>/dev/null; then
      mv -f "$_nb_tmp" "$BAK" 2>/dev/null || rm -f "$_nb_tmp" 2>/dev/null
    else
      rm -f "$_nb_tmp" 2>/dev/null
    fi
  else
    printf '%s|%s\n' "$_fn" "$_fv" >> "$BAK" 2>/dev/null
  fi
  return 0
}

# v2.2.5：节点写入状态记录与回读校验（区分写入失败/系统钳位/只写节点）
_W_STATUS='ok'
_W_GOT=''
_w_norm_eq() {
  _a=$1; _b=$2
  [ "$_a" = "$_b" ] && return 0
  case "$_b" in
    1)   [ "$_a" = "Y" ] || [ "$_a" = "y" ] && return 0 ;;
    0)   [ "$_a" = "N" ] || [ "$_a" = "n" ] && return 0 ;;
    Y|y) [ "$_a" = "1" ] || [ "$_a" = "Y" ] || [ "$_a" = "y" ] && return 0 ;;
    N|n) [ "$_a" = "0" ] || [ "$_a" = "N" ] || [ "$_a" = "n" ] && return 0 ;;
  esac
  case "$_b" in
    ''|*[!0-9]*) return 1 ;;
    *)
      case "$_a" in "$_b.00"|"$_b.0") return 0 ;; esac
      ;;
  esac
  return 1
}
_w_is_writeonly() {
  case "$1" in
    /proc/ppm/policy/hard_userlimit_*|/proc/gpufreqv2/fix_target_opp_index|/proc/gpufreqv2/fix_target_freq|/proc/gpufreq/gpufreq_opp_freq) return 0 ;;
  esac
  return 1
}
_w_record_warn() {
  _ww_f="$RUNDIR/write.warn"
  printf '%s|%s|%s|%s\n' "$(date '+%m-%d %H:%M:%S' 2>/dev/null || echo 0)" "$1" "$2" "$3" >> "$_ww_f" 2>/dev/null
  if [ -f "$_ww_f" ]; then
    _ww_sz=$(wc -c < "$_ww_f" 2>/dev/null | tr -cd '0-9')
    if [ "${_ww_sz:-0}" -gt 16384 ]; then
      tail -n 80 "$_ww_f" > "$_ww_f.tmp.$$" 2>/dev/null && mv -f "$_ww_f.tmp.$$" "$_ww_f" 2>/dev/null
    fi
  fi
}
_w_read_trim() {
  _wrt_f=$1
  _W_READ_VAL=''
  case "$_wrt_f" in
    /proc/sys/*)
      _W_READ_VAL=$(head -n 1 "$_wrt_f" 2>/dev/null | tr -d '\r')
      ;;
    *)
      IFS= read -r _W_READ_VAL < "$_wrt_f" 2>/dev/null || true
      [ -z "$_W_READ_VAL" ] && _W_READ_VAL=$(head -n 1 "$_wrt_f" 2>/dev/null | tr -d '\r')
      _W_READ_VAL=${_W_READ_VAL%%${_CR}*}
      ;;
  esac
  _W_READ_VAL=${_W_READ_VAL#"${_W_READ_VAL%%[! 	]*}"}
  _W_READ_VAL=${_W_READ_VAL%"${_W_READ_VAL##*[! 	]}"}
}
w() {
  _wn=$1
  shift
  _wv="$*"
  _W_STATUS='failed'
  _W_GOT=''
  node_allowed "$_wn" || { log warn "拒绝写入白名单外节点: $_wn"; return 1; }
  [ -f "$_wn" ] || return 1
  _wcur=''
  if [ -r "$_wn" ] && ! _w_is_writeonly "$_wn"; then
    _w_read_trim "$_wn"
    _wcur=$_W_READ_VAL
    if [ -n "$_wcur" ] && _w_norm_eq "$_wcur" "$_wv"; then
      _W_STATUS='ok'; _W_GOT=$_wcur
      return 0
    fi
  fi
  if ! printf '%s\n' "$_wv" > "$_wn" 2>/dev/null; then
    _W_STATUS='failed'
    _w_record_warn "write_fail" "$_wn" "$_wv"
    log warn "节点写入失败: $_wn <- $_wv"
    return 1
  fi
  # v2.4.5：仅在写入真正成功后才落盘原值快照；且绝不把本模块已施加的封顶值记为原值
  if [ -n "$_wcur" ] && ! _w_is_writeonly "$_wn"; then
    _w_skip_bak=0
    case "$_wn" in
      */scaling_max_freq)
        _w_pdir=${_wn%/*}
        _w_cmine=$(mine_get "cpu.${_w_pdir##*/}" 2>/dev/null) || _w_cmine=''
        if [ -n "$_w_cmine" ] && _w_norm_eq "$_wcur" "$_w_cmine"; then
          _w_skip_bak=1
        fi
        ;;
      /sys/class/kgsl/*/max_gpuclk|/sys/class/devfreq/*/max_freq|/sys/module/ged/parameters/gpu_cust_upbound_freq|/proc/gpufreqv2/*|/proc/gpufreq/*)
        _w_gmine=$(mine_get "gpu.max" 2>/dev/null) || _w_gmine=''
        if [ -n "$_w_gmine" ]; then
          _w_gcur_m=''
          case "$_wcur" in
            ''|*[!0-9]*) ;;
            *)
              if [ "$_wcur" -gt 10000000 ] 2>/dev/null; then _w_gcur_m=$((_wcur / 1000000))
              elif [ "$_wcur" -gt 10000 ] 2>/dev/null; then _w_gcur_m=$((_wcur / 1000))
              else _w_gcur_m=$_wcur
              fi
              ;;
          esac
          [ -n "$_w_gcur_m" ] && [ "$_w_gcur_m" = "$_w_gmine" ] && _w_skip_bak=1
        fi
        ;;
    esac
    if [ "$_w_skip_bak" = "0" ]; then
      if [ ! -f "$BAK" ] || ! awk -F'|' -v k="$_wn" '$1 == k { f=1; exit } END { exit !f }' "$BAK" 2>/dev/null; then
        printf '%s|%s\n' "$_wn" "$_wcur" >> "$BAK" 2>/dev/null
      fi
    fi
  fi
  if [ -r "$_wn" ] && ! _w_is_writeonly "$_wn"; then
    _w_read_trim "$_wn"
    _wgot=$_W_READ_VAL
    _W_GOT=$_wgot
    if [ -z "$_wgot" ]; then
      _W_STATUS='writeonly'
      log set "$_wn = $_wv (不可回读)"
      return 0
    elif _w_norm_eq "$_wgot" "$_wv"; then
      _W_STATUS='ok'
      log set "$_wn = $_wv"
      return 0
    else
      _W_STATUS='clamped'
      _w_record_warn "clamped" "$_wn" "want=$_wv,got=$_wgot"
      log warn "节点写入被系统调整/钳位: $_wn 期望=$_wv 实读=$_wgot"
      return 2
    fi
  fi
  _W_STATUS='writeonly'
  log set "$_wn = $_wv (只写节点)"
  return 0
}

rw() {
  _rn=$1
  node_allowed "$_rn" || return 1
  [ -f "$BAK" ] || return 1
  _rorig=$(node_orig "$_rn")
  [ -n "$_rorig" ] || return 1
  _w_read_trim "$_rn"
  _rcur=$_W_READ_VAL
  [ "$_rcur" = "$_rorig" ] && return 0
  printf '%s\n' "$_rorig" > "$_rn" 2>/dev/null || return 1
  log restore "$_rn = $_rorig"
  return 0
}

# ---------- Android settings（写前备份）----------
# 快速 settings 封装：优先走原生 Binder 的 cmd settings（~30ms），避免 /system/bin/settings 每次起 Java VM（~1.5s）
fast_settings() {
  if command -v cmd >/dev/null 2>&1; then
    _fs_out=$(cmd settings "$@" 2>&1)
    _fs_rc=$?
    if [ "$_fs_rc" -eq 0 ]; then
      case "$_fs_out" in
        *"Can't find service"*|*"Failure calling service"*|*"Error:"*|*"Exception"*) ;;
        *)
          [ -n "$_fs_out" ] && printf '%s
' "$_fs_out"
          return 0
          ;;
      esac
    fi
  fi
  settings "$@"
}

# 精确探测 Android settings 状态，区分 missing / empty / val，并检测服务不可用。
# beta.2：get 返回 "null" 时不再 list 整命名空间区分 missing 与字面量 "null"（list 是
# 全表 Binder 往返，围栏还原每键一次是慢/TIMEOUT 主因之一）。理由：模块从不把字面量
# "null" 当有效写入值，原值 empty/null 的还原语义已统一为删键（见 restore 核心），
# 因此没有任何键需要区分 null_str；旧 settings.bak 里的 null_str 行仍兼容处理。
_SP_STATE=''
_SP_VAL=''
settings_probe_key() {
  _sp_ns=$1; _sp_k=$2
  _SP_STATE=''; _SP_VAL=''
  _sp_out=$(fast_settings get "$_sp_ns" "$_sp_k" 2>&1) || return 1
  _sp_out=${_sp_out%%"$_NL"*}
  _sp_out=${_sp_out%%${_CR}*}
  case "$_sp_out" in
    *"Can't find service"*|*"Failure calling service"*|*"Error:"*|*"Exception"*) return 1 ;;
  esac
  if [ "$_sp_out" = "null" ]; then
    _SP_STATE='missing'; _SP_VAL=''
  elif [ -z "$_sp_out" ]; then
    _SP_STATE='empty'; _SP_VAL=''
  else
    _SP_STATE='val'; _SP_VAL=$_sp_out
  fi
  return 0
}

_settings_val_match() {
  # $1=actual_state $2=actual_val $3=expect_state $4=expect_val
  # beta.2：missing/empty/null_str 统一视为「无值」等价——原值为空/null 的键还原即删键，
  # 删后实读 missing 即成功，不再写空值后回读不符判失败（真机 44 次还原失败根源）。
  case "$3" in
    missing|empty|null_str)
      case "$1" in missing|empty|null_str) return 0 ;; esac
      return 1
      ;;
  esac
  [ "$1" = "val" ] || return 1
  [ "$2" = "$4" ] && return 0
  # 刷新率/浮点数字容忍 60 vs 60.0（仅当整数部分相同且小数部分全为 0）
  _m1=${2%%.*}; _m2=${4%%.*}
  _f1=''; _f2=''
  case "$2" in *.*) _f1=${2#*.} ;; esac
  case "$4" in *.*) _f2=${4#*.} ;; esac
  case "$_m1:$_m2" in
    :*|*:|*[!0-9:]*) return 1 ;;
  esac
  case "$_f1:$_f2" in
    *[!0:]*) return 1 ;;
  esac
  [ "$_m1" = "$_m2" ] && return 0
  return 1
}

# 写入/更新 settings.bak（v2.2.5 四列格式：ns:key|orig_state|orig_val|written_val）
# 首次记录保留真实原状态与原值（包括用户主动固定的 60Hz），后续仅更新 written_val。
# 系统省电防 60Hz 焊死：刷新率四键判定（勿删）
is_refresh_setting_key() {
  case "$1:$2" in
    system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate)
      return 0 ;;
  esac
  return 1
}

settings_bak_record() {
  _sbr_ns=$1; _sbr_k=$2; _sbr_w=$3
  _sbr_key="${_sbr_ns}:${_sbr_k}"
  _sbr_prev=''
  [ -f "$SBAK" ] && _sbr_prev=$(awk -F'|' -v p="$_sbr_key" '$1==p {l=$0} END {printf "%s", l}' "$SBAK" 2>/dev/null)
  # 系统省电防 60Hz 焊死（环节3，勿删）：省电期间禁止首次记录刷新率四键备份，避免把 PowerKeeper 强制的 60 误记为用户原值；已有备份仅允许更新 written 列
  if [ -z "$_sbr_prev" ] && is_refresh_setting_key "$_sbr_ns" "$_sbr_k" && sys_powersave_on; then
    log warn "系统省电期拒绝首次记录刷新率原值: $_sbr_key"
    return 1
  fi
  if [ -n "$_sbr_prev" ]; then
    # mksh 中未加引号的 ${var#*|} 会将 | 视为模式分支导致拆分失效，改用 IFS='|' read 精确拆列
    case "$_sbr_prev" in
      *'|'*'|'*'|'*)
        _sbr_t=${_sbr_prev#*'|'}
        _sbr_ost=${_sbr_t%%'|'*}
        _sbr_t=${_sbr_t#*'|'}
        _sbr_oval=${_sbr_t%%'|'*}
        _sbr_w_old=${_sbr_t#*'|'}
        # beta.2：written 未变则整行无变化，直接返回，零写盘
        [ "$_sbr_w_old" = "$_sbr_w" ] && return 0
        ;;
      *)
        # 兼容旧版 2 列格式 key|orig
        _sbr_rest=${_sbr_prev#*'|'}
        if [ "$_sbr_rest" = "null" ] || [ -z "$_sbr_rest" ]; then
          _sbr_ost='missing'; _sbr_oval=''
        else
          _sbr_ost='val'; _sbr_oval=$_sbr_rest
        fi
        ;;
    esac
  elif [ "${_SBR_PRE_KEY:-}" = "$_sbr_key" ]; then
    # 调用方（setg）刚 probe 过同一键，直接复用，省一次 settings get
    _sbr_ost=$_SBR_PRE_STATE
    _sbr_oval=$_SBR_PRE_VAL
    _SBR_PRE_KEY=''
  else
    settings_probe_key "$_sbr_ns" "$_sbr_k" || return 1
    _sbr_ost=$_SP_STATE
    _sbr_oval=$_SP_VAL
  fi
  # beta.2：增量追加，不再 awk 全表重写。所有读者均取同键最后一行
  # （settings_bak_record/restore 核心 awk END 取最后、批量还原内存取最后、
  # uninstall 兜底先按 last-per-key 去重），追加行即最新 written。
  printf '%s|%s|%s|%s\n' "$_sbr_key" "$_sbr_ost" "$_sbr_oval" "$_sbr_w" >> "$SBAK" 2>/dev/null || return 1
  # 防追加无限增长：文件超 16KB 时压实为每键最后一行（低频，一次 awk）
  _sbr_sz=$(wc -c < "$SBAK" 2>/dev/null)
  case "$_sbr_sz" in ''|*[!0-9]*) _sbr_sz=0 ;; esac
  if [ "$_sbr_sz" -gt 16384 ]; then
    _sbr_tmp="$SBAK.tmp.$$"
    if awk -F'|' '$1!="" {line[$1]=$0; ord[$1]=NR} END {for (k in line) print ord[k] "\t" line[k]}' "$SBAK" 2>/dev/null \
      | sort -n 2>/dev/null | cut -f2- > "$_sbr_tmp" 2>/dev/null && [ -s "$_sbr_tmp" ]; then
      mv -f "$_sbr_tmp" "$SBAK" 2>/dev/null || rm -f "$_sbr_tmp" 2>/dev/null
    else
      rm -f "$_sbr_tmp" 2>/dev/null
    fi
  fi
  return 0
}

_settings_bak_remove() {
  _srm_key=$1
  [ -f "$SBAK" ] || return 0
  _srm_tmp="$SBAK.tmp.$$"
  awk -F'|' -v p="$_srm_key" '$1!=p' "$SBAK" > "$_srm_tmp" 2>/dev/null || return 1
  if [ -s "$_srm_tmp" ]; then
    mv -f "$_srm_tmp" "$SBAK" 2>/dev/null || { rm -f "$_srm_tmp" 2>/dev/null; return 1; }
  else
    rm -f "$_srm_tmp" "$SBAK" 2>/dev/null
  fi
  return 0
}

# beta.2：一趟删除多个键的全部备份行（批量还原收尾只 awk 一次，不逐键全表重写）
_settings_bak_remove_many() {
  [ "$#" -gt 0 ] || return 0
  [ -f "$SBAK" ] || return 0
  _srm_keys=" $* "
  _srm_tmp="$SBAK.tmp.$$"
  awk -F'|' -v keys="$_srm_keys" 'index(keys, " " $1 " ") == 0' "$SBAK" > "$_srm_tmp" 2>/dev/null || return 1
  if [ -s "$_srm_tmp" ]; then
    mv -f "$_srm_tmp" "$SBAK" 2>/dev/null || { rm -f "$_srm_tmp" 2>/dev/null; return 1; }
  else
    rm -f "$_srm_tmp" "$SBAK" 2>/dev/null
  fi
  return 0
}

setg() {
  ns=$1
  k=$2
  v=$3
  key="$ns:$k"
  settings_probe_key "$ns" "$k" || { log warn "settings 服务不可用，跳过写入 $key"; return 1; }
  if _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$v"; then
    return 0
  fi
  _SBR_PRE_KEY="$key"; _SBR_PRE_STATE=$_SP_STATE; _SBR_PRE_VAL=$_SP_VAL
  settings_bak_record "$ns" "$k" "$v" || { _SBR_PRE_KEY=''; return 1; }
  _SBR_PRE_KEY=''
  fast_settings put "$ns" "$k" "$v" >/dev/null 2>&1 || { log warn "settings 写入失败: $key=$v"; return 1; }
  if settings_probe_key "$ns" "$k" && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$v"; then
    log setting "$key = $v"
    return 0
  fi
  log warn "settings 写入回读不符: $key 期望=$v 实读=${_SP_STATE}:${_SP_VAL}"
  return 1
}

getg() {
  fast_settings get "$1" "$2" 2>/dev/null | head -n 1
}

# v2.2.5：按 settings.bak 逐项精确还原并回读核对；仅恢复仍由模块持有的值；失败保留快照不删除
_settings_key_allowed() {
  case "$1:$2" in
    system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate|\
    system:is_smart_fps|system:speed_mode|secure:speed_mode_enable|system:bypass_charging|\
    system:POWER_PERFORMANCE_MODE_OPEN|\
    global:window_animation_scale|global:transition_animation_scale|global:animator_duration_scale|\
    global:ble_scan_always_available|global:wifi_scan_always_enabled|\
    global:activity_starts_logging_enabled) return 0 ;;
  esac
  return 1
}

_settings_legacy_managed() {
  # 旧版 2 列 settings.bak 无 written 列：仅当当前值属于本模块可能写入的受管值时才还原，避免覆盖外部修改
  _slm_ns=$1; _slm_k=$2; _slm_st=$3; _slm_v=$4
  case "$_slm_ns:$_slm_k" in
    system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate)
      [ "$_slm_st" = "val" ] || return 1
      _slm_i=${_slm_v%%.*}
      case "$_slm_i" in 60|90|120|144|165) return 0 ;; esac
      return 1
      ;;
    system:is_smart_fps|global:ble_scan_always_available|global:wifi_scan_always_enabled|global:activity_starts_logging_enabled)
      [ "$_slm_st" = "val" ] && [ "$_slm_v" = "0" ] && return 0
      return 1
      ;;
    system:speed_mode|secure:speed_mode_enable|system:bypass_charging|system:POWER_PERFORMANCE_MODE_OPEN)
      [ "$_slm_st" = "val" ] && [ "$_slm_v" = "1" ] && return 0
      return 1
      ;;
    global:window_animation_scale|global:transition_animation_scale|global:animator_duration_scale)
      [ "$_slm_st" = "val" ] || return 1
      case "$_slm_v" in ''|*[!0-9.]*|.*|*.|*.*.*) return 1 ;; esac
      return 0
      ;;
  esac
  return 1
}

# 还原核心：$1=ns $2=key $3=settings.bak 中该键最后一行（空=无备份）。
# 返回 0 = 已还原/已让位/无备份（调用方应清该键备份行）；1 = 失败保留快照待重试。
# 本函数不改 settings.bak，清理由调用方批量一趟完成（beta.2 合并重复 restore）。
_restore_setting_line() {
  _ns=$1; _k=$2; _key="${_ns}:${_k}"; _line=$3
  if ! _settings_key_allowed "$_ns" "$_k"; then
    log warn "settings 还原拒绝白名单外键: $_key"
    return 1
  fi
  [ -n "$_line" ] || return 0
  # 系统省电防 60Hz 焊死（环节3/4，勿删）：省电期间暂缓还原刷新率四键并保留快照
  if is_refresh_setting_key "$_ns" "$_k" && sys_powersave_on; then
    log warn "系统省电期暂缓还原刷新率键 $_key（保留快照）"
    return 1
  fi
  # mksh 中未加引号的 ${var#*|} 会导致 _wval 变成整行而误判外部修改，改用 IFS='|' read 精确拆列
  _has_w=0; _ost=''; _oval=''; _wval=''
  case "$_line" in
    *'|'*'|'*'|'*)
      _rsk_t=${_line#*'|'}
      _ost=${_rsk_t%%'|'*}
      _rsk_t=${_rsk_t#*'|'}
      _oval=${_rsk_t%%'|'*}
      _wval=${_rsk_t#*'|'}
      _has_w=1
      ;;
    *)
      _rest=${_line#*'|'}
      if [ "$_rest" = "null" ] || [ -z "$_rest" ]; then
        _ost='missing'; _oval=''
      else
        _ost='val'; _oval=$_rest
      fi
      ;;
  esac
  # 兼容任意异常/旧版快照：orig_state 为空/null/非 val，或 orig_val 为空/字面量 null 时，
  # 统一按 missing 删键还原，绝不执行 fast_settings put ns key ""（Android 下必败）
  case "$_ost" in
    missing|empty|null_str|null|'')
      _ost='missing'; _oval=''
      ;;
    *)
      if [ -z "$_oval" ] || [ "$_oval" = "null" ]; then
        _ost='missing'; _oval=''
      fi
      ;;
  esac
  if ! settings_probe_key "$_ns" "$_k"; then
    log warn "settings 服务不可用，暂缓还原 $_key（保留快照）"
    return 1
  fi
  # 已处于原始状态（含原值 empty/null 且当前无值）：无需写入，直接清理该键快照
  if _settings_val_match "$_SP_STATE" "$_SP_VAL" "$_ost" "$_oval"; then
    return 0
  fi
  # 归属核对：若存在 written_val 且当前值不再等于模块写入值，说明已被用户或外部工具修改，不擅自覆盖
  if [ "$_has_w" = "1" ] && [ -n "$_wval" ]; then
    if [ "$_wval" = "__DELETE__" ]; then
      _wst='missing'; _wv=''
    else
      _wst='val'; _wv=$_wval
    fi
    if ! _settings_val_match "$_SP_STATE" "$_SP_VAL" "$_wst" "$_wv"; then
      log warn "settings 还原让位: $_key 当前(${_SP_STATE}:${_SP_VAL})非本模块写入(${_wval})，保留外部修改"
      return 0
    fi
  elif [ "$_has_w" = "0" ]; then
    if ! _settings_legacy_managed "$_ns" "$_k" "$_SP_STATE" "$_SP_VAL"; then
      log warn "settings 旧格式还原让位: $_key 当前(${_SP_STATE}:${_SP_VAL})非本模块受管值，保留外部修改"
      return 0
    fi
  fi
  # 刷新率快照自愈：若旧快照 miui_refresh_rate <= 60，优先读 settings.bak 中 secure:user_refresh_rate 的原值快照
  # （避免还原失败时误信模块写过的当前值）；若本模块未曾快照/改写 user_refresh_rate，再读系统当前 user_refresh_rate
  if [ "$_key" = "secure:miui_refresh_rate" ] && [ "$_ost" = "val" ]; then
    _rsl_ov_n=$(num "$_oval")
    if [ "$_rsl_ov_n" -gt 0 ] && [ "$_rsl_ov_n" -le 60 ]; then
      _rsl_ur=""
      _rsl_ur_line=$(grep -m1 '^secure:user_refresh_rate|' "$SBAK" 2>/dev/null || true)
      if [ -n "$_rsl_ur_line" ]; then
        _rsl_ur_rest=${_rsl_ur_line#secure:user_refresh_rate|}
        _rsl_ur_st=${_rsl_ur_rest%%|*}
        _rsl_ur_rest2=${_rsl_ur_rest#*|}
        [ "$_rsl_ur_st" = "val" ] && _rsl_ur=${_rsl_ur_rest2%%|*}
      else
        _rsl_ur=$(fast_settings get secure user_refresh_rate 2>/dev/null)
        _rsl_ur=${_rsl_ur%%"$_NL"*}; _rsl_ur=${_rsl_ur%%${_CR}*}
      fi
      _rsl_ur_n=$(num "$_rsl_ur")
      if [ "$_rsl_ur_n" -ge 90 ] && [ "$_rsl_ur_n" -le 165 ]; then
        log info "刷新率快照自愈: miui_refresh_rate 旧备份(${_oval})已落后于 user_refresh_rate(${_rsl_ur_n})，按 ${_rsl_ur_n}Hz 还原"
        _oval=$_rsl_ur_n
      fi
    fi
  fi
  _rsl_deleted=0
  case "$_ost" in
    missing|empty|null_str)
      # beta.2：原值 empty/null 与 missing 同义——删键即还原，绝不 put 空值/"null"
      # 后回读不符判失败（min/peak_refresh_rate 原值为空是真机 44 次还原失败根源）。
      fast_settings delete "$_ns" "$_k" >/dev/null 2>&1 || { log warn "settings 删除失败: $_key (ost=$_ost wval=$_wval)（保留快照）"; return 1; }
      _rsl_deleted=1
      ;;
    *)
      fast_settings put "$_ns" "$_k" "$_oval" >/dev/null 2>&1 || { log warn "settings 还原失败: $_key=$_oval (ost=$_ost wval=$_wval)（保留快照）"; return 1; }
      ;;
  esac
  if ! settings_probe_key "$_ns" "$_k"; then
    log warn "settings 还原后回读服务不可用: $_key（保留快照）"
    return 1
  fi
  if _settings_val_match "$_SP_STATE" "$_SP_VAL" "$_ost" "$_oval"; then
    log restore "settings $_key -> ${_ost}:${_oval}"
    return 0
  fi
  # HyperOS 删键回填兼容：delete 已成功执行，若系统监听立即回填为等效未设值(0/0.0)、
  # 或非本模块写入的系统默认值、或 peak_refresh_rate 自动同步为当前 user_refresh_rate，
  # 说明模块覆写已清除并交还系统，视为还原完成避免死循环卡死切档。
  if [ "$_rsl_deleted" = "1" ] && [ "$_SP_STATE" = "val" ]; then
    if is_refresh_setting_key "$_ns" "$_k" && _settings_val_match "val" "$_SP_VAL" "val" "0"; then
      log restore "settings $_key -> deleted (系统回填 0 等价未设)"
      return 0
    fi
    if [ "$_has_w" = "1" ] && [ -n "$_wval" ] && [ "$_wval" != "__DELETE__" ] && ! _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_wval"; then
      log restore "settings $_key -> deleted (系统已接管为 ${_SP_VAL})"
      return 0
    fi
    if [ "$_key" = "system:peak_refresh_rate" ]; then
      _rsl_ur=$(fast_settings get secure user_refresh_rate 2>/dev/null)
      _rsl_ur=${_rsl_ur%%"$_NL"*}; _rsl_ur=${_rsl_ur%%${_CR}*}
      if [ -n "$_rsl_ur" ] && [ "$_rsl_ur" != "null" ] && _settings_val_match "val" "$_SP_VAL" "val" "$_rsl_ur"; then
        log restore "settings $_key -> deleted (HyperOS 已同步为 user_refresh_rate=${_rsl_ur})"
        return 0
      fi
    fi
  fi
  log warn "settings 还原回读不符: $_key 期望=${_ost}:${_oval} 实读=${_SP_STATE}:${_SP_VAL}（保留快照）"
  return 1
}

restore_setting_key() {
  _ns=$1; _k=$2; _key="${_ns}:${_k}"
  [ -f "$SBAK" ] || return 0
  _line=$(awk -F'|' -v p="$_key" '$1==p {l=$0} END {printf "%s", l}' "$SBAK" 2>/dev/null)
  if _restore_setting_line "$_ns" "$_k" "$_line"; then
    [ -n "$_line" ] && _settings_bak_remove "$_key"
    return 0
  fi
  return 1
}

# beta.2：批量还原一趟——settings.bak 只读一次进内存（同键取最后一行），
# 请求键去重后逐键走还原核心（无备份行不发任何 settings 调用），
# 成功键最后统一一趟清备份行。unfence/link/refresh/do_settings/restore_settings 共用，
# 重复调用时已清键零 settings 往返。参数为 ns:key 列表；任一失败返回 1。
restore_setting_keys() {
  [ "$#" -gt 0 ] || return 0
  [ -f "$SBAK" ] || return 0
  _rsk_all=''
  while IFS= read -r _rsk_l || [ -n "$_rsk_l" ]; do
    _rsk_l=${_rsk_l%%${_CR}*}
    [ -n "$_rsk_l" ] && _rsk_all="${_rsk_all}${_rsk_l}${_NL}"
  done < "$SBAK"
  _rsk_fail=0
  _rsk_done=''
  _rsk_clear=''
  for _rsk_key in "$@"; do
    case " $_rsk_done " in *" $_rsk_key "*) continue ;; esac
    _rsk_done="$_rsk_done $_rsk_key"
    _rsk_ns=${_rsk_key%%:*}
    _rsk_k=${_rsk_key#*:}
    # 内存中取该键最后一行（追加式备份的最新行）
    _rsk_line=''
    _rsk_rest=$_rsk_all
    while [ -n "$_rsk_rest" ]; do
      case "$_rsk_rest" in
        *"$_NL"*) _rsk_cur=${_rsk_rest%%"$_NL"*}; _rsk_rest=${_rsk_rest#*"$_NL"} ;;
        *) _rsk_cur=$_rsk_rest; _rsk_rest='' ;;
      esac
      case "$_rsk_cur" in
        "${_rsk_key}|"*) _rsk_line=$_rsk_cur ;;
      esac
    done
    if _restore_setting_line "$_rsk_ns" "$_rsk_k" "$_rsk_line"; then
      [ -n "$_rsk_line" ] && _rsk_clear="$_rsk_clear $_rsk_key"
    else
      _rsk_fail=1
    fi
  done
  # shellcheck disable=SC2086
  [ -n "$_rsk_clear" ] && _settings_bak_remove_many $_rsk_clear
  return "$_rsk_fail"
}

# v2.2.5：Joyose AppOps 精确读取与归属还原（绝不盲目写 allow 覆盖用户原设置）
JOYOSE_BAK=$RUNDIR/joyose.bak
# pm 探活三态：0=joyose 存在（package: 实证）；1=包确认不存在（joyose 无
# package: 且 pm path android 成功证明 PackageManager 已就绪）；2=未知
# （开机早期 PM 未就绪/cmd/pm 失败）。未知绝不能当不存在：restore 侧据此
# 保留备份待重试，不假成功删 joyose.bak/suppressed。
joyose_pkg_exists() {
  _jpe_out=$(cmd package path com.xiaomi.joyose 2>/dev/null)
  case "$_jpe_out" in package:*) return 0 ;; esac
  _jpe_out=$(pm path com.xiaomi.joyose 2>/dev/null)
  case "$_jpe_out" in package:*) return 0 ;; esac
  _jpe_out=$(pm path android 2>/dev/null)
  case "$_jpe_out" in package:*) return 1 ;; esac
  _jpe_out=$(cmd package path android 2>/dev/null)
  case "$_jpe_out" in package:*) return 1 ;; esac
  return 2
}
joyose_op_get() {
  _jog_op=$1
  joyose_pkg_exists
  _jog_prc=$?
  [ "$_jog_prc" -eq 1 ] && return 2
  [ "$_jog_prc" -eq 0 ] || return 1
  _jog_out=$(cmd appops get com.xiaomi.joyose "$_jog_op" 2>&1) || return 1
  case "$_jog_out" in
    *"No operations."*) printf 'default'; return 0 ;;
    *"Error"*|*"Exception"*|*"Unknown package"*|*"Can't find service"*) return 1 ;;
  esac
  _jog_m=$(printf '%s\n' "$_jog_out" | awk -v op="$_jog_op" '
    index($0, op ":") > 0 {
      sub(/^.*:[[:space:]]*/, "", $0)
      sub(/[;[:space:]].*$/, "", $0)
      print $0; exit
    }')
  case "$_jog_m" in
    allow|ignore|default|deny|foreground) printf '%s' "$_jog_m"; return 0 ;;
  esac
  return 1
}
joyose_restore_common() {
  _jr_fail=0
  if [ -f "$JOYOSE_BAK" ]; then
    _jr_keep="$JOYOSE_BAK.keep.$$"
    : > "$_jr_keep" 2>/dev/null
    while IFS='|' read -r _jop _jorig _jw; do
      [ -n "$_jop" ] || continue
      _jcur=$(joyose_op_get "$_jop")
      _jrc=$?
      if [ "$_jrc" -eq 2 ]; then
        log warn "joyose 包不存在，跳过还原 $_jop"
        continue
      elif [ "$_jrc" -ne 0 ]; then
        log warn "joyose 读取当前状态失败($_jop)，保留备份待重试"
        printf '%s|%s|%s\n' "$_jop" "$_jorig" "$_jw" >> "$_jr_keep" 2>/dev/null
        _jr_fail=1
        continue
      fi
      if [ "$_jcur" = "$_jorig" ]; then
        continue
      fi
      if [ -n "$_jw" ] && [ "$_jcur" != "$_jw" ]; then
        log warn "joyose 还原让位: $_jop 当前($_jcur)非本模块写入($_jw)，保留外部修改"
        continue
      fi
      if cmd appops set com.xiaomi.joyose "$_jop" "$_jorig" >/dev/null 2>&1; then
        _jafter=$(joyose_op_get "$_jop" 2>/dev/null) || _jafter=''
        if [ "$_jafter" = "$_jorig" ]; then
          log restore "joyose $_jop -> $_jorig"
        else
          log warn "joyose 还原回读不符: $_jop 期望=$_jorig 实读=${_jafter:-空}（保留备份）"
          printf '%s|%s|%s\n' "$_jop" "$_jorig" "$_jw" >> "$_jr_keep" 2>/dev/null
          _jr_fail=1
        fi
      else
        log warn "joyose 还原写入失败: $_jop -> $_jorig（保留备份）"
        printf '%s|%s|%s\n' "$_jop" "$_jorig" "$_jw" >> "$_jr_keep" 2>/dev/null
        _jr_fail=1
      fi
    done < "$JOYOSE_BAK"
    if [ -s "$_jr_keep" ]; then
      mv -f "$_jr_keep" "$JOYOSE_BAK" 2>/dev/null
    else
      rm -f "$_jr_keep" "$JOYOSE_BAK" "$RUNDIR/joyose.suppressed" 2>/dev/null
    fi
  elif [ -f "$RUNDIR/joyose.suppressed" ]; then
    # 无原值备份（旧版升级残留）时先探测 Joyose 实际状态：若仍处于 ignore 或不可探测，保留标记并返回失败
    _js_still_ign=0
    _js_probe_err=0
    _js_missing=1
    for _jop in RUN_IN_BACKGROUND RUN_ANY_IN_BACKGROUND WAKE_LOCK; do
      _jcur=$(joyose_op_get "$_jop")
      _jrc=$?
      if [ "$_jrc" -eq 2 ]; then
        continue
      elif [ "$_jrc" -ne 0 ]; then
        _js_missing=0
        _js_probe_err=1
      else
        _js_missing=0
        [ "$_jcur" = "ignore" ] && _js_still_ign=1
      fi
    done
    if [ "$_js_still_ign" = "1" ] || [ "$_js_probe_err" = "1" ]; then
      log warn "joyose 缺少原值备份且当前仍被抑制或无法探测，保留 joyose.suppressed 待人工核查"
      _jr_fail=1
    else
      log warn "joyose 缺少原值备份，已确认当前未处于 ignore 状态，清理残留标记"
      rm -f "$RUNDIR/joyose.suppressed" 2>/dev/null
    fi
  fi
  return "$_jr_fail"
}

restore_settings() {
  _rs_fail=0
  if [ -f "$SBAK" ]; then
    _rs_keys=$(awk -F'|' '$1!="" {print $1}' "$SBAK" 2>/dev/null | sort -u)
    if [ -n "$_rs_keys" ] && sys_powersave_on; then
      _rs_filtered=''
      _rs_deferred=0
      for _rk in $_rs_keys; do
        _rk_ns=${_rk%%:*}; _rk_k=${_rk#*:}
        if is_refresh_setting_key "$_rk_ns" "$_rk_k"; then
          _rs_deferred=1
        else
          _rs_filtered="${_rs_filtered:+${_rs_filtered} }$_rk"
        fi
      done
      [ "$_rs_deferred" = "1" ] && log info "系统省电期暂缓还原刷新率四键（已保留快照待退出省电后恢复）"
      _rs_keys=$_rs_filtered
    fi
    # shellcheck disable=SC2086
    [ -n "$_rs_keys" ] && { restore_setting_keys $_rs_keys || _rs_fail=1; }
  fi
  if [ -f "$RUNDIR/sf.locked" ]; then
    if service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1; then
      rm -f "$RUNDIR/sf.locked" 2>/dev/null
    else
      log warn "SurfaceFlinger 1035 解锁失败，保留 sf.locked 待重试"
      _rs_fail=1
    fi
  fi
  joyose_restore_common || _rs_fail=1
  if [ "$_rs_fail" = "0" ]; then
    log info "settings 已全部验证还原"
    return 0
  fi
  log warn "settings 部分项还原未完成，已保留快照供重试"
  return 1
}

_restore_add_fail() {
  _raf_item=$1
  [ -n "$_raf_item" ] || return 0
  if [ -z "$_RESTORE_FAIL_SUMMARY" ]; then
    _RESTORE_FAIL_SUMMARY="$_raf_item"
  else
    case ",$_RESTORE_FAIL_SUMMARY," in
      *",$_raf_item,"*) ;;
      *) _RESTORE_FAIL_SUMMARY="${_RESTORE_FAIL_SUMMARY}, $_raf_item" ;;
    esac
  fi
}

# 系统省电模式守卫：检测 Android low_power 或 HyperOS 省电/超级省电开关。
# beta.2：进程内 2s TTL 缓存——单次 ctl/守护 tick 内多处调用（saver_guard/decide/
# apply_refresh/perf_fence/逐键还原）只查一次 settings（3 次 Binder 往返），
# tick 间隔远大于 TTL，不会拿陈旧值跨 tick 决策。
_SPO_CACHE_TS=-100
_SPO_CACHE_VAL=1
sys_powersave_cache_clear() {
  _SPO_CACHE_TS=-100
}
sys_powersave_on() {
  _spo_now=$(now_ms)
  _spo_now=$((_spo_now / 1000))
  if [ $((_spo_now - _SPO_CACHE_TS)) -lt 2 ] && [ $((_spo_now - _SPO_CACHE_TS)) -ge 0 ]; then
    return "$_SPO_CACHE_VAL"
  fi
  _sp_lp=$(fast_settings get global low_power 2>/dev/null)
  _sp_lp=${_sp_lp%%"$_NL"*}; _sp_lp=${_sp_lp%%${_CR}*}
  if [ "$_sp_lp" = "1" ]; then
    _SPO_CACHE_TS=$_spo_now; _SPO_CACHE_VAL=0; return 0
  fi
  _sp_mi=$(fast_settings get system POWER_SAVE_MODE_OPEN 2>/dev/null)
  _sp_mi=${_sp_mi%%"$_NL"*}; _sp_mi=${_sp_mi%%${_CR}*}
  if [ "$_sp_mi" = "1" ]; then
    _SPO_CACHE_TS=$_spo_now; _SPO_CACHE_VAL=0; return 0
  fi
  _sp_su=$(fast_settings get system power_supersave_mode_open 2>/dev/null)
  _sp_su=${_sp_su%%"$_NL"*}; _sp_su=${_sp_su%%${_CR}*}
  if [ "$_sp_su" = "1" ]; then
    _SPO_CACHE_TS=$_spo_now; _SPO_CACHE_VAL=0; return 0
  fi
  _SPO_CACHE_TS=$_spo_now; _SPO_CACHE_VAL=1; return 1
}

# 系统省电防 60Hz 焊死（环节4，勿删）：滚动记录省电前用户高刷快照 + 退出省电沿自动恢复被强制焊死的 60Hz
saver_guard_tick() {
  _sg_active="$RUNDIR/saver.active"
  _sg_snap="$RUNDIR/saver.pre_hz"
  if sys_powersave_on; then
    printf '1\n' > "$_sg_active" 2>/dev/null
    # 用户在设置里主动开启了刷新率锁或围栏锁帧时，系统省电不越权拆掉 SurfaceFlinger 锁
    _sg_user_lock=0
    if is_on "$(cfg_get REFRESH_ENABLE 0)" || is_on "$(cfg_get GAME_LOCK_120 0)" || is_on "$(cfg_get PERF_FENCE_ENABLE 0)"; then
      _sg_user_lock=1
    fi
    if [ "$_sg_user_lock" = "0" ] && [ -f "$RUNDIR/sf.locked" ]; then
      service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 && rm -f "$RUNDIR/sf.locked" 2>/dev/null
    fi
    return 0
  fi

  # 退出系统省电沿：检查是否被 PowerKeeper 强制焊死在 60Hz（user=60 且 peak<=60/null/空）
  # 注意：若用户主动在系统设置里选了 60Hz，peak_refresh_rate 通常仍为 120，此处不打扰
  if [ -f "$_sg_active" ]; then
    _cur_u=$(fast_settings get secure user_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r ')
    _cur_p=$(fast_settings get system peak_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r ')
    _cur_u_i=${_cur_u%%.*}
    _cur_p_i=${_cur_p%%.*}
    _forced_60=0
    if [ "$_cur_u_i" = "60" ]; then
      case "$_cur_p_i" in
        ''|null|NULL) _forced_60=1 ;;
        *[!0-9]*) ;;
        *) [ "$_cur_p_i" -le 60 ] && _forced_60=1 ;;
      esac
    fi
    if [ "$_forced_60" = "1" ]; then
      _rec_hz=''
      _rec_peak=''
      if [ -r "$_sg_snap" ]; then
        _sg_line=$(head -n 1 "$_sg_snap" 2>/dev/null | tr -d '\r ')
        _rec_hz=$(printf '%s' "$_sg_line" | cut -d'|' -f1)
        case "$_sg_line" in
          *'|'*) _rec_peak=$(printf '%s' "$_sg_line" | cut -d'|' -f2) ;;
          # 旧版单值快照只有 user Hz、无 peak 记录：peak 未知，绝不把 user Hz 写成 peak，也不盲删
          *) _rec_peak='__UNKNOWN__' ;;
        esac
        case "$_rec_hz" in
          ''|*[!0-9]*) _rec_hz='' ;;
          *) [ "$_rec_hz" -le 60 ] || [ "$_rec_hz" -gt 165 ] && _rec_hz='' ;;
        esac
      fi
      if [ -z "$_rec_hz" ]; then
        log warn "退出系统省电但缺少有效高刷快照，跳过盲写刷新率以保护用户原设置"
        rm -f "$_sg_active" 2>/dev/null
        return 0
      fi
      if [ -f "$RUNDIR/sf.locked" ]; then
        service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 && rm -f "$RUNDIR/sf.locked" 2>/dev/null
      fi
      _rec_ok=1
      fast_settings put secure user_refresh_rate "$_rec_hz" >/dev/null 2>&1 || _rec_ok=0
      settings_probe_key secure user_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_rec_hz" || _rec_ok=0
      fast_settings put secure miui_refresh_rate "$_rec_hz" >/dev/null 2>&1 || _rec_ok=0
      settings_probe_key secure miui_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_rec_hz" || _rec_ok=0
      case "$_rec_peak" in
        __UNKNOWN__)
          log warn "旧版单值高刷快照无 peak 记录，跳过 peak 还原（不写 user Hz、不盲删）"
          ;;
        ''|null|missing)
          fast_settings delete system peak_refresh_rate >/dev/null 2>&1 || _rec_ok=0
          settings_probe_key system peak_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "missing" "" || _rec_ok=0
          ;;
        *[!0-9]*)
          # peak 快照值非法=未知：跳过不盲删，保留当前 peak
          log warn "高刷快照 peak 值非法($_rec_peak)，跳过 peak 还原"
          ;;
        *)
          fast_settings put system peak_refresh_rate "$_rec_peak" >/dev/null 2>&1 || _rec_ok=0
          settings_probe_key system peak_refresh_rate && _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$_rec_peak" || _rec_ok=0
          ;;
      esac
      fast_settings delete system min_refresh_rate >/dev/null 2>&1 || _rec_ok=0
      if [ "$_rec_ok" = "1" ]; then
        _settings_bak_remove_many "secure:user_refresh_rate" "secure:miui_refresh_rate" "system:peak_refresh_rate" "system:min_refresh_rate" >/dev/null 2>&1 || true
        rm -f "$RUNDIR/refresh.stamp" "$RUNDIR/gamefps.stamp" "$_sg_snap" "$_sg_active" 2>/dev/null
        log set "退出系统省电，已按快照恢复高刷 ${_rec_hz}Hz (peak=${_rec_peak:-null})"
      else
        log warn "退出系统省电自动恢复高刷回读未确认，保留 saver.active 待下周期重试"
      fi
    else
      rm -f "$_sg_active" 2>/dev/null
    fi
    return 0
  fi

  # 非省电态且当前未处于模块主动降刷时，滚动记录用户真实高刷快照（>60Hz）
  _rf_prev=$(head -n 1 "$RUNDIR/refresh.stamp" 2>/dev/null | tr -d '\r ')
  if [ "$_rf_prev" != "powersave" ]; then
    _snap_u=$(fast_settings get secure user_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r ')
    _snap_u_i=${_snap_u%%.*}
    case "$_snap_u_i" in
      ''|*[!0-9]*) ;;
      *)
        if [ "$_snap_u_i" -gt 60 ] && [ "$_snap_u_i" -le 165 ]; then
          _snap_p=$(fast_settings get system peak_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r ')
          printf '%s|%s\n' "$_snap_u_i" "${_snap_p%%.*}" > "$_sg_snap" 2>/dev/null
        fi
        ;;
    esac
  fi
  return 0
}

# 统一旁路供电 & 恒温快充安全还原（供 daemon-stop / 停用升级 / restore_all 共用，防残留断充）
bypass_and_fastchg_restore() {
  _bf_fail=0
  if [ -f "$RUNDIR/fast_chg.active" ]; then
    _fc_any_fail=0
    for _fc_node in /sys/class/xm_power/charger/charger_thermal/wired_thermal_remove /sys/class/power_supply/battery/charge_control_limit /sys/class/thermal/thermal_message/sconfig /sys/class/power_supply/battery/night_charging /sys/class/qcom-battery/night_charging /sys/class/power_supply/battery/constant_charge_current; do
      [ -f "$_fc_node" ] || continue
      _fc_orig=$(node_orig "$_fc_node" 2>/dev/null) || _fc_orig=''
      case "$_fc_orig" in
        ''|*[!0-9-]*)
          # 缺原值备份不得判成功：当前值=默认(0)才可清标记，否则保留待重试
          _fc_cur=''
          if [ -r "$_fc_node" ]; then
            _w_read_trim "$_fc_node"
            _fc_cur=$_W_READ_VAL
          fi
          if [ -z "$_fc_cur" ] || ! _w_norm_eq "$_fc_cur" "0"; then
            warn_always "恒温快充还原暂缓: $_fc_node 缺原值备份且当前值=${_fc_cur:-未知}≠默认0，保留 fast_chg.active"
            _fc_any_fail=1
          fi
          ;;
        *)
          if printf '%s\n' "$_fc_orig" > "$_fc_node" 2>/dev/null; then
            if [ -r "$_fc_node" ]; then
              _w_read_trim "$_fc_node"
              if [ -n "$_W_READ_VAL" ] && ! _w_norm_eq "$_W_READ_VAL" "$_fc_orig"; then
                warn_always "恒温快充还原回读不符: $_fc_node 期望 $_fc_orig 实读 ${_W_READ_VAL:-空}"
                _fc_any_fail=1
              fi
            fi
          else
            warn_always "恒温快充还原写入失败: $_fc_node"
            _fc_any_fail=1
          fi
          ;;
      esac
    done
    if [ "$_fc_any_fail" = "0" ]; then
      rm -f "$RUNDIR/fast_chg.active" 2>/dev/null
    else
      _bf_fail=1
    fi
  fi
  if [ -f "$RUNDIR/bypass_chg.active" ]; then
    _bp_fail=0
    for _bn in \
      /sys/class/power_supply/battery/input_suspend \
      /sys/class/qcom-battery/input_suspend \
      /sys/class/power_supply/qcom-battery/input_suspend \
      /sys/class/power_supply/mtk-master-charger/input_suspend \
      /sys/class/power_supply/battery/charge_disable \
      /sys/class/power_supply/battery/charging_enabled \
      /sys/class/power_supply/battery/battery_charging_enabled; do
      [ -f "$_bn" ] || continue
      _bn_orig=$(node_orig "$_bn" 2>/dev/null) || _bn_orig=''
      _bn_cur=''
      if [ -r "$_bn" ]; then
        _w_read_trim "$_bn"
        _bn_cur=$_W_READ_VAL
      fi
      case "$_bn" in
        *charging_enabled) _bn_def=1; _bn_active_val=0 ;;
        *) _bn_def=0; _bn_active_val=1 ;;
      esac
      # 还原目标优先写记录原值；无记录/记录非法时才用默认（charging_enabled=1，其余=0）
      case "$_bn_orig" in
        0|1) _bn_tgt=$_bn_orig ;;
        *) _bn_tgt=$_bn_def ;;
      esac
      # 仅处理有备份记录或当前仍处于断充状态的节点，避免盲写无关节点
      if [ -z "$_bn_orig" ] && [ "$_bn_cur" != "$_bn_active_val" ]; then
        continue
      fi
      if [ -n "$_bn_cur" ] && _w_norm_eq "$_bn_cur" "$_bn_tgt"; then
        continue
      fi
      if printf '%s\n' "$_bn_tgt" > "$_bn" 2>/dev/null; then
        if [ -r "$_bn" ]; then
          _w_read_trim "$_bn"
          if [ -n "$_W_READ_VAL" ] && ! _w_norm_eq "$_W_READ_VAL" "$_bn_tgt"; then
            warn_always "旁路供电还原回读不符: $_bn 期望 $_bn_tgt 实读 $_W_READ_VAL"
            _bp_fail=1
          fi
        fi
      else
        warn_always "旁路供电还原写入失败: $_bn"
        _bp_fail=1
      fi
    done
    if ! restore_setting_key system bypass_charging >/dev/null 2>&1; then
      _bp_fail=1
    fi
    if [ "$_bp_fail" = "0" ]; then
      rm -f "$RUNDIR/bypass_chg.active" 2>/dev/null
    else
      _bf_fail=1
    fi
  fi
  return "$_bf_fail"
}

# v2.4.5-beta.7：通用后台无线扫描节流与深度休眠安全退出（全芯片/全 Android 通用）
DEEP_SLEEP_STAMP=$RUNDIR/deep_sleep.active
DEEP_SCAN_STAMP=$RUNDIR/deep_scan.active

powersave_ultra_active() {
  is_on "$(cfg_get POWERSAVE_ULTRA 0)" && [ "$(cfg_get PROFILE auto)" = "powersave" ]
}

deep_scan_off() {
  # BLE 键名以还原白名单为准：ble_scan_always_available（非 *_enabled）。
  # 任一写入失败不写 stamp、不报成功，保留下轮重试机会。
  [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] || return 1
  [ -f "$DEEP_SCAN_STAMP" ] && return 0
  _dso_fail=0
  setg global ble_scan_always_available 0 >/dev/null 2>&1 || _dso_fail=1
  setg global wifi_scan_always_enabled 0 >/dev/null 2>&1 || _dso_fail=1
  if [ "$_dso_fail" != "0" ]; then
    log warn "后台扫描停用部分失败（BLE/Wi-Fi），未写 deep_scan stamp，等待重试"
    return 1
  fi
  if ! printf '%s\n' "1" > "$DEEP_SCAN_STAMP" 2>/dev/null; then
    log warn "deep_scan stamp 写入失败，扫描已停但无恢复标记，等待重试"
    return 1
  fi
  return 0
}

deep_scan_restore() {
  [ -f "$DEEP_SCAN_STAMP" ] || return 0
  if ! is_on "$(cfg_get SCAN_TWEAK 0)"; then
    if ! restore_setting_keys global:ble_scan_always_available global:wifi_scan_always_enabled >/dev/null 2>&1; then
      log warn "后台扫描还原失败，保留 deep_scan stamp 待重试"
      return 1
    fi
  fi
  rm -f "$DEEP_SCAN_STAMP" 2>/dev/null
  [ ! -f "$DEEP_SCAN_STAMP" ] || return 1
  return 0
}

deep_sleep_unforce() {
  _dsu_fail=0
  if [ -f "$DEEP_SLEEP_STAMP" ] || [ "${deep_sleep_active:-0}" = "1" ]; then
    if dumpsys deviceidle unforce >/dev/null 2>&1; then
      rm -f "$DEEP_SLEEP_STAMP" 2>/dev/null
      log set "已退出息屏极致省电并解除 Deep Doze"
    else
      log warn "Deep Doze unforce 失败，保留 deep_sleep stamp 待重试"
      _dsu_fail=1
    fi
  fi
  deep_scan_restore || _dsu_fail=1
  return "$_dsu_fail"
}


restore_all() {
  # v2.3.0-fix：修复 CPU 释放后无归属死锁、GPU/只写节点误落通用分支盲写、逐行保留失败快照与精准失败摘要
  _restore_pending=0
  _RESTORE_FAIL_SUMMARY=''
  # 深睡还原（force-idle 解除 + 后台扫描还原）失败不吞：记账 pending 并
  # 让 restore_all 返回非零，stamp 已由 deep_sleep_unforce 保留待重试。
  if ! deep_sleep_unforce; then
    _restore_add_fail "深睡(DeepDoze/扫描)"
    _restore_pending=1
  fi
  if ! bypass_and_fastchg_restore; then
    _restore_add_fail "旁路/快充"
    _restore_pending=1
  fi
  # mine.floor_* 只是 A720 地板归属记录（与 mine.cpu_* 同节点同值）：cpu 记录已清的 floor 残留直接清，
  # 否则 uninstall 的 mine.* pending 扫描恒 pending；cpu 仍在的 floor 随下方 cpu 还原一并清
  for _ff in "$RUNDIR"/mine.floor_*; do
    [ -f "$_ff" ] || continue
    _fpol=${_ff##*mine.floor_}
    [ -f "$RUNDIR/mine.cpu_${_fpol}" ] || rm -f "$_ff" 2>/dev/null
  done
  # 清理 DDR / 内核降噪 / 联动状态标记（fast_chg/bypass_chg 仅在其自身验证还原成功后移除）
  rm -f "$RUNDIR/last_apply.ok" 2>/dev/null
  # v2.2.2：统一在 restore_all 内按原始快照精确还原 ZRAM swappiness（停用/卸载/手动还原一致）
  _zram_restored=0
  if [ -f "$RUNDIR/zram.applied" ]; then
    _zram_bak="$RUNDIR/zram.swappiness.bak"
    _zram_orig=$(head -n 1 "$_zram_bak" 2>/dev/null | tr -cd '0-9')
    if [ -n "$_zram_orig" ] && [ -w /proc/sys/vm/swappiness ]; then
      printf '%s\n' "$_zram_orig" > /proc/sys/vm/swappiness 2>/dev/null
      _zram_after=$(head -n 1 /proc/sys/vm/swappiness 2>/dev/null | tr -cd '0-9')
      if [ "$_zram_after" = "$_zram_orig" ]; then
        rm -f "$RUNDIR/zram.applied" "$_zram_bak" 2>/dev/null
        _zram_restored=1
      else
        warn_always "ZRAM swappiness 还原回读不符: 期望 $_zram_orig 实读 ${_zram_after:-空}，保留恢复记录"
        _restore_add_fail "ZRAM(swappiness)"
        _restore_pending=1
      fi
    else
      warn_always "ZRAM swappiness 还原暂缓: 缺少原值快照或节点不可写，保留恢复记录"
      _restore_add_fail "ZRAM(swappiness)"
      _restore_pending=1
    fi
  fi
  # 先按归属解除本模块 PPM 硬锁；无法确认归属时让位。
  # ppm_restore 返回 1=pending 硬失败直接记账（下方逐簇 mine 检查再补具体
  # 簇号，覆盖快照残留但 mine 已清等逐簇检查看不到的 pending 形态）；
  # 返回 2=PPM 节点不存在/不可读让位（K70U 实测无此节点），保留 mine/快照
  # 待节点恢复后重试，不记还原失败、不恒 pending。
  ppm_restore
  _ppm_restore_rc=$?
  if [ "$_ppm_restore_rc" -ne 0 ] && [ "$_ppm_restore_rc" -ne 2 ]; then
    _restore_add_fail "PPM"
    _restore_pending=1
  fi
  if [ "$_ppm_restore_rc" -ne 2 ]; then
    for _idx in $(ppm_cluster_indices); do
      _left=$(mine_get "ppm.$_idx" 2>/dev/null) || _left=''
      if [ -n "$_left" ]; then
        _restore_add_fail "PPM(cluster$_idx)"
        _restore_pending=1
      fi
    done
  fi
  if [ -f "$RUNDIR/gpu.state" ] && [ -f "$HYPERSERVO_ROOT/bin/gpu.sh" ]; then
    # v2.1.6 完善：恢复/卸载走 gpu.sh restore（归属让位释放），不走手动 release 的
    # 全量强制清理——他方改写过的 GPU 节点一律保留，绝不顶穿。
    if ! sh "$HYPERSERVO_ROOT/bin/gpu.sh" restore >/dev/null 2>&1; then
      _restore_add_fail "GPU上限"
      _restore_pending=1
    fi
  fi
  if [ -f "$BAK" ]; then
    _bak_keep="$BAK.keep.$$"
    : > "$_bak_keep" 2>/dev/null
    while IFS='|' read -r n v; do
      [ -n "$n" ] || continue
      if ! node_allowed "$n"; then
        warn_always "白名单外备份节点，拒绝写入并保留快照: $n"
        printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
        _restore_add_fail "白名单(${n##*/})"
        _restore_pending=1
        continue
      fi
      if [ ! -f "$n" ]; then
        case "$n" in
          /sys/block/*/queue/*)
            # 块设备队列节点（如 sdd/dm/loop）可能随热插拔或挂载变化消失，且重启必重置为内核默认，不阻塞卸载/还原
            log info "块设备备份节点已不存在，跳过清理: $n"
            continue
            ;;
        esac
        warn_always "备份节点不存在，保留快照待重试: $n"
        printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
        _restore_add_fail "缺失(${n##*/})"
        _restore_pending=1
        continue
      fi
      case "$n" in
        /proc/ppm/policy/hard_userlimit_*)
          if [ -s "$RUNDIR/ppm.saved" ]; then
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
          fi
          continue
          ;;
        /proc/gpufreqv2/*|/proc/gpufreq/*|/sys/module/ged/parameters/gpu_cust_upbound_freq|/sys/class/devfreq/*/max_freq|/sys/class/kgsl/*/max_gpuclk)
          # 已由 gpu.sh restore 按归属处理；若 gpu.state 仍在，保留原值供后续使用
          if [ -f "$RUNDIR/gpu.state" ]; then
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
          fi
          continue
          ;;
        */input_suspend)
          # 还原写备份记录原值 v（0/1）；无有效记录才默认 0（允许充电）
          case "$v" in 0|1) _chg_tgt=$v ;; *) _chg_tgt=0 ;; esac
          if ! printf '%s\n' "$_chg_tgt" > "$n" 2>/dev/null; then
            warn_always "充电节点还原失败，保留快照: $n"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "${n##*/}"
            _restore_pending=1
          fi
          ;;
        */charging_enabled|*/en_power_path)
          # 还原写备份记录原值 v（0/1）；无有效记录才默认 1（允许充电）
          case "$v" in 0|1) _chg_tgt=$v ;; *) _chg_tgt=1 ;; esac
          if ! printf '%s\n' "$_chg_tgt" > "$n" 2>/dev/null; then
            warn_always "充电节点还原失败，保留快照: $n"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "${n##*/}"
            _restore_pending=1
          fi
          ;;
        */scaling_max_freq)
          _pol_dir=${n%/*}
          _pol_id=${_pol_dir##*/}
          _cmine=$(mine_get "cpu.$_pol_id" 2>/dev/null) || _cmine=''
          # 无我方归属记录说明模块当前未持有该簇封顶（已被 release_cap 释放或已让位原厂），直接跳过，绝不死锁报错
          if [ -z "$_cmine" ]; then
            continue
          fi
          IFS= read -r _ccur < "$n" 2>/dev/null || _ccur=''
          _ccur=${_ccur%%${_CR}*}
          if [ -z "$_ccur" ]; then
            warn_always "CPU 还原暂缓: $_pol_id 当前值不可读，保留恢复记录"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "CPU($_pol_id)"
            _restore_pending=1
            continue
          fi
          if [ "$_ccur" != "$_cmine" ]; then
            log_yield "原厂优先(正常): $_pol_id 还原时当前上限($_ccur)与上次记录($_cmine)不一致，保持原厂限制"
            mine_del "cpu.$_pol_id"; mine_del "floor.$_pol_id"
            continue
          fi
          # v2.3.0：还原必须写回模块首次写入前的原值，而不是硬件满血。
          # 仅当快照无效时，才用可读的硬件满血兜底；快照高于 hwmax 时按 hwmax 截断。
          _target=$v
          _hwf="${_pol_dir}/cpuinfo_max_freq"
          _hwv=''
          [ -r "$_hwf" ] && IFS= read -r _hwv < "$_hwf" 2>/dev/null
          _hwv=${_hwv%%${_CR}*}
          case "$_hwv" in ''|*[!0-9]*) _hwv='' ;; esac
          case "$_target" in
            ''|*[!0-9]*)
              if [ -n "$_hwv" ]; then
                warn_always "CPU 还原快照无效: $_pol_id，回退硬件满血 $_hwv"
                _target=$_hwv
              else
                warn_always "CPU 还原失败: $_pol_id 还原目标无效，保留恢复记录"
                printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
                _restore_add_fail "CPU($_pol_id)"
                _restore_pending=1
                continue
              fi
              ;;
            *)
              if [ -n "$_hwv" ] && [ "$_target" -gt "$_hwv" ]; then
                _target=$_hwv
              fi
              ;;
          esac
          if [ "$_ccur" = "$_target" ]; then
            mine_del "cpu.$_pol_id"; mine_del "floor.$_pol_id"
            continue
          fi
          if ! printf '%s\n' "$_target" > "$n" 2>/dev/null; then
            warn_always "CPU 还原写入失败: $_pol_id，保留恢复记录"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "CPU($_pol_id)"
            _restore_pending=1
            continue
          fi
          IFS= read -r _cafter < "$n" 2>/dev/null || _cafter=''
          _cafter=${_cafter%%${_CR}*}
          _cafter_num=0
          case "$_cafter" in ''|*[!0-9]*) _cafter_num=0 ;; *) _cafter_num=1 ;; esac
          if [ "$_cafter" = "$_target" ]; then
            mine_del "cpu.$_pol_id"; mine_del "floor.$_pol_id"
          elif [ "$_cafter_num" = "1" ] && [ "$_cafter" -gt 0 ] && [ "$_cafter" -le "$_target" ]; then
            # 实读低于期望说明模块限频已撤除，当前上限由系统原厂温控（如 mi_thermald）主动钳制，放行不误报
            log info "CPU 还原已放行（原厂温控钳频）: $_pol_id 期望 $_target 实读 $_cafter"
            mine_del "cpu.$_pol_id"; mine_del "floor.$_pol_id"
          else
            warn_always "CPU 还原回读不符: $_pol_id 期望 $_target 实读 ${_cafter:-空}"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "CPU($_pol_id)"
            _restore_pending=1
          fi
          ;;
        /proc/sys/vm/swappiness)
          if [ "$_zram_restored" != "1" ]; then
            _swcur=''
            if [ -r "$n" ]; then
              _w_read_trim "$n"
              _swcur=$_W_READ_VAL
            fi
            if [ -n "$_swcur" ] && _w_norm_eq "$_swcur" "$v"; then
              continue
            fi
            if ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
              warn_always "节点还原写入失败，保留快照: $n"
              printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
              _restore_add_fail "swappiness"
              _restore_pending=1
            fi
          fi
          ;;
        *)
          _w_is_writeonly "$n" && continue
          if [ -r "$n" ]; then
            _w_read_trim "$n"
            _gcur=$_W_READ_VAL
            if [ -n "$_gcur" ] && _w_norm_eq "$_gcur" "$v"; then
              continue
            fi
          fi
          if [ ! -w "$n" ] || ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
            warn_always "节点还原写入失败，保留快照: $n"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "${n##*/}"
            _restore_pending=1
            continue
          fi
          if [ -r "$n" ]; then
            _w_read_trim "$n"
            if [ -n "$_W_READ_VAL" ] && ! _w_norm_eq "$_W_READ_VAL" "$v"; then
              warn_always "节点还原回读不符，保留快照: $n 期望 $v 实读 $_W_READ_VAL"
              printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
              _restore_add_fail "${n##*/}"
              _restore_pending=1
            fi
          fi
          ;;
      esac
    done < "$BAK"
    if [ -s "$_bak_keep" ]; then
      mv -f "$_bak_keep" "$BAK" 2>/dev/null || rm -f "$_bak_keep" 2>/dev/null
    else
      rm -f "$_bak_keep" "$BAK" 2>/dev/null
    fi
  fi
  rm -f "$RUNDIR/bypass.state" "$RUNDIR/nodes.state" 2>/dev/null
  [ ! -f "$BAK" ] && rm -f "$RUNDIR/dev_therm.active" 2>/dev/null
  if restore_settings; then
    # settings 已按快照验证还原：动画/扫描标记的恢复依据已消失，一并清，避免 uninstall 恒 pending
    rm -f "$RUNDIR/anim_scale.applied" "$RUNDIR/scan_tweak.applied" 2>/dev/null
  else
    _restore_add_fail "系统设置"
    _restore_pending=1
  fi
  # Adreno/bus_dcvs/core_ctl/DDR 标记闭环：上方 BAK 通用循环只还原有备份的
  # 节点；标记还在但节点无原值备份时无法确认已还原，必须 pending 保留标记，
  # 不能随成功分支一并清掉假报成功。全部节点已回原值才清标记。例外：Adreno
  # throttling/bus_split 缺备份时按原厂默认 1 兜底写回并放行，idle_timer
  # 按骁龙常规默认 80 兜底写回并放行，避免恒 pending；非默认/不可读仍保留
  # 判失败。bus/core_ctl 清单内节点
  # 缺备份时同理：已回默认（bus 最低频/core min_cpus=0）放行、非默认保留；
  # 旧版 "1" 标记只核有备份节点。DDR 无默认口径，缺备份不放行。
  for _am in qcom_gpu qcom_bus qcom_corectl ddr_floor; do
    [ -f "$RUNDIR/${_am}.active" ] || continue
    _am_nodes=''
    _am_legacy=0
    case "$_am" in
      qcom_gpu)
        IFS= read -r _am_list < "$RUNDIR/qcom_gpu.active" 2>/dev/null || _am_list=''
        _am_list=${_am_list%%${_CR}*}
        [ "$_am_list" = "1" ] && _am_list='throttling bus_split idle_timer'
        for _am_n in $_am_list; do
          case "$_am_n" in throttling|bus_split|idle_timer) _am_nodes="$_am_nodes /sys/class/kgsl/kgsl-3d0/$_am_n" ;; esac
        done
        ;;
      qcom_bus|qcom_corectl)
        # 与 tune.sh 同口径：标记是实际写过节点清单时只核清单内节点；
        # 旧版 "1" 无法确认写过哪些，只核有原值备份的节点（见下方跳过）。
        IFS= read -r _am_list < "$RUNDIR/${_am}.active" 2>/dev/null || _am_list=''
        _am_list=${_am_list%%${_CR}*}
        if [ "$_am_list" = "1" ] || [ -z "$_am_list" ]; then
          _am_legacy=1
          if [ "$_am" = "qcom_bus" ]; then
            _am_nodes='/sys/devices/system/cpu/bus_dcvs/DDR/*/min_freq /sys/devices/system/cpu/bus_dcvs/LLCC/*/min_freq'
          else
            _am_nodes='/sys/devices/system/cpu/cpu*/core_ctl/min_cpus'
          fi
        else
          for _am_n in $_am_list; do
            case "$_am:$_am_n" in
              qcom_bus:/sys/devices/system/cpu/bus_dcvs/*/min_freq|qcom_bus:/sys/devices/system/cpu/bus_dcvs/*/boost_freq) _am_nodes="$_am_nodes $_am_n" ;;
              qcom_corectl:/sys/devices/system/cpu/cpu*/core_ctl/min_cpus) _am_nodes="$_am_nodes $_am_n" ;;
            esac
          done
        fi
        ;;
      ddr_floor) _am_nodes='/sys/class/devfreq/mtk-dvfsrc-devfreq/userspace/set_freq' ;;
    esac
    _am_fail=0
    for _am_node in $_am_nodes; do
      [ -e "$_am_node" ] || continue
      case "$_am_node" in */cpu0/core_ctl/min_cpus) continue ;; esac
      _am_orig=$(node_orig "$_am_node" 2>/dev/null) || _am_orig=''
      if [ -z "$_am_orig" ]; then
        # 旧版 bus/core_ctl 标记无备份节点无法确认是我方写的，跳过不恒 pending
        if [ "$_am_legacy" = "1" ]; then
          continue
        fi
        _am_def=''
        if [ "$_am" = "qcom_gpu" ]; then
          case "${_am_node##*/}" in throttling|bus_split) _am_def=1 ;; idle_timer) _am_def=80 ;; esac
          if [ -n "$_am_def" ] && [ -w "$_am_node" ]; then
            printf '%s\n' "$_am_def" > "$_am_node" 2>/dev/null || true
          fi
        elif [ "$_am" = "qcom_corectl" ]; then
          _am_def=0
          if [ -w "$_am_node" ]; then
            printf '0\n' > "$_am_node" 2>/dev/null || true
          fi
          # 高通 8+ Gen 1 等机型 perfd 可能动态维持 min_cpus>=1，尽力写 0 后放行避免死锁 pending
          continue
        elif [ "$_am" = "qcom_bus" ]; then
          _am_dir=${_am_node%/*}
          if [ -r "$_am_dir/available_frequencies" ]; then
            _am_def=$(tr ' ' '\n' < "$_am_dir/available_frequencies" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | head -n 1)
            case "$_am_def" in ''|*[!0-9]*) _am_def='' ;; esac
          fi
        fi
        if [ -n "$_am_def" ] && [ -r "$_am_node" ]; then
          _w_read_trim "$_am_node"
          if [ -n "$_W_READ_VAL" ] && _w_norm_eq "$_W_READ_VAL" "$_am_def"; then
            continue
          fi
        fi
        _am_fail=1
        continue
      fi
      _w_read_trim "$_am_node"
      if [ -z "$_W_READ_VAL" ] || ! _w_norm_eq "$_W_READ_VAL" "$_am_orig"; then
        _am_fail=1
      fi
    done
    if [ "$_am_fail" = "1" ]; then
      warn_always "${_am} 还原未确认（节点缺原值备份或未回原值），保留 ${_am}.active"
      _restore_add_fail "$_am"
      _restore_pending=1
    else
      rm -f "$RUNDIR/${_am}.active" 2>/dev/null
    fi
  done
  if [ "$_restore_pending" -ne 0 ]; then
    warn_always "恢复未完成(${_RESTORE_FAIL_SUMMARY:-未知项})：仍有节点写入或回读失败；已保留可重试记录"
    return 1
  fi
  rm -f "$RUNDIR/ktrace.applied" "$RUNDIR/hyperos_link.active" "$RUNDIR/restore.pending" 2>/dev/null
  log info "全部可确认归属的内核节点与系统设置已还原"
  return 0
}

# ---------- 小工具 ----------
num() {
  case "$1" in
    ''|*[!0-9-]*) printf '0' ;;
    *) printf '%s' "$1" ;;
  esac
}

dec_int() {
  s=$(printf '%s' "$1" | tr -cd '0-9')
  s=${s#"${s%%[!0]*}"}
  printf '%s' "${s:-0}"
}

is_on() {
  case "$1" in
    1|true|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

battery_cap() {
  for f in /sys/class/power_supply/battery/capacity /sys/class/power_supply/bms/capacity; do
    if [ -r "$f" ] && IFS= read -r v < "$f" 2>/dev/null; then
      printf '%s' "${v%%${_CR}*}"
      return 0
    fi
  done
  printf '100'
}

battery_status() {
  for f in /sys/class/power_supply/battery/status /sys/class/power_supply/bms/status; do
    if [ -r "$f" ] && IFS= read -r v < "$f" 2>/dev/null; then
      printf '%s' "${v%%${_CR}*}"
      return 0
    fi
  done
  printf 'Unknown'
}

batt_temp_c() {
  for f in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
    [ -r "$f" ] || continue
    IFS= read -r t < "$f" 2>/dev/null || continue
    t=${t%%${_CR}*}
    case "$t" in ''|-|*[!0-9-]*|?*-*) continue ;; esac
    [ "$t" -gt 100 ] && t=$((t / 10))
    printf '%s' "$t"
    return 0
  done
  printf '0'
}

# v2.3.0：电池温度有效性（与 batt_temp_c 相同解析口径）。
# 节点缺失/不可读时返回非零，调用方不应把 0°C 当成“已降温”而清除过热闩锁。
batt_temp_valid() {
  for f in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
    [ -r "$f" ] || continue
    IFS= read -r t < "$f" 2>/dev/null || continue
    t=${t%%${_CR}*}
    case "$t" in ''|-|*[!0-9-]*|?*-*) continue ;; esac
    [ "$t" -gt 100 ] && t=$((t / 10))
    [ "$t" -ge 0 ] && [ "$t" -le 150 ] && return 0
  done
  return 1
}

# 电池温度门回差纯逻辑：$1=电池温度 $2=门槛 $3=上一闩锁(0/1)，结果入 $_FENCE_HOT。
# >=门槛触发；已触发时 >门槛-2 保持、<=门槛-2 恢复（默认 42 触发、40 恢复）；
# 门槛<=0 表示关门，恒不触发。温度读数非法时保持上一闩锁，不误恢复。
_FENCE_HOT=0
fence_batt_gate() {
  _FENCE_HOT=${3:-0}
  case "$2" in ''|*[!0-9]*) _FENCE_HOT=0; return 0 ;; esac
  [ "$2" -le 0 ] && { _FENCE_HOT=0; return 0; }
  case "$1" in ''|*[!0-9]*) return 0 ;; esac
  if [ "${_FENCE_HOT:-0}" = "1" ]; then
    [ "$1" -le $(($2 - 2)) ] && _FENCE_HOT=0
  else
    [ "$1" -ge "$2" ] && _FENCE_HOT=1 || _FENCE_HOT=0
  fi
  return 0
}

# 维护 fence_batt_hot 闩锁文件，结果入 $_FENCE_HOT。ctl perf_fence 与 scened
# 每 tick 共用同一口径：scened 顶 CPU 前先更新，hot 时真停周期/切档/亮屏重刷
# 的 performance apply（刷新率围栏照常，不拆）。$1=已采样电池温度 $2=有效标志
# (1/0)，均可空（空则自采）；稳态零 fork（直读已 cfg_load 的变量+文件测试），
# 仅闩锁翻转时写/删文件并记日志。温度无效保持闩锁，门槛<=0 清闩锁。
fence_batt_hot_update() {
  _fb_prev=0
  [ -f "$RUNDIR/fence_batt_hot" ] && _fb_prev=1
  # 兼容 Gemini 版 fence_batt_hot.state 旧标记名：认作已触发并归一到我方文件名
  if [ -f "$RUNDIR/fence_batt_hot.state" ]; then
    _fb_prev=1
    [ -f "$RUNDIR/fence_batt_hot" ] || printf '1\n' > "$RUNDIR/fence_batt_hot" 2>/dev/null
    rm -f "$RUNDIR/fence_batt_hot.state" 2>/dev/null
  fi
  _fb_tmax=${FENCE_BATT_MAX_C:-45}
  case "$_fb_tmax" in ''|*[!0-9-]*) _fb_tmax=42 ;; esac
  while case "$_fb_tmax" in 0?*) true ;; *) false ;; esac; do _fb_tmax=${_fb_tmax#0}; done
  _fb_bt=${1:-}
  _fb_valid=${2:-}
  if [ -z "$_fb_bt" ] && [ -z "$_fb_valid" ]; then
    if batt_temp_valid; then
      _fb_valid=1
      _fb_bt=$(batt_temp_c)
    else
      _fb_valid=0
    fi
  fi
  case "$_fb_bt" in ''|*[!0-9]*) _fb_valid=0 ;; esac
  if [ "$_fb_tmax" -le 0 ]; then
    _fb_hot=0
  elif [ "$_fb_valid" != "1" ]; then
    _fb_hot=$_fb_prev
  else
    fence_batt_gate "$_fb_bt" "$_fb_tmax" "$_fb_prev"
    _fb_hot=$_FENCE_HOT
  fi
  if [ "$_fb_hot" != "$_fb_prev" ]; then
    if [ "$_fb_hot" = "1" ]; then
      printf '1\n' > "$RUNDIR/fence_batt_hot" 2>/dev/null
      log warn "电池温度 ${_fb_bt:-?}°C >= FENCE_BATT_MAX_C=${_fb_tmax}°C：停顶 CPU，只保刷新率围栏"
    else
      rm -f "$RUNDIR/fence_batt_hot" "$RUNDIR/fence_batt_hot.state" 2>/dev/null
      log info "电池温度门闩锁解除（回落至恢复线或门已关闭）：恢复顶 CPU 资格"
    fi
  fi
  _FENCE_HOT=$_fb_hot
  return 0
}

batt_power_mw() {
  u=0; i=0
  for f in /sys/class/power_supply/battery/voltage_now /sys/class/power_supply/bms/voltage_now; do
    [ -r "$f" ] && IFS= read -r u < "$f" 2>/dev/null && break
  done
  for f in /sys/class/power_supply/battery/current_now /sys/class/power_supply/bms/current_now; do
    [ -r "$f" ] && IFS= read -r i < "$f" 2>/dev/null && break
  done
  u=${u%%${_CR}*}; i=${i%%${_CR}*}
  case "$u" in ''|*[!0-9-]*) u=0 ;; esac
  case "$i" in ''|*[!0-9-]*) i=0 ;; esac
  _u_is_uv=0
  [ "$u" -gt 100000 ] && _u_is_uv=1
  [ "$u" -gt 10000 ] && u=$((u / 1000))
  [ "$i" -lt 0 ] && i=$((-i))
  if [ "$_u_is_uv" = "1" ]; then
    i=$((i / 1000))
  else
    [ "$i" -gt 10000 ] && i=$((i / 1000))
  fi
  printf '%s' $(( (u * i) / 1000 ))
}


# ===== PPM 第二道锁（MTK /proc/ppm，v2.1.2 归属制 + 原厂温控优先）=====
PPM_MAX=/proc/ppm/policy/hard_userlimit_max_cpu_freq
PPM_MIN=/proc/ppm/policy/hard_userlimit_min_cpu_freq
PPM_EN=/proc/ppm/enabled

# v2.0.12：从节点文本解析出「簇号 频率」数字对，兼容三种常见读格式：
#   ① [0] freq: 2000000      ② cluster 0: 2000000      ③ 0 2000000
# 只存数字对，避免把可读描述文本原样写回导致写入失败。
ppm_parse_line() {
  # $1=原始行  → 输出 "idx freq"（无法解析则无输出）
  _pl=$1
  _pl=${_pl%%${_CR}*}
  case "$_pl" in ''|*[!0-9A-Za-z:\[\].\ -]*) return 1 ;; esac
  _pidx=''
  case "$_pl" in
    *\[*\]*)
      _pt=${_pl#*[}; _pt=${_pt%%]*}
      case "$_pt" in ''|*[!0-9]*) _pidx='' ;; *) _pidx=$_pt ;; esac
      ;;
  esac
  if [ -z "$_pidx" ]; then
    case "$_pl" in
      *[Cc]luster*)
        _pt=${_pl#*[Cc]luster}
        _pt=${_pt# }
        _pt=${_pt%%[!0-9]*}
        case "$_pt" in ''|*[!0-9]*) _pidx='' ;; *) _pidx=$_pt ;; esac
        ;;
    esac
  fi
  if [ -z "$_pidx" ]; then
    _pt=${_pl%%[!0-9]*}
    case "$_pt" in ''|*[!0-9]*) _pidx='' ;; *) _pidx=$_pt ;; esac
  fi
  _pfreq=''
  for _ptok in $_pl; do
    _ptok=${_ptok#[:,]}
    _ptok=${_ptok%,}
    _ptok=${_ptok%%:*}; _ptok=${_ptok##*:}
    case "$_ptok" in
      -1) _pfreq=-1 ;;
      *[!0-9]*) ;;
      *)
        if [ "${#_ptok}" -ge 4 ]; then
          _pfreq=$_ptok
        fi
        ;;
    esac
  done
  [ -n "$_pidx" ] || return 1
  [ -n "$_pfreq" ] || return 1
  case "$_pidx" in *[!0-9]*) return 1 ;; esac
  _PPM_PARSE_IDX=$_pidx
  _PPM_PARSE_FREQ=$_pfreq
  return 0
}

# 读取指定 cluster 当前 PPM 上限（返回整数 kHz 或 -1；节点不存在/无法解析返回非零）
ppm_read_max() {
  _prd_idx=$1
  case "$_prd_idx" in ''|*[!0-9]*) return 1 ;; esac
  [ -r "$PPM_MAX" ] || return 1
  _prd_out=''
  while IFS= read -r _prd_line || [ -n "$_prd_line" ]; do
    _PPM_PARSE_IDX=''; _PPM_PARSE_FREQ=''
    ppm_parse_line "$_prd_line" || continue
    if [ "$_PPM_PARSE_IDX" = "$_prd_idx" ]; then
      _prd_out=$_PPM_PARSE_FREQ
      break
    fi
  done < "$PPM_MAX" 2>/dev/null
  [ -n "$_prd_out" ] || return 1
  printf '%s' "$_prd_out"
  return 0
}

ppm_saved_get() {
  _psg_idx=$1
  [ -s "$RUNDIR/ppm.saved" ] || return 1
  _psg_val=$(awk -v idx="$_psg_idx" '$1==idx {v=$2} END {if (v!="") print v}' "$RUNDIR/ppm.saved" 2>/dev/null)
  case "$_psg_val" in
    -1) printf '%s' "-1"; return 0 ;;
    ''|*[!0-9]*) return 1 ;;
    *) printf '%s' "$_psg_val"; return 0 ;;
  esac
}

# PPM 节点不存在/不可读是机型能力缺失（K70U 实测无 hard_userlimit 节点），
# 不是写入失败：统一让位 return 2，且每 boot 只记一次日志防切档刷屏；
# 节点恢复可读后清标记，同 boot 内再次消失会重新记一次。
_ppm_unavailable_once() {
  _boot_id_cached
  _pu_mark="$RUNDIR/ppm.unavailable.logged"
  _pu_seen=''
  if [ -r "$_pu_mark" ]; then
    IFS= read -r _pu_seen < "$_pu_mark" 2>/dev/null || _pu_seen=''
    _pu_seen=${_pu_seen%%${_CR}*}
  fi
  [ "$_pu_seen" = "$_BOOT_ID_VAL" ] && return 0
  warn_always "PPM 让位: $PPM_MAX 节点不存在或不可读，本机不支持 PPM 第二道锁，跳过且不记切档失败"
  printf '%s\n' "$_BOOT_ID_VAL" > "$_pu_mark" 2>/dev/null
  return 0
}
_ppm_available_clear() {
  [ -f "$RUNDIR/ppm.unavailable.logged" ] && rm -f "$RUNDIR/ppm.unavailable.logged" 2>/dev/null
  return 0
}

# 按 cluster 首次写入前记录该簇原始值（不覆盖已有记录）
# v2.1.6 完善（bug #2/#3）：
#   - 有归属记录+无快照 = 不一致状态（异常残留），当前值可能正是我方旧锁值，
#     绝不能当原值快照（防止恢复目标被污染），拒绝记账；
#   - 无归属记录+快照过期 = 写入失败后被系统/他方改写，按当前值重建快照，
#     避免旧快照死锁（永远 return 1 → PPM 二道锁静默失效）。
ppm_backup_cluster() {
  _pbc_idx=$1
  case "$_pbc_idx" in ''|*[!0-9]*) return 1 ;; esac
  # 节点不存在/不可读让位(2)，与 ppm_set_max 同口径，不当快照失败
  { [ -f "$PPM_MAX" ] && [ -r "$PPM_MAX" ]; } || return 2
  _pbc_mine=$(mine_get "ppm.$_pbc_idx" 2>/dev/null) || _pbc_mine=''
  if _pbc_saved=$(ppm_saved_get "$_pbc_idx" 2>/dev/null); then
    # 有归属记录：快照沿用（我方写入前的原值已存档，绝不能被当前值覆盖）。
    [ -n "$_pbc_mine" ] && return 0
    # 无归属记录：我方从未写入（或已完整回滚），当前值才是真实原值。
    _pbc_cur=$(ppm_read_max "$_pbc_idx" 2>/dev/null) || return 2
    [ "$_pbc_cur" = "$_pbc_saved" ] && return 0
    _pbc_tmp="$RUNDIR/ppm.saved.tmp.$$"
    if awk -v idx="$_pbc_idx" -v val="$_pbc_cur" '$1!=idx {print} END {print idx" "val}' "$RUNDIR/ppm.saved" > "$_pbc_tmp" 2>/dev/null \
       && mv -f "$_pbc_tmp" "$RUNDIR/ppm.saved" 2>/dev/null; then
      return 0
    fi
    rm -f "$_pbc_tmp" 2>/dev/null
    return 1
  fi
  # 无快照：只有「我方从未写入」时当前值才可信。
  [ -n "$_pbc_mine" ] && return 1
  _pbc_cur=$(ppm_read_max "$_pbc_idx" 2>/dev/null) || return 2
  mkdir -p "$RUNDIR" 2>/dev/null || return 1
  printf '%s %s\n' "$_pbc_idx" "$_pbc_cur" >> "$RUNDIR/ppm.saved" 2>/dev/null || return 1
  _pbc_saved=$(ppm_saved_get "$_pbc_idx" 2>/dev/null) || return 1
  [ "$_pbc_saved" = "$_pbc_cur" ] || return 1
  return 0
}

# 实际簇号推导（与 tune.sh 施加侧 _pol_cidx 的 0..簇数-1 口径一致，支持 2/3/4 簇）：
# 取 PPM 节点行、ppm.saved 快照、mine.ppm_* 归属记录三者的簇号并集，
# 保证 4 簇 idx3 能还原、且有残留记录时快照不被误删；全无记录时回落旧 0-2。
ppm_cluster_indices() {
  _mine_sync_boot
  _pci_list=''
  if [ -r "$PPM_MAX" ]; then
    while IFS= read -r _pci_line || [ -n "$_pci_line" ]; do
      _PPM_PARSE_IDX=''; _PPM_PARSE_FREQ=''
      ppm_parse_line "$_pci_line" || continue
      case "$_PPM_PARSE_IDX" in ''|*[!0-9]*) continue ;; esac
      [ "$_PPM_PARSE_IDX" -le 63 ] 2>/dev/null || continue
      case " $_pci_list " in *" $_PPM_PARSE_IDX "*) ;; *) _pci_list="$_pci_list $_PPM_PARSE_IDX" ;; esac
    done < "$PPM_MAX" 2>/dev/null
  fi
  if [ -s "$RUNDIR/ppm.saved" ]; then
    while read -r _pci_i _pci_v; do
      case "$_pci_i" in ''|*[!0-9]*) continue ;; esac
      [ "$_pci_i" -le 63 ] 2>/dev/null || continue
      case " $_pci_list " in *" $_pci_i "*) ;; *) _pci_list="$_pci_list $_pci_i" ;; esac
    done < "$RUNDIR/ppm.saved" 2>/dev/null
  fi
  for _pci_f in "$RUNDIR"/mine.ppm_*; do
    [ -f "$_pci_f" ] || continue
    _pci_i=${_pci_f##*mine.ppm_}
    case "$_pci_i" in ''|*[!0-9]*) continue ;; esac
    [ "$_pci_i" -le 63 ] 2>/dev/null || continue
    case " $_pci_list " in *" $_pci_i "*) ;; *) _pci_list="$_pci_list $_pci_i" ;; esac
  done
  if [ -z "$_pci_list" ]; then
    printf '0 1 2'
    return 0
  fi
  printf '%s\n' $_pci_list | sort -n -u | tr '\n' ' '
  return 0
}

ppm_backup() {
  { [ -f "$PPM_MAX" ] && [ -r "$PPM_MAX" ]; } || return 0
  for _pbi in $(ppm_cluster_indices); do
    ppm_backup_cluster "$_pbi"
  done
}

# v2.1.5：PPM 写入前严格确认归属，且必须具备可验证的原始快照。
# 返回值：0=写入并回读确认；1=节点存在但快照/写入/回读验证失败；
# 2=节点不存在/不可读（机型不支持）或原厂状态变化/限制优先，主动让位。
ppm_set_max() {
  _psm_idx=$1
  _psm_tgt=$2
  case "$_psm_idx" in ''|*[!0-9]*) return 1 ;; esac
  case "$_psm_tgt" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_psm_tgt" -gt 0 ] 2>/dev/null || return 1
  if [ ! -f "$PPM_MAX" ] || [ ! -r "$PPM_MAX" ]; then
    _ppm_unavailable_once
    return 2
  fi

  _psm_mine=$(mine_get "ppm.$_psm_idx" 2>/dev/null) || _psm_mine=''
  _psm_cur=$(ppm_read_max "$_psm_idx" 2>/dev/null) || _psm_cur=''

  if [ -z "$_psm_cur" ]; then
    # 节点在但该簇当前值不可读/不可解析：无法确认原厂限制，让位不计失败
    _ppm_unavailable_once
    return 2
  fi
  _ppm_available_clear
  # 已有我方记录时，无论当前值高于还是低于新目标，都必须严格相等；
  # 任何不一致都视为系统/其他控制器已接管，绝不覆盖。
  if [ -n "$_psm_mine" ]; then
    if [ "$_psm_cur" != "$_psm_mine" ]; then
      log_yield "原厂优先(正常): PPM 簇 $_psm_idx 当前上限($_psm_cur)与上次记录($_psm_mine)不一致，保持原厂状态"
      return 2
    fi
  else
    # 首次写入时，当前限制若比目标更严格则让位。
    case "$_psm_cur" in
      -1) ;;
      ''|*[!0-9]*) return 1 ;;
      *)
        if [ "$_psm_cur" -gt 0 ] && [ "$_psm_cur" -lt "$_psm_tgt" ]; then
          log_yield "原厂优先(正常): PPM 簇 $_psm_idx 系统当前 $((_psm_cur / 1000))MHz 低于目标 $((_psm_tgt / 1000))MHz，保持原厂限制"
          return 2
        fi
        ;;
    esac
  fi

  ppm_backup_cluster "$_psm_idx"
  _psm_brc=$?
  if [ "$_psm_brc" -eq 2 ]; then
    _ppm_unavailable_once
    return 2
  elif [ "$_psm_brc" -ne 0 ]; then
    warn_always "PPM 跳过: cluster $_psm_idx 原始状态快照失败"
    return 1
  fi
  printf '%s %s\n' "$_psm_idx" "$_psm_tgt" > "$PPM_MAX" 2>/dev/null || return 1
  _psm_got=$(ppm_read_max "$_psm_idx" 2>/dev/null) || _psm_got=''
  if [ "$_psm_got" != "$_psm_tgt" ]; then
    warn_always "PPM 写入回读不符: cluster $_psm_idx 期望 $_psm_tgt 实读 ${_psm_got:-空}，未记为生效"
    return 1
  fi
  mine_set "ppm.$_psm_idx" "$_psm_tgt" || {
    # 归属记录无法落盘时，若当前值仍等于本次目标，立即尝试按快照回滚。
    mine_del "ppm.$_psm_idx"
    _psm_orig=$(ppm_saved_get "$_psm_idx" 2>/dev/null) || _psm_orig=''
    _psm_now=$(ppm_read_max "$_psm_idx" 2>/dev/null) || _psm_now=''
    if [ -n "$_psm_orig" ] && [ "$_psm_now" = "$_psm_tgt" ]; then
      printf '%s %s\n' "$_psm_idx" "$_psm_orig" > "$PPM_MAX" 2>/dev/null
      _psm_rb=$(ppm_read_max "$_psm_idx" 2>/dev/null) || _psm_rb=''
      [ "$_psm_rb" = "$_psm_orig" ] || warn_always "PPM 归属记录失败且自动回滚未确认: cluster $_psm_idx"
    else
      warn_always "PPM 归属记录失败且当前值已变化/缺少原始快照，放弃自动回滚: cluster $_psm_idx"
    fi
    return 1
  }
  return 0
}
ppm_clear_max() {
  ppm_restore_max "$1"
}

# v2.1.5：PPM 恢复只有在当前值仍严格属于本模块时才执行；
# 恢复写入必须回读确认，失败时保留 mine 记录和快照供后续重试。
# 返回值：0=已恢复/无我方记录/原厂已接管让位；1=节点存在但缺快照/写入/
# 回读失败；2=节点不存在/不可读让位（保留 mine/快照，不计切档失败）。
ppm_restore_max() {
  _prm_idx=$1
  case "$_prm_idx" in ''|*[!0-9]*) return 1 ;; esac
  _prm_mine=$(mine_get "ppm.$_prm_idx" 2>/dev/null) || _prm_mine=''
  [ -n "$_prm_mine" ] || return 0
  if [ ! -f "$PPM_MAX" ] || [ ! -r "$PPM_MAX" ]; then
    _ppm_unavailable_once
    return 2
  fi
  _prm_cur=$(ppm_read_max "$_prm_idx" 2>/dev/null) || _prm_cur=''
  if [ -z "$_prm_cur" ]; then
    _ppm_unavailable_once
    return 2
  fi
  _ppm_available_clear
  if [ "$_prm_cur" != "$_prm_mine" ]; then
    log_yield "原厂优先(正常): PPM 簇 $_prm_idx 恢复时当前($_prm_cur)与上次记录($_prm_mine)不一致，保持原厂状态"
    mine_del "ppm.$_prm_idx"
    return 0
  fi
  _prm_orig=$(ppm_saved_get "$_prm_idx" 2>/dev/null) || _prm_orig=''
  [ -n "$_prm_orig" ] || {
    warn_always "PPM 恢复失败: cluster $_prm_idx 缺少原始快照，保留归属记录"
    return 1
  }
  printf '%s %s\n' "$_prm_idx" "$_prm_orig" > "$PPM_MAX" 2>/dev/null || {
    warn_always "PPM 恢复写入失败: cluster $_prm_idx，保留归属记录"
    return 1
  }
  _prm_got=$(ppm_read_max "$_prm_idx" 2>/dev/null) || _prm_got=''
  if [ "$_prm_got" != "$_prm_orig" ]; then
    warn_always "PPM 恢复回读不符: cluster $_prm_idx 期望 $_prm_orig 实读 ${_prm_got:-空}，保留归属记录"
    return 1
  fi
  mine_del "ppm.$_prm_idx"
  return 0
}
ppm_restore() {
  # 按实际簇号逐簇恢复；仅当所有归属记录均已处理后才删除快照。
  # 返回值：0=全部处理完；1=硬失败 pending；2=节点不存在/不可读让位
  # （mine/快照保留待节点恢复，不计失败；硬失败优先于让位）。
  _ppm_indices=$(ppm_cluster_indices)
  _ppm_hard=0
  _ppm_yield=0
  for _idx in $_ppm_indices; do
    ppm_restore_max "$_idx"
    _ppm_rc=$?
    if [ "$_ppm_rc" -eq 2 ]; then
      _ppm_yield=1
    elif [ "$_ppm_rc" -ne 0 ]; then
      _ppm_hard=1
    fi
  done
  _ppm_pending=0
  for _idx in $_ppm_indices; do
    _ppm_left=$(mine_get "ppm.$_idx" 2>/dev/null) || _ppm_left=''
    [ -n "$_ppm_left" ] && _ppm_pending=1
  done
  # 推导外仍有 mine.ppm_* 残留（如异常簇号）时同样保留快照
  for _pmf in "$RUNDIR"/mine.ppm_*; do
    [ -f "$_pmf" ] && _ppm_pending=1
  done
  [ "$_ppm_pending" -eq 0 ] && rm -f "$RUNDIR/ppm.saved" 2>/dev/null
  [ "$_ppm_hard" -eq 1 ] && return 1
  [ "$_ppm_yield" -eq 1 ] && return 2
  return "$_ppm_pending"
}

# dumpsys 带 5s 超时：防止 binder 卡死拖住守护进程（自动切档失灵隐患）
dmps() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 5 dumpsys "$@" 2>/dev/null
  else
    dumpsys "$@" 2>/dev/null
  fi
}

# 纯 sysfs 快速亮屏检测（零 dumpsys / 零 Binder，供息屏分片唤醒专用）
screen_state_fast() {
  for f in /sys/class/mi_display/disp-DSI-0/brightness_clone \
           /sys/class/backlight/panel0-backlight/brightness \
           /sys/class/backlight/panel0-backlight/actual_brightness \
           /sys/class/leds/lcd-backlight/brightness \
           /sys/class/backlight/*/brightness \
           /sys/class/leds/*backlight*/brightness; do
    [ -r "$f" ] || continue
    IFS= read -r b < "$f" 2>/dev/null || continue
    b=${b%%${_CR}*}
    case "$b" in
      ''|*[!0-9]*) continue ;;
      0) ;;
      *) printf 'on'; return 0 ;;
    esac
  done
  printf 'off'
}

screen_state() {
  # 任一背光节点 > 0 即亮屏（不再被单个 0 值节点骗到）；
  # 全部为 0 时用 dumpsys power 的 mWakefulness 二次确认——
  # OLED/HyperOS 背光节点存在瞬时误报 0，直接判息屏会锁死省电档、跳过游戏识别
  saw_zero=0
  for f in /sys/class/backlight/panel0-backlight/brightness \
           /sys/class/backlight/panel0-backlight/actual_brightness \
           /sys/class/leds/lcd-backlight/brightness \
           /sys/class/backlight/*/brightness \
           /sys/class/leds/*backlight*/brightness; do
    [ -r "$f" ] || continue
    IFS= read -r b < "$f" 2>/dev/null || continue
    b=${b%%${_CR}*}
    case "$b" in
      ''|*[!0-9]*) continue ;;
      0) saw_zero=1 ;;
      *) printf 'on'; return 0 ;;
    esac
  done
  s=$(dmps power | grep -m1 'mWakefulness=')
  case "$s" in
    *Awake*) printf 'on' ;;
    *Asleep*|*Dozing*) printf 'off' ;;
    *) [ "$saw_zero" = "1" ] && printf 'off' || printf 'on' ;;
  esac
}

# ---- 零 fork 温度采集（单次遍历 50+ thermal_zone 仅需 <5ms）----
temp_zone_match() {
  # v2.3.0：不再匹配泛化的 mtkts*（mtktsbattery/mtktscharger/mtktspa/mtkts5g 都会被误收进 CPU 口径）。
  # 只允许 CPU/SoC/GPU/AP 明确命名的温区；其余温区只参与 HARD_THERMAL_ALL_C 的全局最高温。
  # 先排除电池/充电/基带/射频/壳温等非芯片主温区
  case "$1" in
    *[Bb][Aa][Tt][Tt]*|*[Cc][Hh][Aa][Rr][Gg]*|*[Mm][Oo][Dd][Ee][Mm]*|*[Ss][Kk][Ii][Nn]*|*[Qq][Ii]_*|*[Ww][Ll][Ss]*) return 1 ;;
  esac
  case "$1" in
    *[Cc][Pp][Uu]*|*[Ss][Oo][Cc]*|*[Aa][Pp]_[Tt][Hh][Ee][Rr][Mm]*|*[Aa][Pp]-[Tt][Jj]*|*[Gg][Pp][Uu]*|*[Xx][Pp][Uu]*|*[Mm][Tt][Kk][Tt][Ss][Aa][Pp]*|*[Xx][Rr][Ii][Nn][Gg]*|*[Cc][Ll][Uu][Ss][Tt][Ee][Rr]*|*[Tt][Ss][Ee][Nn][Ss]*) return 0 ;;
  esac
  return 1
}

# v2.2.5：分离目标 CPU/SoC 传感器与全局最高温，无有效读数时明确标记 valid=0 与 -1（绝不把未知当低温）
temp_report_detail() {
  _tr_cm=-1
  _tr_am=-1
  _tr_valid=0
  _tr_zone='unknown'
  _tr_root=${THERMAL_ZONE_ROOT:-/sys/class/thermal}
  for z in "$_tr_root"/thermal_zone*; do
    [ -r "$z/temp" ] || continue
    IFS= read -r t < "$z/temp" 2>/dev/null || continue
    t=${t%%${_CR}*}
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 1000 ] && t=$((t / 1000))
    [ "$t" -lt 0 ] && continue
    [ "$t" -gt 150 ] && continue
    [ "$t" -gt "$_tr_am" ] && _tr_am=$t
    ty=''
    [ -r "$z/type" ] && IFS= read -r ty < "$z/type" 2>/dev/null || ty=''
    ty=${ty%%${_CR}*}
    temp_zone_match "$ty" || continue
    _tr_valid=1
    if [ "$t" -gt "$_tr_cm" ]; then
      _tr_cm=$t
      _tr_zone=${ty:-matched}
    fi
  done
  printf '%s %s %s %s' "$_tr_cm" "$_tr_am" "$_tr_valid" "$_tr_zone"
}

temp_report() {
  _trd=$(temp_report_detail)
  set -- $_trd
  printf '%s %s' "${1:--1}" "${2:--1}"
}

cpu_temp_c() {
  r=$(temp_report)
  printf '%s' "${r%% *}"
}

max_temp_c() {
  r=$(temp_report)
  printf '%s' "${r##* }"
}

hhmm() {
  dec_int "$(date '+%H%M')"
}

in_night_window() {
  s=$(dec_int "$(cfg_get NIGHT_START 2330)")
  e=$(dec_int "$(cfg_get NIGHT_END 0700)")
  now=$(hhmm)
  [ "$s" -eq "$e" ] && return 1
  if [ "$s" -gt "$e" ]; then
    [ "$now" -ge "$s" ] || [ "$now" -lt "$e" ]
  else
    [ "$now" -ge "$s" ] && [ "$now" -lt "$e" ]
  fi
}

# ---- 多机型识别与持久化（安装时写入 $RUNDIR/device.info，供 ctl.sh telemetry 与 App 同步显示）----
DEVICE_INFO=$RUNDIR/device.info

_trim_sp() {
  printf '%s' "$1" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

detect_device_name() {
  _dn=''
  for _dp in     ro.product.marketname     ro.product.odm.marketname     ro.product.vendor.marketname     ro.product.system.marketname     ro.vendor.oplus.market.name     ro.vivo.market.name; do
    _dn=$(_trim_sp "$(getprop "$_dp" 2>/dev/null)")
    [ -n "$_dn" ] && break
  done
  if [ -z "$_dn" ]; then
    _dm=$(_trim_sp "$(getprop ro.product.model 2>/dev/null)")
    _db=$(_trim_sp "$(getprop ro.product.brand 2>/dev/null)")
    if [ -n "$_dm" ] && [ -n "$_db" ]; then
      _dm_lo=$(printf '%s' "$_dm" | tr 'A-Z' 'a-z')
      _db_lo=$(printf '%s' "$_db" | tr 'A-Z' 'a-z')
      case "$_dm_lo" in
        "${_db_lo}"*) _dn=$_dm ;;
        *) _dn="$_db $_dm" ;;
      esac
    elif [ -n "$_dm" ]; then
      _dn=$_dm
    else
      _dn=$(_trim_sp "$(getprop ro.product.device 2>/dev/null)")
    fi
  fi
  [ -z "$_dn" ] && _dn='Unknown Device'
  printf '%s' "$_dn"
}

save_device_info() {
  mkdir -p "$RUNDIR" 2>/dev/null || return 1
  _sd_name=$(detect_device_name)
  _sd_code=$(_trim_sp "$(getprop ro.product.device 2>/dev/null)")
  [ -z "$_sd_code" ] && _sd_code=$(_trim_sp "$(getprop ro.product.vendor.device 2>/dev/null)")
  _sd_model=$(_trim_sp "$(getprop ro.product.model 2>/dev/null)")
  _sd_plat=$(_trim_sp "$(getprop ro.board.platform 2>/dev/null)")
  _sd_tmp="$DEVICE_INFO.tmp.$$"
  {
    printf 'DEVICE_NAME=%s\n' "$_sd_name"
    printf 'DEVICE_CODENAME=%s\n' "$_sd_code"
    printf 'DEVICE_MODEL=%s\n' "$_sd_model"
    printf 'DEVICE_PLATFORM=%s\n' "$_sd_plat"
  } > "$_sd_tmp" 2>/dev/null || { rm -f "$_sd_tmp" 2>/dev/null; return 1; }
  mv -f "$_sd_tmp" "$DEVICE_INFO" 2>/dev/null || { rm -f "$_sd_tmp" 2>/dev/null; return 1; }
  chmod 0644 "$DEVICE_INFO" 2>/dev/null
  return 0
}

read_device_field() {
  _rf_key=$1
  _rf_val=''
  if [ -r "$DEVICE_INFO" ]; then
    _rf_val=$(awk -F'=' -v k="$_rf_key" '$1==k {print substr($0, length(k)+2); exit}' "$DEVICE_INFO" 2>/dev/null | tr -d '\r\n')
  fi
  if [ -z "$_rf_val" ]; then
    case "$_rf_key" in
      DEVICE_NAME) _rf_val=$(detect_device_name) ;;
      DEVICE_CODENAME) _rf_val=$(_trim_sp "$(getprop ro.product.device 2>/dev/null)") ;;
      DEVICE_MODEL) _rf_val=$(_trim_sp "$(getprop ro.product.model 2>/dev/null)") ;;
      DEVICE_PLATFORM) _rf_val=$(_trim_sp "$(getprop ro.board.platform 2>/dev/null)") ;;
    esac
  fi
  printf '%s' "$_rf_val"
}
