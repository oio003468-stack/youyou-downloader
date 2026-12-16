// 页面内：给每个 <video> 在右上角挂一个下载按钮（替代原来的悬浮球）
(function () {
  if (window.__wsDlHooked) return;
  window.__wsDlHooked = true;

  // 这些站点页面里没有可直接下载的流，统一交给 yt-dlp 解析
  const EXTRACTOR = /(^|\.)(youtube\.com|youtu\.be|instagram\.com|twitter\.com|x\.com|tiktok\.com|facebook\.com|fb\.watch|vimeo\.com|twitch\.tv|reddit\.com)$/i;

  const HOST_EL = document.createElement('div');
  HOST_EL.style.cssText = 'all:initial;position:fixed;left:0;top:0;width:0;height:0;pointer-events:none;z-index:2147483647;';
  document.documentElement.appendChild(HOST_EL);
  const ROOT = HOST_EL.attachShadow({ mode: 'open' });

  ROOT.innerHTML = `
<style>
  :host { all: initial; }
  .dlbtn {
    position: fixed; width: 36px; height: 36px; border-radius: 10px; display: none;
    align-items: center; justify-content: center; cursor: pointer; pointer-events: auto;
    background: rgba(15,23,42,.76); color: #fff; border: none; padding: 0;
    box-shadow: 0 2px 10px rgba(0,0,0,.35); backdrop-filter: blur(6px);
    transition: background .15s ease, transform .15s ease, opacity .15s ease;
    font-family: "Microsoft YaHei", system-ui, sans-serif; font-size: 14px; line-height: 1;
    opacity: .9;
  }
  .dlbtn:hover { background: #2563eb; transform: scale(1.08); opacity: 1; }
  .dlbtn:disabled { cursor: default; background: rgba(37,99,235,.9); }
  .dlbtn svg { width: 18px; height: 18px; display: block; }
  .toast {
    position: fixed; right: 18px; bottom: 26px; background: rgba(17,24,39,.94); color: #fff;
    padding: 10px 14px; border-radius: 9px; font-size: 12.5px; line-height: 1.6; max-width: 340px;
    opacity: 0; transform: translateY(8px); transition: opacity .2s ease, transform .2s ease;
    pointer-events: none; font-family: "Microsoft YaHei", system-ui, sans-serif;
    box-shadow: 0 8px 24px rgba(0,0,0,.3); word-break: break-all;
  }
  .toast.show { opacity: 1; transform: translateY(0); }
  .toast b { color: #93c5fd; font-weight: 600; }
</style>
<div class="toast" id="toast"></div>
`;

  const toastEl = ROOT.getElementById('toast');
  const ICON = '<svg viewBox="0 0 24 24" fill="none"><path d="M12 3.5v10m0 0l-3.8-3.8M12 13.5l3.8-3.8M5.5 18.5h13" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  let toastTimer = null;
  function toast(html, ms) {
    toastEl.innerHTML = html;
    toastEl.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove('show'), ms || 3600);
  }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  }
  // 统一的消息发送：后台（service worker）没应答时，直接请求本机服务兜底
  function send(msg) {
    return new Promise((resolve) => {
      let settled = false;
      const done = (v) => { if (!settled) { settled = true; resolve(v); } };
      try {
        chrome.runtime.sendMessage(msg, (r) => {
          if (chrome.runtime.lastError) { done({ __fail: chrome.runtime.lastError.message }); return; }
          done(r || { ok: false, error: '后台没有返回' });
        });
      } catch (e) { done({ __fail: String(e) }); }
      // 500ms 还没有回应，就走直连
      setTimeout(() => { if (!settled) done({ __fail: 'background timeout' }); }, 500);
    }).then(async (r) => {
      if (!r || !r.__fail) return r;
      if (msg.t === 'add') {
        try {
          const res = await fetch('http://127.0.0.1:18632/add', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              url: msg.url, title: msg.title || '', pageUrl: msg.pageUrl || '',
              cookie: '', ua: msg.ua || '', kind: msg.kind || '', images: msg.images || []
            })
          });
          return await res.json();
        } catch (e) {
          return { ok: false, offline: true, error: r.__fail + ' / ' + (e && e.message || e) };
        }
      }
      return { ok: false, offline: true, error: r.__fail };
    });
  }

  function cleanTitle(s) {
    return String(s || '')
      .replace(/\s*[-_|]\s*(哔哩哔哩|bilibili|YouTube|Instagram|TikTok|Facebook|Twitter|腾讯视频|爱奇艺|优酷|芒果TV|西瓜视频|抖音).*$/i, '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  function kindFor(url) {
    const u = String(url).toLowerCase();
    if (u.indexOf('.m3u8') >= 0) return 'M3U8';
    if (u.indexOf('.mpd') >= 0) return 'MPD';
    if (u.indexOf('.flv') >= 0) return 'FLV';
    return 'MP4';
  }

  // 信息流里一页可能有多个视频：优先找这个视频所属的那条帖子/视频的永久链接
  function permalinkFor(video) {
    const host = location.hostname.toLowerCase();
    let pats = null;
    if (/(^|\.)(twitter\.com|x\.com)$/.test(host)) pats = ['/status/'];
    else if (/(^|\.)instagram\.com$/.test(host)) pats = ['/p/', '/reel/', '/tv/'];
    else if (/(^|\.)(youtube\.com|youtu\.be)$/.test(host)) pats = ['/watch'];
    if (!pats) return '';

    const hit = (scope) => {
      if (!scope || !scope.querySelectorAll) return '';
      for (const a of scope.querySelectorAll('a[href]')) {
        const h = a.getAttribute('href') || '';
        if (pats.some(p => h.indexOf(p) >= 0)) {
          try { return new URL(h, location.origin).href; } catch (e) { }
        }
      }
      return '';
    };

    let scope = video.closest('article') || video.closest('[data-testid="tweet"]');
    let found = hit(scope);
    if (found) return found;

    let node = video.parentElement;
    for (let depth = 0; node && depth < 12; depth++, node = node.parentElement) {
      found = hit(node);
      if (found) return found;
    }

    // X 的媒体页/视频浮层里，视频有时不包在 article 里，状态链接在旁边的卡片上。
    const direct = video.closest('a[href*="/status/"]');
    if (direct) {
      try { return new URL(direct.getAttribute('href'), location.origin).href; } catch (e) { }
    }
    const near = nearestStatusLink(video);
    if (near) return near;
    return '';
  }

  // 按屏幕距离找离这个视频最近的状态链接，兼容媒体网格和浮层
  function nearestStatusLink(video) {
    try {
      const vr = video.getBoundingClientRect();
      if (!vr.width || !vr.height) return '';
      let best = '', bestDist = Infinity;
      for (const a of document.querySelectorAll('a[href*="/status/"]')) {
        const ar = a.getBoundingClientRect();
        if (!ar.width || !ar.height) continue;
        const dx = Math.max(0, Math.max(ar.left - vr.right, vr.left - ar.right));
        const dy = Math.max(0, Math.max(ar.top - vr.bottom, vr.top - ar.bottom));
        const d = dx * dx + dy * dy;
        if (d < bestDist) { bestDist = d; best = a.href; }
      }
      if (best && bestDist <= 240 * 240) return best;
    } catch (e) { }
    return '';
  }

  // 决定这个视频该下什么地址：站点类页面优先给帖子永久链接（交给 yt-dlp），找不到再退回真实视频地址
  function targetOf(video) {
    const src = video.currentSrc || video.src || '';
    if (EXTRACTOR.test(location.hostname)) {
      const link = permalinkFor(video);
      if (link) return { url: link, kind: 'YTDLP' };
      if (/\/status\//.test(location.pathname)) return { url: location.href, kind: 'YTDLP' };
      if (src && !/^(blob|data|mediasource):/i.test(src) && /\.(mp4|m3u8|webm)(\?|#|$)/i.test(src)) {
        return { url: src, kind: kindFor(src) };
      }
      return { url: location.href, kind: 'YTDLP' };
    }
    if (!src || /^(blob|data|mediasource):/i.test(src)) return { url: location.href, kind: 'YTDLP' };
    return { url: src, kind: kindFor(src) };
  }

  const map = new Map(); // video -> button

  // ---------- 图片 ----------
  const imgMap = new Map(); // img -> button
  const IMG_ICON = '<svg viewBox="0 0 24 24" fill="none"><rect x="3.5" y="4.5" width="17" height="15" rx="2.5" stroke="currentColor" stroke-width="2"/><path d="M6.5 16.5l3.6-4.2 2.6 3 2.2-2.4 3.6 4" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><circle cx="9" cy="8.6" r="1.3" fill="currentColor"/></svg>';

  function isBadImage(img) {
    const s = String(img.currentSrc || img.src || '').toLowerCase();
    if (!s || /^(data|blob|mediasource):/.test(s)) return true;
    if (s.indexOf('profile_images') >= 0 || s.indexOf('/emoji/') >= 0 || s.indexOf('abs.twimg.com') >= 0) return true;
    if (s.indexOf('pbs.twimg.com') >= 0 && s.indexOf('/media/') < 0) return true;
    const r = img.getBoundingClientRect();
    if (r.width < 150 || r.height < 110) return true;
    return false;
  }

  function origImageUrl(src) {
    try {
      const u = new URL(src, location.href);
      if (/(^|\.)twimg\.com$/.test(u.hostname)) {
        if (!u.searchParams.get('format')) u.searchParams.set('format', 'jpg');
        u.searchParams.set('name', 'orig');
        return u.href;
      }
      return u.href;
    } catch (e) { return src; }
  }

  function dedupeUrls(list) {
    const seen = new Set(), out = [];
    for (const s of list) {
      let key = s;
      try { key = new URL(s, location.href).pathname; } catch (e) { }
      if (seen.has(key)) continue;
      seen.add(key); out.push(s);
    }
    return out;
  }

  function collectXImages(img) {
    const cell = img.closest('[data-testid="tweetPhoto"]');
    const scope = (cell && cell.parentElement) || img.closest('article') || img.closest('[data-testid="tweet"]');
    if (!scope) return [];
    const urls = [];
    for (const im of scope.querySelectorAll('img')) {
      const s = String(im.currentSrc || im.src || '');
      if (!s || s.indexOf('pbs.twimg.com/media') < 0) continue;
      const r = im.getBoundingClientRect();
      if (r.width < 120 || r.height < 80) continue;
      urls.push(origImageUrl(s));
    }
    return dedupeUrls(urls);
  }

  function collectInsImages(img) {
    const scope = img.closest('article') || img.closest('div[role="dialog"]') || img.parentElement;
    if (!scope) return [];
    const urls = [];
    for (const im of scope.querySelectorAll('img')) {
      const s = String(im.currentSrc || im.src || '');
      if (!s || s.indexOf('cdninstagram') < 0) continue;
      const r = im.getBoundingClientRect();
      if (r.width < 180 || r.height < 180) continue;
      urls.push(s);
    }
    return dedupeUrls(urls);
  }

  function imageTargetOf(img) {
    const host = location.hostname.toLowerCase();
    if (/(^|\.)(twitter\.com|x\.com)$/.test(host)) {
      const imgs = collectXImages(img);
      if (imgs.length) return { kind: 'IMGSET', url: imgs[0], images: imgs };
    } else if (/(^|\.)instagram\.com$/.test(host)) {
      const imgs = collectInsImages(img);
      if (imgs.length) return { kind: 'IMGSET', url: imgs[0], images: imgs };
    }
    return { kind: 'IMG', url: String(img.currentSrc || img.src || '') };
  }

  function makeBtn(video) {
    const b = document.createElement('button');
    b.className = 'dlbtn';
    b.type = 'button';
    b.innerHTML = ICON;
    b.title = EXTRACTOR.test(location.hostname) ? '下载这个视频' : '下载视频';
    b.addEventListener('mousedown', (e) => { e.preventDefault(); e.stopPropagation(); }, true);
    b.addEventListener('click', (e) => {
      e.preventDefault(); e.stopPropagation();
      onDownload(video, b);
    }, true);
    ROOT.appendChild(b);
    return b;
  }

  function place(video, btn) {
    const r = video.getBoundingClientRect();
    const inView = r.width >= 170 && r.height >= 95 &&
      r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
    if (!inView) { if (btn.style.display !== 'none') btn.style.display = 'none'; return; }
    if (btn.style.display !== 'flex') btn.style.display = 'flex';
    btn.style.left = Math.round(r.right - 46) + 'px';
    btn.style.top = Math.round(r.top + 10) + 'px';
  }

  function makeImgBtn(img) {
    const b = document.createElement('button');
    b.className = 'dlbtn';
    b.type = 'button';
    b.innerHTML = IMG_ICON;
    b.title = location.hostname.toLowerCase().indexOf('x.com') >= 0 ? '下载这张帖子里所有图片' : '下载图片';
    b.addEventListener('mousedown', (e) => { e.preventDefault(); e.stopPropagation(); }, true);
    b.addEventListener('click', (e) => {
      e.preventDefault(); e.stopPropagation();
      onImageDownload(img, b);
    }, true);
    ROOT.appendChild(b);
    return b;
  }

  function placeImage(img, btn) {
    const r = img.getBoundingClientRect();
    const inView = r.width >= 150 && r.height >= 110 &&
      r.bottom > 0 && r.top < window.innerHeight && r.right > 0 && r.left < window.innerWidth;
    if (!inView) { if (btn.style.display !== 'none') btn.style.display = 'none'; return; }
    if (btn.style.display !== 'flex') btn.style.display = 'flex';
    btn.style.left = Math.round(r.right - 44) + 'px';
    btn.style.top = Math.round(r.top + 8) + 'px';
  }

  function scanImages() {
    let nodes;
    try { nodes = document.querySelectorAll('img'); } catch (e) { return; }
    for (const im of nodes) {
      if (imgMap.has(im)) continue;
      if (isBadImage(im)) continue;
      const r = im.getBoundingClientRect();
      if (r.bottom < -40 || r.top > window.innerHeight + 40) continue;
      imgMap.set(im, makeImgBtn(im));
    }
    for (const [im, b] of imgMap) {
      if (!im.isConnected) { b.remove(); imgMap.delete(im); continue; }
      placeImage(im, b);
    }
  }

  function scan() {
    let vids;
    try { vids = document.querySelectorAll('video'); } catch (e) { return; }
    for (const v of vids) {
      if (!map.has(v)) map.set(v, makeBtn(v));
    }
    for (const [v, b] of map) {
      if (!v.isConnected) { b.remove(); map.delete(v); continue; }
      place(v, b);
    }
  }

  let raf = 0;
  function schedule() {
    if (raf) return;
    raf = requestAnimationFrame(() => { raf = 0; scan(); });
  }

  async function onDownload(video, btn) {
    const t = targetOf(video);
    const old = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = '…';
    const r = await send({
      t: 'add',
      url: t.url,
      kind: t.kind,
      title: cleanTitle(document.title) || 'video',
      pageUrl: location.href,
      ua: navigator.userAgent
    });
    if (r && r.ok) {
      btn.innerHTML = '✓';
      toast('已加入下载队列：<b>' + esc(r.name || '') + '</b><br>保存到 ' + esc(r.dir || ''));
      setTimeout(() => { btn.innerHTML = old; btn.disabled = false; }, 1800);
    } else {
      btn.innerHTML = old;
      btn.disabled = false;
      if (r && r.offline) {
        toast('连不上本地服务 127.0.0.1:18632<br>先启动「抓取服务.bat」，那个黑窗口要保持打开<br><span style="color:#fca5a5">' + esc(r.error || '') + '</span>', 6000);
      } else {
        toast('加入失败：' + esc((r && r.error) || '未知错误'));
      }
    }
  }

  async function onImageDownload(img, btn) {
    const t = imageTargetOf(img);
    if (!t.url || /^(data|blob):/.test(t.url)) {
      toast('这张图拿不到原始地址，换一张试试');
      return;
    }
    const old = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = '…';
    const r = await send({
      t: 'add',
      url: t.url,
      kind: t.kind,
      images: t.images || [],
      title: cleanTitle(document.title) || 'image',
      pageUrl: location.href,
      ua: navigator.userAgent
    });
    if (r && r.ok) {
      btn.innerHTML = '✓';
      const n = (t.images && t.images.length) ? t.images.length + ' 张图' : '图片';
      toast('已加入下载队列：<b>' + esc(r.name || '') + '</b>（' + n + '）<br>保存到 ' + esc(r.dir || ''));
      setTimeout(() => { btn.innerHTML = old; btn.disabled = false; }, 1800);
    } else {
      btn.innerHTML = old;
      btn.disabled = false;
      if (r && r.offline) {
        toast('连不上本地服务 127.0.0.1:18632<br>先启动「抓取服务.bat」，那个黑窗口要保持打开<br><span style="color:#fca5a5">' + esc(r.error || '') + '</span>', 6000);
      } else {
        toast('加入失败：' + esc((r && r.error) || '未知错误'));
      }
    }
  }

  window.addEventListener('scroll', schedule, true);
  window.addEventListener('resize', schedule);
  document.addEventListener('fullscreenchange', schedule);
  setInterval(() => { scan(); scanImages(); }, 1200);
  try {
    new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
  } catch (e) { }
  scan();
  scanImages();
})();
