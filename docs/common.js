var toastTimer = null;
function showToast(msg) {
  var el = document.getElementById('toast');
  if (!el) return;
  el.textContent = msg;
  el.classList.add('on');
  if (toastTimer) clearTimeout(toastTimer);
  toastTimer = setTimeout(function () { el.classList.remove('on'); }, 2200);
}

function applyTheme(dark) {
  document.documentElement.dataset.theme = dark ? 'dark' : 'light';
  try { localStorage.setItem('sg_site_theme', dark ? 'dark' : 'light'); } catch (e) {}
}
(function () {
  var saved = null;
  try { saved = localStorage.getItem('sg_site_theme'); } catch (e) {}
  var sysDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
  applyTheme(saved ? saved === 'dark' : sysDark);
  var b = document.getElementById('bTheme');
  if (b) b.addEventListener('click', function () { applyTheme(document.documentElement.dataset.theme !== 'dark'); });
})();

function copyCmd(text, label) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).then(function () { showToast('已复制：' + label); }).catch(fallback);
  } else { fallback(); }
  function fallback() {
    try {
      var ta = document.createElement('textarea');
      ta.value = text; ta.style.position = 'fixed'; ta.style.opacity = '0';
      document.body.appendChild(ta); ta.select();
      document.execCommand('copy'); document.body.removeChild(ta);
      showToast('已复制：' + label);
    } catch (e) { showToast('复制失败'); }
  }
}

// ===== 滚动进场动画：进入视口才播，卡片阶梯延迟 =====
(function () {
  var SEL = '.sec-hd,.card,.log-item,.faq-item,.dl-card,.feat,.step,.compat-item,.warn-card,.cmd-grid,.prof-grid,.prio-bar';
  var nodes = [];
  try { nodes = Array.prototype.slice.call(document.querySelectorAll(SEL)); } catch (e) { return; }
  if (!nodes.length) return;
  document.documentElement.classList.add('js-on');

  // 降级：不支持 IO 直接全部显示
  if (!('IntersectionObserver' in window)) {
    nodes.forEach(function (el) { el.classList.add('in'); });
    return;
  }

  // 同一父容器内的兄弟元素做阶梯延迟（data-d 1~5）
  var byParent = new Map();
  nodes.forEach(function (el) {
    var p = el.parentNode;
    if (!byParent.has(p)) byParent.set(p, 0);
    var i = byParent.get(p);
    if (i < 5) el.setAttribute('data-d', String(i + 1));
    byParent.set(p, i + 1);
  });

  nodes.forEach(function (el) { el.classList.add('reveal'); });

  var io = new IntersectionObserver(function (entries) {
    entries.forEach(function (en) {
      if (!en.isIntersecting) return;
      en.target.classList.add('in');
      io.unobserve(en.target);
    });
  }, { threshold: 0.12, rootMargin: '0px 0px -6% 0px' });

  nodes.forEach(function (el) {
    var r = el.getBoundingClientRect();
    // 首屏内的元素立即播（配合 hero 动画）
    if (r.top < window.innerHeight * 0.92) {
      el.classList.add('in');
    } else {
      io.observe(el);
    }
  });
})();

// ===== 页脚统计（纯文字）：总下载量 / 最新版本 / 访问量 =====
(function () {
  function setT(id, val) {
    var el = document.getElementById(id);
    if (el && val !== undefined && val !== null && val !== '') el.textContent = String(val);
  }
  function getJSON(url) {
    return new Promise(function (resolve) {
      var done = false;
      var timer = setTimeout(function () {
        if (done) return;
        done = true;
        resolve(null);
      }, 8000);
      var init = undefined;
      var ctrl = (typeof AbortController !== 'undefined') ? new AbortController() : null;
      if (ctrl) init = { signal: ctrl.signal };
      function finish(v) {
        if (done) return;
        done = true;
        clearTimeout(timer);
        resolve(v);
      }
      try {
        fetch(url, init)
          .then(function (r) { return r.ok ? r.json() : null; })
          .then(finish)
          .catch(function () { finish(null); });
      } catch (e) { finish(null); }
    });
  }
  try {
    var shields = 'https://img.shields.io/github/';
    getJSON(shields + 'downloads/leaves-body/K70U-SmartGov/total.json')
      .then(function (j) { if (j && j.value) setT('ftDl', j.value); });
    getJSON(shields + 'v/release/leaves-body/K70U-SmartGov.json')
      .then(function (j) { if (j && j.value) setT('ftVer', j.value); });
    getJSON('https://abacus.jasoncameron.dev/hit/leaves-body/K70U-SmartGov')
      .then(function (j) { if (j && typeof j.value === 'number') setT('ftPv', j.value); });
  } catch (e) {}
})();
