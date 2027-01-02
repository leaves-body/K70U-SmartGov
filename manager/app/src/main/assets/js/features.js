/* HyperServo Game Scanner, Updater, Modals & Backup */
/* ==================== 一键扫描已装游戏 ==================== */
var KNOWN_GAMES = {
  'com.miHoYo.Yuanshen': '原神',
  'com.miHoYo.ys.bilibili': '原神 (B服)',
  'com.miHoYo.ys.mi': '原神 (小米)',
  'com.miHoYo.GenshinImpact': 'Genshin Impact',
  'com.miHoYo.hkrpg': '崩坏：星穹铁道',
  'com.miHoYo.hkrpg.bilibili': '崩坏：星穹铁道 (B服)',
  'com.HoYoverse.hkrpgoversea': 'Honkai: Star Rail',
  'com.miHoYo.Nap': '绝区零',
  'com.miHoYo.Nap.bilibili': '绝区零 (B服)',
  'com.HoYoverse.Nap': 'Zenless Zone Zero',
  'com.miHoYo.enterprise.NGHSoD': '崩坏3',
  'com.miHoYo.bh3.bilibili': '崩坏3 (B服)',
  'com.miHoYo.bh3.mi': '崩坏3 (小米)',
  'com.kurogame.mingchao': '鸣潮',
  'com.kurogame.mingchao.bilibili': '鸣潮 (B服)',
  'com.kurogame.wutheringwaves.global': 'Wuthering Waves',
  'com.kurogame.haru.hero': '战双帕弥什',
  'com.kurogame.haru.bilibili': '战双帕弥什 (B服)',
  'com.tencent.tmgp.sgame': '王者荣耀',
  'com.tencent.tmgp.sgamece': '王者荣耀体验服',
  'com.tencent.tmgp.pubgmhd': '和平精英',
  'com.tencent.ig': 'PUBG MOBILE',
  'com.tencent.jkchess': '金铲铲之战',
  'com.tencent.lolm': '英雄联盟手游',
  'com.tencent.tmgp.cf': '穿越火线：枪战王者',
  'com.tencent.tmgp.cod': '使命召唤手游',
  'com.tencent.mf.uam': '暗区突围',
  'com.tencent.tmgp.dfm': '三角洲行动',
  'com.tencent.tmgp.speedmobile': 'QQ飞车',
  'com.tencent.tmgp.bh3': '崩坏3',
  'com.netease.l22': '永劫无间手游',
  'com.netease.l22.mi': '永劫无间手游',
  'com.netease.nshm': '逆水寒',
  'com.netease.party': '蛋仔派对',
  'com.netease.dwrg': '第五人格',
  'com.netease.sky': '光·遇',
  'com.netease.x19': '我的世界',
  'com.mojang.minecraftpe': 'Minecraft',
  'com.hypergryph.arknights': '明日方舟',
  'com.hypergryph.arknights.bilibili': '明日方舟 (B服)',
  'com.RoamingStar.BlueArchive': '蔚蓝档案',
  'com.nexon.bluearchive': 'Blue Archive',
  'com.dragonli.projectsnow.lhm': '尘白禁区',
  'com.Sunborn.SnqxExilium': '少女前线2：追放',
  'com.shenlan.m.reverse1999': '重返未来：1999',
  'com.papegames.lysk.cn': '恋与深空',
  'com.pwrd.hotta.laohu': '幻塔',
  'com.riotgames.league.wildrift': 'Wild Rift'
};
var KNOWN_GAME_PREFIXES = ['com.miHoYo.', 'com.HoYoverse.', 'com.kurogame.', 'com.tencent.tmgp.', 'com.hypergryph.'];
var scannedGames = [];

function isKnownGamePkg(pkg) {
  if (KNOWN_GAMES[pkg]) return true;
  for (var i = 0; i < KNOWN_GAME_PREFIXES.length; i++) {
    if (pkg.indexOf(KNOWN_GAME_PREFIXES[i]) === 0) return true;
  }
  return false;
}

function renderGameScanList() {
  var listEl = document.getElementById('gameScanList');
  var subEl = document.getElementById('gameScanSub');
  var applyBtn = document.getElementById('bGameScanApply');
  if (!scannedGames.length) {
    subEl.textContent = '未检测到已安装的主流游戏';
    listEl.innerHTML = '<div style="padding:26px 10px;text-align:center;color:var(--sub);font-size:13px">暂未识别到常见游戏，可使用「+ 选择应用」手动添加</div>';
    applyBtn.disabled = true;
    applyBtn.textContent = '批量添加';
    return;
  }
  var selCount = scannedGames.filter(function (g) { return g.selected; }).length;
  subEl.textContent = '识别到 ' + scannedGames.length + ' 款已装游戏，已勾选 ' + selCount + ' 款';
  applyBtn.disabled = selCount === 0;
  applyBtn.textContent = selCount > 0 ? ('批量添加 (' + selCount + ' 款)') : '请先勾选游戏';

  var mText = { performance: '性能', balanced: '均衡', powersave: '省电' };
  listEl.innerHTML = scannedGames.map(function (g, idx) {
    var ex = existingAppRules[g.pkg];
    var exLabel = '';
    if (ex) {
      var ep = ex.split(':'), em = ep[0], ehz = ep.length > 1 ? ep[1] : '';
      exLabel = (mText[em] || em) + (ehz ? (' · ' + (ehz === '0' ? '不锁' : (ehz + 'Hz'))) : '');
    }
    var tag = ex ? ('<span class="scan-tag done">已设 ' + escHtml(exLabel) + '</span>')
                 : (g.byCat ? '<span class="scan-tag">系统识别</span>' : '<span class="scan-tag">热门游戏</span>');
    return '<div class="scan-row' + (g.selected ? ' sel' : '') + '" data-gidx="' + idx + '">' +
      '<div class="scan-chk"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg></div>' +
      '<div class="scan-tx"><b>' + escHtml(g.name) + '</b><span>' + escHtml(g.pkg) + '</span></div>' +
      tag + '</div>';
  }).join('');

  Array.prototype.forEach.call(listEl.querySelectorAll('.scan-row'), function (row) {
    row.onclick = function () {
      var idx = parseInt(row.dataset.gidx, 10);
      if (isNaN(idx) || !scannedGames[idx]) return;
      haptic('light');
      scannedGames[idx].selected = !scannedGames[idx].selected;
      renderGameScanList();
    };
  });
}

function runGameScan() {
  var listEl = document.getElementById('gameScanList');
  var subEl = document.getElementById('gameScanSub');
  var applyBtn = document.getElementById('bGameScanApply');
  scannedGames = [];
  subEl.textContent = '正在扫描已安装应用…';
  listEl.innerHTML = '<div style="padding:26px 10px;text-align:center;color:var(--sub);font-size:13px">正在识别主流游戏与系统游戏分类…</div>';
  applyBtn.disabled = true;
  applyBtn.textContent = '扫描中…';

  function processApps(apps) {
    var seen = {}, found = [];
    (apps || []).forEach(function (a) {
      if (!a || !a.pkg || seen[a.pkg]) return;
      var byDict = isKnownGamePkg(a.pkg);
      var byCat = !!a.game;
      if (byDict || byCat) {
        seen[a.pkg] = true;
        var hasRule = !!existingAppRules[a.pkg];
        found.push({
          pkg: a.pkg,
          name: KNOWN_GAMES[a.pkg] || a.name || a.pkg,
          byCat: !byDict && byCat,
          selected: !hasRule
        });
      }
    });
    found.sort(function (a, b) {
      if (a.selected !== b.selected) return a.selected ? -1 : 1;
      return a.name.localeCompare(b.name);
    });
    scannedGames = found;
    renderGameScanList();
  }

  function handleRaw(res) {
    if (typeof res === 'string') {
      try { res = JSON.parse(res); } catch (e) { res = { ok: false, apps: [] }; }
    }
    var apps = (res && res.apps) || [];
    if (res && res.denied && apps.length <= 2) {
      exec('pm list packages -3 2>/dev/null | sed "s/^package://"', { timeout: 8000 }).then(function (r) {
        var fb = lines(r.stdout).filter(Boolean).map(function (pkg) {
          return { name: KNOWN_GAMES[pkg] || pkg.split('.').pop(), pkg: pkg, game: false };
        });
        processApps(fb);
      }).catch(function () { processApps(apps); });
      return;
    }
    processApps(apps);
  }

  if (bridge && typeof bridge.listApps === 'function') {
    var cb = '_hs_scan_' + Math.random().toString(36).slice(2);
    window[cb] = function (jsonStr) {
      try { delete window[cb]; } catch (e) {}
      handleRaw(jsonStr);
    };
    try { bridge.listApps(false, cb); } catch (e) { handleRaw({ apps: [] }); }
  } else {
    handleRaw({ apps: [] });
  }
}

document.getElementById('bScanGames').onclick = function () { if (guardModWrite()) return;
  haptic('light');
  document.getElementById('selScanMode').value = 'performance';
  document.getElementById('gameScanMask').classList.add('on');
  runGameScan();
};
document.getElementById('bGameScanClose').onclick = function () { document.getElementById('gameScanMask').classList.remove('on'); };
document.getElementById('bGameScanCancel').onclick = function () { document.getElementById('gameScanMask').classList.remove('on'); };
document.getElementById('gameScanMask').onclick = function (e) { if (e.target === this) this.classList.remove('on'); };
document.getElementById('bGameScanAll').onclick = function () {
  if (!scannedGames.length) return;
  haptic('light');
  var allSel = scannedGames.every(function (g) { return g.selected; });
  scannedGames.forEach(function (g) { g.selected = !allSel; });
  renderGameScanList();
};
document.getElementById('bGameScanApply').onclick = function () {
  var picks = scannedGames.filter(function (g) { return g.selected && isValidPkg(g.pkg); });
  if (!picks.length) return;
  var mode = document.getElementById('selScanMode').value || 'performance';
  haptic('medium');
  document.getElementById('gameScanMask').classList.remove('on');
  var cmd = picks.map(function (g) { return CTL + 'apps set ' + g.pkg + ' ' + mode; }).join(' && ');
  exec(cmd, { timeout: 10000 }).then(function () {
    toast('已批量添加 ' + picks.length + ' 款游戏到「' + profCn(mode) + '」档');
    loadApps();
  }).catch(function () { toast('批量添加失败，请检查 Root 权限'); });
};

/* ==================== GitHub 版本检查更新 ==================== */
var lastReleaseUrl = LINK_DOWNLOAD;
var lastDetectedUpdKey = '';
var updModalMode = 'manual'; // 'manual' | 'auto'
var autoUpdateStarted = false;

function getLocalAppVer() {
  try {
    if (bridge && typeof bridge.getAppVersion === 'function') {
      var v = bridge.getAppVersion();
      if (v) return String(v).replace(/^v/, '');
    }
  } catch (e) {}
  return '3.0.4';
}
function cmpVer(a, b) {
  /* 归一化：去 v 前缀与 +build 元数据，beta8 -> beta.8，避免同版 beta 误判大小 */
  var normVer = function (s) {
    return String(s || '').replace(/^v/i, '').trim().split('+')[0]
      .replace(/-app-(alpha|beta|rc|pre|preview|dev)/i, '-$1')
      .replace(/-(alpha|beta|rc|pre|preview|dev)(\d+)/i, '-$1.$2');
  };
  var sa = normVer(a);
  var sb = normVer(b);
  var ia = sa.indexOf('-'), ib = sb.indexOf('-');
  var ma = (ia >= 0 ? sa.slice(0, ia) : sa).split('.').map(function (x) { return parseInt(x, 10) || 0; });
  var mb = (ib >= 0 ? sb.slice(0, ib) : sb).split('.').map(function (x) { return parseInt(x, 10) || 0; });
  var n = Math.max(ma.length, mb.length);
  for (var i = 0; i < n; i++) {
    var da = ma[i] || 0, db = mb[i] || 0;
    if (da > db) return 1;
    if (da < db) return -1;
  }
  var pa = ia >= 0 ? sa.slice(ia + 1) : '';
  var pb = ib >= 0 ? sb.slice(ib + 1) : '';
  if (!pa && !pb) return 0;
  if (!pa) return 1;
  if (!pb) return -1;
  var qa = pa.split('.'), qb = pb.split('.');
  var m = Math.max(qa.length, qb.length);
  for (var j = 0; j < m; j++) {
    var xa = qa[j], xb = qb[j];
    if (xa === undefined) return -1;
    if (xb === undefined) return 1;
    var na = /^\d+$/.test(xa) ? parseInt(xa, 10) : NaN;
    var nb = /^\d+$/.test(xb) ? parseInt(xb, 10) : NaN;
    if (!isNaN(na) && !isNaN(nb)) { if (na !== nb) return na > nb ? 1 : -1; }
    else if (xa !== xb) return xa > xb ? 1 : -1;
  }
  return 0;
}
function isAnyModalOpen() {
  var modals = ['devDangerConfirmMask', 'devSceneThermMask', 'devRiskMask', 'confirmModalMask', 'appRuleEditMask', 'importModalMask', 'appPickerMask', 'devLinksMask', 'profModalMask', 'restoreModalMask', 'gameScanMask', 'updateModalMask', 'sgTimeMask', 'sgTimeSheet', 'sgDrawerPanel', 'xdSubPage', 'bgSubPage', 'donateSubPage'];
  for (var i = 0; i < modals.length; i++) {
    var m = document.getElementById(modals[i]);
    if (m && m.classList.contains('on')) return true;
  }
  var hp = document.getElementById('hpopMask'); if (hp && hp.classList.contains('on')) return true;
  var dv = document.getElementById('devOverlay'); if (dv && dv.classList.contains('on')) return true;
  return false;
}
function parseReleaseTargets(res) {
  var tag = String(res.tag || '').trim();
  var cleanTag = tag.replace(/^app[-_]?/i, '').replace(/^v/i, '');
  var isAppOnlyTag = /^app[-_]?v?/i.test(tag) || /^0\./.test(cleanTag);
  var assets = Array.isArray(res.assets) ? res.assets : [];
  var remoteAppVer = '', remoteModVer = '';

  for (var i = 0; i < assets.length; i++) {
    var a = assets[i] || {};
    var name = String(a.name || '');
    /* 资产名必须连同 -beta.N 等预发布后缀一起取：只取数字段会把同版 beta.8
     * 远端读成正式版 1.4.5，按 semver 正式版 > beta，同版本也会误报更新。
     * 后缀只认 alpha/beta/rc/pre/preview/dev，避免 -arm64 之类被当预发布。 */
    var verRe = /v?(\d+\.\d+(?:\.\d+)*(?:-(?:app-)?(?:alpha|beta|rc|pre|preview|dev)(?:[.-]?\d+)?(?:\.\d+)*)?)/i;
    if (/\.apk$/i.test(name) && !remoteAppVer) {
      var mApp = name.match(verRe);
      if (mApp) remoteAppVer = mApp[1];
    } else if (/\.zip$/i.test(name) && /HyperServo/i.test(name) && !/App/i.test(name) && !remoteModVer) {
      var mMod = name.match(verRe);
      if (mMod) remoteModVer = mMod[1];
    }
  }
  if (!remoteAppVer && isAppOnlyTag && /^\d+\.\d+/.test(cleanTag)) remoteAppVer = cleanTag;
  if (!remoteModVer && !isAppOnlyTag && /^\d+\.\d+/.test(cleanTag)) remoteModVer = cleanTag;

  return { tag: tag, remoteAppVer: remoteAppVer, remoteModVer: remoteModVer };
}
function renderVerRow(el, curVer, remoteVer, hasUpd, fallbackLabel) {
  if (!el) return;
  el.textContent = '';
  if (hasUpd && curVer && remoteVer) {
    var sOld = document.createElement('span');
    sOld.className = 'old';
    sOld.textContent = 'v' + curVer;
    var sArr = document.createElement('span');
    sArr.className = 'arr';
    sArr.textContent = '→';
    var sNew = document.createElement('span');
    sNew.className = 'new';
    sNew.textContent = 'v' + remoteVer;
    el.appendChild(sOld);
    el.appendChild(sArr);
    el.appendChild(sNew);
  } else if (remoteVer && !curVer) {
    var sOnly = document.createElement('span');
    sOnly.className = 'new';
    sOnly.textContent = 'v' + remoteVer;
    el.appendChild(sOnly);
  } else if (curVer) {
    el.textContent = 'v' + curVer + (remoteVer ? '（最新）' : '');
  } else {
    el.textContent = fallbackLabel || '—';
  }
}

function runCheckUpdate(opts) {
  opts = opts || {};
  var isAuto = !!opts.auto;
  var appVer = getLocalAppVer();
  var modVer = lastModVer || '';

  if (!isAuto) {
    updModalMode = 'manual';
    document.getElementById('updModalTitle').textContent = '检查版本更新';
    document.getElementById('updTagPill').classList.remove('on');
    document.getElementById('updModalSub').textContent = '正在连接 GitHub Releases…';
    document.getElementById('updAppRow').textContent = 'v' + appVer;
    document.getElementById('updModRow').textContent = modVer ? ('v' + modVer) : '未检测到模块';
    document.getElementById('updNotesTitle').textContent = '更新内容';
    document.getElementById('updDate').textContent = '';
    document.getElementById('updNotes').textContent = '正在拉取 leaves-body/HyperServo 最新发布信息…';
    document.getElementById('bUpdIgnore').classList.remove('on');
    document.getElementById('bUpdRetry').textContent = '重新检查';
    document.getElementById('bUpdRetry').disabled = true;
    document.getElementById('bUpdOpen').textContent = '前往官网';
  }

  function onResult(res) {
    if (typeof res === 'string') {
      try { res = JSON.parse(res); } catch (e) { res = { ok: false, error: '返回数据解析失败' }; }
    }
    if (!res || !res.ok) {
      if (isAuto) return;
      document.getElementById('bUpdRetry').disabled = false;
      document.getElementById('updModalTitle').textContent = '检查更新失败';
      document.getElementById('updTagPill').classList.remove('on');
      document.getElementById('updModalSub').textContent = (res && res.error) || '无法连接到 GitHub';
      document.getElementById('updDate').textContent = '';
      document.getElementById('updNotes').textContent = '国内网络直连 GitHub API 偶尔超时，可点击下方前往官网下载页查看。';
      document.getElementById('bUpdOpen').textContent = '前往官网';
      lastReleaseUrl = LINK_DOWNLOAD;
      return;
    }

    var info = parseReleaseTargets(res);
    lastReleaseUrl = LINK_DOWNLOAD;
    var hasAppUpd = !!(info.remoteAppVer && cmpVer(info.remoteAppVer, appVer) > 0);
    var hasModUpd = !!(modVer && info.remoteModVer && cmpVer(info.remoteModVer, modVer) > 0);
    var hasAnyUpd = hasAppUpd || hasModUpd;
    var updKey = [info.tag, info.remoteAppVer, info.remoteModVer].join('|');
    lastDetectedUpdKey = updKey;

    var badge = document.getElementById('updRowBadge');
    if (hasAnyUpd) {
      var badgeVer = info.tag || (hasAppUpd ? ('v' + info.remoteAppVer) : ('v' + info.remoteModVer));
      if (badge) { badge.textContent = '有新版 ' + badgeVer; badge.className = 'scan-tag done'; }
    } else {
      if (badge) { badge.textContent = '已是最新'; badge.className = 'scan-tag'; }
    }

    if (isAuto) {
      if (!hasAnyUpd) return;
      if (pref('ignored_upd_ver', '') === updKey) return;
      if (document.body.classList.contains('ob-locked') || isAnyModalOpen()) return;
      updModalMode = 'auto';
    }

    document.getElementById('bUpdRetry').disabled = false;
    renderVerRow(document.getElementById('updModRow'), modVer, info.remoteModVer, hasModUpd, '未安装');
    renderVerRow(document.getElementById('updAppRow'), appVer, info.remoteAppVer, hasAppUpd, 'v' + appVer);

    var pill = document.getElementById('updTagPill');
    var pubDate = res.published ? String(res.published).slice(0, 10) : '';
    document.getElementById('updDate').textContent = pubDate;
    document.getElementById('updNotesTitle').textContent = '更新内容';

    var ignoreBtn = document.getElementById('bUpdIgnore');
    if (hasAnyUpd) {
      document.getElementById('updModalTitle').textContent = '发现新版本';
      var pillTxt = info.tag || (hasModUpd ? ('v' + info.remoteModVer) : ('v' + info.remoteAppVer));
      if (pill && pillTxt) { pill.textContent = pillTxt; pill.classList.add('on'); }
      document.getElementById('updModalSub').textContent = '模块与客户端已同步发布，是否前往下载更新？';
      document.getElementById('bUpdRetry').textContent = isAuto ? '暂不更新' : '重新检查';
      document.getElementById('bUpdOpen').textContent = '立即更新下载';
      if (ignoreBtn) ignoreBtn.classList.add('on');
    } else {
      document.getElementById('updModalTitle').textContent = '当前已是最新版本';
      if (pill) pill.classList.remove('on');
      document.getElementById('updModalSub').textContent = pubDate ? ('已同步至最新 Release（' + pubDate + '）') : '已同步最新 Release';
      document.getElementById('bUpdRetry').textContent = '重新检查';
      document.getElementById('bUpdOpen').textContent = '前往官网';
      if (ignoreBtn) ignoreBtn.classList.remove('on');
    }

    document.getElementById('updNotes').textContent = (res.body && res.body.trim()) ? res.body.trim() : '该版本未填写详细更新日志，可前往 GitHub 查看完整提交记录。';

    if (isAuto) {
      haptic('light');
      document.getElementById('updateModalMask').classList.add('on');
    }
  }

  if (bridge && typeof bridge.checkUpdate === 'function') {
    var cb = '_hs_upd_' + Math.random().toString(36).slice(2);
    window[cb] = function (jsonStr) {
      try { delete window[cb]; } catch (e) {}
      onResult(jsonStr);
    };
    try { bridge.checkUpdate(cb); } catch (e) { onResult({ ok: false, error: '调用原生网络接口失败' }); }
  } else {
    onResult({ ok: false, error: '当前环境不支持原生更新检查' });
  }
}

function scheduleAutoUpdateCheck(delayMs) {
  if (autoUpdateStarted) return;
  autoUpdateStarted = true;
  setTimeout(function () {
      if (document.body.classList.contains('ob-locked')) {
      autoUpdateStarted = false;
      return;
    }
    runCheckUpdate({ auto: true });
  }, typeof delayMs === 'number' ? delayMs : 900);
}

document.getElementById('bCheckUpdate').onclick = function () {
  haptic('light');
  document.getElementById('updateModalMask').classList.add('on');
  runCheckUpdate({ auto: false });
};
document.getElementById('bUpdClose').onclick = function () { document.getElementById('updateModalMask').classList.remove('on'); };
document.getElementById('updateModalMask').onclick = function (e) { if (e.target === this) this.classList.remove('on'); };
document.getElementById('bUpdRetry').onclick = function () {
  haptic('light');
  if (updModalMode === 'auto') {
    document.getElementById('updateModalMask').classList.remove('on');
    return;
  }
  runCheckUpdate({ auto: false });
};
document.getElementById('bUpdOpen').onclick = function () {
  haptic('medium');
  document.getElementById('updateModalMask').classList.remove('on');
  openExternal(lastReleaseUrl || LINK_DOWNLOAD);
};
document.getElementById('bUpdIgnore').onclick = function () {
  haptic('light');
  if (lastDetectedUpdKey) prefSet('ignored_upd_ver', lastDetectedUpdKey);
  document.getElementById('updateModalMask').classList.remove('on');
  toast('已忽略该版本，有更新版本时会再提醒');
};

window.__hsBack = function () {
  if (typeof closeHPop === 'function' && closeHPop()) return true;
  var ts = document.getElementById('sgTimeSheet');
  if (ts && ts.classList.contains('on')) {
    ts.classList.remove('on');
    var tm = document.getElementById('sgTimeMask'); if (tm) tm.classList.remove('on');
    if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
    return true;
  }
  var modals = ['devDangerConfirmMask', 'devSceneThermMask', 'devRiskMask', 'confirmModalMask', 'appRuleEditMask', 'importModalMask', 'appPickerMask', 'devLinksMask', 'profModalMask', 'restoreModalMask', 'gameScanMask', 'updateModalMask'];
  for (var i = 0; i < modals.length; i++) {
    var m = document.getElementById(modals[i]);
    if (m && m.classList.contains('on')) {
      if (modals[i] === 'devRiskMask' && typeof devCloseRisk === 'function') devCloseRisk(); else m.classList.remove('on');
      if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
      return true;
    }
  }
  var xdSub = document.getElementById('xdSubPage');
  if (xdSub && xdSub.classList.contains('on')) {
    xdSub.classList.remove('on');
    if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
    return true;
  }
  var bgSub = document.getElementById('bgSubPage');
  if (bgSub && bgSub.classList.contains('on')) {
    bgSub.classList.remove('on');
    if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
    return true;
  }
  var drw = document.getElementById('sgDrawerPanel');
  if (drw && drw.classList.contains('on')) {
    drw.classList.remove('on');
    var dm = document.getElementById('sgDrawerMask'); if (dm) dm.classList.remove('on');
    if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
    return true;
  }
  if (document.body.classList.contains('ob-locked')) {
    var backBtn = document.getElementById('bObBack');
    if (obStep > 1 && backBtn && !backBtn.classList.contains('hide')) {
      setObStep(obStep - 1);
      return true;
    }
    return false;
  }
  if (typeof devHandleBack === 'function' && devHandleBack()) return true;
  if (curTab !== 'home') {
    haptic('light');
    switchTab('home');
    return true;
  }
  return false;
};

window.__hsInsets = function (topDp, botDp) {
  var root = document.documentElement;
  if (typeof topDp === 'number' && topDp >= 0) root.style.setProperty('--sat', topDp + 'px');
  if (typeof botDp === 'number' && botDp >= 0) root.style.setProperty('--sab', botDp + 'px');
};

function hydrateCachedStatus() {
  try {
    var raw = localStorage.getItem('hs_last_status_v1');
    if (!raw) return;
    var d = JSON.parse(raw);
    if (!d || typeof d !== 'object') return;
    var roMissing = !!d.mod_missing;
    var roDisabled = !roMissing && (d.enabled === false);
    var hero = document.getElementById('heroTile');
    if (hero) hero.classList.toggle('off', !d.enabled || roMissing);
    var hs = document.getElementById('heroState');
    if (hs) hs.textContent = roMissing ? '只读浏览模式' : (roDisabled ? '模块已停用（只读）' : 'HyperServo 已激活');
    var hp = document.getElementById('heroPillTxt');
    if (hp) hp.textContent = roMissing ? '未装模块' : (roDisabled ? '已停用' : '运行中');
    var hv = document.getElementById('heroVer');
    if (hv && d.version) hv.textContent = 'v' + String(d.version).replace(/^v/, '');
    var hpid = document.getElementById('heroPid');
    if (hpid) hpid.textContent = roMissing ? '仅查看硬件遥测 · 点此下载调度模块' : (roDisabled ? '仅查看硬件遥测 · 点此一键启用模块' : (d.daemon_pid ? ('PID ' + d.daemon_pid + ' · 原厂温控优先') : '同步最新状态中…'));
    var tp = document.getElementById('tileProf');
    if (tp && d.profile) tp.textContent = profCn(d.profile);
    var tms = document.getElementById('tileModeSub');
    if (tms) tms.textContent = (d.locked && d.locked !== 'auto') ? ('已锁定 · ' + profCn(d.locked)) : '场景自动识别';
    var tt = document.getElementById('tileTemp');
    if (tt && d.temp_cpu !== undefined) tt.textContent = (Number(d.temp_cpu) >= 0 ? (d.temp_cpu + '°') : '未知') + ' / ' + (d.temp_batt || 0) + '°';
    var tb = document.getElementById('tileBatt');
    if (tb && d.battery !== undefined) tb.textContent = d.battery + '%';
    var tps = document.getElementById('tilePowerSub');
    if (tps) {
      var pw = d.power_mw ? (d.power_mw / 1000).toFixed(1) + 'W' : '—';
      var fpsH = parseInt(d.fps, 10) || 0;
      if (fpsH > 0) {
        var fhCls = fpsH >= 90 ? 'fps-pill hi' : (fpsH < 55 ? 'fps-pill low' : 'fps-pill');
        tps.innerHTML = '<span>' + pw + '</span><span class="' + fhCls + '">' + fpsH + '帧</span>';
      } else {
        tps.textContent = pw + ' · ' + (d.screen || '亮屏');
      }
    }
    if (typeof window.sgApplyHwCaps === 'function') window.sgApplyHwCaps(d);
    var hGrid = document.getElementById('homeCpuGrid');
    if (hGrid && d.clusters && d.clusters.length) {
      var _hN = d.clusters.length;
      hGrid.style.gridTemplateColumns = (_hN === 2 || _hN === 4) ? 'repeat(2,1fr)' : (_hN === 3 ? 'repeat(3,1fr)' : 'repeat(auto-fit,minmax(96px,1fr))');
      hGrid.innerHTML = d.clusters.map(function (c, i) {
        var curM = Math.round((c.cur || 0) / 1000), maxM = Math.round((c.scale_max || 0) / 1000), hwM = Math.round((c.hw_max || 1) / 1000);
        var pct = Math.min(100, Math.max(4, Math.round((curM / hwM) * 100)));
        return '<div class="cpu-pill-box"><div class="nm">' + window.sgClusterLabel(c, i, _hN, false) + '</div>' +
               '<div class="fq">' + curM + ' MHz</div><div class="mx">上限 ' + maxM + '</div>' +
               '<div class="mini-track"><div class="mini-fill" style="width:' + pct + '%"></div></div></div>';
      }).join('');
    }
    var ig = document.getElementById('infoGpu');
    if (ig && d.gpu_cur !== undefined) ig.textContent = (d.gpu_cur || 0) + ' MHz · ' + (d.gpu_brief || '自动');
  } catch (e) {}
}

if (pref('onboard_done', '0') === '1') {
  // 已完成过引导：先用上次快照零延迟首屏上屏，再并行刷新实时遥测
  hydrateCachedStatus();
  loadStatus();
  checkEnvForOnboard({ silent: true });
  setTimeout(function () { scheduleAutoUpdateCheck(0); }, 2500);
} else {
  document.body.classList.add('ob-locked');
  var _scr = document.getElementById('obScreen');
  if (_scr) _scr.classList.add('on', 'ob-splash', 'ob-animating');
  setObStep(1);
  playObSplash();
}

/* ==================== HyperOS 悬浮气泡下拉菜单 (方案 B) ==================== */
var _hpopBtn = null, _hpopSel = null, _hpopOpenedAt = 0, _hpopRaf = 0;
function closeHPop() {
  if (_hpopRaf) { cancelAnimationFrame(_hpopRaf); _hpopRaf = 0; }
  var mask = document.getElementById('hpopMask');
  var menu = document.getElementById('hpopMenu');
  var wasOpen = !!(mask && mask.classList.contains('on'));
  if (mask) mask.classList.remove('on');
  if (menu) menu.classList.remove('on');
  if (_hpopBtn) { _hpopBtn.classList.remove('open'); _hpopBtn = null; }
  _hpopSel = null;
  if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
  return wasOpen;
}
function openHPop(sel, btn) {
  var mask = document.getElementById('hpopMask');
  var menu = document.getElementById('hpopMenu');
  if (!mask || !menu) return;
  if (_hpopBtn === btn) { closeHPop(); return; }
  closeHPop();
  _hpopBtn = btn;
  _hpopSel = sel;
  btn.classList.add('open');
  haptic('light');

  menu.innerHTML = '';
  var opts = sel.options;
  for (var i = 0; i < opts.length; i++) {
    if (opts[i].hidden || opts[i].disabled) continue;
    (function (o) {
      var item = document.createElement('button');
      item.type = 'button';
      item.className = 'hpop-opt' + (o.value === sel.value ? ' on' : '');
      var sp = document.createElement('span');
      sp.textContent = o.textContent;
      item.appendChild(sp);
      item.insertAdjacentHTML('beforeend',
        '<svg class="pchk" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>');
      item.onclick = function (e) {
        e.stopPropagation();
        var changed = (sel.value !== o.value);
        sel.value = o.value;
        closeHPop();
        haptic('light');
        if (changed) sel.dispatchEvent(new Event('change', { bubbles: true }));
      };
      menu.appendChild(item);
    })(opts[i]);
  }

  var r = btn.getBoundingClientRect();
  var vw = window.innerWidth || document.documentElement.clientWidth;
  var vh = window.innerHeight || document.documentElement.clientHeight;
  var menuW = Math.min(Math.max(r.width, 168), vw - 24);
  menu.style.width = menuW + 'px';
  var left = (r.left > vw * 0.35) ? (r.right - menuW) : r.left;
  if (left + menuW > vw - 12) left = vw - menuW - 12;
  if (left < 12) left = 12;

  var estH = Math.min(opts.length * 42 + 14, Math.floor(vh * 0.6));
  var realH = Math.min(menu.offsetHeight || estH, Math.floor(vh * 0.6));
  var spaceBelow = vh - r.bottom - 16;
  var spaceAbove = r.top - 16;
  menu.classList.remove('up');
  if (spaceBelow < realH && spaceAbove > spaceBelow) {
    menu.classList.add('up');
    menu.style.top = Math.max(12, r.top - realH - 6) + 'px';
  } else {
    menu.style.top = Math.max(12, Math.min(vh - realH - 12, r.bottom + 6)) + 'px';
  }
  menu.style.left = left + 'px';

  _hpopOpenedAt = Date.now();
  mask.classList.add('on');
  if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
  void menu.offsetWidth;
  _hpopRaf = requestAnimationFrame(function () {
    _hpopRaf = 0;
    if (_hpopBtn === btn) menu.classList.add('on');
  });
}
(function initHyperSelects() {
  var valDesc = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value');
  var selects = document.querySelectorAll('select');
  Array.prototype.forEach.call(selects, function (sel) {
    if (sel.dataset.hEnhanced) return;
    sel.dataset.hEnhanced = '1';
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'h-select';
    if (sel.id === 'liveInterval' || sel.id === 'selScanMode') btn.classList.add('compact');
    if (sel.id === 'selSfLock' || sel.id === 'selSfScope' || sel.id === 'selTheme' || sel.id === 'selGlass') btn.classList.add('sf-sel');
    if (sel.title) btn.title = sel.title;
    var valSpan = document.createElement('span');
    valSpan.className = 'val';
    btn.appendChild(valSpan);
    btn.insertAdjacentHTML('beforeend',
      '<svg class="chev" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>');

    function syncLabel() {
      var opt = sel.options[sel.selectedIndex];
      valSpan.textContent = opt ? opt.textContent : '';
    }
    syncLabel();

    if (valDesc && valDesc.get && valDesc.set) {
      Object.defineProperty(sel, 'value', {
        configurable: true,
        get: function () { return valDesc.get.call(this); },
        set: function (v) { valDesc.set.call(this, v); syncLabel(); }
      });
    }
    sel.addEventListener('change', syncLabel);
    btn.onclick = function (e) { e.stopPropagation(); openHPop(sel, btn); };

    sel.classList.add('h-sel-native');
    sel.parentNode.insertBefore(btn, sel.nextSibling);
  });

  var mask = document.getElementById('hpopMask');
  if (mask) mask.onclick = function (e) { if (e.target === mask) closeHPop(); };
  window.addEventListener('resize', closeHPop);
  window.addEventListener('scroll', function (e) {
    if (!_hpopBtn) return;
    if (Date.now() - _hpopOpenedAt < 280) return;
    if (e.target !== document.getElementById('hpopMenu')) closeHPop();
  }, { passive: true });
})();


/* ==================== v0.8.15: 统一 iOS 风格居中确认与说明弹窗 ==================== */
var _cmCallback = null;
function openActionConfirm(opts) {
  var mask = document.getElementById('confirmModalMask');
  var t = document.getElementById('cmTitle');
  var d = document.getElementById('cmDesc');
  var cancel = document.getElementById('bCmCancel');
  var ok = document.getElementById('bCmOk');
  if (!mask) return;
  var infoOnly = !!(opts && opts.infoOnly);
  var _tr = (typeof window.sgTr === 'function') ? window.sgTr : function (s) { return s; };
  t.textContent = _tr((opts && opts.title) || '确认执行此操作？');
  t.style.color = (opts && opts.danger) ? 'var(--danger)' : 'var(--fg)';
  if (opts && opts.htmlDesc) {
    d.innerHTML = opts.htmlDesc;
    if (typeof window.sgApplyAppI18n === 'function' && typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN') {
      window.sgApplyAppI18n(obPrefState.lang);
    }
  } else {
    d.textContent = _tr((opts && opts.desc) || '');
  }
  cancel.style.display = infoOnly ? 'none' : '';
  cancel.textContent = _tr((opts && opts.cancelText) || '取消');
  ok.textContent = _tr((opts && opts.confirmText) || (infoOnly ? '知道了' : '确认'));
  ok.className = 'ios-btn ' + ((opts && opts.danger) ? 'danger' : (infoOnly ? '' : 'primary'));
  _cmCallback = (opts && opts.onConfirm) || null;
  haptic('light');
  mask.classList.add('on');
}
function closeActionConfirm() {
  var mask = document.getElementById('confirmModalMask');
  if (mask) mask.classList.remove('on');
  _cmCallback = null;
}
function openAppRuleHelp(ev) {
  if (ev) { ev.stopPropagation(); ev.preventDefault(); }
  var anchor = (ev && ev.currentTarget) || document.getElementById('bHelpAppRule');
  var body =
    '<b>继承全局</b>：沿用当前全局档位或系统默认刷新率。\n' +
    '<b>不锁跟随</b>：解除强制锁定，交还系统 LTPO 自适应或游戏原生帧率。\n' +
    '<b>固定 Hz（60～' + (window._sgDispMaxHz || 144) + 'Hz）</b>：切入应用时锁定，切出自动恢复。';
  if (typeof window.sgShowTipBubble === 'function') {
    window.sgShowTipBubble(anchor, '刷新率策略说明', body, true);
  }
}
function openGpuHelp(ev) {
  if (ev) { ev.stopPropagation(); ev.preventDefault(); }
  var anchor = (ev && ev.currentTarget) || document.getElementById('bHelpGpu');
  var gpuIncompat = window._sgCaps && window._sgCaps.gpu_ctrl === 0;
  var body = (gpuIncompat
    ? '<b>当前机型不兼容</b>：未检测到可用的 GPU 调频节点（KGSL / gpufreq / GED / devfreq），模块无法接管或锁定 GPU 频率。\n\n'
    : '') +
    '为设备 GPU 设定最高频率上限，自动吸附最近硬件 OPP 频点。中轻载游戏压低到 55%～70% 可明显降温降功耗；若使用第三方 GPU 调频模块请关闭接管开关。';
  if (typeof window.sgShowTipBubble === 'function') {
    window.sgShowTipBubble(anchor, gpuIncompat ? 'GPU 锁频（机型不兼容）' : 'GPU 频率上限说明', body, true);
  }
}
(function bindConfirmModal() {
  var mask = document.getElementById('confirmModalMask');
  if (!mask) return;
  document.getElementById('bCmCancel').onclick = closeActionConfirm;
  mask.onclick = function (e) { if (e.target === mask) closeActionConfirm(); };
  document.getElementById('bCmOk').onclick = function () {
    haptic('medium');
    var fn = _cmCallback;
    closeActionConfirm();
    if (fn) fn();
  };
  var bHelpApp = document.getElementById('bHelpAppRule');
  if (bHelpApp) bHelpApp.onclick = openAppRuleHelp;
  var bHelpAppIn = document.getElementById('bHelpAppRuleIn');
  if (bHelpAppIn) bHelpAppIn.onclick = openAppRuleHelp;
  var bHelpGpu = document.getElementById('bHelpGpu');
  if (bHelpGpu) bHelpGpu.onclick = openGpuHelp;
})();

/* ==================== v0.8.15: 首页模块版本兼容提醒（点掉不再显示） ==================== */
function cmpVerNum(a, b) { return cmpVer(a, b); }
function syncHomeVerCompatBanner() {
  var bar = document.getElementById('verCompatBar');
  var txt = document.getElementById('verCompatTxt');
  if (!bar) return;
  if (!gateState.hasMod) {
    bar.classList.remove('on');
    return;
  }
  if (gateState.apiIncompatible) {
    if (txt) txt.innerHTML = '<b>客户端版本过旧</b>（模块 API v' + escHtml(String(gateState.apiVer || '?')) + ' > 本客户端上限 v' + APP_MAX_API_VER + '），已阻止写入以防契约不兼容，请升级客户端';
    bar.classList.add('on');
    return;
  }
  var apiTooOld = (gateState.apiVer && gateState.apiVer < APP_MIN_API_VER);
  var verTooOld = (lastModVer && cmpVerNum(lastModVer, MIN_REC_MOD_VER) < 0);
  if (!apiTooOld && !verTooOld) {
    bar.classList.remove('on');
    return;
  }
  var key = 'hs_ver_compat_dismissed_' + (lastModVer || 'old') + '_api' + (gateState.apiVer || 1);
  if (pref(key, '0') === '1') {
    bar.classList.remove('on');
    return;
  }
  if (txt) txt.innerHTML = '<b>本机模块 v' + escHtml(lastModVer || '旧版') + '（API v' + escHtml(String(gateState.apiVer || 1)) + '）偏旧</b>，建议升级至 v' + MIN_REC_MOD_VER + '（API v' + APP_MIN_API_VER + '）以获得完整恢复闭环与状态诊断';
  bar.classList.add('on');
}
(function bindHomeVerCompat() {
  var c = document.getElementById('bVerCompatClose');
  var g = document.getElementById('bVerCompatGo');
  if (c) c.onclick = function () {
    haptic('light');
    if (gateState.apiIncompatible) {
      toast('模块 API 版本不兼容，升级客户端前提醒将保持显示', 'warn');
      return;
    }
    var key = 'hs_ver_compat_dismissed_' + (lastModVer || 'old') + '_api' + (gateState.apiVer || 1);
    prefSet(key, '1');
    document.getElementById('verCompatBar').classList.remove('on');
    toast('已关闭，当前版本不再重复提醒');
  };
  if (g) g.onclick = function () {
    haptic('light');
    openExternal(LINK_DOWNLOAD);
  };
})();

/* ==================== v0.8.15: 一键导出 JSON 文件 & 二级导入弹窗 ==================== */
(function bindBackupImport() {
  var bExp = document.getElementById('bExportJson');
  var bImp = document.getElementById('bOpenImport');
  var mask = document.getElementById('importModalMask');
  var sumEl = document.getElementById('impSummary');
  var nextBtn = document.getElementById('bImportNext');
  var fileInp = document.getElementById('impFileInput');
  var clipTa = document.getElementById('impClipTa');
  var parsedBackup = null;

  if (bExp) bExp.onclick = function () {
    haptic('light');
    if (!bridgeOK) { toast('无 Root 权限，无法读取模块配置'); return; }
    Promise.all([exec(CTL + 'config'), exec(CTL + 'apps list')]).then(function (arr) {
      var cfgObj = {}, appsObj = {};
      lines((arr[0] && arr[0].stdout) || '').forEach(function (l) {
        var m = l.match(/^\s*([A-Z][A-Z0-9_]*)=(.*)$/);
        if (m) cfgObj[m[1]] = m[2].trim();
      });
      lines((arr[1] && arr[1].stdout) || '').forEach(function (l) {
        var idx = l.indexOf('=');
        if (idx > 0) appsObj[l.slice(0, idx).trim()] = l.slice(idx + 1).trim();
      });
      var payload = sanitizeDiagText(JSON.stringify({
        schema: 'hyperservo_backup_v1',
        appVersion: getLocalAppVer(),
        moduleVersion: lastModVer || '',
        exportedAt: new Date().toISOString(),
        config: cfgObj,
        apps: appsObj
      }, null, 2));
      var fname = 'HyperServo-配置.json';
      if (window.ksu && typeof window.ksu.saveBackupJson === 'function') {
        try {
          var r = JSON.parse(window.ksu.saveBackupJson(fname, payload));
          if (r && r.ok) { toast('已导出至 ' + (r.path || fname) + '（分享前请确认隐私）'); return; }
        } catch (e) {}
      }
      try {
        var blob = new Blob([payload], { type: 'application/json;charset=utf-8' });
        var url = URL.createObjectURL(blob);
        var a = document.createElement('a');
        a.href = url; a.download = fname;
        document.body.appendChild(a); a.click(); document.body.removeChild(a);
        setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
        toast('已导出 ' + fname + '（已脱敏）');
      } catch (e) {
        copyToClipboard(payload, '文件保存受限，已改为复制 JSON 到剪贴板');
      }
    }).catch(function () { toast('导出失败，请检查模块状态'); });
  };

  var CFG_ALLOWED_KEYS = {PROFILE:1,SCENE_ENABLE:1,NIGHT_ENABLE:1,NIGHT_START:1,NIGHT_END:1,LOW_BATTERY:1,CHARGE_PROFILE:1,SCREEN_OFF_POWERSAVE:1,SCREEN_OFF_MAINT:1,GAME_BOOST:1,GAME_STICKY_S:1,GAME_PKGS:1,THERMAL_GUARD_C:1,HARD_THERMAL_C:1,HARD_THERMAL_GAME_C:1,HARD_THERMAL_ALL_C:1,CHG_THERMAL_C:1,BAL_PCT_BIG:1,BAL_PCT_MID:1,BAL_PCT_LITTLE:1,POW_PCT_BIG:1,POW_PCT_MID:1,POW_PCT_LITTLE:1,CPU_FLOOR_MHZ:1,PPM_LOCK:1,POWERSAVE_UP_RATE_US:1,GAME_UNLOCK_120:1,GAME_SUPPRESS_JOYOSE:1,GAME_REFRESH_HZ:1,PERF_LOCK_HZ:1,GAME_SF_LOCK:1,REFRESH_LOCK_SCOPE:1,CHG_THERMAL_GAME_C:1,REFRESH_ENABLE:1,REFRESH_POWERSAVE_HZ:1,ANIM_SCALE:1,SCAN_TWEAK:1,LOG_ENABLE:1,POLL_SCREEN_ON:1,POLL_SCREEN_OFF:1,CPUSET_SYSBG:1,REAPPLY_TICKS:1,GAME_SUSTAIN_ENABLE:1,GAME_SUSTAIN_BIG_PCT:1,GAME_SUSTAIN_MID_PCT:1,GAME_SUSTAIN_LITTLE_PCT:1,GAME_SUSTAIN_GPU_PCT:1,FENCE_BATT_MAX_C:1,GPU_CTRL:1,GPU_POWERSAVE_PCT:1,GPU_BALANCED_PCT:1,GPU_GAME_MAX_MHZ:1,MTK_GAME_TUNE:1,GAME_BATT_SUSTAIN_C:1,DEV_MODE:1,FAST_CHG_ENABLE:1,FAST_CHG_MAX_C:1,DEV_THERM_ENABLE:1,DEV_CPU_ENABLE:1,DEV_ZRAM_ENABLE:1,ZRAM_SWAPPINESS:1,BYPASS_CHARGE:1,CHARGE_LIMIT_PCT:1,SPEED_MODE_LINK:1,SMART_FPS_OFF:1,DDR_FLOOR_BOOST:1,QCOM_GPU_TUNE:1,QCOM_BUS_BOOST:1,QCOM_CORE_CTL:1,KERNEL_TRACE_OFF:1,DAEMON_SETTLE_S:1,AUTO_GPU_GAME:1,AUTO_BURST_BOOST:1,NIGHT_SMART_ACTIVE:1,AUTO_SCENE_SENSE:1,AUTO_IDLE_DOWN:1,SCREEN_OFF_DEEP:1,SCREEN_OFF_DEEP_CHG:1,SCREEN_OFF_DEEP_DELAY_S:1,SCREEN_OFF_DEEP_CHG_DELAY_S:1,POWERSAVE_ULTRA:1};
  function _intInRange(v, mn, mx) {
    if (!/^[0-9]+$/.test(v)) return false;
    var n = parseInt(v, 10);
    return n >= mn && n <= mx;
  }
  function validateCfgKV(k, v) {
    if (!Object.prototype.hasOwnProperty.call(CFG_ALLOWED_KEYS, k)) return false;
    if (!v || !/^[A-Za-z0-9_.,:/+-]+$/.test(v)) return false;
    if (k === 'PROFILE' || k === 'CHARGE_PROFILE') return /^(auto|balanced|powersave|performance)$/.test(v);
    if (/^(SCENE_ENABLE|NIGHT_ENABLE|SCREEN_OFF_POWERSAVE|SCREEN_OFF_MAINT|GAME_BOOST|PPM_LOCK|GAME_UNLOCK_120|GAME_SUPPRESS_JOYOSE|GAME_SF_LOCK|REFRESH_ENABLE|SCAN_TWEAK|LOG_ENABLE|GAME_SUSTAIN_ENABLE|GPU_CTRL|MTK_GAME_TUNE|DEV_MODE|FAST_CHG_ENABLE|DEV_THERM_ENABLE|DEV_CPU_ENABLE|DEV_ZRAM_ENABLE|SPEED_MODE_LINK|SMART_FPS_OFF|DDR_FLOOR_BOOST|QCOM_GPU_TUNE|QCOM_BUS_BOOST|QCOM_CORE_CTL|KERNEL_TRACE_OFF|AUTO_GPU_GAME|AUTO_BURST_BOOST|NIGHT_SMART_ACTIVE|AUTO_SCENE_SENSE|AUTO_IDLE_DOWN|SCREEN_OFF_DEEP|SCREEN_OFF_DEEP_CHG|POWERSAVE_ULTRA)$/.test(k)) {
      return v === '0' || v === '1';
    }
    if (k === 'LOW_BATTERY') return _intInRange(v, 0, 100);
    if (k === 'NIGHT_START' || k === 'NIGHT_END') {
      if (!/^[0-9]{4}$/.test(v)) return false;
      var hh = parseInt(v.slice(0, 2), 10), mm = parseInt(v.slice(2, 4), 10);
      return hh >= 0 && hh <= 23 && mm >= 0 && mm < 60;
    }
    if (/^(BAL_PCT_BIG|BAL_PCT_MID|BAL_PCT_LITTLE|POW_PCT_BIG|POW_PCT_MID|POW_PCT_LITTLE|GAME_SUSTAIN_BIG_PCT|GAME_SUSTAIN_MID_PCT|GAME_SUSTAIN_LITTLE_PCT|GAME_SUSTAIN_GPU_PCT|GPU_POWERSAVE_PCT|GPU_BALANCED_PCT)$/.test(k)) {
      return _intInRange(v, 0, 100);
    }
    if (k === 'FAST_CHG_MAX_C') return _intInRange(v, 38, 46);
    if (k === 'ZRAM_SWAPPINESS') return _intInRange(v, 10, 100);
    if (k === 'BYPASS_CHARGE' || k === 'CHARGE_LIMIT_PCT') return v === '0'; // 已移除，契约占位恒 0
    if (/^(THERMAL_GUARD_C|HARD_THERMAL_C|HARD_THERMAL_GAME_C|HARD_THERMAL_ALL_C|CHG_THERMAL_C|CHG_THERMAL_GAME_C|FENCE_BATT_MAX_C|GAME_BATT_SUSTAIN_C)$/.test(k)) {
      return _intInRange(v, 0, 120);
    }
    if (k === 'GAME_STICKY_S') return _intInRange(v, 0, 600);
    if (k === 'DAEMON_SETTLE_S') return _intInRange(v, 0, 15);
    // 与模块 cfg_validate_kv 一致：息屏深睡延迟 60-7200 秒（common.sh SCREEN_OFF_DEEP_DELAY_S/SCREEN_OFF_DEEP_CHG_DELAY_S）
    if (k === 'SCREEN_OFF_DEEP_DELAY_S' || k === 'SCREEN_OFF_DEEP_CHG_DELAY_S') return _intInRange(v, 60, 7200);
    if (k === 'REFRESH_LOCK_SCOPE') return v === 'game' || v === 'global';
    if (k === 'PERF_LOCK_HZ' || k === 'GAME_REFRESH_HZ' || k === 'REFRESH_POWERSAVE_HZ') return _intInRange(v, 0, 240);
    if (k === 'CPU_FLOOR_MHZ' || k === 'GPU_GAME_MAX_MHZ') return _intInRange(v, 0, 5000);
    if (k === 'POLL_SCREEN_ON') return _intInRange(v, 3, 120);
    if (k === 'POLL_SCREEN_OFF') return _intInRange(v, 10, 600);
    if (k === 'REAPPLY_TICKS') return _intInRange(v, 1, 120);
    if (k === 'POWERSAVE_UP_RATE_US') return _intInRange(v, 0, 1000000);
    if (k === 'ANIM_SCALE') {
      // 与模块 cfg_validate_kv 完全一致：整数部 <=10，且整数部为 10 时仅允许 10 / 10.0 / 10.00
      // （10.000、10.1、010 等模块整批拒绝，App 预检不得放行）
      if (!/^[0-9]+(\.[0-9]+)?$/.test(v)) return false;
      var animInt = parseInt(v.split('.')[0], 10);
      if (animInt > 10) return false;
      if (animInt === 10) return v === '10' || v === '10.0' || v === '10.00';
      return true;
    }
    if (k === 'GAME_PKGS') {
      var pkgs = v.split(',');
      for (var i = 0; i < pkgs.length; i++) {
        if (!/^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_-]+)+$/.test(pkgs[i])) return false;
      }
      return pkgs.length > 0;
    }
    if (k === 'CPUSET_SYSBG') {
      if (v === 'auto') return true;
      var parts = v.split(',');
      for (var j = 0; j < parts.length; j++) {
        var seg = parts[j];
        if (/^[0-9]+-[0-9]+$/.test(seg)) {
          var ab = seg.split('-');
          var a = parseInt(ab[0], 10), b = parseInt(ab[1], 10);
          if (a > b || b > 15) return false;
        } else if (/^[0-9]+$/.test(seg)) {
          if (parseInt(seg, 10) > 15) return false;
        } else {
          return false;
        }
      }
      return parts.length > 0;
    }
    return false;
  }
  // 导入联动：父键在备份中时子键无条件跟随父键（补齐缺失/纠正不一致），与保存联动同一不变量
  function applyCfgLinkage(cfg) {
    if (Object.prototype.hasOwnProperty.call(cfg, 'GAME_BOOST')) {
      ['AUTO_GPU_GAME', 'AUTO_BURST_BOOST', 'AUTO_SCENE_SENSE'].forEach(function (ck) { cfg[ck] = cfg.GAME_BOOST; });
      if (String(cfg.GAME_BOOST) === '0') {
        cfg.AUTO_IDLE_DOWN = '0';
      } else if (!Object.prototype.hasOwnProperty.call(cfg, 'AUTO_IDLE_DOWN')) {
        cfg.AUTO_IDLE_DOWN = '1';
      }
    }
    if (Object.prototype.hasOwnProperty.call(cfg, 'NIGHT_ENABLE')) cfg.NIGHT_SMART_ACTIVE = cfg.NIGHT_ENABLE;
    return cfg;
  }
  function validateAppEntry(pkg, raw) {
    if (!isValidPkg(pkg)) return false;
    var s = String(raw === undefined || raw === null ? '' : raw).trim();
    if (!s) return false;
    var pts = s.split(':');
    if (pts.length > 2) return false;
    if (!/^(performance|balanced|powersave)$/.test(pts[0])) return false;
    if (pts.length === 2 && pts[1] !== '' && !/^(0|60|90|120|144|165)$/.test(pts[1])) return false;
    return true;
  }
  /* 导入与预设/重置同口径：置灰/隐藏异平台行键走 dev filter 跳过并提示未应用。
   * dev.js 在本文件之后加载，调用时（解析/确认）其全局函数已就绪；
   * 优先用 window.sgFilterSupportedCfg 的 {filtered, skipped} 返回结构。 */
  function stripImportCfg(cfg, skippedOut) {
    var filter = (typeof window.sgFilterSupportedCfg === 'function')
      ? window.sgFilterSupportedCfg
      : (typeof devFilterSupportedPayload === 'function' ? devFilterSupportedPayload : null);
    if (filter) {
      var res = filter(cfg);
      if (skippedOut) res.skipped.forEach(function (k) { skippedOut.push(k); });
      return res.filtered;
    }
    var out = {};
    Object.keys(cfg).forEach(function (k) { out[k] = cfg[k]; });
    return out;
  }
  function setParsedBackup(rawStr, srcLabel) {
    try {
      var obj = JSON.parse(rawStr || '');
      if (!obj || typeof obj !== 'object') throw new Error('JSON 格式无效');
      var rawCfg = (obj.config && typeof obj.config === 'object') ? obj.config : {};
      var cfgKeys = [];
      var skippedCfg = [];
      Object.keys(rawCfg).forEach(function (k) {
        if (!/^[A-Z][A-Z0-9_]*$/.test(k)) { skippedCfg.push(k); return; }
        var val = String(rawCfg[k] === undefined || rawCfg[k] === null ? '' : rawCfg[k]).trim();
        if (!validateCfgKV(k, val)) {
          skippedCfg.push(k);
          return;
        }
        cfgKeys.push(k);
      });
      var rawApps = (obj.apps && typeof obj.apps === 'object') ? obj.apps : {};
      var appKeys = [];
      var skippedApps = [];
      Object.keys(rawApps).forEach(function (p) {
        var av = String(rawApps[p] === undefined || rawApps[p] === null ? '' : rawApps[p]).trim();
        if (!validateAppEntry(p, av)) {
          skippedApps.push(p);
          return;
        }
        appKeys.push(p);
      });
      if (!cfgKeys.length && !appKeys.length) throw new Error('未识别到当前版本支持的 config 或 apps 数据');
      parsedBackup = { config: {}, apps: {}, skippedCfg: skippedCfg, skippedApps: skippedApps, hwSkippedCfg: [] };
      cfgKeys.forEach(function (k) { parsedBackup.config[k] = String(rawCfg[k]).trim(); });
      applyCfgLinkage(parsedBackup.config);
      parsedBackup.config = stripImportCfg(parsedBackup.config, parsedBackup.hwSkippedCfg);
      cfgKeys = Object.keys(parsedBackup.config);
      appKeys.forEach(function (p) { parsedBackup.apps[p] = String(rawApps[p]).trim(); });
      var notes = [];
      if (parsedBackup.hwSkippedCfg.length) notes.push(parsedBackup.hwSkippedCfg.length + ' 项机型不兼容未应用：' + parsedBackup.hwSkippedCfg.join(', '));
      if (skippedCfg.length) notes.push(skippedCfg.length + ' 项无效/越界参数：' + skippedCfg.slice(0, 4).join(', ') + (skippedCfg.length > 4 ? ' 等' : ''));
      if (skippedApps.length) notes.push(skippedApps.length + ' 条无效分应用规则：' + skippedApps.slice(0, 4).join(', ') + (skippedApps.length > 4 ? ' 等' : ''));
      var skipNote = notes.length ? ('（预检已过滤 ' + notes.join('；') + '）') : '';
      sumEl.className = 'bk-summary on';
      sumEl.textContent = '✓ [' + srcLabel + '] 解析成功：将恢复 ' + cfgKeys.length + ' 项全局参数 + ' + appKeys.length + ' 条分应用策略'
        + (appKeys.length ? '' : '（备份无有效分应用规则，现有规则将保留，不会被删除）') + skipNote;
      nextBtn.disabled = false;
      nextBtn.style.opacity = '1';
    } catch (e) {
      parsedBackup = null;
      sumEl.className = 'bk-summary on err';
      sumEl.textContent = '✕ 解析失败：' + (e && e.message ? e.message : String(e));
      nextBtn.disabled = true;
      nextBtn.style.opacity = '.5';
    }
  }

  if (bImp) bImp.onclick = function () {
    if (guardModWrite()) return;
    haptic('light');
    parsedBackup = null;
    sumEl.className = 'bk-summary';
    nextBtn.disabled = true;
    nextBtn.style.opacity = '.5';
    document.getElementById('impFileName').textContent = '支持 HyperServo 导出的标准 JSON 备份';
    if (clipTa) clipTa.value = '';
    if (fileInp) fileInp.value = '';
    mask.classList.add('on');
  };
  document.getElementById('bImportClose').onclick = function () { mask.classList.remove('on'); };
  document.getElementById('bImportCancel').onclick = function () { mask.classList.remove('on'); };
  mask.onclick = function (e) { if (e.target === mask) mask.classList.remove('on'); };

  document.querySelectorAll('#impModeSeg button').forEach(function (b) {
    b.onclick = function () {
      haptic('light');
      document.querySelectorAll('#impModeSeg button').forEach(function (x) { x.classList.remove('on'); });
      b.classList.add('on');
      var m = b.getAttribute('data-impmode');
      document.getElementById('impPaneFile').style.display = (m === 'file') ? '' : 'none';
      document.getElementById('impPaneClip').style.display = (m === 'clip') ? '' : 'none';
    };
  });

  document.getElementById('impDropZone').onclick = function () { if (fileInp) fileInp.click(); };
  if (fileInp) fileInp.onchange = function () {
    var f = this.files && this.files[0];
    if (!f) return;
    document.getElementById('impFileName').textContent = '已选择：' + f.name;
    var rd = new FileReader();
    rd.onload = function () { setParsedBackup(String(rd.result || ''), f.name); };
    rd.readAsText(f, 'utf-8');
  };
  if (clipTa) clipTa.addEventListener('input', function () {
    if (clipTa.value.trim()) setParsedBackup(clipTa.value, '剪贴板');
  });
  document.getElementById('bImpPasteClip').onclick = function () {
    haptic('light');
    var txt = '';
    try { if (window.ksu && typeof window.ksu.readClipboard === 'function') txt = window.ksu.readClipboard() || ''; } catch (e) {}
    if (txt) {
      clipTa.value = txt;
      setParsedBackup(txt, '剪贴板');
    } else if (navigator.clipboard && navigator.clipboard.readText) {
      navigator.clipboard.readText().then(function (t) {
        if (t) { clipTa.value = t; setParsedBackup(t, '剪贴板'); }
        else toast('剪贴板为空，请手动粘贴');
      }).catch(function () { toast('请手动长按粘贴到上方输入框'); });
    } else {
      toast('请手动长按粘贴到上方输入框');
    }
  };

  nextBtn.onclick = function () {
    if (!parsedBackup) return;
    /* 确认前再 strip 一次：caps 可能在解析后才到达、置灰/隐藏行刚生效 */
    var hwSkippedCfg = (parsedBackup.hwSkippedCfg || []).slice();
    var importCfg = stripImportCfg(parsedBackup.config, hwSkippedCfg);
    var cfgKeys = Object.keys(importCfg);
    var appKeys = Object.keys(parsedBackup.apps);
    var skippedCfg = parsedBackup.skippedCfg || [];
    var skippedApps = parsedBackup.skippedApps || [];
    if (!cfgKeys.length && !appKeys.length) {
      mask.classList.remove('on');
      openActionConfirm({
        title: '机型不兼容，未应用',
        desc: hwSkippedCfg.length
          ? ('以下 ' + hwSkippedCfg.length + ' 项因当前机型不兼容未应用（已跳过，未写入）：' + hwSkippedCfg.join('、') + '。其余无可导入项，本次未写入任何配置。')
          : '无可导入的配置项，本次未写入任何配置。',
        confirmText: '知道了',
        infoOnly: true
      });
      return;
    }
    var skipDesc = skippedCfg.length ? ('；已自动跳过 ' + skippedCfg.length + ' 项已废弃/不兼容旧键（避免整份事务失败）') : '';
    if (hwSkippedCfg.length) skipDesc += '；以下 ' + hwSkippedCfg.length + ' 项因当前机型不兼容未应用（已跳过，未写入）：' + hwSkippedCfg.join('、');
    if (skippedApps.length) skipDesc += '；已自动跳过 ' + skippedApps.length + ' 条无效分应用规则：' + skippedApps.slice(0, 4).join(', ') + (skippedApps.length > 4 ? ' 等' : '');
    /* apps 为空/缺失/全部无效时保留现有分应用规则，绝不按“真覆盖”删光 */
    var keepExistingApps = !appKeys.length;
    mask.classList.remove('on');
    openActionConfirm({
      title: '确认覆盖导入配置备份？',
      desc: '将通过原子事务（setbatch）写入 ' + cfgKeys.length + ' 项全局参数，并'
        + (keepExistingApps ? '保留现有分应用规则（备份无有效分应用规则，不删除任何现有规则）' : ('恢复 ' + appKeys.length + ' 条分应用策略'))
        + skipDesc + '；完成后自动重载守护。',
      confirmText: '确认原子导入',
      danger: true,
      onConfirm: function () {
        // 确认写入前对 cfg 再跑一遍白名单+值域校验，复检不过不写入
        for (var ci = 0; ci < cfgKeys.length; ci++) {
          var ckey = cfgKeys[ci];
          if (!validateCfgKV(ckey, importCfg[ckey])) {
            toast('导入已中止：全局参数复检未通过 (' + ckey + ')', 'err');
            return;
          }
        }
        for (var ai = 0; ai < appKeys.length; ai++) {
          var apkg = appKeys[ai];
          if (!validateAppEntry(apkg, parsedBackup.apps[apkg])) {
            toast('导入已中止：分应用规则预检未通过 (' + apkg + ')', 'err');
            return;
          }
        }
        toastLoading('正在原子导入配置并重载，请稍候…');
        var p = Promise.resolve();
        if (cfgKeys.length) {
          var pairs = cfgKeys.map(function (k) { return k + '=' + importCfg[k]; });
          p = p.then(function () {
            return exec(CTL + 'setbatch ' + pairs.join(' '), { timeout: 15000 }).then(function (r) {
              var rc = r ? (r.errno !== undefined ? Number(r.errno) : (r.code !== undefined ? Number(r.code) : 0)) : -1;
              if (rc !== 0) throw new Error((r && (r.stderr || r.stdout)) || '全局配置事务导入失败');
            });
          });
        }
        // 真覆盖：先查现有规则，删除备份中不存在的旧规则，再写入备份规则
        // 备份无有效 apps 时整段跳过，现有规则原样保留
        p = p.then(function () {
          if (keepExistingApps) return null;
          return exec(CTL + 'apps list', { timeout: 15000 }).then(function (r) {
            if (!execOk(r)) throw new Error(execErrMsg(r, '读取现有分应用规则失败'));
            var appCmds = [];
            String(r.stdout || '').split(/\r?\n/).forEach(function (line) {
              var m = line.trim().match(/^([A-Za-z0-9._-]+)=/);
              if (m && !Object.prototype.hasOwnProperty.call(parsedBackup.apps, m[1])) {
                appCmds.push(CTL + 'apps del ' + m[1]);
              }
            });
            appKeys.forEach(function (pkg) {
              var raw = parsedBackup.apps[pkg];
              var pts = raw.split(':');
              var mode = pts[0];
              var hz = pts.length > 1 ? pts[1] : '';
              if (mode === 'performance' || mode === 'balanced' || mode === 'powersave') {
                appCmds.push(CTL + 'apps set ' + pkg + ' ' + mode + (hz ? (' ' + hz) : ''));
              }
            });
            if (!appCmds.length) return null;
            var batches = [], cur = [];
            appCmds.forEach(function (c) {
              var nextLen = cur.join(' && ').length + (cur.length ? 4 : 0) + c.length;
              if (cur.length >= 15 || (cur.length > 0 && nextLen > 3200)) {
                batches.push(cur.join(' && '));
                cur = [c];
              } else {
                cur.push(c);
              }
            });
            if (cur.length) batches.push(cur.join(' && '));
            var chain = Promise.resolve();
            batches.forEach(function (batchCmd) {
              chain = chain.then(function () {
                return exec(batchCmd, { timeout: 15000 }).then(function (r2) {
                  if (!execOk(r2)) throw new Error(execErrMsg(r2, '分应用规则导入失败'));
                });
              });
            });
            return chain;
          });
        });
        p.then(function () {
            return (typeof enqueueReloadExec === 'function'
              ? enqueueReloadExec(CTL + 'reload', 20000)
              : exec(CTL + 'reload', { timeout: 20000, priority: 'high', tag: 'import_reload' })
            ).then(function (r) {
              if (!execOk(r)) throw new Error(execErrMsg(r, '守护重载失败'));
            });
          })
          .then(function () { loadCfgPage({ discardDirty: true }); loadApps(); loadStatus(); toast('备份已原子导入并重载生效' + (hwSkippedCfg.length ? ('（' + hwSkippedCfg.length + ' 项机型不兼容未应用）') : ''), hwSkippedCfg.length ? 'warn' : 'ok'); })
          .catch(function (e) { toast('导入失败：' + (e && e.message ? e.message : String(e))); });
      }
    });
  };
})();

