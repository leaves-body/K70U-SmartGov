#!/system/bin/sh
# K70U SmartGov - 安装钩子（KernelSU / Magisk installer 加载）

RUNDIR=/data/adb/k70u_smartgov

ui_print "------------------------------------------"
ui_print " K70U 智能省电流畅调度  v2.3.0"
ui_print " 适配: rothko / MT6989 / 天玑 9300+"
ui_print "------------------------------------------"

DEV=$(getprop ro.product.device 2>/dev/null)
VDEV=$(getprop ro.product.vendor.device 2>/dev/null)
MODEL=$(getprop ro.product.model 2>/dev/null)
NAME=$(getprop ro.product.name 2>/dev/null)
PLAT=$(getprop ro.board.platform 2>/dev/null)
API=$(getprop ro.build.version.sdk 2>/dev/null)

HIT=0
# v2.3.0：不再把 ro.board.platform=mt6989 当机型依据；只认 rothko/K70U/14T Pro。
HAY=$(printf '%s' "$DEV $VDEV $MODEL $NAME" | tr 'A-Z' 'a-z')
case "$HAY" in
  *rothko*|*2407frk8ec*|*"k70 ultra"*|*"14t pro"*|*"14tpro"*) HIT=1 ;;
esac

if [ "$HIT" = "1" ]; then
  ui_print " 机型检测: 通过"
else
  ui_print " ! 未能识别为 Redmi K70 至尊版 (rothko / 2407FRK8EC)"
  ui_print "   当前设备: device=${DEV:-unknown} model=${MODEL:-unknown} platform=${PLAT:-unknown}"
  ui_print "------------------------------------------"
  abort " ! 机型不匹配，已中止安装（本模块仅适用于 Redmi K70 至尊版）"
fi

# ---- 冲突检测（来自 Soc智能限频 的安全机制）----
for _d in /data/adb/modules/*/ /data/adb/modules_update/*/; do
  [ -f "$_d/module.prop" ] || continue
  _id=$(grep -m1 '^id=' "$_d/module.prop" 2>/dev/null | cut -d= -f2)
  case "$_id" in k70u_smartgov|soc_freqcap) continue ;; esac
  case "$_id" in
    *freq*|*cap*|*governor*|*sched*|*scene*|*zencore*)
      if [ ! -f "$_d/disable" ] && [ ! -f "$_d/remove" ]; then
        ui_print "  ⚠ 检测到同类模块: $_id"
        ui_print "  同时改 CPU/uclamp/cpuset 可能冲突"
        case "$_id" in
          *zencore*) ui_print "  ZenCore 请在 WebUI 关闭「后台 CPU 限流」，保留冻结即可" ;;
          *) ui_print "  建议先卸载其中一个" ;;
        esac
      fi
      ;;
  esac
done
ui_print " Android API: ${API:-unknown} / KernelSU: ${KSU_VER:-unknown}"

# 运行数据放模块目录外，升级不丢用户配置，并自动补全新增配置项
mkdir -p "$RUNDIR/log" 2>/dev/null
# v2.3.0：安装阶段识别当前机型并持久化到 $RUNDIR/device.info，供 ctl.sh telemetry 与 App 同步显示
_det_name=''
if [ -f "$MODPATH/bin/common.sh" ]; then
  if ( . "$MODPATH/bin/common.sh" && save_device_info ) </dev/null >/dev/null 2>&1; then
    _det_name=$(awk -F'=' '$1=="DEVICE_NAME" {print substr($0, 13); exit}' "$RUNDIR/device.info" 2>/dev/null | tr -d '\r\n')
  fi
fi
[ -z "$_det_name" ] && _det_name=$(getprop ro.product.marketname 2>/dev/null | tr -d '\r\n')
[ -z "$_det_name" ] && _det_name=${MODEL:-${DEV:-unknown}}
ui_print " 识别机型: $_det_name (${DEV:-unknown} / ${MODEL:-unknown})"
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
  if [ "$added" -gt 0 ]; then
    ui_print " 保留已有配置（已补入 ${added} 项新增默认参数）"
  else
    ui_print " 保留已有配置（配置已最新，无需新增参数）"
  fi
  if ! grep -q '^HARD_THERMAL_ALL_C=' "$RUNDIR/config.cfg" 2>/dev/null; then
    printf 'HARD_THERMAL_ALL_C=100\n' >> "$RUNDIR/config.cfg"
    ui_print " 新增全量传感器安全兜底 HARD_THERMAL_ALL_C=100"
  fi
  if ! grep -q '^GPU_BALANCED_PCT=' "$RUNDIR/config.cfg" 2>/dev/null; then
    printf 'GPU_BALANCED_PCT=85\n' >> "$RUNDIR/config.cfg"
    ui_print " 新增均衡档 GPU 限频 GPU_BALANCED_PCT=85"
  fi

fi
chmod 0644 "$RUNDIR/config.cfg" 2>/dev/null
# v2.0.13 补丁: 清除旧版「自动锁 120Hz」残留在系统设置里的强制值。
# 仅清理旧版脚本写入的强制项与临时锁；不动用户自己在显示设置里选的
# user_refresh_rate / miui_refresh_rate / peak_refresh_rate。
ui_print " 正在核验系统设置与旧版残留（请稍候）..."
# v2.3.0：非目标机型首次安装不做 SF 显示模式写入；仅当目标机型或存在旧锁标记时清理
_sf_unlock_ok=1
if [ "$HIT" = "1" ] || [ -f "$RUNDIR/sf.locked" ]; then
  if service call SurfaceFlinger 1035 i32 -1 </dev/null >/dev/null 2>&1; then
    _sf_unlock_ok=1
  else
    _sf_unlock_ok=0
  fi
fi
# v2.2.5：不再无条件将 Joyose 写回 allow，仅在存在本模块 joyose.bak 原值备份时精确还原
if [ -f "$RUNDIR/joyose.bak" ] && [ -f "$MODPATH/bin/common.sh" ]; then
  ( . "$MODPATH/bin/common.sh" && joyose_restore_common ) </dev/null >/dev/null 2>&1
fi
_rf_fixed=0
# v2.2.5：统一复用 common.sh 的 restore_setting_key（兼容 2 列旧版与 4 列新版快照，带归属核对与回读验证，失败保留快照）
if [ -f "$RUNDIR/settings.bak" ] && [ -f "$MODPATH/bin/common.sh" ]; then
  if (
    . "$MODPATH/bin/common.sh"
    _any=0
    for _rk in "system:peak_refresh_rate" "system:min_refresh_rate" "system:POWER_PERFORMANCE_MODE_OPEN" "secure:user_refresh_rate" "secure:miui_refresh_rate"; do
      if grep -q "^${_rk}|" "$SBAK" 2>/dev/null; then
        _ns=${_rk%%:*}; _k=${_rk#*:}
        restore_setting_key "$_ns" "$_k" && _any=1
      fi
    done
    [ "$_any" = "1" ]
  ) </dev/null >/dev/null 2>&1; then
    _rf_fixed=1
  fi
fi
grep -q '^FENCE_BATT_MAX_C=' "$RUNDIR/config.cfg" 2>/dev/null || printf 'FENCE_BATT_MAX_C=42\n' >> "$RUNDIR/config.cfg"
# v2.0.15 新配置项迁移（旧 config.cfg 没有则补上默认值）
# 方案一迁移：默认改为跟随游戏（不全局硬锁 120Hz），可在客户端全局或按应用指定 60/90/120/144Hz
if [ ! -f "$RUNDIR/.sf_optin_migrated" ]; then
  if grep -q '^GAME_SF_LOCK=1$' "$RUNDIR/config.cfg" 2>/dev/null; then
    grep -v '^GAME_SF_LOCK=' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
      && printf 'GAME_SF_LOCK=0\n' >> "$RUNDIR/config.cfg.tmp" \
      && mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg"
    if grep -q '^PERF_LOCK_HZ=120$' "$RUNDIR/config.cfg" 2>/dev/null; then
      grep -v '^PERF_LOCK_HZ=' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
        && printf 'PERF_LOCK_HZ=0\n' >> "$RUNDIR/config.cfg.tmp" \
        && mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg"
    fi
    ui_print " 游戏显示硬锁已迁为默认跟随游戏（可全局或分应用自选 60/90/120/144Hz）"
  fi
  touch "$RUNDIR/.sf_optin_migrated" 2>/dev/null
fi
for _kv in "GAME_SF_LOCK=0" "CHG_THERMAL_GAME_C=50" "BYPASS_CHARGE=0" "CHARGE_LIMIT_PCT=0" "SPEED_MODE_LINK=0" "SMART_FPS_OFF=1" "DDR_FLOOR_BOOST=0" "KERNEL_TRACE_OFF=0"; do
  _kk=${_kv%%=*}
  grep -q "^${_kk}=" "$RUNDIR/config.cfg" 2>/dev/null || printf '%s\n' "$_kv" >> "$RUNDIR/config.cfg"
done
[ "$_sf_unlock_ok" = "1" ] && rm -f "$RUNDIR/sf.locked" 2>/dev/null
rm -f "$RUNDIR/joyose.suppressed" "$RUNDIR/gamefps.stamp" "$RUNDIR/refresh.stamp" 2>/dev/null
[ "$_rf_fixed" = "1" ] && ui_print " 已清除旧版残留的刷新率强制设置（交还系统默认管理）"
[ -f "$RUNDIR/app_profiles.cfg" ] || printf '# K70U SmartGov 分应用档位配置 (包名=performance|balanced|powersave)\n' > "$RUNDIR/app_profiles.cfg" 2>/dev/null
chmod 0644 "$RUNDIR/app_profiles.cfg" 2>/dev/null
# v2.1.5：安装/升级阶段不再无条件解除 PPM 限制或拉高 CPU 上限。
# 旧版遗留限制交由运行时按 mine 归属记录安全恢复；无法确认归属时让位。
ui_print " 安装阶段保留现有 CPU/PPM 限制，避免覆盖原厂温控与动态限频"
# v2.1.5：安装/升级阶段不主动写入充电控制节点，避免覆盖系统电源策略。
if [ -f "$RUNDIR/config.cfg" ]; then
  grep -vE '^BYPASS_(CHG|MIN_BATT|MAX_BATT)=' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
    && mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg"
fi
# v2.2.2：升级时严格保留用户主动停用与 Bootloop 保护状态，绝不静默清除停用标记
_had_disabled=0
_dis_type=none
_had_daemon=0
if [ -f "$RUNDIR/guard.disabled" ]; then
  _had_disabled=1
  _dis_type=guard
elif [ -f "$RUNDIR/user.disabled" ] || [ -f "$RUNDIR/disabled" ]; then
  _had_disabled=1
  _dis_type=user
elif [ -f "$MODPATH/disable" ] || [ -f "/data/adb/modules/k70u_smartgov/disable" ] || [ -f "/data/adb/modules_update/k70u_smartgov/disable" ]; then
  _had_disabled=1
  _dis_type=manager
fi
[ -f "$RUNDIR/scened.pid" ] && _had_daemon=1
# 仅在未触发 Bootloop 保护时重置 boot_count，并清理本次升级前的陈旧锁
[ "$_dis_type" != "guard" ] && printf '0\n' > "$RUNDIR/boot_count" 2>/dev/null
rm -rf "$RUNDIR/scened.lock" "$RUNDIR/apply.lock" "$RUNDIR/config.lock" 2>/dev/null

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

# 若当前已开机（如临时 Root 覆盖刷入），仅在未停用时热重启守护；绝不强制启用已停用模块，也不强制 release GPU 顶穿原厂
if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
  sh "$MODPATH/bin/ctl.sh" daemon-stop >/dev/null 2>&1
  if [ "$_had_disabled" = "1" ]; then
    if [ "$_dis_type" = "guard" ]; then
      ui_print " 模块当前处于 Bootloop 自动保护停用状态：已完成文件升级，保持停用"
      ui_print " 如确认系统已稳定，请手动执行 ctl.sh enable 显式恢复"
    else
      ui_print " 模块当前处于停用状态：已完成文件升级，保持停用不主动调参"
    fi
  else
    ui_print " 检测到当前已开机，正在热重启守护并应用策略（约 2~3 秒，请勿退出）..."
    sh "$MODPATH/bin/ctl.sh" reload >/dev/null 2>&1
    if [ "$_had_daemon" = "1" ]; then
      ui_print " 已清理旧守护并拉起新版（当前已开机，配置与守护即时生效）"
    else
      ui_print " 已即时拉起守护（当前已开机，无需等待下次开机）"
    fi
  fi
else
  rm -f "$RUNDIR/scened.pid" 2>/dev/null
fi

ui_print " 建议重启一次让新版脚本完整接管；所有改动可一键还原"
ui_print "------------------------------------------"
