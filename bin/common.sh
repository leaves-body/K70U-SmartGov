#!/system/bin/sh
# ==========================================================
#  common.sh - 公共函数库（被 source，不直接执行）
#  调用方需 export K70U_ROOT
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
  hay=$(printf '%s' "$hay" | tr 'A-Z' 'a-z')
  case "$hay" in
    *rothko*|*2407frk8ec*|*mt6989*|*"k70 ultra"*|*"14t pro"*) return 0 ;;
  esac
  return 1
}

# ---------- sysfs / procfs 写入（写前备份原值）----------
node_orig() {
  awk -F'|' -v p="$1" '$1==p {v=$2} END {if (v!="") printf "%s", v}' "$BAK" 2>/dev/null
}

node_backup() {
  n=$1
  [ -f "$n" ] || return 1
  [ -f "$BAK" ] && [ -n "$(node_orig "$n")" ] && return 0
  v=$(head -n 1 "$n" 2>/dev/null | tr -d '\r')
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
  cur=$(head -n 1 "$n" 2>/dev/null | tr -d '\r')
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
  cur=$(head -n 1 "$n" 2>/dev/null | tr -d '\r')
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
      [ -n "$n" ] && [ -f "$n" ] && printf '%s\n' "$v" > "$n" 2>/dev/null
    done < "$BAK"
    rm -f "$BAK" 2>/dev/null
  fi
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

# 安全十进制整数（去掉前导 0，避免 mksh 把 0700/0800 当八进制；全 0 返回 0）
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
    [ -f "$f" ] && { head -n 1 "$f" 2>/dev/null | tr -d '\r'; return 0; }
  done
  printf '100'
}

battery_status() {
  for f in /sys/class/power_supply/battery/status /sys/class/power_supply/bms/status; do
    [ -f "$f" ] && { head -n 1 "$f" 2>/dev/null | tr -d '\r'; return 0; }
  done
  printf 'Unknown'
}

batt_temp_c() {
  for f in /sys/class/power_supply/battery/temp /sys/class/power_supply/bms/temp; do
    [ -f "$f" ] || continue
    t=$(head -n 1 "$f" 2>/dev/null | tr -d '\r')
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 100 ] && t=$((t / 10))
    printf '%s' "$t"
    return 0
  done
  printf '0'
}

# 电池功率（mW，正数或负数取决于内核上报，这里返回绝对值 mW 与原始电流 uA）
batt_power_mw() {
  u=""
  i=""
  for f in /sys/class/power_supply/battery/voltage_now /sys/class/power_supply/bms/voltage_now; do
    [ -f "$f" ] && { u=$(head -n 1 "$f" 2>/dev/null | tr -d '\r'); break; }
  done
  for f in /sys/class/power_supply/battery/current_now /sys/class/power_supply/bms/current_now; do
    [ -f "$f" ] && { i=$(head -n 1 "$f" 2>/dev/null | tr -d '\r'); break; }
  done
  case "$u" in ''|*[!0-9-]*) u=0 ;; esac
  case "$i" in ''|*[!0-9-]*) i=0 ;; esac
  [ "$u" -gt 10000 ] && u=$((u / 1000)) # -> mV
  [ "$i" -lt 0 ] && i=$((-i))
  [ "$i" -gt 10000 ] && i=$((i / 1000)) # -> mA
  printf '%s' $(( (u * i) / 1000 ))
}

# ---------- 旁路供电（仅在支持且有写权限时生效，写前备份、可还原）----------
bypass_node() {
  for f in /sys/class/power_supply/battery/input_suspend \
           /sys/class/power_supply/battery/charging_enabled \
           /proc/mtk_battery_cmd/en_power_path; do
    [ -f "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

bypass_set() {
  want=$1 # on=暂停充电(旁路) | off=恢复充电
  n=$(bypass_node) || return 1
  case "$n" in
    */input_suspend)
      if [ "$want" = "on" ]; then
        w "$n" 1 && printf 'on|%s\n' "$n" > "$BYPASS_STATE" 2>/dev/null
      else
        rw "$n" || w "$n" 0
        rm -f "$BYPASS_STATE" 2>/dev/null
      fi
      ;;
    */charging_enabled|*/en_power_path)
      if [ "$want" = "on" ]; then
        w "$n" 0 && printf 'on|%s\n' "$n" > "$BYPASS_STATE" 2>/dev/null
      else
        rw "$n" || w "$n" 1
        rm -f "$BYPASS_STATE" 2>/dev/null
      fi
      ;;
  esac
}

bypass_active() {
  [ -f "$BYPASS_STATE" ] && return 0
  return 1
}

# 屏幕状态：优先读 sysfs 背光（轻），全落空才退回 dumpsys power（重）
screen_state() {
  for f in /sys/class/backlight/panel0-backlight/brightness \
           /sys/class/backlight/panel0-backlight/actual_brightness \
           /sys/class/leds/lcd-backlight/brightness \
           /sys/class/backlight/*/brightness \
           /sys/class/leds/*backlight*/brightness \
           /sys/devices/virtual/backlight/*/brightness; do
    [ -f "$f" ] || continue
    b=$(head -n 1 "$f" 2>/dev/null | tr -d '\r')
    case "$b" in
      ''|*[!0-9]*) continue ;;
      0) printf 'off'; return 0 ;;
      *) printf 'on'; return 0 ;;
    esac
  done
  s=$(dumpsys power 2>/dev/null | grep -m1 'mWakefulness=' | tr -d ' \r')
  case "$s" in
    *Awake*) printf 'on' ;;
    *Asleep*|*Dozing*) printf 'off' ;;
    *) printf 'on' ;;
  esac
}

# ---- 温度：只认 CPU / SoC / GPU 类传感器 ----
temp_zone_match() {
  case "$1" in
    *cpu*|*soc*|*ap_therm*|*ap-tj*|*mtkts*|*gpu*|*xpu*) return 0 ;;
  esac
  return 1
}

temp_report() {
  cm=0
  am=0
  for z in /sys/class/thermal/thermal_zone*; do
    [ -f "$z/temp" ] || continue
    t=$(head -n 1 "$z/temp" 2>/dev/null | tr -d '\r')
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    [ "$t" -gt 1000 ] && t=$((t / 1000))
    [ "$t" -lt 0 ] && continue
    [ "$t" -gt 200 ] && continue
    [ "$t" -gt "$am" ] && am=$t
    ty=$(head -n 1 "$z/type" 2>/dev/null | tr -d '\r' | tr 'A-Z' 'a-z')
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
