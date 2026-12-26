#!/system/bin/sh
# ==========================================================
#  common.sh - 公共函数库（被 source，不直接执行）
#  优化：全程优先使用 shell 内建 read / case，大幅减少 fork 开销
# ==========================================================
: "${K70U_ROOT:=/data/adb/modules/k70u_smartgov}"
SMARTGOV_API_VERSION=2

RUNDIR=/data/adb/k70u_smartgov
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
[ -f "$CFG" ] || cp "$K70U_ROOT/config.cfg" "$CFG" 2>/dev/null
[ -f "$APPCFG" ] || printf '# K70U SmartGov 分应用档位配置 (包名=performance|balanced|powersave)\n' > "$APPCFG" 2>/dev/null

# 内建快速读首行（零 fork）
read1() {
  [ -r "$1" ] || return 1
  IFS= read -r _r1 < "$1" 2>/dev/null || [ -n "$_r1" ] || return 1
  _r1=${_r1%%$'\r'*}
  printf '%s' "$_r1"
}

# Config lock with owner PID. Never remove a live owner's lock; recover only
# when the recorded PID is gone, or an ownerless mkdir window is stale.
boot_id_get() {
  _bid=''
  if [ -r /proc/sys/kernel/random/boot_id ]; then
    IFS= read -r _bid < /proc/sys/kernel/random/boot_id 2>/dev/null || _bid=''
    _bid=${_bid%%$'\r'*}
  fi
  if [ -z "$_bid" ]; then
    _now=$(date +%s 2>/dev/null)
    _up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
    case "$_now:$_up" in
      *[!0-9:]*) _bid="fallback_0" ;;
      *) _bid="fallback_$(( (_now - _up) / 60 ))" ;;
    esac
  fi
  printf '%s' "$_bid"
}

_pid_is_shell() {
  _ps_pid=$1
  case "$_ps_pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$_ps_pid" 2>/dev/null || return 1
  [ -r "/proc/$_ps_pid/cmdline" ] || return 0
  tr '\0' ' ' < "/proc/$_ps_pid/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash)( |$)'
}

cleanup_stale_locks() {
  for _lk in "$RUNDIR/config.lock" "$RUNDIR/apply.lock"; do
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
      tr '\0' ' ' < "/proc/$_sp/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)' && _sp_alive=1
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
cfg_load() {
  [ -f "$CFG" ] || return 1
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line=${_line%%$'\r'*}
    case "$_line" in
      ''|'#'*) continue ;;
      *=*)
        _k=${_line%%=*}
        case "$_k" in
          *' '*|*'	'*) _k=$(printf '%s' "$_k" | tr -d ' \t') ;;
        esac
        case "$_k" in
          [A-Z]*)
            case "$_k" in
              *[!A-Z0-9_]*) continue ;;
            esac
            _v=${_line#*=}
            export "$_k=$_v"
            ;;
        esac
        ;;
    esac
  done < "$CFG"
  return 0
}
cfg_load

# v2.0.17：统一停用判定。管理器拨开关关模块只在模块目录生成 disable 文件
# （卸载待执行是 remove），旧版只认 ctl.sh disable 写的 $RUNDIR/disabled，
# 拨开关后守护照常运行、频率上限无人还原，软重启后残留焊死（2026-12-05 实测）。
# v2.2.2：区分停用原因（remove / bootloop_guard / user / manager / none）
module_disable_reason() {
  if [ -f "$K70U_ROOT/remove" ]; then
    printf 'remove'
  elif [ -f "$RUNDIR/guard.disabled" ]; then
    printf 'bootloop_guard'
  elif [ -f "$RUNDIR/user.disabled" ]; then
    printf 'user'
  elif [ -f "$K70U_ROOT/disable" ]; then
    printf 'manager'
  elif [ -f "$RUNDIR/disabled" ]; then
    printf 'user'
  else
    printf 'none'
  fi
}

module_disabled() {
  [ -f "$K70U_ROOT/remove" ] || [ -f "$RUNDIR/guard.disabled" ] ||   [ -f "$RUNDIR/user.disabled" ] || [ -f "$K70U_ROOT/disable" ] ||   [ -f "$RUNDIR/disabled" ]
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
    PROFILE|SCENE_ENABLE|NIGHT_ENABLE|NIGHT_START|NIGHT_END|LOW_BATTERY|CHARGE_PROFILE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|GAME_STICKY_S|GAME_PKGS|THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|BAL_PCT_BIG|BAL_PCT_MID|BAL_PCT_LITTLE|POW_PCT_BIG|POW_PCT_MID|POW_PCT_LITTLE|CPU_FLOOR_MHZ|PPM_LOCK|POWERSAVE_UP_RATE_US|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_REFRESH_HZ|PERF_LOCK_HZ|GAME_SF_LOCK|REFRESH_LOCK_SCOPE|CHG_THERMAL_GAME_C|REFRESH_ENABLE|REFRESH_POWERSAVE_HZ|ANIM_SCALE|SCAN_TWEAK|LOG_ENABLE|POLL_SCREEN_ON|POLL_SCREEN_OFF|CPUSET_SYSBG|REAPPLY_TICKS|GAME_SUSTAIN_ENABLE|GAME_SUSTAIN_BIG_PCT|GAME_SUSTAIN_MID_PCT|GAME_SUSTAIN_LITTLE_PCT|GAME_SUSTAIN_GPU_PCT|FENCE_BATT_MAX_C|GPU_CTRL|GPU_POWERSAVE_PCT|GPU_BALANCED_PCT|GPU_GAME_MAX_MHZ|MTK_GAME_TUNE|GAME_BATT_SUSTAIN_C|DEV_MODE|FAST_CHG_ENABLE|FAST_CHG_MAX_C|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE|ZRAM_SWAPPINESS|BYPASS_CHARGE|CHARGE_LIMIT_PCT|SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|KERNEL_TRACE_OFF) ;;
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
    SCENE_ENABLE|NIGHT_ENABLE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|PPM_LOCK|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_SF_LOCK|REFRESH_ENABLE|SCAN_TWEAK|LOG_ENABLE|GAME_SUSTAIN_ENABLE|GPU_CTRL|MTK_GAME_TUNE|DEV_MODE|FAST_CHG_ENABLE|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE)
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
    CHARGE_LIMIT_PCT)
      case "$v" in 0) ;; *) _cfg_int_range 80 95 || { log warn "充电上限必须为关闭(0)或 80-95: $k=$v"; return 1; } ;; esac ;;
    BYPASS_CHARGE|SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|KERNEL_TRACE_OFF)
      case "$v" in 0|1) ;; *) log warn "配置开关必须为 0/1: $k=$v"; return 1 ;; esac ;;
    THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|CHG_THERMAL_GAME_C|FENCE_BATT_MAX_C|GAME_BATT_SUSTAIN_C)
      _cfg_int_range 0 120 || { log warn "温度阈值必须在 0-120: $k=$v"; return 1; } ;;
    GAME_STICKY_S) _cfg_int_range 0 600 || { log warn "游戏粘滞秒数必须在 0-600: $k=$v"; return 1; } ;;
    REFRESH_LOCK_SCOPE)
      case "$v" in game|global) ;; *) log warn "REFRESH_LOCK_SCOPE 仅支持 game/global: $v"; return 1 ;; esac ;;
    PERF_LOCK_HZ|GAME_REFRESH_HZ|REFRESH_POWERSAVE_HZ) _cfg_int_range 0 240 || { log warn "刷新率必须在 0-240: $k=$v"; return 1; } ;;
    CPU_FLOOR_MHZ|GPU_GAME_MAX_MHZ) _cfg_int_range 0 5000 || { log warn "频率值必须在 0-5000MHz: $k=$v"; return 1; } ;;
    POLL_SCREEN_ON) _cfg_int_range 3 120 || { log warn "亮屏轮询间隔必须在 3-120 秒: $k=$v"; return 1; } ;;
    POLL_SCREEN_OFF) _cfg_int_range 10 600 || { log warn "息屏轮询间隔必须在 10-600 秒: $k=$v"; return 1; } ;;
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
      # v2.1.2：逗号分隔 Android 包名，禁止空段或非法包名
      case ",$v," in *,,*) log warn "游戏包名列表含空项: $k"; return 1 ;; esac
      # v2.1.6 完善：禁 glob 展开，防止输入含 * ? [ 时被通配成路径绕过校验（bug #4）
      _oldIFS=$IFS; IFS=','; set -f
      for _gp in $v; do
        if ! printf '%s' "$_gp" | grep -qE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_-]+)+$'; then
          IFS=$_oldIFS; set +f
          log warn "游戏包名格式无效: $_gp"
          return 1
        fi
      done
      IFS=$_oldIFS; set +f
      ;;
    CPUSET_SYSBG)
      # v2.1.2：校验 Linux cpuset 列表格式（如 0-6 或 0-3,4-6，且 0<=a<=b<=15）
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
    { printf '# K70U SmartGov config\n'; printf '%s=%s\n' "$k" "$v"; } > "$tmp" || { cleanup_cfg_lock; return 1; }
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
    printf '# K70U SmartGov config\n' > "$_tx_tmp" || { _tx_cleanup 0; return 1; }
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

# v2.0.12：我方写入记录（用于判断「当前值是否被他人压低」）
# key 形如 cpu.policy0；值存 kHz 整数
_mine_file() {
  _mk=$(printf '%s' "$1" | tr '/.' '__')
  printf '%s/mine.%s' "$RUNDIR" "$_mk"
}
mine_get() {
  _mf=$(_mine_file "$1")
  [ -f "$_mf" ] || return 1
  IFS= read -r _mv < "$_mf" 2>/dev/null || return 1
  _mv=${_mv%%$'\r'*}
  case "$_mv" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s' "$_mv"
}
mine_set() {
  _mf=$(_mine_file "$1")
  case "$2" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s\n' "$2" > "$_mf" 2>/dev/null
}
mine_del() {
  rm -f "$(_mine_file "$1")" 2>/dev/null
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

# ---------- 机型守卫 ----------
device_ok() {
  # v2.3.0：机型白名单只看设备/型号，不再把 ro.board.platform/ro.hardware 当机型，
  # 否则任意 MT6989 设备都会被误判为目标机型。
  hay="$(getprop ro.product.device 2>/dev/null) $(getprop ro.product.vendor.device 2>/dev/null) $(getprop ro.product.system.device 2>/dev/null) $(getprop ro.build.product 2>/dev/null) $(getprop ro.product.name 2>/dev/null) $(getprop ro.product.model 2>/dev/null)"
  case "$hay" in
    *[Rr][Oo][Tt][Hh][Kk][Oo]*|*2407[Ff][Rr][Kk]8[Ee][Cc]*|*[Kk]70*[Uu][Ll][Tt][Rr][Aa]*|*14[Tt]*[Pp][Rr][Oo]*) return 0 ;;
  esac
  return 1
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
    /sys/class/thermal/*) return 0 ;;
    /sys/class/devfreq/*) return 0 ;;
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
  awk -F'|' -v p="$1" '$1==p {sub(/^[^|]*\|/, ""); printf "%s", $0; exit}' "$BAK" 2>/dev/null
}

node_backup() {
  _bn=$1
  [ -f "$_bn" ] || return 1
  _w_is_writeonly "$_bn" && return 0
  if [ -f "$BAK" ] && awk -F'|' -v k="$_bn" '$1 == k { f=1; exit } END { exit !f }' "$BAK" 2>/dev/null; then
    return 0
  fi
  IFS= read -r _bv < "$_bn" 2>/dev/null || return 0
  _bv=${_bv%%$'\r'*}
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
    awk -F'|' -v p="$_fn" -v nv="$_fv" 'BEGIN{OFS="|"} $1==p{$2=nv} {print}' "$BAK" > "$BAK.tmp" 2>/dev/null \
      && mv -f "$BAK.tmp" "$BAK" 2>/dev/null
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
w() {
  _wn=$1
  shift
  _wv="$*"
  _W_STATUS='failed'
  _W_GOT=''
  node_allowed "$_wn" || { log warn "拒绝写入白名单外节点: $_wn"; return 1; }
  [ -f "$_wn" ] || return 1
  if [ -r "$_wn" ] && ! _w_is_writeonly "$_wn"; then
    IFS= read -r _wcur < "$_wn" 2>/dev/null || _wcur=''
    _wcur=${_wcur%%$'\r'*}
    if _w_norm_eq "$_wcur" "$_wv"; then
      _W_STATUS='ok'; _W_GOT=$_wcur
      return 0
    fi
  fi
  node_backup "$_wn"
  if ! printf '%s\n' "$_wv" > "$_wn" 2>/dev/null; then
    _W_STATUS='failed'
    _w_record_warn "write_fail" "$_wn" "$_wv"
    log warn "节点写入失败: $_wn <- $_wv"
    return 1
  fi
  if [ -r "$_wn" ] && ! _w_is_writeonly "$_wn"; then
    IFS= read -r _wgot < "$_wn" 2>/dev/null || _wgot=''
    _wgot=${_wgot%%$'\r'*}
    _W_GOT=$_wgot
    if _w_norm_eq "$_wgot" "$_wv"; then
      _W_STATUS='ok'
      log set "$_wn = $_wv"
      return 0
    else
      _W_STATUS='clamped'
      _w_record_warn "clamped" "$_wn" "want=$_wv,got=${_wgot:-empty}"
      log warn "节点写入被系统调整/钳位: $_wn 期望=$_wv 实读=${_wgot:-空}"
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
  IFS= read -r _rcur < "$_rn" 2>/dev/null || _rcur=''
  _rcur=${_rcur%%$'\r'*}
  [ "$_rcur" = "$_rorig" ] && return 0
  printf '%s\n' "$_rorig" > "$_rn" 2>/dev/null || return 1
  log restore "$_rn = $_rorig"
  return 0
}

# ---------- Android settings（写前备份）----------
# 快速 settings 封装：优先走原生 Binder 的 cmd settings（~30ms），避免 /system/bin/settings 每次起 Java VM（~1.5s）
fast_settings() {
  if command -v cmd >/dev/null 2>&1; then
    if cmd settings "$@" 2>/dev/null; then
      return 0
    fi
  fi
  settings "$@"
}

# v2.2.5：精确探测 Android settings 状态，区分 missing / empty / null_str / val，并检测服务不可用
_SP_STATE=''
_SP_VAL=''
settings_probe_key() {
  _sp_ns=$1; _sp_k=$2
  _SP_STATE=''; _SP_VAL=''
  _sp_out=$(fast_settings get "$_sp_ns" "$_sp_k" 2>&1) || return 1
  _sp_out=$(printf '%s' "$_sp_out" | head -n 1 | tr -d '\r')
  case "$_sp_out" in
    *"Can't find service"*|*"Failure calling service"*|*"Error:"*|*"Exception"*) return 1 ;;
  esac
  if [ "$_sp_out" = "null" ]; then
    _sp_lst=$(fast_settings list "$_sp_ns" 2>/dev/null)
    if printf '%s\n' "$_sp_lst" | grep -Fqx "${_sp_k}=null" 2>/dev/null; then
      _SP_STATE='null_str'; _SP_VAL='null'
    else
      _SP_STATE='missing'; _SP_VAL=''
    fi
  elif [ -z "$_sp_out" ]; then
    _SP_STATE='empty'; _SP_VAL=''
  else
    _SP_STATE='val'; _SP_VAL=$_sp_out
  fi
  return 0
}

_settings_val_match() {
  # $1=actual_state $2=actual_val $3=expect_state $4=expect_val
  if [ "$3" = "missing" ]; then
    [ "$1" = "missing" ] && return 0
    return 1
  fi
  if [ "$3" = "empty" ]; then
    [ "$1" = "empty" ] && return 0
    return 1
  fi
  if [ "$3" = "null_str" ]; then
    [ "$1" = "null_str" ] && return 0
    return 1
  fi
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
settings_bak_record() {
  _sbr_ns=$1; _sbr_k=$2; _sbr_w=$3
  _sbr_key="${_sbr_ns}:${_sbr_k}"
  _sbr_prev=''
  [ -f "$SBAK" ] && _sbr_prev=$(awk -F'|' -v p="$_sbr_key" '$1==p {l=$0} END {printf "%s", l}' "$SBAK" 2>/dev/null)
  # v2.3.1：系统省电模式强制 60 期间，禁止把 60 首次记成「用户原值」（防脏备份）。
  # 已有备份仍允许更新 written 归属列，保持原值不动。
  if [ -z "$_sbr_prev" ] && is_refresh_settings_key "$_sbr_key" && sys_saver_on; then
    log warn "系统省电模式中，跳过刷新率键备份与写入: $_sbr_key"
    return 1
  fi
  if [ -n "$_sbr_prev" ]; then
    _sbr_rest=${_sbr_prev#*|}
    case "$_sbr_rest" in
      *'|'*'|'*)
        _sbr_ost=${_sbr_rest%%|*}
        _sbr_r2=${_sbr_rest#*|}
        _sbr_oval=${_sbr_r2%%|*}
        ;;
      *)
        # 兼容旧版 2 列格式 key|orig
        if [ "$_sbr_rest" = "null" ] || [ -z "$_sbr_rest" ]; then
          _sbr_ost='missing'; _sbr_oval=''
        else
          _sbr_ost='val'; _sbr_oval=$_sbr_rest
        fi
        ;;
    esac
  else
    settings_probe_key "$_sbr_ns" "$_sbr_k" || return 1
    _sbr_ost=$_SP_STATE
    _sbr_oval=$_SP_VAL
  fi
  _sbr_tmp="$SBAK.tmp.$$"
  if [ -f "$SBAK" ]; then
    awk -F'|' -v p="$_sbr_key" '$1!=p' "$SBAK" > "$_sbr_tmp" 2>/dev/null || return 1
  else
    : > "$_sbr_tmp" 2>/dev/null || return 1
  fi
  printf '%s|%s|%s|%s\n' "$_sbr_key" "$_sbr_ost" "$_sbr_oval" "$_sbr_w" >> "$_sbr_tmp" 2>/dev/null || { rm -f "$_sbr_tmp" 2>/dev/null; return 1; }
  mv -f "$_sbr_tmp" "$SBAK" 2>/dev/null || { rm -f "$_sbr_tmp" 2>/dev/null; return 1; }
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

setg() {
  ns=$1
  k=$2
  v=$3
  key="$ns:$k"
  settings_probe_key "$ns" "$k" || { log warn "settings 服务不可用，跳过写入 $key"; return 1; }
  if _settings_val_match "$_SP_STATE" "$_SP_VAL" "val" "$v"; then
    return 0
  fi
  settings_bak_record "$ns" "$k" "$v" || return 1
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

# ---- v2.3.1：系统省电模式感知 ----
# 系统省电模式（HyperOS/MIUI/AOSP）会把刷新率强制成 60；此期间模块写入刷新率键
# 会把 60 脏值备份成「用户原值」，省电退出后还原把 60 焊死（回不去高刷）。
# 规则：省电期间对刷新率键不备份、不写入、不还原；退出沿按省电前快照自动恢复。
sys_saver_on() {
  _sv=$(fast_settings get global low_power 2>/dev/null | head -n 1 | tr -d '\r')
  case "$_sv" in 1|true|on) return 0 ;; esac
  for _svp in sys.power_save persist.sys.power_save sys.power_super_save persist.sys.power_super_save; do
    case "$(getprop "$_svp" 2>/dev/null)" in 1|true|on) return 0 ;; esac
  done
  return 1
}

is_refresh_settings_key() {
  case "$1" in
    system:peak_refresh_rate|system:min_refresh_rate|secure:user_refresh_rate|secure:miui_refresh_rate) return 0 ;;
  esac
  return 1
}

# v2.2.5：按 settings.bak 逐项精确还原并回读核对；仅恢复仍由模块持有的值；失败保留快照不删除
restore_setting_key() {
  _ns=$1; _k=$2; _key="${_ns}:${_k}"
  [ -f "$SBAK" ] || return 0
  _line=$(awk -F'|' -v p="$_key" '$1==p {l=$0} END {printf "%s", l}' "$SBAK" 2>/dev/null)
  [ -n "$_line" ] || return 0
  _rest=${_line#*|}
  _has_w=0; _wval=''
  case "$_rest" in
    *'|'*'|'*)
      _ost=${_rest%%|*}
      _r2=${_rest#*|}
      _oval=${_r2%%|*}
      _wval=${_r2#*|}
      _has_w=1
      ;;
    *)
      if [ "$_rest" = "null" ] || [ -z "$_rest" ]; then
        _ost='missing'; _oval=''
      else
        _ost='val'; _oval=$_rest
      fi
      ;;
  esac
  if ! settings_probe_key "$_ns" "$_k"; then
    log warn "settings 服务不可用，暂缓还原 $_key（保留快照）"
    return 1
  fi
  # v2.3.1：系统省电模式期间暂缓还原刷新率键（省电正强制 60，此刻还原=交脏值/打架）
  if is_refresh_settings_key "$_key" && sys_saver_on; then
    log warn "系统省电模式中，暂缓还原 $_key（保留快照）"
    return 1
  fi
  # 已处于原始状态：无需重复写入，直接清理该键快照
  if _settings_val_match "$_SP_STATE" "$_SP_VAL" "$_ost" "$_oval"; then
    _settings_bak_remove "$_key"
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
      _settings_bak_remove "$_key"
      return 0
    fi
  fi
  case "$_ost" in
    missing)
      fast_settings delete "$_ns" "$_k" >/dev/null 2>&1 || { log warn "settings 删除失败: $_key（保留快照）"; return 1; }
      ;;
    empty)
      fast_settings put "$_ns" "$_k" "" >/dev/null 2>&1 || { log warn "settings 还原空值失败: $_key（保留快照）"; return 1; }
      ;;
    null_str)
      fast_settings put "$_ns" "$_k" "null" >/dev/null 2>&1 || { log warn "settings 还原 null 字符串失败: $_key（保留快照）"; return 1; }
      ;;
    *)
      fast_settings put "$_ns" "$_k" "$_oval" >/dev/null 2>&1 || { log warn "settings 还原失败: $_key=$_oval（保留快照）"; return 1; }
      ;;
  esac
  if settings_probe_key "$_ns" "$_k" && _settings_val_match "$_SP_STATE" "$_SP_VAL" "$_ost" "$_oval"; then
    _settings_bak_remove "$_key"
    log restore "settings $_key -> ${_ost}:${_oval}"
    return 0
  fi
  log warn "settings 还原回读不符: $_key 期望=${_ost}:${_oval} 实读=${_SP_STATE}:${_SP_VAL}（保留快照）"
  return 1
}

# ---- v2.3.1：系统省电模式切换沿监控（防 60 焊死 + 退出自动恢复） ----
SAVER_MARK=$RUNDIR/saver.on
SAVER_SNAP=$RUNDIR/refresh.pre_saver

_saver_snap_key() {
  # $1=ns:key；写入快照行 ns:key=value（value 为 - 表示当时键缺失）
  _ssk_k=$1
  _ssk_ns=${_ssk_k%%:*}; _ssk_key=${_ssk_k#*:}
  if settings_probe_key "$_ssk_ns" "$_ssk_key" 2>/dev/null; then
    case "$_SP_STATE" in
      missing|empty) _ssk_v='-' ;;
      *) _ssk_v=$_SP_VAL ;;
    esac
  else
    _ssk_v='-'
  fi
  printf '%s=%s\n' "$_ssk_k" "$_ssk_v"
}

# 省电关闭期间滚动记录「真实用户刷新率」；卡在 60 的值不入快照（避免把卡死值当原值）
saver_snapshot_refresh() {
  _ssr_now=$(_saver_snap_key secure:user_refresh_rate)
  _ssr_now="$_ssr_now
$(_saver_snap_key secure:miui_refresh_rate)
$(_saver_snap_key system:peak_refresh_rate)
$(_saver_snap_key system:min_refresh_rate)"
  # 四键全是 60/缺失视作可疑（疑似卡死或省电残留），保留旧快照不覆盖
  _ssr_high=0
  for _ssr_l in $_ssr_now; do
    case "$_ssr_l" in
      *=*)
        case "${_ssr_l#*=}" in
          60|60.0|-|'') ;;
          *) _ssr_high=1 ;;
        esac
        ;;
    esac
  done
  [ "$_ssr_high" = "1" ] || return 0
  printf '%s\n' "$_ssr_now" > "$SAVER_SNAP" 2>/dev/null || true
}

# 省电退出沿：若仍卡在 60，按省电前快照恢复（或回退 GAME_REFRESH_HZ），并清理脏备份
saver_recover_refresh() {
  _sr_cur=$(fast_settings get secure user_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r')
  _sr_cur=${_sr_cur%%.*}
  _sr_peak=$(fast_settings get system peak_refresh_rate 2>/dev/null | head -n 1 | tr -d '\r')
  _sr_peak=${_sr_peak%%.*}
  # 仅当「user=60 且 peak<=60」的省电强制特征才介入；用户主动 60（peak 仍 120）不打扰
  [ "$_sr_cur" = "60" ] || { rm -f "$SAVER_SNAP" 2>/dev/null; return 0; }
  case "$_sr_peak" in 60|60.0|-|'') ;; *) rm -f "$SAVER_SNAP" 2>/dev/null; return 0 ;; esac

  _sr_src=''
  [ -f "$SAVER_SNAP" ] && _sr_src=$(cat "$SAVER_SNAP" 2>/dev/null)
  if [ -z "$_sr_src" ]; then
    _sr_hz=$(num "$(cfg_get GAME_REFRESH_HZ 120)")
    [ "$_sr_hz" -ge 60 ] && [ "$_sr_hz" -le 165 ] || _sr_hz=120
    _sr_src="secure:user_refresh_rate=$_sr_hz
secure:miui_refresh_rate=$_sr_hz
system:peak_refresh_rate=$_sr_hz
system:min_refresh_rate=-"
    log warn "无省电前快照，按 GAME_REFRESH_HZ=$_sr_hz 恢复卡死的 60Hz"
  else
    log set "系统省电退出，按省电前快照恢复刷新率"
  fi

  printf '%s\n' "$_sr_src" | while IFS= read -r _sr_line; do
    case "$_sr_line" in
      *=*)
        _sr_k=${_sr_line%%=*}; _sr_v=${_sr_line#*=}
        _sr_ns=${_sr_k%%:*}; _sr_key=${_sr_k#*:}
        # 清掉该键全部备份（含省电期记下的脏 orig），防止后续还原再写 60
        _settings_bak_remove "$_sr_k" 2>/dev/null
        if [ "$_sr_v" = "-" ]; then
          fast_settings delete "$_sr_ns" "$_sr_key" >/dev/null 2>&1 || true
        else
          fast_settings put "$_sr_ns" "$_sr_key" "$_sr_v" >/dev/null 2>&1 || true
        fi
        ;;
    esac
  done
  # 释放可能残留的 SF 1035 模式锁（曾把屏幕钉在 60Hz 模式）
  if [ -f "$RUNDIR/sf.locked" ]; then
    service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 || true
    rm -f "$RUNDIR/sf.locked" 2>/dev/null
  fi
  rm -f "$SAVER_SNAP" "$SAVER_MARK" 2>/dev/null
  return 0
}

# 每 tick 调用：跟踪系统省电模式 on/off 沿
saver_watch() {
  if sys_saver_on; then
    if [ ! -f "$SAVER_MARK" ]; then
      printf '1\n' > "$SAVER_MARK" 2>/dev/null
      log info "系统省电模式开启：暂停刷新率写入/备份，让位不硬顶"
      # 释放 SF 模式锁（省电期与系统强制 60 打架没意义）；settings 还原暂缓由守卫处理
      if [ -f "$RUNDIR/sf.locked" ]; then
        service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1 || true
        rm -f "$RUNDIR/sf.locked" 2>/dev/null
      fi
    fi
  else
    if [ -f "$SAVER_MARK" ]; then
      rm -f "$SAVER_MARK" 2>/dev/null
      saver_recover_refresh
    else
      saver_snapshot_refresh
    fi
  fi
}

# v2.2.5：Joyose AppOps 精确读取与归属还原（绝不盲目写 allow 覆盖用户原设置）
JOYOSE_BAK=$RUNDIR/joyose.bak
joyose_pkg_exists() {
  cmd package path com.xiaomi.joyose >/dev/null 2>&1 && return 0
  pm path com.xiaomi.joyose >/dev/null 2>&1 && return 0
  return 1
}
joyose_op_get() {
  _jog_op=$1
  joyose_pkg_exists || return 2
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
    # 无原值备份（旧版升级残留）时不猜测原值，仅提示并移除旧标记
    log warn "joyose 缺少原值备份，为避免覆盖用户原设置未盲写 allow"
    rm -f "$RUNDIR/joyose.suppressed" 2>/dev/null
  fi
  return "$_jr_fail"
}

restore_settings() {
  _rs_fail=0
  if [ -f "$SBAK" ]; then
    _rs_keys=$(awk -F'|' '$1!="" {print $1}' "$SBAK" 2>/dev/null | sort -u)
    for _rsk in $_rs_keys; do
      _rns=${_rsk%%:*}
      _rk=${_rsk#*:}
      restore_setting_key "$_rns" "$_rk" || _rs_fail=1
    done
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

restore_all() {
  # v2.3.0-fix：修复 CPU 释放后无归属死锁、GPU/只写节点误落通用分支盲写、逐行保留失败快照与精准失败摘要
  _restore_pending=0
  _RESTORE_FAIL_SUMMARY=''
  # 清理恒温充电 / 旁路供电 / DDR / 内核降噪 / 联动状态标记（节点与设置原值由下方 $BAK/$SBAK 自动还原）
  rm -f "$RUNDIR/fast_chg.active" "$RUNDIR/bypass_chg.active" "$RUNDIR/ddr_floor.active" "$RUNDIR/ktrace.applied" "$RUNDIR/hyperos_link.active" "$RUNDIR/last_apply.ok" 2>/dev/null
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
  ppm_restore
  for _idx in 0 1 2; do
    _left=$(mine_get "ppm.$_idx" 2>/dev/null) || _left=''
    if [ -n "$_left" ]; then
      _restore_add_fail "PPM(cluster$_idx)"
      _restore_pending=1
    fi
  done
  if [ -f "$RUNDIR/gpu.state" ] && [ -f "$K70U_ROOT/bin/gpu.sh" ]; then
    # v2.1.6 完善：恢复/卸载走 gpu.sh restore（归属让位释放），不走手动 release 的
    # 全量强制清理——他方改写过的 GPU 节点一律保留，绝不顶穿。
    if ! sh "$K70U_ROOT/bin/gpu.sh" restore >/dev/null 2>&1; then
      _restore_add_fail "GPU上限"
      _restore_pending=1
    fi
  fi
  if [ -f "$BAK" ]; then
    _bak_keep="$BAK.keep.$$"
    : > "$_bak_keep" 2>/dev/null
    while IFS='|' read -r n v; do
      [ -n "$n" ] && [ -f "$n" ] || continue
      case "$n" in
        /proc/ppm/policy/hard_userlimit_*|/proc/gpufreqv2/*|/proc/gpufreq/*)
          # 已由 ppm_restore / gpu.sh restore 专门处理，绝不把只写/调试节点当作普通节点写回
          continue
          ;;
        /sys/module/ged/parameters/gpu_cust_upbound_freq|/sys/class/devfreq/*/max_freq)
          # 已由 gpu.sh restore 按归属处理；若 gpu.state 仍在（如让位给原厂温控），保留原值供后续使用但不报失败
          if [ -f "$RUNDIR/gpu.state" ]; then
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
          fi
          continue
          ;;
        */input_suspend)
          # 充电节点永远还原为「允许充电」，绝不能把备份里的 1（断充）写回去
          printf '0\n' > "$n" 2>/dev/null
          ;;
        */charging_enabled|*/en_power_path)
          printf '1\n' > "$n" 2>/dev/null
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
          _ccur=${_ccur%%$'\r'*}
          if [ -z "$_ccur" ]; then
            warn_always "CPU 还原暂缓: $_pol_id 当前值不可读，保留恢复记录"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "CPU($_pol_id)"
            _restore_pending=1
            continue
          fi
          if [ "$_ccur" != "$_cmine" ]; then
            warn_always "CPU 还原让位: $_pol_id 当前值($_ccur)与本模块记录($_cmine)不一致，保留当前限制"
            mine_del "cpu.$_pol_id"
            continue
          fi
          # v2.3.0：还原必须写回模块首次写入前的原值，而不是硬件满血。
          # 仅当快照无效时，才用可读的硬件满血兜底；快照高于 hwmax 时按 hwmax 截断。
          _target=$v
          _hwf="${_pol_dir}/cpuinfo_max_freq"
          _hwv=''
          [ -r "$_hwf" ] && IFS= read -r _hwv < "$_hwf" 2>/dev/null
          _hwv=${_hwv%%$'\r'*}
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
            mine_del "cpu.$_pol_id"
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
          _cafter=${_cafter%%$'\r'*}
          if [ "$_cafter" != "$_target" ]; then
            warn_always "CPU 还原回读不符: $_pol_id 期望 $_target 实读 ${_cafter:-空}"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "CPU($_pol_id)"
            _restore_pending=1
          else
            mine_del "cpu.$_pol_id"
          fi
          ;;
        /proc/sys/vm/swappiness)
          if [ "$_zram_restored" != "1" ]; then
            _swcur=''
            [ -r "$n" ] && IFS= read -r _swcur < "$n" 2>/dev/null
            _swcur=${_swcur%%$'\r'*}
            if [ -n "$_swcur" ] && _w_norm_eq "$_swcur" "$v"; then
              continue
            fi
            if ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
              warn_always "节点还原写入失败: $n，保留恢复记录"
              printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
              _restore_add_fail "swappiness"
              _restore_pending=1
            fi
          fi
          ;;
        *)
          _w_is_writeonly "$n" && continue
          if [ -r "$n" ]; then
            IFS= read -r _gcur < "$n" 2>/dev/null || _gcur=''
            _gcur=${_gcur%%$'\r'*}
            if [ -n "$_gcur" ] && _w_norm_eq "$_gcur" "$v"; then
              continue
            fi
          fi
          if [ ! -w "$n" ]; then
            warn_always "节点不可写跳过还原: $n"
            continue
          fi
          if ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
            warn_always "节点还原写入失败: $n，保留恢复记录"
            printf '%s|%s\n' "$n" "$v" >> "$_bak_keep" 2>/dev/null
            _restore_add_fail "${n##*/}"
            _restore_pending=1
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
  # 仅清理已完成恢复的 CPU 记录；失败时保留快照与归属记录供后续重试。
  if [ "$_restore_pending" -eq 0 ]; then
    for _mf in "$RUNDIR"/mine.*; do
      [ -f "$_mf" ] || continue
      case "${_mf##*/}" in mine.ppm_*|mine.gpu_*) continue ;; esac
      rm -f "$_mf" 2>/dev/null
    done
  fi
  rm -f "$RUNDIR/bypass.state" "$RUNDIR/nodes.state" 2>/dev/null
  if ! restore_settings; then
    _restore_add_fail "系统设置"
    _restore_pending=1
  fi
  if [ "$_restore_pending" -ne 0 ]; then
    warn_always "恢复未完成(${_RESTORE_FAIL_SUMMARY:-未知项})：仍有节点写入或回读失败；已保留可重试记录"
    return 1
  fi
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
      printf '%s' "${v%%$'\r'*}"
      return 0
    fi
  done
  printf '100'
}

battery_status() {
  for f in /sys/class/power_supply/battery/status /sys/class/power_supply/bms/status; do
    if [ -r "$f" ] && IFS= read -r v < "$f" 2>/dev/null; then
      printf '%s' "${v%%$'\r'*}"
      return 0
    fi
  done
  printf 'Unknown'
}

batt_temp_c() {
  for f in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
    [ -r "$f" ] || continue
    IFS= read -r t < "$f" 2>/dev/null || continue
    t=${t%%$'\r'*}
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
    t=${t%%$'\r'*}
    case "$t" in ''|-|*[!0-9-]*|?*-*) continue ;; esac
    [ "$t" -gt 100 ] && t=$((t / 10))
    [ "$t" -ge 0 ] && [ "$t" -le 150 ] && return 0
  done
  return 1
}

batt_power_mw() {
  u=0; i=0
  for f in /sys/class/power_supply/battery/voltage_now /sys/class/power_supply/bms/voltage_now; do
    [ -r "$f" ] && IFS= read -r u < "$f" 2>/dev/null && break
  done
  for f in /sys/class/power_supply/battery/current_now /sys/class/power_supply/bms/current_now; do
    [ -r "$f" ] && IFS= read -r i < "$f" 2>/dev/null && break
  done
  u=${u%%$'\r'*}; i=${i%%$'\r'*}
  case "$u" in ''|*[!0-9-]*) u=0 ;; esac
  case "$i" in ''|*[!0-9-]*) i=0 ;; esac
  [ "$u" -gt 10000 ] && u=$((u / 1000))
  [ "$i" -lt 0 ] && i=$((-i))
  [ "$i" -gt 10000 ] && i=$((i / 1000))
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
  _pl=${_pl%%$'\r'*}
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

# 按 cluster 首次写入前记录该簇原始值（不覆盖已有记录）
# v2.1.6 完善（bug #2/#3）：
#   - 有归属记录+无快照 = 不一致状态（异常残留），当前值可能正是我方旧锁值，
#     绝不能当原值快照（防止恢复目标被污染），拒绝记账；
#   - 无归属记录+快照过期 = 写入失败后被系统/他方改写，按当前值重建快照，
#     避免旧快照死锁（永远 return 1 → PPM 二道锁静默失效）。
ppm_backup_cluster() {
  _pbc_idx=$1
  case "$_pbc_idx" in ''|*[!0-9]*) return 1 ;; esac
  [ -f "$PPM_MAX" ] || return 1
  _pbc_mine=$(mine_get "ppm.$_pbc_idx" 2>/dev/null) || _pbc_mine=''
  if _pbc_saved=$(ppm_saved_get "$_pbc_idx" 2>/dev/null); then
    # 有归属记录：快照沿用（我方写入前的原值已存档，绝不能被当前值覆盖）。
    [ -n "$_pbc_mine" ] && return 0
    # 无归属记录：我方从未写入（或已完整回滚），当前值才是真实原值。
    _pbc_cur=$(ppm_read_max "$_pbc_idx" 2>/dev/null) || return 1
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
  _pbc_cur=$(ppm_read_max "$_pbc_idx" 2>/dev/null) || return 1
  mkdir -p "$RUNDIR" 2>/dev/null || return 1
  printf '%s %s\n' "$_pbc_idx" "$_pbc_cur" >> "$RUNDIR/ppm.saved" 2>/dev/null || return 1
  _pbc_saved=$(ppm_saved_get "$_pbc_idx" 2>/dev/null) || return 1
  [ "$_pbc_saved" = "$_pbc_cur" ] || return 1
  return 0
}

ppm_backup() {
  [ -f "$PPM_MAX" ] || return 0
  for _pbi in 0 1 2; do
    ppm_backup_cluster "$_pbi"
  done
}

# v2.1.5：PPM 写入前严格确认归属，且必须具备可验证的原始快照。
# 返回值：0=写入并回读确认；1=节点/快照/写入验证失败；2=原厂状态变化或限制优先，主动让位。
ppm_set_max() {
  _psm_idx=$1
  _psm_tgt=$2
  case "$_psm_idx" in ''|*[!0-9]*) return 1 ;; esac
  case "$_psm_tgt" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_psm_tgt" -gt 0 ] 2>/dev/null || return 1
  [ -f "$PPM_MAX" ] || return 1

  _psm_mine=$(mine_get "ppm.$_psm_idx" 2>/dev/null) || _psm_mine=''
  _psm_cur=$(ppm_read_max "$_psm_idx" 2>/dev/null) || _psm_cur=''

  # 已有我方记录时，无论当前值高于还是低于新目标，都必须严格相等；
  # 任何不一致都视为系统/其他控制器已接管，绝不覆盖。
  if [ -n "$_psm_mine" ]; then
    if [ -z "$_psm_cur" ] || [ "$_psm_cur" != "$_psm_mine" ]; then
      warn_always "PPM 让位: cluster $_psm_idx 当前值(${_psm_cur:-不可读})与我方上次记录($_psm_mine)不一致，保留当前状态"
      return 2
    fi
  else
    # 首次写入时，当前限制若比目标更严格则让位；不可读则失败关闭。
    if [ -z "$_psm_cur" ]; then
      warn_always "PPM 跳过: cluster $_psm_idx 当前值不可读，无法确认原厂限制"
      return 1
    fi
    case "$_psm_cur" in
      -1) ;;
      ''|*[!0-9]*) return 1 ;;
      *)
        if [ "$_psm_cur" -gt 0 ] && [ "$_psm_cur" -lt "$_psm_tgt" ]; then
          warn_always "PPM 让位: cluster $_psm_idx 当前 $((_psm_cur / 1000))MHz 低于目标 $((_psm_tgt / 1000))MHz，保持原厂限制"
          return 2
        fi
        ;;
    esac
  fi

  ppm_backup_cluster "$_psm_idx" || {
    warn_always "PPM 跳过: cluster $_psm_idx 原始状态快照失败"
    return 1
  }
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
ppm_restore_max() {
  _prm_idx=$1
  case "$_prm_idx" in ''|*[!0-9]*) return 1 ;; esac
  _prm_mine=$(mine_get "ppm.$_prm_idx" 2>/dev/null) || _prm_mine=''
  [ -n "$_prm_mine" ] || return 0
  [ -f "$PPM_MAX" ] || {
    warn_always "PPM 恢复暂缓: cluster $_prm_idx 节点不存在，保留恢复记录"
    return 1
  }
  _prm_cur=$(ppm_read_max "$_prm_idx" 2>/dev/null) || _prm_cur=''
  if [ -z "$_prm_cur" ] || [ "$_prm_cur" != "$_prm_mine" ]; then
    warn_always "PPM 恢复让位: cluster $_prm_idx 当前(${_prm_cur:-不可读})与我方记录($_prm_mine)不一致，保留当前状态"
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
  # 逐簇恢复；仅当所有归属记录均已处理后才删除快照。
  for _idx in 0 1 2; do
    ppm_restore_max "$_idx"
  done
  _ppm_pending=0
  for _idx in 0 1 2; do
    _ppm_left=$(mine_get "ppm.$_idx" 2>/dev/null) || _ppm_left=''
    [ -n "$_ppm_left" ] && _ppm_pending=1
  done
  [ "$_ppm_pending" -eq 0 ] && rm -f "$RUNDIR/ppm.saved" 2>/dev/null
}

# ===== 冲突检测：安装时查其他限频/调度模块 =====
check_conflicts() {
  for d in /data/adb/modules/*/ /data/adb/modules_update/*/; do
    [ -f "$d/module.prop" ] || continue
    id=$(grep -m1 '^id=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
    case "$id" in
      k70u_smartgov|soc_freqcap) continue ;;
      *freq*|*cap*|*governor*|*sched*|*thermal*|*power*|*scene*|*fpsgo*|k70u_unified)
        [ -f "$d/disable" ] || [ -f "$d/remove" ] && continue
        printf '%s' "$id"
        return 0
        ;;
    esac
  done
  return 1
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
    b=${b%%$'\r'*}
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
    b=${b%%$'\r'*}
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
  case "$1" in
    *[Cc][Pp][Uu]*|*[Ss][Oo][Cc]*|*[Aa][Pp]_[Tt][Hh][Ee][Rr][Mm]*|*[Aa][Pp]-[Tt][Jj]*|*[Gg][Pp][Uu]*|*[Xx][Pp][Uu]*|*[Mm][Tt][Kk][Tt][Ss][Aa][Pp]*) return 0 ;;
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
    t=${t%%$'\r'*}
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 1000 ] && t=$((t / 1000))
    [ "$t" -lt 0 ] && continue
    [ "$t" -gt 150 ] && continue
    [ "$t" -gt "$_tr_am" ] && _tr_am=$t
    ty=''
    [ -r "$z/type" ] && IFS= read -r ty < "$z/type" 2>/dev/null || ty=''
    ty=${ty%%$'\r'*}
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
