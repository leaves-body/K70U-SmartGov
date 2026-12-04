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
