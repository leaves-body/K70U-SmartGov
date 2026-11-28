#!/system/bin/sh
# ==========================================================
#  tune.sh <balanced|powersave|performance|boot>
#  档位核心。所有写入走 w()：节点不存在自动跳过、写前备份原值、只读静默忽略。
#
#  刻意不碰：温控策略、FPSGO、DCS、PPM、LMK/zram、亮度、基带。
#
#  设计要点（实测校准）：
#   1) system-background 永不收窄——SystemUI 通知栏线程跑在这个 cgroup，
#      压到小核会导致「下拉通知卡顿」（实测）。只做还原/纠正备份。
#   2) sugov_ext 的 rate limit 单位语义特殊：仅省电档写入并回读校验，
#      均衡/性能档一律还原原值，绝不主动写。
#   3) 频率封顶「只降不升」：当前上限已低于目标时不动，避免反向抬高上限。
#   4) uclamp 先降 min 再降 max（避免 min > max 触发内核 EINVAL 拒绝）。
#   5) 不写 page-cluster（顺序读退化为单页，反而增加 IO 等待）。
# ==========================================================
MODDIR=${0%/*}
export K70U_ROOT=$(dirname "$MODDIR")
. "$MODDIR/common.sh"

P=$1
case "$P" in
  balanced|powersave|performance|boot) ;;
  *) P=balanced ;;
esac
[ "$P" = "boot" ] && P=balanced

[ -f "$RUNDIR/disabled" ] && { printf '模块已停用，未写入任何参数\n'; exit 0; }
if ! device_ok; then
  log warn "机型不匹配，跳过全部调参（安全降级）"
  printf '机型不匹配：未写入任何参数\n'
  exit 0
fi

# ---- 簇发现：按 cpuinfo_max_freq 排序 -> EFF(小) BIG(中) PRI(大) ----
CPUBASE=/sys/devices/system/cpu/cpufreq
PLIST=$RUNDIR/policies.tmp
: > "$PLIST" 2>/dev/null
for p in "$CPUBASE"/policy[0-9]*; do
  [ -d "$p" ] || continue
  f=$(head -n 1 "$p/cpuinfo_max_freq" 2>/dev/null | tr -d '\r')
  case "$f" in ''|*[!0-9]*) continue ;; esac
  printf '%s %s\n' "$f" "$p" >> "$PLIST"
done
sort -n "$PLIST" > "$PLIST.s" 2>/dev/null && mv -f "$PLIST.s" "$PLIST"

EFF=$(sed -n '1p' "$PLIST" 2>/dev/null | awk '{print $2}')
BIG=$(sed -n '2p' "$PLIST" 2>/dev/null | awk '{print $2}')
PRI=$(tail -n 1 "$PLIST" 2>/dev/null | awk '{print $2}')
[ -z "$BIG" ] && BIG=$EFF
[ -z "$EFF" ] && { log warn "未找到 cpufreq policy，跳过"; exit 0; }

freq_list() {
  tr ' ' '\n' < "$1" 2>/dev/null | grep -E '^[0-9]+$' | sort -n | uniq
}

# 只降不升的封顶：目标 = 可用频率表倒数第 nth 档；当前上限 <= 目标则不动
cap_freq() {
  p=$1
  nth=$2
  af=$p/scaling_available_frequencies
  [ -f "$af" ] || return 0
  n=$(freq_list "$af" | wc -l)
  case "$n" in ''|*[!0-9]*) return 0 ;; esac
  [ "$n" -lt 3 ] && return 0
  idx=$((n - nth + 1))
  [ "$idx" -lt 1 ] && idx=1
  f=$(freq_list "$af" | sed -n "${idx}p")
  case "$f" in ''|*[!0-9]*) return 0 ;; esac
  cur=$(head -n 1 "$p/scaling_max_freq" 2>/dev/null | tr -d '\r')
  case "$cur" in ''|*[!0-9]*) return 0 ;; esac
  [ "$cur" -le "$f" ] && { log cap "$p 上限 ${cur} <= 目标 ${f}，保持不动"; return 0; }
  lo=$(head -n 1 "$p/scaling_min_freq" 2>/dev/null | tr -d '\r')
  case "$lo" in ''|*[!0-9]*) lo=0 ;; esac
  [ "$f" -lt "$lo" ] && f=$lo
  w "$p/scaling_max_freq" "$f"
}

uncap_freq() {
  p=$1
  orig=$(node_orig "$p/scaling_max_freq")
  [ -z "$orig" ] && orig=$(head -n 1 "$p/cpuinfo_max_freq" 2>/dev/null | tr -d '\r')
  case "$orig" in ''|*[!0-9]*) return 0 ;; esac
  w "$p/scaling_max_freq" "$orig"
}

# 按实测 governor 名找 tunables 目录（HyperOS= sugov_ext/sched_pixel）
gov_dir() {
  p=$1
  g=$(head -n 1 "$p/scaling_governor" 2>/dev/null | tr -d '\r')
  [ -n "$g" ] || g=schedutil
  for c in "$p/$g" "$p/sugov_ext" "$p/schedutil" "$p/sched_pixel" "$p/mtk_schedutil"; do
    [ -d "$c" ] && { printf '%s' "$c"; return 0; }
  done
  return 1
}

# ---- 1. CPU：分簇 rate limit（仅省电档）+ 软性频率封顶 ----
apply_pol() {
  p=$1
  role=$2
  case "$P:$role" in
    powersave:eff)    CAP=0 ;;
    powersave:big)    CAP=3 ;;
    powersave:prime)  CAP=4 ;;
    *)                CAP=0 ;;
  esac

  d=$(gov_dir "$p")
  if [ -n "$d" ]; then
    up=$d/up_rate_limit_us
    down=$d/down_rate_limit_us
    if [ "$P" = "powersave" ]; then
      target=$(num "$(cfg_get POWERSAVE_UP_RATE_US 8000)")
      if [ "$target" -gt 0 ] && [ -f "$up" ]; then
        node_backup "$up"
        cur_up=$(head -n 1 "$up" 2>/dev/null | tr -d '\r')
        if [ "$cur_up" != "$target" ]; then
          printf '%s\n' "$target" > "$up" 2>/dev/null
          got=$(head -n 1 "$up" 2>/dev/null | tr -d '\r')
          if [ "$got" != "$target" ]; then
            log warn "rate limit 回读不符(写 $target 读 $got)，还原原值"
            rw "$up"
          else
            log set "$up = $target"
          fi
        fi
      fi
    else
      [ -f "$up" ] && rw "$up"
    fi
    [ -f "$down" ] && rw "$down"
    [ -f "$d/rate_limit_us" ] && rw "$d/rate_limit_us"
  fi

  if [ "$CAP" -gt 0 ]; then cap_freq "$p" "$CAP"; else uncap_freq "$p"; fi
}

apply_pol "$EFF" eff
[ "$BIG" != "$EFF" ] && apply_pol "$BIG" big
[ "$PRI" != "$BIG" ] && [ "$PRI" != "$EFF" ] && apply_pol "$PRI" prime

# ---- 2. Scheduler / cgroup ----
case "$P" in
  balanced)    TMIN=32; BMAX=300;  BOOST=5;  LAT=1 ;;
  powersave)   TMIN=0;  BMAX=160;  BOOST=0;  LAT=0 ;;
  performance) TMIN=64; BMAX=1024; BOOST=15; LAT=1 ;;
esac

for base in /dev/cpuctl /dev/cpuctl_ksu; do
  [ -d "$base" ] || continue
  for g in top-app foreground background system-background; do
    d=$base/$g
    [ -d "$d" ] || continue
    case "$g" in
      top-app)
        # 抬升 min 前先确保 max 为 "max"，避免 min > max 触发 EINVAL
        [ -f "$d/cpu.uclamp.max" ] && w "$d/cpu.uclamp.max" max
        [ -f "$d/cpu.uclamp.min" ] && w "$d/cpu.uclamp.min" "$TMIN"
        [ -f "$d/cpu.uclamp.latency_sensitive" ] && w "$d/cpu.uclamp.latency_sensitive" "$LAT"
        ;;
      foreground)
        [ -f "$d/cpu.uclamp.max" ] && w "$d/cpu.uclamp.max" max
        ;;
      background)
        # 降低 max 前先将 min 归零，避免旧 min > BMAX 触发 EINVAL
        [ -f "$d/cpu.uclamp.min" ] && w "$d/cpu.uclamp.min" 0
        [ -f "$d/cpu.uclamp.max" ] && w "$d/cpu.uclamp.max" "$BMAX"
        ;;
      system-background)
        [ -f "$d/cpu.uclamp.max" ] && w "$d/cpu.uclamp.max" max
        [ -f "$d/cpu.uclamp.min" ] && w "$d/cpu.uclamp.min" 0
        ;;
    esac
  done
done

# Legacy schedtune（旧内核，缺节点自动跳过）
for base in /dev/stune /dev/stune_ksu; do
  [ -d "$base" ] || continue
  for g in top-app foreground background; do
    d=$base/$g
    [ -d "$d" ] || continue
    [ -f "$d/schedtune.boost" ] && w "$d/schedtune.boost" "$BOOST"
    [ -f "$d/schedtune.prefer_idle" ] && w "$d/schedtune.prefer_idle" 0
  done
done

# cpuset：只动 background（收进小核簇）；system-background 保持 0-6 并纠正污染备份
apply_cpuset() {
  eff_cpus=$(head -n 1 "$EFF/related_cpus" 2>/dev/null | tr -d '\r')
  [ -z "$eff_cpus" ] && eff_cpus=$(head -n 1 "$EFF/affected_cpus" 2>/dev/null | tr -d '\r')
  printf '%s' "$eff_cpus" | grep -qE '^[0-9 -]+$' || return 0
  [ -z "$eff_cpus" ] && return 0
  set -- $eff_cpus
  first=$1
  last=$1
  cnt=0
  for c in "$@"; do last=$c; cnt=$((cnt + 1)); done
  if [ "$cnt" -eq 1 ]; then range="$first"; else range="$first-$last"; fi

  for g in background system-background restricted; do
    f=/dev/cpuset/$g/cpus
    [ -f "$f" ] || continue
    case "$g" in
      background)
        if [ "$P" = "performance" ]; then rw "$f"; else w "$f" "$range"; fi
        ;;
      system-background)
        dflt=$(cfg_get CPUSET_SYSBG "0-6")
        cur=$(head -n 1 "$f" 2>/dev/null | tr -d ' \r')
        if [ "$P" = "performance" ]; then
          rw "$f"
        elif [ "$cur" != "$dflt" ]; then
          node_backup_force "$f" "$dflt"
          w "$f" "$dflt"
        else
          [ "$(node_orig "$f")" = "$dflt" ] || node_backup_force "$f" "$dflt"
        fi
        ;;
      *)
        rw "$f"
        ;;
    esac
  done
}
apply_cpuset

# ---- 3. Memory / writeback ----
case "$P" in
  balanced)    SW=100; DWB=1500; DE=3000; VFS=100; RA=128 ;;
  powersave)   SW=80;  DWB=3000; DE=6000; VFS=120; RA=64 ;;
  performance) SW=100; DWB=500;  DE=1500; VFS=80;  RA=256 ;;
esac
w /proc/sys/vm/swappiness "$SW"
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
if [ "$P" = "powersave" ]; then
  w /proc/sys/net/ipv4/tcp_rmem "4096 65536 2097152"
  w /proc/sys/net/ipv4/tcp_wmem "4096 16384 1048576"
else
  w /proc/sys/net/ipv4/tcp_rmem "4096 87380 6291456"
  w /proc/sys/net/ipv4/tcp_wmem "4096 65536 4194304"
fi

# ---- 5. GPU：仅省电档限频，均衡/性能档解除（下拉模糊合成/游戏需要瞬时拉频）----
GPUSH="$MODDIR/gpu.sh"
if [ -f "$GPUSH" ]; then
  sh "$GPUSH" apply "$P" >/dev/null 2>&1
fi

printf '%s\n' "$P" > "$STATE" 2>/dev/null
log profile "applied $P (eff=$EFF big=$BIG prime=$PRI)"
printf '已应用档位: %s | 簇: %s / %s / %s\n' "$P" "${EFF##*/}" "${BIG##*/}" "${PRI##*/}"
exit 0
