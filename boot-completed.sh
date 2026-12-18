#!/system/bin/sh
# ==========================================================
#  boot-completed.sh - BOOT_COMPLETED 钩子（v2.2.2）
#  职责：
#    1) 严禁自动删除 disable / user.disabled / guard.disabled；
#    2) 仅负责 framework 就绪后的 settings 与显示策略补齐；
#    3) 若 service.sh 已在本次开机应用过档位，则绝不重复执行 tune.sh；
#    4) 校验守护进程存活（已运行则跳过，不重复启动）。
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
_prev_cid=''
[ -r "$RUNDIR/boot.completed_id" ] && _prev_cid=$(read1 "$RUNDIR/boot.completed_id" 2>/dev/null) || _prev_cid=''
if [ -n "$_prev_cid" ] && [ "$_prev_cid" = "$_bid" ]; then
  exit 0
fi

# 2) 确保 boot_count 清零，标记进入 boot_completed 阶段
printf '0\n' > "$RUNDIR/boot_count" 2>/dev/null
printf '%s\n' "$_bid" > "$RUNDIR/boot.completed_id" 2>/dev/null
printf 'boot_completed\n' > "$RUNDIR/boot.stage" 2>/dev/null

cleanup_stale_locks

# 3) Framework 就绪后补齐 Android settings（动画/后台扫描/ZRAM/内核降噪）
sh "$CTL" settings >/dev/null 2>&1

# 4) 仅当 service.sh 未在本次开机应用过档位时才补应用，避免重复调参
_applied_id=''
[ -r "$RUNDIR/boot.applied_id" ] && _applied_id=$(read1 "$RUNDIR/boot.applied_id" 2>/dev/null) || _applied_id=''
if [ "$_applied_id" != "$_bid" ]; then
  _init_prof=$(cfg_get PROFILE auto)
  case "$_init_prof" in
    balanced|powersave|performance) ;;
    *) _init_prof=balanced ;;
  esac
  if sh "$CTL" apply "$_init_prof" >/dev/null 2>&1; then
    printf '%s\n' "$_bid" > "$RUNDIR/boot.applied_id" 2>/dev/null
  fi
else
  # v2.2.2：service.sh 在 framework 就绪前执行 apply 时，刷新率与 HyperOS/Joyose 联动会被 boot_completed 守卫跳过；
  # 此处只补显示层与联动（不重跑 tune.sh），避免刷新率省电策略与锁定档位联动延迟生效
  sh "$CTL" display >/dev/null 2>&1
fi

# 5) 确保守护存活（已运行时 daemon-start 为幂等无操作）
if is_on "$(cfg_get SCENE_ENABLE 1)"; then
  sh "$CTL" daemon-start >/dev/null 2>&1
fi

exit 0
