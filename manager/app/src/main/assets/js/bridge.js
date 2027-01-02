/* HyperServo Bridge, Toast, Theme & Tab Navigation */
var CTL = 'sh /data/adb/modules/hyperservo/bin/ctl.sh ';
var bridge = window.ksu || window.KernelSU || window.KsuJSI || null;
var MIN_REC_MOD_VER = '3.0.4';
var APP_MIN_API_VER = 2;
var APP_MAX_API_VER = 2;
var bridgeOK = !!(bridge && typeof bridge.exec === 'function');

window.sgClusterLabel = function (c, idx, total, verbose) {
  var cores = Number(c && c.cores) || 0;
  var suffix = cores > 0 ? ('×' + cores) : '';
  var base = '';
  if (total === 2) {
    var _c0Hw = Number(window._sgHwMax && window._sgHwMax.lit) || Math.round((Number(c && c.hw_max) || 0) / 1000);
    var _allBig2 = _c0Hw >= 2600;
    base = idx === 0
      ? (_allBig2 ? (verbose ? '能效/性能簇' : '性能簇') : (verbose ? '能效小核簇' : '小核'))
      : (_allBig2 ? '超大核' : '大核');
  } else if (total === 3) {
    base = idx === 0 ? (verbose ? '能效小核簇' : '小核') : (idx === 1 ? (verbose ? '大核簇' : '中核') : '超大核');
  } else if (total === 4) {
    base = idx === 0 ? '小核' : (idx === 1 ? '中核 A' : (idx === 2 ? '中核 B' : '超大核'));
  } else {
    base = (c && (c.id || c.policy)) || ('簇 ' + (idx + 1));
  }
  return suffix ? (base + ' ' + suffix) : base;
};
window.sgApplyHwCaps = function (d) {
  if (!d) return;
  if (d.soc_name) window._sgSocName = (window.HyperServoDevice && window.HyperServoDevice.resolveSocName) ? window.HyperServoDevice.resolveSocName(d.soc_name, d.device_codename) : String(d.soc_name);
  if (d.gpu_name) window._sgGpuName = String(d.gpu_name);
  if (d.caps && typeof d.caps === 'object') window._sgCaps = d.caps;
  var soc = window._sgSocName || '';
  var gpu = window._sgGpuName || '';
  var caps = window._sgCaps || null;
  var e;
  if (gpu) {
    e = document.getElementById('homeGpuTitle'); if (e) e.textContent = 'GPU · ' + gpu;
    e = document.getElementById('gpuMeterTitle'); if (e) e.textContent = 'GPU (' + gpu + ')';
    e = document.getElementById('devGpuSusSub'); if (e) e.textContent = gpu;
  }
  if (soc) {
    if (typeof DEV_PAGE_META !== 'undefined' && DEV_PAGE_META) {
      DEV_PAGE_META.home.badge = 'DEV · ' + soc;
      DEV_PAGE_META.cpu.badge = soc;
      DEV_PAGE_META.game.badge = soc;
    }
    e = document.getElementById('devTopBadge');
    if (e && (typeof devSt === 'undefined' || !devSt || devSt.page === 'home')) e.textContent = 'DEV · ' + soc;
    e = document.getElementById('devCpuSecLbl'); if (e) e.textContent = '分档位多簇封顶（' + soc + '）';
    e = document.getElementById('devGameSecLbl'); if (e) e.textContent = soc + ' 调度与稳帧';
    e = document.getElementById('drawerVerSub');
    if (e) {
      var hVerEl = document.getElementById('heroVer');
      var realV = (d && d.version && String(d.version).trim()) || (hVerEl && hVerEl.textContent && hVerEl.textContent.trim()) || '';
      if (!realV || realV === 'v—' || realV === '—') {
        var curT = e.textContent || '';
        var prevV = curT.indexOf('·') >= 0 ? curT.split('·').slice(1).join('·').trim() : '';
        realV = (prevV && prevV !== 'v—' && prevV !== '—' && prevV !== '未连接' && prevV !== '未知') ? prevV : ((typeof bridgeOK !== 'undefined' && bridgeOK) ? '未知' : '未连接');
      }
      e.textContent = soc + ' · ' + realV;
    }
  }
  if (d.clusters && d.clusters.length) {
    var cls = d.clusters;
    var fmtG = function (c) {
      var hw = Math.round((Number(c.hw_max) || 0) / 1000);
      var g = hw > 0 ? (hw / 1000).toFixed(2) + 'G' : '';
      var cn = Number(c.cores) || 0;
      return (cn && g) ? (' (' + cn + '×' + g + ')') : (g ? (' (' + g + ')') : '');
    };
    var eBig = document.getElementById('devBigLbl');
    var eMid = document.getElementById('devMidLbl');
    var eLit = document.getElementById('devLitLbl');
    var _is2AllBig = cls.length === 2 && (Number(cls[0].hw_max) || 0) >= 2600000;
    if (eLit) eLit.textContent = (_is2AllBig ? '能效/性能簇' : '能效/小核簇') + fmtG(cls[0]);
    if (eBig) eBig.textContent = (cls.length === 2 && !_is2AllBig ? '性能大核簇' : '超大核簇') + fmtG(cls[cls.length - 1]);
    var midRow = eMid && eMid.closest ? eMid.closest('.dev-param') : null;
    if (cls.length === 2) {
      if (midRow) midRow.style.display = 'none';
    } else {
      if (midRow) midRow.style.display = '';
      if (eMid) eMid.textContent = (cls.length === 4 ? '中核簇 (合并调频)' : '大核/中核簇') + fmtG(cls[1]);
    }
    var toMhz = function (c, fb) { var m = Math.round((Number(c && c.hw_max) || 0) / 1000); return m > 300 ? m : fb; };
    window._sgClusterCount = cls.length;
    window._sgHwMax = {
      big: toMhz(cls[cls.length - 1], 3400),
      mid: toMhz(cls.length >= 3 ? cls[1] : cls[0], 2850),
      lit: toMhz(cls[0], 2000)
    };
    var totalCores = 0;
    for (var ci = 0; ci < cls.length; ci++) totalCores += (Number(cls[ci].cores) || 0);
    if (totalCores < 4) totalCores = 8;
    var priCores = Number(cls[cls.length - 1].cores) || 1;
    var effCores = Number(cls[0].cores) || 0;
    var noPriEnd = Math.max(1, totalCores - priCores - 1);
    var allEnd = totalCores - 1;
    var pillEl = document.getElementById('devCpusetPills');
    if (pillEl) {
      var opts = [{ v: 'auto', t: '自动避超大核 (0-' + noPriEnd + ')' }];
      if (cls.length >= 3) {
        var effEnd = (totalCores >= 10 && cls.length >= 4) ? Math.max(1, (Number(cls[0].cores) || 2) + (Number(cls[1].cores) || 2) - 1) : Math.max(1, (effCores || 4) - 1);
        if (effEnd < noPriEnd) opts.push({ v: '0-' + effEnd, t: '0-' + effEnd + ' 仅能效核' });
      }
      opts.push({ v: '0-' + noPriEnd, t: '0-' + noPriEnd + ' 避超大核' });
      opts.push({ v: '0-' + allEnd, t: '0-' + allEnd + ' 不限制' });
      var ph = '';
      for (var oi = 0; oi < opts.length; oi++) {
        ph += '<button class="chip" data-v="' + opts[oi].v + '" onclick="devPickPill(\'cpuset\',\'' + opts[oi].v + '\')">' + opts[oi].t + '</button>';
      }
      if (pillEl._lastPh !== ph) {
        pillEl._lastPh = ph;
        pillEl.innerHTML = ph;
        if (typeof devPaintPills === 'function' && typeof devSt !== 'undefined' && devSt) {
          devPaintPills('devCpusetPills', devSt.cpuset || 'auto');
        }
      }
    }
    if (typeof devRefreshSummaries === 'function' && typeof devSt !== 'undefined' && devSt) {
      try { devRefreshSummaries(); } catch (_e) {}
    }
  }
  var maxHz = Number(d.disp_max_hz) || 0;
  if (maxHz >= 60 && maxHz <= 240) {
    window._sgDispMaxHz = maxHz;
    var sfSel = document.getElementById('selSfLock');
    if (sfSel && sfSel.options) {
      var floorHz = Math.max(maxHz, 144);
      for (var si = 0; si < sfSel.options.length; si++) {
        var ov = Number(sfSel.options[si].value) || 0;
        var over = (ov > 0 && ov > floorHz);
        sfSel.options[si].hidden = over;
        sfSel.options[si].disabled = over;
      }
    }
    var hzBtns = document.querySelectorAll('[data-rehz]');
    var btnFloorHz = Math.max(maxHz, 144);
    for (var hi = 0; hi < hzBtns.length; hi++) {
      var hv = Number(hzBtns[hi].getAttribute('data-rehz')) || 0;
      if (hv > 0) hzBtns[hi].style.display = (hv <= btnFloorHz) ? '' : 'none';
    }
  }
  if (caps) {
    var setCompat = function (id, supported, titleSel, reason) {
      var el = document.getElementById(id);
      if (!el) return;
      el.style.display = '';
      el.classList.toggle('hw-unsupported', !supported);
      if (!supported) el.setAttribute('aria-disabled', 'true');
      else el.removeAttribute('aria-disabled');

      var ctrls = el.querySelectorAll('button, input, select');
      for (var ci = 0; ci < ctrls.length; ci++) {
        var ctrl = ctrls[ci];
        if (ctrl.classList && (ctrl.classList.contains('help-q') || ctrl.classList.contains('hw-q'))) {
          continue;
        }
        if (!supported) {
          if (!ctrl.disabled) {
            ctrl.disabled = true;
            ctrl.setAttribute('data-hw-dis', '1');
          }
          if (ctrl.classList && (ctrl.classList.contains('sw') || ctrl.classList.contains('chip'))) {
            if (ctrl.classList.contains('on')) {
              ctrl.setAttribute('data-hw-was-on', '1');
              ctrl.classList.remove('on');
            }
            if (ctrl.classList.contains('sw')) ctrl.setAttribute('aria-checked', 'false');
          }
        } else {
          if (ctrl.getAttribute('data-hw-dis') === '1') {
            ctrl.disabled = false;
            ctrl.removeAttribute('data-hw-dis');
          }
          if (ctrl.getAttribute('data-hw-was-on') === '1') {
            ctrl.classList.add('on');
            ctrl.removeAttribute('data-hw-was-on');
            if (ctrl.classList.contains('sw')) ctrl.setAttribute('aria-checked', 'true');
          }
        }
      }

      var tEl = titleSel ? el.querySelector(titleSel) : (el.querySelector('.dev-t') || el.querySelector('.hw-title') || el.querySelector('.card-hd-l') || el.querySelector('.tx > b'));
      if (tEl) {
        var tag = tEl.querySelector('.hw-incompat-tag');
        var qBtn = tEl.querySelector('.hw-q');
        var hasExistingQ = !!tEl.querySelector('.help-q:not(.hw-q)');
        if (!supported) {
          if (!tag) {
            tag = document.createElement('span');
            tag.className = 'hw-incompat-tag';
            tag.textContent = '机型不兼容';
            tEl.appendChild(tag);
          }
          if (!hasExistingQ && reason) {
            if (!qBtn) {
              qBtn = document.createElement('button');
              qBtn.type = 'button';
              qBtn.className = 'help-q hw-q';
              qBtn.textContent = '?';
              qBtn.setAttribute('aria-label', '不兼容原因说明');
              tEl.appendChild(qBtn);
            }
            qBtn.onclick = (function (msg) {
              return function (ev) {
                if (ev) { ev.stopPropagation(); ev.preventDefault(); }
                if (typeof window.sgShowTipBubble === 'function') {
                  window.sgShowTipBubble(this, '机型不兼容', msg, false);
                }
              };
            })(reason);
          }
        } else {
          if (tag && tag.parentNode) tag.parentNode.removeChild(tag);
          if (qBtn && qBtn.parentNode) qBtn.parentNode.removeChild(qBtn);
        }
      }
    };
    var hideEl = function (id) { var el = document.getElementById(id); if (el) el.style.display = 'none'; };
    var hasFastChg = (caps.xm_power === 1) || (caps.sconfig !== 0) || (caps.ccl !== 0) || (caps.chg_univ === 1);
    var hasChgLim = (caps.bypass !== 0);
    var hasMtk = (caps.mtk !== 0);
    var hasQcomGpu = (caps.qcom_gpu !== 0);
    var hasDdr = (caps.ddr !== 0);
    var hasQcomBus = (caps.qcom_bus !== 0);
    var hasPpm = (caps.ppm !== 0);
    var hasQcomCore = (caps.qcom_corectl !== 0);
    var hasK70u = (caps.k70u !== 0);

    // 1. 通用/系统能力：缺失节点时置灰 + 熄灭开关 + 机型不兼容 + ? 气泡
    setCompat('cardGpuCtrl', caps.gpu_ctrl !== 0, '.card-hd-l', '当前机型未检测到可用的 GPU 调频节点（KGSL / gpufreq / GED / devfreq），模块无法接管或锁定 GPU 频率。');
    setCompat('devRowJoyose', caps.joyose !== 0, '.dev-t', '当前系统未检测到小米 Joyose 组件（com.xiaomi.joyose），无需压制。');
    setCompat('devCpusetWrap', caps.cpuset !== 0, '.hw-title', '当前内核未开放 /dev/cpuset/system-background/cpus 写入权限，无法自定义后台绑核。');
    setCompat('devUpRateWrap', caps.uprate !== 0, '.hw-title', '当前 CPU 调速器未提供可写的 up_rate_limit_us 节点，无法调节省电升频迟滞。');
    setCompat('devFastChgWrap', hasFastChg, '.dev-t', '当前机型未检测到可用的快充控制节点（xm_power / sconfig / charge_control_limit / 通用电流节点），无法在温控闭环下提速充电。');
    setCompat('devChgLimitWrap', hasChgLim, '.hw-title', '当前机型未检测到可用的停充控制节点（input_suspend / charge_disable 等），无法在指定电量暂停充电。');
    setCompat('devMenuChg', hasFastChg || hasChgLim, '.dev-t', '当前机型同时缺少温控快充节点与停充控制节点，充电管理子项均不可用。');
    setCompat('devRowSpeedMode', caps.miui !== 0, '.dev-t', '未检测到 HyperOS / MIUI 系统属性，原生性能模式联动仅支持小米系系统。');
    setCompat('devRowSmartFps', caps.miui !== 0, '.dev-t', '未检测到 HyperOS / MIUI 系统属性，智能动态刷新率开关（is_smart_fps）仅支持小米系系统。');
    setCompat('devRowKtrace', caps.ktrace !== 0, '.dev-t', '当前内核未开放 tracing_on 或 printk 可写节点，无法执行内核追踪与日志降噪。');
    setCompat('devZramWrap', caps.zram !== 0, '.dev-t', '当前内核未开放 /proc/sys/vm/swappiness 可写权限，无法接管 ZRAM 压缩倾向。');

    // 2. 跨平台互斥项智能合一：只展示当前芯片对应的那一行，另一家芯片的专属项直接隐藏，避免满屏发灰
    //    若芯片已识别为高通骁龙但 3 项节点均缺失，回退展示骁龙置灰行，避免误显天玑行
    /* 用缓存 soc/gpu（上方已由 d 更新）而非 d 原字段：caps 重放只带 caps 时
     * d.soc_name/gpu_name 为空，kgsl=0 的骁龙机会误判非骁龙、翻回天玑行。 */
    var isQcomSoc = /snapdragon|qualcomm|sm\d{4}|adreno/i.test(String(soc || '') + ' ' + String(gpu || '')) || (caps.kgsl !== 0);

    // 2a. 设置页 & 开发者游戏页：平台游戏引擎联动 (MTK vs 骁龙 Adreno)
    if (hasMtk) {
      setCompat('rowMtkTune', true, '.tx > b');
      setCompat('devRowMtkTune', true, '.dev-t');
      hideEl('rowQcomGpuTune');
      hideEl('devRowQcomGpuTune');
    } else if (hasQcomGpu) {
      hideEl('rowMtkTune');
      hideEl('devRowMtkTune');
      setCompat('rowQcomGpuTune', true, '.tx > b');
      setCompat('devRowQcomGpuTune', true, '.dev-t');
    } else if (isQcomSoc) {
      hideEl('rowMtkTune');
      hideEl('devRowMtkTune');
      setCompat('rowQcomGpuTune', false, '.tx > b', '当前骁龙机型未开放可写的 Adreno KGSL 调优节点（throttling / bus_split / idle_timer）。');
      setCompat('devRowQcomGpuTune', false, '.dev-t', '当前骁龙机型未开放可写的 Adreno KGSL 调优节点（throttling / bus_split / idle_timer）。');
    } else {
      setCompat('rowMtkTune', false, '.tx > b', '当前机型未检测到天玑（FPSGO/GED/MIGT）或骁龙（Adreno KGSL）专属游戏调优节点。');
      setCompat('devRowMtkTune', false, '.dev-t', '当前机型未检测到天玑（FPSGO/GED/MIGT）或骁龙（Adreno KGSL）专属游戏调优节点。');
      hideEl('rowQcomGpuTune');
      hideEl('devRowQcomGpuTune');
    }

    // 2b. 开发者游戏页：内存总线带宽地板 (天玑 dvfsrc vs 骁龙 bus_dcvs)
    if (hasDdr) {
      setCompat('devRowDdrFloor', true, '.dev-t');
      hideEl('devRowQcomBus');
    } else if (hasQcomBus) {
      hideEl('devRowDdrFloor');
      setCompat('devRowQcomBus', true, '.dev-t');
    } else if (isQcomSoc) {
      hideEl('devRowDdrFloor');
      setCompat('devRowQcomBus', false, '.dev-t', '当前骁龙机型未开放可写的 bus_dcvs DDR/LLCC 内存总线调频节点。');
    } else {
      setCompat('devRowDdrFloor', false, '.dev-t', '当前机型未检测到天玑 dvfsrc 或骁龙 bus_dcvs 内存总线调频节点。');
      hideEl('devRowQcomBus');
    }

    // 2c. 开发者 CPU 核心护栏：单机型专属 K70U 护栏非对应机型隐藏；平台核心护栏 (MTK PPM vs 骁龙 core_ctl) 智能合一
    var cpuFloorEl = document.getElementById('devRowCpuFloor');
    if (cpuFloorEl) cpuFloorEl.style.display = hasK70u ? '' : 'none';
    var ppmEl = document.getElementById('devRowPpmLock');
    var qCoreEl = document.getElementById('devRowQcomCoreCtl');
    if (hasPpm) {
      setCompat('devRowPpmLock', true, '.dev-t');
      hideEl('devRowQcomCoreCtl');
      if (ppmEl) {
        ppmEl.style.marginTop = hasK70u ? '12px' : '0';
        ppmEl.style.borderTop = hasK70u ? '1px solid var(--line)' : 'none';
      }
    } else if (!isQcomSoc) {
      /* 非骁龙机 caps.ppm=0（节点不存在/不可读，如 K70U 无 hard_userlimit）：
       * PPM_LOCK 行置灰明示不兼容，不能被 core_ctl 行顶替隐藏后假装可用；
       * core_ctl 节点若存在仍单独展示。保存侧 filter 会跳过置灰的 PPM_LOCK。 */
      setCompat('devRowPpmLock', false, '.dev-t', '当前机型未检测到可读写的 PPM 节点（/proc/ppm/policy/hard_userlimit_max_cpu_freq），PPM 第二道锁不生效，模块会自动跳过。');
      if (ppmEl) {
        ppmEl.style.marginTop = hasK70u ? '12px' : '0';
        ppmEl.style.borderTop = hasK70u ? '1px solid var(--line)' : 'none';
      }
      if (hasQcomCore) {
        setCompat('devRowQcomCoreCtl', true, '.dev-t');
        if (qCoreEl) {
          qCoreEl.style.marginTop = '12px';
          qCoreEl.style.borderTop = '1px solid var(--line)';
        }
      } else {
        hideEl('devRowQcomCoreCtl');
      }
    } else if (hasQcomCore) {
      hideEl('devRowPpmLock');
      setCompat('devRowQcomCoreCtl', true, '.dev-t');
      if (qCoreEl) {
        qCoreEl.style.marginTop = hasK70u ? '12px' : '0';
        qCoreEl.style.borderTop = hasK70u ? '1px solid var(--line)' : 'none';
      }
    } else if (isQcomSoc) {
      hideEl('devRowPpmLock');
      setCompat('devRowQcomCoreCtl', false, '.dev-t', '当前骁龙机型未开放可写的 core_ctl/min_cpus 核心护栏节点。');
      if (qCoreEl) {
        qCoreEl.style.marginTop = hasK70u ? '12px' : '0';
        qCoreEl.style.borderTop = hasK70u ? '1px solid var(--line)' : 'none';
      }
    } else {
      setCompat('devRowPpmLock', false, '.dev-t', '当前机型未检测到天玑 PPM 或骁龙 core_ctl 核心护栏节点。');
      hideEl('devRowQcomCoreCtl');
      if (ppmEl) {
        ppmEl.style.marginTop = hasK70u ? '12px' : '0';
        ppmEl.style.borderTop = hasK70u ? '1px solid var(--line)' : 'none';
      }
    }
    var hLbl = document.getElementById('devHyperSecLbl');
    if (hLbl) hLbl.textContent = (caps.ddr !== 0 || caps.qcom_bus !== 0) ? 'HyperOS 与内存总线联动' : 'HyperOS 系统联动';
    var fcD = document.getElementById('devFastChgDesc');
    if (fcD) fcD.textContent = hasFastChg
      ? '三层通用自动切换（HyperOS xm_power → sconfig/ccl → 通用电流提速），低于目标温度提速，超温/充满/拔线立即还原'
      : '当前机型未检测到可用的快充控制节点（xm_power / sconfig / charge_control_limit / 通用电流节点），无法开启';
    if (typeof syncGpuCtrlUI === 'function') {
      try { syncGpuCtrlUI(); } catch (_e) {}
    }
    if (typeof devRefreshSummaries === 'function') {
      try { devRefreshSummaries(); } catch (_e) {}
    }
  }
};


/* 桥接队列分级（beta.2）：原生是单条持久 su 通道（suLock 串行），JS 侧单飞排队不损失并行度，
 * 换来可控顺序：保存/切档 high > 普通 > telemetry/last_apply 轮询 low；
 * high 入队时取消尚未派发的 telemetry（在飞的一条无法取消，靠 opBusy 暂停后续轮询）；
 * JS 超时计时从派发到原生起算（排队时间不计），且比原生预算多 3s 回调余量，避免排队误报 TIMEOUT。 */
var _execQueue = [], _execRunning = null, _execSeq = 0;
function _execPrio(cmd, opts) {
  if (opts && opts.priority === 'high') return 3;
  if (opts && opts.priority === 'low') return 0;
  if (/(^| )telemetry( |$)/.test(String(cmd || ''))) return 0;
  return 2;
}
function cancelQueuedExec(tag) {
  var n = 0;
  for (var i = _execQueue.length - 1; i >= 0; i--) {
    if (_execQueue[i].tag === tag) {
      var it = _execQueue.splice(i, 1)[0];
      var e = new Error('CANCELLED'); e.code = 'CANCELLED';
      it.reject(e);
      n++;
    }
  }
  return n;
}
window.cancelQueuedExec = cancelQueuedExec;
function _pumpExec() {
  if (_execRunning || !_execQueue.length) return;
  var best = 0;
  for (var i = 1; i < _execQueue.length; i++) {
    if (_execQueue[i].prio > _execQueue[best].prio) best = i;
  }
  var item = _execQueue.splice(best, 1)[0];
  _execRunning = item;
  _dispatchExec(item);
}
function _dispatchExec(item) {
  var cb = '_hs_' + Math.random().toString(36).slice(2);
  var settled = false, timer = null;
  function slotDone() {
    if (timer) { clearTimeout(timer); timer = null; }
    try { delete window[cb]; } catch (e) {}
    if (_execRunning === item) _execRunning = null;
    _pumpExec();
  }
  function finish(res) { if (settled) return; settled = true; slotDone(); item.resolve(res); }
  function fail(e) { if (settled) return; settled = true; slotDone(); item.reject(e); }
  window[cb] = function (a, b, c) {
    if (a && typeof a === 'object') return finish(a);
    if (typeof a === 'string' && b === undefined && c === undefined) {
      try { return finish(JSON.parse(a)); } catch (e) { return finish({ errno: 0, stdout: a, stderr: '' }); }
    }
    finish({ errno: Number(a) || 0, stdout: b || '', stderr: c || '' });
  };
  /* 计时从派发（原生开始执行）起算；+3s 为原生 watchdog 到期后回调余量 */
  timer = setTimeout(function () { fail(new Error('TIMEOUT')); }, item.budget + 3000);
  try {
    var r = bridge.exec(item.cmd, JSON.stringify({ timeout: item.budget }), cb);
    if (r && typeof r.then === 'function') {
      r.then(function (x) { finish(typeof x === 'string' ? { errno: 0, stdout: x } : x); },
             function (e) { fail(e); });
    }
  } catch (e) { fail(e); }
}
function exec(cmd, opts) {
  if (!bridgeOK) return Promise.reject(new Error('NO_BRIDGE'));
  var prio = _execPrio(cmd, opts);
  if (prio >= 3) cancelQueuedExec('telemetry');
  return new Promise(function (resolve, reject) {
    _execQueue.push({
      seq: ++_execSeq, cmd: cmd, prio: prio,
      tag: (opts && opts.tag) || '',
      budget: (opts && opts.timeout) || 9000,
      resolve: resolve, reject: reject
    });
    _pumpExec();
  });
}
function execOk(r) {
  if (!r) return false;
  var rc = (r.errno !== undefined) ? Number(r.errno) : ((r.code !== undefined) ? Number(r.code) : 0);
  return rc === 0;
}
function execErrMsg(r, fallback) {
  var err = r ? String(r.stderr || '').trim() : '';
  if (err) return err;
  var out = r ? String(r.stdout || '').trim() : '';
  if (out) {
    var lines = out.split(/\r?\n/).map(function (s) { return s.trim(); }).filter(Boolean);
    if (lines.length > 1) return lines[lines.length - 1];
    return out;
  }
  return fallback || '命令执行失败';
}
var _toastTimer = null;
function toast(t, kind) {
  var msg = String(t == null ? '' : t).trim();
  if (!msg) return;
  var el = document.getElementById('topToast');
  var tx = document.getElementById('topToastTx');
  if (el && tx) {
    var k = kind || '';
    if (!k) {
      if (/失败|错误|异常|未找到|无 Root|受限/.test(msg)) k = 'err';
      else if (/无变更|请先|未保存|放弃|跳过|提示/.test(msg)) k = 'warn';
      else if (/已保存|已生效|已开启|已关闭|已恢复|已还原|已复制|已导出|成功|通过|完成/.test(msg)) k = 'ok';
    }
    var outMsg = (typeof window.sgTr === 'function') ? window.sgTr(msg) : msg;
    el.className = 'top-toast' + (k ? (' ' + k) : '');
    tx.textContent = outMsg;
    void el.offsetWidth;
    el.classList.add('on');
    clearTimeout(_toastTimer);
    _toastTimer = setTimeout(function () { el.classList.remove('on'); }, k === 'loading' ? 20000 : 2200);
    return;
  }
  try { if (bridge && bridge.toast) bridge.toast((typeof window.sgTr === 'function') ? window.sgTr(msg) : msg); } catch (e) {}
}
function toastLoading(t) { toast(t || '执行中，请稍候…', 'loading'); }
function hideToast() {
  clearTimeout(_toastTimer);
  var el = document.getElementById('topToast');
  if (el) el.classList.remove('on');
}
function setSaveBtnState(btn, state, origLabel) {
  if (!btn) return;
  if (!btn.dataset.origLabel) btn.dataset.origLabel = origLabel || btn.textContent || '保存';
  clearTimeout(btn._saveResetTimer);
  if (state === 'loading') {
    btn.disabled = true;
    btn.classList.remove('saved');
    btn.classList.add('saving');
    btn.innerHTML = '<span class="btn-spin"></span>' + ((typeof window.sgTr === 'function') ? window.sgTr('保存并重载中…') : '保存并重载中…');
  } else if (state === 'saved') {
    btn.disabled = true;
    btn.classList.remove('saving');
    btn.classList.add('saved');
    btn.textContent = '✓ 已生效';
    btn._saveResetTimer = setTimeout(function () {
      btn.disabled = false;
      btn.classList.remove('saved', 'saving');
      btn.textContent = btn.dataset.origLabel;
    }, 1200);
  } else {
    btn.disabled = false;
    btn.classList.remove('saved', 'saving');
    btn.textContent = btn.dataset.origLabel;
  }
}
function haptic(kind) { try { if (bridge && typeof bridge.haptic === 'function') bridge.haptic(kind || 'light'); } catch (e) {} }
function copyToClipboard(text, okMsg) {
  var s = String(text || '');
  try {
    if (bridge && typeof bridge.copyText === 'function' && bridge.copyText(s)) {
      toast(okMsg || '已复制');
      return;
    }
  } catch (e) {}
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(s).then(function () { toast(okMsg || '已复制'); }).catch(function () {
      try {
        var ta = document.createElement('textarea');
        ta.value = s; ta.style.position = 'fixed'; ta.style.opacity = '0';
        document.body.appendChild(ta); ta.select();
        var ok = document.execCommand('copy');
        document.body.removeChild(ta);
        toast(ok ? (okMsg || '已复制') : '复制失败');
      } catch (e2) { toast('复制失败'); }
    });
    return;
  }
  try {
    var ta = document.createElement('textarea');
    ta.value = s; ta.style.position = 'fixed'; ta.style.opacity = '0';
    document.body.appendChild(ta); ta.select();
    var ok = document.execCommand('copy');
    document.body.removeChild(ta);
    toast(ok ? (okMsg || '已复制') : '复制失败');
  } catch (e3) { toast('复制失败'); }
}
function escHtml(s) { return String(s || '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;'); }
function isValidPkg(pkg) { return /^[A-Za-z0-9._-]+$/.test(pkg || ''); }
function lines(s) { return (s || '').split('\n'); }

/* 主题 */
function pref(k, d) {
  var fk = 'hs_' + k;
  try {
    if (bridge && typeof bridge.getPref === 'function') {
      var nv = bridge.getPref(fk, '__HS_UNSET__');
      if (nv !== '__HS_UNSET__') return nv;
      var lv = null;
      try { lv = localStorage.getItem(fk); } catch (e2) {}
      if (lv !== null) {
        try { bridge.setPref(fk, lv); } catch (e3) {}
        return lv;
      }
      return d;
    }
  } catch (e) {}
  try { var v = localStorage.getItem(fk); return v === null ? d : v; } catch (e) { return d; }
}
function prefSet(k, v) {
  var fk = 'hs_' + k, sv = String(v);
  try { if (bridge && typeof bridge.setPref === 'function') bridge.setPref(fk, sv); } catch (e) {}
  try { localStorage.setItem(fk, sv); } catch (e) {}
}
var LINK_DOWNLOAD = 'https://leaves-body.github.io/HyperServo/#download';
var LINK_GUIDE = 'https://leaves-body.github.io/HyperServo/';
var LINK_COOLAPK = 'https://www.coolapk.com/u/31566767';
var LINK_GITHUB = 'https://github.com/leaves-body';
function openExternal(url) {
  if (!url) { toast('链接暂未配置，请提供链接后写入'); return; }
  try {
    if (bridge && typeof bridge.openUrl === 'function') { bridge.openUrl(url); return; }
  } catch (e) {}
  window.open(url, '_blank');
}
var nativeSystemDark = null;
function isSystemDark() {
  if (typeof nativeSystemDark === 'boolean') return nativeSystemDark;
  return !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
}
window.__hsSystemTheme = function (isDark) {
  nativeSystemDark = !!isDark;
  if (themeMode === 'auto') applyTheme('auto');
};
function applyTheme(mode) {
  themeMode = (mode === 'dark' || mode === 'light') ? mode : 'auto';
  var html = document.documentElement;
  var isDark = themeMode === 'dark' || (themeMode === 'auto' && isSystemDark());
  html.classList.add('sg-theme-swap');
  if (themeMode === 'dark' || themeMode === 'light') html.dataset.theme = themeMode;
  else if (typeof nativeSystemDark === 'boolean') html.dataset.theme = nativeSystemDark ? 'dark' : 'light';
  else delete html.dataset.theme;
  void html.offsetHeight;
  requestAnimationFrame(function () {
    requestAnimationFrame(function () {
      html.classList.remove('sg-theme-swap');
    });
  });
  var selT = document.getElementById('selTheme');
  if (selT && selT.value !== themeMode) selT.value = themeMode;
  var thBtns = document.querySelectorAll('#obThemeSeg button');
  for (var i = 0; i < thBtns.length; i++) {
    thBtns[i].classList.toggle('on', thBtns[i].getAttribute('data-th') === themeMode);
  }
  try { if (bridge && typeof bridge.setThemeBar === 'function') bridge.setThemeBar(!!isDark); } catch (e) {}
  if (typeof setObThemeIcon === 'function') setObThemeIcon();
}
var themeMode = pref('theme', 'auto');
applyTheme(themeMode);
var _selTheme = document.getElementById('selTheme');
if (_selTheme) {
  _selTheme.onchange = function () {
    prefSet('theme', this.value);
    applyTheme(this.value);
  };
}
function applyMotion(on) {
  var flag = (on !== '0' && on !== false);
  document.documentElement.dataset.motion = flag ? 'on' : 'off';
  var swM = document.getElementById('swMotion');
  if (swM) swM.classList.toggle('on', flag);
}
applyMotion(pref('ui_motion', '1'));
var _swMotion = document.getElementById('swMotion');
if (_swMotion) {
  _swMotion.onclick = function () {
    var next = !this.classList.contains('on');
    prefSet('ui_motion', next ? '1' : '0');
    applyMotion(next);
    haptic('light');
    toast(next ? '已开启高级微交互动效' : '已切换极简零动画');
  };
}
if (window.matchMedia) {
  var _mqDark = window.matchMedia('(prefers-color-scheme: dark)');
  if (_mqDark.addEventListener) {
    _mqDark.addEventListener('change', function () { if (themeMode === 'auto') applyTheme('auto'); });
  }
}

/* 切页 */
var PAGE_META = {
  home: ['HyperServo', 'Xiaomi'],
  debug: ['调试', '实时遥测 · GPU 限频 · 分应用规则'],
  logs: ['日志', '模块写入记录与场景切档历史'],
  settings: ['设置', '温控阈值 · 省电规则 · 维护']
};
var curTab = 'home';
var _TAB_IDX = { home: 0, debug: 1, logs: 2, settings: 3 };
function switchTab(pg) {
  if (curTab === pg && document.getElementById('pg-' + pg) && document.getElementById('pg-' + pg).classList.contains('on')) return;
  curTab = pg;
  Array.prototype.forEach.call(document.querySelectorAll('.tab'), function (b) { b.classList.toggle('on', b.dataset.pg === pg); });
  if (typeof window.__hsSyncDockLens === 'function') {
    window.__hsSyncDockLens(pg);
  } else {
    var lens = document.getElementById('dockLens');
    if (lens) lens.style.transform = 'translate3d(' + ((_TAB_IDX[pg] || 0) * 100) + '%,0,0)';
  }
  Array.prototype.forEach.call(document.querySelectorAll('.page'), function (p) { p.classList.toggle('on', p.id === 'pg-' + pg); });
  document.getElementById('pgTitle').textContent = PAGE_META[pg][0];
  document.getElementById('pgSub').textContent = PAGE_META[pg][1];
  if (typeof obPrefState !== 'undefined' && obPrefState.lang !== 'zh-CN' && typeof sgApplyAppI18n === 'function') sgApplyAppI18n(obPrefState.lang);
  if (pg !== 'settings') document.getElementById('saveBar').classList.remove('on');
  window.scrollTo(0, 0);
  if (bridgeOK) {
    if (pg === 'home') loadStatus();
    if (pg === 'debug') { loadStatus(); loadApps(); gpuStatus(); }
    if (pg === 'logs') loadLog();
    if (pg === 'settings') { if (!diffKeys().length) loadCfgPage(); refreshDirty(); }
  }
}
Array.prototype.forEach.call(document.querySelectorAll('.tab'), function (b) { b.onclick = function (ev) { if (window.__hsDockPointerOwned) { if (ev) ev.preventDefault(); return; } if (curTab !== b.dataset.pg) haptic('light'); switchTab(b.dataset.pg); }; });

var PROF_CN = { auto: '自动', balanced: '均衡', powersave: '省电', steady: '游戏稳帧', game_sustain: '游戏稳帧', performance: '性能' };
function profCn(k) { return PROF_CN[k] || k || '—'; }
var lastFgPkg = '', tempHist = [];



window.parseBatchReloadResult = function (r) {
  var out = (r && r.stdout) || '';
  var err = (r && r.stderr) || '';
  var rc = r ? (r.errno !== undefined ? Number(r.errno) : (r.code !== undefined ? Number(r.code) : 0)) : -1;
  var allOut = (out + '\n' + err).trim();
  var mSave = out.match(/^SAVE_STATUS=(\S+)/m);
  var mApply = out.match(/^APPLY_STATUS=(\S+)/m);
  var mReason = out.match(/^APPLY_REASON=(.+)$/m);
  var saveSt = mSave ? mSave[1] : '';
  var applySt = mApply ? mApply[1] : '';
  var reason = mReason ? mReason[1].trim() : '';

  if (rc === 3 || saveSt === 'rollback_failed' || allOut.indexOf('ROLLBACK_ERR') >= 0) {
    return { phase: 'rollback_err', saved: false, detail: reason || allOut || '回滚异常' };
  }
  if (rc === 2 || (allOut.indexOf('CFG_SAVED') >= 0 && allOut.indexOf('DAEMON_ERR') >= 0)) {
    return { phase: 'daemon_err', saved: true, reason: reason || '守护进程启动失败', detail: allOut };
  }
  if (rc === 4 || (allOut.indexOf('CFG_SAVED') >= 0 && allOut.indexOf('APPLY_ERR') >= 0)) {
    return { phase: 'apply_err', saved: true, reason: reason || '固定档位立即应用失败', detail: allOut };
  }
  if (rc === 0 && (out.indexOf('COMMIT_OK') >= 0 || saveSt === 'ok')) {
    if (applySt === 'disabled' || out.indexOf('APPLY_SKIP disabled') >= 0) {
      return { phase: 'saved_not_applied', saved: true, reason: reason || '模块当前已停用', detail: allOut };
    }
    if (applySt === 'unsupported' || out.indexOf('APPLY_SKIP unsupported') >= 0) {
      return { phase: 'saved_not_applied', saved: true, reason: reason || '当前设备不匹配', detail: allOut };
    }
    if (applySt === 'pending' || out.indexOf('APPLY_PENDING') >= 0) {
      return { phase: 'apply_pending', saved: true, reason: reason || '实时参数待守护下轮同步', detail: allOut };
    }
    if (applySt === 'failed') {
      return { phase: 'apply_err', saved: true, reason: reason || '重新应用失败', detail: allOut };
    }
    if (applySt === 'ok' || out.indexOf('APPLY_OK') >= 0) {
      return { phase: 'ok', saved: true, reason: '', detail: allOut };
    }
    /* beta.2 异步重载：仅落盘确认（SAVE_STATUS=ok/COMMIT_OK）而无应用确认时按 pending 处理，
     * 由调用方轮询 last_apply 状态文件确认生效，绝不假报已生效 */
    return { phase: 'apply_pending', saved: true, reason: reason || '后台重载生效中', detail: allOut };
  }
  if (rc === 0 && out.indexOf('用法:') >= 0) {
    return { phase: 'legacy_usage', saved: false, detail: allOut };
  }
  return { phase: 'save_err', saved: false, reason: reason || allOut || '配置提交失败，已回滚原配置', detail: allOut };
};

/* ===== beta.2 保存异步化：轮询模块 last_apply 状态文件 =====
 * 模块侧约定：/data/adb/hyperservo/last_apply（与模块 RUNDIR 一致），
 * 内容含 ok/fail + 时间 + 原因。解析容忍 key=value / JSON / 首词 ok|fail 三种形态。
 * 读不到/无新时间戳时降级为 apply_pending（未确认），不假报成功。 */
var LAST_APPLY_CMD = 'cat /data/adb/hyperservo/last_apply 2>/dev/null';
function parseLastApply(text) {
  var raw = String(text || '').trim();
  if (!raw) return { status: 'unknown', tsMs: 0, reason: '' };
  var status = '', ts = 0, reason = '';
  if (raw.charAt(0) === '{') {
    try {
      var j = JSON.parse(raw);
      status = String(j.status || j.state || j.result || '').toLowerCase();
      ts = Number(j.ts || j.time || j.timestamp || j.epoch || 0) || 0;
      reason = String(j.reason || j.detail || j.msg || '');
    } catch (e) {}
  }
  if (!status) {
    var mSt = raw.match(/(?:^|\n)\s*(?:LAST_APPLY|APPLY_STATUS|STATUS|STATE|RESULT)\s*[=:]\s*(\S+)/i);
    if (mSt) status = mSt[1].toLowerCase();
  }
  if (!status) {
    var mFirst = raw.match(/^(ok|fail|failed|error|pending|running)\b/i);
    if (mFirst) status = mFirst[1].toLowerCase();
  }
  if (!ts) {
    var mTs = raw.match(/(?:^|[\s\n])(?:TS|TIME|TIMESTAMP|EPOCH)\s*[=:]\s*(\d{9,13})/i);
    if (mTs) ts = Number(mTs[1]) || 0;
    else {
      var mNum = raw.match(/\b(\d{13}|\d{10})\b/);
      if (mNum) ts = Number(mNum[1]) || 0;
    }
  }
  if (!reason) {
    var mRe = raw.match(/(?:^|\n)\s*(?:APPLY_REASON|REASON|DETAIL|MSG)\s*[=:]\s*(.+)$/im);
    if (mRe) reason = mRe[1].trim();
  }
  if (!status && /\bAPPLY_OK\b/.test(raw)) status = 'ok';
  if (!status && /\bAPPLY_(ERR|FAIL|FAILED)\b/.test(raw)) status = 'fail';
  if (status === 'success' || status === 'applied' || status === 'done') status = 'ok';
  if (status === 'failed' || status === 'error' || status === 'err') status = 'fail';
  if (status === 'running') status = 'pending';
  if (status !== 'ok' && status !== 'fail' && status !== 'pending') status = 'unknown';
  var tsMs = ts > 0 ? (ts < 100000000000 ? ts * 1000 : ts) : 0;
  return { status: status, tsMs: tsMs, reason: reason };
}
window.parseLastApply = parseLastApply;
/* 轮询直至出现不早于 sinceMs 的 ok/fail；超时/读不到返回 apply_pending 未确认。
 * opts: {sinceMs, deadlineMs=25000, intervalMs=1200, execFn(测试注入)} */
function pollLastApply(opts) {
  opts = opts || {};
  var sinceMs = Number(opts.sinceMs) || 0;
  var deadlineMs = Number(opts.deadlineMs) || 25000;
  var intervalMs = Number(opts.intervalMs) || 1200;
  var execFn = opts.execFn || function () {
    return exec(LAST_APPLY_CMD, { timeout: 4000, priority: 'low', tag: 'last_apply' });
  };
  var isCancelled = typeof opts.isCancelled === 'function' ? opts.isCancelled : null;
  var start = Date.now();
  return new Promise(function (resolve) {
    var finished = false;
    var timer = null;
    function done(res) {
      if (!finished) {
        finished = true;
        if (timer) { clearTimeout(timer); timer = null; }
        resolve(res);
      }
    }
    function scheduleNext() {
      if (finished) return;
      if (isCancelled && isCancelled()) return done({ phase: 'cancelled', saved: true, verified: false, reason: '' });
      timer = setTimeout(attempt, intervalMs);
    }
    function attempt() {
      timer = null;
      if (finished) return;
      if (isCancelled && isCancelled()) return done({ phase: 'cancelled', saved: true, verified: false, reason: '' });
      execFn().then(function (r) {
        if (finished || (isCancelled && isCancelled())) return done({ phase: 'cancelled', saved: true, verified: false, reason: '' });
        var out = (r && r.stdout) || '';
        var rc = r ? (r.errno !== undefined ? Number(r.errno) : (r.code !== undefined ? Number(r.code) : 0)) : -1;
        var st = (rc === 0) ? parseLastApply(out) : { status: 'unknown', tsMs: 0, reason: '' };
        /* 秒级时间戳截断最多早 1s，放宽 1.5s；更早的视为上次保存的残留，不采信 */
        var fresh = st.tsMs > 0 && st.tsMs >= sinceMs - 1500;
        if (fresh && st.status === 'ok') return done({ phase: 'ok', saved: true, verified: true, reason: st.reason || '' });
        if (fresh && st.status === 'fail') return done({ phase: 'apply_err', saved: true, verified: true, reason: st.reason || '后台重载失败' });
        if (Date.now() - start >= deadlineMs) {
          return done({ phase: 'apply_pending', saved: true, verified: false, reason: '后台生效状态未确认（last_apply 未更新）' });
        }
        scheduleNext();
      }).catch(function () {
        if (finished || (isCancelled && isCancelled())) return done({ phase: 'cancelled', saved: true, verified: false, reason: '' });
        if (Date.now() - start >= deadlineMs) {
          return done({ phase: 'apply_pending', saved: true, verified: false, reason: '后台生效状态未确认（last_apply 读取失败）' });
        }
        scheduleNext();
      });
    }
    attempt();
  });
}
window.pollLastApply = pollLastApply;
var _lastApplyWatchSeq = 0;
/* 保存落盘后后台确认：仅最新一次保存的结果回调，并立即终止旧轮询避免叠加 */
function watchLastApply(sinceMs, handlers) {
  var seq = ++_lastApplyWatchSeq;
  handlers = handlers || {};
  return pollLastApply({ sinceMs: sinceMs, isCancelled: function () { return seq !== _lastApplyWatchSeq; } }).then(function (res) {
    if (seq !== _lastApplyWatchSeq) return res;
    if (res.phase === 'ok' && handlers.onOk) handlers.onOk(res);
    else if (res.phase === 'apply_err' && handlers.onFail) handlers.onFail(res);
    else if (handlers.onUnknown) handlers.onUnknown(res);
    return res;
  });
}
window.watchLastApply = watchLastApply;


/* Lightweight anchored popover bubble for ? help & hardware incompatibility hints */
(function initTipBubble() {
  var _el = null, _anchor = null, _bound = false;
  function ensureEl() {
    if (_el) return _el;
    _el = document.createElement('div');
    _el.id = 'hsTipBubble';
    _el.className = 'hs-tip-bubble';
    _el.setAttribute('role', 'tooltip');
    _el.innerHTML = '<div class="hs-tip-arrow"></div><div class="hs-tip-t"></div><div class="hs-tip-b"></div>';
    document.body.appendChild(_el);
    if (!_bound) {
      _bound = true;
      document.addEventListener('click', function (e) {
        if (!_el || !_el.classList.contains('on')) return;
        if (_el.contains(e.target) || (_anchor && _anchor.contains(e.target))) return;
        window.sgHideTipBubble();
      }, true);
      window.addEventListener('scroll', function () { window.sgHideTipBubble(); }, true);
      window.addEventListener('resize', function () { window.sgHideTipBubble(); });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape') window.sgHideTipBubble(); });
    }
    return _el;
  }
  window.sgHideTipBubble = function () {
    if (_el) _el.classList.remove('on');
    _anchor = null;
  };
  window.sgShowTipBubble = function (anchorEl, title, content, isHtml) {
    var box = ensureEl();
    if (_anchor === anchorEl && box.classList.contains('on')) {
      window.sgHideTipBubble();
      return;
    }
    _anchor = anchorEl;
    var tEl = box.querySelector('.hs-tip-t');
    var bEl = box.querySelector('.hs-tip-b');
    var arrow = box.querySelector('.hs-tip-arrow');
    if (title) { tEl.textContent = title; tEl.style.display = ''; }
    else { tEl.style.display = 'none'; }
    if (isHtml) bEl.innerHTML = content || '';
    else bEl.textContent = content || '';
    box.classList.remove('top', 'bottom', 'on');
    box.style.left = '12px';
    box.style.top = '12px';
    var rect = (anchorEl && anchorEl.getBoundingClientRect) ? anchorEl.getBoundingClientRect() : { left: window.innerWidth / 2, right: window.innerWidth / 2, top: 80, bottom: 80, width: 0, height: 0 };
    var bw = box.offsetWidth || 260;
    var bh = box.offsetHeight || 80;
    var vw = window.innerWidth || 360;
    var vh = window.innerHeight || 640;
    var cx = rect.left + rect.width / 2;
    var left = Math.max(12, Math.min(vw - bw - 12, cx - bw / 2));
    var placeBelow = (vh - rect.bottom) >= (bh + 18) || rect.top < (bh + 18);
    var top = placeBelow ? (rect.bottom + 9) : Math.max(12, rect.top - bh - 9);
    box.style.left = Math.round(left) + 'px';
    box.style.top = Math.round(top) + 'px';
    box.classList.add(placeBelow ? 'bottom' : 'top');
    var arrowLeft = Math.max(14, Math.min(bw - 24, cx - left - 5));
    arrow.style.left = Math.round(arrowLeft) + 'px';
    requestAnimationFrame(function () { box.classList.add('on'); });
  };
})();




/* Chromium WebView 液态玻璃 SDF 贴图 + 纯 rAF 弹簧无色水滴透镜（1.22x 克制膨胀 · 零闪烁） */
(function initWebLiquidGlassDock() {
  var dock = document.getElementById('mainDock');
  var lens = document.getElementById('dockLens');
  var lensRest = document.getElementById('dockLensRest');
  var lensDrop = document.getElementById('dockLensDrop');
  var flt = document.getElementById('lg-dock-refract');
  var fe = document.getElementById('lgDockMapImg');
  if (!dock || !lens) return;

  window.__hsDockPointerOwned = true;
  var tabs = Array.prototype.slice.call(dock.querySelectorAll('.tab'));
  var tabKeys = ['home', 'debug', 'logs', 'settings'];
  var PAD = 4;
  var EXPAND_MAX = 1.22;

  dock.addEventListener('contextmenu', function (e) { e.preventDefault(); });
  dock.addEventListener('selectstart', function (e) { e.preventDefault(); });

  function buildDockMap() {
    if (!flt || !fe) return;
    var r = dock.getBoundingClientRect();
    var w = Math.round(r.width) || 298;
    var h = Math.round(r.height) || 55;
    if (w < 40 || h < 20) return;
    var radius = Math.round(h / 2);
    var bezel = 20;
    var c = document.createElement('canvas');
    c.width = w; c.height = h;
    var ctx = c.getContext('2d');
    if (!ctx) return;
    var img = ctx.createImageData(w, h);
    var d = img.data;
    var hx = w / 2, hy = h / 2;
    var bx = Math.max(0, hx - radius), by = Math.max(0, hy - radius);

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var px = x - hx, py = y - hy;
        var qx = Math.abs(px) - bx, qy = Math.abs(py) - by;
        var ox = Math.max(qx, 0), oy = Math.max(qy, 0);
        var outside = Math.hypot(ox, oy);
        var inside = Math.min(Math.max(qx, qy), 0);
        var sdf = outside + inside - radius;
        var dx = 0, dy = 0;
        if (sdf <= 0) {
          var nx = 0, ny = 0;
          if (ox > 0 || oy > 0) {
            var len = Math.hypot(ox, oy) || 1;
            nx = (px >= 0 ? 1 : -1) * (ox / len);
            ny = (py >= 0 ? 1 : -1) * (oy / len);
          } else if (qx > qy) {
            nx = px >= 0 ? 1 : -1;
          } else {
            ny = py >= 0 ? 1 : -1;
          }
          var dist = -sdf;
          if (dist < bezel) {
            var t = dist / bezel;
            var mag = Math.pow(1 - t, 1.85) * 0.92 + 0.08;
            dx = -nx * mag; dy = -ny * mag;
          } else {
            dx = -(px / hx) * 0.04; dy = -(py / hy) * 0.04;
          }
        }
        var idx = (y * w + x) * 4;
        d[idx] = Math.max(0, Math.min(255, Math.round(128 + dx * 127)));
        d[idx + 1] = Math.max(0, Math.min(255, Math.round(128 + dy * 127)));
        d[idx + 2] = 128;
        d[idx + 3] = 255;
      }
    }
    ctx.putImageData(img, 0, 0);
    flt.setAttribute('width', String(w));
    flt.setAttribute('height', String(h));
    fe.setAttribute('width', String(w));
    fe.setAttribute('height', String(h));
    fe.setAttribute('href', c.toDataURL('image/png'));
  }

  var st = { x: 0, vx: 0, tx: 0, sx: 1, vsx: 0, tsx: 1, sy: 1, vsy: 0, tsy: 1, drop: 0, tdrop: 0 };
  var rafRunning = false, lastFrameT = 0;
  var isPressed = false, activePtrId = null, hoverIdx = 0;
  var lastPtrX = 0, lastPtrT = 0, ptrVel = 0;

  var lastLensW = 0;
  function slotWidth() {
    var cw = dock.clientWidth || 326;
    var w = Math.max(1, (cw - PAD * 2) / 4);
    if (w !== lastLensW) { lastLensW = w; lens.style.width = w.toFixed(2) + 'px'; }
    return w;
  }

  function applyVisuals() {
    lens.style.transform = 'translate3d(' + st.x.toFixed(2) + 'px,0,0) scale(' + st.sx.toFixed(4) + ',' + st.sy.toFixed(4) + ')';
    if (lensDrop) lensDrop.style.opacity = st.drop.toFixed(3);
    if (lensRest) lensRest.style.opacity = (1 - st.drop * 0.94).toFixed(3);
  }

  function snapImmediate(idx) {
    var w = slotWidth();
    st.x = st.tx = idx * w; st.vx = 0;
    st.sx = st.tsx = 1; st.vsx = 0;
    st.sy = st.tsy = 1; st.vsy = 0;
    st.drop = st.tdrop = 0;
    applyVisuals();
  }

  function startSpring() {
    if (rafRunning) return;
    rafRunning = true;
    lastFrameT = performance.now();
    requestAnimationFrame(stepSpring);
  }

  function stepSpring(now) {
    var dt = Math.min(0.032, Math.max(0.004, (now - lastFrameT) / 1000));
    lastFrameT = now;

    if (document.documentElement.dataset.motion === 'off') {
      st.x = st.tx; st.vx = 0;
      st.sx = st.tsx; st.vsx = 0;
      st.sy = st.tsy; st.vsy = 0;
      st.drop = st.tdrop;
      applyVisuals();
      rafRunning = false;
      return;
    }

    var kX = isPressed ? 520 : 320;
    var dX = isPressed ? 34 : 23;
    var kS = 340, dS = 22;

    st.vx += ((st.tx - st.x) * kX - st.vx * dX) * dt;
    st.x += st.vx * dt;

    st.vsx += ((st.tsx - st.sx) * kS - st.vsx * dS) * dt;
    st.sx += st.vsx * dt;

    st.vsy += ((st.tsy - st.sy) * kS - st.vsy * dS) * dt;
    st.sy += st.vsy * dt;

    st.drop += (st.tdrop - st.drop) * Math.min(1, dt * 18);

    if (isPressed) {
      ptrVel *= Math.pow(0.08, dt);
      var stretch = Math.min(0.10, Math.abs(ptrVel) * 0.09);
      st.tsx = (EXPAND_MAX * 0.96) + stretch;
      st.tsy = EXPAND_MAX - stretch * 0.45;
    }

    applyVisuals();

    var settled = !isPressed &&
      Math.abs(st.tx - st.x) < 0.08 && Math.abs(st.vx) < 0.2 &&
      Math.abs(st.tsx - st.sx) < 0.002 && Math.abs(st.vsx) < 0.02 &&
      Math.abs(st.tsy - st.sy) < 0.002 && Math.abs(st.vsy) < 0.02 &&
      Math.abs(st.tdrop - st.drop) < 0.005;

    if (settled) {
      st.x = st.tx; st.vx = 0;
      st.sx = st.tsx; st.vsx = 0;
      st.sy = st.tsy; st.vsy = 0;
      st.drop = st.tdrop;
      applyVisuals();
      rafRunning = false;
      return;
    }
    requestAnimationFrame(stepSpring);
  }

  function updateTabHighlight(idx) {
    hoverIdx = idx;
    var activeI = _TAB_IDX[curTab] || 0;
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].classList.toggle('under-lens', isPressed && i === idx);
      tabs[i].classList.toggle('on', i === (isPressed ? idx : activeI));
    }
  }

  window.__hsSyncDockLens = function (pg) {
    var idx = _TAB_IDX[pg] || 0;
    if (isPressed) return;
    st.tx = idx * slotWidth();
    st.tsx = 1; st.tsy = 1; st.tdrop = 0;
    updateTabHighlight(idx);
    startSpring();
  };

  dock.addEventListener('pointerdown', function (e) {
    if (e.button !== 0) return;
    e.preventDefault();
    isPressed = true;
    activePtrId = e.pointerId;
    try { dock.setPointerCapture(activePtrId); } catch (_) {}

    var r = dock.getBoundingClientRect();
    var w = slotWidth();
    var maxX = Math.max(0, (dock.clientWidth || r.width) - PAD * 2 - w);
    var relX = e.clientX - r.left - PAD;
    var targetX = Math.max(0, Math.min(maxX, relX - w / 2));

    lastPtrX = targetX;
    lastPtrT = performance.now();
    ptrVel = 0;

    st.tx = targetX;
    st.tsx = EXPAND_MAX * 0.96;
    st.tsy = EXPAND_MAX;
    st.tdrop = 1;

    var idx = Math.max(0, Math.min(3, Math.floor(relX / w)));
    if (idx !== (_TAB_IDX[curTab] || 0)) haptic('light');
    updateTabHighlight(idx);
    startSpring();
  });

  dock.addEventListener('pointermove', function (e) {
    if (!isPressed || e.pointerId !== activePtrId) return;
    var r = dock.getBoundingClientRect();
    var w = slotWidth();
    var maxX = Math.max(0, (dock.clientWidth || r.width) - PAD * 2 - w);
    var relX = e.clientX - r.left - PAD;
    var targetX = Math.max(0, Math.min(maxX, relX - w / 2));

    var now = performance.now();
    var dt = Math.max(4, now - lastPtrT);
    var v = (targetX - lastPtrX) / dt;
    ptrVel = ptrVel * 0.55 + v * 0.45;
    lastPtrX = targetX;
    lastPtrT = now;

    st.tx = targetX;
    var idx = Math.max(0, Math.min(3, Math.round(targetX / w)));
    if (idx !== hoverIdx) {
      haptic('light');
      updateTabHighlight(idx);
    }
    startSpring();
  });

  function finishDrag(cancelled) {
    if (!isPressed) return;
    isPressed = false;
    activePtrId = null;
    ptrVel = 0;
    var targetIdx = cancelled ? (_TAB_IDX[curTab] || 0) : hoverIdx;
    var targetPg = tabKeys[targetIdx] || 'home';
    st.tx = targetIdx * slotWidth();
    st.tsx = 1; st.tsy = 1; st.tdrop = 0;
    if (!cancelled && targetPg !== curTab) {
      switchTab(targetPg);
    } else {
      updateTabHighlight(targetIdx);
    }
    startSpring();
  }

  dock.addEventListener('pointerup', function (e) {
    if (e.pointerId === activePtrId) finishDrag(false);
  });
  dock.addEventListener('pointercancel', function () { finishDrag(true); });

  requestAnimationFrame(function () {
    buildDockMap();
    snapImmediate(_TAB_IDX[curTab] || 0);
  });
  var resizeTimer = 0;
  window.addEventListener('resize', function () {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () {
      buildDockMap();
      if (!isPressed) snapImmediate(_TAB_IDX[curTab] || 0);
    }, 120);
  });
})();
