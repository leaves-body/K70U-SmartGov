/* HyperServo 3-Step Onboarding & Environment Gate */
/* HyperOS 风格新手引导、慢速舒展入场动画与强制环境准入关口 */
var obStep = 1;
var obOpenedFromSettings = false;
var obChecking = false;
var obSplashTimer = null;
var obAnimTimer = null;
var gateState = { hasRoot: false, hasMod: false, modDisabled: false, modVer: '', rootMgr: '', daemonPid: 0, lspOk: false };

function setObThemeIcon() {
  var btn = document.getElementById('bObTheme');
  if (!btn) return;
  var isDark = document.documentElement.dataset.theme === 'dark' ||
    (document.documentElement.dataset.theme !== 'light' && window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
  btn.innerHTML = isDark
    ? '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="5"/><line x1="12" y1="1" x2="12" y2="3"/><line x1="12" y1="21" x2="12" y2="23"/><line x1="4.22" y1="4.22" x2="5.64" y2="5.64"/><line x1="18.36" y1="18.36" x2="19.78" y2="19.78"/><line x1="1" y1="12" x2="3" y2="12"/><line x1="21" y1="12" x2="23" y2="12"/><line x1="4.22" y1="19.78" x2="5.64" y2="18.36"/><line x1="18.36" y1="5.64" x2="19.78" y2="4.22"/></svg>'
    : '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>';
}
setObThemeIcon();
var _bObTh = document.getElementById('bObTheme'); if (_bObTh) _bObTh.onclick = function () {
  var currentlyDark = themeMode === 'dark' || (themeMode === 'auto' && isSystemDark());
  var nextMode = currentlyDark ? 'light' : 'dark';
  prefSet('theme', nextMode);
  applyTheme(nextMode);
};

function playObSplash() {
  var scr = document.getElementById('obScreen');
  var emb = document.getElementById('obWelcomeEmblem');
  if (!scr || !emb) return;
  if (obSplashTimer) { clearTimeout(obSplashTimer); obSplashTimer = null; }
  if (obAnimTimer) { clearTimeout(obAnimTimer); obAnimTimer = null; }
  scr.classList.add('ob-splash', 'ob-animating', 'ob-started');
  var h = scr.clientHeight || window.innerHeight || 800;
  var restCenter = emb.offsetTop + (emb.offsetHeight ? emb.offsetHeight / 2 : 38);
  var dy = Math.round((h * 0.44) - restCenter);
  if (dy < 80 || dy > 360 || isNaN(dy)) dy = 195;
  scr.style.setProperty('--splash-dy', dy + 'px');
  void scr.offsetHeight;
  obSplashTimer = setTimeout(function () {
    requestAnimationFrame(function () {
      scr.classList.remove('ob-splash');
      obAnimTimer = setTimeout(function () {
        scr.classList.remove('ob-animating');
      }, 1200);
    });
  }, 520);
}

function setChkRow(key, tone, text, badgeText, badgeCls) {
  if (typeof window.sgTr === 'function') { text = window.sgTr(text); badgeText = window.sgTr(badgeText); }
  var ic = document.getElementById('icChk' + key);
  var tx = document.getElementById('txChk' + key);
  var bd = document.getElementById('bdChk' + key);
  if (ic) ic.className = 'ob-fi ' + (tone || 'muted');
  if (tx) tx.textContent = text;
  if (bd) { bd.textContent = badgeText; bd.className = 'ob-badge' + (badgeCls ? (' ' + badgeCls) : ''); }
}

var obPrefState = {
  lang: pref('lang', 'zh-CN'),
  profile: 'auto',
  night: true,
  touched: false
};

var OB_I18N = {
  'zh-CN': {
    wTitle: '欢迎使用 HyperServo',
    wLead: 'Xiaomi · REDMI · POCO 澎湃调度伴侣',
    wLeadSuffix: 'HyperOS 澎湃调度伴侣',
    wPlat: '适配骁龙 · 天玑 · 玄戒全平台',
    f1t: '原厂温控优先', f1d: '严格遵循系统热保护与节点归属校验，只让位不抢权',
    f2t: '全场景智能调度', f2d: '游戏稳帧、平台引擎联动、夜间与息屏自动省电无缝切换',
    f3t: '实时遥测与节点自检', f3d: '全簇频率、GPU 限频与分应用规则直连内核节点',
    pTitle: '初始偏好设置', pSub: '按使用习惯快速配置，进入后随时可在设置中修改',
    lblLang: '显示语言', lblTheme: '外观主题', lblProf: '默认调度倾向',
    thAuto: '跟随系统', thLight: '浅色', thDark: '深色',
    pPowT: '极致续航', pPowD: '全程低温长续航',
    pAutoT: '智能省电', pAutoD: '日常省电 · 按载升档', pRec: '推荐',
    pPerfT: '性能流畅', pPerfD: '均衡底档 · 高帧响应',
    nightT: '夜间自动省电', nightD: '23:00–07:00 自动切入低功耗策略',
    cta1: '下一步', note1: '接下来将快速配置偏好并核验 Root 与模块环境',
    cta2: '保存并检测环境', skip2: '跳过，使用默认配置', note2: '偏好将在环境检测通过后自动生效，随时可修改',
    rechk: '重新检测环境',
    gTitleChk: '正在检测运行环境', gSubInit: '将核验 Root 权限与模块状态，未装模块支持只读查看',
    gSubChk: '正在核验 Root 权限与 HyperServo 模块…', gCtaChk: '检测中…',
    gNoteChk: '获取 Root 即可进入；未安装或停用模块时支持只读查看数据',
    gTitleOk: '运行环境已就绪', gTitleOld: '运行环境就绪 · 模块建议更新',
    gSubOk: '{rm} 与 HyperServo {ver} 均已验证通过',
    gSubOld: '{rm} 与 HyperServo {ver} 已连接（推荐 v{min}+）',
    gNoteDmnOn: '守护进程运行中 (PID {pid})',
    gNoteDmnOff: '模块已就绪，可立即拉起守护或进入后手动启停',
    gTitleDis: '模块已停用 · 支持只读进入', gTitleNoMod: '未安装模块 · 支持只读进入',
    gCtaEnter: '进入 HyperServo', gCtaBack: '返回控制台', gCtaRo: '以只读模式进入',
    chkRootT: 'Root 超级用户权限', chkModT: 'HyperServo 核心模块',
    chkDmnT: '调度守护进程', chkLspT: 'LSPosed 前台通道（可选）',
    bdOkRoot: '已授权', bdBadRoot: '未授权', bdOkMod: '已就绪', bdOldMod: '建议更新',
    bdDisMod: '已停用', bdMissMod: '未安装', bdFail: '未通过',
    bdDmnOn: '运行中', bdDmnWait: '待启动', bdDmnOff: '未运行', bdDmnStop: '已停止',
    bdLspOn: '已激活', bdLspOpt: '可选',
    txRootOk: '已通过 {rm} 获取超级用户权限 (uid=0)',
    txRootBad: '未获取到 Root 权限，请在管理器中允许本应用',
    txModOk: '已安装 HyperServo {ver} 且校验通过',
    txModOld: '已安装 {ver}（偏旧，建议更新至 v{min}+）',
    txModDis: '已安装 {ver} 但处于停用状态 · 支持只读浏览',
    txModMiss: '未检测到模块 · 支持只读查看实时硬件遥测',
    txDmnOn: '后台守护运行正常 (PID {pid})',
    txDmnOff: '守护暂未运行，可下方一键启动',
    txLspOn: '毫秒级游戏前台识别已就绪',
    txLspOff: '未启用时自动回退系统兼容模式',
    hwClusters: '{n}簇', hwOk: '已适配', hwCompat: '兼容模式', hwNative: '原生适配',
    hwLegacy: '早期平台兼容', hwNonMi: '通用兼容模式',
    setLangT: '显示语言', setLangS: '切换引导页与核心界面显示语言',
    tabs: { home: '主页', debug: '调试', logs: '日志', settings: '设置' }
  },
  'zh-TW': {
    wTitle: '歡迎使用 HyperServo',
    wLead: 'Xiaomi · REDMI · POCO 澎湃調度伴侶',
    wLeadSuffix: 'HyperOS 澎湃調度伴侶',
    wPlat: '適配驍龍 · 天璣 · 玄戒全平台',
    f1t: '原廠溫控優先', f1d: '嚴格遵循系統熱保護與節點歸屬校驗，只讓位不搶權',
    f2t: '全場景智慧調度', f2d: '遊戲穩幀、平台引擎聯動、夜間與息屏自動省電無縫切換',
    f3t: '即時遙測與節點自檢', f3d: '全簇頻率、GPU 限頻與分應用規則直連核心節點',
    pTitle: '初始偏好設定', pSub: '依使用習慣快速配置，進入後隨時可在設定中修改',
    lblLang: '顯示語言', lblTheme: '外觀主題', lblProf: '預設調度傾向',
    thAuto: '跟隨系統', thLight: '淺色', thDark: '深色',
    pPowT: '極致續航', pPowD: '全程低溫長續航',
    pAutoT: '智慧省電', pAutoD: '日常省電 · 按載升檔', pRec: '推薦',
    pPerfT: '效能流暢', pPerfD: '均衡底檔 · 高幀回應',
    nightT: '夜間自動省電', nightD: '23:00–07:00 自動切入低功耗策略',
    cta1: '下一步', note1: '接下來將快速配置偏好並核驗 Root 與模組環境',
    cta2: '儲存並檢測環境', skip2: '略過，使用預設配置', note2: '偏好將在環境檢測通過後自動生效，隨時可修改',
    rechk: '重新檢測環境',
    gTitleChk: '正在檢測運行環境', gSubInit: '將核驗 Root 權限與模組狀態，未裝模組支援唯讀查看',
    gSubChk: '正在核驗 Root 權限與 HyperServo 模組…', gCtaChk: '檢測中…',
    gNoteChk: '取得 Root 即可進入；未安裝或停用模組時支援唯讀查看數據',
    gTitleOk: '運行環境已就緒', gTitleOld: '運行環境就緒 · 模組建議更新',
    gSubOk: '{rm} 與 HyperServo {ver} 均已驗證通過',
    gSubOld: '{rm} 與 HyperServo {ver} 已連線（推薦 v{min}+）',
    gNoteDmnOn: '守護行程運行中 (PID {pid})',
    gNoteDmnOff: '模組已就緒，可立即拉起守護或進入後手動啟停',
    gTitleDis: '模組已停用 · 支援唯讀進入', gTitleNoMod: '未安裝模組 · 支援唯讀進入',
    gCtaEnter: '進入 HyperServo', gCtaBack: '返回控制台', gCtaRo: '以唯讀模式進入',
    chkRootT: 'Root 超級使用者權限', chkModT: 'HyperServo 核心模組',
    chkDmnT: '調度守護行程', chkLspT: 'LSPosed 前台通道（可選）',
    bdOkRoot: '已授權', bdBadRoot: '未授權', bdOkMod: '已就緒', bdOldMod: '建議更新',
    bdDisMod: '已停用', bdMissMod: '未安裝', bdFail: '未通過',
    bdDmnOn: '運行中', bdDmnWait: '待啟動', bdDmnOff: '未運行', bdDmnStop: '已停止',
    bdLspOn: '已啟用', bdLspOpt: '可選',
    txRootOk: '已透過 {rm} 取得超級使用者權限 (uid=0)',
    txRootBad: '未取得 Root 權限，請在管理器中允許本應用',
    txModOk: '已安裝 HyperServo {ver} 且校驗通過',
    txModOld: '已安裝 {ver}（偏舊，建議更新至 v{min}+）',
    txModDis: '已安裝 {ver} 但處於停用狀態 · 支援唯讀瀏覽',
    txModMiss: '未檢測到模組 · 支援唯讀查看即時硬體遙測',
    txDmnOn: '背景守護運行正常 (PID {pid})',
    txDmnOff: '守護暫未運行，可於下方一鍵啟動',
    txLspOn: '毫秒級遊戲前台識別已就緒',
    txLspOff: '未啟用時自動回退系統相容模式',
    hwClusters: '{n}簇', hwOk: '已適配', hwCompat: '相容模式', hwNative: '原生適配',
    hwLegacy: '早期平台相容', hwNonMi: '通用相容模式',
    setLangT: '顯示語言', setLangS: '切換引導頁與核心介面顯示語言',
    tabs: { home: '主頁', debug: '調試', logs: '日誌', settings: '設定' }
  },
  'en': {
    wTitle: 'Welcome to HyperServo',
    wLead: 'Xiaomi · REDMI · POCO HyperOS Companion',
    wLeadSuffix: 'HyperOS Companion',
    wPlat: 'Snapdragon · Dimensity · XRING Ready',
    f1t: 'OEM Thermal First', f1d: 'Respects stock thermal protection and node ownership — yields cleanly',
    f2t: 'All-Scenario Scheduling', f2d: 'Game frame pacing, platform boost, night & screen-off power saving',
    f3t: 'Live Telemetry & Self-Check', f3d: 'Per-cluster frequencies, GPU ceiling, and per-app kernel rules',
    pTitle: 'Initial Preferences', pSub: 'Quickly tailor defaults — you can change them anytime in Settings',
    lblLang: 'Display Language', lblTheme: 'Appearance', lblProf: 'Default Profile',
    thAuto: 'System', thLight: 'Light', thDark: 'Dark',
    pPowT: 'Max Battery', pPowD: 'Always cool & lasting',
    pAutoT: 'Smart Eco', pAutoD: 'Eco idle · auto boost', pRec: 'Recommended',
    pPerfT: 'Performance', pPerfD: 'Balanced floor · fast',
    nightT: 'Night Power Saving', nightD: 'Auto low-power mode during 23:00–07:00',
    cta1: 'Continue', note1: 'Next: quick preferences, then Root & module verification',
    cta2: 'Save & Check Environment', skip2: 'Skip, use defaults', note2: 'Preferences apply automatically once Root & module are verified',
    rechk: 'Re-check Environment',
    gTitleChk: 'Checking Environment', gSubInit: 'Verifies Root access & module status (read-only without module)',
    gSubChk: 'Verifying Root access & HyperServo module…', gCtaChk: 'Checking…',
    gNoteChk: 'Root access is required; read-only telemetry works without module',
    gTitleOk: 'Environment Ready', gTitleOld: 'Ready · Module Update Recommended',
    gSubOk: '{rm} & HyperServo {ver} verified',
    gSubOld: '{rm} & HyperServo {ver} detected (v{min}+ recommended)',
    gNoteDmnOn: 'Daemon running (PID {pid})',
    gNoteDmnOff: 'Module ready — start daemon below or toggle anytime in console',
    gTitleDis: 'Module Disabled · Read-Only Ready', gTitleNoMod: 'Module Missing · Read-Only Ready',
    gCtaEnter: 'Enter HyperServo', gCtaBack: 'Back to Console', gCtaRo: 'Enter Read-Only Mode',
    chkRootT: 'Root Superuser Access', chkModT: 'HyperServo Core Module',
    chkDmnT: 'Scheduler Daemon', chkLspT: 'LSPosed Foreground Hook (Optional)',
    bdOkRoot: 'Granted', bdBadRoot: 'Denied', bdOkMod: 'Ready', bdOldMod: 'Outdated',
    bdDisMod: 'Disabled', bdMissMod: 'Missing', bdFail: 'Failed',
    bdDmnOn: 'Running', bdDmnWait: 'Idle', bdDmnOff: 'Stopped', bdDmnStop: 'Stopped',
    bdLspOn: 'Active', bdLspOpt: 'Optional',
    txRootOk: 'Superuser access granted via {rm} (uid=0)',
    txRootBad: 'Root access denied — grant HyperServo in your Root manager',
    txModOk: 'HyperServo {ver} installed and verified',
    txModOld: '{ver} installed (outdated — v{min}+ recommended)',
    txModDis: '{ver} installed but disabled · read-only available',
    txModMiss: 'Module not found · read-only live telemetry available',
    txDmnOn: 'Background scheduler active (PID {pid})',
    txDmnOff: 'Daemon not running — start below with one tap',
    txLspOn: 'Low-latency foreground game detection ready',
    txLspOff: 'Falls back to system polling when inactive',
    hwClusters: '{n} Clusters', hwOk: 'Supported', hwCompat: 'Compat', hwNative: 'Native',
    hwLegacy: 'Legacy Compat', hwNonMi: 'Generic Compat',
    setLangT: 'Display Language', setLangS: 'Switch onboarding and core navigation language',
    tabs: { home: 'Home', debug: 'Tune', logs: 'Logs', settings: 'Settings' }
  }
};

function obTr(key, vars) {
  var pack = OB_I18N[obPrefState.lang] || OB_I18N['zh-CN'];
  var s = pack[key] || OB_I18N['zh-CN'][key] || '';
  if (vars) {
    for (var k in vars) {
      if (Object.prototype.hasOwnProperty.call(vars, k)) {
        s = s.replace(new RegExp('\\{' + k + '\\}', 'g'), String(vars[k]));
      }
    }
  }
  return s;
}

function renderGateRowsFromState() {
  if (obChecking) return;
  var hasRoot = gateState.hasRoot, hasMod = gateState.hasMod, modDis = gateState.modDisabled;
  var modOutdated = gateState.modOutdated, daemonPid = gateState.daemonPid, lspOk = gateState.lspOk;
  if (hasRoot) {
    setChkRow('Root', 'green', obTr('txRootOk', { rm: gateState.rootMgr || 'Root' }), obTr('bdOkRoot'), 'ok');
  } else {
    setChkRow('Root', 'red', obTr('txRootBad'), obTr('bdBadRoot'), 'bad');
  }
  if (!hasRoot) {
    setChkRow('Mod', 'red', obTr('txRootBad'), obTr('bdFail'), 'bad');
    setChkRow('Daemon', 'muted', obTr('txRootBad'), obTr('bdDmnOff'), '');
    setChkRow('Lsp', 'muted', obTr('txLspOff'), obTr('bdLspOpt'), '');
  } else if (!hasMod) {
    setChkRow('Mod', 'warn', obTr('txModMiss'), obTr('bdMissMod'), 'warn');
    setChkRow('Daemon', 'muted', obTr('txDmnOff'), obTr('bdDmnOff'), '');
    setChkRow('Lsp', 'muted', obTr('txLspOff'), obTr('bdLspOpt'), '');
  } else if (modDis) {
    setChkRow('Mod', 'warn', obTr('txModDis', { ver: gateState.modVer || '' }), obTr('bdDisMod'), 'warn');
    setChkRow('Daemon', 'warn', obTr('txDmnOff'), obTr('bdDmnStop'), 'warn');
    setChkRow('Lsp', lspOk ? 'green' : 'muted', obTr(lspOk ? 'txLspOn' : 'txLspOff'), obTr(lspOk ? 'bdLspOn' : 'bdLspOpt'), lspOk ? 'ok' : '');
  } else {
    if (modOutdated) {
      setChkRow('Mod', 'warn', obTr('txModOld', { ver: gateState.modVer || '', min: OB_MIN_MOD_VER }), obTr('bdOldMod'), 'warn');
    } else {
      setChkRow('Mod', 'green', obTr('txModOk', { ver: gateState.modVer || '' }), obTr('bdOkMod'), 'ok');
    }
    setChkRow('Daemon', daemonPid ? 'green' : 'warn', daemonPid ? obTr('txDmnOn', { pid: daemonPid }) : obTr('txDmnOff'), obTr(daemonPid ? 'bdDmnOn' : 'bdDmnWait'), daemonPid ? 'ok' : 'warn');
    setChkRow('Lsp', lspOk ? 'green' : 'muted', obTr(lspOk ? 'txLspOn' : 'txLspOff'), obTr(lspOk ? 'bdLspOn' : 'bdLspOpt'), lspOk ? 'ok' : '');
  }
}

function applyObLang(lang) {
  if (!OB_I18N[lang]) lang = 'zh-CN';
  obPrefState.lang = lang;
  prefSet('lang', lang);
  document.documentElement.lang = lang;
  var map = [
    ['obWelcomeTitle', 'wTitle'], ['obWelcomePlat', 'wPlat'],
    ['obFeat1T', 'f1t'], ['obFeat1D', 'f1d'], ['obFeat2T', 'f2t'], ['obFeat2D', 'f2d'],
    ['obFeat3T', 'f3t'], ['obFeat3D', 'f3d'],
    ['obPrefTitle', 'pTitle'], ['obPrefSub', 'pSub'],
    ['obLblLang', 'lblLang'], ['obLblTheme', 'lblTheme'], ['obLblProf', 'lblProf'],
    ['obThAuto', 'thAuto'], ['obThLight', 'thLight'], ['obThDark', 'thDark'],
    ['obProfPowT', 'pPowT'], ['obProfPowD', 'pPowD'],
    ['obProfAutoT', 'pAutoT'], ['obProfAutoD', 'pAutoD'], ['obProfRec', 'pRec'],
    ['obProfPerfT', 'pPerfT'], ['obProfPerfD', 'pPerfD'],
    ['obNightT', 'nightT'], ['obNightD', 'nightD'],
    ['bObSkipPref', 'skip2'], ['bObRecheck', 'rechk'],
    ['obChkRootT', 'chkRootT'], ['obChkModT', 'chkModT'],
    ['obChkDmnT', 'chkDmnT'], ['obChkLspT', 'chkLspT'],
    ['setLangTitle', 'setLangT'], ['setLangSub', 'setLangS']
  ];
  for (var i = 0; i < map.length; i++) {
    var el = document.getElementById(map[i][0]);
    if (el) el.textContent = obTr(map[i][1]);
  }
  var wLead = document.getElementById('obWelcomeLead');
  if (wLead) {
    var devN = (typeof deviceInfo !== 'undefined' && deviceInfo && deviceInfo.market) ? deviceInfo.market : '';
    wLead.textContent = devN ? (devN + ' · ' + obTr('wLeadSuffix')) : obTr('wLead');
  }
  var selLang = document.getElementById('selLang');
  if (selLang && selLang.value !== lang) selLang.value = lang;
  var drBtns = document.querySelectorAll('#drawerLangSeg button');
  for (var m = 0; m < drBtns.length; m++) {
    drBtns[m].classList.toggle('on', drBtns[m].getAttribute('data-lang') === lang);
  }
  if (typeof sgApplyAppI18n === 'function') sgApplyAppI18n(lang);
  var langBtns = document.querySelectorAll('#obLangSeg button');
  for (var j = 0; j < langBtns.length; j++) {
    langBtns[j].classList.toggle('on', langBtns[j].getAttribute('data-lang') === lang);
  }
  var tabs = (OB_I18N[lang] && OB_I18N[lang].tabs) || OB_I18N['zh-CN'].tabs;
  var dockTabs = document.querySelectorAll('#mainDock .tab');
  for (var k = 0; k < dockTabs.length; k++) {
    var pg = dockTabs[k].getAttribute('data-pg');
    var sp = dockTabs[k].querySelector('span');
    if (sp && tabs[pg]) sp.textContent = tabs[pg];
  }
  if (obStep === 1) {
    var c1 = document.getElementById('bObPrimary'), n1 = document.getElementById('obFootNote');
    if (c1) c1.textContent = obTr('cta1');
    if (n1) n1.textContent = obTr('note1');
  } else if (obStep === 2) {
    var c2 = document.getElementById('bObPrimary'), n2 = document.getElementById('obFootNote');
    if (c2) c2.textContent = obTr('cta2');
    if (n2) n2.textContent = obTr('note2');
  } else if (obStep === 3) {
    renderObHwStrip();
    renderGateRowsFromState();
    renderGateSummary();
  }
}

function syncObPrefControls() {
  var thBtns = document.querySelectorAll('#obThemeSeg button');
  for (var i = 0; i < thBtns.length; i++) {
    thBtns[i].classList.toggle('on', thBtns[i].getAttribute('data-th') === themeMode);
  }
  var pBtns = document.querySelectorAll('#obProfGrid .ob-prof-card');
  for (var j = 0; j < pBtns.length; j++) {
    pBtns[j].classList.toggle('on', pBtns[j].getAttribute('data-prof') === obPrefState.profile);
  }
  var pEmb = document.getElementById('obPrefEmblem');
  if (pEmb) {
    var nextProf = obPrefState.profile || 'auto';
    if (pEmb.getAttribute('data-prof') !== nextProf) {
      pEmb.classList.remove('calibrating', 'nudge');
      void pEmb.offsetWidth;
      pEmb.setAttribute('data-prof', nextProf);
      pEmb.classList.add('nudge');
    }
  }
  var sw = document.getElementById('obSwNight');
  if (sw) sw.classList.toggle('on', !!obPrefState.night);
  applyObLang(obPrefState.lang);
}

function setObStep(step, deferGateRender) {
  obStep = step;
  var scr = document.getElementById('obScreen');
  if (step !== 1 && scr) scr.classList.remove('ob-splash', 'ob-animating');
  var bodyEl = scr ? scr.querySelector('.ob-body') : null;
  if (bodyEl) bodyEl.scrollTop = 0;
  document.getElementById('obView1').classList.toggle('on', step === 1);
  document.getElementById('obView2').classList.toggle('on', step === 2);
  if (step === 2) {
    var _pe = document.getElementById('obPrefEmblem');
    if (_pe) {
      _pe.setAttribute('data-prof', obPrefState.profile || 'auto');
      _pe.classList.remove('calibrating', 'nudge');
      void _pe.offsetWidth;
      _pe.classList.add('calibrating');
      setTimeout(function () { if (_pe) _pe.classList.remove('calibrating'); }, 850);
    }
  }
  document.getElementById('obView3').classList.toggle('on', step === 3);
  var isPureGate = (step === 3 && pref('onboard_done', '0') === '1' && !obOpenedFromSettings);
  document.getElementById('obDot1').classList.toggle('on', step === 1);
  document.getElementById('obDot2').classList.toggle('on', step === 2);
  document.getElementById('obDot3').classList.toggle('on', step === 3);
  var dotsEl = document.querySelector('#obScreen .ob-dots');
  if (dotsEl) dotsEl.style.visibility = isPureGate ? 'hidden' : 'visible';
  document.getElementById('bObBack').classList.toggle('hide', step === 1 || isPureGate);
  var cta = document.getElementById('bObPrimary');
  var skipBtn = document.getElementById('bObSkipPref');
  var rechk = document.getElementById('bObRecheck');
  var note = document.getElementById('obFootNote');
  if (step === 1) {
    cta.disabled = false;
    cta.textContent = obTr('cta1');
    if (skipBtn) skipBtn.style.display = 'none';
    rechk.style.display = 'none';
    note.textContent = obTr('note1');
  } else if (step === 2) {
    cta.disabled = false;
    cta.textContent = obTr('cta2');
    if (skipBtn) skipBtn.style.display = 'block';
    rechk.style.display = 'none';
    note.textContent = obTr('note2');
    syncObPrefControls();
  } else {
    if (skipBtn) skipBtn.style.display = 'none';
    rechk.style.display = 'block';
    if (!deferGateRender) renderGateSummary();
  }
}

function openOnboarding(startStep, fromSettings) {
  obOpenedFromSettings = !!fromSettings;
  var scr = document.getElementById('obScreen');
  if (!scr) return;
  document.body.classList.add('ob-locked');
  scr.classList.remove('leaving');
  if ((startStep || 1) === 1) scr.classList.add('ob-splash', 'ob-animating');
  scr.classList.add('on', 'ob-started');
  setObThemeIcon();
  applyObLang(obPrefState.lang);
  if (startStep === 3) {
    obChecking = true;
    setObStep(3, true);
    obChecking = false;
    checkEnvForOnboard({ autoEnter: false });
  } else {
    setObStep(startStep || 1);
    if ((startStep || 1) === 1) playObSplash();
  }
}

var obEnterBusy = false;
/* API 兼容门：有模块时 apiVer 必须已知且在 [APP_MIN_API_VER, APP_MAX_API_VER]
 * 内才可进入/写偏好。未知（telemetry 未核验到）同样 fail-closed，不能绕过。 */
function obApiGateState() {
  if (!gateState.hasMod) return 'ok';
  var v = Number(gateState.apiVer) || 0;
  if (!v) return 'unknown';
  if (v < APP_MIN_API_VER || v > APP_MAX_API_VER || gateState.apiIncompatible) return 'bad';
  return 'ok';
}
function unlockAndEnter() {
  if (!gateState.hasRoot) {
    toast('未获取到 Root 权限，无法进入');
    return false;
  }
  if (obApiGateState() !== 'ok' && !obOpenedFromSettings) {
    toast(obApiGateState() === 'unknown'
      ? '尚未核验模块 API 版本，无法进入，请重新检测环境'
      : '模块 API v' + (gateState.apiVer || '?') + ' 与当前客户端不兼容（支持 v' + APP_MIN_API_VER + '–v' + APP_MAX_API_VER + '），请升级客户端或模块后重试', 'err');
    return false;
  }
  if (obEnterBusy) return false;
  var finishEnter = function () {
    syncReadOnlyUI();
    prefSet('onboard_done', '1');
    var scr = document.getElementById('obScreen');
    if (scr) {
      scr.classList.add('leaving');
      setTimeout(function () {
        scr.classList.remove('on', 'leaving');
        document.body.classList.remove('ob-locked');
        document.documentElement.removeAttribute('data-ob-init');
        loadStatus();
      }, 240);
    } else {
      document.body.classList.remove('ob-locked');
      document.documentElement.removeAttribute('data-ob-init');
      loadStatus();
    }
    return true;
  };
  // 从设置打开且 API 不兼容时只允许返回控制台，偏好绝不写入模块
  if (obPrefState.touched && gateState.hasMod && obApiGateState() !== 'ok') {
    obPrefState.touched = false;
    toast('模块 API 不兼容，偏好未保存', 'err');
  }
  // 偏好需写入模块时：等 setbatch 真成功才标记完成并进入；失败保留 touched、不写 onboard_done，可重试
  // 联动：NIGHT_ENABLE 同步 NIGHT_SMART_ACTIVE（与保存/导入同一不变量）
  if (obPrefState.touched && gateState.hasMod && !gateState.modDisabled && obApiGateState() === 'ok') {
    obEnterBusy = true;
    var nightV = obPrefState.night ? '1' : '0';
    var batchArgs = '';
    if (obPrefState.profile === 'performance') {
      batchArgs = 'PROFILE=auto GAME_BOOST=1 AUTO_IDLE_DOWN=0 AUTO_BURST_BOOST=1 AUTO_GPU_GAME=1 AUTO_SCENE_SENSE=1';
    } else if (obPrefState.profile === 'powersave') {
      batchArgs = 'PROFILE=powersave AUTO_IDLE_DOWN=1';
    } else {
      batchArgs = 'PROFILE=auto GAME_BOOST=1 AUTO_IDLE_DOWN=1 AUTO_BURST_BOOST=1 AUTO_GPU_GAME=1 AUTO_SCENE_SENSE=1';
    }
    exec(CTL + 'setbatch ' + batchArgs + ' NIGHT_ENABLE=' + nightV + ' NIGHT_SMART_ACTIVE=' + nightV)
      .then(function (r) {
        obEnterBusy = false;
        if (!execOk(r)) {
          toast('偏好保存失败：' + execErrMsg(r, '写入失败') + '，请重试', 'err');
          return;
        }
        obPrefState.touched = false;
        finishEnter();
      })
      .catch(function (e) {
        obEnterBusy = false;
        toast('偏好保存失败：' + ((e && e.message) || e || '写入失败') + '，请重试', 'err');
      });
    return true;
  }
  return finishEnter();
}

var OB_MIN_MOD_VER = '3.0.4';

function obCmpVer(a, b) {
  if (typeof cmpVer === 'function') return cmpVer(a, b);
  var sa = String(a || '').replace(/^v/i, '').trim();
  var sb = String(b || '').replace(/^v/i, '').trim();
  var ia = sa.indexOf('-'), ib = sb.indexOf('-');
  var pa = (ia >= 0 ? sa.slice(0, ia) : sa).split('.');
  var pb = (ib >= 0 ? sb.slice(0, ib) : sb).split('.');
  for (var i = 0; i < Math.max(pa.length, pb.length); i++) {
    var na = parseInt(pa[i], 10) || 0, nb = parseInt(pb[i], 10) || 0;
    if (na !== nb) return na > nb ? 1 : -1;
  }
  var xa = ia >= 0 ? sa.slice(ia + 1) : '', xb = ib >= 0 ? sb.slice(ib + 1) : '';
  if (!xa && !xb) return 0;
  if (!xa) return 1;
  if (!xb) return -1;
  return xa === xb ? 0 : (xa > xb ? 1 : -1);
}

function renderObHwStrip() {
  var strip = document.getElementById('obHwStrip');
  if (!strip) return;
  var hw = gateState.hw;
  if (!gateState.hasRoot || !hw || (!hw.model && !hw.soc)) {
    strip.classList.remove('on');
    return;
  }
  var ic = document.getElementById('icObHw');
  var ttl = document.getElementById('txObHwTitle');
  var sub = document.getElementById('txObHwSub');
  var bd = document.getElementById('bdObHw');
  var brand = (hw.brand || '').toLowerCase();
  var socRaw = (hw.soc || '').trim();
  var socUp = socRaw.toUpperCase();
  var isMi = !brand || brand.indexOf('xiaomi') >= 0 || brand.indexOf('redmi') >= 0 || brand.indexOf('poco') >= 0;
  var isLegacy = /^(SM8250|SM8350|SM7325|SM7225|MT6893|MT6891|MT6877|MT6853)/.test(socUp);
  var parts = [];
  if (hw.clusters > 0) parts.push(obTr('hwClusters', { n: hw.clusters }));
  if (hw.hz > 0) parts.push(hw.hz + 'Hz');
  if (!isMi) parts.push(obTr('hwNonMi'));
  else if (isLegacy) parts.push(obTr('hwLegacy'));
  else parts.push(obTr('hwNative'));
  if (ttl) ttl.textContent = (hw.model || 'Xiaomi') + (socRaw ? (' · ' + socRaw) : '');
  if (sub) sub.textContent = parts.join(' · ');
  var warnMode = (!isMi || isLegacy);
  if (ic) ic.className = 'ob-fi ' + (warnMode ? 'warn' : 'blue');
  if (bd) {
    bd.textContent = warnMode ? obTr('hwCompat') : obTr('hwOk');
    bd.className = 'ob-badge ' + (warnMode ? 'warn' : 'ok');
  }
  strip.classList.add('on');
}

function renderGateSummary() {
  if (obStep !== 3) return;
  var emb = document.getElementById('obGateEmblem');
  var ico = document.getElementById('obGateIcon');
  var ttl = document.getElementById('obGateTitle');
  var sub = document.getElementById('obGateSub');
  var cta = document.getElementById('bObPrimary');
  var note = document.getElementById('obFootNote');
  var help = document.getElementById('obHelpBox');
  var hTtl = document.getElementById('obHelpTitle');
  var hDesc = document.getElementById('obHelpDesc');
  var hActs = document.getElementById('obHelpActs');

  if (obChecking) {
    emb.className = 'ob-emblem checking';
    ico.innerHTML = '<path class="ob-spin" style="transform-origin:center" d="M21 12a9 9 0 1 1-6.22-8.56"/>';
    ttl.textContent = obTr('gTitleChk');
    sub.textContent = obTr('gSubChk');
    cta.disabled = true;
    cta.textContent = obTr('gCtaChk');
    note.textContent = obTr('gNoteChk');
    help.classList.remove('on');
    return;
  }

  var ready = gateState.hasRoot && gateState.hasMod;
  if (ready && obApiGateState() !== 'ok' && !obOpenedFromSettings) {
    var apiUnknown = obApiGateState() === 'unknown';
    emb.className = 'ob-emblem bad';
    ico.innerHTML = '<rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>';
    ttl.textContent = apiUnknown ? '无法核验模块 API 版本' : '模块 API 版本不兼容';
    sub.textContent = apiUnknown
      ? '未能从模块读取 API 版本，为避免契约不兼容已阻止进入，请重新检测环境'
      : '模块 API v' + (gateState.apiVer || '?') + ' 超出当前客户端支持范围（v' + APP_MIN_API_VER + '–v' + APP_MAX_API_VER + '），已阻止进入以防写入不兼容契约';
    cta.disabled = true;
    cta.textContent = apiUnknown ? 'API 未核验，禁止进入' : 'API 不兼容，禁止进入';
    note.textContent = '升级客户端或模块至兼容版本后重新检测即可进入';
    help.classList.add('on');
    hTtl.textContent = '如何恢复兼容？';
    hDesc.textContent = '请下载与当前模块匹配的最新客户端，或刷入与当前客户端匹配的模块版本，完成后点「重新检测环境」。';
    hActs.className = 'ob-help-acts';
    hActs.innerHTML = '<button class="ob-help-btn accent" id="bObDlApi">下载最新版</button><button class="ob-help-btn" id="bObGdApi">查看更新说明</button>';
    document.getElementById('bObDlApi').onclick = function () { openExternal(LINK_DOWNLOAD); };
    document.getElementById('bObGdApi').onclick = function () { openExternal(LINK_GUIDE); };
    if (typeof window.sgApplyAppI18n === 'function' && typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN') window.sgApplyAppI18n(obPrefState.lang);
    return;
  }
  if (ready && !gateState.modDisabled) {
    var outdated = !!gateState.modOutdated;
    emb.className = outdated ? 'ob-emblem warn' : 'ob-emblem ok';
    ico.innerHTML = outdated
      ? '<circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>'
      : '<polyline points="20 6 9 17 4 12"/>';
    ttl.textContent = outdated ? obTr('gTitleOld') : obTr('gTitleOk');
    sub.textContent = obTr(outdated ? 'gSubOld' : 'gSubOk', { rm: gateState.rootMgr || 'Root', ver: gateState.modVer || '', min: OB_MIN_MOD_VER });
    cta.disabled = false;
    cta.textContent = obOpenedFromSettings ? obTr('gCtaBack') : obTr('gCtaEnter');
    note.textContent = gateState.daemonPid ? obTr('gNoteDmnOn', { pid: gateState.daemonPid }) : obTr('gNoteDmnOff');
    if (outdated) {
      help.classList.add('on');
      hTtl.textContent = '检测到旧版模块（当前 ' + (gateState.modVer || '') + '）';
      hDesc.textContent = '当前 App 推荐搭配 HyperServo v' + OB_MIN_MOD_VER + ' 及以上模块，旧版缺少全机型屏幕刷新率自适应与新平台节点支持。你仍可直接进入，或先下载新版覆盖刷入。';
      hActs.className = 'ob-help-acts';
      hActs.innerHTML = '<button class="ob-help-btn accent" id="bObDlOld">下载新版模块</button><button class="ob-help-btn" id="bObGdOld">查看更新说明</button>';
      document.getElementById('bObDlOld').onclick = function () { openExternal(LINK_DOWNLOAD); };
      document.getElementById('bObGdOld').onclick = function () { openExternal(LINK_GUIDE); };
    } else if (!gateState.daemonPid) {
      help.classList.add('on');
      hTtl.textContent = '调度守护进程暂未运行';
      hDesc.textContent = '模块文件完整且处于启用状态，但后台调度守护尚未拉起。点击下方可立即启动，或直接进入控制台后再开启。';
      hActs.className = 'ob-help-acts single';
      hActs.innerHTML = '<button class="ob-help-btn accent" id="bObQuickStart">一键启动守护进程</button>';
      document.getElementById('bObQuickStart').onclick = function () {
        this.disabled = true;
        this.textContent = '正在启动守护…';
        exec(CTL + 'daemon-start').then(function () {
          toast('已启动调度守护进程');
          checkEnvForOnboard({ autoEnter: false });
        }).catch(function () {
          toast('启动失败，请进入后查看日志');
          checkEnvForOnboard({ autoEnter: false });
        });
      };
    } else {
      help.classList.remove('on');
    }
    if (typeof window.sgApplyAppI18n === 'function' && typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN') window.sgApplyAppI18n(obPrefState.lang);
    return;
  }

  if (ready && gateState.modDisabled) {
    emb.className = 'ob-emblem warn';
    ico.innerHTML = '<circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>';
    ttl.textContent = obTr('gTitleDis');
    sub.textContent = '已通过 ' + (gateState.rootMgr || 'Root') + ' 校验，可直接进入查看实时硬件数据，修改参数需先启用模块';
    cta.disabled = false;
    cta.textContent = obTr('gCtaRo');
    note.textContent = '启用模块后将自动解锁切档、限频与分应用策略';
    help.classList.add('on');
    hTtl.textContent = '快捷启用 HyperServo 模块';
    hDesc.textContent = '检测到 ' + (gateState.modVer || '模块') + ' 文件完整但存在停用标记（disable）。可先点下方按钮一键启用，或直接以只读模式进入查看数据。';
    hActs.className = 'ob-help-acts single';
    hActs.innerHTML = '<button class="ob-help-btn accent" id="bObQuickEnable">一键启用模块并重检</button>';
    document.getElementById('bObQuickEnable').onclick = function () {
      this.disabled = true;
      this.textContent = '正在启用…';
      exec(CTL + 'enable').then(function () {
        toast('已启用模块');
        checkEnvForOnboard({ autoEnter: false });
      }).catch(function () {
        toast('启用失败，请检查 Root 权限');
        checkEnvForOnboard({ autoEnter: false });
      });
    };
    if (typeof window.sgApplyAppI18n === 'function' && typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN') window.sgApplyAppI18n(obPrefState.lang);
    return;
  }

  emb.className = 'ob-emblem bad';
  ico.innerHTML = '<rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>';
  cta.disabled = true;
  help.classList.add('on');

  if (!bridgeOK) {
    ttl.textContent = '缺少 Root 运行环境';
    sub.textContent = '未检测到客户端 Root Shell 桥接接口，无法进入';
    cta.textContent = '无 Root 环境，禁止进入';
    note.textContent = '请在 Xiaomi / Redmi / POCO 设备上通过 HyperServo 客户端打开';
    hTtl.textContent = '请在客户端内运行';
    hDesc.textContent = '当前环境未注入 Root Shell 接口（ksu.exec）。请安装 HyperServo 客户端并授予 Root 权限。';
    hActs.className = 'ob-help-acts';
    hActs.innerHTML = '<button class="ob-help-btn accent" id="bObDl1">下载模块</button><button class="ob-help-btn" id="bObGd1">使用教程</button>';
    document.getElementById('bObDl1').onclick = function () { openExternal(LINK_DOWNLOAD); };
    document.getElementById('bObGd1').onclick = function () { openExternal(LINK_GUIDE); };
  } else if (!gateState.hasRoot) {
    ttl.textContent = '需要 Root 权限';
    sub.textContent = '未获取到超级用户权限，暂不允许进入控制台';
    cta.textContent = '未授权 Root，禁止进入';
    note.textContent = '授权后切回本应用将自动重新检测';
    hTtl.textContent = '如何授予 Root 权限？';
    hDesc.textContent = '点击「打开 Root 管理器」，在超级用户列表中允许 HyperServo 获取 Root 权限（临时 Root 同样支持），授权后切回本应用即可自动重新检测。';
    hActs.className = 'ob-help-acts';
    hActs.innerHTML = '<button class="ob-help-btn accent" id="bObOpenMgr">打开 Root 管理器</button><button class="ob-help-btn" id="bObGd2">查看 Root 教程</button>';
    document.getElementById('bObOpenMgr').onclick = function () {
      try {
        var r = (window.ksu && ksu.openRootManager) ? ksu.openRootManager() : '';
        if (r) { toast('已打开 ' + r + '，请允许 HyperServo 的 Root 请求'); }
        else { toast('未找到已安装的 Root 管理器，请手动打开 KernelSU / Magisk / APatch'); }
      } catch (e) { toast('打开失败，请手动打开 Root 管理器'); }
    };
    document.getElementById('bObGd2').onclick = function () { openExternal(LINK_GUIDE); };
  } else {
    emb.className = 'ob-emblem warn';
    ico.innerHTML = '<circle cx="12" cy="12" r="9"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>';
    ttl.textContent = obTr('gTitleNoMod');
    sub.textContent = '已获取 ' + (gateState.rootMgr || 'Root') + ' 权限，可先进入查看 CPU/GPU 频率、温度与电量，调度修改需安装模块后解锁';
    cta.disabled = false;
    cta.textContent = '以只读模式进入（仅查看数据）';
    note.textContent = '刷入 HyperServo 模块并重启即可解锁全部控制功能';
    hTtl.textContent = '尚未安装 HyperServo 调度模块';
    hDesc.textContent = '未在 /data/adb/modules/hyperservo/ 检测到模块文件。你可以先以只读模式体验界面和实时硬件遥测，或前往下载最新模块刷入。';
    hActs.className = 'ob-help-acts';
    hActs.innerHTML = '<button class="ob-help-btn accent" id="bObDl2">前往下载模块</button><button class="ob-help-btn" id="bObGd3">查看刷入教程</button>';
    document.getElementById('bObDl2').onclick = function () { openExternal(LINK_DOWNLOAD); };
    document.getElementById('bObGd3').onclick = function () { openExternal(LINK_GUIDE); };
  }
  if (typeof window.sgApplyAppI18n === 'function' && typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN') {
    window.sgApplyAppI18n(obPrefState.lang);
  }
}

function checkEnvForOnboard(opts) {
  opts = opts || {};
  if (obChecking) return;
  obChecking = true;
  /* 重检不得把已知 API 兼容结论冲掉，否则重检一次即可绕过兼容门 */
  var prevApiVer = Number(gateState.apiVer) || 0;
  var prevApiIncompat = !!gateState.apiIncompatible;
  var prevModVer = gateState.modVer || '';
  if (!opts.silent) {
    gateState = { hasRoot: false, hasMod: false, modDisabled: false, modOutdated: false, modVer: '', rootMgr: '', daemonPid: 0, lspOk: false, hw: null, apiVer: prevApiVer, apiIncompatible: prevApiIncompat };
    renderObHwStrip();
  }
  setChkRow('Root', 'blue', '正在请求并核验超级用户权限…', '检测中', 'info');
  setChkRow('Mod', 'muted', '等待 Root 校验后检测模块路径…', '待检测', '');
  setChkRow('Daemon', 'muted', '等待核验守护进程状态…', '待检测', '');
  setChkRow('Lsp', 'muted', '等待检测 LSPosed 前台通道…', '可选', '');
  renderGateSummary();

  if (!bridgeOK) {
    obChecking = false;
    setChkRow('Root', 'red', '未检测到客户端 Root Shell 接口', '未授权', 'bad');
    setChkRow('Mod', 'red', '无 Root 权限，无法访问模块目录', '未通过', 'bad');
    setChkRow('Daemon', 'muted', '无法读取守护进程状态', '未运行', '');
    setChkRow('Lsp', 'muted', '未启用时自动回退系统兼容模式', '可选', '');
    if (opts.silent) {
      document.body.classList.add('ob-locked');
      var s0 = document.getElementById('obScreen');
      if (s0) { s0.classList.remove('leaving'); s0.classList.add('on'); }
      setObStep(3);
    } else {
      renderGateSummary();
    }
    return;
  }

  var probe =
    'id; ' +
    'if [ -d /data/adb/ksu ]; then echo "RM=KernelSU"; ' +
    'elif [ -d /data/adb/ap ]; then echo "RM=APatch"; ' +
    'elif [ -d /data/adb/magisk ]; then echo "RM=Magisk"; ' +
    'else echo "RM=Root"; fi; ' +
    'if [ -f /data/adb/modules/hyperservo/bin/ctl.sh ]; then ' +
      'echo "MOD=OK"; ' +
      'grep "^version=" /data/adb/modules/hyperservo/module.prop 2>/dev/null | head -n1; ' +
      '{ [ -f /data/adb/modules/hyperservo/disable ] || [ -f /data/adb/hyperservo/disabled ] || [ -f /data/adb/hyperservo/user.disabled ] || [ -f /data/adb/hyperservo/guard.disabled ]; } && echo "MOD_DIS=1" || echo "MOD_DIS=0"; ' +
    'else echo "MOD=MISS"; fi; ' +
    'if [ -f /data/adb/hyperservo/scened.pid ] && kill -0 "$(cat /data/adb/hyperservo/scened.pid 2>/dev/null)" 2>/dev/null; then ' +
      'echo "DAEMON=$(cat /data/adb/hyperservo/scened.pid 2>/dev/null)"; ' +
    'else echo "DAEMON=0"; fi; ' +
    "awk -F'|' -v b=\"$(($(date +%s)-$(cut -d. -f1 /proc/uptime)))\" '$2 ~ /^[0-9]+$/ && int($2/1000)>=b {ok=1} END {exit !ok}' /data/system/hyperservo_fg && echo \"LSP=1\" || echo \"LSP=0\"; " +
    'echo "HW_MODEL=$(getprop ro.product.marketname 2>/dev/null || getprop ro.product.model 2>/dev/null)"; ' +
    'echo "HW_BRAND=$(getprop ro.product.brand 2>/dev/null)"; ' +
    'echo "HW_SOC=$(getprop ro.soc.model 2>/dev/null || getprop ro.hardware 2>/dev/null)"; ' +
    'echo "HW_CLUSTERS=$(ls -d /sys/devices/system/cpu/cpufreq/policy[0-9]* 2>/dev/null | wc -l)"; ' +
    'echo "HW_HZ=$(cat /data/adb/hyperservo/disp_hz.cache 2>/dev/null || echo 120)"';

  exec(probe, { timeout: 8000 }).then(function (r) {
    var out = (r && r.stdout) || '';
    var hasRoot = out.indexOf('uid=0') >= 0;
    var rmM = out.match(/RM=([A-Za-z0-9_]+)/);
    var verM = out.match(/^version=(.+)$/m);
    var hasMod = hasRoot && out.indexOf('MOD=OK') >= 0;
    var modDis = hasMod && out.indexOf('MOD_DIS=1') >= 0;
    var dM = out.match(/DAEMON=(\d+)/);
    var daemonPid = (hasMod && dM) ? (parseInt(dM[1], 10) || 0) : 0;
    var lspOk = hasRoot && out.indexOf('LSP=1') >= 0;
    var hwModelM = out.match(/^HW_MODEL=(.*)$/m);
    var hwBrandM = out.match(/^HW_BRAND=(.*)$/m);
    var hwSocM = out.match(/^HW_SOC=(.*)$/m);
    var hwClM = out.match(/^HW_CLUSTERS=\s*(\d+)/m);
    var hwHzM = out.match(/^HW_HZ=(\d+)/m);
    var modVerStr = verM ? ('v' + verM[1].trim().replace(/^v/, '')) : '';
    var modOutdated = !!(hasMod && !modDis && modVerStr && obCmpVer(modVerStr, OB_MIN_MOD_VER) < 0);

    gateState = {
      hasRoot: hasRoot,
      hasMod: hasMod,
      modDisabled: modDis,
      modOutdated: modOutdated,
      modVer: modVerStr,
      rootMgr: rmM ? rmM[1] : 'Root',
      daemonPid: daemonPid,
      lspOk: lspOk,
      apiVer: (hasMod && prevModVer && prevModVer === modVerStr) ? prevApiVer : 0,
      apiIncompatible: (hasMod && prevModVer && prevModVer === modVerStr) ? prevApiIncompat : false,
      hw: hasRoot ? {
        model: hwModelM ? hwModelM[1].trim() : '',
        brand: hwBrandM ? hwBrandM[1].trim() : '',
        soc: hwSocM ? hwSocM[1].trim() : '',
        clusters: hwClM ? (parseInt(hwClM[1], 10) || 0) : 0,
        hz: hwHzM ? (parseInt(hwHzM[1], 10) || 120) : 120
      } : null
    };
    var finishCheck = function () {
      obChecking = false;
      renderGateRowsFromState();
      renderObHwStrip();
      syncReadOnlyUI();
      if (opts.silent) {
        if (!hasRoot) {
          document.body.classList.add('ob-locked');
          var s1 = document.getElementById('obScreen');
          if (s1) { s1.classList.remove('leaving'); s1.classList.add('on'); }
          setObStep(3);
        } else {
          loadStatus();
        }
        return;
      }
      renderGateSummary();
      if (opts.autoEnter && hasRoot && hasMod && !modDis) {
        unlockAndEnter();
      }
    };
    /* 探针串为只读白名单登记内容不能改，API 版本另走 ctl telemetry 核验；
     * 核验完成前 obChecking 保持 true、CTA 禁用，自动进入也在核验之后。 */
    if (hasMod && !opts.silent) {
      exec(CTL + 'telemetry', { timeout: 9000 }).then(function (tr) {
        try {
          var d = JSON.parse((tr && tr.stdout) || '{}');
          if (d && !d.mod_missing && (d.version || d.daemon_pid !== undefined || d.enabled !== undefined)) {
            gateState.apiVer = (d.api_version !== undefined && d.api_version !== null && d.api_version !== '') ? Number(d.api_version) : 1;
            gateState.apiIncompatible = (gateState.apiVer > APP_MAX_API_VER);
          }
        } catch (e) {}
        finishCheck();
      }).catch(function () { finishCheck(); });
    } else {
      finishCheck();
    }
  }).catch(function () {
    obChecking = false;
    gateState = { hasRoot: false, hasMod: false, modDisabled: false, modVer: '', rootMgr: '', daemonPid: 0, lspOk: false, apiVer: prevApiVer, apiIncompatible: prevApiIncompat };
    setChkRow('Root', 'red', 'Root 请求被拒绝或超时，请授权后重试', '未授权', 'bad');
    setChkRow('Mod', 'red', '无 Root 权限，无法核验模块状态', '未通过', 'bad');
    setChkRow('Daemon', 'muted', '无法检测守护进程', '未运行', '');
    setChkRow('Lsp', 'muted', '未启用时自动回退系统兼容模式', '可选', '');
    if (opts.silent) {
      document.body.classList.add('ob-locked');
      var s2 = document.getElementById('obScreen');
      if (s2) { s2.classList.remove('leaving'); s2.classList.add('on'); }
      setObStep(3);
    } else {
      renderGateSummary();
    }
  });
}

document.getElementById('bObBack').onclick = function () {
  if (obStep === 3) setObStep(2);
  else if (obStep === 2) setObStep(1);
};
document.getElementById('bObRecheck').onclick = function () { checkEnvForOnboard({ autoEnter: false }); };
document.getElementById('bObSkipPref').onclick = function () {
  obPrefState.touched = false;
  setObStep(3, true);
  checkEnvForOnboard({ autoEnter: false });
};
document.getElementById('bObPrimary').onclick = function () {
  if (obStep === 1) {
    setObStep(2);
  } else if (obStep === 2) {
    obPrefState.touched = true;
    setObStep(3, true);
    checkEnvForOnboard({ autoEnter: false });
  } else {
    unlockAndEnter();
  }
};
