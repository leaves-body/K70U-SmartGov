/* HyperServo Developer Mode (6 Subpages) & Scroll Lock */
/* === Developer Mode Controller (v1.2.0) === */
var DEV_DEFAULTS = {
  DEV_MODE: '0',
  DEV_THERM_ENABLE: '0',
  DEV_CPU_ENABLE: '0',
  DEV_ZRAM_ENABLE: '0',
  THERMAL_GUARD_C: '78', HARD_THERMAL_C: '85', HARD_THERMAL_GAME_C: '90',
  GAME_BATT_SUSTAIN_C: '45', CHG_THERMAL_C: '45', CHG_THERMAL_GAME_C: '50',
  BAL_PCT_BIG: '60', BAL_PCT_MID: '65', BAL_PCT_LITTLE: '92',
  POW_PCT_BIG: '45', POW_PCT_MID: '50', POW_PCT_LITTLE: '80',
  GAME_SUSTAIN_ENABLE: '1', GAME_SUSTAIN_BIG_PCT: '90', GAME_SUSTAIN_MID_PCT: '95',
  GAME_SUSTAIN_LITTLE_PCT: '100', GAME_SUSTAIN_GPU_PCT: '95',
  CPU_FLOOR_MHZ: '1400', PPM_LOCK: '1',
  CPUSET_SYSBG: 'auto', POWERSAVE_UP_RATE_US: '0',
  FAST_CHG_ENABLE: '0', FAST_CHG_MAX_C: '42',
  MTK_GAME_TUNE: '1', GAME_SUPPRESS_JOYOSE: '0',
  POLL_SCREEN_ON: '15', POLL_SCREEN_OFF: '120', SCREEN_OFF_MAINT: '0', SCAN_TWEAK: '1',
  ZRAM_SWAPPINESS: '60',
  BYPASS_CHARGE: '0', CHARGE_LIMIT_PCT: '0',
  SPEED_MODE_LINK: '0', SMART_FPS_OFF: '1', DDR_FLOOR_BOOST: '0', QCOM_GPU_TUNE: '1', QCOM_BUS_BOOST: '0', QCOM_CORE_CTL: '0',
  KERNEL_TRACE_OFF: '0',
  /* 组合预设会改写的二键（eco 65 / game 0+idle0）：默认值与模块 config.cfg 一致，
   * 补进此处后关 dev / 恢复默认（devBuildResetPayload）才能一并还原 */
  AUTO_IDLE_DOWN: '1', GPU_BALANCED_PCT: '70'
};
var DEV_THERM_PRESETS = {
  default: { name:'系统默认(default)', tag:'系统默认', desc:'出厂平衡调校', tg:78, ht:85, hg:90, bs:45, ct:45, cg:50, sus:1, danger:false },
  cool:    { name:'清爽酷凉(cool)',    tag:'清爽酷凉', desc:'提前控温、夏天不烫手', tg:72, ht:80, hg:84, bs:41, ct:43, cg:46, sus:1, danger:false },
  pro:     { name:'深度定制(pro)',     tag:'深度定制', desc:'突破原厂保守限频、日常与游戏兼顾', tg:80, ht:87, hg:92, bs:46, ct:46, cg:51, sus:1, danger:false },
  extreme: { name:'极致性能(extreme)', tag:'极致性能', desc:'推后温度墙并接管温控、优先保满帧', tg:85, ht:92, hg:96, bs:48, ct:48, cg:53, sus:1, danger:false },
  danger:  { name:'丧心病狂(danger)',  tag:'丧心病狂', desc:'解除主动温控与稳帧限制，强烈建议配背夹', tg:90, ht:95, hg:98, bs:50, ct:0, cg:54, sus:0, danger:true }
};
var DEV_COMBO_PRESETS = {
  eco: {
    name: '续航极省',
    desc: '开启温控/CPU/ZRAM 自定义：清爽酷凉温控 (72/80/84°C)、均衡多簇 50/58/85%、后台绑核 0-3、升频迟滞 20ms、轮询 20s/180s、开启息屏 Doze 维护。',
    cfg: {
      DEV_MODE: '1', DEV_THERM_ENABLE: '1',
      THERMAL_GUARD_C: '72', HARD_THERMAL_C: '80', HARD_THERMAL_GAME_C: '84',
      GAME_BATT_SUSTAIN_C: '41', CHG_THERMAL_C: '43', CHG_THERMAL_GAME_C: '46', GAME_SUSTAIN_ENABLE: '1',
      DEV_CPU_ENABLE: '1',
      BAL_PCT_BIG: '50', BAL_PCT_MID: '58', BAL_PCT_LITTLE: '85',
      POW_PCT_BIG: '42', POW_PCT_MID: '48', POW_PCT_LITTLE: '80',
      CPU_FLOOR_MHZ: '1200', CPUSET_SYSBG: 'auto', POWERSAVE_UP_RATE_US: '20000', PPM_LOCK: '1',
      DEV_ZRAM_ENABLE: '1', ZRAM_SWAPPINESS: '60',
      POLL_SCREEN_ON: '20', POLL_SCREEN_OFF: '180', SCREEN_OFF_MAINT: '1', SCAN_TWEAK: '1',
      AUTO_IDLE_DOWN: '1', GPU_BALANCED_PCT: '65'
    }
  },
  daily: {
    name: '日常顺滑',
    desc: '开启温控/CPU/ZRAM 自定义：出厂平衡温控 (78/85/90°C)、均衡多簇 65/70/95%、后台绑核 0-6、ZRAM swappiness=30 强保后台留存。',
    cfg: {
      DEV_MODE: '1', DEV_THERM_ENABLE: '1',
      THERMAL_GUARD_C: '78', HARD_THERMAL_C: '85', HARD_THERMAL_GAME_C: '90',
      GAME_BATT_SUSTAIN_C: '45', CHG_THERMAL_C: '45', CHG_THERMAL_GAME_C: '50', GAME_SUSTAIN_ENABLE: '1',
      DEV_CPU_ENABLE: '1',
      BAL_PCT_BIG: '65', BAL_PCT_MID: '70', BAL_PCT_LITTLE: '95',
      POW_PCT_BIG: '45', POW_PCT_MID: '50', POW_PCT_LITTLE: '80',
      CPU_FLOOR_MHZ: '1400', CPUSET_SYSBG: 'auto', POWERSAVE_UP_RATE_US: '0', PPM_LOCK: '1',
      DEV_ZRAM_ENABLE: '1', ZRAM_SWAPPINESS: '30',
      POLL_SCREEN_ON: '15', POLL_SCREEN_OFF: '120', SCREEN_OFF_MAINT: '0', SCAN_TWEAK: '1',
      AUTO_IDLE_DOWN: '1', GPU_BALANCED_PCT: '70'
    }
  },
  game: {
    name: '游戏满血',
    desc: '开启温控/CPU/ZRAM 自定义：极致性能温控 (85/92/96°C)、游戏稳帧多簇 95/100/100%、GPU 100%、亮屏轮询 10s、ZRAM swappiness=80。高负载建议配合散热背夹。',
    cfg: {
      DEV_MODE: '1', DEV_THERM_ENABLE: '1',
      THERMAL_GUARD_C: '85', HARD_THERMAL_C: '92', HARD_THERMAL_GAME_C: '96',
      GAME_BATT_SUSTAIN_C: '48', CHG_THERMAL_C: '48', CHG_THERMAL_GAME_C: '53', GAME_SUSTAIN_ENABLE: '1',
      DEV_CPU_ENABLE: '1',
      BAL_PCT_BIG: '75', BAL_PCT_MID: '80', BAL_PCT_LITTLE: '100',
      GAME_SUSTAIN_BIG_PCT: '95', GAME_SUSTAIN_MID_PCT: '100', GAME_SUSTAIN_LITTLE_PCT: '100', GAME_SUSTAIN_GPU_PCT: '100',
      CPU_FLOOR_MHZ: '1600', CPUSET_SYSBG: 'auto', POWERSAVE_UP_RATE_US: '0', PPM_LOCK: '1',
      MTK_GAME_TUNE: '1', DEV_ZRAM_ENABLE: '1', ZRAM_SWAPPINESS: '80',
      POLL_SCREEN_ON: '10', POLL_SCREEN_OFF: '120', AUTO_IDLE_DOWN: '0', GPU_BALANCED_PCT: '0'
    }
  }
};
var DEV_PAGE_META = {
  home:   { title:'开发者模式',     badge:'DEV · HyperOS', cls:'',       dock:false },
  therm:  { title:'温控配置',       badge:'开发者接管',     cls:'accent', dock:true  },
  cpu:    { title:'CPU 多簇控频',   badge:'多簇自适应',     cls:'accent', dock:true  },
  chg:    { title:'充电与供电管理', badge:'温度与供电',     cls:'ok',     dock:true  },
  game:   { title:'游戏调度底层',   badge:'HyperOS',        cls:'',       dock:true  },
  daemon: { title:'守护与省电微调', badge:'后台策略',      cls:'accent', dock:true  },
  diag:   { title:'实时硬件诊断',   badge:'只读监控',      cls:'ok',     dock:false }
};
var devSt = {
  open: false, page: 'home', enabled: false,
  agreed: false, countdown: 0, timer: null,
  customTherm: false, customCpu: false,
  thermKey: 'default', tempThermKey: 'default', ctOff: false,
  cpuTab: 'bal',
  cpu: { bal:{big:60,mid:65,lit:92}, pow:{big:45,mid:50,lit:80}, sus:{big:90,mid:95,lit:100,gsus:95} },
  floor: 1400, cpuset: 'auto', upRate: 0,
  fchg: 42, chgLim: 0, poll: 15, offPoll: 120, zram: 60
};

function devPaintRange(el) {
  if (!el) return;
  var mn = Number(el.min), mx = Number(el.max), v = Number(el.value);
  el.style.setProperty('--pct', ((v - mn) / (mx - mn) * 100).toFixed(1) + '%');
}
function devSetRange(id, val) {
  var el = document.getElementById(id);
  if (!el) return;
  el.value = Math.max(Number(el.min), Math.min(Number(el.max), Number(val)));
  devPaintRange(el);
}
function devCloseMask(id) {
  var m = document.getElementById(id);
  if (m) m.classList.remove('on');
  if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
}
function devOpenMask(id) {
  var m = document.getElementById(id);
  if (m) m.classList.add('on');
  if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock();
}
function devDetectThermKey(tg, ht, hg, bs, ct, cg) {
  var keys = Object.keys(DEV_THERM_PRESETS);
  for (var i = 0; i < keys.length; i++) {
    var k = keys[i], p = DEV_THERM_PRESETS[k];
    if (p.tg === tg && p.ht === ht && p.hg === hg && p.bs === bs && p.ct === ct && p.cg === cg) return k;
  }
  return 'custom';
}
function devWriteBatch(obj, okMsg, opts) {
  opts = opts || {};
  var btn = opts.btn || null;
  if (guardModWrite()) return Promise.resolve(false);
  if (btn && btn.disabled) return Promise.resolve(false);
  if (!bridgeOK) { toast('无 Root 权限，未写入', 'err'); return Promise.resolve(false); }
  /* caps 未到达时 DOM 置灰/隐藏尚未生效，filter 判不出异平台键：含硬件门控键的
   * 整批拦截不写（不部分写入、不静默），等 telemetry 带 caps 到达后重试。 */
  if (!devCapsReady()) {
    var gatedKeys = Object.keys(obj).filter(function (k) { return !!DEV_HW_KEY_EL[k]; });
    if (gatedKeys.length) {
      openActionConfirm({
        title: '硬件能力检测尚未完成，未写入',
        desc: '当前机型的硬件能力（caps）尚未检测完成，无法判断以下 ' + gatedKeys.length + ' 项是否适用于本机：' + gatedKeys.join('、') + '。为避免异平台参数被误写，本次已拦截且未写入任何配置；请稍候状态刷新完成后再保存。',
        confirmText: '知道了',
        infoOnly: true
      });
      return Promise.resolve(false);
    }
  }
  /* 预设/重置/当前页保存统一走中枢 filter：置灰（hw-unsupported）与隐藏的异平台行键
   * 一律跳过不写入。opts.reportSkipped 时（预设/重置等整包应用）如实提示未应用项；
   * 当前页表单保存不报，避免异平台行每次保存都弹窗。filtered 为新对象，不改调用方原对象。 */
  var _hwFilter = devFilterSupportedPayload(obj);
  obj = _hwFilter.filtered;
  var skippedHw = _hwFilter.skipped;
  var reportSkipped = !!(opts.reportSkipped && skippedHw.length);
  if (!Object.keys(obj).length) {
    if (skippedHw.length) {
      openActionConfirm({
        title: '机型不兼容，未应用',
        desc: '以下 ' + skippedHw.length + ' 项因当前机型不兼容未应用（已跳过，未写入）：' + skippedHw.join('、') + '。其余无可写入项，本次未写入任何配置。',
        confirmText: '知道了',
        infoOnly: true
      });
    } else {
      toast('无可写入的配置项', 'warn');
    }
    return Promise.resolve(false);
  }
  if (btn) setSaveBtnState(btn, 'loading', opts.origLabel || '应用当前页修改并热重载');
  opBusy = true;
  toastLoading(opts.loadingMsg || '保存并热重载中，请稍候…');
  var pairs = Object.keys(obj).map(function (k) { return k + '=' + obj[k]; });
  var saveStartMs = Date.now();
  return enqueueReloadExec(CTL + 'setbatch_reload ' + pairs.join(' '), 30000).then(function (r) {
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
        if (brc !== 0 || bout.indexOf('COMMIT_OK') < 0) throw new Error((br && (br.stderr || br.stdout)) || '配置提交失败，已回滚原配置');
        return exec(CTL + 'reload', { timeout: 20000 }).then(function (rr) {
          var rrc = rr ? (rr.errno !== undefined ? Number(rr.errno) : (rr.code !== undefined ? Number(rr.code) : 0)) : -1;
          if (rrc !== 0) return { phase: 'daemon_err', detail: (rr && (rr.stderr || rr.stdout)) || '重载失败' };
          return { phase: 'ok' };
        });
      });
    }
    throw new Error(pr.reason || pr.detail || '配置提交失败，已回滚原配置');
  }).then(function (res) {
    if (_reloadPending <= 1) opBusy = false;
    Object.keys(obj).forEach(function (k) { cfgMap[k] = String(obj[k]); });
    /* 保留设置页与其它 dev 子页的未保存编辑；本次已写键不回滚为旧 UI 值 */
    fillForm({ excludeDevKeys: Object.keys(obj) });
    if (res && res.phase === 'daemon_err') {
      if (btn) setSaveBtnState(btn, 'reset', opts.origLabel || '应用当前页修改并热重载');
      hideToast();
      openActionConfirm({
        title: '配置已保存，但守护重载失败',
        desc: '配置已写入且未回滚，但守护进程重载失败，请检查守护状态或手动重载：' + (res.detail || 'DAEMON_ERR') + (reportSkipped ? devSkippedHwNote(skippedHw) : ''),
        confirmText: '知道了',
        danger: true,
        infoOnly: true
      });
      return false;
    }
    if (res && res.phase === 'apply_err') {
      if (btn) setSaveBtnState(btn, 'reset', opts.origLabel || '应用当前页修改并热重载');
      hideToast();
      openActionConfirm({
        title: '配置已保存，但档位应用失败',
        desc: '配置已写入且未回滚，但固定档位立即应用失败（场景引擎关闭状态下）。可手动切档一次生效，或开启场景引擎后重载：' + (res.detail || 'APPLY_ERR') + (reportSkipped ? devSkippedHwNote(skippedHw) : ''),
        confirmText: '知道了',
        danger: true,
        infoOnly: true
      });
      return false;
    }
    if (btn) setSaveBtnState(btn, 'saved', opts.origLabel || '应用当前页修改并热重载');
    if (res && res.phase === 'saved_not_applied') {
      toast('已保存，尚未生效（' + (res.reason || '未应用') + '）' + (reportSkipped ? ('；' + skippedHw.length + ' 项机型不兼容未应用') : ''), 'warn');
      if (reportSkipped) devReportSkippedHw(okMsg || '已保存', skippedHw);
    } else if (res && res.phase === 'apply_pending') {
      /* beta.2：落盘已确认即提示已保存，后台重载结果轮询 last_apply 再报 */
      toast('已保存，后台重载生效中…' + (reportSkipped ? ('（' + skippedHw.length + ' 项机型不兼容未应用）') : ''), 'warn');
      window.watchLastApply(saveStartMs, {
        onOk: function () {
          if (reportSkipped) devReportSkippedHw(okMsg || '已保存并生效', skippedHw);
          else toast(okMsg || '已保存并生效', 'ok');
          loadStatus();
        },
        onFail: function (fr) {
          hideToast();
          openActionConfirm({
            title: '配置已保存，但后台重载失败',
            desc: '配置已写入且未回滚，但后台重载/应用失败：' + (fr.reason || '未知原因') + '。可手动切档一次生效，或检查守护状态后重试保存。' + (reportSkipped ? devSkippedHwNote(skippedHw) : ''),
            confirmText: '知道了',
            danger: true,
            infoOnly: true
          });
          loadStatus();
        },
        onUnknown: function (ur) {
          toast('已保存，' + (ur.reason || '后台生效状态未确认') + '，已刷新状态' + (reportSkipped ? ('；' + skippedHw.length + ' 项机型不兼容未应用') : ''), 'warn');
          if (reportSkipped) devReportSkippedHw(okMsg || '已保存', skippedHw);
          loadStatus();
        }
      });
    } else if (reportSkipped) {
      devReportSkippedHw(okMsg || '已保存并生效', skippedHw);
    } else if (okMsg) {
      toast(okMsg, 'ok');
    }
    return true;
  }).catch(function (e) {
    opBusy = false;
    if (btn) setSaveBtnState(btn, 'reset', opts.origLabel || '应用当前页修改并热重载');
    var msg = (e && e.message ? e.message : String(e)).trim() || '未知错误';
    var rbErr = e && e.phase === 'rollback_err';
    hideToast();
    openActionConfirm({
      title: rbErr ? '写入失败且回滚异常' : '写入失败',
      desc: (rbErr ? '配置提交失败且自动回滚异常，请检查 config.cfg：' : '配置提交失败，已自动保持/回滚原配置：') + msg,
      confirmText: '知道了',
      danger: true,
      infoOnly: true
    });
    return false;
  });
}

function devSyncLockedBodies() {
  var pairs = [
    ['swDevThermEn', 'devThermBody', 'therm'],
    ['swDevCpuEn',   'devCpuBody',   'cpu'],
    ['devSwFastChg', 'devChgBody',   null],
    ['swDevZramEn',  'devZramBody',  null]
  ];
  pairs.forEach(function (item) {
    var on = swGet(item[0]) === 1;
    var body = document.getElementById(item[1]);
    if (body) {
      body.classList.toggle('dev-body-locked', !on);
      body.setAttribute('aria-disabled', on ? 'false' : 'true');
    }
    if (!on && item[2]) devSetCustom(item[2], false);
  });
}

function devSyncFromCfg() {
  if (typeof devSt === 'undefined' || !devSt || typeof DEV_THERM_PRESETS === 'undefined') return;
  var g = function (k, d) { var v = parseInt(cfgMap[k], 10); return isNaN(v) ? d : v; };
  devSt.enabled = (cfgMap.DEV_MODE === '1');
  swSet('swDevMode', devSt.enabled);
  var ent = document.getElementById('bEnterDevMode');
  if (ent) ent.style.display = devSt.enabled ? 'flex' : 'none';
  if (typeof window.__sgSyncPerfThermUI === 'function' && typeof lastActiveMode !== 'undefined') window.__sgSyncPerfThermUI(lastActiveMode === 'performance');

  swSet('swDevThermEn', cfgMap.DEV_THERM_ENABLE === '1');
  swSet('swDevCpuEn', cfgMap.DEV_CPU_ENABLE === '1');
  swSet('swDevZramEn', cfgMap.DEV_ZRAM_ENABLE === '1');

  var tg = g('THERMAL_GUARD_C', 78), ht = g('HARD_THERMAL_C', 85), hg = g('HARD_THERMAL_GAME_C', 90),
      bs = g('GAME_BATT_SUSTAIN_C', 45), ct = g('CHG_THERMAL_C', 45), cg = g('CHG_THERMAL_GAME_C', 50);
  devSt.thermKey = devDetectThermKey(tg, ht, hg, bs, ct, cg);
  devSt.ctOff = (ct === 0);
  devSetRange('ds_tg', tg); devSetRange('ds_ht', ht); devSetRange('ds_hg', hg);
  devSetRange('ds_bs', bs); devSetRange('ds_ct', ct === 0 ? 45 : ct); devSetRange('ds_cg', cg);

  devSt.cpu.bal = { big: g('BAL_PCT_BIG', 60), mid: g('BAL_PCT_MID', 65), lit: g('BAL_PCT_LITTLE', 92) };
  devSt.cpu.pow = { big: g('POW_PCT_BIG', 45), mid: g('POW_PCT_MID', 50), lit: g('POW_PCT_LITTLE', 80) };
  devSt.cpu.sus = { big: g('GAME_SUSTAIN_BIG_PCT', 90), mid: g('GAME_SUSTAIN_MID_PCT', 95), lit: g('GAME_SUSTAIN_LITTLE_PCT', 100), gsus: g('GAME_SUSTAIN_GPU_PCT', 95) };
  devSt.floor = g('CPU_FLOOR_MHZ', 1400);
  devSt.cpuset = (cfgMap.CPUSET_SYSBG && /^(auto|\d+(-\d+)?(,\d+(-\d+)?)*)$/.test(String(cfgMap.CPUSET_SYSBG))) ? String(cfgMap.CPUSET_SYSBG) : 'auto';
  devSt.upRate = g('POWERSAVE_UP_RATE_US', 0);
  devSt.fchg = g('FAST_CHG_MAX_C', 42);
  devSt.chgLim = g('CHARGE_LIMIT_PCT', 0);
  devSt.poll = g('POLL_SCREEN_ON', 15);
  devSt.offPoll = g('POLL_SCREEN_OFF', 120);
  devSt.zram = g('ZRAM_SWAPPINESS', 60);

  swSet('devSwPpm', cfgMap.PPM_LOCK !== '0');
  swSet('devSwQcomCoreCtl', cfgMap.QCOM_CORE_CTL === '1');
  swSet('devSwFastChg', cfgMap.FAST_CHG_ENABLE === '1');
  swSet('devSwSpeedMode', cfgMap.SPEED_MODE_LINK === '1');
  swSet('devSwSmartFpsOff', cfgMap.SMART_FPS_OFF !== '0');
  swSet('devSwDdrFloor', cfgMap.DDR_FLOOR_BOOST === '1');
  swSet('devSwKtraceOff', cfgMap.KERNEL_TRACE_OFF === '1');
  swSet('devSwMtkTune', cfgMap.MTK_GAME_TUNE !== '0');
  swSet('devSwQcomGpuTune', cfgMap.QCOM_GPU_TUNE !== '0');
  swSet('devSwQcomBus', cfgMap.QCOM_BUS_BOOST === '1');
  swSet('devSwGameSus', cfgMap.GAME_SUSTAIN_ENABLE !== '0');
  swSet('devSwJoyose', cfgMap.GAME_SUPPRESS_JOYOSE === '1');
  swSet('devSwDoze', cfgMap.SCREEN_OFF_DEEP === '1');
  swSet('devSwScan', cfgMap.SCAN_TWEAK !== '0');

  devSyncCpuTabRanges();
  devPaintPills('devFloorPills', devSt.floor);
  devPaintPills('devCpusetPills', devSt.cpuset);
  devPaintPills('devUpRatePills', devSt.upRate);
  devPaintPills('devFchgPills', devSt.fchg);
  devPaintPills('devChgLimPills', devSt.chgLim);
  devPaintPills('devPollPills', devSt.poll);
  devPaintPills('devOffPollPills', devSt.offPoll);
  devPaintPills('devZramPills', devSt.zram);
  devRefreshSummaries();
  /* caps 重放必须带 soc/gpu 缓存：kgsl=0 的骁龙机只靠 caps 判不出平台，
   * 不带 soc/gpu 会把骁龙行翻回天玑行（bridge 侧亦已改读缓存，双保险）。 */
  if (window._sgCaps && typeof window.sgApplyHwCaps === 'function') window.sgApplyHwCaps({ caps: window._sgCaps, soc_name: window._sgSocName || '', gpu_name: window._sgGpuName || '' });
}

function devPaintPills(wrapId, val) {
  var w = document.getElementById(wrapId);
  if (!w) return;
  var _incompat = !!(w.closest && w.closest('.hw-unsupported'));
  Array.prototype.forEach.call(w.querySelectorAll('.chip'), function (el) {
    var _m = String(el.getAttribute('data-v')) === String(val);
    if (_incompat) {
      if (_m) el.setAttribute('data-hw-was-on', '1');
      else el.removeAttribute('data-hw-was-on');
      el.classList.remove('on');
    } else {
      el.classList.toggle('on', _m);
    }
  });
}

function devRefreshSummaries() {
  devSyncLockedBodies();
  var thermOn = swGet('swDevThermEn') === 1;
  var cpuOn = swGet('swDevCpuEn') === 1;
  var zramOn = swGet('swDevZramEn') === 1;

  var tg = Number(document.getElementById('ds_tg').value);
  var ht = Number(document.getElementById('ds_ht').value);
  var hg = Number(document.getElementById('ds_hg').value);
  var bs = Number(document.getElementById('ds_bs').value);
  var ct = (devSt.thermKey === 'danger' || devSt.ctOff) ? 0 : Number(document.getElementById('ds_ct').value);
  var cg = Number(document.getElementById('ds_cg').value);
  document.getElementById('dv_tg').textContent = tg + '°C';
  document.getElementById('dv_ht').textContent = ht + '°C';
  document.getElementById('dv_hg').textContent = hg + '°C';
  document.getElementById('dv_bs').textContent = bs + '°C';
  document.getElementById('dv_ct').textContent = ct === 0 ? '关闭' : (ct + '°C');
  document.getElementById('dv_cg').textContent = cg + '°C';

  var p = DEV_THERM_PRESETS[devSt.thermKey];
  var tName = p ? p.name : '自定义(custom)';
  var tTag = p ? p.tag : '自定义';
  document.getElementById('devThermLabel').textContent = tName;
  var mThermTag = document.getElementById('devMenuThermTag');
  if (mThermTag) {
    mThermTag.textContent = thermOn ? tTag : '未开启';
    mThermTag.className = 'dev-badge' + (thermOn ? (' ' + (devSt.thermKey === 'danger' ? 'danger' : 'accent')) : '');
  }
  var eTag = document.getElementById('devEntryTag');
  if (eTag) {
    eTag.textContent = thermOn ? tTag : '默认安全';
    eTag.className = 'dev-badge ' + (thermOn ? (devSt.thermKey === 'danger' ? 'danger' : 'accent') : 'ok');
  }
  document.getElementById('devMenuThermSub').textContent = !thermOn
    ? '关闭状态 · 使用出厂默认温控 (78/85/90°C)'
    : (devSt.thermKey === 'danger'
        ? '模块主动温控已关 · 仅保留 100°C 防烧兜底'
        : ('保护 ' + tg + '°C · 硬控 ' + ht + '°C · 游戏 ' + hg + '°C'));
  document.getElementById('devDangerWarn').classList.toggle('on', thermOn && devSt.thermKey === 'danger');

  var c = devSt.cpu[devSt.cpuTab];
  var hw = window._sgHwMax || { big: 3400, mid: 2850, lit: 2000 };
  document.getElementById('dv_big').textContent = c.big + '%';
  document.getElementById('dd_big').textContent = '约 ' + Math.round(hw.big * c.big / 100) + ' MHz';
  document.getElementById('dv_mid').textContent = c.mid + '%';
  document.getElementById('dd_mid').textContent = '约 ' + Math.round(hw.mid * c.mid / 100) + ' MHz';
  document.getElementById('dv_lit').textContent = c.lit + '%';
  document.getElementById('dd_lit').textContent = '约 ' + Math.round(hw.lit * c.lit / 100) + ' MHz';
  if (devSt.cpuTab === 'sus') document.getElementById('dv_gsus').textContent = c.gsus + '%';

  var b = devSt.cpu.bal;
  var mCpuTag = document.getElementById('devMenuCpuTag');
  if (mCpuTag) {
    mCpuTag.textContent = cpuOn ? '已开启' : '未开启';
    mCpuTag.className = 'dev-badge' + (cpuOn ? ' accent' : '');
  }
  var _cpuPctTxt = (window._sgClusterCount === 2) ? (b.big + '/' + b.lit + '%') : (b.big + '/' + b.mid + '/' + b.lit + '%');
  document.getElementById('devMenuCpuSub').textContent = cpuOn
    ? ('均衡 ' + _cpuPctTxt + ' · 绑核 ' + devSt.cpuset)
    : '关闭状态 · 使用推荐多簇与绑核默认策略';
  var eSub = document.getElementById('devEntrySub');
  if (eSub) {
    eSub.textContent = (thermOn ? tName : '默认温控') + ' · ' + (cpuOn ? ('多簇 ' + _cpuPctTxt) : '默认多簇');
  }

  var _chgCaps = window._sgCaps || null;
  var _fcSup = !_chgCaps || _chgCaps.xm_power === 1 || _chgCaps.sconfig !== 0 || _chgCaps.ccl !== 0 || _chgCaps.chg_univ === 1;
  var fcOn = _fcSup && (swGet('devSwFastChg') === 1);
  document.getElementById('dv_fchg').textContent = devSt.fchg + '°C';
  var _mChgTag = document.getElementById('devMenuChgTag');
  if (!_fcSup) {
    _mChgTag.style.display = 'none';
    document.getElementById('devMenuChgSub').textContent = '当前机型缺少温控快充控制节点';
  } else {
    _mChgTag.style.display = '';
    _mChgTag.textContent = fcOn ? (devSt.fchg + '°C 闭环') : '已关闭';
    _mChgTag.className = 'dev-badge ' + (fcOn ? 'ok' : '');
    document.getElementById('devMenuChgSub').textContent = fcOn ? (devSt.fchg + '°C 闭环') : '快充默认';
  }

  var _gc = window._sgCaps || null;
  var _gParts = [];
  if (!_gc || _gc.mtk !== 0) _gParts.push('FPSGO ' + (swGet('devSwMtkTune') ? '开' : '关'));
  else if (_gc && _gc.qcom_gpu !== 0) _gParts.push('Adreno ' + (swGet('devSwQcomGpuTune') ? '开' : '关'));
  else _gParts.push('温和稳帧' + (swGet('devSwGameSus') ? '开' : '关'));
  if (!_gc || _gc.miui !== 0) _gParts.push('性能模式' + (swGet('devSwSpeedMode') ? '开' : '关'));
  if (_gc && _gc.ddr !== 0) _gParts.push('DDR' + (swGet('devSwDdrFloor') ? '开' : '关'));
  else if (_gc && _gc.qcom_bus !== 0) _gParts.push('总线' + (swGet('devSwQcomBus') ? '开' : '关'));
  else if (!_gc || _gc.miui !== 0) _gParts.push('防降刷' + (swGet('devSwSmartFpsOff') ? '开' : '关'));
  document.getElementById('devMenuGameSub').textContent = _gParts.join(' · ');

  var _ktSup = !_gc || _gc.ktrace !== 0;
  var _zramSup = !_gc || _gc.zram !== 0;
  var dvZram = document.getElementById('dv_zram');
  if (dvZram) dvZram.textContent = String(devSt.zram);
  document.getElementById('devMenuDaemonSub').textContent =
    '亮屏 ' + devSt.poll + 's · 息屏 ' + devSt.offPoll + 's' +
    (_ktSup && swGet('devSwKtraceOff') ? ' · 降噪已开' : '') +
    (_zramSup && zramOn ? (' · ZRAM ' + devSt.zram) : '');

  devRefreshDirty();
}

function devGetSubPayload(page) {
  var payload = {};
  if (page === 'therm') {
    var thermOn = swGet('swDevThermEn') === 1;
    payload.DEV_THERM_ENABLE = thermOn ? '1' : '0';
    if (!thermOn) {
      payload.THERMAL_GUARD_C = DEV_DEFAULTS.THERMAL_GUARD_C;
      payload.HARD_THERMAL_C = DEV_DEFAULTS.HARD_THERMAL_C;
      payload.HARD_THERMAL_GAME_C = DEV_DEFAULTS.HARD_THERMAL_GAME_C;
      payload.GAME_BATT_SUSTAIN_C = DEV_DEFAULTS.GAME_BATT_SUSTAIN_C;
      // CHG 原为关闭(0/danger)时保持关闭，不因关自定义而重置为 45 擅自启用
      payload.CHG_THERMAL_C = (devSt.thermKey === 'danger' || devSt.ctOff) ? '0' : DEV_DEFAULTS.CHG_THERMAL_C;
      payload.CHG_THERMAL_GAME_C = DEV_DEFAULTS.CHG_THERMAL_GAME_C;
      payload.GAME_SUSTAIN_ENABLE = DEV_DEFAULTS.GAME_SUSTAIN_ENABLE;
    } else {
      payload.THERMAL_GUARD_C = String(document.getElementById('ds_tg').value);
      payload.HARD_THERMAL_C = String(document.getElementById('ds_ht').value);
      payload.HARD_THERMAL_GAME_C = String(document.getElementById('ds_hg').value);
      payload.GAME_BATT_SUSTAIN_C = String(document.getElementById('ds_bs').value);
      payload.CHG_THERMAL_C = (devSt.thermKey === 'danger' || devSt.ctOff) ? '0' : String(document.getElementById('ds_ct').value);
      payload.CHG_THERMAL_GAME_C = String(document.getElementById('ds_cg').value);
      payload.GAME_SUSTAIN_ENABLE = devSt.thermKey === 'danger' ? '0' : String(swGet('devSwGameSus'));
    }
    return payload;
  }
  if (page === 'cpu') {
    var cpuOn = swGet('swDevCpuEn') === 1;
    payload.DEV_CPU_ENABLE = cpuOn ? '1' : '0';
    if (!cpuOn) {
      payload.BAL_PCT_BIG = DEV_DEFAULTS.BAL_PCT_BIG;
      payload.BAL_PCT_MID = DEV_DEFAULTS.BAL_PCT_MID;
      payload.BAL_PCT_LITTLE = DEV_DEFAULTS.BAL_PCT_LITTLE;
      payload.POW_PCT_BIG = DEV_DEFAULTS.POW_PCT_BIG;
      payload.POW_PCT_MID = DEV_DEFAULTS.POW_PCT_MID;
      payload.POW_PCT_LITTLE = DEV_DEFAULTS.POW_PCT_LITTLE;
      payload.GAME_SUSTAIN_BIG_PCT = DEV_DEFAULTS.GAME_SUSTAIN_BIG_PCT;
      payload.GAME_SUSTAIN_MID_PCT = DEV_DEFAULTS.GAME_SUSTAIN_MID_PCT;
      payload.GAME_SUSTAIN_LITTLE_PCT = DEV_DEFAULTS.GAME_SUSTAIN_LITTLE_PCT;
      payload.GAME_SUSTAIN_GPU_PCT = DEV_DEFAULTS.GAME_SUSTAIN_GPU_PCT;
      payload.CPU_FLOOR_MHZ = DEV_DEFAULTS.CPU_FLOOR_MHZ;
      payload.PPM_LOCK = DEV_DEFAULTS.PPM_LOCK;
      payload.QCOM_CORE_CTL = DEV_DEFAULTS.QCOM_CORE_CTL;
      payload.CPUSET_SYSBG = DEV_DEFAULTS.CPUSET_SYSBG;
      payload.POWERSAVE_UP_RATE_US = DEV_DEFAULTS.POWERSAVE_UP_RATE_US;
    } else {
      payload.BAL_PCT_BIG = String(devSt.cpu.bal.big);
      payload.BAL_PCT_MID = String(devSt.cpu.bal.mid);
      payload.BAL_PCT_LITTLE = String(devSt.cpu.bal.lit);
      payload.POW_PCT_BIG = String(devSt.cpu.pow.big);
      payload.POW_PCT_MID = String(devSt.cpu.pow.mid);
      payload.POW_PCT_LITTLE = String(devSt.cpu.pow.lit);
      payload.GAME_SUSTAIN_BIG_PCT = String(devSt.cpu.sus.big);
      payload.GAME_SUSTAIN_MID_PCT = String(devSt.cpu.sus.mid);
      payload.GAME_SUSTAIN_LITTLE_PCT = String(devSt.cpu.sus.lit);
      payload.GAME_SUSTAIN_GPU_PCT = String(devSt.cpu.sus.gsus);
      payload.CPU_FLOOR_MHZ = String(devSt.floor);
      payload.PPM_LOCK = String(swGet('devSwPpm'));
      payload.QCOM_CORE_CTL = String(swGet('devSwQcomCoreCtl'));
      payload.CPUSET_SYSBG = String(devSt.cpuset);
      payload.POWERSAVE_UP_RATE_US = String(devSt.upRate);
    }
    return payload;
  }
  if (page === 'chg') {
    var fcOn = swGet('devSwFastChg') === 1;
    payload.FAST_CHG_ENABLE = fcOn ? '1' : '0';
    payload.FAST_CHG_MAX_C = fcOn ? String(devSt.fchg) : DEV_DEFAULTS.FAST_CHG_MAX_C;
    payload.BYPASS_CHARGE = '0';
    payload.CHARGE_LIMIT_PCT = '0';
    return payload;
  }
  if (page === 'game') {
    payload.MTK_GAME_TUNE = String(swGet('devSwMtkTune'));
    payload.GAME_SUSTAIN_ENABLE = String(swGet('devSwGameSus'));
    payload.GAME_SUPPRESS_JOYOSE = String(swGet('devSwJoyose'));
    payload.SPEED_MODE_LINK = String(swGet('devSwSpeedMode'));
    payload.SMART_FPS_OFF = String(swGet('devSwSmartFpsOff'));
    payload.DDR_FLOOR_BOOST = String(swGet('devSwDdrFloor'));
    payload.QCOM_GPU_TUNE = String(swGet('devSwQcomGpuTune'));
    payload.QCOM_BUS_BOOST = String(swGet('devSwQcomBus'));
    return payload;
  }
  if (page === 'daemon') {
    var zramOn = swGet('swDevZramEn') === 1;
    payload.POLL_SCREEN_ON = String(devSt.poll);
    payload.POLL_SCREEN_OFF = String(devSt.offPoll);
    var _ddOn = swGet('devSwDoze');
    payload.SCREEN_OFF_DEEP = String(_ddOn);
    if (_ddOn) payload.SCREEN_OFF_POWERSAVE = '1';
    payload.SCAN_TWEAK = String(swGet('devSwScan'));
    payload.KERNEL_TRACE_OFF = String(swGet('devSwKtraceOff'));
    payload.DEV_ZRAM_ENABLE = zramOn ? '1' : '0';
    payload.ZRAM_SWAPPINESS = zramOn ? String(devSt.zram) : DEV_DEFAULTS.ZRAM_SWAPPINESS;
    return payload;
  }
  return null;
}

/* 行级 ID 映射：与 bridge.js sgApplyHwCaps 的 setCompat/hideEl 目标一一对应
 * （行/包裹层/卡片），不再指行内开关——置灰类与异平台隐藏都落在行级元素上，
 * 直接判该元素即可，不依赖开关的 closest/祖先链。开关读原状态仍走 pages.js
 * swGet 的 data-hw-was-on，不受此映射影响。GPU 4 键同指 cardGpuCtrl，勿删减。 */
var DEV_HW_KEY_EL = {
  CPU_FLOOR_MHZ: 'devRowCpuFloor',
  PPM_LOCK: 'devRowPpmLock',
  QCOM_CORE_CTL: 'devRowQcomCoreCtl',
  CPUSET_SYSBG: 'devCpusetWrap',
  POWERSAVE_UP_RATE_US: 'devUpRateWrap',
  FAST_CHG_ENABLE: 'devFastChgWrap',
  FAST_CHG_MAX_C: 'devFastChgWrap',
  CHARGE_LIMIT_PCT: 'devChgLimitWrap',
  MTK_GAME_TUNE: 'devRowMtkTune',
  QCOM_GPU_TUNE: 'devRowQcomGpuTune',
  GAME_SUPPRESS_JOYOSE: 'devRowJoyose',
  SPEED_MODE_LINK: 'devRowSpeedMode',
  SMART_FPS_OFF: 'devRowSmartFps',
  DDR_FLOOR_BOOST: 'devRowDdrFloor',
  QCOM_BUS_BOOST: 'devRowQcomBus',
  KERNEL_TRACE_OFF: 'devRowKtrace',
  DEV_ZRAM_ENABLE: 'devZramWrap',
  ZRAM_SWAPPINESS: 'devZramWrap',
  GPU_CTRL: 'cardGpuCtrl',
  GPU_POWERSAVE_PCT: 'cardGpuCtrl',
  GPU_BALANCED_PCT: 'cardGpuCtrl',
  GPU_GAME_MAX_MHZ: 'cardGpuCtrl'
};
/* 异平台行在 bridge 里是 hideEl（inline display:none）而非置灰，与置灰同口径：
 * 元素自身或任一祖先行被 inline 隐藏即视为不兼容。页面/子页切换用 CSS 类隐藏、
 * 不写 inline display，故不会把未打开的页面误判为不兼容。 */
function devElHwHidden(el) {
  var n = el;
  while (n && n !== document.body) {
    if (n.style && n.style.display === 'none') return true;
    n = n.parentElement;
  }
  return false;
}
function devIsKeyHwUnsupported(k) {
  var id = DEV_HW_KEY_EL[k];
  if (!id) return false;
  var el = document.getElementById(id);
  if (!el) return false;
  /* 行级元素自身带置灰类（bridge setCompat 落点）；closest 兜底包裹层置灰 */
  if (el.classList && el.classList.contains('hw-unsupported')) return true;
  if (el.closest && el.closest('.hw-unsupported')) return true;
  return devElHwHidden(el);
}
/* caps 是否已随 telemetry 到达并应用到 DOM。未到达时置灰/隐藏都不存在，
 * 异平台判断失效，硬件门控键必须 fail-closed（跳过并报 skipped），不能直写。 */
function devCapsReady() {
  return !!(window._sgCaps && typeof window._sgCaps === 'object');
}
window.sgCapsReady = devCapsReady;
/* filter 返回结构：{filtered, skipped} 一次拿到可写集与未应用清单，
 * 调用方不必再传出参数组；不改入参对象。 */
function devFilterSupportedPayload(payload) {
  var out = {}, skipped = [];
  if (!payload) return { filtered: out, skipped: skipped };
  var capsReady = devCapsReady();
  Object.keys(payload).forEach(function (k) {
    if (!capsReady && DEV_HW_KEY_EL[k]) { skipped.push(k); return; }
    if (devIsKeyHwUnsupported(k)) { skipped.push(k); return; }
    out[k] = payload[k];
  });
  return { filtered: out, skipped: skipped };
}
/* 兼容旧签名（出参 skippedOut / 空入参原样返回），内部走 filter 结构 */
function devStripUnsupportedPayload(payload, skippedOut) {
  if (!payload) return payload;
  var res = devFilterSupportedPayload(payload);
  if (skippedOut) res.skipped.forEach(function (k) { skippedOut.push(k); });
  return res.filtered;
}
window.sgIsKeyHwUnsupported = devIsKeyHwUnsupported;
window.sgFilterSupportedCfg = devFilterSupportedPayload;
function devSkippedHwNote(skipped) {
  return '以下 ' + skipped.length + ' 项因当前机型不兼容未应用（已跳过，未写入）：' + skipped.join('、') + '。';
}
function devReportSkippedHw(okTitle, skipped) {
  hideToast();
  openActionConfirm({
    title: okTitle,
    desc: devSkippedHwNote(skipped) + '其余配置已按上述结果保存。',
    confirmText: '知道了',
    infoOnly: true
  });
}
function devIsPageDirty(page) {
  var payload = devStripUnsupportedPayload(devGetSubPayload(page));
  if (!payload) return false;
  return Object.keys(payload).some(function (k) {
    var cur = (cfgMap[k] !== undefined && cfgMap[k] !== null && cfgMap[k] !== '')
      ? String(cfgMap[k])
      : (DEV_DEFAULTS[k] !== undefined ? String(DEV_DEFAULTS[k]) : '');
    return cur !== String(payload[k]);
  });
}

/* 跨页保存保留未保存编辑：fillForm 同步 cfg 前先捕获各 dev 子页与 cfgMap
 * 不一致的键值，同步后再回填到控件，另一侧保存不再静默冲掉本侧 dirty。
 * excludeKeys 为本次刚写入的键（已落盘，不回滚为保存前 UI 值）。 */
function devCaptureDirtyEdits(excludeKeys) {
  var excl = {};
  (excludeKeys || []).forEach(function (k) { excl[k] = 1; });
  var out = {};
  var cfgVal = function (k) {
    return (cfgMap[k] !== undefined && cfgMap[k] !== null && cfgMap[k] !== '')
      ? String(cfgMap[k])
      : (DEV_DEFAULTS[k] !== undefined ? String(DEV_DEFAULTS[k]) : '');
  };
  ['therm', 'cpu', 'chg', 'game', 'daemon'].forEach(function (page) {
    var payload = devGetSubPayload(page);
    if (!payload) return;
    /* 自定义关闭且开关本身未改时 payload 是默认值而非用户编辑，不捕获回填 */
    if (page === 'therm' && payload.DEV_THERM_ENABLE === '0' && cfgVal('DEV_THERM_ENABLE') === '0') return;
    if (page === 'cpu' && payload.DEV_CPU_ENABLE === '0' && cfgVal('DEV_CPU_ENABLE') === '0') return;
    Object.keys(payload).forEach(function (k) {
      if (excl[k]) return;
      if (k === 'FAST_CHG_MAX_C' && payload.FAST_CHG_ENABLE === '0' && cfgVal('FAST_CHG_ENABLE') === '0') return;
      if (k === 'ZRAM_SWAPPINESS' && payload.DEV_ZRAM_ENABLE === '0' && cfgVal('DEV_ZRAM_ENABLE') === '0') return;
      var cur = (cfgMap[k] !== undefined && cfgMap[k] !== null && cfgMap[k] !== '')
        ? String(cfgMap[k])
        : (DEV_DEFAULTS[k] !== undefined ? String(DEV_DEFAULTS[k]) : '');
      if (cur !== String(payload[k])) out[k] = String(payload[k]);
    });
  });
  return out;
}
function devRestoreDirtyEdits(dirty) {
  if (!dirty || !Object.keys(dirty).length) return;
  var swMap = {
    DEV_THERM_ENABLE: 'swDevThermEn', DEV_CPU_ENABLE: 'swDevCpuEn', DEV_ZRAM_ENABLE: 'swDevZramEn',
    PPM_LOCK: 'devSwPpm', QCOM_CORE_CTL: 'devSwQcomCoreCtl', FAST_CHG_ENABLE: 'devSwFastChg',
    MTK_GAME_TUNE: 'devSwMtkTune', GAME_SUSTAIN_ENABLE: 'devSwGameSus', GAME_SUPPRESS_JOYOSE: 'devSwJoyose',
    SPEED_MODE_LINK: 'devSwSpeedMode', SMART_FPS_OFF: 'devSwSmartFpsOff', DDR_FLOOR_BOOST: 'devSwDdrFloor',
    QCOM_GPU_TUNE: 'devSwQcomGpuTune', QCOM_BUS_BOOST: 'devSwQcomBus', SCAN_TWEAK: 'devSwScan',
    KERNEL_TRACE_OFF: 'devSwKtraceOff', SCREEN_OFF_DEEP: 'devSwDoze'
  };
  var rangeMap = {
    THERMAL_GUARD_C: 'ds_tg', HARD_THERMAL_C: 'ds_ht', HARD_THERMAL_GAME_C: 'ds_hg',
    GAME_BATT_SUSTAIN_C: 'ds_bs', CHG_THERMAL_GAME_C: 'ds_cg'
  };
  var cpuMap = {
    BAL_PCT_BIG: ['bal', 'big'], BAL_PCT_MID: ['bal', 'mid'], BAL_PCT_LITTLE: ['bal', 'lit'],
    POW_PCT_BIG: ['pow', 'big'], POW_PCT_MID: ['pow', 'mid'], POW_PCT_LITTLE: ['pow', 'lit'],
    GAME_SUSTAIN_BIG_PCT: ['sus', 'big'], GAME_SUSTAIN_MID_PCT: ['sus', 'mid'],
    GAME_SUSTAIN_LITTLE_PCT: ['sus', 'lit'], GAME_SUSTAIN_GPU_PCT: ['sus', 'gsus']
  };
  var numMap = {
    CPU_FLOOR_MHZ: 'floor', POWERSAVE_UP_RATE_US: 'upRate', FAST_CHG_MAX_C: 'fchg',
    CHARGE_LIMIT_PCT: 'chgLim', POLL_SCREEN_ON: 'poll', POLL_SCREEN_OFF: 'offPoll',
    ZRAM_SWAPPINESS: 'zram'
  };
  Object.keys(dirty).forEach(function (k) {
    var v = dirty[k];
    if (swMap[k]) { swSet(swMap[k], v === '1'); return; }
    if (k === 'CHG_THERMAL_C') {
      if (v === '0') { devSt.ctOff = true; }
      else { devSt.ctOff = false; devSetRange('ds_ct', Number(v)); }
      return;
    }
    if (rangeMap[k]) { devSetRange(rangeMap[k], Number(v)); return; }
    if (cpuMap[k]) { devSt.cpu[cpuMap[k][0]][cpuMap[k][1]] = Number(v); return; }
    if (k === 'CPUSET_SYSBG') { devSt.cpuset = String(v); return; }
    if (numMap[k]) { devSt[numMap[k]] = Number(v); }
    /* SCREEN_OFF_POWERSAVE 等无独立 dev 控件的联动键不单独回填 */
  });
  var tgEl = document.getElementById('ds_tg');
  if (tgEl) {
    devSt.thermKey = devDetectThermKey(
      Number(document.getElementById('ds_tg').value), Number(document.getElementById('ds_ht').value),
      Number(document.getElementById('ds_hg').value), Number(document.getElementById('ds_bs').value),
      devSt.ctOff ? 0 : Number(document.getElementById('ds_ct').value),
      Number(document.getElementById('ds_cg').value));
  }
  devSyncCpuTabRanges();
  devPaintPills('devFloorPills', devSt.floor);
  devPaintPills('devCpusetPills', devSt.cpuset);
  devPaintPills('devUpRatePills', devSt.upRate);
  devPaintPills('devFchgPills', devSt.fchg);
  devPaintPills('devChgLimPills', devSt.chgLim);
  devPaintPills('devPollPills', devSt.poll);
  devPaintPills('devOffPollPills', devSt.offPoll);
  devPaintPills('devZramPills', devSt.zram);
  devRefreshSummaries();
}
window.sgDevCaptureDirty = devCaptureDirtyEdits;
window.sgDevRestoreDirty = devRestoreDirtyEdits;

function devRefreshDirty() {
  var dock = document.getElementById('devDock');
  if (!dock) return;
  var m = DEV_PAGE_META[devSt.page];
  var show = !!(devSt.open && m && m.dock && devIsPageDirty(devSt.page));
  dock.classList.toggle('on', show);
}

function devDiscardCurrentSub() {
  devSetCustom('therm', false);
  devSetCustom('cpu', false);
  devSyncFromCfg();
  toast('已放弃未保存的修改');
}

function devSyncTelemetry(d) {
  if (!d || typeof devSt === 'undefined' || !devSt) return;
  var cls = d.clusters || [];
  var toMhz = function (mhzVal, khzVal) {
    if (mhzVal !== undefined && mhzVal !== null) return Number(mhzVal) || 0;
    var k = Number(khzVal) || 0;
    return k > 10000 ? Math.round(k / 1000) : k;
  };
  var cg = document.getElementById('diagCpuGpuGrid');
  if (cg) {
    var items = [];
    for (var ci = cls.length - 1; ci >= 0; ci--) {
      var c = cls[ci];
      var curM = toMhz(c.cur_mhz, c.cur);
      var maxM = toMhz(c.max_mhz, c.scale_max);
      var hwM = toMhz(c.hw_max_mhz, c.hw_max);
      var kLbl = escHtml(window.sgClusterLabel(c, ci, cls.length, false) + ' (' + (c.id || c.policy || ('c' + ci)) + ')');
      var sLbl = escHtml('硬件上限 ' + hwM + ' MHz' + (c.gov ? (' · ' + c.gov) : ''));
      items.push('<div class="dev-mini"><span class="dev-mini-k">' + kLbl + '</span><span class="dev-mini-v">' + curM + ' / ' + maxM + ' MHz</span><span class="dev-mini-s">' + sLbl + '</span></div>');
    }
    var gTitle = escHtml(d.gpu_name ? ('GPU (' + d.gpu_name + ')') : 'GPU');
    var gSub = escHtml(d.gpu_lock > 0 ? ('锁定上限 ' + d.gpu_lock + ' MHz') : ('参考 ' + (d.gpu_ref || 0) + ' MHz'));
    items.push('<div class="dev-mini"><span class="dev-mini-k">' + gTitle + '</span><span class="dev-mini-v" id="diag_gpu">' + (d.gpu_cur || 0) + ' MHz</span><span class="dev-mini-s" id="diag_gpus">' + gSub + '</span></div>');
    cg.innerHTML = items.join('');
  }
  var etc = document.getElementById('diag_tcpu'), eth = document.getElementById('diag_thard');
  var devCpuValid = (d.temp_valid === undefined ? (Number(d.temp_cpu) >= 0) : (Number(d.temp_valid) === 1 && Number(d.temp_cpu) >= 0));
  if (etc) etc.textContent = devCpuValid ? ((d.temp_cpu || 0) + '°C') : '未知';
  if (eth) eth.textContent = '硬温控传感器 ' + (d.temp_hard || 0) + '°C' + (!devCpuValid ? ' · CPU 读数无效' : '');
  var etb = document.getElementById('diag_tbatt'), efc = document.getElementById('diag_fchg');
  if (etb) etb.textContent = (d.temp_batt || 0) + '°C';
  if (efc) efc.textContent = Number(d.fast_chg_active) === 1 ? '恒温快充加速中' : '恒温快充未激活';
  var er = document.getElementById('diag_ram'), ers = document.getElementById('diag_rams');
  if (er && d.ram_total_mb) {
    er.textContent = (d.ram_used_mb / 1024).toFixed(1) + ' / ' + (d.ram_total_mb / 1024).toFixed(1) + ' GB';
    if (ers) ers.textContent = '可用 ' + ((d.ram_total_mb - d.ram_used_mb) / 1024).toFixed(1) + ' GB';
  }
  var esw = document.getElementById('diag_swap'), esws = document.getElementById('diag_swaps');
  if (esw && d.swap_total_mb !== undefined) {
    esw.textContent = (d.swap_used_mb / 1024).toFixed(1) + ' / ' + (d.swap_total_mb / 1024).toFixed(1) + ' GB';
    if (esws) esws.textContent = 'swappiness = ' + (d.swappiness !== undefined ? d.swappiness : '--');
  }
  var efg = document.getElementById('diag_fg'), efgsrc = document.getElementById('diag_fgsrc');
  if (efg) efg.textContent = d.foreground ? String(d.foreground) : '桌面 / 未识别';
  if (efgsrc) {
    var isLsp = String(d.fgsrc || '') === 'lsp';
    efgsrc.textContent = isLsp ? 'LSPosed 实时通道' : 'dumpsys 轮询';
    efgsrc.className = 'dev-badge ' + (isLsp ? 'ok' : 'accent');
  }
  var enodes = document.getElementById('diag_nodes');
  if (enodes && d.nodes && typeof d.nodes === 'object') {
    var _caps = d.caps || {};
    var defs = [];
    if (_caps.mtk !== 0) {
      defs.push(['fpsgo_gcc', 'FPSGO GCC'], ['fpsgo_aff', 'FPSGO AFF'], ['ged_margin', 'GED Margin'], ['migt_perf', 'MIGT Perf']);
    }
    if (_caps.k70u !== 0) {
      defs.push(['a720_floor', 'A720 地板']);
    }
    if (!defs.length) {
      var _pills = [];
      _pills.push('<span class="dev-node-pill ok">CPU 拓扑: ' + cls.length + ' 簇自适应</span>');
      _pills.push('<span class="dev-node-pill' + (_caps.kgsl ? ' ok' : '') + '">GPU 后端: ' + (_caps.kgsl ? 'Adreno KGSL' : (_caps.gpu_ctrl ? 'devfreq' : '只读')) + '</span>');
      if (_caps.bypass) _pills.push('<span class="dev-node-pill ok">旁路供电: 支持</span>');
      enodes.innerHTML = _pills.join('');
    } else enodes.innerHTML = defs.map(function (it) {
      var raw = String(d.nodes[it[0]] || 'unknown|pending');
      var parts = raw.split('|');
      var st = parts[0] || 'unknown';
      var val = parts.slice(1).join('|') || '--';
      var cls = st === 'ok' ? ' ok' : (st === 'err' || st === 'fail' ? ' warn' : '');
      var lbl = st === 'ok' ? (it[1] + ': ' + val) : (it[1] + ': ' + (val === 'pending' ? '待触发' : val));
      var safeLbl = String(lbl).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
      return '<span class="dev-node-pill' + cls + '">' + safeLbl + '</span>';
    }).join('');
  }
  var sub = document.getElementById('devMenuDiagSub');
  if (sub && d.temp_cpu !== undefined) {
    sub.textContent = 'SoC ' + d.temp_cpu + '°C · 电池 ' + (d.temp_batt || 0) + '°C' + (d.swap_total_mb ? (' · ZRAM ' + (d.swap_used_mb / 1024).toFixed(1) + '/' + (d.swap_total_mb / 1024).toFixed(1) + 'G') : '');
  }
}

var _sgScrollLocked = false;
function sgSyncScrollLock() {
  var hasModal = !!document.querySelector('.picker-mask.on, .ios-mask.on, .hpop-mask.on, #sgTimeSheet.on, #sgTimeMask.on');
  var hasOverlay = !!document.querySelector('#devOverlay.on, #sgDrawerPanel.on, #xdSubPage.on, #bgSubPage.on');
  _sgScrollLocked = hasModal || hasOverlay;
  document.body.classList.toggle('sg-modal-lock', hasModal);
  document.documentElement.classList.toggle('sg-scroll-lock', _sgScrollLocked);
  document.body.classList.toggle('sg-scroll-lock', _sgScrollLocked);
}
function devOpenOverlay() {
  if (!devSt.enabled) { devOpenRisk(); return; }
  devSt.open = true;
  devGo('home');
  var ov = document.getElementById('devOverlay');
  ov.classList.add('on');
  ov.setAttribute('aria-hidden', 'false');
  sgSyncScrollLock();
}
function devCloseOverlay() {
  devSt.open = false;
  devSetCustom('therm', false);
  devSetCustom('cpu', false);
  devSyncFromCfg();
  var ov = document.getElementById('devOverlay');
  ov.classList.remove('on');
  ov.setAttribute('aria-hidden', 'true');
  document.getElementById('devDock').classList.remove('on');
  sgSyncScrollLock();
}
function devGo(page) {
  if (page === 'chg') { var _mc = document.getElementById('devMenuChg'); if (_mc && _mc.classList.contains('hw-unsupported')) return; }
  devSt.page = page;
  var _ds = document.getElementById('devScroll'); if (_ds) _ds.scrollTop = 0;
  devSetCustom('therm', false);
  devSetCustom('cpu', false);
  if (page === 'home') devSyncFromCfg();
  Array.prototype.forEach.call(document.querySelectorAll('.dev-view'), function (v) { v.classList.remove('on'); });
  var target = document.getElementById('devView_' + page);
  if (target) target.classList.add('on');
  var m = DEV_PAGE_META[page] || DEV_PAGE_META.home;
  document.getElementById('devPageTitle').textContent = m.title;
  var b = document.getElementById('devTopBadge');
  b.textContent = m.badge;
  b.className = 'dev-badge' + (m.cls ? (' ' + m.cls) : '');
  devRefreshDirty();
  var sc = document.getElementById('devScroll');
  if (sc) sc.scrollTop = 0;
  if (page === 'diag') loadStatus();
}
function devHandleBack() {
  if (!devSt.open) return false;
  if (devSt.page !== 'home') { devGo('home'); return true; }
  devCloseOverlay();
  return true;
}

function devToggleCustom(kind) {
  devSetCustom(kind, kind === 'therm' ? !devSt.customTherm : !devSt.customCpu);
}
function devSetCustom(kind, on) {
  if (kind === 'therm') {
    devSt.customTherm = on;
    var c = document.getElementById('devCardTherm'), b = document.getElementById('bDevThermCustom');
    if (c) c.classList.toggle('dev-custom-on', on);
    if (b) { b.classList.toggle('active', on); b.textContent = on ? '完成微调' : '自定义微调'; }
  } else {
    devSt.customCpu = on;
    var c2 = document.getElementById('devCardCpu'), b2 = document.getElementById('bDevCpuCustom');
    if (c2) c2.classList.toggle('dev-custom-on', on);
    if (b2) { b2.classList.toggle('active', on); b2.textContent = on ? '完成微调' : '自定义微调'; }
  }
}

/* 一键组合预设 */
function devConfirmComboPreset(key) {
  var p = DEV_COMBO_PRESETS[key];
  if (!p) return;
  openActionConfirm({
    title: '应用「' + p.name + '」预设？',
    desc: p.desc,
    confirmText: '立即应用并热重载',
    onConfirm: function () {
      devWriteBatch(p.cfg, '已应用「' + p.name + '」预设并热重载', { reportSkipped: true });
    }
  });
}

/* 强免责声明 + 5 秒倒计时 + 勾选 */
function devOpenRisk() {
  devSt.agreed = false;
  devSt.countdown = 5;
  document.getElementById('devAgreeRow').classList.remove('on');
  document.getElementById('devAgreeChk').textContent = '';
  devUpdateRiskBtn();
  devOpenMask('devRiskMask');
  clearInterval(devSt.timer);
  devSt.timer = setInterval(function () {
    devSt.countdown--;
    if (devSt.countdown <= 0) { devSt.countdown = 0; clearInterval(devSt.timer); }
    devUpdateRiskBtn();
  }, 1000);
}
function devCloseRisk() {
  clearInterval(devSt.timer);
  devCloseMask('devRiskMask');
}
function devToggleAgree() {
  devSt.agreed = !devSt.agreed;
  document.getElementById('devAgreeRow').classList.toggle('on', devSt.agreed);
  document.getElementById('devAgreeChk').textContent = devSt.agreed ? '✓' : '';
  devUpdateRiskBtn();
}
function devUpdateRiskBtn() {
  var btn = document.getElementById('bDevRiskOk');
  if (!btn) return;
  if (devSt.countdown > 0) { btn.disabled = true; btn.textContent = '请先阅读 (' + devSt.countdown + 's)'; }
  else if (!devSt.agreed) { btn.disabled = true; btn.textContent = '请先勾选同意'; }
  else { btn.disabled = false; btn.textContent = '自担风险，开启'; }
}
function devConfirmEnable() {
  if (devSt.countdown > 0 || !devSt.agreed) return;
  devCloseRisk();
  devWriteBatch({ DEV_MODE: '1' }, '已签署免责，开发者模式已开启');
}

// 属于普通设置页的平台开关：关闭开发者模式或重置开发者参数时绝不覆盖用户原设置
var DEV_SETTINGS_OWNED_KEYS = { MTK_GAME_TUNE: 1, QCOM_GPU_TUNE: 1 };

function devBuildResetPayload(keepDevMode) {
  var resetObj = {};
  Object.keys(DEV_DEFAULTS).forEach(function (k) {
    if (DEV_SETTINGS_OWNED_KEYS[k]) return;
    if (k === 'CHG_THERMAL_C' && cfgMap.DEV_THERM_ENABLE !== '1') return;
    resetObj[k] = DEV_DEFAULTS[k];
  });
  resetObj.DEV_MODE = keepDevMode ? '1' : '0';
  return resetObj;
}

function devRequestCloseMode() {
  openActionConfirm({
    title: '关闭开发者模式？',
    desc: '关闭后将立即停止所有开发者调校，并把温控、CPU 多簇、恒温充电加速、ZRAM 与开发者底层参数恢复为推荐默认值并热重载（保留设置页的平台开关）。',
    confirmText: '确认关闭并还原',
    danger: true,
    onConfirm: function () {
      var resetObj = devBuildResetPayload(false);
      devCloseOverlay();
      devWriteBatch(resetObj, '已关闭开发者模式并还原开发者默认值', { reportSkipped: true });
    }
  });
}

function devConfirmResetAll() {
  openActionConfirm({
    title: '恢复全部推荐默认值？',
    desc: '将把温控配置、CPU 多簇封顶、恒温充电加速、ZRAM 与开发者底层参数还原为出厂安全调校（开发者模式入口与设置页平台开关保持不变）。',
    confirmText: '确认恢复',
    danger: true,
    onConfirm: function () {
      var resetObj = devBuildResetPayload(true);
      devWriteBatch(resetObj, '已恢复全部开发者推荐默认值', { reportSkipped: true });
    }
  });
}

/* Scene 5 选 1 温控弹窗 */
function devOpenSceneTherm() {
  if (swGet('swDevThermEn') !== 1) return;
  devSt.tempThermKey = DEV_THERM_PRESETS[devSt.thermKey] ? devSt.thermKey : 'default';
  devRenderSceneList();
  devOpenMask('devSceneThermMask');
}
function devRenderSceneList() {
  var box = document.getElementById('devSceneList');
  box.innerHTML = Object.keys(DEV_THERM_PRESETS).map(function (k) {
    var p = DEV_THERM_PRESETS[k];
    return '<div class="dev-scene-opt' + (devSt.tempThermKey === k ? ' sel' : '') + '" data-k="' + k + '" onclick="devSt.tempThermKey=this.getAttribute(&quot;data-k&quot;);devRenderSceneList()">' +
      '<div><div style="font-size:15px;font-weight:750;' + (p.danger ? 'color:#dc2626' : '') + '">' + p.name + '</div>' +
      '<div style="font-size:11.5px;color:var(--sub);margin-top:2px">' + p.desc + '</div></div>' +
      '<div class="dev-radio"></div></div>';
  }).join('');
}
function devConfirmSceneTherm() {
  devCloseMask('devSceneThermMask');
  if (devSt.tempThermKey === 'danger') { devOpenMask('devDangerConfirmMask'); return; }
  devApplyThermPreset(devSt.tempThermKey);
}
function devApplyDangerPreset() {
  devCloseMask('devDangerConfirmMask');
  devApplyThermPreset('danger');
}
function devApplyThermPreset(k) {
  devSt.thermKey = k;
  var p = DEV_THERM_PRESETS[k];
  devSetRange('ds_tg', p.tg); devSetRange('ds_ht', p.ht); devSetRange('ds_hg', p.hg);
  devSt.ctOff = (p.ct === 0);
  devSetRange('ds_bs', p.bs); devSetRange('ds_ct', p.ct === 0 ? 45 : p.ct); devSetRange('ds_cg', p.cg);
  swSet('devSwGameSus', p.sus === 1);
  devRefreshSummaries();
  toast('已选定：' + p.name + '（点底部按钮生效）');
}
function devOnThermSlide(src) {
  ['ds_tg', 'ds_ht', 'ds_hg', 'ds_bs', 'ds_ct', 'ds_cg'].forEach(function (id) { devPaintRange(document.getElementById(id)); });
  if (src === 'ct') devSt.ctOff = false;
  devSt.thermKey = 'custom';
  devRefreshSummaries();
}

function devSwitchCpuTab(t) {
  devSt.cpuTab = t;
  ['bal', 'pow', 'sus'].forEach(function (k) {
    var el = document.getElementById('devCpuTab_' + k);
    if (el) el.classList.toggle('on', k === t);
  });
  devSyncCpuTabRanges();
  devRefreshSummaries();
}
function devSyncCpuTabRanges() {
  var c = devSt.cpu[devSt.cpuTab];
  devSetRange('ds_big', c.big); devSetRange('ds_mid', c.mid); devSetRange('ds_lit', c.lit);
  var gr = document.getElementById('devGpuSusRow');
  if (gr) gr.style.display = devSt.cpuTab === 'sus' ? 'block' : 'none';
  if (devSt.cpuTab === 'sus') devSetRange('ds_gsus', c.gsus);
}
function devOnCpuSlide() {
  var c = devSt.cpu[devSt.cpuTab];
  c.big = Number(document.getElementById('ds_big').value);
  c.mid = Number(document.getElementById('ds_mid').value);
  c.lit = Number(document.getElementById('ds_lit').value);
  if (devSt.cpuTab === 'sus') c.gsus = Number(document.getElementById('ds_gsus').value);
  ['ds_big', 'ds_mid', 'ds_lit', 'ds_gsus'].forEach(function (id) { devPaintRange(document.getElementById(id)); });
  devRefreshSummaries();
}
function devPickPill(kind, val) {
  var _pm = { floor:'devRowCpuFloor', cpuset:'devCpusetWrap', upRate:'devUpRateWrap', fchg:'devFastChgWrap', chgLim:'devChgLimitWrap', zram:'devZramWrap' };
  if (_pm[kind]) { var _pe = document.getElementById(_pm[kind]); if (_pe && _pe.classList.contains('hw-unsupported')) return; }
  devSt[kind] = (kind === 'cpuset') ? String(val) : Number(val);
  var map = {
    floor:   'devFloorPills',
    cpuset:  'devCpusetPills',
    upRate:  'devUpRatePills',
    fchg:    'devFchgPills',
    chgLim:  'devChgLimPills',
    poll:    'devPollPills',
    offPoll: 'devOffPollPills',
    zram:    'devZramPills'
  };
  devPaintPills(map[kind], devSt[kind]);
  devRefreshSummaries();
}
function devToggleSw(id) {
  var _el = document.getElementById(id); if (_el && _el.closest && _el.closest('.hw-unsupported')) return;
  haptic('light');
  var el = document.getElementById(id);
  if (el) el.classList.toggle('on');
  devRefreshSummaries();
}

function devApplyCurrentSub() {
  if (!devSt.enabled) { toast('请先开启开发者模式', 'warn'); return; }
  var btn = document.getElementById('bDevApplySub');
  if (btn && btn.disabled) return;
  var curPage = devSt.page;
  var subPayload = devStripUnsupportedPayload(devGetSubPayload(curPage));
  if (!subPayload || !devIsPageDirty(curPage)) {
    toast('当前页配置无变更', 'warn');
    return;
  }
  var payload = { DEV_MODE: '1' };
  Object.keys(subPayload).forEach(function (k) { payload[k] = subPayload[k]; });
  devWriteBatch(payload, '已保存「' + (DEV_PAGE_META[curPage].title) + '」并热重载生效', {
    btn: btn,
    origLabel: '应用当前页修改并热重载'
  }).then(function (ok) {
    if (ok && (curPage === 'therm' || curPage === 'cpu')) devSetCustom(curPage, false);
    devRefreshDirty();
  });
}

(function initDevBindings() {
  var sw = document.getElementById('swDevMode');
  if (sw) sw.onclick = function () {
    haptic('light');
    if (guardModWrite()) return;
    if (!devSt.enabled) devOpenRisk();
    else devRequestCloseMode();
  };
  var ent = document.getElementById('bEnterDevMode');
  if (ent) ent.onclick = function () { haptic('light'); devOpenOverlay(); };
  var bk = document.getElementById('bDevBack');
  if (bk) bk.onclick = function () { haptic('light'); devHandleBack(); };
  devSyncFromCfg();
})();


(function(){
  var lockTargets = Array.prototype.slice.call(document.querySelectorAll('#devOverlay, .picker-mask, .ios-mask, .hpop-mask'));
  if (typeof MutationObserver === 'function') {
    var sgScrollObs = new MutationObserver(function(){ if (typeof sgSyncScrollLock === 'function') sgSyncScrollLock(); });
    lockTargets.forEach(function(el){
      sgScrollObs.observe(el, { attributes: true, attributeFilter: ['class'] });
    });
  }
  var _sgStartY = 0;
  function _findScrollable(node, stopEl) {
    while (node && node !== stopEl && node !== document.body && node !== document.documentElement) {
      var st = window.getComputedStyle(node);
      var oy = st && st.overflowY;
      if ((oy === 'auto' || oy === 'scroll') && node.scrollHeight > node.clientHeight + 1) {
        return node;
      }
      node = node.parentElement;
    }
    return null;
  }
  function _topActiveMask() {
    var order = ['.hpop-mask.on', '.ios-mask.on', '.picker-mask.on', '#devOverlay.on'];
    for (var i = 0; i < order.length; i++) {
      var list = document.querySelectorAll(order[i]);
      if (list.length) return list[list.length - 1];
    }
    return null;
  }
  document.addEventListener('touchstart', function(e){
    if (e.touches && e.touches.length) _sgStartY = e.touches[0].clientY;
  }, { passive: true });
  document.addEventListener('touchmove', function(e){
    if (!_sgScrollLocked) return;
    if (!e.touches || !e.touches.length) return;
    var topMask = _topActiveMask();
    if (!topMask) return;
    if (!topMask.contains(e.target)) {
      if (e.cancelable) e.preventDefault();
      return;
    }
    var sc = _findScrollable(e.target, topMask);
    if (!sc) {
      if (e.cancelable) e.preventDefault();
      return;
    }
    var dy = e.touches[0].clientY - _sgStartY;
    var atTop = sc.scrollTop <= 0;
    var atBot = sc.scrollTop + sc.clientHeight >= sc.scrollHeight - 1;
    if ((dy > 0 && atTop) || (dy < 0 && atBot)) {
      if (e.cancelable) e.preventDefault();
    }
  }, { passive: false });
})();
