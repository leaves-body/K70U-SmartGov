#!/system/bin/sh
# K70U SmartGov - 安装钩子（KernelSU / Magisk installer 加载）

RUNDIR=/data/adb/k70u_smartgov

ui_print "------------------------------------------"
ui_print " K70U 智能省电流畅调度  v1.1.2"
ui_print " 适配: rothko / MT6989 / 天玑 9300+"
ui_print "------------------------------------------"

DEV=$(getprop ro.product.device 2>/dev/null)
VDEV=$(getprop ro.product.vendor.device 2>/dev/null)
MODEL=$(getprop ro.product.model 2>/dev/null)
PLAT=$(getprop ro.board.platform 2>/dev/null)
API=$(getprop ro.build.version.sdk 2>/dev/null)

HIT=0
HAY=$(printf '%s' "$DEV $VDEV $MODEL $PLAT" | tr 'A-Z' 'a-z')
case "$HAY" in
  *rothko*|*2407frk8ec*|*"k70 ultra"*|*"14t pro"*|*mt6989*) HIT=1 ;;
esac

if [ "$HIT" = "1" ]; then
  ui_print " 机型检测: 通过"
else
  ui_print " ! 未能识别为 K70 至尊版"
  ui_print "   device=$DEV model=$MODEL platform=$PLAT"
  ui_print " ! 模块仍会安装，但运行脚本将自动跳过所有改动"
  ui_print "   （不会写入任何内核节点，安全）"
fi
ui_print " Android API: ${API:-unknown} / KernelSU: ${KSU_VER:-unknown}"

# 运行数据放模块目录外，升级不丢用户配置，并自动补全新增配置项
mkdir -p "$RUNDIR/log" 2>/dev/null
if [ ! -f "$RUNDIR/config.cfg" ]; then
  cp "$MODPATH/config.cfg" "$RUNDIR/config.cfg" 2>/dev/null
  ui_print " 已生成配置: $RUNDIR/config.cfg"
else
  added=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
      *=*)
        k=${line%%=*}
        if ! grep -q "^${k}=" "$RUNDIR/config.cfg" 2>/dev/null; then
          printf '%s\n' "$line" >> "$RUNDIR/config.cfg"
          added=$((added + 1))
        fi
        ;;
    esac
  done < "$MODPATH/config.cfg"
  ui_print " 保留已有配置（升级同步新增 ${added} 项默认参数）"
fi
chmod 0644 "$RUNDIR/config.cfg" 2>/dev/null
[ -f "$RUNDIR/app_profiles.cfg" ] || printf '# K70U SmartGov 分应用档位配置 (包名=performance|balanced|powersave)\n' > "$RUNDIR/app_profiles.cfg" 2>/dev/null
chmod 0644 "$RUNDIR/app_profiles.cfg" 2>/dev/null
# 清理旧版本可能被开机限频污染的 scaling_max_freq 备份记录
if [ -f "$RUNDIR/backup.tsv" ]; then
  grep -v 'scaling_max_freq|' "$RUNDIR/backup.tsv" > "$RUNDIR/backup.tsv.tmp" 2>/dev/null \
    && mv -f "$RUNDIR/backup.tsv.tmp" "$RUNDIR/backup.tsv"
fi
echo 0 > "$RUNDIR/boot_count" 2>/dev/null
rm -f "$RUNDIR/disabled" "$RUNDIR/scened.pid" 2>/dev/null

# 安装器默认 0644，给脚本补执行权限
for f in "$MODPATH"/bin/*.sh "$MODPATH"/action.sh "$MODPATH"/uninstall.sh \
         "$MODPATH"/post-fs-data.sh "$MODPATH"/service.sh \
         "$MODPATH"/boot-completed.sh "$MODPATH"/customize.sh; do
  [ -f "$f" ] && chmod 0755 "$f" 2>/dev/null
done
[ -f "$MODPATH/system.prop" ] && chmod 0644 "$MODPATH/system.prop"
[ -f "$MODPATH/config.cfg" ] && chmod 0644 "$MODPATH/config.cfg"

ui_print " "
ui_print " 默认档位: auto（按 时间/电量/充电/屏幕/温度/分应用 自动切换）"
ui_print " 配置文件: $RUNDIR/config.cfg"
ui_print " 管理命令: su -c 'sh /data/adb/modules/k70u_smartgov/bin/ctl.sh status'"
ui_print " 管理器内点 Action 循环切档，WebUI 支持实时遥测与分应用策略"
ui_print " 重要提醒: 请勿与 Scene 等调度工具同时开启频率控制（双路径会打架）"
ui_print " 首次安装建议重启一次；所有改动可一键还原"
ui_print "------------------------------------------"
