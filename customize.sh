#!/system/bin/sh
# HyperServo - 安装钩子（KernelSU / Magisk installer 加载）

RUNDIR=/data/adb/hyperservo

ui_print "------------------------------------------"
ui_print " HyperServo  v3.0.3"
ui_print " 适配: Xiaomi / Redmi / POCO (HyperOS / MIUI)"
ui_print " 本版: 全新模块id/新App包名，智能调度+场景感知+息屏深睡"
ui_print "------------------------------------------"

DEV=$(getprop ro.product.device 2>/dev/null)
VDEV=$(getprop ro.product.vendor.device 2>/dev/null)
MODEL=$(getprop ro.product.model 2>/dev/null)
NAME=$(getprop ro.product.name 2>/dev/null)
PLAT=$(getprop ro.board.platform 2>/dev/null)
API=$(getprop ro.build.version.sdk 2>/dev/null)

BRAND=$(getprop ro.product.brand 2>/dev/null)
MFR=$(getprop ro.product.manufacturer 2>/dev/null)
VBRAND=$(getprop ro.product.vendor.brand 2>/dev/null)
MIOS=$(getprop ro.mi.os.version.name 2>/dev/null)
MIUI=$(getprop ro.miui.ui.version.name 2>/dev/null)

HIT=0
IS_K70U=0
HAY=$(printf '%s' "$DEV $VDEV $MODEL $NAME" | tr 'A-Z' 'a-z')
case "$HAY" in
  *rothko*|*2407frk8ec*|*"k70 ultra"*|*"14t pro"*|*"14tpro"*) HIT=1; IS_K70U=1 ;;
esac
if [ "$HIT" != "1" ]; then
  BHAY=$(printf '%s' "$BRAND $MFR $VBRAND" | tr 'A-Z' 'a-z')
  case "$BHAY" in
    *xiaomi*|*redmi*|*poco*) HIT=1 ;;
  esac
fi
[ "$HIT" != "1" ] && { [ -n "$MIOS" ] || [ -n "$MIUI" ]; } && HIT=1

SOC_RAW="$(getprop ro.soc.model 2>/dev/null) $PLAT $(getprop ro.hardware.chipname 2>/dev/null)"
SOC_UP=$(printf '%s' "$SOC_RAW" | tr 'a-z' 'A-Z')
SOC_OK=0
case "$HAY" in *dijun*|*jinghu*|*lhasa*) SOC_OK=1 ;; esac
if [ "$SOC_OK" = "1" ] || [ "$IS_K70U" = "1" ]; then
  SOC_OK=1
else
  case "$SOC_UP" in
    *MT6895*|*MT6896*|*MT6897*|*MT6899*|*MT6983*|*MT6985*|*MT6989*|*MT699[0-9]*|    *SM8450*|*SM8475*|*SM8550*|*SM8635*|*SM8650*|*SM8735*|*SM8750*|*SM8[89][0-9][0-9]*|*SM9[0-9][0-9][0-9]*|    *TARO*|*CAPE*|*KALAMA*|*PINEAPPLE*|*CLIFFS*|*SUN*|*CANOE*|*XRING*|*X-RING*|    *SM7435*|*PARROT*|*SM7635*|*SM7450*|*DIWALI*|*SM7550*|*CROW*|*SM7475*|*SM7675*|*UKEE*|    *MT6886*|*MT6789*|*MT6833*) SOC_OK=1 ;;
  esac
fi

if [ "$HIT" = "1" ] && [ "$SOC_OK" = "1" ]; then
  if [ "$IS_K70U" = "1" ]; then
    ui_print " 机型检测: 通过（Redmi K70 至尊版）"
  else
    ui_print " 机型检测: 通过（小米系通用适配）"
  fi
elif [ "$HIT" = "1" ] && [ "$SOC_OK" = "0" ]; then
  ui_print " ! 当前芯片平台 (${PLAT:-unknown}) 低于最低支持线"
  ui_print "   芯片型号: ${SOC_UP:-unknown}"
  ui_print "   最低支持: 骁龙 7s Gen 2 及以上 / 天玑 8100 及以上"
  ui_print "             另兼容天玑 7200 / Helio G99 / 天玑 6080"
  ui_print "------------------------------------------"
  abort " ! 芯片平台过低，已中止安装"
else
  ui_print " ! 未能识别为小米 / Redmi / POCO 设备 (HyperOS / MIUI)"
  ui_print "   当前设备: brand=${BRAND:-unknown} device=${DEV:-unknown} model=${MODEL:-unknown} platform=${PLAT:-unknown}"
  ui_print "------------------------------------------"
  abort " ! 机型不匹配，已中止安装（本模块仅适用于 Xiaomi / Redmi / POCO 设备）"
fi

# ---- 冲突检测（来自 Soc智能限频 的安全机制）----
# 旧版模块 k70u_smartgov 仍启用时只警告不自动禁用/删除，操作权在用户
for _old in /data/adb/modules/k70u_smartgov /data/adb/modules_update/k70u_smartgov; do
  if [ -d "$_old" ] && [ ! -f "$_old/disable" ] && [ ! -f "$_old/remove" ]; then
    ui_print "  ⚠ 检测到旧版模块 k70u_smartgov 仍启用"
    ui_print "  双守护会抢节点打架，请先禁用/卸载旧版再重启"
    break
  fi
done
for _d in /data/adb/modules/*/ /data/adb/modules_update/*/; do
  [ -f "$_d/module.prop" ] || continue
  _id=$(grep -m1 '^id=' "$_d/module.prop" 2>/dev/null | cut -d= -f2)
  case "$_id" in hyperservo|soc_freqcap) continue ;; esac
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
# v2.3.3：安装阶段识别当前机型并持久化到 $RUNDIR/device.info，供 ctl.sh telemetry 与 App 同步显示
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
    # 与 README/config.cfg 口径一致：缺键补新装默认 0（均衡不限频）；既有 85 为用户旧配置，保留不动
    printf 'GPU_BALANCED_PCT=70\n' >> "$RUNDIR/config.cfg"
    ui_print " 新增均衡档 GPU 限频 GPU_BALANCED_PCT=70（均衡默认 70% 封顶，0=不限）"
  fi
  # 自动合并新增默认游戏包名（如无畏契约 com.tencent.tmgp.codev），保留用户原有自定义列表
  _def_gp=$(sed -n 's/^GAME_PKGS=//p' "$MODPATH/config.cfg" 2>/dev/null | head -n 1 | tr -d '\r')
  _usr_gp=$(sed -n 's/^GAME_PKGS=//p' "$RUNDIR/config.cfg" 2>/dev/null | head -n 1 | tr -d '\r')
  if [ -n "$_def_gp" ] && [ -n "$_usr_gp" ]; then
    _merged_gp=$_usr_gp
    _gp_added=0
    _oifs=$IFS; IFS=','
    for _gp in $_def_gp; do
      [ -z "$_gp" ] && continue
      case ",$_merged_gp," in
        *",$_gp,"*) ;;
        *) _merged_gp="${_merged_gp},${_gp}"; _gp_added=$((_gp_added + 1)) ;;
      esac
    done
    IFS=$_oifs
    if [ "$_gp_added" -gt 0 ]; then
      if awk '!/^GAME_PKGS=/' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
        && printf 'GAME_PKGS=%s\n' "$_merged_gp" >> "$RUNDIR/config.cfg.tmp"; then
        if mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg" 2>/dev/null; then _cfg_mv_ok=1; else _cfg_mv_ok=0; rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null; ui_print " 警告: 配置迁移写入失败，已保留原配置"; fi
      else
        rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
      fi
      [ "$_cfg_mv_ok" = "1" ] && ui_print " 已自动补入 ${_gp_added} 个新增内置游戏包名"
    fi
  fi

fi

# beta.7 父子开关存量同步：父键=0 时子键强制同步 0；缺子键按父键补齐；
# 父键=1 时不覆盖用户有意关闭的子键。函数自包含，供 mock 抽取测试。
# [HS_PARENT_CHILD_SYNC_BEGIN]
_hs_cfg_last() {
  # $1=file $2=key -> 输出最后一行值；缺键输出 __MISSING__
  awk -F= -v k="$2" '$1==k {v=substr($0, length(k)+2); f=1} END {if (f) print v; else print "__MISSING__"}' "$1" 2>/dev/null | tr -d '\r'
}
_hs_parent_child_sync() {
  _pcs_file=$1
  [ -f "$_pcs_file" ] || return 1
  _pcs_rc=0
  for _pcs_pair in "GAME_BOOST AUTO_GPU_GAME AUTO_BURST_BOOST AUTO_SCENE_SENSE AUTO_IDLE_DOWN" "NIGHT_ENABLE NIGHT_SMART_ACTIVE"; do
    set -- $_pcs_pair
    _pcs_parent=$1; shift
    _pcs_pv=$(_hs_cfg_last "$_pcs_file" "$_pcs_parent")
    case "$_pcs_pv" in 0) _pcs_pv=0 ;; *) _pcs_pv=1 ;; esac
    for _pcs_child in "$@"; do
      _pcs_cv=$(_hs_cfg_last "$_pcs_file" "$_pcs_child")
      if [ "$_pcs_cv" = "__MISSING__" ]; then
        printf '%s=%s\n' "$_pcs_child" "$_pcs_pv" >> "$_pcs_file" 2>/dev/null || _pcs_rc=1
      elif [ "$_pcs_pv" = "0" ] && [ "$_pcs_cv" != "0" ]; then
        _pcs_tmp="$_pcs_file.pcs.$$"
        if awk -F= -v k="$_pcs_child" '$1==k {print k"=0"; next} {print}' "$_pcs_file" > "$_pcs_tmp" 2>/dev/null \
          && mv -f "$_pcs_tmp" "$_pcs_file" 2>/dev/null; then
          :
        else
          rm -f "$_pcs_tmp" 2>/dev/null
          _pcs_rc=1
        fi
      fi
    done
  done
  return "$_pcs_rc"
}
# [HS_PARENT_CHILD_SYNC_END]
if ! _hs_parent_child_sync "$RUNDIR/config.cfg"; then
  ui_print " 警告: 父子开关同步写入失败，请检查 $RUNDIR/config.cfg"
fi
chmod 0644 "$RUNDIR/config.cfg" 2>/dev/null
# v2.0.13 补丁: 清除旧版「自动锁 120Hz」残留在系统设置里的强制值。
# 仅清理旧版脚本写入的强制项与临时锁；不动用户自己在显示设置里选的
# user_refresh_rate / miui_refresh_rate / peak_refresh_rate。
ui_print " 正在核验系统设置与旧版残留（请稍候）..."
# v2.3.3：非目标机型首次安装不做 SF 显示模式写入；仅当目标机型或存在旧锁标记时清理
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
grep -q '^FENCE_BATT_MAX_C=' "$RUNDIR/config.cfg" 2>/dev/null || printf 'FENCE_BATT_MAX_C=45\n' >> "$RUNDIR/config.cfg"
# v3.0.3 一次性迁移：将旧版默认 0/0（关闭围栏）恢复为默认游戏锁 120Hz，并将旧默认 FENCE_BATT_MAX_C=42 对齐至 45°C
if [ ! -f "$RUNDIR/.sf_default120_migrated" ]; then
  if grep -q '^GAME_SF_LOCK=0$' "$RUNDIR/config.cfg" 2>/dev/null && grep -q '^PERF_LOCK_HZ=0$' "$RUNDIR/config.cfg" 2>/dev/null; then
    if awk '!/^(GAME_SF_LOCK|PERF_LOCK_HZ)=/' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
      && printf 'GAME_SF_LOCK=1\nPERF_LOCK_HZ=120\n' >> "$RUNDIR/config.cfg.tmp"; then
      if mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg" 2>/dev/null; then
        ui_print " 游戏刷新率围栏已恢复默认锁定 120Hz（可在 App 随时切换或关闭）"
      else
        rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
        ui_print " 警告: 刷新率围栏迁移写入失败，已保留原配置"
      fi
    else
      rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
    fi
  fi
  if grep -q '^FENCE_BATT_MAX_C=42$' "$RUNDIR/config.cfg" 2>/dev/null; then
    if awk '!/^FENCE_BATT_MAX_C=/' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null \
      && printf 'FENCE_BATT_MAX_C=45\n' >> "$RUNDIR/config.cfg.tmp"; then
      mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg" 2>/dev/null || rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
    else
      rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
    fi
  fi
  touch "$RUNDIR/.sf_default120_migrated" 2>/dev/null
fi
for _kv in "GAME_SF_LOCK=1" "PERF_LOCK_HZ=120" "CHG_THERMAL_GAME_C=50" "BYPASS_CHARGE=0" "CHARGE_LIMIT_PCT=0" "SPEED_MODE_LINK=0" "SMART_FPS_OFF=1" "DDR_FLOOR_BOOST=0" "QCOM_GPU_TUNE=1" "QCOM_BUS_BOOST=0" "QCOM_CORE_CTL=0" "KERNEL_TRACE_OFF=0"; do
  _kk=${_kv%%=*}
  grep -q "^${_kk}=" "$RUNDIR/config.cfg" 2>/dev/null || printf '%s\n' "$_kv" >> "$RUNDIR/config.cfg"
done
[ "$_sf_unlock_ok" = "1" ] && rm -f "$RUNDIR/sf.locked" 2>/dev/null
rm -f "$RUNDIR/joyose.suppressed" "$RUNDIR/gamefps.stamp" "$RUNDIR/refresh.stamp" 2>/dev/null
[ "$_rf_fixed" = "1" ] && ui_print " 已清除旧版残留的刷新率强制设置（交还系统默认管理）"
[ -f "$RUNDIR/app_profiles.cfg" ] || printf '# HyperServo 分应用档位配置 (包名=performance|balanced|powersave)\n' > "$RUNDIR/app_profiles.cfg" 2>/dev/null
chmod 0644 "$RUNDIR/app_profiles.cfg" 2>/dev/null
# v2.1.5：安装/升级阶段不再无条件解除 PPM 限制或拉高 CPU 上限。
# 旧版遗留限制交由运行时按 mine 归属记录安全恢复；无法确认归属时让位。
ui_print " 安装阶段保留现有 CPU/PPM 限制，避免覆盖原厂温控与动态限频"
# v2.1.5：安装/升级阶段不主动写入充电控制节点，避免覆盖系统电源策略。
if [ -f "$RUNDIR/config.cfg" ]; then
  if awk '!/^BYPASS_(CHG|MIN_BATT|MAX_BATT)=/' "$RUNDIR/config.cfg" > "$RUNDIR/config.cfg.tmp" 2>/dev/null; then
    if mv -f "$RUNDIR/config.cfg.tmp" "$RUNDIR/config.cfg" 2>/dev/null; then _cfg_mv_ok=1; else _cfg_mv_ok=0; rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null; ui_print " 警告: 配置迁移写入失败，已保留原配置"; fi
  else
    rm -f "$RUNDIR/config.cfg.tmp" 2>/dev/null
  fi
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
elif [ -f "$MODPATH/disable" ] || [ -f "/data/adb/modules/hyperservo/disable" ] || [ -f "/data/adb/modules_update/hyperservo/disable" ]; then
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
[ -f "$MODPATH/bin/hyperservod" ] && chmod 0755 "$MODPATH/bin/hyperservod" 2>/dev/null
[ -f "$MODPATH/system.prop" ] && chmod 0644 "$MODPATH/system.prop"
[ -f "$MODPATH/config.cfg" ] && chmod 0644 "$MODPATH/config.cfg"

ui_print " "
ui_print " 默认档位: auto（按 时间/电量/充电/屏幕/温度/分应用 自动切换）"
ui_print " 配置文件: $RUNDIR/config.cfg"
ui_print " 配套App: com.hyperservo.app（旧App控不了新模块）"
ui_print " 旧用户: 旧App导出配置备份，新App导入即可"
ui_print " 管理命令: su -c 'sh /data/adb/modules/hyperservo/bin/ctl.sh status'"
ui_print " 管理器内点 Action 循环切档，WebUI 支持实时遥测与分应用策略"
ui_print " 重要提醒: 请勿与 Scene 等调度工具同时开启频率控制（双路径会打架）"

# 若当前已开机（如临时 Root 覆盖刷入），仅在未停用时热重启守护；绝不强制启用已停用模块，也不强制 release GPU 顶穿原厂
if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
  sh "$MODPATH/bin/ctl.sh" daemon-stop >/dev/null 2>&1
  if [ "$_had_disabled" = "1" ]; then
    if [ -f "$MODPATH/bin/common.sh" ]; then
      ( . "$MODPATH/bin/common.sh" && bypass_and_fastchg_restore ) </dev/null >/dev/null 2>&1 || true
    fi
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

