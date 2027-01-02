/* === beta.7: 息屏省电三段式 & 亮屏极省分级 === */
window.__sgScreenOffTier = 'std';
window.__sgDeepExpanded = false;
window.__sgPsUltra = 0;

window.__sgApplyDeepExpandUI = function () {
  var isDeep = window.__sgScreenOffTier === 'deep';
  var open = isDeep && !!window.__sgDeepExpanded;
  var wrap = document.getElementById('deepSubWrap');
  var bDeep = document.getElementById('segScrDeep');
  if (wrap) wrap.classList.toggle('open', open);
  if (bDeep) {
    bDeep.classList.toggle('expanded', open);
    bDeep.setAttribute('aria-expanded', open ? 'true' : 'false');
  }
};

window.__sgSyncScreenOffUI = function (cfg) {
  cfg = cfg || {};
  var tier = (cfg.SCREEN_OFF_POWERSAVE === '0') ? 'off' : (cfg.SCREEN_OFF_DEEP === '1' ? 'deep' : 'std');
  window.__sgScreenOffTier = tier;
  if (tier !== 'deep') window.__sgDeepExpanded = false;
  var chgOn = cfg.SCREEN_OFF_DEEP_CHG === '1';
  if (typeof swSet === 'function') swSet('swDeepChg', chgOn);
  var bOff = document.getElementById('segScrOff');
  var bStd = document.getElementById('segScrStd');
  var bDeep = document.getElementById('segScrDeep');
  if (bOff) bOff.classList.toggle('on', tier === 'off');
  if (bStd) bStd.classList.toggle('on', tier === 'std');
  if (bDeep) bDeep.classList.toggle('on', tier === 'deep');
  var desc = document.getElementById('screenOffDesc');
  var note = document.getElementById('deepNoteText');
  window.__sgApplyDeepExpandUI();
  if (desc) {
    if (tier === 'off') desc.textContent = '息屏时不主动干预频率与休眠状态';
    else if (tier === 'std') desc.textContent = '熄屏后立即切换省电档，亮屏自动恢复';
    else desc.textContent = '息屏先切省电档，10 分钟后自动升级为深度休眠与压频（再点极致可展开详情）';
  }
  if (note) {
    note.innerHTML = chgOn
      ? '当前策略：<b>未充电息屏 10 分钟</b>、<b>充电息屏 20 分钟</b>进深睡；听歌 / 导航自动豁免。'
      : '当前策略：<b>未充电息屏 10 分钟</b>进深睡；充电时跳过；听歌 / 导航自动豁免。';
  }
};

window.setScreenOffTier = function (tier) {
  if (typeof guardModWrite === 'function' && guardModWrite()) return;
  haptic('light');
  if (tier === 'deep' && window.__sgScreenOffTier === 'deep') {
    window.__sgDeepExpanded = !window.__sgDeepExpanded;
    window.__sgApplyDeepExpandUI();
    return;
  }
  window.__sgDeepExpanded = false;
  window.__sgScreenOffTier = tier;
  window.__sgSyncScreenOffUI({
    SCREEN_OFF_POWERSAVE: (tier === 'off') ? '0' : '1',
    SCREEN_OFF_DEEP: (tier === 'deep') ? '1' : '0',
    SCREEN_OFF_DEEP_CHG: (typeof swGet === 'function' && swGet('swDeepChg')) ? '1' : '0'
  });
  if (typeof refreshDirty === 'function') refreshDirty();
};

window.__sgSyncPsTierUI = function (isPowersave, isUltra) {
  window.__sgPsUltra = isUltra ? 1 : 0;
  var wraps = [document.getElementById('psSubWrap'), document.getElementById('modalPsSubWrap')];
  wraps.forEach(function (w) { if (w) w.classList.toggle('open', !!isPowersave); });
  var stds = [document.getElementById('psStdBtn'), document.getElementById('modalPsStdBtn')];
  var ults = [document.getElementById('psUltraBtn'), document.getElementById('modalPsUltraBtn')];
  stds.forEach(function (b) { if (b) b.classList.toggle('on', !isUltra); });
  ults.forEach(function (b) { if (b) { b.classList.toggle('on', !!isUltra); b.classList.toggle('is-ultra', !!isUltra); } });
  var pBtn = document.getElementById('p_powersave');
  if (pBtn) pBtn.textContent = (isPowersave && isUltra) ? '极省' : '省电';
};


window.__sgPerfQuickThermActive = false;
window.__sgPerfQuickDangerPending = false;
window.__sgSyncPerfThermUI = function (isPerf) {
  var devOn = (typeof cfgMap !== 'undefined' && cfgMap && cfgMap.DEV_MODE === '1');
  var thermEn = (typeof cfgMap !== 'undefined' && cfgMap && cfgMap.DEV_THERM_ENABLE === '1');
  var curKey = 'default';
  if (devOn && thermEn && typeof devDetectThermKey === 'function' && typeof cfgMap !== 'undefined') {
    var gi = function (k, d) { var v = parseInt(cfgMap[k], 10); return isNaN(v) ? d : v; };
    var dk = devDetectThermKey(
      gi('THERMAL_GUARD_C', 78), gi('HARD_THERMAL_C', 85), gi('HARD_THERMAL_GAME_C', 90),
      gi('GAME_BATT_SUSTAIN_C', 45), gi('CHG_THERMAL_C', 45), gi('CHG_THERMAL_GAME_C', 50)
    );
    curKey = (typeof DEV_THERM_PRESETS !== 'undefined' && DEV_THERM_PRESETS[dk]) ? dk : 'pro';
  }
  var pInfo = (typeof DEV_THERM_PRESETS !== 'undefined' && DEV_THERM_PRESETS[curKey]) || null;
  var wallTxt = (!devOn || !thermEn)
    ? '原厂温控优先'
    : (pInfo ? (pInfo.tg + '/' + pInfo.ht + '/' + pInfo.hg + '°C · 已接管') : '开发者温控已接管');
  var descTxt = (!devOn || !thermEn)
    ? '关闭温控接管，完全遵循系统出厂温控策略'
    : (pInfo ? (pInfo.desc + '（保留 100°C 防烧兜底）') : '按开发者自定义温度墙接管温控');

  ['dbg', 'modal'].forEach(function (pf) {
    var wrap = document.getElementById(pf + 'PerfThermSubWrap');
    if (wrap) wrap.classList.toggle('open', !!isPerf);
    var box = document.getElementById(pf + 'TqBox');
    var locked = document.getElementById(pf + 'TqLocked');
    if (box) box.style.display = devOn ? '' : 'none';
    if (locked) locked.style.display = devOn ? 'none' : 'flex';
    var badge = document.getElementById(pf + 'TqBadge');
    if (badge) {
      badge.textContent = wallTxt;
      badge.className = 'tq-badge' + ((devOn && thermEn) ? (curKey === 'danger' ? ' danger' : ' active') : '');
    }
    var desc = document.getElementById(pf + 'TqDesc');
    if (desc) desc.textContent = descTxt;
    var cf = document.getElementById(pf + 'TqDangerConfirm');
    if (cf) cf.classList.toggle('show', !!(devOn && isPerf && window.__sgPerfQuickDangerPending));
    if (wrap) {
      Array.prototype.forEach.call(wrap.querySelectorAll('.tq-chip'), function (btn) {
        var tk = btn.dataset.tk;
        var active = (!thermEn && tk === 'default') || (thermEn && tk === curKey);
        btn.className = 'tq-chip' + (active ? (' on' + (tk === 'default' ? ' def' : (tk === 'danger' ? ' dng' : ''))) : '');
      });
    }
  });
};

window.setPerfQuickTherm = function (key) {
  if (typeof guardModWrite === 'function' && guardModWrite()) return;
  if (typeof opBusy !== 'undefined' && opBusy) { toast('操作进行中，请稍候', 'warn'); return; }
  if (!cfgMap || cfgMap.DEV_MODE !== '1') { toast('请先开启开发者模式', 'warn'); return; }
  if (key === 'danger') {
    var alreadyDanger = (cfgMap.DEV_THERM_ENABLE === '1' && typeof devDetectThermKey === 'function' &&
      devDetectThermKey(parseInt(cfgMap.THERMAL_GUARD_C,10), parseInt(cfgMap.HARD_THERMAL_C,10), parseInt(cfgMap.HARD_THERMAL_GAME_C,10),
        parseInt(cfgMap.GAME_BATT_SUSTAIN_C,10), parseInt(cfgMap.CHG_THERMAL_C,10), parseInt(cfgMap.CHG_THERMAL_GAME_C,10)) === 'danger');
    if (!alreadyDanger) {
      window.__sgPerfQuickDangerPending = true;
      window.__sgSyncPerfThermUI(true);
      haptic('light');
      return;
    }
  }
  window.__sgPerfQuickDangerPending = false;
  window.__sgApplyPerfQuickTherm(key);
};

window.confirmPerfQuickDanger = function () {
  window.__sgPerfQuickDangerPending = false;
  window.__sgApplyPerfQuickTherm('danger');
};

window.__sgApplyPerfQuickTherm = function (key) {
  var p = (typeof DEV_THERM_PRESETS !== 'undefined' && DEV_THERM_PRESETS[key]) || null;
  if (!p) return;
  var enable = (key !== 'default') ? '1' : '0';
  var payload = {
    DEV_THERM_ENABLE: enable,
    THERMAL_GUARD_C: String(p.tg),
    HARD_THERMAL_C: String(p.ht),
    HARD_THERMAL_GAME_C: String(p.hg),
    GAME_BATT_SUSTAIN_C: String(p.bs),
    CHG_THERMAL_C: String(p.ct),
    CHG_THERMAL_GAME_C: String(p.cg),
    GAME_SUSTAIN_ENABLE: String(p.sus)
  };
  haptic('medium');
  if (typeof devWriteBatch === 'function') {
    var okMsg = enable === '1' ? ('温控已切换：' + p.tag + ' (' + p.tg + '/' + p.ht + '/' + p.hg + '°C)') : '已还原原厂温控优先';
    devWriteBatch(payload, okMsg, {
      loadingMsg: enable === '1' ? ('正在切换温控：' + p.tag + '…') : '正在还原原厂温控…'
    }).then(function (ok) {
      if (ok) {
        window.__sgPerfQuickThermActive = (enable === '1');
        if (typeof devSyncFromCfg === 'function') devSyncFromCfg();
        window.__sgSyncPerfThermUI(lastActiveMode === 'performance');
      }
    });
  }
};

window.jumpToDevModeFromTherm = function () {
  haptic('light');
  var m = document.getElementById('profModalMask');
  if (m) m.classList.remove('on');
  if (typeof switchTab === 'function') switchTab('settings');
  setTimeout(function () {
    var el = document.getElementById('swDevMode');
    if (el && el.scrollIntoView) el.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }, 180);
};

window.setPowersaveUltra = function (v) {
  if (typeof guardModWrite === 'function' && guardModWrite()) return;
  if (opBusy) { toast('操作进行中，请稍候', 'warn'); return; }
  v = v ? 1 : 0;
  haptic('medium');
  opBusy = true;
  statusEpoch++;
  toastLoading(v ? '正在切换至极致省电 (60Hz)…' : '正在切换至标准省电…');
  exec(CTL + 'set POWERSAVE_ULTRA ' + v + ' && ' + CTL + 'powersave', { timeout: 25000, priority: 'high', tag: 'profile' }).then(function (r) {
    opBusy = false;
    if (!execOk(r)) {
      toast('切换失败：' + execErrMsg(r), 'err');
    } else {
      cfgMap.POWERSAVE_ULTRA = String(v);
      window.__sgSyncPsTierUI(true, v === 1);
      applyLocalProfileUI('powersave');
      toast(v ? '已切换到极致省电 (60Hz)' : '已切换到标准省电', 'ok');
    }
    loadStatus(true);
  }).catch(function (e) {
    opBusy = false;
    toast('切换失败：' + (e && e.message || e), 'err');
    loadStatus(true);
  });
};

/* HyperServo Core Pages: Home, Tune, Logs & Settings */
function drawSpark(cpuT, battT) {
  tempHist.push({ c: cpuT || 0, b: battT || 0 });
  if (tempHist.length > 24) tempHist.shift();
  var svg = document.getElementById('sparkSvg');
  if (!svg) return;
  if (tempHist.length < 2) {
    var c0 = cpuT || 0, b0 = battT || 0;
    svg.innerHTML = '<text x="150" y="31" text-anchor="middle" fill="currentColor" opacity="0.48" font-size="11" font-family="sans-serif">正在采集温度趋势 · CPU ' + c0 + '°C / 电池 ' + b0 + '°C</text>';
    return;
  }
  var w = 300, h = 54, pad = 6, maxT = 85, minT = 20;
  function pts(key) {
    return tempHist.map(function (it, idx) {
      var x = (idx / (tempHist.length - 1)) * w;
      var v = Math.min(maxT, Math.max(minT, it[key]));
      var y = h - pad - ((v - minT) / (maxT - minT)) * (h - pad * 2);
      return x.toFixed(1) + ',' + y.toFixed(1);
    }).join(' ');
  }
  var cp = pts('c');
  svg.innerHTML = '<defs><linearGradient id="sg" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#3B6DF6" stop-opacity=".25"/><stop offset="100%" stop-color="#3B6DF6" stop-opacity="0"/></linearGradient></defs>' +
                  '<polygon fill="url(#sg)" points="0,' + h + ' ' + cp + ' ' + w + ',' + h + '"/>' +
                  '<polyline fill="none" stroke="var(--ok)" stroke-width="1.8" stroke-dasharray="3,2" points="' + pts('b') + '"/>' +
                  '<polyline fill="none" stroke="var(--accent)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" points="' + cp + '"/>';
}

var statusBusy = false, statusPending = false, opBusy = false, statusEpoch = 0, lastDaemonPid = 0, lastActiveMode = 'auto', lastModVer = '', existingAppRules = {};
function isReadOnlyMode() {
  return !!(gateState.hasRoot && (!gateState.hasMod || gateState.modDisabled));
}
function syncReadOnlyUI() {
  var ro = isReadOnlyMode();
  document.documentElement.dataset.ro = ro ? '1' : '0';
  var enBtn = document.getElementById('bEnableMod');
  if (enBtn) {
    enBtn.textContent = !gateState.hasMod ? '下载调度模块' : (gateState.modDisabled ? '启用模块' : '启用模块');
  }
}
function guardModWrite(allowEmergency) {
  if (gateState.apiIncompatible) {
    haptic('light');
    toast('模块 API v' + (gateState.apiVer || '?') + ' 高于当前客户端支持上限(v' + APP_MAX_API_VER + ')，已阻止写入，请升级客户端', 'err');
    return true;
  }
  // 紧急还原允许在模块停用/模块 API 偏旧时执行，避免把用户困在旧模块上
  if (allowEmergency) return false;
  if (gateState.hasMod && gateState.apiVer && gateState.apiVer < APP_MIN_API_VER) {
    haptic('light');
    toast('模块 API v' + gateState.apiVer + ' 低于本客户端支持的 v' + APP_MIN_API_VER + '，已阻止写入，请先升级模块', 'err');
    return true;
  }
  if (!isReadOnlyMode()) return false;
  haptic('light');
  toast(!gateState.hasMod ? '只读模式：请先安装 HyperServo 模块后再修改' : '只读模式：模块已停用，请先启用模块');
  return true;
}

var FALLBACK_TELEMETRY_SH =
  'cls=""; sep=""; ' +
  'for p in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do ' +
  '[ -d "$p" ] || continue; ' +
  'id=${p##*/}; ' +
  'c=$(cat "$p/scaling_cur_freq" 2>/dev/null || echo 0); case "$c" in ""|*[!0-9]*) c=0 ;; esac; ' +
  'm=$(cat "$p/scaling_max_freq" 2>/dev/null || echo 0); case "$m" in ""|*[!0-9]*) m=0 ;; esac; ' +
  'h=$(cat "$p/cpuinfo_max_freq" 2>/dev/null || echo "$m"); case "$h" in ""|*[!0-9]*) h="$m" ;; esac; ' +
  '[ "$h" -gt 0 ] || h=2000000; [ "$m" -gt 0 ] || m="$h"; ' +
  'cls="${cls}${sep}{\\"id\\":\\"${id}\\",\\"cur\\":${c},\\"scale_max\\":${m},\\"hw_max\\":${h}}"; sep=","; ' +
  'done; ' +
  '[ -n "$cls" ] || cls="{\\"id\\":\\"policy0\\",\\"cur\\":0,\\"scale_max\\":2000000,\\"hw_max\\":2000000}"; ' +
  'bt=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null || echo 0); case "$bt" in ""|*[!0-9]*) bt=0 ;; esac; ' +
  'bst=$(cat /sys/class/power_supply/battery/status 2>/dev/null | tr -cd "A-Za-z0-9 _-"); [ -n "$bst" ] || bst="Unknown"; ' +
  'tb=$(cat /sys/class/power_supply/battery/temp 2>/dev/null || echo 0); case "$tb" in ""|*[!0-9-]*) tb=0 ;; esac; tb=$((tb/10)); ' +
  'tc=0; for z in /sys/class/thermal/thermal_zone*; do t=$(cat "$z/type" 2>/dev/null); case "$t" in *cpu*|*soc*|*ap*|*xring*|*cluster*|*tsens*) v=$(cat "$z/temp" 2>/dev/null || echo 0); case "$v" in ""|*[!0-9-]*) v=0 ;; esac; [ "$v" -gt 1000 ] && v=$((v/1000)); [ "$v" -gt "$tc" ] && [ "$v" -lt 150 ] && tc=$v ;; esac; done; ' +
  'gf=0; gm=1300; ' +
  'if [ -r /proc/gpufreqv2/gpufreq_status ]; then gf=$(awk "/cur_freq|freq/{for(i=1;i<=NF;i++) if(\\$i~/^[0-9]+$/ && \\$i>100000){print int(\\$i/1000); exit}}" /proc/gpufreqv2/gpufreq_status 2>/dev/null || echo 0); ' +
  'elif [ -r /sys/class/kgsl/kgsl-3d0/gpuclk ]; then gf=$(cat /sys/class/kgsl/kgsl-3d0/gpuclk 2>/dev/null || echo 0); case "$gf" in ""|*[!0-9]*) gf=0 ;; esac; [ "$gf" -gt 10000000 ] && gf=$((gf/1000000)); [ "$gf" -gt 10000 ] && gf=$((gf/1000)); ' +
  'if [ -r /sys/class/kgsl/kgsl-3d0/max_gpuclk ]; then gm=$(cat /sys/class/kgsl/kgsl-3d0/max_gpuclk 2>/dev/null || echo 0); case "$gm" in ""|*[!0-9]*) gm=0 ;; esac; [ "$gm" -gt 10000000 ] && gm=$((gm/1000000)); [ "$gm" -gt 10000 ] && gm=$((gm/1000)); fi; fi; ' +
  'case "$gf" in ""|*[!0-9]*) gf=0 ;; esac; case "$gm" in ""|*[!0-9]*) gm=1300 ;; esac; [ "$gm" -gt 0 ] || gm=1300; ' +
  'fg=$(dumpsys activity activities 2>/dev/null | grep -m1 -E "mResumedActivity|topResumedActivity" | grep -oE "[A-Za-z][A-Za-z0-9._]*/[A-Za-z0-9._]+" | head -n1 | cut -d/ -f1 | tr -cd "A-Za-z0-9._"); ' +
  '[ -n "$fg" ] || fg="none"; ' +
  'printf "{\\"enabled\\":false,\\"readonly\\":true,\\"mod_missing\\":true,\\"version\\":\\"\\",\\"daemon_pid\\":0,\\"profile\\":\\"balanced\\",\\"locked\\":\\"auto\\",\\"temp_cpu\\":%s,\\"temp_batt\\":%s,\\"battery\\":%s,\\"charging\\":\\"%s\\",\\"screen\\":\\"亮屏\\",\\"foreground\\":\\"%s\\",\\"gpu_cur\\":%s,\\"gpu_hw_max\\":%s,\\"gpu_brief\\":\\"只读\\",\\"clusters\\":[%s]}" ' +
  '"$tc" "$tb" "$bt" "$bst" "$fg" "$gf" "$gm" "$cls"';

function loadStatus(force) {
  /* beta.2 队列分级：保存/切档期间(opBusy)暂停 telemetry 轮询，避免与 high 命令抢 su 通道；
   * 已有 telemetry 在飞时记 pending，完成后补刷一次（切档后 force 刷新不丢失） */
  if (!bridgeOK || opBusy) return Promise.resolve();
  if (statusBusy) { statusPending = true; return Promise.resolve(); }
  statusBusy = true;
  var myEpoch = statusEpoch;
  var cmd = (gateState.hasRoot && !gateState.hasMod) ? FALLBACK_TELEMETRY_SH : (CTL + 'telemetry');
  return exec(cmd, { timeout: 9000, priority: 'low', tag: 'telemetry' }).then(function (r) {
    if (myEpoch !== statusEpoch) { statusBusy = false; if (statusPending && !opBusy) { statusPending = false; loadStatus(); } return; }
    var d = JSON.parse(r.stdout || '{}');
    if (d && (d.version || d.clusters || d.battery !== undefined)) {
      try { localStorage.setItem('hs_last_status_v1', JSON.stringify(d)); } catch (ce) {}
    }
    if (d.mod_missing) {
      gateState.hasMod = false;
      gateState.modDisabled = false;
      gateState.apiVer = 0;
      gateState.apiIncompatible = false;
    } else if (d && (d.version || d.daemon_pid !== undefined || d.enabled !== undefined)) {
      gateState.hasRoot = true;
      gateState.hasMod = true;
      gateState.modDisabled = (d.enabled === false);
      gateState.apiVer = (d.api_version !== undefined && d.api_version !== null && d.api_version !== '') ? Number(d.api_version) : 1;
      gateState.apiIncompatible = (gateState.apiVer > APP_MAX_API_VER);
    }
    syncReadOnlyUI();
    var prof = d.profile || 'balanced';
    var locked = d.locked && d.locked !== 'auto';
    lastFgPkg = (d.foreground && d.foreground !== 'none') ? d.foreground : '';

    var hero = document.getElementById('heroTile');
    var roMissing = !gateState.hasMod || !!d.mod_missing;
    var roDisabled = !roMissing && (!d.enabled || gateState.modDisabled);
    hero.classList.toggle('off', !d.enabled || roMissing);
    document.getElementById('heroState').textContent = roMissing ? '只读浏览模式' : (roDisabled ? '模块已停用（只读）' : 'HyperServo 已激活');
    var hp = document.getElementById('heroPillTxt'); if (hp) hp.textContent = roMissing ? '未装模块' : (roDisabled ? '已停用' : '运行中');
    lastModVer = d.version ? String(d.version).replace(/^v/, '') : '';
    if (typeof devSyncTelemetry === 'function') devSyncTelemetry(d);
    if (typeof syncHomeVerCompatBanner === 'function') syncHomeVerCompatBanner();
    document.getElementById('heroVer').textContent = roMissing ? '未安装' : (lastModVer ? ('v' + lastModVer) : '未知');
    var uSub = document.getElementById('updRowSub');
    if (uSub) uSub.textContent = '客户端 v' + getLocalAppVer() + (roMissing ? ' · 未安装模块' : (lastModVer ? (' · 模块 v' + lastModVer) : ''));
    scheduleAutoUpdateCheck(300);
    lastDaemonPid = d.daemon_pid || 0;
    hero.classList.toggle('can-start', !lastDaemonPid || roMissing || roDisabled);
    document.getElementById('heroPid').textContent = roMissing
      ? '仅查看硬件遥测 · 点此下载调度模块'
      : (roDisabled ? '仅查看硬件遥测 · 点此一键启用模块'
        : (lastDaemonPid ? ('PID ' + lastDaemonPid + (d.build_id ? (' · ' + d.build_id) : '') + ' · 原厂温控优先') : '守护暂未运行 · 点此启动'));

    var _isUltraPs = (prof === 'powersave' && Number(d.powersave_ultra) === 1);
    document.getElementById('tileProf').textContent = _isUltraPs ? '极省' : profCn(prof);
    if (typeof window.__sgSyncPsTierUI === 'function') window.__sgSyncPsTierUI((d.locked === 'powersave') || (prof === 'powersave' && locked), Number(d.powersave_ultra) === 1);
    if (typeof window.__sgSyncPerfThermUI === 'function') window.__sgSyncPerfThermUI(d.locked === 'performance');
    var _rsnMap = {
      burst: '突发高负载升档',
      dyn_idle: '日常轻载 · 动态省电',
      dyn_warm: '切前台预热 · 临时均衡',
      dyn_med: '中负载 · 动态均衡',
      dyn_high: '高负载 · 动态性能',
      dyn_cool: '温控余量不足 · 退回均衡',
      night_active: '夜间活跃 · 保持均衡',
      night_idle: '夜间静止 · 自动省电',
      thermal_pre: '升温预判 · 温和控温',
      camera: '相机瞬时加速',
      video: '视频硬解省电',
      chgheat_nav: '边充边导温和控温',
      idle_read: '阅读静止省电',
      game: '游戏场景识别',
      game_hold: '游戏粘滞保持',
      chg_hot: '充电高温保护',
      game_chg_hot: '边充边玩过热保护',
      game_thermal: '游戏温和稳帧',
      game_heat: '游戏高温保护',
      app: '分应用规则生效',
      lowbatt: '低电量保护',
      charge: '充电策略',
      fastchg: '快充控温',
      hot: '高温保护降档',
      heat: '温度保护降档',
      chgheat: '充电温控保护',
      chgheat_game: '边充边玩稳帧',
      sys_powersave: '跟随系统省电',
      night: '夜间自动省电',
      screen: '息屏省电',
      deep_sleep: '息屏极致省电',
      deep_sleep_chg: '边充边睡深睡',
      powersave_ultra: '亮屏极致省电'
    };
    document.getElementById('tileModeSub').textContent = locked ? ('已锁定 · ' + (_isUltraPs ? '极致省电' : profCn(d.locked))) : (_rsnMap[d.reason] || '场景自动识别');
    var cpuTempValid = (d.temp_valid === undefined ? (Number(d.temp_cpu) >= 0) : (Number(d.temp_valid) === 1 && Number(d.temp_cpu) >= 0));
    var _rawCpuT = Number(d.temp_cpu || 0);
    var _dispCpuT = _rawCpuT;
    if (cpuTempValid) {
      if (typeof window._sgEmaCpuT !== 'number' || Math.abs(_rawCpuT - window._sgEmaCpuT) >= 18) {
        window._sgEmaCpuT = _rawCpuT;
      } else {
        window._sgEmaCpuT = window._sgEmaCpuT * 0.55 + _rawCpuT * 0.45;
      }
      _dispCpuT = Math.round(window._sgEmaCpuT);
    }
    document.getElementById('tileTemp').textContent = (cpuTempValid ? (_dispCpuT + '°') : '未知') + ' / ' + (d.temp_batt || 0) + '°';
    var tsTxt = !cpuTempValid ? '传感器未知（保守模式）' : (d.thermal_stage === 'protect' ? '热保护降档' : (d.thermal_stage === 'warn' ? '温度预警' : '温控正常'));
    document.getElementById('tileThermSub').textContent = tsTxt;
    var pw = d.power_mw ? (d.power_mw / 1000).toFixed(1) + 'W' : '—';
    var fpsN = parseInt(d.fps, 10) || 0;
    document.getElementById('tileBatt').textContent = (d.battery !== undefined ? d.battery : '—') + '%';
    var tpsEl = document.getElementById('tilePowerSub');
    if (tpsEl) {
      if (fpsN > 0) {
        var fCls = fpsN >= 90 ? 'fps-pill hi' : (fpsN < 55 ? 'fps-pill low' : 'fps-pill');
        var nextTps = '<span>' + pw + '</span><span class="' + fCls + '">' + fpsN + '帧</span>';
        if (tpsEl._lastHtml !== nextTps) {
          tpsEl._lastHtml = nextTps;
          tpsEl.innerHTML = nextTps;
        }
      } else {
        var nextTxt = pw + ' · ' + (d.screen || '—');
        if (tpsEl._lastHtml !== nextTxt) {
          tpsEl._lastHtml = nextTxt;
          tpsEl.textContent = nextTxt;
        }
      }
    }

    var cbEl = document.getElementById('conflictBanner');
    if (cbEl) {
      var muted = pref('conflict_banner_muted', '0') === '1';
      var cfs = muted ? [] : (Array.isArray(d.conflicts) ? d.conflicts : []);
      var cfSig = (muted ? 'M' : '') + cfs.join('|');
      if (cbEl._lastSig !== cfSig) {
        cbEl._lastSig = cfSig;
        if (cfs.length > 0) {
          var cdEl = document.getElementById('conflictDesc');
          if (cdEl) cdEl.textContent = '发现 ' + cfs.join('、') + ' 正在运行，可能抢占频率导致低温锁频或掉帧，建议先禁用。';
          cbEl.style.display = 'flex';
        } else {
          cbEl.style.display = 'none';
        }
      }
    }
    document.getElementById('homeFgBadge').textContent = '前台: ' + (lastFgPkg ? lastFgPkg.split('.').slice(-2).join('.') : '无');
    document.getElementById('infoSource').textContent = (locked ? ('已锁定 ' + (_isUltraPs ? '极致省电' : profCn(d.locked))) : '场景守护（自动）') + ' · 前台 ' + (lastFgPkg || '无');
    document.getElementById('infoBatt').textContent = d.battery + '% (' + (d.charging || '—') + ') · 功率 ' + pw + (fpsN > 0 ? (' · 帧率 ' + fpsN + ' 帧') : (' · 屏幕 ' + (d.screen || '—')));

    if (typeof window.sgApplyHwCaps === 'function') window.sgApplyHwCaps(d);
    var hGrid = document.getElementById('homeCpuGrid');
    if (hGrid && d.clusters && d.clusters.length) {
      var _clN = d.clusters.length;
      hGrid.style.gridTemplateColumns = (_clN === 2 || _clN === 4) ? 'repeat(2,1fr)' : (_clN === 3 ? 'repeat(3,1fr)' : 'repeat(auto-fit,minmax(96px,1fr))');
      var boxes = hGrid.querySelectorAll('.cpu-pill-box');
      if (boxes.length === _clN) {
        d.clusters.forEach(function (c, i) {
          var curM = Math.round((c.cur || 0) / 1000), maxM = Math.round((c.scale_max || 0) / 1000), hwM = Math.round((c.hw_max || 1) / 1000);
          var pct = Math.min(100, Math.max(4, Math.round((curM / hwM) * 100)));
          var b = boxes[i];
          var nm = b.querySelector('.nm'), fq = b.querySelector('.fq'), mx = b.querySelector('.mx'), mf = b.querySelector('.mini-fill');
          if (nm) nm.textContent = window.sgClusterLabel(c, i, _clN, false);
          if (fq) fq.textContent = curM + ' MHz';
          if (mx) mx.textContent = '上限 ' + maxM;
          if (mf) mf.style.width = pct + '%';
        });
      } else {
        hGrid.innerHTML = d.clusters.map(function (c, i) {
          var curM = Math.round((c.cur || 0) / 1000), maxM = Math.round((c.scale_max || 0) / 1000), hwM = Math.round((c.hw_max || 1) / 1000);
          var pct = Math.min(100, Math.max(4, Math.round((curM / hwM) * 100)));
          return '<div class="cpu-pill-box"><div class="nm">' + window.sgClusterLabel(c, i, _clN, false) + '</div>' +
                 '<div class="fq">' + curM + ' MHz</div><div class="mx">上限 ' + maxM + '</div>' +
                 '<div class="mini-track"><div class="mini-fill" style="width:' + pct + '%"></div></div></div>';
        }).join('');
      }
    }
    if (window.HyperServoDevice && (d.device_name || d.device_codename || d.device_model || d.device)) {
      window.HyperServoDevice.set({ name: d.device_name, codename: d.device_codename || d.device, model: d.device_model || d.model });
    }
    var gCurHome = d.gpu_cur || 0, gMaxHome = d.gpu_ref || d.gpu_hw_max || 1300;
    document.getElementById('infoGpu').textContent = gCurHome + ' MHz · ' + (d.gpu_brief || '自动');
    var hGpuBar = document.getElementById('homeGpuBar');
    if (hGpuBar) hGpuBar.style.width = Math.min(100, Math.max(4, Math.round((gCurHome / gMaxHome) * 100))) + '%';
    document.getElementById('lockBadge').textContent = locked ? (_isUltraPs ? '已锁定 · 极省' : '已锁定') : '自动';

    var active = d.locked || 'auto';
    lastActiveMode = active;
    ['auto', 'balanced', 'powersave', 'performance'].forEach(function (k) {
      document.getElementById('p_' + k).classList.toggle('on', active === k);
    });
    Array.prototype.forEach.call(document.querySelectorAll('#profModalList .prof-opt'), function (el) {
      el.classList.toggle('on', el.dataset.prof === active);
    });

    // 调试页遥测条（原地更新，避免每 2s 重建 DOM 导致进度条闪烁）
    var _clsList = d.clusters || [];
    var _cmEl = document.getElementById('clusterMeters');
    if (_cmEl) {
      var _meters = _cmEl.querySelectorAll('.meter');
      if (_meters.length === _clsList.length && _clsList.length > 0) {
        _clsList.forEach(function (c, i) {
          var curM = Math.round((c.cur || 0) / 1000), maxM = Math.round((c.scale_max || 0) / 1000), hwM = Math.round((c.hw_max || 1) / 1000);
          var pct = Math.min(100, Math.max(2, Math.round((curM / hwM) * 100)));
          var m = _meters[i];
          var bEl = m.querySelector('.meter-hd b'), sEl = m.querySelector('.meter-hd span'), fEl = m.querySelector('.fill');
          var lbl = window.sgClusterLabel(c, i, _clsList.length, true);
          var sp = curM + ' / ' + maxM + ' MHz';
          if (bEl && bEl.textContent !== lbl) bEl.textContent = lbl;
          if (sEl && sEl.textContent !== sp) sEl.textContent = sp;
          if (fEl) fEl.style.width = pct + '%';
        });
      } else {
        _cmEl.innerHTML = _clsList.map(function (c, i) {
          var curM = Math.round((c.cur || 0) / 1000), maxM = Math.round((c.scale_max || 0) / 1000), hwM = Math.round((c.hw_max || 1) / 1000);
          var pct = Math.min(100, Math.max(2, Math.round((curM / hwM) * 100)));
          return '<div class="meter"><div class="meter-hd"><b>' + window.sgClusterLabel(c, i, _clsList.length, true) + '</b><span>' + curM + ' / ' + maxM + ' MHz</span></div>' +
                 '<div class="track"><div class="fill" style="width:' + pct + '%"></div></div></div>';
        }).join('');
      }
    }
    var gCur = d.gpu_cur || 0;
    var gLockLbl = '';
    if (d.gpu_lock) {
      var isManGpu = (d.gpu_source === 'manual') || (typeof gpuManualOn !== 'undefined' && gpuManualOn && !d.gpu_source);
      gLockLbl = isManGpu ? (' / 锁定 ' + d.gpu_lock + ' MHz') : (' / 自动上限 ' + d.gpu_lock + ' MHz');
    } else {
      gLockLbl = ' / 自动';
    }
    document.getElementById('gpuMeterTxt').textContent = gCur + ' MHz' + gLockLbl;
    var gMax = d.gpu_ref || d.gpu_hw_max || 1300;
    document.getElementById('gpuMeterBar').style.width = Math.min(100, Math.max(2, Math.round((gCur / gMax) * 100))) + '%';
    drawSpark(d.temp_cpu, d.temp_batt);
    // 更新游戏温控诊断卡片
    var tsMap = { normal: ['正常', 'ok'], warn: ['预警', 'warn'], protect: ['保护', 'bad'], sensor_unknown: ['传感器未知', 'warn'] };
    var gsMap = { idle: ['未在游戏中', ''], normal: ['正常满血', 'ok'], steady: ['渐进稳帧', 'warn'], protect: ['热保护降档', 'bad'] };
    var stMap = { active: ['原厂运行正常', 'ok'], throttling: ['原厂限频中', 'warn'], unknown: ['未知', ''] };
    function setDg(id, pair) { var el = document.getElementById(id); if (!el) return; el.textContent = pair[0]; el.className = 'v ' + (pair[1] || ''); }
    setDg('dgTherm', tsMap[d.thermal_stage] || ['正常', 'ok']);
    setDg('dgGame', gsMap[d.game_stage] || ['未在游戏中', '']);
    setDg('dgSys', stMap[d.sys_thermal] || ['未知', '']);
    var trPair = ['稳定', 'ok'];
    if (tempHist.length >= 3) {
      var diffT = tempHist[tempHist.length - 1].c - tempHist[tempHist.length - 3].c;
      if (diffT >= 2) trPair = ['上升 (+' + diffT + '°C)', 'warn'];
      else if (diffT <= -2) trPair = ['下降 (' + diffT + '°C)', 'ok'];
    }
    setDg('dgTrend', trPair);
    statusBusy = false;
    if (statusPending && !opBusy) { statusPending = false; loadStatus(); }
  }).catch(function () {
    statusBusy = false;
    if (statusPending && !opBusy) { statusPending = false; loadStatus(); }
  });
}

function applyLocalProfileUI(p) {
  var locked = (p && p !== 'auto');
  lastActiveMode = p || 'auto';
  var tProf = document.getElementById('tileProf');
  var tSub = document.getElementById('tileModeSub');
  var lBadge = document.getElementById('lockBadge');
  var iSrc = document.getElementById('infoSource');
  var _uPs = (p === 'powersave' && window.__sgPsUltra === 1);
  if (tProf) tProf.textContent = locked ? (_uPs ? '极省' : profCn(p)) : '自动';
  if (tSub) tSub.textContent = locked ? ('已锁定 · ' + (_uPs ? '极致省电' : profCn(p))) : '场景自动识别';
  if (lBadge) lBadge.textContent = locked ? (_uPs ? '已锁定 · 极省' : '已锁定') : '自动';
  if (iSrc) iSrc.textContent = (locked ? ('已锁定 ' + (_uPs ? '极致省电' : profCn(p))) : '场景守护（自动）') + ' · 前台 ' + (lastFgPkg || '无');
  if (typeof window.__sgSyncPsTierUI === 'function') window.__sgSyncPsTierUI(p === 'powersave', window.__sgPsUltra === 1);
  if (typeof window.__sgSyncPerfThermUI === 'function') window.__sgSyncPerfThermUI(p === 'performance');
  ['auto', 'balanced', 'powersave', 'performance'].forEach(function (k) {
    var el = document.getElementById('p_' + k);
    if (el) el.classList.toggle('on', lastActiveMode === k);
  });
  Array.prototype.forEach.call(document.querySelectorAll('#profModalList .prof-opt'), function (el) {
    el.classList.toggle('on', el.dataset.prof === lastActiveMode);
  });
}
function setProfile(p) {
  if (guardModWrite()) return;
  if (opBusy) { toast('操作进行中，请稍候', 'warn'); return; }
  haptic('medium');
  opBusy = true;
  var prevMode = lastActiveMode;
  statusEpoch++;
  toastLoading('正在切换至 ' + profCn(p) + '…');
  exec(CTL + p, { timeout: 25000, priority: 'high', tag: 'profile' }).then(function (r) {
    opBusy = false;
    if (!execOk(r)) {
      toast('切换失败：' + execErrMsg(r), 'err');
    } else {
      var needRestoreTherm = (prevMode === 'performance' && p !== 'performance' && window.__sgPerfQuickThermActive && cfgMap && cfgMap.DEV_MODE === '1' && cfgMap.DEV_THERM_ENABLE === '1');
      applyLocalProfileUI(p);
      if (needRestoreTherm && typeof devWriteBatch === 'function') {
        window.__sgPerfQuickThermActive = false;
        window.__sgPerfQuickDangerPending = false;
        devWriteBatch({ DEV_THERM_ENABLE: '0' }, '已切换到 ' + profCn(p) + '，并自动还原原厂温控', {
          loadingMsg: '已切换到 ' + profCn(p) + '，正在还原原厂温控…'
        }).then(function () {
          if (typeof devSyncFromCfg === 'function') devSyncFromCfg();
          if (typeof window.__sgSyncPerfThermUI === 'function') window.__sgSyncPerfThermUI(false);
        });
      } else {
        toast('已切换到 ' + profCn(p), 'ok');
      }
    }
    loadStatus(true);
  }).catch(function (e) {
    opBusy = false;
    toast('切换失败：' + (e && e.message || e), 'err');
    loadStatus(true);
  });
}
document.getElementById('bRefresh').onclick = function () { haptic('light'); var b = this; b.classList.remove('spin'); void b.offsetWidth; b.classList.add('spin'); setTimeout(function(){b.classList.remove('spin');}, 600); switchTab(curTab); toast('已刷新'); };

/* 实时定时器（默认 3s 自动刷新，后台或非监控页自动暂停） */
/* live_ms 存量迁移：旧默认 2000 一次性迁到新默认 3000；其他值（用户手动改过）不覆盖；
   迁移标记防重复——迁移后用户再手动选回 2000 不会被再次改掉。 */
function migrateLiveMs() {
  var cur = pref('live_ms', '3000');
  if (pref('live_ms_migrated_3000', '0') !== '1') {
    if (String(cur) === '2000') { cur = '3000'; prefSet('live_ms', cur); }
    prefSet('live_ms_migrated_3000', '1');
  }
  return cur;
}
var liveTimer = null, appVisible = true, selIv = document.getElementById('liveInterval');
function setLiveIv(ms) {
  if (liveTimer) { clearInterval(liveTimer); liveTimer = null; }
  ms = parseInt(ms, 10) || 0;
  if (ms > 0 && bridgeOK) {
    liveTimer = setInterval(function () {
      if (appVisible && !document.hidden && !document.body.classList.contains('ob-locked') && (curTab === 'home' || curTab === 'debug')) {
        loadStatus();
      }
    }, ms);
  }
  selIv.value = String(ms);
  prefSet('live_ms', String(ms));
}
window.__hsVisible = function (vis) {
  appVisible = !!vis;
  if (appVisible && !document.body.classList.contains('ob-locked') && (curTab === 'home' || curTab === 'debug')) loadStatus();
};
document.addEventListener('visibilitychange', function () {
  if (document.hidden) {
    if (liveTimer) { clearInterval(liveTimer); liveTimer = null; }
  } else {
    setLiveIv(migrateLiveMs());
    if (!document.body.classList.contains('ob-locked') && (curTab === 'home' || curTab === 'debug')) loadStatus();
  }
});
selIv.onchange = function () { setLiveIv(this.value); };
setLiveIv(migrateLiveMs());

/* GPU 调试（方案 B：双开关层级折叠 + 修正 0 MHz 误匹配） */
var gpuSlider = document.getElementById('gpuSlider');
var gpuCtrlOn = true, gpuCapOn = false, gpuCapPending = false, gpuLockedMhz = 0, gpuAutoMhz = 0, gpuRefMaxMhz = 1300, gpuOppTable = [];
function gpuPctToMhz(pct) { if (gpuOppTable.length > 1) { var idx = Math.floor((pct * (gpuOppTable.length - 1) + 50) / 100); return gpuOppTable[Math.max(0, Math.min(gpuOppTable.length - 1, idx))]; } return Math.round(gpuRefMaxMhz * pct / 100); }
function paintGpuSlider(v) {
  var pct = parseInt(v, 10) || 55;
  document.getElementById('gpuVal').textContent = pct;
  gpuSlider.style.setProperty('--pct', ((pct - 10) / 90 * 100) + '%');
  var hint = document.getElementById('gpuMhzHint');
  if (hint) hint.textContent = (gpuOppTable.length > 1 ? '' : '约 ') + gpuPctToMhz(pct) + ' MHz · 按 OPP 档位取档';
}
gpuSlider.oninput = function () { paintGpuSlider(this.value); };
paintGpuSlider(55);

/* 均衡档 GPU 封顶（GPU_BALANCED_PCT，默认 70，0=不限）：组合预设改写后可在此改回。
 * 置灰口径与卡片一致：机型不兼容（cardGpuCtrl hw-unsupported，bridge 另行 disabled
 * 全部控件）或模块未接管 GPU（GPU_CTRL=0 已让位）时不可改；写入走 devWriteBatch，
 * 其 hw filter / caps 未就绪拦截对 GPU_BALANCED_PCT 同样生效。 */
var gpuBalSlider = document.getElementById('gpuBalSlider');
var gpuBalPending = false;
function gpuBalCfgVal() {
  var v = (typeof cfgMap !== 'undefined' && cfgMap) ? parseInt(cfgMap.GPU_BALANCED_PCT, 10) : NaN;
  return isNaN(v) ? 70 : Math.max(0, Math.min(100, v));
}
function paintGpuBalSlider(v) {
  var pct = Math.max(0, Math.min(100, parseInt(v, 10) || 0));
  var txt = pct === 0 ? '不限' : (pct + '%');
  var val = document.getElementById('gpuBalVal');
  var badge = document.getElementById('gpuBalBadge');
  if (val) val.textContent = txt;
  if (badge && !gpuBalPending) badge.textContent = (gpuBalCfgVal() === 0 ? '不限' : (gpuBalCfgVal() + '%'));
  if (gpuBalSlider) gpuBalSlider.style.setProperty('--pct', pct + '%');
  document.querySelectorAll('#gpuBalChips .gpu-chip').forEach(function (c) {
    c.classList.toggle('on', parseInt(c.getAttribute('data-pct'), 10) === pct);
  });
}
var _bGpuBalToggle = document.getElementById('bGpuBalToggle');
if (_bGpuBalToggle) {
  _bGpuBalToggle.onclick = function () {
    var wrap = document.getElementById('gpuBalWrap');
    if (!wrap || wrap.classList.contains('disabled')) return;
    haptic('light');
    var open = !wrap.classList.contains('open');
    wrap.classList.toggle('open', open);
    _bGpuBalToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    if (open && gpuBalSlider) {
      gpuBalSlider.value = gpuBalCfgVal();
      gpuBalPending = false;
      paintGpuBalSlider(gpuBalSlider.value);
    }
  };
}
document.querySelectorAll('#gpuBalChips .gpu-chip').forEach(function (chip) {
  chip.onclick = function () {
    if (!gpuBalSlider || gpuBalSlider.disabled) return;
    haptic('light');
    var p = parseInt(chip.getAttribute('data-pct'), 10) || 0;
    gpuBalSlider.value = p;
    gpuBalPending = p !== gpuBalCfgVal();
    paintGpuBalSlider(p);
  };
});
var _bGpuBalCancel = document.getElementById('bGpuBalCancel');
if (_bGpuBalCancel) {
  _bGpuBalCancel.onclick = function () {
    haptic('light');
    gpuBalPending = false;
    if (gpuBalSlider) {
      gpuBalSlider.value = gpuBalCfgVal();
      paintGpuBalSlider(gpuBalSlider.value);
    }
    var wrap = document.getElementById('gpuBalWrap');
    if (wrap) wrap.classList.remove('open');
    if (_bGpuBalToggle) _bGpuBalToggle.setAttribute('aria-expanded', 'false');
  };
}
function syncGpuBalUI() {
  var wrap = document.getElementById('gpuBalWrap');
  var btn = document.getElementById('bGpuBalApply');
  if (!gpuBalSlider || !wrap) return;
  var card = document.getElementById('cardGpuCtrl');
  var incompat = !!(card && card.classList.contains('hw-unsupported'));
  var dis = incompat || !gpuCtrlOn;
  wrap.classList.toggle('disabled', dis);
  wrap.setAttribute('aria-disabled', dis ? 'true' : 'false');
  gpuBalSlider.disabled = dis;
  if (btn && !btn._gpuBalSaving) btn.disabled = dis;
  /* 未保存的拖动不被状态刷新冲掉；其余情况回显 cfg 当前值 */
  if (!gpuBalPending) gpuBalSlider.value = gpuBalCfgVal();
  paintGpuBalSlider(gpuBalSlider.value);
}
if (gpuBalSlider) {
  gpuBalSlider.oninput = function () {
    gpuBalPending = (parseInt(this.value, 10) || 0) !== gpuBalCfgVal();
    paintGpuBalSlider(this.value);
  };
  paintGpuBalSlider(gpuBalSlider.value);
}
var _bGpuBalApply = document.getElementById('bGpuBalApply');
if (_bGpuBalApply) {
  _bGpuBalApply.onclick = function () {
    if (guardModWrite() || !gpuCtrlOn || !gpuBalSlider) return;
    var card = document.getElementById('cardGpuCtrl');
    if (card && card.classList.contains('hw-unsupported')) return;
    if (typeof devWriteBatch !== 'function') { toast('开发者写入通道未就绪，请稍候重试', 'err'); return; }
    var pct = Math.max(0, Math.min(100, parseInt(gpuBalSlider.value, 10) || 0));
    var btn = this;
    btn._gpuBalSaving = true;
    btn.disabled = true;
    devWriteBatch({ GPU_BALANCED_PCT: String(pct) },
      pct === 0 ? '已保存均衡档 GPU 不限并热重载' : ('已保存均衡档 GPU 封顶 ' + pct + '% 并热重载'),
      { reportSkipped: true }).then(function (ok) {
        btn._gpuBalSaving = false;
        if (ok) gpuBalPending = false;
        syncGpuBalUI();
      }).catch(function () {
        btn._gpuBalSaving = false;
        syncGpuBalUI();
      });
  };
}

function syncGpuCtrlUI(enabled) {
  if (enabled !== undefined) gpuCtrlOn = !!enabled;
  if (!gpuCtrlOn) { gpuCapOn = false; gpuCapPending = false; gpuLockedMhz = 0; gpuAutoMhz = 0; }
  var swCtrl = document.getElementById('swGpuCtrl');
  var swCap = document.getElementById('swGpuCap');
  var capRow = document.getElementById('gpuCapRow');
  var fold = document.getElementById('gpuFoldBox');
  var tip = document.getElementById('gpuYieldTip');
  var cur = document.getElementById('gpuCur');
  var _gpuCard = document.getElementById('cardGpuCtrl');
  var _gpuIncompat = !!(_gpuCard && _gpuCard.classList.contains('hw-unsupported'));
  if (_gpuIncompat) {
    if (swCtrl) { swCtrl.classList.remove('on'); swCtrl.setAttribute('aria-checked', 'false'); }
    if (swCap) { swCap.classList.remove('on'); swCap.setAttribute('aria-checked', 'false'); }
    if (capRow) capRow.classList.add('disabled');
    if (fold) fold.classList.remove('on');
    if (tip) tip.classList.remove('on');
    if (cur) cur.textContent = '不可用';
    syncGpuBalUI();
    return;
  }
  if (swCtrl) swCtrl.classList.toggle('on', gpuCtrlOn);
  if (swCap) swCap.classList.toggle('on', gpuCtrlOn && gpuCapOn);
  if (capRow) capRow.classList.toggle('disabled', !gpuCtrlOn);
  if (fold) fold.classList.toggle('on', gpuCtrlOn && gpuCapOn);
  if (tip) tip.classList.toggle('on', !gpuCtrlOn);
  if (cur) {
    if (!gpuCtrlOn) cur.textContent = '已让位';
    else if (gpuLockedMhz > 0) cur.textContent = '手动锁 ' + gpuLockedMhz + ' MHz';
    else if (gpuCapOn) cur.textContent = '待应用';
    else if (gpuAutoMhz > 0) cur.textContent = '自动 ' + gpuAutoMhz + ' MHz';
    else cur.textContent = '未锁定';
  }
  syncGpuBalUI();
}

(function bindGpuSwitches() {
  var swCtrl = document.getElementById('swGpuCtrl');
  if (swCtrl) {
    swCtrl.onclick = function () {
      if (guardModWrite()) return;
      haptic('light');
      if (gpuCtrlOn) {
        openActionConfirm({
          title: '关闭模块 GPU 接管？',
          desc: '关闭后模块切档时将不再写入任何 GPU 频率节点，并按归属释放已有锁定，可安全搭配「天玑 GPU 调速器」等第三方模块共存。',
          confirmText: '确认关闭',
          onConfirm: function () {
            toastLoading('正在关闭 GPU 接管，请稍候…'); exec(CTL + 'set GPU_CTRL 0 && ' + CTL + 'gpu restore').then(function (r) {
              if (!execOk(r)) { toast('关闭 GPU 接管失败：' + execErrMsg(r), 'err'); loadStatus(); return; }
              syncGpuCtrlUI(false);
              toast('已关闭模块 GPU 接管', 'ok');
              loadStatus();
            }).catch(function (e) { toast('关闭 GPU 接管失败：' + (e && e.message || e), 'err'); });
          }
        });
      } else {
        toastLoading('正在开启 GPU 接管，请稍候…'); exec(CTL + 'set GPU_CTRL 1').then(function (r) {
          if (!execOk(r)) { toast('开启 GPU 接管失败：' + execErrMsg(r), 'err'); return; }
          syncGpuCtrlUI(true);
          toast('已开启模块 GPU 接管', 'ok');
          gpuStatus();
          loadStatus();
        }).catch(function (e) { toast('开启 GPU 接管失败：' + (e && e.message || e), 'err'); });
      }
    };
  }
  var swCap = document.getElementById('swGpuCap');
  if (swCap) {
    swCap.onclick = function () {
      if (guardModWrite() || !gpuCtrlOn) return;
      haptic('light');
      if (gpuCapOn) {
        if (gpuLockedMhz > 0) {
          openActionConfirm({
            title: '关闭并解除 GPU 锁定？',
            desc: '将解除当前 ' + gpuLockedMhz + ' MHz 上限锁定，恢复为模块自动调度。',
            confirmText: '确认解除',
            onConfirm: function () {
              toastLoading('正在解除 GPU 锁定，请稍候…'); exec(CTL + 'gpu release').then(function (r) {
                if (!execOk(r)) { toast('解除 GPU 锁定未完成：' + execErrMsg(r), 'err'); gpuStatus(); loadStatus(); return; }
                gpuCapOn = false;
                gpuCapPending = false;
                gpuLockedMhz = 0;
                syncGpuCtrlUI();
                toast('已解除 GPU 锁定', 'ok');
                loadStatus();
              }).catch(function (e) { toast('解除 GPU 锁定失败：' + (e && e.message || e), 'err'); });
            }
          });
        } else {
          gpuCapOn = false;
          gpuCapPending = false;
          syncGpuCtrlUI();
        }
      } else {
        gpuCapOn = true;
        gpuCapPending = true;
        syncGpuCtrlUI();
      }
    };
  }
})();

function gpuStatus() {
  exec(CTL + 'gpu status').then(function (r) {
    var out = r.stdout || '';
    var ctrlM = out.match(/GPU_CTRL=(\d)/);
    if (ctrlM) gpuCtrlOn = (ctrlM[1] !== '0');
    var oppM = out.match(/可用频率\(MHz\)\s*:\s*([0-9 ]+)/);
    if (oppM) {
      var nums = oppM[1].trim().split(/\s+/).map(function (x) { return parseInt(x, 10) || 0; }).filter(Boolean);
      if (nums.length) {
        gpuOppTable = nums.slice().sort(function (a, b) { return a - b; });
        gpuRefMaxMhz = Math.max.apply(null, nums);
        paintGpuSlider(gpuSlider.value);
      }
    }
    var m = out.match(/^gpu_max=(\d+)/m);
    var srcM = out.match(/^source=(manual|auto)/m);
    var locked = m ? (parseInt(m[1], 10) || 0) : 0;
    var isManual = srcM ? (srcM[1] === 'manual') : false;
    if (gpuCtrlOn && locked > 0 && isManual) {
      gpuLockedMhz = locked;
      gpuAutoMhz = 0;
      gpuCapOn = true;
      gpuCapPending = false;
    } else {
      gpuLockedMhz = 0;
      gpuAutoMhz = (gpuCtrlOn && locked > 0) ? locked : 0;
      // 用户刚拨开「临时手动封顶」尚未提交时，状态刷新不覆盖开关状态
      if (!gpuCapPending) gpuCapOn = false;
    }
    syncGpuCtrlUI();
  });
}

document.getElementById('bGpuApply').onclick = function () {
  if (guardModWrite() || !gpuCtrlOn) return;
  var pct = parseInt(gpuSlider.value, 10) || 55;
  var estMhz = gpuPctToMhz(pct);
  openActionConfirm({
    title: '锁定 GPU 上限至 ' + pct + '%？',
    desc: '将把 ' + (window._sgGpuName || 'GPU') + ' 最高频率限制在 ' + estMhz + ' MHz（按 OPP 档位百分比取档，与模块一致），用于控温降功耗。关闭上方「临时手动封顶」开关即可随时解除。',
    confirmText: '确认锁定',
    onConfirm: function () {
      toastLoading('正在锁定 GPU 上限，请稍候…'); exec(CTL + 'gpu pct ' + pct).then(function (r) {
        if (!execOk(r)) { gpuCapPending = false; toast('GPU 锁定失败：' + execErrMsg(r), 'err'); gpuStatus(); return; }
        gpuCapPending = false;
        toast('已锁定 GPU 上限至 ' + pct + '%', 'ok');
        gpuStatus();
        loadStatus();
      }).catch(function (e) { gpuCapPending = false; toast('GPU 锁定失败：' + (e && e.message || e), 'err'); gpuStatus(); });
    }
  });
};

/* 分应用 */
var cachedAppRuleLines = [];
var appNameMap = {
  'com.tencent.tmgp.codev': '无畏契约：源能行动',
  'com.tencent.KiHan': '火影忍者',
  'dev.idroid.panel': 'iDroid Panel',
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
  'com.miHoYo.Yuanshen': '原神',
  'com.miHoYo.hkrpg': '崩坏：星穹铁道',
  'com.miHoYo.Nap': '绝区零',
  'com.kurogame.mingchao': '鸣潮',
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
  'com.riotgames.league.wildrift': 'Wild Rift',
  'com.tencent.mm': '微信',
  'com.tencent.mobileqq': 'QQ',
  'tv.danmaku.bili': '哔哩哔哩',
  'com.ss.android.ugc.aweme': '抖音'
};
var _appNameResolved = {};
(function _loadCachedAppNames() {
  try {
    var raw = localStorage.getItem('hs_app_names_v1');
    if (raw) {
      var obj = JSON.parse(raw);
      if (obj && typeof obj === 'object') {
        Object.keys(obj).forEach(function (k) {
          if (obj[k] && typeof obj[k] === 'string' && obj[k] !== k) appNameMap[k] = obj[k];
        });
      }
    }
  } catch (e) {}
})();
function saveAppNameCache() {
  try { localStorage.setItem('hs_app_names_v1', JSON.stringify(appNameMap)); } catch (e) {}
}
function getAppDisplayTitle(pkg) {
  var lbl = appNameMap[pkg] || (typeof KNOWN_GAMES === 'object' && KNOWN_GAMES[pkg]) || '';
  if (lbl && lbl !== pkg) return lbl;
  var segs = String(pkg || '').split('.').filter(Boolean);
  if (segs.length >= 2) {
    var tail = segs[segs.length - 1];
    if (tail.length <= 3 && segs.length >= 3) tail = segs[segs.length - 2] + '.' + tail;
    return tail.charAt(0).toUpperCase() + tail.slice(1);
  }
  return pkg;
}
function resolveRuleAppNames(pkgs) {
  if (!pkgs || !pkgs.length) return;
  if (!bridge || typeof bridge.resolveAppLabels !== 'function') return;
  var todo = pkgs.filter(function (p) { return p && !_appNameResolved[p]; });
  if (!todo.length) return;
  todo.forEach(function (p) { _appNameResolved[p] = true; });
  var cb = '_hs_lbls_' + Math.random().toString(36).slice(2);
  window[cb] = function (jsonStr) {
    try { delete window[cb]; } catch (e) {}
    try {
      var map = typeof jsonStr === 'string' ? JSON.parse(jsonStr) : jsonStr;
      if (map && typeof map === 'object') {
        var changed = false;
        Object.keys(map).forEach(function (k) {
          if (map[k] && map[k] !== k && appNameMap[k] !== map[k]) {
            appNameMap[k] = map[k];
            changed = true;
          }
        });
        if (changed) {
          saveAppNameCache();
          renderAppRuleList();
        }
      }
    } catch (e) {}
  };
  try { bridge.resolveAppLabels(JSON.stringify(todo), cb); } catch (e) {}
}
var ruleEditState = { pkg: '', name: '', mode: 'performance', hz: 'auto', isEdit: false };

function syncRuleEditUI() {
  Array.prototype.forEach.call(document.querySelectorAll('#reModeGroup [data-remode]'), function (b) {
    b.classList.toggle('on', b.dataset.remode === ruleEditState.mode);
  });
  Array.prototype.forEach.call(document.querySelectorAll('#reHzGroup [data-rehz]'), function (b) {
    b.classList.toggle('on', b.dataset.rehz === ruleEditState.hz);
  });
}

function openAppRuleEditor(pkg, appName) {
  if (guardModWrite()) return;
  pkg = (pkg || '').trim();
  if (!isValidPkg(pkg)) { toast('包名无效'); return; }
  var raw = existingAppRules[pkg] || '';
  var isEdit = !!raw;
  var parts = raw ? raw.split(':') : [];
  var mode = (parts[0] === 'performance' || parts[0] === 'balanced' || parts[0] === 'powersave') ? parts[0] : 'performance';
  var hz = (parts.length > 1 && parts[1] !== '') ? parts[1] : 'auto';
  var label = appName || appNameMap[pkg] || '';
  if (label && label !== pkg) appNameMap[pkg] = label;

  ruleEditState = { pkg: pkg, name: label, mode: mode, hz: hz, isEdit: isEdit };
  document.getElementById('reTitle').textContent = isEdit ? '编辑应用策略' : '配置应用策略';
  var dispLabel = (label && label !== pkg) ? label : getAppDisplayTitle(pkg);
  document.getElementById('reAppName').textContent = dispLabel;
  document.getElementById('reAppPkg').textContent = pkg;

  var leftBtn = document.getElementById('bReLeft');
  var saveBtn = document.getElementById('bReSave');
  if (isEdit) {
    leftBtn.textContent = '移除规则';
    leftBtn.className = 'btn danger';
    saveBtn.textContent = '保存修改';
  } else {
    leftBtn.textContent = '取消';
    leftBtn.className = 'btn';
    saveBtn.textContent = '保存规则';
  }
  syncRuleEditUI();
  haptic('light');
  document.getElementById('appRuleEditMask').classList.add('on');
}

(function initRuleEditorEvents() {
  Array.prototype.forEach.call(document.querySelectorAll('#reModeGroup [data-remode]'), function (b) {
    b.onclick = function () {
      haptic('light');
      ruleEditState.mode = b.dataset.remode;
      syncRuleEditUI();
    };
  });
  Array.prototype.forEach.call(document.querySelectorAll('#reHzGroup [data-rehz]'), function (b) {
    b.onclick = function () {
      haptic('light');
      ruleEditState.hz = b.dataset.rehz;
      syncRuleEditUI();
    };
  });
  function closeEditor() {
    document.getElementById('appRuleEditMask').classList.remove('on');
  }
  document.getElementById('bReClose').onclick = closeEditor;
  document.getElementById('appRuleEditMask').onclick = function (e) {
    if (e.target === this) closeEditor();
  };
  document.getElementById('bReLeft').onclick = function () {
    if (!ruleEditState.isEdit) {
      closeEditor();
      return;
    }
    var targetPkg = ruleEditState.pkg;
    var targetName = ruleEditState.name || '';
    var targetLabel = targetName ? (targetName + ' (' + targetPkg + ')') : targetPkg;
    closeEditor();
    openActionConfirm({
      title: '确认移除分应用策略？',
      desc: '将移除 ' + targetLabel + ' 的独立档位与刷新率规则，之后该应用将跟随全局调度策略。',
      confirmText: '确认移除',
      danger: true,
      onConfirm: function () {
        toastLoading('正在移除分应用规则，请稍候…'); exec(CTL + 'apps del ' + targetPkg).then(function (r) { if (!execOk(r)) { toast('移除规则失败：' + execErrMsg(r), 'err'); return; } toast('已移除 ' + (targetName || targetPkg), 'ok'); loadApps(); }).catch(function (e) { toast('移除规则失败：' + (e && e.message || e), 'err'); });
      }
    });
  };
  document.getElementById('bReSave').onclick = function () {
    if (guardModWrite()) return;
    haptic('medium');
    closeEditor();
    addApp(ruleEditState.pkg, ruleEditState.mode, ruleEditState.hz);
  };
})();

function renderAppRuleList() {
  var box = document.getElementById('appRuleList');
  var wrap = document.getElementById('appRuleSearchWrap');
  var inp = document.getElementById('inAppRuleFilter');
  var cntEl = document.getElementById('appRuleCount');
  if (cntEl) cntEl.textContent = cachedAppRuleLines.length + ' 条规则';
  if (wrap) wrap.classList.toggle('on', cachedAppRuleLines.length > 5);
  var q = (inp && inp.value) ? inp.value.trim().toLowerCase() : '';
  var ls = q ? cachedAppRuleLines.filter(function (l) {
    var i = l.indexOf('='), pkg = l.slice(0, i).trim();
    var nm = (appNameMap[pkg] || '').toLowerCase();
    return l.toLowerCase().indexOf(q) >= 0 || nm.indexOf(q) >= 0;
  }) : cachedAppRuleLines;
  if (!cachedAppRuleLines.length) {
    box.innerHTML = '<div style="font-size:12px;color:var(--sub);padding:6px 0">暂无自定义规则，点击上方「+ 添加应用」或「扫描游戏」配置</div>';
    return;
  }
  if (!ls.length) {
    box.innerHTML = '<div style="font-size:12px;color:var(--sub);padding:6px 0">未匹配到包含「' + escHtml(q) + '」的规则</div>';
    return;
  }
  var mText = { performance: '性能', balanced: '均衡', powersave: '省电' };
  box.innerHTML = ls.map(function (l) {
    var i = l.indexOf('='), pkg = l.slice(0, i).trim(), raw = l.slice(i + 1).trim();
    var parts = raw.split(':'), mode = parts[0], hz = parts.length > 1 ? parts[1] : '';
    var hzTag = hz ? ('<span class="tag-pill hz">' + escHtml(hz === '0' ? '不锁' : (hz + 'Hz')) + '</span>') : '';
    var label = getAppDisplayTitle(pkg);
    var infoHtml = '<div class="app-name">' + escHtml(label) + '</div><div class="app-sub">' + escHtml(pkg) + '</div>';
    return '<div class="app-item" data-edit="' + escHtml(pkg) + '" title="点击编辑规则">' +
           '<div class="app-info">' + infoHtml + '</div>' +
           '<div class="app-meta">' + hzTag +
           '<span class="tag-pill ' + escHtml(mode) + '">' + escHtml(mText[mode] || mode) + '</span>' +
           '<span class="app-chev">›</span></div></div>';
  }).join('');
  Array.prototype.forEach.call(box.querySelectorAll('[data-edit]'), function (row) {
    row.onclick = function () {
      var targetPkg = row.dataset.edit;
      openAppRuleEditor(targetPkg, appNameMap[targetPkg] || '');
    };
  });
}
(function () {
  var inp = document.getElementById('inAppRuleFilter');
  if (inp) inp.addEventListener('input', renderAppRuleList);
})();
function loadApps() {
  exec(CTL + 'apps list').then(function (r) {
    cachedAppRuleLines = lines(r.stdout).filter(function (l) { return l.indexOf('=') > 0; });
    existingAppRules = {};
    cachedAppRuleLines.forEach(function (l) {
      var idx = l.indexOf('=');
      if (idx > 0) existingAppRules[l.slice(0, idx).trim()] = l.slice(idx + 1).trim();
    });
    renderAppRuleList();
    resolveRuleAppNames(Object.keys(existingAppRules));
  });
}
function addApp(pkg, mode, hz) {
  pkg = (pkg || '').trim();
  if (!isValidPkg(pkg)) { toast('包名无效'); return; }
  var hzVal = (hz !== undefined && hz !== null) ? String(hz) : 'auto';
  var cmd = CTL + 'apps set ' + pkg + ' ' + mode + (hzVal && hzVal !== 'auto' ? (' ' + hzVal) : '');
  toastLoading('正在保存分应用规则，请稍候…'); exec(cmd).then(function (r) { if (!execOk(r)) { toast('保存规则失败：' + execErrMsg(r), 'err'); return; } toast('已保存 ' + (appNameMap[pkg] || pkg), 'ok'); loadApps(); }).catch(function (e) { toast('保存规则失败：' + (e && e.message || e), 'err'); });
}
var installedAppsCache = [], pickerShowSys = false;
function fetchSystemApps() {
  var listEl = document.getElementById('pickerList');
  var hintEl = document.getElementById('pickerHint');
  listEl.innerHTML = '<div style="padding:24px;text-align:center;color:var(--sub);font-size:13px">正在向系统请求应用列表权限并加载…</div>';
  hintEl.textContent = '';

  function onAppsLoaded(res) {
    if (typeof res === 'string') {
      try { res = JSON.parse(res); } catch (e) { res = { ok: false, apps: [] }; }
    }
    var apps = (res && res.apps) || [];
    if (res && res.denied && apps.length <= 2) {
      hintEl.textContent = '系统「读取应用列表」权限未授权，已尝试回退 Root 读取用户应用。';
      exec('pm list packages -3 2>/dev/null | sed "s/^package://"', { timeout: 8000 }).then(function (r) {
        installedAppsCache = lines(r.stdout).filter(Boolean).sort().map(function (pkg) {
          return { name: pkg.split('.').pop(), pkg: pkg, sys: false };
        });
        renderPickerList();
      }).catch(function () {
        installedAppsCache = apps;
        renderPickerList();
      });
      return;
    }
    installedAppsCache = apps;
    apps.forEach(function (it) { if (it && it.pkg && it.name && it.name !== it.pkg) appNameMap[it.pkg] = it.name; });
    saveAppNameCache();
    hintEl.textContent = '共读取到 ' + apps.length + ' 个应用，点击选择后配置档位与刷新率';
    renderPickerList();
    renderAppRuleList();
  }

  if (bridge && typeof bridge.listApps === 'function') {
    var cb = '_hs_apps_' + Math.random().toString(36).slice(2);
    window[cb] = function (jsonStr) {
      try { delete window[cb]; } catch (e) {}
      onAppsLoaded(jsonStr);
    };
    try {
      bridge.listApps(pickerShowSys, cb);
    } catch (e) {
      onAppsLoaded({ ok: false, apps: [] });
    }
  } else if (bridgeOK) {
    var pmCmd = pickerShowSys ? 'pm list packages 2>/dev/null' : 'pm list packages -3 2>/dev/null';
    exec(pmCmd + ' | sed "s/^package://"', { timeout: 8000 }).then(function (r) {
      var arr = lines(r.stdout).filter(Boolean).sort().map(function (pkg) {
        return { name: pkg.split('.').pop(), pkg: pkg, sys: false };
      });
      onAppsLoaded({ ok: true, apps: arr });
    }).catch(function () { onAppsLoaded({ ok: false, apps: [] }); });
  } else {
    onAppsLoaded({ ok: false, apps: [] });
  }
}

function renderPickerList() {
  var rawQ = (document.getElementById('inAppSearch').value || '').trim();
  var q = rawQ.toLowerCase();
  var box = document.getElementById('pickerList');
  var filtered = installedAppsCache.filter(function (it) {
    if (!pickerShowSys && it.sys) return false;
    if (!q) return true;
    return (it.name || '').toLowerCase().indexOf(q) >= 0 || (it.pkg || '').toLowerCase().indexOf(q) >= 0;
  });
  var htmlRows = '';
  if (rawQ && rawQ.indexOf('.') > 0 && isValidPkg(rawQ) && !filtered.some(function (it) { return it.pkg === rawQ; })) {
    htmlRows += '<div class="picker-row" data-pkg="' + escHtml(rawQ) + '">' +
                '<div class="tx"><b>手动添加包名</b><span>' + escHtml(rawQ) + '</span></div>' +
                '<span class="tag-pill balanced">添加</span></div>';
  }
  htmlRows += filtered.slice(0, 200).map(function (it) {
    var hasR = !!existingAppRules[it.pkg];
    var pillCls = hasR ? 'tag-pill powersave' : 'tag-pill balanced';
    var pillTxt = hasR ? '已配置' : '选择';
    return '<div class="picker-row" data-pkg="' + escHtml(it.pkg) + '" data-name="' + escHtml(it.name || '') + '">' +
           '<div class="tx"><b>' + escHtml(it.name || it.pkg) + '</b><span>' + escHtml(it.pkg) + '</span></div>' +
           '<span class="' + pillCls + '">' + pillTxt + '</span></div>';
  }).join('');
  if (!htmlRows) {
    box.innerHTML = '<div style="padding:24px;text-align:center;color:var(--sub);font-size:13px">未找到匹配应用，可直接输入完整包名添加</div>';
    return;
  }
  box.innerHTML = htmlRows;
  Array.prototype.forEach.call(box.querySelectorAll('.picker-row'), function (row) {
    row.onclick = function () {
      var pkg = row.dataset.pkg;
      var nm = row.dataset.name || '';
      document.getElementById('appPickerMask').classList.remove('on');
      openAppRuleEditor(pkg, nm);
    };
  });
}

document.getElementById('bPickApp').onclick = function () { if (guardModWrite()) return;
  document.getElementById('appPickerMask').classList.add('on');
  document.getElementById('inAppSearch').value = '';
  fetchSystemApps();
};
document.getElementById('bPickerClose').onclick = function () {
  document.getElementById('appPickerMask').classList.remove('on');
};
document.getElementById('appPickerMask').onclick = function (e) {
  if (e.target === this) this.classList.remove('on');
};
document.getElementById('inAppSearch').addEventListener('input', renderPickerList);
document.getElementById('bToggleSysApps').onclick = function () {
  pickerShowSys = !pickerShowSys;
  this.textContent = pickerShowSys ? '含系统' : '仅用户';
  fetchSystemApps();
};

function renderDoctorSummary(text, ok) {
  var box = document.getElementById('docSumBox');
  var chips = document.getElementById('docSumChips');
  var meta = document.getElementById('docSumMeta');
  if (!box || !chips || !text) return;
  var timedOut = /command timeout|timed out/i.test(text);
  var complete = ok !== false && !timedOut && text.indexOf('自检结束') >= 0;
  if (!complete) {
    chips.innerHTML = '<span class="dchip bad">⚠ ' + (timedOut ? '自检执行超时' : '自检输出不完整或执行失败') + '</span>';
    meta.textContent = timedOut ? '执行超时' : '自检未完成';
    box.classList.add('on');
    return;
  }
  var okNodes = (text.match(/\[OK r\+w\]|\[INFO exists\+r\+w/g) || []).length;
  var warns = (text.match(/\[WARN[^\]]*\]/g) || []);
  var hasDrift = text.indexOf('状态漂移') >= 0 || text.indexOf('不一致') >= 0;
  var hasTxLeft = text.indexOf('发现事务备份') >= 0;
  var hasConf = text.indexOf('冲突风险') >= 0;
  var ch = '';
  if (okNodes > 0) ch += '<span class="dchip ok">✓ 关键节点 ' + okNodes + ' 项可写</span>';
  ch += hasDrift ? '<span class="dchip warn">! 回读状态有漂移</span>' : '<span class="dchip ok">✓ 配置与回读一致</span>';
  ch += hasConf ? '<span class="dchip bad">⚠ 发现疑似冲突模块</span>' : '<span class="dchip ok">✓ 无冲突调度模块</span>';
  ch += hasTxLeft ? '<span class="dchip warn">! 存在遗留事务备份</span>' : '<span class="dchip ok">✓ 无事务残留</span>';
  chips.innerHTML = ch;
  meta.textContent = warns.length ? (warns.length + ' 项需留意') : '全部健康';
  box.classList.add('on');
}
document.getElementById('bDoctor').onclick = function () {
  haptic('light');
  document.getElementById('outDebug').textContent = '自检中…';
  toastLoading('正在运行内核自检，请稍候…');
  exec(CTL + 'doctor', { timeout: 25000 }).then(function (r) {
    var out = r.stdout || r.stderr || '无输出';
    var ok = execOk(r) && !/command timeout|timed out/i.test(out) && out.indexOf('自检结束') >= 0;
    document.getElementById('outDebug').textContent = out;
    renderDoctorSummary(out, ok);
    toast(ok ? '内核自检已完成' : '自检超时或未完成', ok ? 'ok' : 'err');
  }).catch(function (e) { toast('自检失败：' + (e && e.message || e), 'err'); });
};
document.getElementById('bReload').onclick = function () {
  if (guardModWrite()) return;
  haptic('light');
  openActionConfirm({
    title: '确认重载配置并重启守护？',
    desc: '将重新加载 config.cfg 并重启 scened 场景守护进程，当前前台调度策略会在 1~2 秒内重新接管。',
    confirmText: '确认重载',
    danger: false,
    onConfirm: function () {
      haptic('medium');
      toastLoading('正在重载配置并重启守护，请稍候…');
      exec(CTL + 'reload', { timeout: 20000 }).then(function (r) {
        if (!execOk(r)) { toast('重载失败：' + execErrMsg(r, '守护重载失败'), 'err'); return; }
        toast('已重载守护进程', 'ok');
        document.getElementById('outDebug').textContent = r.stdout || '已重载';
        loadStatus();
      }).catch(function (e) { toast('重载失败：' + (e && e.message || e), 'err'); });
    }
  });
};

(function bindHeroTilt() {
  var card = document.getElementById('heroTile');
  if (!card) return;
  function move(x, y) {
    if (document.documentElement.dataset.motion === 'off') return;
    var r = card.getBoundingClientRect();
    var px = (x - r.left) / r.width, py = (y - r.top) / r.height;
    card.classList.add('tilting');
    card.style.setProperty('--mx', (px * 100).toFixed(1) + '%');
    card.style.setProperty('--my', (py * 100).toFixed(1) + '%');
    card.style.transform = 'perspective(850px) rotateX(' + ((0.5 - py) * 5.5).toFixed(2) + 'deg) rotateY(' + ((px - 0.5) * 6.5).toFixed(2) + 'deg)';
  }
  function reset() { card.classList.remove('tilting'); card.style.transform = ''; }
  card.addEventListener('pointermove', function (e) { move(e.clientX, e.clientY); });
  card.addEventListener('pointerleave', reset);
  card.addEventListener('pointerup', reset);
})();

/* 日志 */
var logKind = 'module';
Array.prototype.forEach.call(document.querySelectorAll('#logSeg button'), function (b) {
  b.onclick = function () {
    Array.prototype.forEach.call(document.querySelectorAll('#logSeg button'), function (x) { x.classList.remove('on'); });
    b.classList.add('on');
    logKind = b.dataset.log;
    loadLog();
  };
});
var logFilterMode = 'all';
var rawLogContent = '';
function renderRichLogView() {
  var rich = document.getElementById('logRichView');
  var plain = document.getElementById('logView');
  var cnt = document.getElementById('logCountTxt');
  var fab = document.getElementById('bLogBottom');
  if (plain) plain.textContent = rawLogContent;
  var arr = rawLogContent ? rawLogContent.split(/\r?\n/).filter(Boolean) : [];
  var isYieldLine = function (line) {
    return /\[yield\]|原厂优先\(正常\)|(?:CPU|GPU|PPM|A720 地板|放宽) ?让位:(?!.*不可写)/.test(line);
  };
  var filtered = arr.filter(function (line) {
    if (logFilterMode === 'all') return true;
    if (isYieldLine(line)) return false;
    return /\[warn\]|\[WARN|\[guard\]|\[CMD_DENY\]|\[CB_DENY\]|\[ORIGIN_DENY\]|ERROR/i.test(line);
  });
  if (cnt) cnt.textContent = '共 ' + filtered.length + ' 条' + (logFilterMode === 'warn' ? '告警' : '');
  if (!rich) return;
  var _logSig = logKind + '|' + logFilterMode + '|' + rawLogContent;
  if (rich._lastSig === _logSig) return;
  rich._lastSig = _logSig;
  if (!filtered.length) {
    var emptyMsg = logKind === 'audit'
      ? '暂无 Root Bridge 审计记录'
      : (logFilterMode === 'warn'
        ? '当前无异常告警，调度运行正常'
        : '暂无匹配的日志记录（需在设置开启「记录运行日志」）');
    rich.innerHTML = '<div class="log-empty">' + emptyMsg + '</div>';
    if (fab) fab.classList.remove('on');
    return;
  }
  var _frag = document.createDocumentFragment();
  rich.innerHTML = '';
  filtered.forEach(function (line) {
    var div = document.createElement('div');
    var cls = 'log-line lv-ok';
    if (/\[CMD_DENY\]|\[CB_DENY\]|\[ORIGIN_DENY\]|ERROR/i.test(line)) cls = 'log-line lv-err';
    else if (isYieldLine(line)) cls = 'log-line lv-ok';
    else if (/\[warn\]|\[WARN|\[guard\]/i.test(line)) cls = 'log-line lv-warn';
    div.className = cls;
    div.textContent = line;
    _frag.appendChild(div);
  });
  rich.appendChild(_frag);
  rich.scrollTop = rich.scrollHeight;
  if (fab) fab.classList.remove('on');
}
function loadLog() {
  if (logKind === 'audit') {
    var out = '';
    try {
      if (window.ksu && typeof window.ksu.getAuditLog === 'function') out = window.ksu.getAuditLog() || '';
    } catch (e) {}
    rawLogContent = out;
    renderRichLogView();
    return;
  }
  exec(CTL + 'log ' + logKind).then(function (r) {
    rawLogContent = (r && r.stdout) ? r.stdout : '';
    renderRichLogView();
  });
}
(function bindLogUiExtras() {
  document.querySelectorAll('#logFilterBar button').forEach(function (b) {
    b.onclick = function () {
      haptic('light');
      document.querySelectorAll('#logFilterBar button').forEach(function (x) { x.classList.remove('on'); });
      b.classList.add('on');
      logFilterMode = b.getAttribute('data-lf') || 'all';
      renderRichLogView();
    };
  });
  var rich = document.getElementById('logRichView');
  var fab = document.getElementById('bLogBottom');
  if (rich && fab) {
    rich.addEventListener('scroll', function () {
      var away = (rich.scrollHeight - rich.scrollTop - rich.clientHeight) > 48;
      fab.classList.toggle('on', away);
    });
    fab.onclick = function () { rich.scrollTop = rich.scrollHeight; fab.classList.remove('on'); };
  }
})();
document.getElementById('bLogRefresh').onclick = function () { haptic('light'); loadLog(); };
document.getElementById('bLogClear').onclick = function () { rawLogContent = ''; renderRichLogView(); };
function sanitizeDiagText(raw) {
  var s = String(raw || '');
  s = s.replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[EMAIL_REDACTED]');
  s = s.replace(/\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b/g, '[MAC_REDACTED]');
  s = s.replace(/\b(?!127\.0\.0\.1\b)(?!0\.0\.0\.0\b)(?:\d{1,3}\.){3}\d{1,3}\b/g, '[IP_REDACTED]');
  s = s.replace(/(imei|imsi|serialno|ro\.serialno|token|cookie|authorization)([\s:=]+)[^\s\r\n,;]+/gi, '$1$2[REDACTED]');
  s = s.replace(/\b\d{15,17}\b/g, '[ID_REDACTED]');
  return s;
}
document.getElementById('bLogCopy').onclick = function () {
  haptic('light');
  var raw = document.getElementById('logView').textContent || '';
  copyToClipboard(sanitizeDiagText(raw), '已脱敏复制日志（分享前请确认隐私）');
};
document.getElementById('bLogSave').onclick = function () {
  var btn = this;
  if (btn.disabled) return;
  if (!bridgeOK) { toast('无 Root 执行权限，无法导出诊断包', 'err'); return; }
  haptic('light');
  var origTxt = btn.textContent || '导出诊断包';
  btn.disabled = true;
  btn.textContent = '导出中…';
  toastLoading('正在导出诊断包，请稍候…');
  exec(CTL + 'dumplog', { timeout: 30000 }).then(function (r) {
    btn.disabled = false;
    btn.textContent = origTxt;
    var rc = r ? (r.errno !== undefined ? Number(r.errno) : (r.code !== undefined ? Number(r.code) : 0)) : -1;
    if (rc !== 0) {
      toast('导出诊断包失败：' + (((r && (r.stderr || r.stdout)) || '命令执行异常').trim()), 'err');
      return;
    }
    toast('已导出诊断包，分享前请确认已隐藏个人隐私', 'ok');
    document.getElementById('logView').textContent = sanitizeDiagText((r && r.stdout) || '');
  }).catch(function (e) {
    btn.disabled = false;
    btn.textContent = origTxt;
    toast('导出诊断包失败：' + (e && e.message ? e.message : String(e)), 'err');
  });
};

/* 设置 */
var cfgMap = {}, cfgSnap = {};
function swSet(id, on) { var el = document.getElementById(id); if (!el) return; if (el.closest && el.closest('.hw-unsupported')) { if (on) el.setAttribute('data-hw-was-on', '1'); else el.removeAttribute('data-hw-was-on'); el.classList.remove('on'); el.setAttribute('aria-checked', 'false'); return; } el.classList.toggle('on', !!on); }
function isElHwUnsupported(id) { var el = document.getElementById(id); return !!(el && el.closest && el.closest('.hw-unsupported')); }
function swGet(id) { var el = document.getElementById(id); if (!el) return 0; if (el.closest && el.closest('.hw-unsupported')) return el.getAttribute('data-hw-was-on') === '1' ? 1 : 0; return el.classList.contains('on') ? 1 : 0; }
function hhmmShow(v) { v = ('0000' + String(v || '')).slice(-4); return v.slice(0, 2) + ':' + v.slice(2); }
function hhmmPack(v) { return ('0000' + String(v || '').replace(':', '')).slice(-4); }
function formValues() {
  return {
    NIGHT_ENABLE: String(swGet('swNight')),
    NIGHT_START: hhmmPack(document.getElementById('tNightStart').value) || '2330',
    NIGHT_END: hhmmPack(document.getElementById('tNightEnd').value) || '0700',
    LOW_BATTERY: (function () { var v = parseInt(document.getElementById('nLowBatt').value, 10); if (isNaN(v)) return '20'; if (v <= 0) return '0'; return String(Math.min(50, Math.max(5, v))); })(),
    SCREEN_OFF_POWERSAVE: window.__sgScreenOffTier === 'off' ? '0' : '1',
    SCREEN_OFF_DEEP: window.__sgScreenOffTier === 'deep' ? '1' : '0',
    SCREEN_OFF_DEEP_CHG: String(swGet('swDeepChg')),
    GAME_BOOST: String(swGet('swGame')),
    GAME_SF_LOCK: (parseInt(document.getElementById('selSfLock').value, 10) > 0 ? '1' : '0'),
    PERF_LOCK_HZ: String(parseInt(document.getElementById('selSfLock').value, 10) || 0),
    REFRESH_LOCK_SCOPE: (document.getElementById('selSfScope') && document.getElementById('selSfScope').value === 'global') ? 'global' : 'game',
    MTK_GAME_TUNE: String(swGet('swMtkTune')),
    QCOM_GPU_TUNE: String(swGet('swQcomGpuTune')),
    GAME_STICKY_S: String(Math.min(600, Math.max(0, parseInt(document.getElementById('nSticky').value, 10) || 0))),
    CHARGE_PROFILE: document.getElementById('selCharge').value,
    CHG_THERMAL_C: String(Math.min(55, Math.max(0, parseInt(document.getElementById('nChgTherm').value, 10) || 0))),
    LOG_ENABLE: String(swGet('swLog'))
  };
}
/* 保存联动子键：父键当前表单值无条件同步到子键（不看父键是否在 diff 里，防子键漂移） */
function linkedChildPairs(now) {
  var pairs = [];
  ['AUTO_GPU_GAME', 'AUTO_BURST_BOOST', 'AUTO_SCENE_SENSE'].forEach(function (ck) {
    pairs.push(ck + '=' + now.GAME_BOOST);
  });
  if (now.GAME_BOOST === '0') {
    pairs.push('AUTO_IDLE_DOWN=0');
  }
  pairs.push('NIGHT_SMART_ACTIVE=' + now.NIGHT_ENABLE);
  return pairs;
}
function linkedChildDrift(now) {
  if (cfgMap.GAME_BOOST === undefined && cfgMap.NIGHT_ENABLE === undefined) return false;
  return linkedChildPairs(now).some(function (p) {
    var i = p.indexOf('=');
    return String(cfgMap[p.slice(0, i)] === undefined ? '' : cfgMap[p.slice(0, i)]) !== p.slice(i + 1);
  });
}
/* 跨页保存保留未保存编辑：同步 cfg 前捕获设置页 dirty（相对 cfgSnap），
 * 同步并重建 cfgSnap 后回填，dev 保存/刷新不再静默冲掉设置页编辑。 */
function captureSettingsDirty() {
  if (!Object.keys(cfgSnap).length) return null;
  var keys = diffKeys();
  if (!keys.length) return null;
  return { keys: keys, values: formValues() };
}
function restoreSettingsDirty(cap) {
  if (!cap) return;
  var v = cap.values;
  cap.keys.forEach(function (k) {
    if (k === 'NIGHT_ENABLE') swSet('swNight', v[k] === '1');
    else if (k === 'NIGHT_START') document.getElementById('tNightStart').value = hhmmShow(v[k]);
    else if (k === 'NIGHT_END') document.getElementById('tNightEnd').value = hhmmShow(v[k]);
    else if (k === 'LOW_BATTERY') document.getElementById('nLowBatt').value = v[k];
    else if (k === 'GAME_BOOST') swSet('swGame', v[k] === '1');
    else if (k === 'REFRESH_LOCK_SCOPE') { var sc = document.getElementById('selSfScope'); if (sc) sc.value = v[k]; }
    else if (k === 'MTK_GAME_TUNE') swSet('swMtkTune', v[k] === '1');
    else if (k === 'QCOM_GPU_TUNE') swSet('swQcomGpuTune', v[k] === '1');
    else if (k === 'GAME_STICKY_S') document.getElementById('nSticky').value = v[k];
    else if (k === 'CHARGE_PROFILE') document.getElementById('selCharge').value = v[k];
    else if (k === 'CHG_THERMAL_C') document.getElementById('nChgTherm').value = v[k];
    else if (k === 'LOG_ENABLE') swSet('swLog', v[k] === '1');
  });
  if (cap.keys.indexOf('GAME_SF_LOCK') >= 0 || cap.keys.indexOf('PERF_LOCK_HZ') >= 0) {
    document.getElementById('selSfLock').value = v.GAME_SF_LOCK === '1' ? String(v.PERF_LOCK_HZ) : '0';
  }
  if (cap.keys.indexOf('SCREEN_OFF_POWERSAVE') >= 0 || cap.keys.indexOf('SCREEN_OFF_DEEP') >= 0 || cap.keys.indexOf('SCREEN_OFF_DEEP_CHG') >= 0) {
    window.__sgSyncScreenOffUI({
      SCREEN_OFF_POWERSAVE: v.SCREEN_OFF_POWERSAVE,
      SCREEN_OFF_DEEP: v.SCREEN_OFF_DEEP,
      SCREEN_OFF_DEEP_CHG: v.SCREEN_OFF_DEEP_CHG
    });
  }
  if (typeof window.syncNightTimeUI === 'function') window.syncNightTimeUI();
}
function fillForm(opts) {
  opts = opts || {};
  var keepSettings = (opts.discardDirty || opts.discardSettings) ? null : captureSettingsDirty();
  var keepDev = (!opts.discardDirty && typeof window.sgDevCaptureDirty === 'function')
    ? window.sgDevCaptureDirty(opts.excludeDevKeys) : null;
  swSet('swNight', cfgMap.NIGHT_ENABLE !== '0');
  document.getElementById('tNightStart').value = hhmmShow(cfgMap.NIGHT_START || 2330);
  document.getElementById('tNightEnd').value = hhmmShow(cfgMap.NIGHT_END || 700);
  if (typeof window.syncNightTimeUI === 'function') window.syncNightTimeUI();
  document.getElementById('nLowBatt').value = isNaN(parseInt(cfgMap.LOW_BATTERY, 10)) ? 20 : parseInt(cfgMap.LOW_BATTERY, 10);
  window.__sgSyncScreenOffUI(cfgMap);
  swSet('swGame', cfgMap.GAME_BOOST !== '0');
  (function () {
    var sfOn = cfgMap.GAME_SF_LOCK !== '0';
    var hz = parseInt(cfgMap.PERF_LOCK_HZ, 10) || 0;
    var valid = (hz === 60 || hz === 90 || hz === 120 || hz === 144 || hz === 165) ? String(hz) : '120';
    document.getElementById('selSfLock').value = sfOn ? valid : '0';
    var scEl = document.getElementById('selSfScope');
    if (scEl) scEl.value = (cfgMap.REFRESH_LOCK_SCOPE === 'global') ? 'global' : 'game';
  })();
  swSet('swMtkTune', cfgMap.MTK_GAME_TUNE !== '0');
  swSet('swQcomGpuTune', cfgMap.QCOM_GPU_TUNE !== '0');
  document.getElementById('nSticky').value = (cfgMap.GAME_STICKY_S !== undefined && cfgMap.GAME_STICKY_S !== '' && !isNaN(parseInt(cfgMap.GAME_STICKY_S, 10))) ? parseInt(cfgMap.GAME_STICKY_S, 10) : 60;
  document.getElementById('selCharge').value = cfgMap.CHARGE_PROFILE || 'balanced';
  document.getElementById('nChgTherm').value = cfgMap.CHG_THERMAL_C !== undefined ? (parseInt(cfgMap.CHG_THERMAL_C, 10) || 0) : 45;
  swSet('swLog', cfgMap.LOG_ENABLE === '1');
  if (typeof syncGpuCtrlUI === 'function' && cfgMap.GPU_CTRL !== undefined) syncGpuCtrlUI(cfgMap.GPU_CTRL !== '0');
  else if (typeof syncGpuBalUI === 'function') syncGpuBalUI();
  if (typeof devSyncFromCfg === 'function') devSyncFromCfg();
  cfgSnap = formValues();
  restoreSettingsDirty(keepSettings);
  if (keepDev && typeof window.sgDevRestoreDirty === 'function') window.sgDevRestoreDirty(keepDev);
  refreshDirty();
}
var SETTINGS_HW_KEY_EL = { MTK_GAME_TUNE: 'swMtkTune', QCOM_GPU_TUNE: 'swQcomGpuTune' };
function diffKeys() {
  var now = formValues(), res = [];
  Object.keys(now).forEach(function (k) {
    if (SETTINGS_HW_KEY_EL[k] && isElHwUnsupported(SETTINGS_HW_KEY_EL[k])) return;
    if (now[k] !== cfgSnap[k]) res.push(k);
  });
  return res;
}
function refreshDirty() {
  var d = diffKeys(), bar = document.getElementById('saveBar'), h = document.getElementById('cfgHint');
  var drift = linkedChildDrift(formValues());
  if (d.length || drift) {
    document.getElementById('saveList').textContent = (d.length + (drift ? 1 : 0)) + ' 项';
    if (curTab === 'settings') bar.classList.add('on');
    h.textContent = '未保存'; h.style.color = 'var(--warn)';
  } else {
    bar.classList.remove('on');
    h.textContent = '已同步'; h.style.color = 'var(--ok)';
  }
}
function loadCfgPage(opts) {
  /* 捕获必须在 cfgMap 被新配置替换前做：dev dirty 是相对旧 cfgMap 判定的 */
  var preSettings = (opts && opts.discardDirty) ? null : captureSettingsDirty();
  var preDev = (!(opts && opts.discardDirty) && typeof window.sgDevCaptureDirty === 'function')
    ? window.sgDevCaptureDirty() : null;
  return exec(CTL + 'config').then(function (r) {
    if (!r || (r.errno !== undefined && Number(r.errno) !== 0) || (r.code !== undefined && Number(r.code) !== 0))
      throw new Error((r && (r.stderr || r.stdout)) || '读取配置失败');
    var _rawCfg = String(r.stdout || '');
    var _sameCfg = (window._lastCfgRaw === _rawCfg) && Object.keys(cfgMap).length > 0 && !(opts && opts.discardDirty);
    if (_sameCfg) {
      refreshDirty();
      return;
    }
    window._lastCfgRaw = _rawCfg;
    cfgMap = {};
    lines(_rawCfg).forEach(function (l) { var m = l.match(/^\s*([A-Z][A-Z0-9_]*)=(.*)$/); if (m) cfgMap[m[1]] = m[2].trim(); });
    fillForm({ discardDirty: true });
    restoreSettingsDirty(preSettings);
    if (preDev && typeof window.sgDevRestoreDirty === 'function') window.sgDevRestoreDirty(preDev);
    refreshDirty();
  }).catch(function (e) {
    var h = document.getElementById('cfgHint');
    if (h) { h.textContent = '读取失败'; h.style.color = 'var(--danger)'; }
    toast('配置读取失败：' + (e && e.message ? e.message : String(e)));
    throw e;
  });
}
fillForm();
['tNightStart', 'tNightEnd', 'nLowBatt', 'nSticky', 'selCharge', 'nChgTherm', 'selSfLock', 'selSfScope'].forEach(function (id) {
  document.getElementById(id).addEventListener('input', refreshDirty);
  document.getElementById(id).addEventListener('change', refreshDirty);
});
['swNight', 'swDeepChg', 'swGame', 'swMtkTune', 'swQcomGpuTune', 'swLog'].forEach(function (id) {
  document.getElementById(id).onclick = function () { haptic('light'); this.classList.toggle('on'); refreshDirty(); };
});
var _reloadExecChain = Promise.resolve(), _reloadPending = 0;
function enqueueReloadExec(cmd, timeoutMs) {
  _reloadPending++;
  opBusy = true;
  var run = function () { return exec(cmd, { timeout: timeoutMs || 30000, priority: 'high', tag: 'save' }); };
  var next = _reloadExecChain.then(run, run);
  var done = function () { _reloadPending = Math.max(0, _reloadPending - 1); if (_reloadPending === 0) opBusy = false; };
  _reloadExecChain = next.then(done, done);
  return next;
}
document.getElementById('bDiscard').onclick = function () { fillForm({ discardSettings: true }); toast('已放弃'); };
document.getElementById('bSaveAll').onclick = function () { if (guardModWrite()) return;
  var btn = document.getElementById('bSaveAll');
  if (btn && btn.disabled) return;
  var keys = diffKeys(), now = formValues();
  if (!keys.length && !linkedChildDrift(now)) { toast('配置无变更', 'warn'); return; }
  if (!bridgeOK) { toast('无 Root 执行权限，未保存', 'err'); return; }
  /* caps 未到达时平台开关置灰尚未生效，异平台键不能直写：拦截并保留编辑待重试 */
  if (!(window._sgCaps && typeof window._sgCaps === 'object')
      && keys.some(function (k) { return k === 'MTK_GAME_TUNE' || k === 'QCOM_GPU_TUNE'; })) {
    toast('硬件能力检测尚未完成，平台开关未保存，请稍候状态刷新后再保存', 'err');
    return;
  }
  var h = document.getElementById('cfgHint');
  if (h) { h.textContent = '事务提交中…'; h.style.color = 'var(--warn)'; }
  setSaveBtnState(btn, 'loading', '保存');
  toastLoading('保存配置并热重载中，请稍候…');
  var pairs = keys.map(function (k) { return k + '=' + now[k]; });
  // 无条件联动：每次保存都把子键对齐父键当前值（父键未变更但子键漂移时也纠正）
  pairs = pairs.concat(linkedChildPairs(now));
  opBusy = true;
  var saveStartMs = Date.now();
  enqueueReloadExec(CTL + 'setbatch_reload ' + pairs.join(' '), 30000).then(function (r) {
    var pr = window.parseBatchReloadResult(r);
    if (pr.phase === 'ok' || pr.phase === 'apply_pending' || pr.phase === 'saved_not_applied' || pr.phase === 'daemon_err' || pr.phase === 'apply_err') {
      return pr;
    }
    if (pr.phase === 'rollback_err') {
      var re = new Error(pr.detail || '回滚异常');
      re.phase = 'rollback_err';
      throw re;
    }
    if (pr.phase === 'legacy_usage') {
      return exec(CTL + 'setbatch ' + pairs.join(' '), { timeout: 15000 }).then(function (br) {
        var bout = (br && br.stdout) || '';
        var brc = br ? (br.errno !== undefined ? Number(br.errno) : (br.code !== undefined ? Number(br.code) : 0)) : -1;
        if (brc !== 0 || bout.indexOf('COMMIT_OK') < 0) throw new Error((br && (br.stderr || br.stdout)) || '原子提交失败');
        return now.GAME_SF_LOCK === '0' ? exec(CTL + 'unfence').catch(function () {}) : Promise.resolve();
      }).then(function () {
        return exec(CTL + 'reload', { timeout: 20000 }).then(function (rr) {
          var rrc = rr ? (rr.errno !== undefined ? Number(rr.errno) : (rr.code !== undefined ? Number(rr.code) : 0)) : -1;
          if (rrc !== 0) return { phase: 'daemon_err', detail: (rr && (rr.stderr || rr.stdout)) || '重载失败' };
          return { phase: 'ok' };
        });
      });
    }
    throw new Error(pr.reason || pr.detail || '原子提交失败，已回滚原配置');
  }).then(function (res) {
    if (_reloadPending <= 1) opBusy = false;
    keys.forEach(function (k) { cfgMap[k] = String(now[k]); });
    linkedChildPairs(now).forEach(function (p) { var i = p.indexOf('='); cfgMap[p.slice(0, i)] = p.slice(i + 1); });
    if (res && res.phase === 'daemon_err') {
      setSaveBtnState(btn, 'reset', '保存');
      if (h) { h.textContent = '配置已保存（守护重载失败，未回滚）'; h.style.color = 'var(--warn)'; }
      hideToast();
      openActionConfirm({
        title: '配置已保存，但守护重载失败',
        desc: '配置已写入且未回滚，但守护进程重载失败，请检查守护状态或手动重载：' + (res.detail || 'DAEMON_ERR'),
        confirmText: '知道了',
        danger: true,
        infoOnly: true
      });
      setTimeout(function () { fillForm(); loadStatus(); }, 450);
      return;
    }
    if (res && res.phase === 'apply_err') {
      setSaveBtnState(btn, 'reset', '保存');
      if (h) { h.textContent = '配置已保存（档位应用失败，未回滚）'; h.style.color = 'var(--warn)'; }
      hideToast();
      openActionConfirm({
        title: '配置已保存，但档位应用失败',
        desc: '配置已写入且未回滚，但固定档位立即应用失败（场景引擎关闭状态下）。可手动切档一次生效，或开启场景引擎后重载：' + (res.detail || 'APPLY_ERR'),
        confirmText: '知道了',
        danger: true,
        infoOnly: true
      });
      setTimeout(function () { fillForm(); loadStatus(); }, 450);
      return;
    }
    setSaveBtnState(btn, 'saved', '保存');
    if (res && res.phase === 'saved_not_applied') {
      var snMsg = '已保存，尚未生效（' + (res.reason || '未应用') + '）';
      if (h) { h.textContent = snMsg; h.style.color = 'var(--warn)'; }
      toast(snMsg, 'warn');
    } else if (res && res.phase === 'apply_pending') {
      /* beta.2：落盘已确认即提示已保存，后台重载结果轮询 last_apply 再报生效/失败/未确认 */
      var apMsg = '已保存，后台重载生效中…';
      if (h) { h.textContent = apMsg; h.style.color = 'var(--warn)'; }
      toast(apMsg, 'warn');
      window.watchLastApply(saveStartMs, {
        onOk: function () {
          if (h) { h.textContent = '已保存并生效'; h.style.color = 'var(--ok)'; }
          toast('已保存并生效', 'ok');
          loadStatus();
        },
        onFail: function (fr) {
          if (h) { h.textContent = '已保存（后台重载失败）'; h.style.color = 'var(--danger)'; }
          hideToast();
          openActionConfirm({
            title: '配置已保存，但后台重载失败',
            desc: '配置已写入且未回滚，但后台重载/应用失败：' + (fr.reason || '未知原因') + '。可手动切档一次生效，或检查守护状态后重试保存。',
            confirmText: '知道了',
            danger: true,
            infoOnly: true
          });
          loadStatus();
        },
        onUnknown: function (ur) {
          if (h) { h.textContent = '已保存（后台生效状态未确认）'; h.style.color = 'var(--warn)'; }
          toast('已保存，' + (ur.reason || '后台生效状态未确认') + '，已刷新状态', 'warn');
          loadStatus();
        }
      });
    } else {
      if (h) { h.textContent = '已保存并生效'; h.style.color = 'var(--ok)'; }
      toast('已保存并生效', 'ok');
    }
    setTimeout(function () { fillForm(); loadStatus(); }, 450);
  }).catch(function (e) {
    opBusy = false;
    setSaveBtnState(btn, 'reset', '保存');
    var msg = (e && e.message ? e.message : String(e)).trim() || '未知错误';
    var rbErr = e && e.phase === 'rollback_err';
    if (h) { h.textContent = rbErr ? '提交失败且回滚异常' : '提交失败，已保持/回滚'; h.style.color = 'var(--danger)'; }
    hideToast();
    openActionConfirm({
      title: rbErr ? '提交失败且回滚异常' : '保存失败',
      desc: (rbErr ? '配置提交失败且自动回滚异常，请检查 config.cfg：' : '写入配置失败，已自动保持/回滚原配置：') + msg,
      confirmText: '知道了',
      danger: true,
      infoOnly: true
    });
    loadCfgPage();
  });
};
document.getElementById('bExportCfg').onclick = function () { haptic('light'); exec(CTL + 'config').then(function (r) { copyToClipboard(sanitizeDiagText(r.stdout || ''), '已脱敏复制配置（分享前请确认隐私）'); }); };
document.getElementById('bEnableMod').onclick = function () { if (!gateState.hasMod) { openExternal(LINK_DOWNLOAD); return; } toastLoading('正在启用模块并拉起守护，请稍候…'); exec(CTL + 'enable').then(function (r) { if (!execOk(r)) { toast('启用失败：' + execErrMsg(r), 'err'); loadStatus(); return; } gateState.modDisabled = false; syncReadOnlyUI(); toast('模块已启用并拉起守护', 'ok'); loadStatus(); }).catch(function (e) { toast('启用失败：' + (e && e.message || e), 'err'); }); };
document.getElementById('bRestore').onclick = function () { if (guardModWrite(true)) return;
  haptic('light');
  document.getElementById('restoreModalMask').classList.add('on');
};
document.getElementById('bRestoreClose').onclick = function () {
  document.getElementById('restoreModalMask').classList.remove('on');
};
document.getElementById('bRestoreCancel').onclick = function () {
  document.getElementById('restoreModalMask').classList.remove('on');
};
document.getElementById('restoreModalMask').onclick = function (e) {
  if (e.target === this) this.classList.remove('on');
};
document.getElementById('bRestoreConfirm').onclick = function () {
  haptic('medium');
  document.getElementById('restoreModalMask').classList.remove('on');
  toastLoading('正在还原全部改动，请稍候…'); exec(CTL + 'restore').then(function (r) { if (!execOk(r)) { hideToast(); openActionConfirm({ title: '还原未完全成功', desc: '部分节点还原失败或让位，已保留恢复记录供重试：' + execErrMsg(r), confirmText: '知道了', danger: true, infoOnly: true }); } else { toast('已还原全部改动', 'ok'); } loadStatus(); }).catch(function (e) { toast('还原失败：' + (e && e.message || e), 'err'); loadStatus(); });
};
document.getElementById('heroTile').onclick = function () {
  if (!gateState.hasMod) { openExternal(LINK_DOWNLOAD); return; }
  if (gateState.modDisabled) { toastLoading('正在启用模块并拉起守护，请稍候…'); exec(CTL + 'enable').then(function (r) { if (!execOk(r)) { toast('启用失败：' + execErrMsg(r), 'err'); loadStatus(); return; } gateState.modDisabled = false; syncReadOnlyUI(); toast('模块已启用并拉起守护', 'ok'); loadStatus(); }).catch(function (e) { toast('启用失败：' + (e && e.message || e), 'err'); }); return; }
  if (lastDaemonPid || !bridgeOK) return;
  haptic('medium');
  toast('正在启动守护进程…');
  toastLoading('正在启用模块并拉起守护，请稍候…'); exec(CTL + 'enable').then(function (r) { if (!execOk(r)) { toast('启用失败：' + execErrMsg(r), 'err'); } else { toast('模块已启用并拉起守护', 'ok'); } loadStatus(); }).catch(function (e) { toast('启用失败：' + (e && e.message || e), 'err'); })
    .catch(function () { toast('启动失败，请检查 Root 权限'); });
};
document.getElementById('tileProfBtn').onclick = function () {
  haptic('light');
  Array.prototype.forEach.call(document.querySelectorAll('#profModalList .prof-opt'), function (el) {
    el.classList.toggle('on', el.dataset.prof === lastActiveMode);
  });
  window.__sgPerfQuickDangerPending = false;
  if (typeof window.__sgSyncPerfThermUI === 'function') window.__sgSyncPerfThermUI(lastActiveMode === 'performance');
  document.getElementById('profModalMask').classList.add('on');
};
document.getElementById('bProfClose').onclick = function () {
  document.getElementById('profModalMask').classList.remove('on');
};
document.getElementById('profModalMask').onclick = function (e) {
  if (e.target === this) this.classList.remove('on');
};
Array.prototype.forEach.call(document.querySelectorAll('#profModalList .prof-opt'), function (el) {
  el.onclick = function () {
    var prof = this.dataset.prof;
    if (prof !== 'powersave' && prof !== 'performance') {
      document.getElementById('profModalMask').classList.remove('on');
    } else {
      Array.prototype.forEach.call(document.querySelectorAll('#profModalList .prof-opt'), function (o) {
        o.classList.toggle('on', o.dataset.prof === prof);
      });
    }
    setProfile(prof);
  };
});


(function () {
  var swChg = document.getElementById('swDeepChg');
  if (swChg) {
    swChg.addEventListener('click', function () {
      setTimeout(function () {
        window.__sgSyncScreenOffUI({
          SCREEN_OFF_POWERSAVE: window.__sgScreenOffTier === 'off' ? '0' : '1',
          SCREEN_OFF_DEEP: window.__sgScreenOffTier === 'deep' ? '1' : '0',
          SCREEN_OFF_DEEP_CHG: swGet('swDeepChg') ? '1' : '0'
        });
      }, 20);
    });
  }
})();

(function bindConflictDismiss() {
  var btn = document.getElementById('bDismissConflict');
  if (!btn || btn._bound) return;
  btn._bound = true;
  btn.onclick = function () {
    haptic('light');
    prefSet('conflict_banner_muted', '1');
    var cbEl = document.getElementById('conflictBanner');
    if (cbEl) { cbEl._lastSig = 'M'; cbEl.style.display = 'none'; }
    toast('已永久关闭首页冲突提示，可在调试页「自检」中随时查看', 'ok');
  };
})();
