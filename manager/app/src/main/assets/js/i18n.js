/* HyperServo Full 3-Language i18n & iOS Language Veil */
(function bindObPrefControls() {
  var _langSwitchTimer1 = null, _langSwitchTimer2 = null;
  function selectAppLang(nextLang) {
    if (!nextLang || nextLang === obPrefState.lang) return;
    var ov = document.getElementById('sgLangOverlay');
    var ovTxt = document.getElementById('sgLangOverlayTxt');
    var msg = nextLang === 'en' ? 'Switched to English' : (nextLang === 'zh-TW' ? '已切換為繁體中文' : '已切换为简体中文');
    if (!ov) {
      applyObLang(nextLang);
      if (typeof toast === 'function') toast(msg);
      return;
    }
    clearTimeout(_langSwitchTimer1);
    clearTimeout(_langSwitchTimer2);
    if (ovTxt) {
      ovTxt.textContent = nextLang === 'en' ? 'Switching…' : (nextLang === 'zh-TW' ? '切換中…' : '切换中…');
    }
    ov.setAttribute('aria-hidden', 'false');
    ov.classList.add('on');
    _langSwitchTimer1 = setTimeout(function () {
      applyObLang(nextLang);
      if (typeof renderGateSummary === 'function' && obStep === 3) {
        try { renderGateSummary(); } catch (e) {}
      }
      _langSwitchTimer2 = setTimeout(function () {
        ov.classList.remove('on');
        ov.setAttribute('aria-hidden', 'true');
        if (typeof toast === 'function') toast(msg);
      }, 210);
    }, 155);
  }
  var langSeg = document.getElementById('obLangSeg');
  if (langSeg) {
    langSeg.onclick = function (e) {
      var btn = e.target && e.target.closest ? e.target.closest('button[data-lang]') : null;
      if (!btn) return;
      selectAppLang(btn.getAttribute('data-lang'));
    };
  }
  document.addEventListener('click', function (e) {
    var seg = e.target && e.target.closest ? e.target.closest('#drawerLangSeg') : null;
    if (!seg) return;
    var btn = e.target.closest('button[data-lang]');
    if (!btn) return;
    selectAppLang(btn.getAttribute('data-lang'));
  });
  document.addEventListener('DOMContentLoaded', function () {
    applyObLang(obPrefState.lang);
  });
  var themeSeg = document.getElementById('obThemeSeg');
  if (themeSeg) {
    themeSeg.onclick = function (e) {
      var btn = e.target && e.target.closest ? e.target.closest('button[data-th]') : null;
      if (!btn) return;
      var m = btn.getAttribute('data-th');
      prefSet('theme', m);
      applyTheme(m);
    };
  }
  var profGrid = document.getElementById('obProfGrid');
  if (profGrid) {
    profGrid.onclick = function (e) {
      var btn = e.target && e.target.closest ? e.target.closest('button[data-prof]') : null;
      if (!btn) return;
      obPrefState.profile = btn.getAttribute('data-prof');
      obPrefState.touched = true;
      syncObPrefControls();
    };
  }
  var swNight = document.getElementById('obSwNight');
  if (swNight) {
    swNight.onclick = function () {
      obPrefState.night = !obPrefState.night;
      obPrefState.touched = true;
      swNight.classList.toggle('on', obPrefState.night);
    };
  }
  var selLang = document.getElementById('selLang');
  if (selLang) {
    selLang.onchange = function () {
      selectAppLang(this.value);
    };
  }

  window.APP_I18N_MAP = {
    '本机模块版本偏旧': { 'en': 'Module version outdated' },
    '，建议升级至 v3.0.4 或更高以启用完整特性': { 'en': ' — upgrade to v3.0.4 or higher for full features' },
    '去更新': { 'en': 'Update' },
    '运行中': { 'en': 'Active' },
    '读取中…': { 'en': 'Loading…' },
    '读取中...': { 'en': 'Loading...' },
    '读取中': { 'en': 'Loading' },
    '守护: —': { 'en': 'Daemon: —' },
    '当前档位': { 'en': 'Profile' },
    '场景自动': { 'en': 'Auto Scene' },
    '场景自动识别': { 'en': 'Auto Scene' },
    '核心 / 电池温度': { 'en': 'CPU / Battery' },
    '温控正常': { 'en': 'Thermal OK' },
    '温控保护中': { 'en': 'Thermal Guard' },
    '电量与功耗': { 'en': 'Battery & Power' },
    '处理器实时负载': { 'en': 'Live CPU & GPU Load' },
    '前台: 无': { 'en': 'FG: None' },
    '能效簇': { 'en': 'Efficiency' },
    '上限 —': { 'en': 'Max —' },
    '性能簇': { 'en': 'Performance' },
    '超大核': { 'en': 'Prime Core' },
    '大核': { 'en': 'Big Core' },
    '中核': { 'en': 'Mid Core' },
    '小核': { 'en': 'Little Core' },
    '调度与设备信息': { 'en': 'Scheduler & Device Info' },
    '调度来源与前台': { 'en': 'Source & Foreground' },
    '电池与屏幕状态': { 'en': 'Battery & Display' },
    '设备平台': { 'en': 'Platform' },
    '模块下载': { 'en': 'Download Module' },
    '官网下载页': { 'en': 'Download Page' },
    '使用教程': { 'en': 'User Guide' },
    '参数与常见问题': { 'en': 'Docs & FAQ' },
    '只读模式：可查看实时硬件遥测，调频与分应用修改已锁定': { 'en': 'Read-only: live telemetry available; tuning & per-app edits locked' },
    '只读模式：模块参数已锁定，外观与更新设置仍可用': { 'en': 'Read-only: module settings locked; appearance & updates available' },
    '快速切换档位': { 'en': 'Quick Profile Switch' },
    '自动': { 'en': 'Auto' },
    '均衡': { 'en': 'Balanced' },
    '省电': { 'en': 'Battery' },
    '性能': { 'en': 'Performance' },
    '手动刷新': { 'en': 'Refresh' },
    '刷新': { 'en': 'Refresh' },
    '2s 实时': { 'en': '2s Live' },
    '5s 刷新': { 'en': '5s Poll' },
    '游戏温控诊断': { 'en': 'Game Thermal Diagnostics' },
    '实时真实节点': { 'en': 'Live Kernel Nodes' },
    '实时频率与温度遥测': { 'en': 'Live Frequency & Thermal Telemetry' },
    '当前温控状态': { 'en': 'Thermal Status' },
    '游戏调度状态': { 'en': 'Game Boost Status' },
    '温度变化趋势': { 'en': 'Thermal Trend' },
    '系统原厂温控': { 'en': 'Stock Thermal' },
    'GPU 频率上限锁定': { 'en': 'GPU Frequency Ceiling' },
    '未锁定': { 'en': 'Unlocked' },
    '模块接管 GPU 调频': { 'en': 'Module GPU Control' },
    '关闭后让位给第三方 GPU 调速器或独立调频模块': { 'en': 'Yield to third-party GPU governor when off' },
    '已让位给第三方 GPU 调速器，模块切档时不再干预任何 GPU 频率节点。': { 'en': 'Yielded to third-party GPU governor; module will not touch GPU nodes.' },
    '临时手动封顶': { 'en': 'Manual Cap' },
    '开启后可自定义最高频率上限，关闭即解除': { 'en': 'Set custom max GPU clock; turn off to release' },
    '应用上限锁定': { 'en': 'Apply Cap' },
    '均衡档 GPU 封顶': { 'en': 'Balanced GPU Cap' },
    '均衡档 GPU 最高频率百分比，默认 70%；0% = 不限': { 'en': 'Balanced-profile GPU ceiling, default 70%; 0% = unlimited' },
    '保存后热重载生效': { 'en': 'Applies on save & reload' },
    '应用均衡封顶': { 'en': 'Apply Balanced Cap' },
    '分应用独立策略': { 'en': 'Per-App Rules' },
    '扫描游戏': { 'en': 'Scan Games' },
    '+ 添加应用': { 'en': '+ Add App' },
    '内核节点自检（只读）': { 'en': 'Kernel Self-Check (Read-Only)' },
    '运行自检 doctor': { 'en': 'Run Doctor' },
    '重载配置 reload': { 'en': 'Reload Config' },
    '自检结果摘要': { 'en': 'Diagnostics Summary' },
    '点击按钮查看输出。': { 'en': 'Tap a button to inspect output.' },
    '模块日志': { 'en': 'Module Log' },
    '场景日志': { 'en': 'Scene Log' },
    'Root 审计': { 'en': 'Root Audit' },
    '全部': { 'en': 'All' },
    '仅告警 / 拦截': { 'en': 'Warn / Block' },
    '当前无异常告警，调度运行正常': { 'en': 'No warnings — scheduler running normally' },
    '点击「刷新日志」加载内容（需在设置开启记录日志）。': { 'en': 'Tap Refresh to load logs (enable logging in Settings first).' },
    '↓ 回到底部': { 'en': '↓ Bottom' },
    '刷新日志': { 'en': 'Refresh' },
    '导出诊断包': { 'en': 'Export Bundle' },
    '脱敏复制': { 'en': 'Copy Masked' },
    '清屏': { 'en': 'Clear' },
    '夜间与省电触发': { 'en': 'Night & Power Saving' },
    '已同步': { 'en': 'Synced' },
    '夜间省电': { 'en': 'Night Power Save' },
    '到达设定时段自动切入省电档': { 'en': 'Switch to Battery profile during night hours' },
    '夜间时段': { 'en': 'Night Window' },
    '低电量阈值 (%)': { 'en': 'Low Battery Threshold (%)' },
    '息屏自动省电': { 'en': 'Screen-Off Power Save' },
    '熄屏后自动进入省电档': { 'en': 'Enter Battery profile when screen turns off' },
    '息屏轻量 Doze': { 'en': 'Screen-Off Light Doze' },
    '息屏未充电时每 2 小时推进一次': { 'en': 'Step light doze every 2h while unplugged' },
    '游戏与充电温控': { 'en': 'Gaming & Charging' },
    '游戏自动加速': { 'en': 'Auto Game Boost' },
    '识别游戏包名自动进入性能档': { 'en': 'Auto-switch to Performance on detected games' },
    '刷新率锁': { 'en': 'Refresh Rate Lock' },
    '默认游戏/性能档锁定 120 Hz，可按需切换或关闭': { 'en': 'Locks 120 Hz in games by default; customize or disable' },
    '关闭（跟随）': { 'en': 'Off (System)' },
    '锁定 60 Hz': { 'en': 'Lock 60 Hz' },
    '锁定 90 Hz': { 'en': 'Lock 90 Hz' },
    '锁定 120 Hz': { 'en': 'Lock 120 Hz' },
    '锁定 144 Hz': { 'en': 'Lock 144 Hz' },
    '锁定 165 Hz': { 'en': 'Lock 165 Hz' },
    '刷新率锁范围': { 'en': 'Refresh Lock Scope' },
    '分应用策略始终优先；选全局可锁日常与省电档': { 'en': 'Per-app rules always win; Global locks daily too' },
    '仅游戏 / 性能档': { 'en': 'Games / Performance Only' },
    '全局亮屏生效': { 'en': 'Global (Screen On)' },
    'MTK 游戏节点联动': { 'en': 'MTK Game Node Link' },
    'FPSGO / GED 余量 / MIgT 场景联动': { 'en': 'FPSGO / GED headroom / MIgT scene link' },
    '游戏防掉档粘滞 (秒)': { 'en': 'Game Hold Hysteresis (s)' },
    '充电时默认档位': { 'en': 'Profile While Charging' },
    '充电电池过热降档 (°C)': { 'en': 'Charge Thermal Step-Down (°C)' },
    '高阶与实验（需签署免责）': { 'en': 'Advanced & Experimental' },
    '开发者模式': { 'en': 'Developer Mode' },
    '高风险': { 'en': 'Advanced' },
    '未开启不应用；关闭将自动还原全部默认安全值': { 'en': 'Inactive until enabled; turning off restores safe defaults' },
    '进入开发者模式': { 'en': 'Open Developer Mode' },
    '温控配置 · 多簇控频 · 恒温充电 · 硬件诊断': { 'en': 'Thermal · Multi-Cluster CPU · Charging · Diagnostics' },
    '系统默认': { 'en': 'Stock' },
    '界面与模块维护': { 'en': 'Appearance & Maintenance' },
    '外观模式': { 'en': 'Theme' },
    '支持自动跟随系统深浅色': { 'en': 'Follows system light/dark mode' },
    '跟随系统': { 'en': 'System' },
    '浅色': { 'en': 'Light' },
    '深色': { 'en': 'Dark' },
    '显示语言': { 'en': 'Display Language' },
    '切换引导页与核心界面显示语言': { 'en': 'Switch interface language' },
    '切换界面显示语言': { 'en': 'Switch interface language' },
    '高级微交互动效': { 'en': 'Rich Motion Effects' },
    '弹簧底栏、呼吸光环、卡片微光与数字跳动': { 'en': 'Spring dock, ambient glow & smooth transitions' },
    '记录运行日志': { 'en': 'Enable Runtime Logs' },
    '排查问题时开启，日常建议关闭': { 'en': 'Enable for debugging; off recommended for daily use' },
    '检查版本更新': { 'en': 'Check for Updates' },
    '配置备份与迁移': { 'en': 'Backup & Migration' },
    '导出备份 (.json)': { 'en': 'Export (.json)' },
    '导入备份': { 'en': 'Import Backup' },
    '维护与还原': { 'en': 'Maintenance & Reset' },
    '复制纯文本配置': { 'en': 'Copy Plain Config' },
    '新手引导': { 'en': 'Onboarding Guide' },
    '启用模块': { 'en': 'Enable Module' },
    '停用模块': { 'en': 'Disable Module' },
    '还原全部改动': { 'en': 'Reset All Changes' },
    '有未保存修改': { 'en': 'Unsaved changes' },
    '放弃': { 'en': 'Discard' },
    '保存': { 'en': 'Save' },
    '取消': { 'en': 'Cancel' },
    '确认': { 'en': 'Confirm' },
    '确定': { 'en': 'OK' },
    '知道了': { 'en': 'Got it' },
    '关闭': { 'en': 'Off' },
    '推荐': { 'en': 'Recommended' },
    '已开启': { 'en': 'On' },
    '已关闭': { 'en': 'Off' },
    '未开启': { 'en': 'Off' },
    '切换调度档位': { 'en': 'Switch Profile' },
    '选择自动场景识别，或手动锁定单一档位': { 'en': 'Use auto scene detection or lock a single profile' },
    '自动（场景守护）': { 'en': 'Auto (Scene Daemon)' },
    '根据前台应用与温度动态切档': { 'en': 'Dynamically adapts to foreground app & thermals' },
    '均衡模式': { 'en': 'Balanced Mode' },
    '日常流畅与续航兼顾': { 'en': 'Smooth daily use & battery balance' },
    '省电模式': { 'en': 'Battery Mode' },
    '压低各簇上限，优先延长续航': { 'en': 'Lower frequency ceilings for longer battery' },
    '性能模式': { 'en': 'Performance Mode' },
    '释放大核与 GPU 性能，仍遵循原厂温控': { 'en': 'Full CPU & GPU headroom within stock thermals' },
    '确认还原全部改动？': { 'en': 'Reset all changes?' },
    '将停止调度守护并恢复 CPU/GPU 频率上限为系统默认状态，已保存的配置不会丢失，随时可重新启用。': { 'en': 'Stops daemon and restores default CPU/GPU ceilings. Saved config stays intact.' },
    '确认还原': { 'en': 'Confirm Reset' },
    '导入配置与分应用备份': { 'en': 'Import Config & Rules Backup' },
    '支持从本地 .json 文件或剪贴板恢复，提交前自动校验': { 'en': 'Restore from local .json file or clipboard with validation' },
    '文件导入 (.json)': { 'en': 'From File (.json)' },
    '剪贴板导入': { 'en': 'From Clipboard' },
    '点击选择本地 .json 备份文件': { 'en': 'Tap to pick a local .json backup file' },
    '支持 HyperServo 导出的标准 JSON 备份': { 'en': 'Supports standard HyperServo JSON backups' },
    '从剪贴板一键读取': { 'en': 'Read from Clipboard' },
    '下一步：确认导入': { 'en': 'Next: Confirm Import' },
    '确认执行此操作？': { 'en': 'Confirm this action?' },
    '一键扫描已装游戏': { 'en': 'Scan Installed Games' },
    '正在识别已安装游戏…': { 'en': 'Scanning installed games…' },
    '批量设为': { 'en': 'Batch set' },
    '性能档': { 'en': 'Performance' },
    '均衡档': { 'en': 'Balanced' },
    '省电档': { 'en': 'Battery' },
    '全选 / 取消': { 'en': 'Select All / None' },
    '批量添加': { 'en': 'Add Selected' },
    '正在连接 GitHub Releases…': { 'en': 'Connecting to GitHub Releases…' },
    '客户端 App': { 'en': 'Manager App' },
    '调度模块': { 'en': 'Core Module' },
    '检测中…': { 'en': 'Checking…' },
    '更新内容': { 'en': 'Release Notes' },
    '正在拉取 leaves-body/HyperServo 最新发布信息…': { 'en': 'Fetching latest release from leaves-body/HyperServo…' },
    '重新检查': { 'en': 'Re-check' },
    '前往官网': { 'en': 'Open Website' },
    '忽略此版本不再提示': { 'en': 'Ignore this version' },
    '选择应用': { 'en': 'Select App' },
    '仅用户': { 'en': 'User Apps' },
    '配置应用策略': { 'en': 'Per-App Policy' },
    '调度档位': { 'en': 'Profile' },
    '刷新率策略': { 'en': 'Refresh Rate' },
    '继承全局': { 'en': 'Inherit Global' },
    '不锁跟随': { 'en': 'Unlocked' },
    '保存规则': { 'en': 'Save Rule' },
    '酷安主页': { 'en': 'CoolApk Profile' },
    '在酷安查看动态与反馈': { 'en': 'Updates & feedback on CoolApk' },
    'GitHub 主页': { 'en': 'GitHub Profile' },
    '@leaves-body · 选择访问方式': { 'en': '@leaves-body · Choose Link' },
    '开发者': { 'en': 'Developer' },
    '核心温度': { 'en': 'CPU Temp' },
    '剩余电量': { 'en': 'Battery' },
    '个性化': { 'en': 'Personalization' },
    '小蝶': { 'en': 'Xiaodie' },
    '显示中': { 'en': 'Shown' },
    '● 显示中': { 'en': '● Shown' },
    '已隐藏': { 'en': 'Hidden' },
    '外观与自定义背景': { 'en': 'Theme & Wallpaper' },
    '已关闭 · 点击设置': { 'en': 'Off · Tap to configure' },
    '工具与支持': { 'en': 'Tools & Support' },
    '导出配置备份': { 'en': 'Export Backup' },
    '保存当前调度与单应用规则': { 'en': 'Save current profile & per-app rules' },
    '导入配置备份': { 'en': 'Import Backup' },
    '从本地 .json 文件恢复': { 'en': 'Restore from local .json file' },
    '客户端与模块最新版本': { 'en': 'Latest App & Module release' },
    '使用教程与引导': { 'en': 'Guide & Onboarding' },
    '档位说明与常见问题': { 'en': 'Profiles & FAQ' },
    '启动 / 刷新守护': { 'en': 'Start / Refresh Daemon' },
    '全部设置': { 'en': 'All Settings' },
    '主页': { 'en': 'Home' },
    '调试': { 'en': 'Tune' },
    '日志': { 'en': 'Logs' },
    '设置': { 'en': 'Settings' },
    '一键场景预设': { 'en': 'Quick Presets' },
    '续航极省': { 'en': 'Max Battery' },
    '游戏满血': { 'en': 'Full Gaming' },
    '推后温控 · 高频稳帧': { 'en': 'Higher thermal ceiling · sustained clocks' },
    '性能与温控': { 'en': 'Performance & Thermals' },
    '系统与诊断': { 'en': 'System & Diagnostics' },
    '安全维护': { 'en': 'Safety & Reset' },
    '温控配置': { 'en': 'Thermal Controls' },
    'CPU 多簇控频': { 'en': 'CPU Cluster Limits' },
    '充电与供电管理': { 'en': 'Charging & Power' },
    '游戏调度底层': { 'en': 'Game Engine Tuning' },
    '守护进程与省电微调': { 'en': 'Daemon & Idle Tuning' },
    '实时硬件诊断': { 'en': 'Live Hardware Info' },
    '恢复全部推荐默认值': { 'en': 'Restore Recommended Defaults' },
    '一键还原温控、多簇、充电与底层开关（保留开发者入口）': { 'en': 'Reset thermal, CPU, charging & low-level tweaks' },
    '开启温控自定义': { 'en': 'Enable Custom Thermals' },
    '关闭时以下参数灰显锁定，保存后自动恢复出厂默认温控': { 'en': 'Parameters locked when off; saving restores stock thermals' },
    '温控档位预设': { 'en': 'Thermal Presets' },
    '系统默认(default)': { 'en': 'Stock (default)' },
    '点击切换 5 档温控配置 · 保留原厂兜底': { 'en': '5 thermal tiers · keeps OEM safety fallback' },
    '温度墙参数': { 'en': 'Thermal Thresholds' },
    '自定义微调': { 'en': 'Custom Fine-Tune' },
    '日常保护': { 'en': 'Daily Guard' },
    '日常硬温控': { 'en': 'Daily Hard Cap' },
    '游戏硬温控': { 'en': 'Game Hard Cap' },
    '电池前置稳帧门': { 'en': 'Battery Pre-Throttle' },
    '日常充电温控': { 'en': 'Charging Thermal' },
    '边充边玩温控': { 'en': 'Charge+Play Thermal' },
    '开启 CPU 控频与调度微调': { 'en': 'Enable CPU Cluster Tuning' },
    '分档位多簇封顶': { 'en': 'Per-Profile Cluster Caps' },
    '游戏稳帧': { 'en': 'Game Sustain' },
    '超大核簇': { 'en': 'Prime Cluster' },
    '大核 / 中核簇': { 'en': 'Big / Mid Cluster' },
    '能效 / 小核簇': { 'en': 'Efficiency Cluster' },
    'GPU 稳帧上限': { 'en': 'GPU Sustain Cap' },
    '核心护栏': { 'en': 'Core Guardrails' },
    '能效簇硬下限 (CPU_FLOOR_MHZ)': { 'en': 'Efficiency Floor (CPU_FLOOR_MHZ)' },
    '1400 (推荐)': { 'en': '1400 (Rec)' },
    'MTK PPM 第二道锁': { 'en': 'MTK PPM Secondary Lock' },
    '叠加硬件限频围栏，防止厂商调度顶穿': { 'en': 'Extra hardware ceiling guard on MTK' },
    '调度与绑核微调': { 'en': 'Cpuset & Rate Tuning' },
    '后台绑核 (CPUSET_SYSBG)': { 'en': 'Background Cpuset (CPUSET_SYSBG)' },
    '自动避超大核(推荐)': { 'en': 'Auto avoid prime (Rec)' },
    '0-3 仅能效核': { 'en': '0-3 Efficiency only' },
    '0-6 避超大核': { 'en': '0-6 Avoid prime' },
    '0-7 不限制': { 'en': '0-7 Unrestricted' },
    '省电升频迟滞 (POWERSAVE_UP_RATE_US)': { 'en': 'Powersave Up-Rate Limit' },
    '0 默认': { 'en': '0 Default' },
    '电池温度闭环快充': { 'en': 'Thermal-Loop Fast Charging' },
    '开启恒温充电加速': { 'en': 'Enable Thermal Fast Charge' },
    '目标电池温度上限（带 2°C 回差）': { 'en': 'Target battery ceiling (2°C hysteresis)' },
    '电池温度上限 (FAST_CHG_MAX_C)': { 'en': 'Battery Temp Cap (FAST_CHG_MAX_C)' },
    '39°C 保守': { 'en': '39°C Cool' },
    '40°C 清凉': { 'en': '40°C Mild' },
    '42°C 推荐': { 'en': '42°C Rec' },
    '44°C 激进': { 'en': '44°C Fast' },
    '46°C 背夹': { 'en': '46°C Cooler' },
    '旁路供电与电池寿命保护': { 'en': 'Bypass Charging & Battery Health' },
    '游戏旁路供电': { 'en': 'Gaming Bypass Charging' },
    '充电上限保护 (CHARGE_LIMIT_PCT)': { 'en': 'Charge Limit (CHARGE_LIMIT_PCT)' },
    '80% 护电池': { 'en': '80% Health' },
    '85% 均衡': { 'en': '85% Balanced' },
    '游戏调度与稳帧': { 'en': 'Game Engine & Frame Pacing' },
    'MTK 游戏引擎联动': { 'en': 'MTK Game Engine Link' },
    '游戏温和稳帧档': { 'en': 'Gentle Game Sustain' },
    '压制 Joyose 策略': { 'en': 'Suppress Joyose' },
    '高耗电': { 'en': 'High Power' },
    'HyperOS 系统联动': { 'en': 'HyperOS System Hooks' },
    'HyperOS 原生性能模式联动': { 'en': 'HyperOS Native Speed Mode' },
    '禁用智能动态刷新率': { 'en': 'Disable Smart Dynamic FPS' },
    '天玑 DDR 内存总线地板': { 'en': 'Dimensity DDR Bus Floor' },
    '轮询周期': { 'en': 'Polling Interval' },
    '亮屏轮询间隔 (POLL_SCREEN_ON)': { 'en': 'Screen-On Poll (POLL_SCREEN_ON)' },
    '15s (默认)': { 'en': '15s (Default)' },
    '息屏轮询间隔 (POLL_SCREEN_OFF)': { 'en': 'Screen-Off Poll (POLL_SCREEN_OFF)' },
    '120s (默认)': { 'en': '120s (Default)' },
    '息屏轻量 Doze 维护': { 'en': 'Screen-Off Light Doze' },
    '关闭后台 Wi-Fi / 蓝牙扫描': { 'en': 'Disable Background Wi-Fi/BT Scan' },
    '待机内核追踪与日志降噪': { 'en': 'Idle Kernel Trace & Log Noise Reduction' },
    '内存与 ZRAM 调校': { 'en': 'Memory & ZRAM Tuning' },
    '开启内存与 ZRAM 调校': { 'en': 'Enable ZRAM Tuning' },
    'ZRAM 压缩倾向 (ZRAM_SWAPPINESS)': { 'en': 'ZRAM Swappiness' },
    '30 强保后台': { 'en': '30 Keep BG' },
    '60 系统默认': { 'en': '60 Default' },
    '80 均衡压缩': { 'en': '80 Balanced' },
    '100 激进压缩': { 'en': '100 Aggressive' },
    'CPU 多簇与 GPU 实时状态': { 'en': 'Live CPU Clusters & GPU' },
    'CPU 簇': { 'en': 'CPU Clusters' },
    '温区、内存与充电加速状态': { 'en': 'Thermals, RAM & Fast Charge' },
    'SoC / 硬温控传感器': { 'en': 'SoC / Hard Thermal Sensor' },
    '电池温度 / 恒温快充': { 'en': 'Battery Temp / Fast Charge' },
    '恒温加速未激活': { 'en': 'Fast charge inactive' },
    '物理内存 RAM': { 'en': 'Physical RAM' },
    '前台识别与 MTK 调度节点': { 'en': 'Foreground & Engine Nodes' },
    '当前前台应用': { 'en': 'Foreground App' },
    'MTK 底层调度节点状态': { 'en': 'Low-Level Engine Node Status' },
    '应用当前页修改并热重载': { 'en': 'Apply & Hot Reload' },
    '高风险操作与免责声明': { 'en': 'Advanced Risk Disclaimer' },
    '返回重选': { 'en': 'Go Back' },
    '自担风险，启用': { 'en': 'Accept Risk & Enable' },
    '松手抱住主卡': { 'en': 'Release to dock on card' },
    '实时效果预览': { 'en': 'Live Preview' },
    '未启用背景': { 'en': 'Wallpaper Off' },
    '拖动下方滑条实时看毛玻璃与模糊变化': { 'en': 'Drag sliders to preview glass blur' },
    '自定义背景': { 'en': 'Custom Wallpaper' },
    '启用自定义背景图片': { 'en': 'Enable Custom Wallpaper' },
    '开启后可从相册选图并自动启用毛玻璃卡片': { 'en': 'Pick an image from gallery with frosted glass cards' },
    '未选图': { 'en': 'None' },
    '尚未选择背景图片': { 'en': 'No wallpaper selected' },
    '选择背景图片': { 'en': 'Choose Image' },
    '清除图片': { 'en': 'Clear Image' },
    '调整显示效果': { 'en': 'Visual Adjustments' },
    '背景模糊度': { 'en': 'Background Blur' },
    '卡片不透明度（毛玻璃）': { 'en': 'Card Opacity (Glass)' },
    '背景护眼蒙版': { 'en': 'Dim Overlay' },
    '停靠方式': { 'en': 'Dock Mode' },
    '主卡坐姿': { 'en': 'Hero Card' },
    '底栏坐姿': { 'en': 'Bottom Dock' },
    '自由拖拽': { 'en': 'Free Drag' },
    '绿卡前后': { 'en': 'Card Layer' },
    '随机互动': { 'en': 'Auto Mix' },
    '在卡片前': { 'en': 'In Front' },
    '后方趴着': { 'en': 'Behind' },
    '体型大小': { 'en': 'Size' },
    '小巧 68': { 'en': 'Small 68' },
    '标准 84': { 'en': 'Standard 84' },
    '偏大 104': { 'en': 'Large 104' },
    '互动偏好': { 'en': 'Interaction' },
    '拖拽磁吸吸附': { 'en': 'Magnetic Snap' },
    '安静模式': { 'en': 'Quiet Mode' },
    '只做动作，不冒文字气泡': { 'en': 'Animations only, no speech bubbles' },
    '伙伴库': { 'en': 'Companion Packs' },
    '夜间省电时段': { 'en': 'Night Power-Save Window' },
    '实时遥测 · GPU 限频 · 分应用规则': { 'en': 'Live Telemetry · GPU Ceiling · Per-App Rules' },
    '模块写入记录与场景切档历史': { 'en': 'Module Writes & Scene Switch History' },
    '温控阈值 · 省电规则 · 维护': { 'en': 'Thermal Thresholds · Power Rules · Maintenance' },
    '实时日志 · 场景轨迹 · 审计追踪': { 'en': 'Live Logs · Scene Trace · Root Audit' },
    '模块日志 · 场景切换 · 审计追踪': { 'en': 'Module Logs · Scene Trace · Root Audit' },
    '场景规则 · 刷新率 · 开发者模式': { 'en': 'Scenes · Refresh Rate · Developer Mode' },
    '夜间省电 · 游戏加速 · 备份维护': { 'en': 'Night Save · Game Boost · Maintenance' },
    '开始': { 'en': 'Start' },
    '结束': { 'en': 'End' },
    '时': { 'en': 'H' },
    '分': { 'en': 'M' },

    // === Complete Coverage: Telemetry Diagnostics, Settings, Dev Mode, Xiaodie & Placeholders ===
    '正常': { en: 'Normal', 'zh-TW': '正常' },
    '预警': { en: 'Warning', 'zh-TW': '預警' },
    '保护': { en: 'Protected', 'zh-TW': '保護' },
    '传感器未知': { en: 'Sensor Unknown', 'zh-TW': '感測器未知' },
    '未在游戏中': { en: 'Not in Game', 'zh-TW': '未在遊戲中' },
    '正常满血': { en: 'Full Speed', 'zh-TW': '正常滿血' },
    '渐进稳帧': { en: 'Steady FPS', 'zh-TW': '漸進穩幀' },
    '热保护降档': { en: 'Thermal Step-Down', 'zh-TW': '熱保護降檔' },
    '原厂运行正常': { en: 'Stock Normal', 'zh-TW': '原廠運行正常' },
    '原厂限频中': { en: 'Stock Throttling', 'zh-TW': '原廠限頻中' },
    '未知': { en: 'Unknown', 'zh-TW': '未知' },
    '稳定': { en: 'Stable', 'zh-TW': '穩定' },
    '默认温控 · 默认多簇': { en: 'Stock Thermals · Default Clusters', 'zh-TW': '預設溫控 · 預設多簇' },
    '默认安全': { en: 'Safe Default', 'zh-TW': '預設安全' },
    '清爽控温 · 降频省电': { en: 'Cool Thermals · Lower Clocks', 'zh-TW': '清爽控溫 · 降頻省電' },
    '日常顺滑': { en: 'Daily Smooth', 'zh-TW': '日常順滑' },
    '均衡温控 · 强保后台': { en: 'Balanced · Keep Background', 'zh-TW': '均衡溫控 · 強保背景' },
    '快充默认 · 旁路关 · 上限关': { en: 'Default Charge · Bypass Off · Limit Off', 'zh-TW': '快充預設 · 旁路關 · 上限關' },
    '温和稳帧开 · 性能模式关 · 防降刷开': { en: 'Steady FPS On · Perf Mode Off · Anti-Drop On', 'zh-TW': '溫和穩幀開 · 效能模式關 · 防降刷開' },
    '已关闭模块主动温控与充电降频，仅保留 100°C 防烧兜底。高负载游戏强烈建议搭配散热背夹使用。': { en: 'Active thermal & charge throttling disabled; only 100°C emergency guard remains. Use an external cooler for heavy gaming.', 'zh-TW': '已關閉模組主動溫控與充電降頻，僅保留 100°C 防燒兜底。高負載遊戲強烈建議搭配散熱背夾使用。' },
    'CHG_THERMAL_C (0=关闭)': { en: 'CHG_THERMAL_C (0 = Off)', 'zh-TW': 'CHG_THERMAL_C (0=關閉)' },
    '滑块已锁定防误触 · 点击右上角「自定义微调」展开调节': { en: 'Sliders locked · Tap "Customize" at top right to adjust', 'zh-TW': '滑桿已鎖定防誤觸 · 點擊右上角「自訂微調」展開調整' },
    '关闭时以下参数灰显锁定，保存后恢复推荐多簇封顶与绑核策略': { en: 'Parameters locked when off; saving restores recommended cluster caps & cpuset', 'zh-TW': '關閉時以下參數灰顯鎖定，儲存後恢復推薦多簇封頂與綁核策略' },
    '说明：模块自动识别当前芯片 2 / 3 / 4 个硬件调频簇（cpufreq policy）并按比例控频；后台绑核可限制系统杂项任务抢占超大核。': { en: 'Note: Auto-detects 2/3/4 hardware cpufreq policies and scales caps proportionally; background cpuset keeps system tasks off prime cores.', 'zh-TW': '說明：模組自動識別目前晶片 2 / 3 / 4 個硬體調頻簇（cpufreq policy）並按比例控頻；背景綁核可限制系統雜項任務搶佔超大核。' },
    '非游戏充电且低于目标温度时放宽亮屏温控并降低 SoC 发热，减少高功率快充掉档': { en: 'Relaxes screen-on thermal limit and reduces SoC heat during non-game charging below target temp to sustain fast charging', 'zh-TW': '非遊戲充電且低於目標溫度時放寬亮屏溫控並降低 SoC 發熱，減少高功率快充掉檔' },
    '安全说明：电池达到上限温度、拔掉充电线、进入游戏或关闭开发者模式时，模块会立即还原系统原始温控节点，绝不长期锁死。': { en: 'Safety: Restores original system thermal nodes immediately upon reaching temp cap, unplugging, entering a game, or disabling Developer Mode.', 'zh-TW': '安全說明：電池達到上限溫度、拔掉充電線、進入遊戲或關閉開發者模式時，模組會立即還原系統原始溫控節點，絕不長期鎖死。' },
    '插电玩游戏时只供主板不给电池充电，显著降温并减少降频（已检测到内核节点支持）': { en: 'Powers motherboard directly without charging battery during plugged-in gaming, reducing heat and throttling (kernel node supported)', 'zh-TW': '插電玩遊戲時只供主機板不給電池充電，顯著降溫並減少降頻（已偵測到核心節點支援）' },
    '充至设定电量自动暂停输入（低于上限 2% 恢复），拔线或关闭开关后立即交还系统充电管理。': { en: 'Pauses charging at target level (resumes 2% below); hands control back to system immediately when unplugged or turned off.', 'zh-TW': '充至設定電量自動暫停輸入（低於上限 2% 恢復），拔線或關閉開關後立即交還系統充電管理。' },
    '非游戏关 FPSGO / 降 GED 余量省电，游戏自动恢复': { en: 'Disables FPSGO / lowers GED margin off-game for power saving; auto-restores in games', 'zh-TW': '非遊戲關 FPSGO / 降 GED 餘量省電，遊戲自動恢復' },
    '触达保护温度时温和限频，延缓撞原厂温控墙': { en: 'Gently caps clocks at guard temp to delay hitting stock thermal wall', 'zh-TW': '觸達保護溫度時溫和限頻，延緩撞原廠溫控牆' },
    '默认关；开启后减少游戏被云控暗压帧率': { en: 'Off by default; reduces cloud-throttled frame rate drops in games', 'zh-TW': '預設關；開啟後減少遊戲被雲控暗壓幀率' },
    '进入性能/游戏档同步开启系统 speed_mode，切回自动还原': { en: 'Enables system speed_mode in Performance/Game profile; auto-restores on exit', 'zh-TW': '進入效能/遊戲檔同步開啟系統 speed_mode，切回自動還原' },
    '性能档写 is_smart_fps=0，防止系统偷偷将高刷压回 60Hz': { en: 'Sets is_smart_fps=0 in Performance profile to prevent silent 60Hz drop', 'zh-TW': '效能檔寫 is_smart_fps=0，防止系統偷偷將高刷壓回 60Hz' },
    '游戏/性能档温和抬升 dvfsrc 带宽下限，减少重场景加载顿挫': { en: 'Gently raises dvfsrc memory bandwidth floor in Game/Performance to reduce stutter', 'zh-TW': '遊戲/效能檔溫和抬升 dvfsrc 頻寬下限，減少重場景載入頓挫' },
    '后台与休眠微调': { en: 'Background & Sleep Tuning', 'zh-TW': '背景與休眠微調' },
    '未充电息屏时每 2 小时触发一次轻度休眠': { en: 'Triggers light Doze every 2 hours while unplugged with screen off', 'zh-TW': '未充電息屏時每 2 小時觸發一次輕度休眠' },
    '降低待机唤醒频率（SCAN_TWEAK）': { en: 'Reduces standby wakeup frequency (SCAN_TWEAK)', 'zh-TW': '降低待機喚醒頻率（SCAN_TWEAK）' },
    '关闭 tracing_on、降低 printk 级别并停用启动日志采集（关闭即还原）': { en: 'Disables tracing_on, lowers printk level & boot logging (restores when off)', 'zh-TW': '關閉 tracing_on、降低 printk 級別並停用啟動日誌採集（關閉即還原）' },
    '关闭时还原系统原始 vm.swappiness，开启后按所选策略接管压缩倾向': { en: 'Restores stock vm.swappiness when off; applies selected compression profile when on', 'zh-TW': '關閉時還原系統原始 vm.swappiness，開啟後按所選策略接管壓縮傾向' },
    '数值越低越少将后台压入 ZRAM（后台留存更稳）；数值越高越积极回收物理内存，适合重载多开。': { en: 'Lower values keep more background apps in RAM; higher values reclaim memory aggressively for heavy multitasking.', 'zh-TW': '數值越低越少將背景壓入 ZRAM（背景留存更穩）；數值越高越積極回收實體記憶體，適合重載多開。' },
    '恒温快充未激活': { en: 'Thermal Fast Charge Inactive', 'zh-TW': '恆溫快充未啟用' },
    'dumpsys 轮询': { en: 'dumpsys Polling', 'zh-TW': 'dumpsys 輪詢' },
    '1. 硬件与发热风险：': { en: '1. Hardware & Thermal Risk:', 'zh-TW': '1. 硬體與發熱風險：' },
    '开发者模式允许修改温控保护阈值、CPU 多簇频率上限、恒温充电加速与底层调度策略。不当参数可能导致机身严重发热、电池加速老化、续航骤降、卡顿死机或异常重启。': { en: 'Developer Mode lets you modify thermal thresholds, CPU cluster caps, thermal fast charge, and low-level governor policies. Improper settings may cause overheating, battery wear, poor battery life, freezes, or reboots.', 'zh-TW': '開發者模式允許修改溫控保護閾值、CPU 多簇頻率上限、恆溫充電加速與底層排程策略。不當參數可能導致機身嚴重發熱、電池加速老化、續航驟降、卡頓當機或異常重啟。' },
    '2. 责任自负：': { en: '2. Use at Your Own Risk:', 'zh-TW': '2. 責任自負：' },
    '所有进阶调校均为用户主动触发的个人行为。': { en: 'All advanced tuning actions are initiated solely by the user.', 'zh-TW': '所有進階調校均為使用者主動觸發的個人行為。' },
    '作者不对因使用开发者模式造成的任何设备发热、硬件损耗、保修失效、数据丢失或直接/间接损失承担责任。': { en: 'The author is not liable for overheating, hardware wear, voided warranty, data loss, or any direct/indirect damages.', 'zh-TW': '作者不對因使用開發者模式造成的任何裝置發熱、硬體損耗、保固失效、資料遺失或直接/間接損失承擔責任。' },
    '3. 一键复原：': { en: '3. One-Tap Reset:', 'zh-TW': '3. 一鍵復原：' },
    '关闭开发者模式将自动恢复全部推荐默认值；若遇异常，也可在 KernelSU / Magisk 中停用模块并重启。': { en: 'Turning off Developer Mode restores all recommended defaults; if issues occur, disable the module in KernelSU / Magisk and reboot.', 'zh-TW': '關閉開發者模式將自動恢復全部推薦預設值；若遇異常，也可在 KernelSU / Magisk 中停用模組並重啟。' },
    '我已完整阅读并理解上述风险，自愿承担全部后果，不向作者追责': { en: 'I have read and understood these risks and accept full responsibility', 'zh-TW': '我已完整閱讀並理解上述風險，自願承擔全部後果，不向作者追責' },
    '确认启用「丧心病狂」温控？': { en: 'Enable "Extreme" Thermal Mode?', 'zh-TW': '確認啟用「喪心病狂」溫控？' },
    '该档位将关闭模块主动温控与充电降频，仅保留 100°C 防烧兜底。': { en: 'This disables active module thermal & charging throttling, keeping only the 100°C safety guard.', 'zh-TW': '該檔位將關閉模組主動溫控與充電降頻，僅保留 100°C 防燒兜底。' },
    '请务必配合散热背夹使用': { en: 'External cooler strongly recommended', 'zh-TW': '請務必配合散熱背夾使用' },
    '，切勿在无散热条件下长时间高负载游戏或边充边玩。': { en: ' — avoid prolonged heavy gaming or charging-while-playing without cooling.', 'zh-TW': '，切勿在無散熱條件下長時間高負載遊戲或邊充邊玩。' },
    '点这里可一键关闭 / 开启小蝶': { en: 'Tap here to toggle Xiaodie on/off', 'zh-TW': '點這裡可一鍵關閉 / 開啟小蝶' },
    '点小蝶或绿卡试互动': { en: 'Tap Xiaodie or hero card to interact', 'zh-TW': '點小蝶或綠卡試互動' },
    '点击绿卡切换前/后预览': { en: 'Tap hero card to toggle front/back preview', 'zh-TW': '點擊綠卡切換前/後預覽' },
    '坐抱枕': { en: 'Sit', 'zh-TW': '坐抱枕' },
    '待机': { en: 'Idle', 'zh-TW': '待機' },
    '挥手': { en: 'Wave', 'zh-TW': '揮手' },
    '弹跳': { en: 'Bounce', 'zh-TW': '彈跳' },
    '趴着': { en: 'Peek', 'zh-TW': '趴著' },
    '睡觉': { en: 'Sleep', 'zh-TW': '睡覺' },
    '工作': { en: 'Work', 'zh-TW': '工作' },
    '比心': { en: 'Heart', 'zh-TW': '比心' },
    '自由拖拽靠近绿卡或底栏自动抱住': { en: 'Auto-snaps to hero card or dock when dragged near', 'zh-TW': '自由拖曳靠近綠卡或底欄自動抱住' },
    '支持 .zip / PNG': { en: 'Supports .zip / PNG', 'zh-TW': '支援 .zip / PNG' },
    '导入宠物包': { en: 'Import Pet Pack', 'zh-TW': '匯入寵物包' },
    '自由拖拽时靠近绿色主卡或底栏边缘会自动磁吸抱住；已吸附时按住拖开即可脱离。长按导入的宠物可删除。': { en: 'Snaps automatically near the hero card or dock when dragged; drag away to detach. Long-press imported pets to remove.', 'zh-TW': '自由拖曳時靠近綠色主卡或底欄邊緣會自動磁吸抱住；已吸附時按住拖開即可脫離。長按匯入的寵物可刪除。' },
    '自定义像素 / 宠物包怎么制作？': { en: 'How to make a custom pixel / pet pack?', 'zh-TW': '自訂像素 / 寵物包怎麼製作？' },
    '支持直接导入': { en: 'Directly import a ', 'zh-TW': '支援直接匯入' },
    '.zip 宠物包': { en: '.zip pet pack', 'zh-TW': '.zip 寵物包' },
    '或': { en: ' or ', 'zh-TW': '或' },
    '多选透明底 PNG / WebP 图片': { en: 'multiple transparent PNG / WebP images', 'zh-TW': '多選透明底 PNG / WebP 圖片' },
    '文件命名': { en: 'File Naming', 'zh-TW': '檔案命名' },
    '：压缩包内放透明底图片，按动作命名为': { en: ': Place transparent images in the zip named by pose: ', 'zh-TW': '：壓縮包內放透明底圖片，按動作命名為' },
    '（待机）、': { en: ' (idle), ', 'zh-TW': '（待機）、' },
    '（挥手）、': { en: ' (wave), ', 'zh-TW': '（揮手）、' },
    '（弹跳）、': { en: ' (bounce), ', 'zh-TW': '（彈跳）、' },
    '（坐姿），可选': { en: ' (sit); optional: ', 'zh-TW': '（坐姿），可選' },
    '；缺省动作会自动复用已有图片。': { en: '; missing poses reuse available images.', 'zh-TW': '；缺省動作會自動複用已有圖片。' },
    '像素画导出建议': { en: 'Pixel Art Export Tips', 'zh-TW': '像素畫匯出建議' },
    '：画布保持纯透明底（推荐': { en: ': Keep canvas transparent (recommended ', 'zh-TW': '：畫布保持純透明底（推薦' },
    '等竖版比例），放大导出时请选': { en: ' portrait ratio); when upscaling, use ', 'zh-TW': '等豎版比例），放大匯出時請選' },
    '最近邻（无抗锯齿/关闭平滑）': { en: 'Nearest Neighbor (no anti-aliasing)', 'zh-TW': '最近鄰（無抗鋸齒/關閉平滑）' },
    '，避免产生半透明灰边；导入后会自动按 Canvas 1:1 点对点锐利渲染。': { en: ' to avoid gray fringes; rendered crisp 1:1 on Canvas after import.', 'zh-TW': '，避免產生半透明灰邊；匯入後會自動按 Canvas 1:1 點對點銳利渲染。' },
    '点击下方按钮从相册选图，自动压缩本地保存': { en: 'Tap below to pick from gallery; compressed and saved locally', 'zh-TW': '點擊下方按鈕從相簿選圖，自動壓縮本地儲存' },
    '搜索已配置的应用名称或包名…': { en: 'Search configured app name or package…', 'zh-TW': '搜尋已設定的應用程式名稱或套件名…' },
    '在此粘贴 JSON 备份文本…': { en: 'Paste JSON backup text here…', 'zh-TW': '在此貼上 JSON 備份文字…' },
    '搜索应用名称或包名…': { en: 'Search app name or package…', 'zh-TW': '搜尋應用程式名稱或套件名…' },

    // === Onboarding Step 3 Help Boxes, States & Check Rows ===
    '调度守护进程暂未运行': { en: 'Scheduler Daemon Not Running', 'zh-TW': '排程守護進程暫未運行' },
    '模块文件完整且处于启用状态，但后台调度守护尚未拉起。点击下方可立即启动，或直接进入控制台后再开启。': { en: 'Module files are intact and enabled, but the background scheduler daemon is stopped. Start it below or enter the console first.', 'zh-TW': '模組檔案完整且處於啟用狀態，但背景排程守護尚未拉起。點擊下方可立即啟動，或直接進入控制台後再開啟。' },
    '一键启动守护进程': { en: 'Start Daemon Now', 'zh-TW': '一鍵啟動守護進程' },
    '正在启动守护…': { en: 'Starting daemon…', 'zh-TW': '正在啟動守護…' },
    '下载新版模块': { en: 'Download Latest Module', 'zh-TW': '下載新版模組' },
    '查看更新说明': { en: 'Release Notes', 'zh-TW': '查看更新說明' },
    '快捷启用 HyperServo 模块': { en: 'Quick-Enable HyperServo Module', 'zh-TW': '快捷啟用 HyperServo 模組' },
    '一键启用模块并重检': { en: 'Enable Module & Re-check', 'zh-TW': '一鍵啟用模組並重檢' },
    '正在启用…': { en: 'Enabling…', 'zh-TW': '正在啟用…' },
    '启用模块后将自动解锁切档、限频与分应用策略': { en: 'Enabling the module unlocks profile switching, frequency caps & per-app rules', 'zh-TW': '啟用模組後將自動解鎖切檔、限頻與分應用策略' },
    '缺少 Root 运行环境': { en: 'Root Environment Missing', 'zh-TW': '缺少 Root 運行環境' },
    '未检测到客户端 Root Shell 桥接接口，无法进入': { en: 'Client Root Shell bridge not detected — cannot continue', 'zh-TW': '未偵測到用戶端 Root Shell 橋接介面，無法進入' },
    '无 Root 环境，禁止进入': { en: 'No Root Environment', 'zh-TW': '無 Root 環境，禁止進入' },
    '请在 Xiaomi / Redmi / POCO 设备上通过 HyperServo 客户端打开': { en: 'Open inside the HyperServo app on a Xiaomi / REDMI / POCO device', 'zh-TW': '請在 Xiaomi / REDMI / POCO 裝置上透過 HyperServo 用戶端開啟' },
    '请在客户端内运行': { en: 'Run Inside HyperServo App', 'zh-TW': '請在用戶端內運行' },
    '当前环境未注入 Root Shell 接口（ksu.exec）。请安装 HyperServo 客户端并授予 Root 权限。': { en: 'No Root Shell bridge (ksu.exec) detected. Install HyperServo Manager and grant Root access.', 'zh-TW': '目前環境未注入 Root Shell 介面（ksu.exec）。請安裝 HyperServo 用戶端並授予 Root 權限。' },
    '需要 Root 权限': { en: 'Root Access Required', 'zh-TW': '需要 Root 權限' },
    '未获取到超级用户权限，暂不允许进入控制台': { en: 'Superuser permission not granted — console access blocked', 'zh-TW': '未獲取到超級使用者權限，暫不允許進入控制台' },
    '未授权 Root，禁止进入': { en: 'Root Permission Required', 'zh-TW': '未授權 Root，禁止進入' },
    '授权后切回本应用将自动重新检测': { en: 'Return to this app after granting permission to auto re-check', 'zh-TW': '授權後切回本應用將自動重新偵測' },
    '如何授予 Root 权限？': { en: 'How to Grant Root Access?', 'zh-TW': '如何授予 Root 權限？' },
    '点击「打开 Root 管理器」，在超级用户列表中允许 HyperServo 获取 Root 权限（临时 Root 同样支持），授权后切回本应用即可自动重新检测。': { en: 'Tap "Open Root Manager" and allow HyperServo in the superuser list (temporary Root supported). Return here to re-check automatically.', 'zh-TW': '點擊「開啟 Root 管理器」，在超級使用者清單中允許 HyperServo 獲取 Root 權限（臨時 Root 同樣支援），授權後切回本應用即可自動重新偵測。' },
    '打开 Root 管理器': { en: 'Open Root Manager', 'zh-TW': '開啟 Root 管理器' },
    '查看 Root 教程': { en: 'Root Guide', 'zh-TW': '查看 Root 教學' },
    '以只读模式进入（仅查看数据）': { en: 'Enter Read-Only Mode', 'zh-TW': '以唯讀模式進入（僅查看資料）' },
    '刷入 HyperServo 模块并重启即可解锁全部控制功能': { en: 'Flash the HyperServo module and reboot to unlock full control', 'zh-TW': '刷入 HyperServo 模組並重啟即可解鎖全部控制功能' },
    '尚未安装 HyperServo 调度模块': { en: 'HyperServo Module Not Installed', 'zh-TW': '尚未安裝 HyperServo 排程模組' },
    '未在 /data/adb/modules/hyperservo/ 检测到模块文件。你可以先以只读模式体验界面和实时硬件遥测，或前往下载最新模块刷入。': { en: 'Module files not found in /data/adb/modules/hyperservo/. You can preview live telemetry in Read-Only mode or download and flash the module.', 'zh-TW': '未在 /data/adb/modules/hyperservo/ 偵測到模組檔案。你可以先以唯讀模式體驗介面與即時硬體遙測，或前往下載最新模組刷入。' },
    '前往下载模块': { en: 'Download Module', 'zh-TW': '前往下載模組' },
    '查看刷入教程': { en: 'Install Guide', 'zh-TW': '查看刷入教學' },
    'Root 请求被拒绝或超时，请授权后重试': { en: 'Root request denied or timed out — grant access and retry', 'zh-TW': 'Root 請求被拒絕或逾時，請授權後重試' },
    '无 Root 权限，无法核验模块状态': { en: 'No Root access — unable to verify module', 'zh-TW': '無 Root 權限，無法核驗模組狀態' },
    '无 Root 权限，无法访问模块目录': { en: 'No Root access — unable to access module directory', 'zh-TW': '無 Root 權限，無法存取模組目錄' },
    '无法检测守护进程': { en: 'Unable to check daemon', 'zh-TW': '無法偵測守護進程' },
    '无法读取守护进程状态': { en: 'Unable to read daemon status', 'zh-TW': '無法讀取守護進程狀態' },
    '未检测到客户端 Root Shell 接口': { en: 'Client Root Shell bridge not found', 'zh-TW': '未偵測到用戶端 Root Shell 介面' },
    '等待核验守护进程状态…': { en: 'Waiting to check daemon status…', 'zh-TW': '等待核驗守護進程狀態…' },
    '等待检测 LSPosed 前台通道…': { en: 'Waiting to check LSPosed hook…', 'zh-TW': '等待偵測 LSPosed 前景通道…' },
    '未授权': { en: 'Denied', 'zh-TW': '未授權' },
    '未通过': { en: 'Failed', 'zh-TW': '未通過' },
    '未运行': { en: 'Stopped', 'zh-TW': '未運行' },
    '检测中': { en: 'Checking', 'zh-TW': '偵測中' },
    '待检测': { en: 'Pending', 'zh-TW': '待偵測' },
    '可选': { en: 'Optional', 'zh-TW': '可選' },

    // === All Internal Toasts & Button States ===
    '保存并重载中…': { en: 'Saving & reloading…', 'zh-TW': '儲存並重載中…' },
    '执行中，请稍候…': { en: 'Working, please wait…', 'zh-TW': '執行中，請稍候…' },
    '已刷新硬件诊断': { en: 'Hardware diagnostics refreshed', 'zh-TW': '已重新整理硬體診斷' },
    '已复制': { en: 'Copied', 'zh-TW': '已複製' },
    '复制失败': { en: 'Copy failed', 'zh-TW': '複製失敗' },
    '链接暂未配置，请提供链接后写入': { en: 'Link not configured yet', 'zh-TW': '連結暫未設定' },
    '已开启高级微交互动效': { en: 'Rich motion effects enabled', 'zh-TW': '已開啟進階微互動動效' },
    '已切换极简零动画': { en: 'Reduced motion enabled', 'zh-TW': '已切換極簡零動畫' },
    '只读模式：请先安装 HyperServo 模块后再修改': { en: 'Read-Only Mode: Install the HyperServo module first', 'zh-TW': '唯讀模式：請先安裝 HyperServo 模組後再修改' },
    '只读模式：模块已停用，请先启用模块': { en: 'Read-Only Mode: Enable the module first', 'zh-TW': '唯讀模式：模組已停用，請先啟用模組' },
    '操作进行中，请稍候': { en: 'Action in progress, please wait', 'zh-TW': '操作進行中，請稍候' },
    '已刷新': { en: 'Refreshed', 'zh-TW': '已重新整理' },
    '正在关闭 GPU 接管，请稍候…': { en: 'Disabling GPU control…', 'zh-TW': '正在關閉 GPU 接管，請稍候…' },
    '已关闭模块 GPU 接管': { en: 'Module GPU control disabled', 'zh-TW': '已關閉模組 GPU 接管' },
    '已开启模块 GPU 接管': { en: 'Module GPU control enabled', 'zh-TW': '已開啟模組 GPU 接管' },
    '正在锁定 GPU 上限，请稍候…': { en: 'Locking GPU ceiling…', 'zh-TW': '正在鎖定 GPU 上限，請稍候…' },
    '已解除 GPU 锁定': { en: 'GPU ceiling unlocked', 'zh-TW': '已解除 GPU 鎖定' },
    '包名无效': { en: 'Invalid package name', 'zh-TW': '套件名稱無效' },
    '正在移除分应用规则，请稍候…': { en: 'Removing per-app rule…', 'zh-TW': '正在移除分應用規則，請稍候…' },
    '内核自检已完成': { en: 'Kernel self-check complete', 'zh-TW': '核心自檢已完成' },
    '正在重载配置并重启守护，请稍候…': { en: 'Reloading config & restarting daemon…', 'zh-TW': '正在重載設定並重啟守護，請稍候…' },
    '已重载守护进程': { en: 'Daemon reloaded', 'zh-TW': '已重載守護進程' },
    '无 Root 执行权限，无法导出诊断包': { en: 'No Root permission — cannot export diagnostics', 'zh-TW': '無 Root 執行權限，無法匯出診斷包' },
    '已导出诊断包，分享前请确认已隐藏个人隐私': { en: 'Diagnostics exported — check privacy before sharing', 'zh-TW': '已匯出診斷包，分享前請確認已隱藏個人隱私' },
    '已放弃': { en: 'Changes discarded', 'zh-TW': '已放棄' },
    '配置无变更': { en: 'No config changes', 'zh-TW': '設定無變更' },
    '无 Root 执行权限，未保存': { en: 'No Root permission — not saved', 'zh-TW': '無 Root 執行權限，未儲存' },
    '配置已保存并重载（实时参数待下轮同步）': { en: 'Saved & reloaded (live metrics sync next cycle)', 'zh-TW': '設定已儲存並重載（即時參數待下輪同步）' },
    '已保存并热重载生效': { en: 'Saved & hot-reloaded', 'zh-TW': '已儲存並熱重載生效' },
    '已保存，后台重载生效中…': { en: 'Saved — applying in background…', 'zh-TW': '已儲存，後台重載生效中…' },
    '已保存并生效': { en: 'Saved & applied', 'zh-TW': '已儲存並生效' },
    '配置已保存，但后台重载失败': { en: 'Config Saved, Background Reload Failed', 'zh-TW': '設定已儲存，但後台重載失敗' },
    '模块已启用并拉起守护': { en: 'Module enabled & daemon started', 'zh-TW': '模組已啟用並拉起守護' },
    '已还原全部改动': { en: 'All changes restored to stock', 'zh-TW': '已還原全部改動' },
    '正在启动守护进程…': { en: 'Starting daemon…', 'zh-TW': '正在啟動守護進程…' },
    '启动失败，请检查 Root 权限': { en: 'Start failed — check Root permission', 'zh-TW': '啟動失敗，請檢查 Root 權限' },
    '未获取到 Root 权限，无法进入': { en: 'Root permission required to enter', 'zh-TW': '未獲取到 Root 權限，無法進入' },
    '已启动调度守护进程': { en: 'Scheduler daemon started', 'zh-TW': '已啟動排程守護進程' },
    '启动失败，请进入后查看日志': { en: 'Start failed — check logs in console', 'zh-TW': '啟動失敗，請進入後查看日誌' },
    '已启用模块': { en: 'Module enabled', 'zh-TW': '已啟用模組' },
    '启用失败，请检查 Root 权限': { en: 'Enable failed — check Root permission', 'zh-TW': '啟用失敗，請檢查 Root 權限' },
    '未找到已安装的 Root 管理器，请手动打开 KernelSU / Magisk / APatch': { en: 'No Root manager found — open KernelSU / Magisk / APatch manually', 'zh-TW': '未找到已安裝的 Root 管理器，請手動開啟 KernelSU / Magisk / APatch' },
    '打开失败，请手动打开 Root 管理器': { en: 'Failed to open — launch your Root manager manually', 'zh-TW': '開啟失敗，請手動開啟 Root 管理器' },
    '酷安主页链接暂未配置': { en: 'CoolApk link not configured', 'zh-TW': '酷安主頁連結暫未設定' },
    '批量添加失败，请检查 Root 权限': { en: 'Batch add failed — check Root permission', 'zh-TW': '批次新增失敗，請檢查 Root 權限' },
    '已忽略该版本，有更新版本时会再提醒': { en: 'Version ignored — you will be notified of newer releases', 'zh-TW': '已忽略該版本，有更新版本時會再提醒' },
    '模块 API 版本不兼容，升级客户端前提醒将保持显示': { en: 'Module API incompatible — reminder stays until app is updated', 'zh-TW': '模組 API 版本不相容，升級用戶端前提醒將保持顯示' },
    '已关闭，当前版本不再重复提醒': { en: 'Dismissed for this version', 'zh-TW': '已關閉，目前版本不再重複提醒' },
    '无 Root 权限，无法读取模块配置': { en: 'No Root permission — cannot read module config', 'zh-TW': '無 Root 權限，無法讀取模組設定' },
    '导出失败，请检查模块状态': { en: 'Export failed — check module status', 'zh-TW': '匯出失敗，請檢查模組狀態' },
    '剪贴板为空，请手动粘贴': { en: 'Clipboard is empty — paste manually', 'zh-TW': '剪貼簿為空，請手動貼上' },
    '请手动长按粘贴到上方输入框': { en: 'Long-press the input box above to paste', 'zh-TW': '請手動長按貼上到上方輸入框' },
    '正在原子导入配置并重载，请稍候…': { en: 'Atomically importing config & reloading…', 'zh-TW': '正在原子匯入設定並重載，請稍候…' },
    '备份已原子导入并重载生效': { en: 'Backup atomically imported & reloaded', 'zh-TW': '備份已原子匯入並重載生效' },
    '无 Root 权限，未写入': { en: 'No Root permission — not written', 'zh-TW': '無 Root 權限，未寫入' },
    '已放弃未保存的修改': { en: 'Unsaved changes discarded', 'zh-TW': '已放棄未儲存的修改' },
    '请先开启开发者模式': { en: 'Enable Developer Mode first', 'zh-TW': '請先開啟開發者模式' },
    '当前页配置无变更': { en: 'No changes on this page', 'zh-TW': '目前頁面設定無變更' },
    '图片读取失败，请换一张重试': { en: 'Failed to read image — try another one', 'zh-TW': '圖片讀取失敗，請換一張重試' },
    '背景图片已应用': { en: 'Background image applied', 'zh-TW': '背景圖片已套用' },
    '已清除背景图片': { en: 'Background image cleared', 'zh-TW': '已清除背景圖片' },
    '未找到可用的图片素材': { en: 'No valid image assets found', 'zh-TW': '未找到可用的圖片素材' },
    '存储空间不足，请先长按删除旧宠物': { en: 'Storage full — long-press an old pet to delete first', 'zh-TW': '儲存空間不足，請先長按刪除舊寵物' },
    'ZIP 解析失败': { en: 'Failed to parse ZIP archive', 'zh-TW': 'ZIP 解析失敗' },

    // === All Internal Action/Confirm/Help Modals ===
    '关闭模块 GPU 接管？': { en: 'Disable Module GPU Control?', 'zh-TW': '關閉模組 GPU 接管？' },
    '关闭后模块切档时将不再写入任何 GPU 频率节点，并按归属释放已有锁定，可安全搭配「天玑 GPU 调速器」等第三方模块共存。': { en: 'The module will stop writing GPU frequency nodes and release owned locks, allowing safe coexistence with third-party GPU governors.', 'zh-TW': '關閉後模組切檔時將不再寫入任何 GPU 頻率節點，並按歸屬釋放已有鎖定，可安全搭配第三方 GPU 調速器共存。' },
    '确认关闭': { en: 'Disable', 'zh-TW': '確認關閉' },
    '确认锁定': { en: 'Lock', 'zh-TW': '確認鎖定' },
    '确认移除分应用策略？': { en: 'Remove Per-App Rule?', 'zh-TW': '確認移除分應用策略？' },
    '确认移除': { en: 'Remove', 'zh-TW': '確認移除' },
    '确认重载配置并重启守护？': { en: 'Reload Config & Restart Daemon?', 'zh-TW': '確認重載設定並重啟守護？' },
    '将重新加载 config.cfg 并重启 scened 场景守护进程，当前前台调度策略会在 1~2 秒内重新接管。': { en: 'Reloads config.cfg and restarts scened. Foreground scheduling will resume within 1–2 seconds.', 'zh-TW': '將重新載入 config.cfg 並重啟 scened 場景守護進程，目前前景排程策略會在 1~2 秒內重新接管。' },
    '确认重载': { en: 'Reload', 'zh-TW': '確認重載' },
    '配置已保存，但守护重载失败': { en: 'Config Saved, Daemon Reload Failed', 'zh-TW': '設定已儲存，但守護重載失敗' },
    '配置已保存，但档位应用失败': { en: 'Config Saved, Profile Apply Failed', 'zh-TW': '設定已儲存，但檔位套用失敗' },
    '提交失败且回滚异常': { en: 'Commit Failed & Rollback Error', 'zh-TW': '提交失敗且回滾異常' },
    '保存失败': { en: 'Save Failed', 'zh-TW': '儲存失敗' },
    '写入失败且回滚异常': { en: 'Write Failed & Rollback Error', 'zh-TW': '寫入失敗且回滾異常' },
    '写入失败': { en: 'Write Failed', 'zh-TW': '寫入失敗' },
    '还原未完全成功': { en: 'Partial Restore Only', 'zh-TW': '還原未完全成功' },
    '刷新率策略说明': { en: 'Refresh Rate Policy Guide', 'zh-TW': '更新率策略說明' },
    '：不为该应用单独锁刷新率，直接沿用当前全局档位或系统默认策略。': { en: ': Uses the global profile or system default refresh rate for this app.', 'zh-TW': '：不為該應用單獨鎖更新率，直接沿用目前全域檔位或系統預設策略。' },
    '：主动解除刷新率强制锁定，交给系统 LTPO 自适应或游戏原生帧率控制。': { en: ': Releases forced lock so LTPO or the game manages refresh rate natively.', 'zh-TW': '：主動解除更新率強制鎖定，交給系統 LTPO 自適應或遊戲原生影格率控制。' },
    '：按当前屏幕真实上限自动适配可选档位，切入应用时锁定，切出后自动恢复。': { en: ': Adapts available steps to your display max Hz; locks on app entry and restores on exit.', 'zh-TW': '：按目前螢幕真實上限自動適配可選檔位，切入應用時鎖定，切出後自動恢復。' },
    'GPU 频率上限锁定说明': { en: 'GPU Ceiling Lock Guide', 'zh-TW': 'GPU 頻率上限鎖定說明' },
    '为当前设备 GPU 设一道最高频率天花板，自动吸附至最接近的硬件 OPP 频点。': { en: 'Sets a maximum frequency ceiling for your GPU, snapped to the nearest hardware OPP step.', 'zh-TW': '為目前裝置 GPU 設一道最高頻率天花板，自動吸附至最接近的硬體 OPP 頻點。' },
    '适用场景': { en: 'Best For', 'zh-TW': '適用場景' },
    '：中轻载游戏、挂机刷日常或边充边玩时压低到 55%～70%，可显著降温降功耗、减少撞温控墙掉帧。': { en: ': Capping at 55%–70% during light gaming, farming, or charging-while-playing lowers heat and prevents thermal drops.', 'zh-TW': '：中輕載遊戲、掛機刷日常或邊充邊玩時壓低到 55%～70%，可顯著降溫降功耗、減少撞溫控牆掉幀。' },
    '第三方共存': { en: 'Third-Party Coexistence', 'zh-TW': '第三方共存' },
    '：若已装第三方 GPU 调速器或独立调频模块，请关闭上方「模块接管 GPU 调频」开关避免节点冲突。': { en: ': If using a third-party GPU governor, turn off "Module GPU Control" above to avoid conflicts.', 'zh-TW': '：若已裝第三方 GPU 調速器或獨立調頻模組，請關閉上方「模組接管 GPU 調頻」開關避免節點衝突。' },
    '确认覆盖导入配置备份？': { en: 'Overwrite with Backup?', 'zh-TW': '確認覆蓋匯入設定備份？' },
    '确认原子导入': { en: 'Import Atomically', 'zh-TW': '確認原子匯入' },
    '立即应用并热重载': { en: 'Apply & Hot-Reload', 'zh-TW': '立即套用並熱重載' },
    '关闭开发者模式？': { en: 'Disable Developer Mode?', 'zh-TW': '關閉開發者模式？' },
    '关闭后将立即停止所有开发者调校，并把温控、CPU 多簇、恒温充电加速、ZRAM 与底层参数全部恢复为推荐默认值并热重载。': { en: 'Stops all developer overrides and restores thermals, CPU clusters, fast charge, ZRAM & kernel tweaks to safe defaults.', 'zh-TW': '關閉後將立即停止所有開發者調校，並把溫控、CPU 多簇、恆溫充電加速、ZRAM 與底層參數全部恢復為推薦預設值並熱重載。' },
    '确认关闭并还原': { en: 'Disable & Restore', 'zh-TW': '確認關閉並還原' },
    '恢复全部推荐默认值？': { en: 'Restore All Safe Defaults?', 'zh-TW': '恢復全部推薦預設值？' },
    '将把温控配置、CPU 多簇封顶、恒温充电加速、ZRAM 与底层参数还原为出厂安全调校（开发者模式入口保持开启）。': { en: 'Resets thermals, CPU cluster caps, thermal fast charge, ZRAM & low-level tweaks to safe defaults (keeps Developer Mode enabled).', 'zh-TW': '將把溫控設定、CPU 多簇封頂、恆溫充電加速、ZRAM 與底層參數還原為出廠安全調校（開發者模式入口保持開啟）。' },
    '确认恢复': { en: 'Restore', 'zh-TW': '確認恢復' },
    // === beta.7 新文案：息屏三段 / 亮屏极省 / 联动开关 ===
    '息屏省电': { en: 'Screen-Off Saver', 'zh-TW': '息屏省電' },
    '息屏省电模式': { en: 'Screen-off saver mode', 'zh-TW': '息屏省電模式' },
    '熄屏后立即切换省电档，亮屏自动恢复': { en: 'Switches to Battery Saver when screen turns off; restores on wake', 'zh-TW': '熄屏後立即切換省電檔，亮屏自動恢復' },
    '息屏时不主动干预频率与休眠状态': { en: 'No frequency or sleep intervention while screen is off', 'zh-TW': '息屏時不主動干預頻率與休眠狀態' },
    '息屏先切省电档，10 分钟后自动升级为深度休眠与压频，亮屏秒还原': { en: 'Battery Saver first, then deep sleep & underclock after 10 min off; instant restore on wake', 'zh-TW': '息屏先切省電檔，10 分鐘後自動升級為深度休眠與壓頻，亮屏秒還原' },
    '标准': { en: 'Standard', 'zh-TW': '標準' },
    '极致': { en: 'Ultra', 'zh-TW': '極致' },
    '充电时也启用': { en: 'Also while charging', 'zh-TW': '充電時也啟用' },
    '默认 70%；点此展开调整上限': { en: 'Default 70%; tap to expand cap controls', 'zh-TW': '預設 70%；點此展開調整上限' },
    '不限': { en: 'Unlimited', 'zh-TW': '不限' },
    '适合边充边睡：息屏充电满 20 分钟后进入，先留出系统维护与同步窗口': { en: 'For charging overnight: enters after 20 min off while charging, leaving a maintenance/sync window first', 'zh-TW': '適合邊充邊睡：息屏充電滿 20 分鐘後進入，先留出系統維護與同步窗口' },
    '当前策略：': { en: 'Current policy: ', 'zh-TW': '目前策略：' },
    '未充电息屏 10 分钟': { en: '10 min off unplugged', 'zh-TW': '未充電息屏 10 分鐘' },
    '充电息屏 20 分钟': { en: '20 min off while charging', 'zh-TW': '充電息屏 20 分鐘' },
    '、': { en: ', ', 'zh-TW': '、' },
    '进深睡；充电时跳过；听歌 / 导航自动豁免。': { en: ' to deep sleep; skipped while charging; music/navigation exempt.', 'zh-TW': '進深睡；充電時跳過；聽歌 / 導航自動豁免。' },
    '进深睡；听歌 / 导航自动豁免。': { en: ' to deep sleep; music/navigation exempt.', 'zh-TW': '進深睡；聽歌 / 導航自動豁免。' },
    '标准 · 不降刷': { en: 'Standard · Full Hz', 'zh-TW': '標準 · 不降刷' },
    '极致 · 60Hz': { en: 'Ultra · 60Hz', 'zh-TW': '極致 · 60Hz' },
    '极省': { en: 'Ultra Saver', 'zh-TW': '極省' },
    '极致省电': { en: 'Ultra Saver', 'zh-TW': '極致省電' },
    '已锁定 · 极省': { en: 'Locked · Ultra Saver', 'zh-TW': '已鎖定 · 極省' },
    '正在切换至极致省电 (60Hz)…': { en: 'Switching to Ultra Saver (60Hz)…', 'zh-TW': '正在切換至極致省電 (60Hz)…' },
    '正在切换至标准省电…': { en: 'Switching to Standard Saver…', 'zh-TW': '正在切換至標準省電…' },
    '已切换到极致省电 (60Hz)': { en: 'Switched to Ultra Saver (60Hz)', 'zh-TW': '已切換到極致省電 (60Hz)' },
    '已切换到标准省电': { en: 'Switched to Standard Saver', 'zh-TW': '已切換到標準省電' },
    '息屏极致省电': { en: 'Screen-Off Ultra Saver', 'zh-TW': '息屏極致省電' },
    '边充边睡深睡': { en: 'Deep Sleep While Charging', 'zh-TW': '邊充邊睡深睡' },
    '亮屏极致省电': { en: 'Screen-On Ultra Saver', 'zh-TW': '亮屏極致省電' },
    '息屏极致省电（深度休眠）': { en: 'Screen-Off Ultra Saver (Deep Sleep)', 'zh-TW': '息屏極致省電（深度休眠）' },
    '未充电息屏 10 分钟后推入 Deep Doze 与自适应压频，亮屏秒还原': { en: 'Pushes Deep Doze & adaptive underclock after 10 min off unplugged; instant restore on wake', 'zh-TW': '未充電息屏 10 分鐘後推入 Deep Doze 與自適應壓頻，亮屏秒還原' },
    '游戏与智能场景加速': { en: 'Game & Smart Scene Boost', 'zh-TW': '遊戲與智能場景加速' },
    '多维负载动态调度：日常省电、中载均衡、重载与游戏自动升档': { en: 'Multi-factor dynamic scaling: eco daily, balanced mid-load, auto boost on heavy load & games', 'zh-TW': '多維負載動態調度：日常省電、中載均衡、重載與遊戲自動升檔' },
    '日常轻载 · 动态省电': { en: 'Light load · dynamic eco', 'zh-TW': '日常輕載 · 動態省電' },
    '切前台预热 · 临时均衡': { en: 'App switch warm-up · balanced', 'zh-TW': '切前景預熱 · 臨時均衡' },
    '中负载 · 动态均衡': { en: 'Mid load · dynamic balanced', 'zh-TW': '中負載 · 動態均衡' },
    '高负载 · 动态性能': { en: 'Heavy load · dynamic performance', 'zh-TW': '高負載 · 動態效能' },
    '温控余量不足 · 退回均衡': { en: 'Low thermal headroom · balanced', 'zh-TW': '溫控餘量不足 · 退回均衡' },
    '到达设定时段自动省电，亮屏活跃时自动保持流畅': { en: 'Auto-saves during set hours; stays smooth while screen is active', 'zh-TW': '到達設定時段自動省電，亮屏活躍時自動保持流暢' },
    '3s 均衡': { en: '3s Balanced', 'zh-TW': '3s 均衡' },


  };

  var _SG_S2T_FROM = '万与专业丛东丝丢两严丧个丰临为丽举么义乌乐乔习乡书买乱争于亏云亚产亲亵亿仅从仑仓仪们价众优伙会伞伟传伤伦伪伫体余佣佩侠侣侦侧侨侬侮侯侵便促俄俊俏俐俗俘保信俩俭修俯俱俸俺倍倒倔倘候倚借倡倦债值倾假伟偏做停健偶偷偿傀傅傍储催傲傻像僚僧僵僻儿允元充兄先光克免党兰关兴养兽内冈册写军农冠冢冤冬冯冰冲决况冷冻净凄准凉凌减凑凛凝几凡凤凭凯凳凶凸凹出击函凿刀分切刊刑划列刘则刚创初删判刨利别刮到制刷券刹刺刻剂剃削前剐剑剔剖剥剧剩剪副割剿力劝办功加务劣动助努劫励劲劳势勃勇勉勋勒勘募勤勾匀包匆汇匮区医华协单卖卢卫却卷厂厅历厉压厌厕厢厦厨去县参双发变叙叠叶号司叹吃合吉吊同后吓吗君吝吞吟否吧吨吩含听启吴吵吸吹吻吼呀呆呈告呐呕员呛呜呢周味呵呼命和咖咬咱哀品哄哇哈响哑哗哟哥哦哨哭哮哲哺哼唆唇唐唤售唯唱唾商啊啡啤啥啦啪啬啃啸啼善喇喉喊喘喜喝喧喷喻喽嗅嗜嘉嘎嘘嘱嘲嘴嘶嘻嘿器噩噪噬喷吨器国图团园困围固国圈圣在场坏坐坑坚坛坝坞坟坠坡坤坦坪垂型垒垢垦垫垮埃埋城域培基堂堆堕堡堤堪堰堵塌塑塔涂塘塞填尘境墓墙增墨壁压壮声壳处备复夏夕外多夜够大天太夫央失头夸夹夺奇奈奉奋奖套奥女奴奶奸她好如妇妈妖妙妥妨妮妹妻姆姊始姐姑姓委姿威娃娄娇娘娜娟娩娱娶婆婉婚婴婶媒嫁嫌嫩子孔字存孙孝季孤学孩孪宁它宇守安宋完宏宗官宙定宛宜宝实宠审客宣室宪宫害宴家容宽宾宿寂寄密富寒寓寝察寡寥寨寸对寻导寿将尊小少尔尝尤尧尴就尸尺尼尽尾局层居屈届屋屎屏屑展属屠屡履山岁岂岗岛岩岭岳岸峡峰崇崎崩崭嵌川州巡工左巧巨差己已巴巷币师希帐帕帖帘帝帅带帧席帮常帽幅幕干平年并幸广庄庆庇床序库应底店庙府庞废度座庭康庸廉廊廓延建开异弃弄弊式引张弥弦弯弱弹强归当录形彩彬彭影彻彼往征径待很律徐徒得徘御循微德徽心必忆忌忍志忘忙忠忧快念忽怀态怎怒怕怜思怠急性别总恋恳恶恼悄悉悔悟悠患悦您悬悯悲情惑惜惠惧惨惩惫惭惯惰想惹愁愈愉意愚感愤愧愿慈慌慎慑慕慢慧慰慷憋憎怜懂懈懒懦攀戈戏成我戒或战截戴户房所扁扇手才扎扑扒打扔托扛扣执扩扫扬扭扮扯扰扳扶批找承技抄把抑抓投抖抗折抚抛抢护报披抬抱抵抹押抽拂担拆拉拌拍拐拒拓拔拖拘拙招拜拟拢拣拥拦拧拨择括拭拯拱拳拴拷拼拾拿持挂指按挎挑挖挚挛挝挤挥挪挫振挺挽捆捉捂捅捆捕捞损捡换捣捧据捶捷掀掂授掉掌掏掐排掖掘掠探接控推掩措掷掸掺揉描提插揖扬换握揣揩揪揭援搀搁搂搅搏搓搜搞搬搭携摄摆摇摊摔摘摧摩摸摹撑撒撕撞撤撩撬播撮撰扑撵撼擂擅操擎擒擦攀攒支收改攻放政故效敌敏救教敛敞敢散敬数敲整敷文斋斑斗料斜斤斥断斯新方施旁旅旋族旗无既日旦旧旨早旬旭旺昂昆昌明昏易昔星映春昧昨昭是显晃晋晒晓晕晚晨普景晰晴晶智暂暑暖暗暮暴曦曲更书曼曾替最月有朋服朗望朝期木未末本术朱朴机朽杀杂权杆杉李材村杖杜束杠条来杨杭杯杰松板极构析枕林果枝枪枫架柏某染柔柜柠查柬柯柱柳柴标栈栋栏树栖栗校株样核根格栽桂桃框案桌桐桑档桥桩桶梁梅梆梢梦梨梯械梳检棉棋棍棒棕棚森棱棵棺椅植椎椒椭椰杨楚楷楼概榄榆槽模横樱橡橱欢欣欧欲欺款歇歉歌止正此步武歧歪岁历归死歼殁殃殊残殖殴段杀壳毁母每毒比毕毛毫氏民气氧氨氢水永汁求汇汉汗汝江池污汤汪汰汹汽沃沈沉沐沙沛沟没沥沦沧沪沫沮河沸油治沼沾沿泄泉泊法泛泡波泣泥注泪泰泳泽洁洋洒洗洛洞津洪洲活洼洽派流浅浆浇浊测济浑浓浙浚浦浩浪浮浴海浸涂涅消涉涌涎涕涛涝涟涡涣涤润涧涨涩渊渐渔渗渠渡渣温港渴游渺湃湍湖湘湛湾湿溃溅湾滚满滤滥滨滩滴漂漆漏演漠漫漱涨漾潘潜潮澄澈澎澜澡泽澳激濒瀑灌火灭灯灰灵灶灸灾灿炉炊炎炒炕炫炬炭炮炯炳炸点炼炽烂烈烘烤烦烧热焦焰然煌煎煞煤照煮熄熊熏熔熙熟燃燕燥爆爬爱父爷爸爽片版牌牙牛牡牢牧物牲牵特牺犀犬犯状犹狂狐狗狠狡独狭狮狱狼猎猛猜猪猫献猴玄率玉王玩玫环现玲玻珊珍珠班球理琐琴瑞瑟瑰瑶璃瓜瓦瓶瓷甘甚甜生甥用田由甲申电男甸画畅界留略番畸疆疏疑疗疙疚疟疤疫疮疯疲疼疾病症痕痛痴痹瘟瘤瘦瘫瘾瘸登白百的皆皇皮皱盆盈益盏盐监盒盔盖盗盘盛盟目盲直相盾省眉看真眠眨眯眶眷眼着睁睛睡督睦瞎瞒瞧瞪瞬瞳瞻矛矢知矩短矮矫石矿码砂砌砍研砖砚破砸砾础硅硕硝硫硬确硼碎碗碟碧碰碱碳磁磨磷示礼社祖祝神祥票祭禁禄禅福祸离禽禾秀私秋种科秒秘租秤秦秩积称移税程稍稳稻稿穆穴究穷空穿突窃窄窍窑窗窜窝窥窦立竖站竞章童端竭竹笑笔笛符笨第笼等筋筑筒答策筛筹签简算管箭箱篇篮篱簿籍米类粉粒粗粘粮粹精糊糕糖糟糠系素索紧紫累繁纠红约级纪纬纯纱纲纳纵纷纸纹纺纽线练组绅细织终绊绍经绑绒结绕绘给络绝绞统绢绣继绩绪续绰绳维绵绷绸综绽绿缀缄缆缓编缘缚缝缠缩缴网罗罚罢罩罪置署羊美羞群羹羽翁翅翻耀老考者而耐耍耕耗耳耶聊职联聘聚聪肃肠股肥肩肯育肺肾肿胀胁胃胆背胎胖胜胞胡脉脊脏脑脓脚脱脸腊腐腻腾臣自臭至致舍舒舞舟航舰舱色艺节芒芜芝芦芬芭花芳芹芽苇苍苏苑苔苗苛若苦英范茄茅茎茧荐草荒荣药荷莉莎莫莱莲获莹莺莽菇菊菌菜菠菩菱菲萌萎萝萤营萧萨落著葛葡葱葵蒂蒙蒜蒲蒸蓄蓉盖蓝蓬蔑蔓蔗蔚蔬蕴蕾薄薪薯藏藤蘑藻虎虏虐虑虚虫虹虽虾蚀蚁蚂蚊蚕蚜蛇蛋蛙蛛蛟蛤蜂蜗蝇蝉蜡融螺蟹蠢血行街衡衣补表衫衰衷袋袍袖袜被袭裁裂装裕裤西要覆见观规视览觉角解触言誉誓警计订认讨让训议讯记讲讳讶许论讼讽设访证评诅识诈诉诊词译试诗诚话诞询该详语误说请诸诺读课谁调谅谈谊谋谍谎谐谓谚谜谢谣谨谬谱谷豆象豪貌贝贞负贡财责贤败账货质贩贪贫购贯贱贴贵贷贸费贺贼贾贿赂资赋赌赏赐赔赖赘赚赛赞赠赡赢赤赫走赴赵赶起趁超越趋趣足跃跌跑距跟跨跪路跳践踏踢踩蹄蹈蹦身躲车轧轨轩转轮软轰轻载较辅辆辈辉辑输辞辩辱边辽达迁过迈迎运近返还这进远违连迟追退送适逃选逊透逐递通逛逝速造逢连逮逸逻逼遇遍道遗遥遭遮遵避邀邓那邦邪邮邻郁郎郑部郭都配酒酌酥酪酬酷酸酿醉醒采释里重野量金针钉钓钙钝钞钟钠钢钩钦钮钱钳钻铁铅铆铜铝铭铲银铸铺链销锁锄锅锈锋锌锐错锚锡锣锤锦键锯锰错锹锻镀镇镜镰长门闪闭问闯闰闲间闷闸闹闻阀阁阅阉阎阐阔队防阳阴阵阶阻阿附际陆陈陋降限院除险陪陵陶陷隅隆随隐隔障难雀雄雅集雇雌雕雨雪雷雾需震霉霍霜霞露霸青静非靠面革鞋鞍鞠音韵页顶项顺须顽顾顿颁颂预颅领颇颈频颗题额颜颠颤风飘飞食饥饭饮饰饱饲饵饶饺饼饿馁馅馆首香马驱驳驴驶驻驼驾骂骄骆骇验骏骑骗骚骤骨高鬼魂魄魅魔鱼鲁鲜鲤鲸鳄鸟鸡鸣鸭鸿鹅鹊鹏鹤鹰鹿麦麻黄黎黑默鼓鼠鼻齐齿龄龙龟';
  var _SG_S2T_TO   = '萬與專業叢東絲丟兩嚴喪個豐臨為麗舉麼義烏樂喬習鄉書買亂爭於虧雲亞產親褻億僅從侖倉儀們價眾優夥會傘偉傳傷倫偽佇體餘傭佩俠侶偵側僑儂侮侯侵便促俄俊俏俐俗俘保信倆儉修俯俱俸俺倍倒倔倘候倚借倡倦債值傾假偉偏做停健偶偷償傀傅傍儲催傲傻像僚僧僵僻兒允元充兄先光克免黨蘭關興養獸內岡冊寫軍農冠冢冤冬馮冰衝決況冷凍淨淒準涼凌減湊凜凝幾凡鳳憑凱凳凶凸凹出擊函鑿刀分切刊刑劃列劉則剛創初刪判刨利別刮到制刷券剎刺刻劑剃削前剮劍剔剖剝劇剩剪副割剿力勸辦功加務劣動助努劫勵勁勞勢勃勇勉勳勒勘募勤勾勻包匆匯匱區醫華協單賣盧衛卻卷廠廳歷厲壓厭廁廂廈廚去縣參雙發變敘疊葉號司嘆吃合吉吊同後嚇嗎君吝吞吟否吧噸吩含聽啟吳吵吸吹吻吼呀呆呈告吶嘔員嗆嗚呢周味呵呼命和咖咬咱哀品哄哇哈響啞嘩喲哥哦哨哭哮哲哺哼唆唇唐喚售唯唱唾商啊啡啤啥啦啪嗇啃嘯啼善喇喉喊喘喜喝喧噴喻嘍嗅嗜嘉嘎噓囑嘲嘴嘶嘻嘿器噩噪噬噴噸器國圖團園困圍固國圈聖在場壞坐坑堅壇壩塢墳墜坡坤坦坪垂型壘垢墾墊垮埃埋城域培基堂堆墮堡堤堪堰堵塌塑塔塗塘塞填塵境墓牆增墨壁壓壯聲殼處備復夏夕外多夜夠大天太夫央失頭誇夾奪奇奈奉奮獎套奧女奴奶奸她好如婦媽妖妙妥妨妮妹妻姆姊始姐姑姓委姿威娃婁嬌娘娜娟娩娛娶婆婉婚嬰嬸媒嫁嫌嫩子孔字存孫孝季孤學孩孿寧它宇守安宋完宏宗官宙定宛宜寶實寵審客宣室憲宮害宴家容寬賓宿寂寄密富寒寓寢察寡寥寨寸對尋導壽將尊小少爾嘗尤堯尷就屍尺尼盡尾局層居屈屆屋屎屏屑展屬屠屢履山歲豈崗島岩嶺岳岸峽峰崇崎崩嶄嵌川州巡工左巧巨差己已巴巷幣師希帳帕帖簾帝帥帶幀席幫常帽幅幕干平年並幸廣莊慶庇床序庫應底店廟府龐廢度座庭康庸廉廊廓延建開異棄弄弊式引張彌弦彎弱彈強歸當錄形彩彬彭影徹彼往徵徑待很律徐徒得徘御循微德徽心必憶忌忍志忘忙忠憂快念忽懷態怎怒怕憐思怠急性別總戀懇惡惱悄悉悔悟悠患悅您懸憫悲情惑惜惠懼慘懲憊慚慣惰想惹愁愈愉意愚感憤愧願慈慌慎懾慕慢慧慰慷憋憎憐懂懈懶懦攀戈戲成我戒或戰截戴戶房所扁扇手才扎撲扒打扔托扛扣執擴掃揚扭扮扯擾扳扶批找承技抄把抑抓投抖抗折撫拋搶護報披抬抱抵抹押抽拂擔拆拉拌拍拐拒拓拔拖拘拙招拜擬攏揀擁攔擰撥擇括拭拯拱拳拴拷拼拾拿持掛指按挎挑挖摯攣撾擠揮挪挫振挺挽捆捉捂捅捆捕撈損撿換搗捧據捶捷掀掂授掉掌掏掐排掖掘掠探接控推掩措擲撣摻揉描提插揖揚換握揣揩揪揭援攙擱摟攪搏搓搜搞搬搭攜攝擺搖攤摔摘摧摩摸摹撐撒撕撞撤撩撬播撮撰撲攆撼擂擅操擎擒擦攀攢支收改攻放政故效敵敏救教斂敞敢散敬數敲整敷文齋斑鬥料斜斤斥斷斯新方施旁旅旋族旗無既日旦舊旨早旬旭旺昂昆昌明昏易昔星映春昧昨昭是顯晃晉曬曉暈晚晨普景晰晴晶智暫暑暖暗暮暴曦曲更書曼曾替最月有朋服朗望朝期木未末本術朱朴機朽殺雜權桿杉李材村杖杜束槓條來楊杭杯傑松板極構析枕林果枝槍楓架柏某染柔櫃檸查柬柯柱柳柴標棧棟欄樹棲栗校株樣核根格栽桂桃框案桌桐桑檔橋樁桶梁梅梆梢夢梨梯械梳檢棉棋棍棒棕棚森棱棵棺椅植椎椒橢椰楊楚楷樓概欖榆槽模橫櫻橡櫥歡欣歐欲欺款歇歉歌止正此步武歧歪歲歷歸死殲歿殃殊殘殖毆段殺殼毀母每毒比畢毛毫氏民氣氧氨氫水永汁求匯漢汗汝江池污湯汪汰洶汽沃沈沉沐沙沛溝沒瀝淪滄滬沫沮河沸油治沼沾沿泄泉泊法泛泡波泣泥注淚泰泳澤潔洋灑洗洛洞津洪洲活窪洽派流淺漿澆濁測濟渾濃浙浚浦浩浪浮浴海浸塗涅消涉湧涎涕濤澇漣渦渙滌潤澗漲澀淵漸漁滲渠渡渣溫港渴游渺湃湍湖湘湛灣濕潰濺灣滾滿濾濫濱灘滴漂漆漏演漠漫漱漲漾潘潛潮澄澈澎瀾澡澤澳激瀕瀑灌火滅燈灰靈灶灸災燦爐炊炎炒炕炫炬炭炮炯炳炸點煉熾爛烈烘烤煩燒熱焦焰然煌煎煞煤照煮熄熊熏熔熙熟燃燕燥爆爬愛父爺爸爽片版牌牙牛牡牢牧物牲牽特犧犀犬犯狀猶狂狐狗狠狡獨狹獅獄狼獵猛猜豬貓獻猴玄率玉王玩玫環現玲玻珊珍珠班球理瑣琴瑞瑟瑰瑤璃瓜瓦瓶瓷甘甚甜生甥用田由甲申電男甸畫暢界留略番畸疆疏疑療疙疚瘧疤疫瘡瘋疲疼疾病症痕痛痴痹瘟瘤瘦癱癮瘸登白百的皆皇皮皺盆盈益盞鹽監盒盔蓋盜盤盛盟目盲直相盾省眉看真眠眨眯眶眷眼著睜睛睡督睦瞎瞞瞧瞪瞬瞳瞻矛矢知矩短矮矯石礦碼砂砌砍研磚硯破砸礫礎硅碩硝硫硬確硼碎碗碟碧碰鹼碳磁磨磷示禮社祖祝神祥票祭禁祿禪福禍離禽禾秀私秋種科秒秘租秤秦秩積稱移稅程稍穩稻稿穆穴究窮空穿突竊窄竅窯窗竄窩窺竇立豎站競章童端竭竹笑筆笛符笨第籠等筋築筒答策篩籌簽簡算管箭箱篇籃籬簿籍米類粉粒粗粘糧粹精糊糕糖糟糠系素索緊紫累繁糾紅約級紀緯純紗綱納縱紛紙紋紡紐線練組紳細織終絆紹經綁絨結繞繪給絡絕絞統絹繡繼績緒續綽繩維綿繃綢綜綻綠綴緘纜緩編緣縛縫纏縮繳網羅罰罷罩罪置署羊美羞群羹羽翁翅翻耀老考者而耐耍耕耗耳耶聊職聯聘聚聰肅腸股肥肩肯育肺腎腫脹脅胃膽背胎胖勝胞胡脈脊臟腦膿腳脫臉臘腐膩騰臣自臭至致舍舒舞舟航艦艙色藝節芒蕪芝蘆芬芭花芳芹芽葦蒼蘇苑苔苗苛若苦英范茄茅莖繭薦草荒榮藥荷莉莎莫萊蓮獲瑩鶯莽菇菊菌菜菠菩菱菲萌萎蘿螢營蕭薩落著葛葡蔥葵蒂蒙蒜蒲蒸蓄蓉蓋藍蓬蔑蔓蔗蔚蔬蘊蕾薄薪薯藏藤蘑藻虎虜虐慮虛蟲虹雖蝦蝕蟻螞蚊蠶蚜蛇蛋蛙蛛蛟蛤蜂蝸蠅蟬蠟融螺蟹蠢血行街衡衣補表衫衰衷袋袍袖襪被襲裁裂裝裕褲西要覆見觀規視覽覺角解觸言譽誓警計訂認討讓訓議訊記講諱訝許論訟諷設訪證評詛識詐訴診詞譯試詩誠話誕詢該詳語誤說請諸諾讀課誰調諒談誼謀諜謊諧謂諺謎謝謠謹謬譜谷豆象豪貌貝貞負貢財責賢敗賬貨質販貪貧購貫賤貼貴貸貿費賀賊賈賄賂資賦賭賞賜賠賴贅賺賽贊贈贍贏赤赫走赴趙趕起趁超越趨趣足躍跌跑距跟跨跪路跳踐踏踢踩蹄蹈蹦身躲車軋軌軒轉輪軟轟輕載較輔輛輩輝輯輸辭辯辱邊遼達遷過邁迎運近返還這進遠違連遲追退送適逃選遜透逐遞通逛逝速造逢連逮逸邏逼遇遍道遺遙遭遮遵避邀鄧那邦邪郵鄰郁郎鄭部郭都配酒酌酥酪酬酷酸釀醉醒采釋里重野量金針釘釣鈣鈍鈔鐘鈉鋼鉤欽鈕錢鉗鑽鐵鉛鉚銅鋁銘鏟銀鑄鋪鏈銷鎖鋤鍋鏽鋒鋅銳錯錨錫鑼錘錦鍵鋸錳錯鍬鍛鍍鎮鏡鐮長門閃閉問闖閏閒間悶閘鬧聞閥閣閱閹閻闡闊隊防陽陰陣階阻阿附際陸陳陋降限院除險陪陵陶陷隅隆隨隱隔障難雀雄雅集雇雌雕雨雪雷霧需震霉霍霜霞露霸青靜非靠面革鞋鞍鞠音韻頁頂項順須頑顧頓頒頌預顱領頗頸頻顆題額顏顛顫風飄飛食飢飯飲飾飽飼餌饒餃餅餓餒餡館首香馬驅駁驢駛駐駝駕罵驕駱駭驗駿騎騙騷驟骨高鬼魂魄魅魔魚魯鮮鯉鯨鱷鳥雞鳴鴨鴻鵝鵲鵬鶴鷹鹿麥麻黃黎黑默鼓鼠鼻齊齒齡龍龜';
  var _sgS2TMap = null;
  function sgToTw(s) {
    if (!_sgS2TMap) {
      _sgS2TMap = {};
      var len = Math.min(_SG_S2T_FROM.length, _SG_S2T_TO.length);
      for (var i = 0; i < len; i++) {
        if (_SG_S2T_FROM[i] !== _SG_S2T_TO[i]) _sgS2TMap[_SG_S2T_FROM[i]] = _SG_S2T_TO[i];
      }
    }
    var out = '';
    for (var j = 0; j < s.length; j++) {
      out += _sgS2TMap[s[j]] || s[j];
    }
    return out;
  }

  var _sgI18nBusy = false, _sgI18nObs = null;

  function sgTranslateStr(raw, lang) {
    if (!raw || lang === 'zh-CN') return raw;
    var trimmed = raw.trim();
    if (!trimmed) return raw;
    if (lang === 'zh-TW') {
      var exactTw = window.APP_I18N_MAP[trimmed];
      if (exactTw && exactTw['zh-TW']) return raw.replace(trimmed, exactTw['zh-TW']);
      return sgToTw(raw);
    }
    var exact = window.APP_I18N_MAP[trimmed];
    if (exact && exact.en) {
      return raw.replace(trimmed, exact.en);
    }
    var out = raw
      .replace(/HyperServo 已激活/g, 'HyperServo Active')
      .replace(/检测到旧版模块（当前\s*([^）]+)）/g, 'Outdated Module Detected ($1)')
      .replace(/当前 App 推荐搭配 HyperServo v([\d.]+) 及以上模块，旧版缺少全机型屏幕刷新率自适应与新平台节点支持。你仍可直接进入，或先下载新版覆盖刷入。/g, 'HyperServo v$1+ is recommended for full adaptive refresh rate and multi-platform support. You can still enter now or update first.')
      .replace(/已通过\s*([^\s]+)\s*校验，可直接进入查看实时硬件数据，修改参数需先启用模块/g, 'Verified via $1 — enter Read-Only to view telemetry, or enable module to edit')
      .replace(/检测到\s*([^\s]+)\s*文件完整但存在停用标记（disable）。可先点下方按钮一键启用，或直接以只读模式进入查看数据。/g, '$1 files are intact but marked disabled. Enable below or enter Read-Only mode.')
      .replace(/已获取\s*([^\s]+)\s*权限，可先进入查看 CPU\/GPU 频率、温度与电量，调度修改需安装模块后解锁/g, '$1 granted — view live CPU/GPU/temp telemetry now; install module to unlock controls')
      .replace(/已切换到\s*自动（场景守护）/g, 'Switched to Auto (Scene Daemon)')
      .replace(/已切换到\s*均衡/g, 'Switched to Balanced')
      .replace(/已切换到\s*省电/g, 'Switched to Battery Saver')
      .replace(/已切换到\s*性能/g, 'Switched to Performance')
      .replace(/已切换到\s*/g, 'Switched to ')
      .replace(/已锁定 GPU 上限至\s*(\d+)%/g, 'GPU ceiling locked to $1%')
      .replace(/\/\s*自动上限\s*(\d+)\s*MHz/g, '/ Auto cap $1 MHz')
      .replace(/锁定 GPU 上限至\s*(\d+)%？/g, 'Lock GPU ceiling to $1%?')
      .replace(/将把\s*(.+?)\s*最高频率限制在\s*(\d+)\s*MHz（按 OPP 档位百分比取档，与模块一致），用于控温降功耗。关闭上方「临时手动封顶」开关即可随时解除。/g, 'Caps $1 max frequency at $2 MHz (OPP-aligned) to reduce heat & power. Toggle off "Manual Ceiling" above anytime to release.')
      .replace(/将移除\s*(.+?)\s*的独立档位与刷新率规则，之后该应用将跟随全局调度策略。/g, 'Removes per-app profile and refresh rate rules for $1; it will follow global scheduling.')
      .replace(/将通过原子事务（setbatch）写入\s*(\d+)\s*项全局参数，并恢复\s*(\d+)\s*条分应用策略([^；]*)；完成后自动重载守护。/g, 'Atomically writes $1 global parameters and restores $2 per-app rules$3, then reloads the daemon.')
      .replace(/固定 Hz（60～(\d+)Hz）/g, 'Fixed Hz (60–$1 Hz)')
      .replace(/应用「([^」]+)」预设？/g, 'Apply "$1" Preset?')
      .replace(/已应用「([^」]+)」预设并热重载/g, 'Applied "$1" preset & reloaded')
      .replace(/已选定：([^（]+)（点底部按钮生效）/g, 'Selected: $1 (tap Apply below)')
      .replace(/已批量添加\s*(\d+)\s*款游戏到「([^」]+)」档/g, 'Added $1 games to "$2" profile')
      .replace(/已打开\s*([^，]+)，请允许 HyperServo 的 Root 请求/g, 'Opened $1 — please allow HyperServo Root request')
      .replace(/已导出至\s*([^（]+)（分享前请确认隐私）/g, 'Exported to $1 (check privacy before sharing)')
      .replace(/已导出\s*([^（]+)（已脱敏）/g, 'Exported $1 (redacted)')
      .replace(/已移除\s*/g, 'Removed ')
      .replace(/已保存\s*/g, 'Saved ')
      .replace(/已导入宠物:\s*/g, 'Imported pet: ')
      .replace(/切换失败：/g, 'Switch failed: ')
      .replace(/关闭 GPU 接管失败：/g, 'Disable GPU control failed: ')
      .replace(/开启 GPU 接管失败：/g, 'Enable GPU control failed: ')
      .replace(/解除 GPU 锁定未完成：/g, 'GPU unlock incomplete: ')
      .replace(/解除 GPU 锁定失败：/g, 'GPU unlock failed: ')
      .replace(/GPU 锁定失败：/g, 'GPU lock failed: ')
      .replace(/移除规则失败：/g, 'Remove rule failed: ')
      .replace(/保存规则失败：/g, 'Save rule failed: ')
      .replace(/自检失败：/g, 'Self-check failed: ')
      .replace(/重载失败：/g, 'Reload failed: ')
      .replace(/导出诊断包失败：/g, 'Diagnostics export failed: ')
      .replace(/配置读取失败：/g, 'Config read failed: ')
      .replace(/启用失败：/g, 'Enable failed: ')
      .replace(/还原失败：/g, 'Restore failed: ')
      .replace(/导入失败：/g, 'Import failed: ')
      .replace(/偏好保存失败：/g, 'Failed to save preferences: ')
      .replace(/，请重试/g, ' — please retry')
      .replace(/配置已写入且未回滚，但守护进程重载失败，请检查守护状态或手动重载：/g, 'Config written (not rolled back), but daemon reload failed: ')
      .replace(/配置已写入且未回滚，但固定档位立即应用失败（场景引擎关闭状态下）。可手动切档一次生效，或开启场景引擎后重载：/g, 'Config written (not rolled back), but immediate profile apply failed: ')
      .replace(/配置提交失败且自动回滚异常，请检查 config\.cfg：/g, 'Commit failed and rollback encountered an error — check config.cfg: ')
      .replace(/写入配置失败，已自动保持\/回滚原配置：/g, 'Write failed — previous config preserved/rolled back: ')
      .replace(/配置提交失败，已自动保持\/回滚原配置：/g, 'Commit failed — previous config preserved/rolled back: ')
      .replace(/部分节点还原失败或让位，已保留恢复记录供重试：/g, 'Some nodes failed to restore or yielded; retry record kept: ')
      .replace(/暂无自定义规则，点击上方「\+ 添加应用」或「扫描游戏」配置/g, 'No custom rules yet. Tap "+ Add App" or "Scan Games" above.')
      .replace(/客户端\s+(v[\d.]+)\s*·\s*模块\s+(v[\d.]+)/g, 'App $1 · Module $2')
      .replace(/功率\s*([\d.]+W)\s*·\s*帧率\s*(\d+)\s*帧/g, 'Power $1 · $2 Hz')
      .replace(/硬件上限\s*(\d+)\s*MHz/g, 'HW Max $1 MHz')
      .replace(/硬温控传感器\s*(\d+°C)/g, 'Hard Sensor $1')
      .replace(/超大核簇/g, 'Prime Cluster')
      .replace(/中核簇\s*\(合并调频\)/g, 'Mid Cluster (Combined)')
      .replace(/能效\/小核簇/g, 'Little / Eff Cluster')
      .replace(/自动避超大核/g, 'Auto Avoid Prime')
      .replace(/避超大核/g, 'Avoid Prime')
      .replace(/HyperServo 已停用/g, 'HyperServo Disabled')
      .replace(/原厂温控优先/g, 'Stock Thermal First')
      .replace(/前台:\s*/g, 'FG: ')
      .replace(/前台\s+/g, 'FG ')
      .replace(/上限\s+/g, 'Max ')
      .replace(/亮屏/g, 'Screen On')
      .replace(/息屏/g, 'Screen Off')
      .replace(/充电中/g, 'Charging')
      .replace(/性能簇/g, 'Perf')
      .replace(/能效簇/g, 'Eff')
      .replace(/超大核/g, 'Prime')
      .replace(/大核/g, 'Big')
      .replace(/中核/g, 'Mid')
      .replace(/小核/g, 'Little')
      .replace(/(\d+)\s*条规则/g, '$1 rules')
      .replace(/共\s*(\d+)\s*条/g, '$1 entries')
      .replace(/约\s*(\d+)\s*MHz\s*·\s*吸附最近 OPP/g, '~$1 MHz · Snap OPP')
      .replace(/约\s*(\d+)\s*MHz/g, '~$1 MHz')
      .replace(/客户端\s+(v[\d.]+)\s*·\s*模块读取中/g, 'App $1 · Reading module')
      .replace(/(\d+)帧/g, '$1 Hz')
      .replace(/\/\s*自动/g, '/ Auto')
      .replace(/场景守护（自动）/g, 'Scene Daemon (Auto)')
      .replace(/场景守护/g, 'Scene Daemon')
      .replace(/主卡 · 随机互动/g, 'Hero Card · Interactive')
      .replace(/实时预览 · 绿卡随机/g, 'Live Preview · Auto')
      .replace(/模糊\s*(\d+px)\s*·\s*不透明\s*(\d+%)/g, 'Blur $1 · Opacity $2')
      .replace(/共\s*(\d+)\s*小时\s*(\d+)\s*分/g, '$1h $2m total')
      .replace(/保护\s*(\d+°C)\s*·\s*硬控\s*(\d+°C)\s*·\s*游戏\s*(\d+°C)/g, 'Guard $1 · Hard $2 · Game $3')
      .replace(/均衡\s*([\d/%]+)\s*·\s*绑核\s*(\S+)/g, 'Balanced $1 · Cpuset $2')
      .replace(/硬温控/g, 'Hard Cap')
      .replace(/小米玄戒/g, 'Xiaomi XRING')
      .replace(/天玑/g, 'Dimensity')
      .replace(/骁龙/g, 'Snapdragon')
      .replace(/关闭状态\s*·\s*使用出厂默认温控/g, 'Off · Using stock thermals')
      .replace(/关闭状态\s*·\s*使用推荐多簇与绑核默认策略/g, 'Off · Using recommended cluster defaults')
      .replace(/按电池温度闭环，超温自动交还原厂限流/g, 'Battery temp closed-loop; yields to stock on overheat')
      .replace(/请先阅读\s*\((\d+s)\)/g, 'Read first ($1)')
      .replace(/按 OPP 档位取档/g, 'OPP Step Aligned')
      .replace(/\/\s*锁定\s*(\d+)\s*MHz/g, '/ Locked $1 MHz')
      .replace(/上升\s*\(\+(\d+)°C\)/g, 'Rising (+$1°C)')
      .replace(/下降\s*\(([-\d]+)°C\)/g, 'Cooling ($1°C)')
      .replace(/分档位多簇封顶（([^）]+)）/g, 'Per-Profile Cluster Caps ($1)')
      .replace(/调度与稳帧/g, 'Scheduling & Steady FPS')
      .replace(/超大核簇/g, 'Prime Cluster')
      .replace(/中核簇\s*\(合并调频\)/g, 'Mid Cluster (Combined)')
      .replace(/能效\/小核簇/g, 'Little / Eff Cluster')
      .replace(/自动避超大核/g, 'Auto Avoid Prime')
      .replace(/避超大核/g, 'Avoid Prime')
      .replace(/不限制/g, 'Unrestricted')
      .replace(/硬件上限\s*(\d+)\s*MHz/g, 'HW Max $1 MHz')
      .replace(/参考\s*(\d+)\s*MHz/g, 'Ref $1 MHz')
      .replace(/硬温控传感器\s*(\d+°C)/g, 'Hard Sensor $1')
      .replace(/SoC\s*(\d+°C)\s*·\s*电池\s*(\d+°C)/g, 'SoC $1 · Batt $2')
      .replace(/·当前在前/g, ' · Front')
      .replace(/·当前在后/g, ' · Behind')
      .replace(/老大回来啦～小蝶准备就绪！/g, 'Welcome back! Xiaodie is ready!');
    return out;
  }

  function sgApplyAppI18n(lang) {
    if (_sgI18nBusy) return;
    _sgI18nBusy = true;
    try {
      var tw = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
      var node;
      while ((node = tw.nextNode())) {
        var p = node.parentNode;
        if (!p) continue;
        var pTag = p.tagName;
        if (pTag === 'SCRIPT' || pTag === 'STYLE') continue;
        if (p.closest && (p.closest('#obView1') || p.closest('#obView2') || p.closest('#obLangSeg') || p.closest('#hsPrevPanel') || p.closest('#hsPrevToggle') || p.closest('#selLang') || p.closest('#drawerLangSeg') || p.closest('#sgLangOverlay'))) continue;
        if (node.__sgOrig === undefined) {
          if (!/[\u4e00-\u9fff]/.test(node.nodeValue || '')) continue;
          node.__sgOrig = node.nodeValue;
        }
        var target = (lang === 'zh-CN') ? node.__sgOrig : sgTranslateStr(node.__sgOrig, lang);
        if (node.nodeValue !== target) node.nodeValue = target;
      }
      var phEls = document.querySelectorAll('input[placeholder], textarea[placeholder]');
      for (var pi = 0; pi < phEls.length; pi++) {
        var pel = phEls[pi];
        if (pel.__sgOrigPh === undefined) {
          var phVal = pel.getAttribute('placeholder') || '';
          if (!/[\u4e00-\u9fff]/.test(phVal)) continue;
          pel.__sgOrigPh = phVal;
        }
        var phTarget = (lang === 'zh-CN') ? pel.__sgOrigPh : sgTranslateStr(pel.__sgOrigPh, lang);
        if (pel.getAttribute('placeholder') !== phTarget) pel.setAttribute('placeholder', phTarget);
      }
      var ariaEls = document.querySelectorAll('[aria-label], [title]');
      for (var ai2 = 0; ai2 < ariaEls.length; ai2++) {
        var ael = ariaEls[ai2];
        ['aria-label', 'title'].forEach(function (attr) {
          var av = ael.getAttribute(attr);
          if (!av) return;
          var key = attr === 'aria-label' ? '__sgOrigAria' : '__sgOrigTitle';
          if (ael[key] === undefined) {
            if (!/[\u4e00-\u9fff]/.test(av)) return;
            ael[key] = av;
          }
          var aTarget = (lang === 'zh-CN') ? ael[key] : sgTranslateStr(ael[key], lang);
          if (ael.getAttribute(attr) !== aTarget) ael.setAttribute(attr, aTarget);
        });
      }
      if (lang !== 'zh-CN' && !_sgI18nObs && typeof MutationObserver === 'function') {
        _sgI18nObs = new MutationObserver(function () {
          if (_sgI18nBusy || obPrefState.lang === 'zh-CN') return;
          sgApplyAppI18n(obPrefState.lang);
        });
        _sgI18nObs.observe(document.body, { childList: true, subtree: true, characterData: true });
      }
    } finally {
      _sgI18nBusy = false;
    }
  }
  window.sgApplyAppI18n = sgApplyAppI18n;
  window.sgTr = function (s) { return (obPrefState && obPrefState.lang !== 'zh-CN') ? sgTranslateStr(String(s == null ? '' : s), obPrefState.lang) : String(s == null ? '' : s); };
  applyObLang(obPrefState.lang);
})();
document.getElementById('bShowGuide').onclick = function () {
  if (typeof cfgMap !== 'undefined' && cfgMap) {
    var cp = cfgMap.PROFILE || 'auto';
    /* 性能流畅写入 PROFILE=auto + AUTO_IDLE_DOWN=0（均衡底档不下探），智能省电为
     * auto + AUTO_IDLE_DOWN=1：只看 PROFILE 会把性能档误显为智能省电，须二键联判。
     * GAME_BOOST=0 时联动强制 AUTO_IDLE_DOWN=0，不算性能档。 */
    if (cp === 'auto' && String(cfgMap.AUTO_IDLE_DOWN) === '0' && String(cfgMap.GAME_BOOST) !== '0') cp = 'performance';
    else if (cp === 'balanced') cp = 'auto';
    if (cp === 'powersave' || cp === 'auto' || cp === 'performance') obPrefState.profile = cp;
    if (cfgMap.NIGHT_ENABLE !== undefined) obPrefState.night = String(cfgMap.NIGHT_ENABLE) !== '0';
  }
  obPrefState.touched = false;
  openOnboarding(1, true);
};
document.getElementById('bDevHome').onclick = function () {
  document.getElementById('devLinksMask').classList.add('on');
};
document.getElementById('bDevClose').onclick = function () {
  document.getElementById('devLinksMask').classList.remove('on');
};
document.getElementById('devLinksMask').onclick = function (e) {
  if (e.target === this) this.classList.remove('on');
};
document.getElementById('bDevCoolapk').onclick = function () {
  document.getElementById('devLinksMask').classList.remove('on');
  if (!LINK_COOLAPK) { toast('酷安主页链接暂未配置'); return; }
  openExternal(LINK_COOLAPK);
};
document.getElementById('bDevGithub').onclick = function () {
  document.getElementById('devLinksMask').classList.remove('on');
  openExternal(LINK_GITHUB);
};


var _origVisible = window.__hsVisible;
window.__hsVisible = function (vis) {
  if (typeof _origVisible === 'function') _origVisible(vis);
  if (vis && document.body.classList.contains('ob-locked') && obStep === 3 && !(gateState.hasRoot && gateState.hasMod && !gateState.modDisabled)) {
    checkEnvForOnboard({ autoEnter: pref('onboard_done', '0') === '1' });
  }
};

