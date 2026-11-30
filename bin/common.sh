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
BYPASS_STATE=$RUNDIR/bypass.state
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

# ---------- config ----------
cfg_load() {
  [ -f "$CFG" ] || return 1
  eval "$(sed -n 's/^[[:space:]]*\([A-Z][A-Z0-9_]*\)=\(.*\)$/export \1="\2"/p' "$CFG" 2>/dev/null \
    | tr -d '\r' | sed 's/[`\\;]/ /g; s/\$//g')" 2>/dev/null
  return 0
}
cfg_load

cfg_get() {
  eval "v=\${$1:-}"
  if [ -n "$v" ]; then printf '%s' "$v"; else printf '%s' "$2"; fi
}

cfg_set() {
  k=$1
  v=$(printf '%s' "$2" | tr -d '\r\n' | sed 's/[`\\;$]//g')
  [ -f "$CFG" ] || printf '# K70U SmartGov config\n' > "$CFG"
  if grep -q "^$k=" "$CFG" 2>/dev/null; then
    awk -v k="$k" -v v="$v" 'BEGIN{FS="="; OFS="="} $1==k {$0=k"="v} {print}' "$CFG" > "$CFG.tmp" 2>/dev/null \
      && mv -f "$CFG.tmp" "$CFG"
  else
    printf '%s=%s\n' "$k" "$v" >> "$CFG"
  fi
  chmod 0644 "$CFG" 2>/dev/null
  eval "export $k=\"\$v\"" 2>/dev/null
}

# ---------- logging（轮转）----------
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

# ---------- sysfs / procfs 写入（写前备份原值，零 awk 热路径）----------
node_orig() {
  [ -f "$BAK" ] || return 1
  line=$(grep -F -m1 "$1|" "$BAK" 2>/dev/null)
  [ -n "$line" ] && [ "${line%%|*}" = "$1" ] && printf '%s' "${line#*|}"
}

node_backup() {
  n=$1
  [ -f "$n" ] || return 1
  if [ -f "$BAK" ] && grep -qF "$n|" "$BAK" 2>/dev/null; then
    return 0
  fi
  IFS= read -r v < "$n" 2>/dev/null || return 0
  v=${v%%$'\r'*}
  [ -n "$v" ] || return 0
  printf '%s|%s\n' "$n" "$v" >> "$BAK" 2>/dev/null
}

node_backup_force() {
  n=$1
  v=$2
  if [ ! -f "$BAK" ]; then
    printf '%s|%s\n' "$n" "$v" >> "$BAK" 2>/dev/null
    return 0
  fi
  if grep -qF "$n|" "$BAK" 2>/dev/null; then
    awk -F'|' -v p="$n" -v nv="$v" 'BEGIN{OFS="|"} $1==p{$2=nv} {print}' "$BAK" > "$BAK.tmp" 2>/dev/null \
      && mv -f "$BAK.tmp" "$BAK" 2>/dev/null
  else
    printf '%s|%s\n' "$n" "$v" >> "$BAK" 2>/dev/null
  fi
  return 0
}

w() {
  n=$1
  shift
  v="$*"
  [ -f "$n" ] || return 1
  IFS= read -r cur < "$n" 2>/dev/null || cur=''
  cur=${cur%%$'\r'*}
  [ "$cur" = "$v" ] && return 0
  node_backup "$n"
  printf '%s\n' "$v" > "$n" 2>/dev/null || return 1
  log set "$n = $v"
  return 0
}

rw() {
  n=$1
  [ -f "$BAK" ] || return 1
  orig=$(node_orig "$n")
  [ -n "$orig" ] || return 1
  IFS= read -r cur < "$n" 2>/dev/null || cur=''
  cur=${cur%%$'\r'*}
  [ "$cur" = "$orig" ] && return 0
  printf '%s\n' "$orig" > "$n" 2>/dev/null || return 1
  log restore "$n = $orig"
  return 0
}

# ---------- Android settings（写前备份）----------
setg() {
  ns=$1
  k=$2
  v=$3
  key="$ns:$k"
  old=''
  [ -f "$SBAK" ] && old=$(awk -F'|' -v p="$key" '$1==p {v=$2} END {printf "%s", v}' "$SBAK" 2>/dev/null)
  if [ -z "$old" ]; then
    prev=$(settings get "$ns" "$k" 2>/dev/null)
    [ -z "$prev" ] && prev=null
    printf '%s|%s\n' "$key" "$prev" >> "$SBAK" 2>/dev/null
    old="$prev"
  fi
  [ "$old" = "$v" ] && return 0
  settings put "$ns" "$k" "$v" >/dev/null 2>&1 || return 1
  log setting "$key = $v"
  return 0
}

getg() {
  settings get "$1" "$2" 2>/dev/null | head -n 1
}

restore_settings() {
  [ -f "$SBAK" ] || return 0
  while IFS='|' read -r key v; do
    [ -n "$key" ] || continue
    ns=${key%%:*}
    k=${key#*:}
    if [ "$v" = "null" ]; then
      settings delete "$ns" "$k" >/dev/null 2>&1
    else
      settings put "$ns" "$k" "$v" >/dev/null 2>&1
    fi
  done < "$SBAK"
  rm -f "$SBAK" 2>/dev/null
  log info "settings 已还原"
}

restore_all() {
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
        *)
          printf '%s\n' "$v" > "$n" 2>/dev/null
          ;;
      esac
    done < "$BAK"
    rm -f "$BAK" 2>/dev/null
  fi
  # PPM 硬锁必须显式还原：ppm_set_max 不经过 w()/backup.tsv，
  # 不调 ppm_restore 会把限频永久留在内核里（v2.0.5 修复）
  ppm_restore
  rm -f "$BYPASS_STATE" 2>/dev/null
  restore_settings
  log info "全部内核节点与系统设置已还原"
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

# ---------- 旁路供电 ----------
bypass_node() {
  for f in /sys/class/power_supply/battery/input_suspend \
           /sys/class/power_supply/battery/charging_enabled \
           /proc/mtk_battery_cmd/en_power_path; do
    [ -f "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

bypass_set() {
  want=$1
  n=$(bypass_node) || return 1
  case "$n" in
    */input_suspend)
      if [ "$want" = "on" ]; then
        w "$n" 1 && printf 'on|%s\n' "$n" > "$BYPASS_STATE" 2>/dev/null
      else
        # 恢复充电：显式写 0（input_suspend=0 即恢复充电）。
        # 绝不能用 rw 从备份还原——备份可能记录到旁路开启时的 1，还原会重新断充。
        w "$n" 0
        rm -f "$BYPASS_STATE" 2>/dev/null
      fi
      ;;
    */charging_enabled|*/en_power_path)
      if [ "$want" = "on" ]; then
        w "$n" 0 && printf 'on|%s\n' "$n" > "$BYPASS_STATE" 2>/dev/null
      else
        # 恢复充电：显式写 1（charging_enabled/en_power_path=1 即允许充电）
        w "$n" 1
        rm -f "$BYPASS_STATE" 2>/dev/null
      fi
      ;;
  esac
}

bypass_active() {
  [ -f "$BYPASS_STATE" ] && return 0
  return 1
}

# ===== PPM 第二道锁（MTK /proc/ppm，厂商调度顶不穿）=====
PPM_MAX=/proc/ppm/policy/hard_userlimit_max_cpu_freq
PPM_MIN=/proc/ppm/policy/hard_userlimit_min_cpu_freq
PPM_EN=/proc/ppm/enabled

ppm_set_max() {
  # $1=policy_id $2=freq_khz
  [ -f "$PPM_MAX" ] || return 0
  printf '%s %s\n' "$1" "$2" > "$PPM_MAX" 2>/dev/null
}

ppm_clear_max() {
  [ -f "$PPM_MAX" ] || return 0
  # 写 -1 表示不限制（MTK PPM 通用语义）
  printf '%s %s\n' "$1" -1 > "$PPM_MAX" 2>/dev/null
}

ppm_backup() {
  [ -f "$PPM_MAX" ] || return 0
  [ -f "$RUNDIR/ppm.saved" ] && return 0
  cat "$PPM_MAX" 2>/dev/null > "$RUNDIR/ppm.saved"
}

ppm_restore() {
  [ -f "$RUNDIR/ppm.saved" ] || return 0
  while IFS= read -r line; do
    printf '%s\n' "$line" > "$PPM_MAX" 2>/dev/null
  done < "$RUNDIR/ppm.saved"
  rm -f "$RUNDIR/ppm.saved"
}

# ===== 冲突检测：安装时查其他限频/调度模块 =====
check_conflicts() {
  for d in /data/adb/modules/*/ /data/adb/modules_update/*/; do
    [ -f "$d/module.prop" ] || continue
    id=$(grep -m1 '^id=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
    case "$id" in
      k70u_smartgov|soc_freqcap) continue ;;
      *freq*|*cap*|*governor*|*sched*|*thermal*|*power*|*scene*|*fpsgo*)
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
