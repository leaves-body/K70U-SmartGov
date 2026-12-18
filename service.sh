#!/system/bin/sh
# ==========================================================
#  service.sh - late_start 启动脚本（v2.2.2）
#  职责：
#    1) 严禁自动删除 disable / user.disabled / guard.disabled；
#       模块处于任何停用状态时立即退出；
#    2) 已进入 late_start → 清零 boot_count，解除本次启动失败风险；
#    3) 按 boot_id 幂等执行：仅做一次初始档位应用并拉起单实例守护，
#       避免与 boot-completed.sh 重复调参。
# ==========================================================
MODDIR=${0%/*}
export K70U_ROOT="$MODDIR"
RUNDIR=/data/adb/k70u_smartgov
CTL="$MODDIR/bin/ctl.sh"
mkdir -p "$RUNDIR/log" 2>/dev/null

# 1) 统一停用检查：绝不自动解除用户停用、管理器停用或 Bootloop 自动保护
if [ -f "$MODDIR/remove" ] || [ -f "$MODDIR/disable" ] ||    [ -f "$RUNDIR/guard.disabled" ] || [ -f "$RUNDIR/user.disabled" ] ||    [ -f "$RUNDIR/disabled" ]; then
  exit 0
fi

[ -f "$CTL" ] || exit 0
. "$MODDIR/bin/common.sh"

_bid=$(boot_id_get)
_prev_sid=''
[ -r "$RUNDIR/boot.service_id" ] && _prev_sid=$(read1 "$RUNDIR/boot.service_id" 2>/dev/null) || _prev_sid=''

# 2) 已正常进入 late_start → 清零 boot_count
printf '0\n' > "$RUNDIR/boot_count" 2>/dev/null

# 清理死亡进程残留的陈旧锁（兼容软重启）
cleanup_stale_locks

# 3) 同一次开机幂等守卫（若已在本轮完成 service 阶段且守护健康则跳过）
if [ -n "$_prev_sid" ] && [ "$_prev_sid" = "$_bid" ]; then
  if is_on "$(cfg_get SCENE_ENABLE 1)"; then
    if sh "$CTL" daemon-start >/dev/null 2>&1; then
      exit 0
    fi
  else
    exit 0
  fi
fi

printf '%s\n' "$_bid" > "$RUNDIR/boot.service_id" 2>/dev/null
printf 'service\n' > "$RUNDIR/boot.stage" 2>/dev/null

# 4) 单次应用初始档位（遵循用户配置的 PROFILE，auto 时默认 balanced）
_init_prof=$(cfg_get PROFILE auto)
case "$_init_prof" in
  balanced|powersave|performance) ;;
  *) _init_prof=balanced ;;
esac
if sh "$CTL" apply "$_init_prof" nofence >/dev/null 2>&1; then
  printf '%s\n' "$_bid" > "$RUNDIR/boot.applied_id" 2>/dev/null
fi

# 5) 仅在 SCENE_ENABLE=1 时拉起守护进程（内部单实例锁保证不重复启动）
if is_on "$(cfg_get SCENE_ENABLE 1)"; then
  sh "$CTL" daemon-start >/dev/null 2>&1
fi

exit 0
