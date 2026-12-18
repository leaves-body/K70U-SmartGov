#!/system/bin/sh
# ==========================================================
#  common.sh - 公共函数库（被 source，不直接执行）
#  优化：全程优先使用 shell 内建 read / case，大幅减少 fork 开销
# ==========================================================
: "${K70U_ROOT:=/data/adb/modules/k70u_smartgov}"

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
    _sp=$(head -n 1 "$PIDF" 2>/dev/null | tr -cd '0-9')
    _sp_alive=0
    if [ -n "$_sp" ] && kill -0 "$_sp" 2>/dev/null && [ -r "/proc/$_sp/cmdline" ]; then
      tr '\0' ' ' < "/proc/$_sp/cmdline" 2>/dev/null | grep -Eq '(^|/)(sh|mksh|bash|ash) .*scened\.sh( |$)' && _sp_alive=1
    fi
    if [ "$_sp_alive" = "0" ]; then
      rm -f "$PIDF" 2>/dev/null
      rmdir "$RUNDIR/scened.lock" 2>/dev/null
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
    PROFILE|SCENE_ENABLE|NIGHT_ENABLE|NIGHT_START|NIGHT_END|LOW_BATTERY|CHARGE_PROFILE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|GAME_STICKY_S|GAME_PKGS|THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|BAL_PCT_BIG|BAL_PCT_MID|BAL_PCT_LITTLE|POW_PCT_BIG|POW_PCT_MID|POW_PCT_LITTLE|CPU_FLOOR_MHZ|PPM_LOCK|POWERSAVE_UP_RATE_US|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_REFRESH_HZ|PERF_LOCK_HZ|GAME_SF_LOCK|CHG_THERMAL_GAME_C|REFRESH_ENABLE|REFRESH_POWERSAVE_HZ|ANIM_SCALE|SCAN_TWEAK|LOG_ENABLE|POLL_SCREEN_ON|POLL_SCREEN_OFF|CPUSET_SYSBG|REAPPLY_TICKS|GAME_SUSTAIN_ENABLE|GAME_SUSTAIN_BIG_PCT|GAME_SUSTAIN_MID_PCT|GAME_SUSTAIN_LITTLE_PCT|GAME_SUSTAIN_GPU_PCT|FENCE_BATT_MAX_C|GPU_CTRL|GPU_POWERSAVE_PCT|GPU_BALANCED_PCT|GPU_GAME_MAX_MHZ|MTK_GAME_TUNE|GAME_BATT_SUSTAIN_C|DEV_MODE|FAST_CHG_ENABLE|FAST_CHG_MAX_C|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE|ZRAM_SWAPPINESS|BYPASS_CHARGE|CHARGE_LIMIT_PCT|SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|KERNEL_TRACE_OFF) ;;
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
      warn_always "批量配置事务失败，原配置已恢复并验证"
      _tx_cleanup 1
    else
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
  hay="$(getprop ro.product.device 2>/dev/null) $(getprop ro.product.vendor.device 2>/dev/null) $(getprop ro.product.model 2>/dev/null) $(getprop ro.board.platform 2>/dev/null) $(getprop ro.hardware 2>/dev/null)"
  case "$hay" in
    *[Rr][Oo][Tt][Hh][Kk][Oo]*|*2407[Ff][Rr][Kk]8[Ee][Cc]*|*[Mm][Tt]6989*|*[Kk]70*[Uu][Ll][Tt][Rr][Aa]*|*14[Tt]*[Pp][Rr][Oo]*) return 0 ;;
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
  # v2.2.2：按节点路径字段精确匹配，避免子串误判导致原值未备份
  if [ -f "$BAK" ] && awk -F'|' -v p="$_bn" '$1==p {f=1} END {exit !f}' "$BAK" 2>/dev/null; then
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

w() {
  _wn=$1
  shift
  _wv="$*"
  node_allowed "$_wn" || { log warn "拒绝写入白名单外节点: $_wn"; return 1; }
  [ -f "$_wn" ] || return 1
  IFS= read -r _wcur < "$_wn" 2>/dev/null || _wcur=''
  _wcur=${_wcur%%$'\r'*}
  [ "$_wcur" = "$_wv" ] && return 0
  node_backup "$_wn"
  printf '%s\n' "$_wv" > "$_wn" 2>/dev/null || return 1
  log set "$_wn = $_wv"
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

setg() {
  ns=$1
  k=$2
  v=$3
  key="$ns:$k"
  old=''
  [ -f "$SBAK" ] && old=$(awk -F'|' -v p="$key" '$1==p {v=$2} END {printf "%s", v}' "$SBAK" 2>/dev/null)
  if [ -z "$old" ]; then
    prev=$(fast_settings get "$ns" "$k" 2>/dev/null)
    [ -z "$prev" ] && prev=null
    printf '%s|%s\n' "$key" "$prev" >> "$SBAK" 2>/dev/null
    old="$prev"
  fi
  [ "$old" = "$v" ] && return 0
  # 当前值已等于目标值时不重复写入，避免每次切档/轮询都写 settings 并刷日志
  cur=$(fast_settings get "$ns" "$k" 2>/dev/null | tr -d '\r')
  [ "$cur" = "$v" ] && return 0
  fast_settings put "$ns" "$k" "$v" >/dev/null 2>&1 || return 1
  log setting "$key = $v"
  return 0
}

getg() {
  fast_settings get "$1" "$2" 2>/dev/null | head -n 1
}

restore_settings() {
  # v2.0.17：无 settings 备份时也要清 SF 锁/Joyose 压制标记，不能提前 return
  if [ -f "$SBAK" ]; then
  while IFS='|' read -r key v; do
    [ -n "$key" ] || continue
    ns=${key%%:*}
    k=${key#*:}
    # v2.0.15 防备份污染：刷新率备份若是被 PowerKeeper 压过的低值(<=60)，
    # 绝不写回（会永久锁 60），删除交还系统默认高刷管理
    case "$k" in
      min_refresh_rate|peak_refresh_rate|user_refresh_rate|miui_refresh_rate)
        _vi=${v%%.*}
        case "$_vi" in ''|*[!0-9]*) _vi=0 ;; esac
        if [ "$v" = "null" ] || [ "$_vi" -le 60 ]; then
          fast_settings delete "$ns" "$k" >/dev/null 2>&1
        else
          fast_settings put "$ns" "$k" "$v" >/dev/null 2>&1
        fi
        ;;
      *)
        if [ "$v" = "null" ]; then
          fast_settings delete "$ns" "$k" >/dev/null 2>&1
        else
          fast_settings put "$ns" "$k" "$v" >/dev/null 2>&1
        fi
        ;;
    esac
  done < "$SBAK"
  rm -f "$SBAK" 2>/dev/null
  fi
  if [ -f "$RUNDIR/sf.locked" ]; then
    service call SurfaceFlinger 1035 i32 -1 >/dev/null 2>&1
    rm -f "$RUNDIR/sf.locked" 2>/dev/null
  fi
  if [ -f "$RUNDIR/joyose.suppressed" ]; then
    cmd appops set com.xiaomi.joyose RUN_IN_BACKGROUND allow >/dev/null 2>&1
    cmd appops set com.xiaomi.joyose RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1
    rm -f "$RUNDIR/joyose.suppressed" 2>/dev/null
  fi
  log info "settings 已还原"
}

# 按 settings.bak 精确还原单个键（供 ctl.sh / scened.sh 共用）
restore_setting_key() {
  _ns=$1; _k=$2; _key="${_ns}:${_k}"
  [ -f "$SBAK" ] || return 0
  _orig=$(awk -F'|' -v p="$_key" '$1==p {v=$2} END {printf "%s", v}' "$SBAK" 2>/dev/null)
  [ -n "$_orig" ] || return 0
  # v2.0.15 防备份污染：刷新率原值若 <=60（被 PowerKeeper 压过时抓的），删除交还系统默认，绝不写回锁 60
  case "$_k" in
    min_refresh_rate|peak_refresh_rate|user_refresh_rate|miui_refresh_rate)
      _oi=${_orig%%.*}
      case "$_oi" in ''|*[!0-9]*) _oi=0 ;; esac
      if [ "$_orig" = "null" ] || [ "$_oi" -le 60 ]; then
        fast_settings delete "$_ns" "$_k" >/dev/null 2>&1
        return 0
      fi
      ;;
  esac
  if [ "$_orig" = "null" ]; then
    fast_settings delete "$_ns" "$_k" >/dev/null 2>&1
  else
    fast_settings put "$_ns" "$_k" "$_orig" >/dev/null 2>&1
  fi
}

restore_all() {
  # v2.1.5：任何恢复失败都保留必要快照与归属记录，供后续重试。
  _restore_pending=0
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
        _restore_pending=1
      fi
    else
      warn_always "ZRAM swappiness 还原暂缓: 缺少原值快照或节点不可写，保留恢复记录"
      _restore_pending=1
    fi
  fi
  # 先按归属解除本模块 PPM 硬锁；无法确认归属时让位。
  ppm_restore
  for _idx in 0 1 2; do
    _left=$(mine_get "ppm.$_idx" 2>/dev/null) || _left=''
    [ -n "$_left" ] && _restore_pending=1
  done
  if [ -f "$RUNDIR/gpu.state" ] && [ -f "$K70U_ROOT/bin/gpu.sh" ]; then
    # v2.1.6 完善：恢复/卸载走 gpu.sh restore（归属让位释放），不走手动 release 的
    # 全量强制清理——他方改写过的 GPU 节点一律保留，绝不顶穿。
    sh "$K70U_ROOT/bin/gpu.sh" restore >/dev/null 2>&1 || _restore_pending=1
  fi
  if [ -f "$BAK" ]; then
    while IFS='|' read -r n v; do
      [ -n "$n" ] && [ -f "$n" ] || continue
      case "$n" in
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
          IFS= read -r _ccur < "$n" 2>/dev/null || _ccur=''
          _ccur=${_ccur%%$'\r'*}
          # v2.1.6 完善（bug #7）：归属记录缺失时不能静默跳过。
          # 当前值已等于快照（已还原/从未写入）则无需处理；
          # 否则无法确认归属，保留恢复依据供排查，绝不盲目写入。
          if [ -z "$_cmine" ]; then
            if [ -z "$_ccur" ] || [ "$_ccur" != "$v" ]; then
              warn_always "CPU 还原暂缓: $_pol_id 归属记录缺失，保留恢复记录"
              _restore_pending=1
            fi
            continue
          fi
          if [ -z "$_ccur" ]; then
            warn_always "CPU 还原暂缓: $_pol_id 当前值不可读，保留恢复记录"
            _restore_pending=1
            continue
          fi
          if [ "$_ccur" != "$_cmine" ]; then
            warn_always "CPU 还原让位: $_pol_id 当前值($_ccur)与本模块记录($_cmine)不一致，保留当前限制"
            mine_del "cpu.$_pol_id"
            continue
          fi
          # v2.1.6 完善（bug #5）：还原目标优先硬件满血 cpuinfo_max_freq——
          # backup 快照可能抓到开机/温控瞬时残血值（v2.0.14 实测 1600/1500/600MHz 焊死教训），
          # 写回快照低值等于替系统永久限频；释放满血后原厂温控/PowerKeeper 自行重新施加限制。
          # 仅满血不可读时兜底用快照值。
          _target=$v
          _hwf="${_pol_dir}/cpuinfo_max_freq"
          _hwv=''
          [ -r "$_hwf" ] && IFS= read -r _hwv < "$_hwf" 2>/dev/null
          _hwv=${_hwv%%$'\r'*}
          case "$_hwv" in ''|*[!0-9]*) ;; *) _target=$_hwv ;; esac
          case "$_target" in
            ''|*[!0-9]*)
              warn_always "CPU 还原失败: $_pol_id 还原目标无效，保留恢复记录"
              _restore_pending=1
              continue
              ;;
          esac
          if ! printf '%s\n' "$_target" > "$n" 2>/dev/null; then
            warn_always "CPU 还原写入失败: $_pol_id，保留恢复记录"
            _restore_pending=1
            continue
          fi
          IFS= read -r _cafter < "$n" 2>/dev/null || _cafter=''
          _cafter=${_cafter%%$'\r'*}
          if [ "$_cafter" != "$_target" ]; then
            warn_always "CPU 还原回读不符: $_pol_id 期望 $_target 实读 ${_cafter:-空}"
            _restore_pending=1
          else
            mine_del "cpu.$_pol_id"
          fi
          ;;
        /proc/sys/vm/swappiness)
          if [ "$_zram_restored" != "1" ]; then
            if ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
              warn_always "节点还原写入失败: $n，保留恢复记录"
              _restore_pending=1
            fi
          fi
          ;;
        *)
          if ! printf '%s\n' "$v" > "$n" 2>/dev/null; then
            warn_always "节点还原写入失败: $n，保留恢复记录"
            _restore_pending=1
          fi
          ;;
      esac
    done < "$BAK"
    [ "$_restore_pending" -eq 0 ] && rm -f "$BAK" 2>/dev/null
  fi
  # 仅清理已完成恢复的 CPU 记录；失败时保留快照与归属记录供后续重试。
  if [ "$_restore_pending" -eq 0 ]; then
    for _mf in "$RUNDIR"/mine.*; do
      [ -f "$_mf" ] || continue
      case "${_mf##*/}" in mine.ppm_*) continue ;; esac
      rm -f "$_mf" 2>/dev/null
    done
  fi
  rm -f "$RUNDIR/bypass.state" "$RUNDIR/nodes.state" 2>/dev/null
  restore_settings
  if [ "$_restore_pending" -ne 0 ]; then
    warn_always "恢复未完成：仍有节点无法确认归属或写入回读失败；已保留可重试记录"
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
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 100 ] && t=$((t / 10))
    printf '%s' "$t"
    return 0
  done
  printf '0'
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
  case "$1" in
    *[Cc][Pp][Uu]*|*[Ss][Oo][Cc]*|*[Aa][Pp]_[Tt][Hh][Ee][Rr][Mm]*|*[Aa][Pp]-[Tt][Jj]*|*[Mm][Tt][Kk][Tt][Ss]*|*[Gg][Pp][Uu]*|*[Xx][Pp][Uu]*) return 0 ;;
  esac
  return 1
}

temp_report() {
  cm=0
  am=0
  for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/temp" ] || continue
    IFS= read -r t < "$z/temp" 2>/dev/null || continue
    t=${t%%$'\r'*}
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 1000 ] && t=$((t / 1000))
    [ "$t" -lt 0 ] && continue
    [ "$t" -gt 200 ] && continue
    [ "$t" -gt "$am" ] && am=$t
    [ -r "$z/type" ] && IFS= read -r ty < "$z/type" 2>/dev/null || ty=''
    temp_zone_match "$ty" || continue
    [ "$t" -gt "$cm" ] && cm=$t
  done
  [ "$cm" -le 0 ] && cm=$am
  printf '%s %s' "$cm" "$am"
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
