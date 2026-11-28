#!/system/bin/sh
# BLOCKING stage — 保持最小化：只做 bootloop 回滚计数，不写任何内核节点。
# 内核节点由 service.sh / 守护进程在 late_start 之后再写。
MODDIR=${0%/*}
RUNDIR=/data/adb/k70u_smartgov
mkdir -p "$RUNDIR/log" 2>/dev/null

CNT=$RUNDIR/boot_count
n=0
[ -f "$CNT" ] && n=$(cat "$CNT" 2>/dev/null)
case "$n" in
  ''|*[!0-9]*) n=0 ;;
esac
n=$((n + 1))
echo "$n" > "$CNT" 2>/dev/null

# service.sh 在 late_start 成功时清零。连续 3 次未进入 late_start => 我们把机器搞挂了。
if [ "$n" -ge 3 ]; then
  echo "[$(date '+%m-%d %H:%M:%S')] [guard] 连续 3 次未进入 late_start，自动停用并还原内核参数" >> "$RUNDIR/log/module.log" 2>/dev/null
  touch "$MODDIR/disable" 2>/dev/null
  touch "$RUNDIR/disabled" 2>/dev/null
  # 此阶段 framework 未就绪（不能用 settings），只还原内核节点；
  # settings.bak 保留，开机后 ctl.sh restore 可补还原。
  if [ -f "$RUNDIR/backup.tsv" ]; then
    while IFS='|' read -r node val; do
      [ -n "$node" ] && [ -f "$node" ] && printf '%s\n' "$val" > "$node" 2>/dev/null
    done < "$RUNDIR/backup.tsv"
  fi
  echo 0 > "$CNT" 2>/dev/null
fi
exit 0
