/* HyperServo Device, SoC & Cluster Platform Helpers */
(function() {
  /* ==================== 1. Extensible Device Name Interface ==================== */
  var DEVICE_CATALOG = {
    // Xiaomi 18 / 17 / 15S / 15 / 14 / 13 / 12 / 11
    'venice': 'Xiaomi 18',
    'hongkong': 'Xiaomi 18 Pro',
    'madrid': 'Xiaomi 18 Pro Max',
    'lhasa': 'Xiaomi 18 Fold',
    'pudding': 'Xiaomi 17',
    'pandora': 'Xiaomi 17 Pro',
    'popsicle': 'Xiaomi 17 Pro Max',
    'byron': 'Xiaomi 17 Max',
    'nezha': 'Xiaomi 17 Ultra',
    'dijun': 'Xiaomi 15S Pro',
    '25042pn24c': 'Xiaomi 15S Pro',
    'dada': 'Xiaomi 15',
    '24129pn74c': 'Xiaomi 15',
    '24129pn74g': 'Xiaomi 15',
    'haotian': 'Xiaomi 15 Pro',
    '24101pn0cc': 'Xiaomi 15 Pro',
    'xuanyuan': 'Xiaomi 15 Ultra',
    '25010pn30c': 'Xiaomi 15 Ultra',
    '25010pn30g': 'Xiaomi 15 Ultra',
    'houji': 'Xiaomi 14',
    '23127pn0cc': 'Xiaomi 14',
    '23127pn0cg': 'Xiaomi 14',
    'shennong': 'Xiaomi 14 Pro',
    '23116pn5bc': 'Xiaomi 14 Pro',
    'aurora': 'Xiaomi 14 Ultra',
    '24030pn60c': 'Xiaomi 14 Ultra',
    '24030pn60g': 'Xiaomi 14 Ultra',
    'degas': 'Xiaomi 14T',
    'fuxi': 'Xiaomi 13',
    '2211133c': 'Xiaomi 13',
    '2211133g': 'Xiaomi 13',
    'nuwa': 'Xiaomi 13 Pro',
    '2210132c': 'Xiaomi 13 Pro',
    'ishtar': 'Xiaomi 13 Ultra',
    '2304fpn6dc': 'Xiaomi 13 Ultra',
    'aristotle': 'Xiaomi 13T',
    'thor': 'Xiaomi 12S Ultra',
    'unicorn': 'Xiaomi 12S Pro',
    'mayfly': 'Xiaomi 12S',
    'zeus': 'Xiaomi 12 Pro',
    'daumier': 'Xiaomi 12 Pro 天玑版',
    'cupid': 'Xiaomi 12',
    'psyche': 'Xiaomi 12X',
    'plato': 'Xiaomi 12T',
    'venus': 'Xiaomi 11',
    'star': 'Xiaomi 11 Pro / Ultra',
    'haydn': 'Xiaomi 11i / K40 Pro',
    // MIX & Civi
    'bixi': 'Xiaomi MIX Flip 2',
    'ruyi': 'Xiaomi MIX Flip',
    'goku': 'Xiaomi MIX Fold 4',
    'babylon': 'Xiaomi MIX Fold 3',
    'zizhan': 'Xiaomi MIX Fold 2',
    'cetus': 'Xiaomi MIX Fold',
    'odin': 'Xiaomi MIX 4',
    'luming': 'Xiaomi Civi 5 Pro',
    'chenfeng': 'Xiaomi Civi 4 Pro',
    'yuechu': 'Xiaomi Civi 3',
    'ziyi': 'Xiaomi Civi 2',
    'mona': 'Xiaomi Civi',
    // Pad 系列
    'yupei': 'Xiaomi Pad 8',
    'piano': 'Xiaomi Pad 8 Pro',
    'jinghu': 'Xiaomi Pad 7 Ultra',
    'muyu': 'Xiaomi Pad 7 Pro',
    'uke': 'Xiaomi Pad 7',
    'sheng': 'Xiaomi Pad 6S Pro',
    'yudi': 'Xiaomi Pad 6 Max',
    'liuqin': 'Xiaomi Pad 6 Pro',
    'pipa': 'Xiaomi Pad 6',
    'dagu': 'Xiaomi Pad 5 Pro 12.4',
    'elish': 'Xiaomi Pad 5 Pro',
    'nabu': 'Xiaomi Pad 5',
    'yili': 'REDMI K Pad 2',
    'turner': 'REDMI K Pad',
    'dizi': 'Redmi Pad Pro',
    'ruan': 'Redmi Pad Pro 5G',
    'xun': 'Redmi Pad SE',
    'yunluo': 'Redmi Pad',
    // REDMI K 系列
    'athens': 'REDMI K100',
    'songyuan': 'REDMI K100 Pro Max',
    'warsaw': 'REDMI K90 Ultra',
    'myron': 'REDMI K90 Pro Max',
    'prague': 'REDMI K90 Max',
    'annibale': 'REDMI K90',
    'dali': 'REDMI K80 Ultra',
    'miro': 'REDMI K80 Pro',
    '24122rkc7c': 'REDMI K80 Pro',
    'zorn': 'REDMI K80',
    '24117rk2cc': 'REDMI K80',
    'rothko': 'REDMI K70 Ultra',
    '2407frk8ec': 'REDMI K70 Ultra',
    'manet': 'REDMI K70 Pro',
    '23117rk66c': 'REDMI K70 Pro',
    'vermeer': 'REDMI K70',
    '23113rkc6c': 'REDMI K70',
    'duchamp': 'REDMI K70E',
    '2311drk48c': 'REDMI K70E',
    'corot': 'REDMI K60 Ultra',
    '23078rkd5c': 'REDMI K60 Ultra',
    'socrates': 'REDMI K60 Pro',
    'mondrian': 'REDMI K60',
    'rembrandt': 'Redmi K60E',
    'diting': 'Redmi K50 Ultra',
    'matisse': 'Redmi K50 Pro',
    'rubens': 'Redmi K50',
    'ingres': 'Redmi K50G',
    'munch': 'Redmi K40S',
    'alioth': 'Redmi K40',
    'ares': 'Redmi K40 游戏增强版',
    'apollo': 'Redmi K30S Ultra',
    'lmi': 'Redmi K30 Pro',
    // REDMI Turbo & Note 系列
    'dash': 'REDMI Turbo 5 Max',
    'klee': 'REDMI Turbo 5',
    'onyx': 'REDMI Turbo 4 Pro',
    'rodin': 'REDMI Turbo 4',
    'peridot': 'REDMI Turbo 3',
    '24069ra21c': 'REDMI Turbo 3',
    'amethyst': 'Redmi Note 14 Pro+',
    'malachite': 'Redmi Note 14 Pro',
    'beryl': 'Redmi Note 14',
    'zircon': 'Redmi Note 13 Pro+',
    'garnet': 'Redmi Note 13 Pro',
    'gold': 'Redmi Note 13',
    'sapphire': 'Redmi Note 13 4G',
    'sapphiren': 'Redmi Note 13 4G',
    'marble': 'Redmi Note 12 Turbo',
    '23049rad8c': 'Redmi Note 12 Turbo',
    'pearl': 'Redmi Note 12T Pro',
    'ruby': 'Redmi Note 12 Pro / Pro+',
    'tapas': 'Redmi Note 12 4G',
    'topaz': 'Redmi Note 12 4G NFC',
    'xaga': 'Redmi Note 11T Pro',
    '22041216c': 'Redmi Note 11T Pro',
    'xagapro': 'Redmi Note 11T Pro+',
    '22041216uc': 'Redmi Note 11T Pro+',
    'pissarro': 'Redmi Note 11 Pro / Pro+',
    'chopin': 'Redmi Note 10 Pro 5G',
    // POCO 专属代号（同硬件与国行共享代号的已覆盖）
    'emerald': 'POCO M6 Pro'
  };
  var currentDeviceName = 'Xiaomi';
  try {
    var _cachedDev = localStorage.getItem('sg_last_device_name');
    if (_cachedDev && _cachedDev.trim()) currentDeviceName = _cachedDev.trim();
  } catch (e) {}

  function resolveDeviceName(info) {
    if (!info) return currentDeviceName;
    if (typeof info === 'string') {
      var key = info.trim().toLowerCase();
      return DEVICE_CATALOG[key] || info.trim() || currentDeviceName;
    }
    if (info.name && String(info.name).trim()) return String(info.name).trim();
    var cKey = info.codename ? String(info.codename).trim().toLowerCase() : '';
    if (cKey && DEVICE_CATALOG[cKey]) return DEVICE_CATALOG[cKey];
    var mKey = info.model ? String(info.model).trim().toLowerCase() : '';
    if (mKey && DEVICE_CATALOG[mKey]) return DEVICE_CATALOG[mKey];
    if (info.model && String(info.model).trim()) return String(info.model).trim();
    if (info.codename && String(info.codename).trim()) return String(info.codename).trim();
    return currentDeviceName;
  }

  function applyDeviceNameUI(name) {
    currentDeviceName = name || 'Xiaomi';
    try { localStorage.setItem('sg_last_device_name', currentDeviceName); } catch (e) {}
    try {
      if (typeof PAGE_META !== 'undefined' && PAGE_META && PAGE_META.home) {
        PAGE_META.home[1] = currentDeviceName;
      }
    } catch (e) {}
    var sub = document.getElementById('pgSub');
    if (sub && (typeof curTab === 'undefined' || curTab === 'home')) {
      sub.textContent = currentDeviceName;
    }
    var devEl = document.getElementById('infoDevice');
    if (devEl) devEl.textContent = currentDeviceName;
    var obLead = document.getElementById('obWelcomeLead');
    if (obLead) obLead.textContent = currentDeviceName + ' · HyperOS 澎湃调度伴侣';
    var drwDev = document.getElementById('drawerDevSub');
    if (drwDev) drwDev.textContent = currentDeviceName;
  }

  function resolveSocName(raw, codename) {
    var src = String(raw || '').trim();
    var up = src.toUpperCase();
    var code = String(codename || '').trim().toLowerCase();
    if (/SM8975/.test(up)) return '骁龙 8 Elite Gen 6 Pro';
    if (/SM8950/.test(up)) return '骁龙 8 Elite Gen 6';
    if (/SM8850|CANOE/.test(up)) return '骁龙 8 Elite Gen 5';
    if (/SM8750|\bSUN\b/.test(up)) return '骁龙 8 至尊版';
    if (/SM8735/.test(up)) return '骁龙 8s Gen 4';
    if (/SM8650|PINEAPPLE/.test(up)) return '骁龙 8 Gen 3';
    if (/SM8635|CLIFFS/.test(up)) return '骁龙 8s Gen 3';
    if (/SM8550|KALAMA/.test(up)) return '骁龙 8 Gen 2';
    if (/SM8475|CAPE/.test(up)) return '骁龙 8+ Gen 1';
    if (/SM8450|TARO/.test(up)) return '骁龙 8 Gen 1';
    if (/SM8350|LAHAINA/.test(up)) return '骁龙 888';
    if (/SM8250|KONA/.test(up)) return '骁龙 870 / 865';
    if (/SM7675/.test(up)) return '骁龙 7+ Gen 3';
    if (/SM7475|UKEE/.test(up)) return '骁龙 7+ Gen 2';
    if (/SM7550|CROW/.test(up)) return '骁龙 7 Gen 3';
    if (/SM7450|DIWALI/.test(up)) return '骁龙 7 Gen 1';
    if (/SM7635|VOLCANO/.test(up)) return '骁龙 7s Gen 3';
    if (/SM6450/.test(up)) return '骁龙 6 Gen 1';
    if (/SM7435/.test(up)) return '骁龙 7s Gen 2';
    if (/PARROT/.test(up)) return '骁龙 7s Gen 2 / 6 Gen 1';
    if (/SM7325/.test(up)) return '骁龙 778G';
    if (/SM6375/.test(up)) return '骁龙 695';
    if (/SM6225/.test(up)) return '骁龙 685 / 680';
    if (/SM4450/.test(up)) return '骁龙 4 Gen 2';
    if (/XRING.*O3/.test(up)) return '玄戒 O3';
    if (/XRING.*O2/.test(up)) return '玄戒 O2';
    if (/XRING|O1_ASIC|^O1$/.test(up) || code === 'dijun' || code === 'jinghu') return '玄戒 O1';
    if (/MT6993/.test(up)) return '天玑 9500';
    if (/MT6991/.test(up)) return (code === 'dali' || code === 'turner' || code === 'yili') ? '天玑 9400+' : '天玑 9400';
    if (/MT6989/.test(up)) return (code === 'rothko' || /K70 Ultra/i.test(currentDeviceName)) ? '天玑 9300+' : '天玑 9300';
    if (/MT6985/.test(up)) return '天玑 9200+';
    if (/MT6983/.test(up)) return '天玑 9000';
    if (/MT6899/.test(up)) return '天玑 8400-Ultra';
    if (/MT6897/.test(up)) return '天玑 8300-Ultra';
    if (/MT6896/.test(up)) return '天玑 8200-Ultra';
    if (/MT6895/.test(up)) return '天玑 8100';
    if (/MT6893/.test(up)) return '天玑 1200';
    if (/MT6886/.test(up)) return '天玑 7200-Ultra';
    if (/MT6878/.test(up)) return '天玑 7300-Ultra';
    if (/MT6877/.test(up)) return '天玑 1080';
    if (/MT6855/.test(up)) return '天玑 7025-Ultra';
    if (/MT6835/.test(up)) return '天玑 6300 / 6100+';
    if (/MT6833/.test(up)) return '天玑 6080 / 810';
    if (/MT6789/.test(up)) return 'Helio G99-Ultra';
    return src;
  }

  window.HyperServoDevice = {
    catalog: DEVICE_CATALOG,
    register: function(key, fullName) {
      if (key && fullName) DEVICE_CATALOG[String(key).trim().toLowerCase()] = String(fullName).trim();
    },
    set: function(info) {
      applyDeviceNameUI(resolveDeviceName(info));
      return currentDeviceName;
    },
    getName: function() { return currentDeviceName; },
    resolveSocName: resolveSocName
  };
  // Native Android MainActivity.kt bridge alias (mirrors window.__hsInsets)
  window.__hsDevice = function(nameOrObj, codename, model) {
    if (typeof nameOrObj === 'object' && nameOrObj !== null) return window.HyperServoDevice.set(nameOrObj);
    return window.HyperServoDevice.set({ name: nameOrObj, codename: codename, model: model });
  };
  applyDeviceNameUI(currentDeviceName);

  /* ==================== 2. Plan A Shared-Element S-Morph Launch ==================== */
  var timers = [];
  function clearTimers() { while (timers.length) clearTimeout(timers.pop()); }

  window.playPlanAMorph = function(slowFactor, seamless) {
    clearTimers();
    var k = slowFactor || 2;
    var homeTab = document.querySelector('.dock .tab[data-pg="home"]');
    if (homeTab && !homeTab.classList.contains('on')) homeTab.click();
    window.scrollTo(0, 0);

    var bg = document.getElementById('sgSplashBg');
    var fly = document.getElementById('sgFlyLayer');
    var halo = document.getElementById('sgFlyHalo');
    var icon = document.getElementById('sgMorphIcon');
    var card = document.getElementById('sgMorphCard');
    var svg = document.getElementById('sgMorphSvg');
    var title = document.getElementById('sgSplashTitle');
    var heroStage = document.getElementById('heroStage');
    var heroTile = document.getElementById('heroTile');
    var heroAnimTarget = heroStage || heroTile;
    var heroLogo = document.querySelector('#heroTile .hero-s-logo');
    var hdr = document.getElementById('mainHdr');
    var home = document.getElementById('pg-home');
    var dock = document.getElementById('mainDock');

    var cascadeEls = [];
    if (hdr) cascadeEls.push(hdr);
    if (home) {
      Array.prototype.forEach.call(home.children, function(el) {
        if (el.id === 'verCompatBar' || el.id === 'heroTile' || el.id === 'heroStage' || (el.id === 'conflictBanner' && el.style.display === 'none')) return;
        cascadeEls.push(el);
      });
    }

    bg.className = 'show';
    fly.className = 'show';
    halo.className = 'sg-fly-halo';
    card.className = '';
    svg.className = '';
    svg.style.color = '#ffffff';
    svg.style.transition = '';
    title.className = '';
    icon.style.transition = 'none';
    icon.style.transform = 'translate3d(0, 0, 0) scale(1)';

    if (heroStage) { heroStage.classList.remove('sg-home-pre', 'sg-home-in', 'sg-home-hero-pre', 'sg-home-hero-in'); heroStage.style.transitionDelay = ''; }
    if (heroTile) { heroTile.classList.remove('sg-home-hero-pre', 'sg-home-hero-in'); heroTile.style.transitionDelay = ''; }
    cascadeEls.forEach(function(el) { el.classList.remove('sg-home-pre', 'sg-home-in'); el.style.transitionDelay = ''; });
    if (dock) { dock.style.opacity = '0'; dock.style.transform = 'translateY(20px)'; dock.style.transition = 'none'; }
    if (heroLogo) { heroLogo.classList.remove('sg-landed'); heroLogo.style.opacity = '0'; }

    void icon.offsetWidth;
    if (seamless) {
      // 无缝接管原生圆角启动图：卡片与 S 已处于满尺寸态，两帧上屏后立即揭开原生遮罩
      card.classList.add('steady');
      svg.classList.add('steady');
      requestAnimationFrame(function () {
        requestAnimationFrame(function () {
          try { if (window.ksu && typeof window.ksu.onFirstPaint === 'function') window.ksu.onFirstPaint(); } catch (e) {}
          halo.classList.add('pop');
          title.classList.add('enter');
        });
      });
    } else {
      halo.classList.add('pop');
      card.classList.add('enter');
      svg.classList.add('draw');
      title.classList.add('enter');
    }

    if (heroAnimTarget) heroAnimTarget.classList.add('sg-home-hero-pre');
    cascadeEls.forEach(function(el) { el.classList.add('sg-home-pre'); });

    var takeoffMs = Math.round((seamless ? 420 : 500) * k);
    var flightMs = Math.round(680 * k);

    timers.push(setTimeout(function() {
      var dx = 0, dy = 0, sc = 1.15, targetColor = '#16a34a';
      if (heroLogo) {
        if (heroAnimTarget) heroAnimTarget.classList.remove('sg-home-hero-pre');
        var fromR = svg.getBoundingClientRect();
        var toR = heroLogo.getBoundingClientRect();
        if (heroAnimTarget) { heroAnimTarget.classList.add('sg-home-hero-pre'); void heroAnimTarget.offsetWidth; }
        if (toR.width > 0 && fromR.width > 0) {
          dx = (toR.left + toR.width / 2) - (fromR.left + fromR.width / 2);
          dy = (toR.top + toR.height / 2) - (fromR.top + fromR.height / 2);
          sc = toR.width / fromR.width;
        }
        var cs = window.getComputedStyle(heroLogo);
        if (cs && cs.color) targetColor = cs.color;
      }

      bg.style.transition = 'opacity ' + Math.round(360 * k) + 'ms cubic-bezier(0.16, 1, 0.3, 1)';
      bg.classList.add('fade');
      halo.classList.remove('pop');
      halo.classList.add('out');
      title.classList.remove('enter');
      title.classList.add('out');
      card.classList.remove('enter');
      card.classList.add('dissolve');

      svg.style.transition = 'color ' + Math.round(280 * k) + 'ms cubic-bezier(0.16, 1, 0.3, 1)';
      svg.style.color = targetColor;
      icon.style.transition = 'transform ' + flightMs + 'ms cubic-bezier(0.16, 1, 0.3, 1)';
      icon.style.transform = 'translate3d(' + dx.toFixed(1) + 'px, ' + dy.toFixed(1) + 'px, 0) scale(' + sc.toFixed(3) + ')';

      if (heroAnimTarget) {
        heroAnimTarget.style.transitionDelay = '0ms';
        heroAnimTarget.classList.add('sg-home-hero-in');
        heroAnimTarget.classList.remove('sg-home-hero-pre');
      }
      cascadeEls.forEach(function(el, idx) {
        el.style.transitionDelay = Math.round((30 + idx * 45) * k) + 'ms';
        el.classList.add('sg-home-in');
        el.classList.remove('sg-home-pre');
      });
      if (dock) {
        dock.style.transition = 'opacity ' + Math.round(280 * k) + 'ms ease ' + Math.round(40 * k) + 'ms, transform ' + Math.round(340 * k) + 'ms cubic-bezier(0.22, 1.15, 0.36, 1) ' + Math.round(40 * k) + 'ms';
        dock.style.opacity = '1';
        dock.style.transform = 'translateY(0)';
      }
    }, takeoffMs));

    timers.push(setTimeout(function() {
      if (heroLogo) { heroLogo.style.opacity = '1'; heroLogo.classList.add('sg-landed'); }
      fly.className = '';
      bg.className = '';
    }, takeoffMs + flightMs - Math.round(16 * k)));

    timers.push(setTimeout(function() {
      if (heroStage) { heroStage.classList.remove('sg-home-in', 'sg-home-hero-in'); heroStage.style.transitionDelay = ''; }
      if (heroTile) { heroTile.classList.remove('sg-home-hero-in'); heroTile.style.transitionDelay = ''; }
      cascadeEls.forEach(function(el) { el.classList.remove('sg-home-in'); el.style.transitionDelay = ''; });
      if (heroLogo) heroLogo.classList.remove('sg-landed');
      if (dock) { dock.style.transition = ''; dock.style.transform = ''; dock.style.opacity = ''; }
    }, takeoffMs + flightMs + Math.round(450 * k)));
  };

  /* ==================== 3. Toggle-First Custom Background & HyperOS Sliders ==================== */
  var K_ON = 'hs_custom_bg_on', K_IMG = 'hs_custom_bg_img', K_BLUR = 'hs_custom_bg_blur', K_ALPHA = 'hs_custom_bg_alpha', K_SCRIM = 'hs_custom_bg_scrim';
  function lsGet(k, d) { try { var v = localStorage.getItem(k); return v === null ? d : v; } catch (e) { return d; } }
  function lsSet(k, v) { try { localStorage.setItem(k, String(v)); } catch (e) {} }
  function lsDel(k) { try { localStorage.removeItem(k); } catch (e) {} }
  function syncRangePct(el) {
    if (!el) return;
    var min = parseFloat(el.min) || 0, max = parseFloat(el.max) || 100, val = parseFloat(el.value) || 0;
    el.style.setProperty('--pct', (max > min ? ((val - min) / (max - min)) * 100 : 0).toFixed(1) + '%');
  }

  function applyBgState(enabled, dataUrl, blurPx, alphaPct, scrimPct) {
    var root = document.documentElement;
    var layer = document.getElementById('sgBgLayer');
    var sw = document.getElementById('swCustomBg');
    var panel = document.getElementById('bgPanelBody');
    var thumb = document.getElementById('bgThumb');
    var tag = document.getElementById('bgStatusTag');
    var title = document.getElementById('bgMetaTitle');
    var sub = document.getElementById('bgMetaSub');
    var clearBtn = document.getElementById('bClearBg');
    var tuneBtn = document.getElementById('bToggleBgTune');
    var tuneSummary = document.getElementById('bgTuneSummary');
    var tuneWrap = document.getElementById('bgTuneWrap');

    if (sw) sw.classList.toggle('on', !!enabled);
    if (panel) panel.style.display = enabled ? '' : 'none';
    if (tuneSummary) tuneSummary.textContent = '模糊 ' + blurPx + 'px · 不透明 ' + alphaPct + '%';

    root.style.setProperty('--sg-bg-blur', blurPx + 'px');
    root.style.setProperty('--sg-card-alpha', (alphaPct / 100).toFixed(2));
    root.style.setProperty('--sg-bg-scrim', (scrimPct / 100).toFixed(2));

    var bv = document.getElementById('bgBlurVal'), av = document.getElementById('bgAlphaVal'), sv = document.getElementById('bgScrimVal');
    if (bv) bv.textContent = blurPx + ' px';
    if (av) av.textContent = alphaPct + '%';
    if (sv) sv.textContent = scrimPct + '%';
    syncRangePct(document.getElementById('bgBlurRange'));
    syncRangePct(document.getElementById('bgAlphaRange'));
    syncRangePct(document.getElementById('bgScrimRange'));

    var subLiveImg = document.getElementById('bgSubLiveImg');
    var liveReadout = document.getElementById('bgLiveReadout');
    if (enabled && dataUrl) {
      if (layer) layer.style.backgroundImage = 'url("' + dataUrl + '")';
      if (subLiveImg) subLiveImg.style.backgroundImage = 'url("' + dataUrl + '")';
      if (liveReadout) liveReadout.textContent = '模糊 ' + blurPx + 'px · 不透明 ' + alphaPct + '% · 蒙版 ' + scrimPct + '%';
      root.classList.add('has-custom-bg');
    } else {
      if (layer) layer.style.backgroundImage = 'none';
      if (subLiveImg) subLiveImg.style.backgroundImage = 'none';
      if (liveReadout) liveReadout.textContent = enabled ? '请选择背景图片' : '未启用背景';
      root.classList.remove('has-custom-bg');
    }

    if (!enabled) {
      if (tag) tag.textContent = '已关闭';
    } else if (dataUrl) {
      if (tag) tag.textContent = '已启用';
      if (thumb) { thumb.style.backgroundImage = 'url("' + dataUrl + '")'; thumb.textContent = ''; }
      if (title) title.textContent = '自定义壁纸已生效';
      if (sub) sub.textContent = '已自动启用毛玻璃卡片，可展开下方微调';
      if (clearBtn) clearBtn.style.display = '';
      if (tuneBtn) { tuneBtn.style.display = 'flex'; if (!tuneBtn.getAttribute('data-inited')) { tuneBtn.setAttribute('data-inited', '1'); tuneBtn.classList.add('open'); tuneBtn.setAttribute('aria-expanded', 'true'); } }
      if (tuneWrap) tuneWrap.style.display = (tuneBtn && tuneBtn.classList.contains('open')) ? '' : 'none';
    } else {
      if (tag) tag.textContent = '待选图';
      if (thumb) { thumb.style.backgroundImage = 'none'; thumb.textContent = '未选图'; }
      if (title) title.textContent = '尚未选择背景图片';
      if (sub) sub.textContent = '点击下方按钮从相册选图，自动压缩本地保存';
      if (clearBtn) clearBtn.style.display = 'none';
      if (tuneBtn) { tuneBtn.style.display = 'none'; tuneBtn.classList.remove('open'); tuneBtn.setAttribute('aria-expanded', 'false'); }
      if (tuneWrap) tuneWrap.style.display = 'none';
    }
  }

  function compressImageFile(file, cb) {
    var reader = new FileReader();
    reader.onload = function(ev) {
      var img = new Image();
      img.onload = function() {
        var maxSide = 1440, w = img.naturalWidth || img.width, h = img.naturalHeight || img.height;
        if (w > maxSide || h > maxSide) {
          if (w >= h) { h = Math.round(h * maxSide / w); w = maxSide; }
          else { w = Math.round(w * maxSide / h); h = maxSide; }
        }
        var c = document.createElement('canvas');
        c.width = w; c.height = h;
        c.getContext('2d').drawImage(img, 0, 0, w, h);
        cb(c.toDataURL('image/jpeg', 0.82));
      };
      img.onerror = function() { cb(null); };
      img.src = ev.target.result;
    };
    reader.onerror = function() { cb(null); };
    reader.readAsDataURL(file);
  }

  window.openBgSettings = function() {
    var setTab = document.querySelector('.dock .tab[data-pg="settings"]');
    if (setTab) setTab.click();
    setTimeout(function() {
      var card = document.getElementById('customBgCard');
      if (card) card.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }, 80);
  };

  function initAll() {
    var enabled = lsGet(K_ON, '0') === '1';
    var savedImg = lsGet(K_IMG, '');
    var blur = parseInt(lsGet(K_BLUR, '6'), 10); if (isNaN(blur)) blur = 6;
    var alpha = parseInt(lsGet(K_ALPHA, '74'), 10); if (isNaN(alpha)) alpha = 74;
    var scrim = parseInt(lsGet(K_SCRIM, '18'), 10); if (isNaN(scrim)) scrim = 18;

    var rBlur = document.getElementById('bgBlurRange'), rAlpha = document.getElementById('bgAlphaRange'), rScrim = document.getElementById('bgScrimRange');
    if (rBlur) rBlur.value = String(blur);
    if (rAlpha) rAlpha.value = String(alpha);
    if (rScrim) rScrim.value = String(scrim);
    applyBgState(enabled, savedImg, blur, alpha, scrim);

    var sw = document.getElementById('swCustomBg');
    if (sw) sw.addEventListener('click', function() { enabled = !enabled; lsSet(K_ON, enabled ? '1' : '0'); applyBgState(enabled, savedImg, blur, alpha, scrim); });

    var inp = document.getElementById('bgFileInput'), pickBtn = document.getElementById('bPickBg'), clearBtn = document.getElementById('bClearBg'), tuneBtn = document.getElementById('bToggleBgTune');
    if (tuneBtn) tuneBtn.addEventListener('click', function() {
      var open = tuneBtn.classList.toggle('open');
      tuneBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
      var tw = document.getElementById('bgTuneWrap');
      if (tw) tw.style.display = open ? '' : 'none';
    });
    if (pickBtn && inp) {
      pickBtn.addEventListener('click', function() { inp.click(); });
      inp.addEventListener('change', function() {
        var f = inp.files && inp.files[0];
        if (!f) return;
        compressImageFile(f, function(dataUrl) {
          if (!dataUrl) { if (typeof window.toast === 'function') window.toast('图片读取失败，请换一张重试', 'err'); return; }
          savedImg = dataUrl; enabled = true; lsSet(K_ON, '1'); lsSet(K_IMG, dataUrl);
          applyBgState(enabled, savedImg, blur, alpha, scrim);
          if (typeof window.toast === 'function') window.toast('背景图片已应用', 'ok');
        });
        inp.value = '';
      });
    }
    if (clearBtn) clearBtn.addEventListener('click', function() {
      savedImg = ''; lsDel(K_IMG); applyBgState(enabled, '', blur, alpha, scrim);
      if (typeof window.toast === 'function') window.toast('已清除背景图片', 'ok');
    });
    if (rBlur) rBlur.addEventListener('input', function() { blur = parseInt(rBlur.value, 10) || 0; lsSet(K_BLUR, blur); applyBgState(enabled, savedImg, blur, alpha, scrim); });
    if (rAlpha) rAlpha.addEventListener('input', function() { alpha = parseInt(rAlpha.value, 10) || 74; lsSet(K_ALPHA, alpha); applyBgState(enabled, savedImg, blur, alpha, scrim); });
    if (rScrim) rScrim.addEventListener('input', function() { scrim = parseInt(rScrim.value, 10) || 0; lsSet(K_SCRIM, scrim); applyBgState(enabled, savedImg, blur, alpha, scrim); });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initAll);
  else initAll();

  window.addEventListener('load', function() {
    function notifyNativePainted() {
      requestAnimationFrame(function () {
        requestAnimationFrame(function () {
          try { if (window.ksu && typeof window.ksu.onFirstPaint === 'function') window.ksu.onFirstPaint(); } catch (e) {}
        });
      });
    }
    var reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced || document.documentElement.dataset.motion === 'off') { notifyNativePainted(); return; }
    var ob = document.getElementById('obScreen');
    var onboardDone = lsGet('hs_onboard_done', '0') === '1';
    if (onboardDone && (!ob || ob.classList.contains("leaving") || window.getComputedStyle(ob).display === "none")) {
      window.playPlanAMorph(2, true);
    } else {
      notifyNativePainted();
    }
  });
})();
