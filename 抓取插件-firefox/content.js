// 页面内浮窗（IDM 风格）：发现视频就亮起小球，点开是候选列表 + 下载 + 进度
(function () {
  if (window.__wsSnifferHooked) return;
  window.__wsSnifferHooked = true;

  const HOST_EL = document.createElement('div');
  // 铺满全屏的透明层：自己不接收鼠标（pointer-events:none），只有里面的按钮和面板接收，
  // 这样既不会挡网页操作，也保证点击一定命中（0 尺寸宿主在部分浏览器里命中测试会失效）
  HOST_EL.style.cssText = 'all:initial;position:fixed;left:0;top:0;width:100vw;height:100vh;pointer-events:none;z-index:2147483647;';
  document.documentElement.appendChild(HOST_EL);
  const ROOT = HOST_EL.attachShadow({ mode: 'open' });

  ROOT.innerHTML = `
<style>
  :host { all: initial; }
  .ws-btn, .ws-panel, .ws-toast { pointer-events: auto; }
  .ws-btn {
    position: fixed; right: 16px; top: 34vh; width: 48px; height: 48px; border-radius: 50%;
    background: linear-gradient(180deg,#3b82f6,#1d4ed8);
    box-shadow: 0 6px 18px rgba(0,0,0,.30), inset 0 0 0 1px rgba(255,255,255,.22);
    display: none; align-items: center; justify-content: center; cursor: pointer;
    user-select: none; transition: transform .12s ease, box-shadow .12s ease;
    font-family: "Microsoft YaHei", system-ui, sans-serif;
  }
  .ws-btn:hover { transform: scale(1.08); box-shadow: 0 8px 22px rgba(0,0,0,.38), inset 0 0 0 1px rgba(255,255,255,.28); }
  .ws-btn svg { width: 24px; height: 24px; display: block; }
  .ws-badge {
    position: absolute; top: -4px; right: -4px; min-width: 18px; height: 18px; padding: 0 5px;
    border-radius: 9px; background: #ef4444; color: #fff; font-size: 11px; line-height: 18px;
    text-align: center; box-shadow: 0 1px 4px rgba(0,0,0,.35); font-family: Arial, sans-serif;
  }
  .ws-panel {
    position: fixed; right: 16px; top: calc(34vh + 58px); width: 344px; max-height: 66vh;
    background: #fff; color: #111; border-radius: 12px; overflow: hidden; display: none;
    box-shadow: 0 12px 34px rgba(0,0,0,.26), 0 0 0 1px rgba(0,0,0,.06);
    font-family: "Microsoft YaHei", system-ui, sans-serif; font-size: 13px;
    flex-direction: column;
  }
  .ws-head {
    display: flex; align-items: center; gap: 8px; padding: 10px 12px;
    background: linear-gradient(180deg,#1e3a8a,#1d4ed8); color: #fff;
    cursor: move; flex: 0 0 auto;
  }
  .ws-head .ws-h-t { font-weight: 600; font-size: 13px; }
  .ws-head .ws-h-c { font-size: 11px; opacity: .85; }
  .ws-head .ws-x {
    margin-left: auto; width: 20px; height: 20px; border-radius: 4px; text-align: center;
    line-height: 18px; cursor: pointer; font-size: 14px; opacity: .9;
  }
  .ws-head .ws-x:hover { background: rgba(255,255,255,.2); }
  .ws-body { overflow: auto; padding: 8px; flex: 1 1 auto; background: #f8fafc; }
  .ws-empty { color: #64748b; font-size: 12px; padding: 10px 6px; text-align: center; }
  .ws-item {
    background: #fff; border: 1px solid #e2e8f0; border-radius: 8px; padding: 8px; margin-bottom: 6px;
  }
  .ws-row1 { display: flex; align-items: center; gap: 6px; }
  .ws-kind {
    font-size: 10px; padding: 1px 6px; border-radius: 4px; color: #fff; background: #0ea5e9;
    flex: 0 0 auto; letter-spacing: .5px;
  }
  .ws-kind.K-MPD { background: #8b5cf6; }
  .ws-kind.K-MP4 { background: #10b981; }
  .ws-kind.K-FLV { background: #f59e0b; }
  .ws-host { font-size: 11px; color: #475569; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; flex: 1 1 auto; }
  .ws-dl {
    flex: 0 0 auto; border: 0; border-radius: 6px; padding: 4px 10px; cursor: pointer;
    background: #1d4ed8; color: #fff; font-size: 12px; font-family: inherit;
  }
  .ws-dl:hover { background: #1e40af; }
  .ws-dl:disabled { background: #94a3b8; cursor: default; }
  .ws-url { margin-top: 5px; font-size: 10px; color: #94a3b8; word-break: break-all; line-height: 1.4;
            max-height: 28px; overflow: hidden; }
  .ws-foot { flex: 0 0 auto; border-top: 1px solid #e2e8f0; padding: 8px 10px; background: #fff; }
  .ws-dir { display: flex; align-items: center; gap: 6px; font-size: 11px; color: #334155; margin-bottom: 6px; }
  .ws-dir .ws-lbl { color: #64748b; flex: 0 0 auto; }
  .ws-dir .ws-path { flex: 1 1 auto; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; direction: ltr; }
  .ws-mini {
    flex: 0 0 auto; font-size: 11px; padding: 2px 6px; border: 1px solid #cbd5e1; border-radius: 5px;
    background: #f8fafc; cursor: pointer; color: #1e293b;
  }
  .ws-mini:hover { background: #eef2f7; }
  .ws-manual { display: flex; gap: 6px; margin-bottom: 6px; }
  .ws-manual input {
    flex: 1 1 auto; min-width: 0; border: 1px solid #cbd5e1; border-radius: 6px; padding: 5px 7px;
    font-size: 12px; font-family: inherit; color: #111; background: #fff; outline: none;
  }
  .ws-manual input:focus { border-color: #1d4ed8; }
  .ws-manual button {
    flex: 0 0 auto; border: 0; border-radius: 6px; padding: 5px 10px; background: #1d4ed8; color: #fff;
    font-size: 12px; cursor: pointer; font-family: inherit;
  }
  .ws-queue { font-size: 11px; color: #334155; }
  .ws-job { display: flex; align-items: center; gap: 6px; margin-top: 4px; }
  .ws-job .ws-jn { flex: 1 1 auto; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .ws-job .ws-js { flex: 0 0 auto; color: #64748b; }
  .ws-bar { height: 4px; border-radius: 2px; background: #e2e8f0; margin-top: 3px; overflow: hidden; }
  .ws-bar > i { display: block; height: 100%; width: 0%; background: linear-gradient(90deg,#22c55e,#16a34a); transition: width .3s; }
  .ws-toast {
    position: fixed; right: 16px; top: calc(34vh + 8px); transform: translateY(-100%);
    background: rgba(17,24,39,.92); color: #fff; padding: 8px 12px; border-radius: 8px;
    font-size: 12px; max-width: 300px; opacity: 0; transition: opacity .2s; pointer-events: none;
    font-family: "Microsoft YaHei", system-ui, sans-serif; line-height: 1.5;
  }
  .ws-toast.show { opacity: 1; }
</style>

<div class="ws-btn" id="btn" title="发现视频，点击抓取">
  <svg viewBox="0 0 24 24" fill="none"><path d="M12 3v12m0 0l-4.4-4.4M12 15l4.4-4.4M4 18.5v1.2c0 .8.6 1.3 1.3 1.3h13.4c.7 0 1.3-.5 1.3-1.3v-1.2" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>
  <div class="ws-badge" id="badge">0</div>
</div>

<div class="ws-panel" id="panel">
  <div class="ws-head" id="head">
    <div class="ws-h-t">视频抓取</div>
    <div class="ws-h-c" id="hcnt"></div>
    <div class="ws-x" id="close">✕</div>
  </div>
  <div class="ws-body" id="body"></div>
  <div class="ws-foot">
    <div class="ws-dir">
      <span class="ws-lbl">保存到</span>
      <span class="ws-path" id="dir">连接服务中…</span>
      <span class="ws-mini" id="chgdir">改</span>
      <span class="ws-mini" id="opendir">打开</span>
    </div>
    <div class="ws-manual">
      <input id="murl" placeholder="手动粘贴 m3u8 / mp4 直链…" spellcheck="false">
      <button id="madd">下载</button>
    </div>
    <div class="ws-queue" id="queue"></div>
  </div>
</div>
<div class="ws-toast" id="toast"></div>
`;

  const $ = (id) => ROOT.getElementById(id);
  const btn = $('btn'), panel = $('panel'), badge = $('badge'), body = $('body'),
        hcnt = $('hcnt'), dirEl = $('dir'), queueEl = $('queue'), toastEl = $('toast');

  let candidates = [];
  let open = false;
  let autoShown = false;
  let timer = null;
  let lastStatus = null;

  function send(msg) {
    return new Promise((resolve) => {
      try {
        chrome.runtime.sendMessage(msg, (r) => {
          if (chrome.runtime.lastError) { resolve({ ok: false, error: chrome.runtime.lastError.message }); return; }
          resolve(r || { ok: false });
        });
      } catch (e) { resolve({ ok: false, error: String(e) }); }
    });
  }

  function toast(text, ms) {
    toastEl.textContent = text;
    toastEl.classList.add('show');
    clearTimeout(toast._t);
    toast._t = setTimeout(() => toastEl.classList.remove('show'), ms || 3200);
  }

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  }

  function setOpen(v) {
    open = v;
    panel.style.display = open ? 'flex' : 'none';
    if (open) { refreshDir(); poll(); }
  }

  function renderList() {
    const n = candidates.length;
    btn.style.display = n > 0 ? 'flex' : 'none';
    badge.textContent = String(n);
    badge.style.display = n > 0 ? 'block' : 'none';
    if (!n) {
      body.innerHTML = '<div class="ws-empty">这个页面还没发现视频。播一会儿、点一下播放，或者手动粘贴链接。</div>';
      hcnt.textContent = '';
      return;
    }
    hcnt.textContent = '发现 ' + n + ' 个';
    body.innerHTML = candidates.map((c, i) => {
      const name = hostNameOf(c.url);
      return '<div class="ws-item">' +
        '<div class="ws-row1">' +
        '<span class="ws-kind K-' + esc(c.kind) + '">' + esc(c.kind) + '</span>' +
        '<span class="ws-host" title="' + esc(c.url) + '">' + esc(name) + '</span>' +
        '<button class="ws-dl" data-idx="' + i + '">下载</button>' +
        '</div>' +
        '<div class="ws-url">' + esc(c.url) + '</div>' +
        '</div>';
    }).join('');
    body.querySelectorAll('.ws-dl').forEach(b => {
      b.addEventListener('click', () => download(candidates[Number(b.dataset.idx)], b));
    });
  }

  function hostNameOf(u) {
    try {
      const x = new URL(u);
      const p = x.pathname.split('/').filter(Boolean).pop() || '';
      let s = x.host + (p ? ' / ' + (p.length > 28 ? p.slice(0, 28) + '…' : p) : '');
      return s;
    } catch (e) { return u.slice(0, 48); }
  }

  async function download(item, button) {
    if (!item) return;
    if (button) { button.disabled = true; button.textContent = '发送中'; }
    let title = document.title || '';
    title = title.replace(/\s*[-_|]\s*(哔哩哔哩|bilibili|YouTube|腾讯视频|爱奇艺|优酷|芒果TV).*$/i, '').trim();
    if (!title) title = 'video';
    const r = await send({ t: 'add', url: item.url, title: title, pageUrl: location.href, ua: navigator.userAgent, kind: item.kind });
    if (r && r.ok) {
      toast('已加入队列：' + (r.name || '') + '\n保存到 ' + (r.dir || ''));
      if (button) { button.textContent = '已加入'; }
      setOpen(true);
      poll();
    } else {
      const err = (r && r.error) || '';
      if (r && r.offline) { toast('本地抓取服务没开！先双击 抓取服务.bat'); }
      else { toast('加入失败：' + err); }
      if (button) { button.disabled = false; button.textContent = '下载'; }
    }
  }

  async function refreshDir() {
    const p = await send({ t: 'ping' });
    if (p && p.ok) { dirEl.textContent = p.dir || ''; dirEl.title = p.dir || ''; }
    else { dirEl.textContent = '服务未启动'; }
  }

  let polling = false;
  async function poll() {
    if (polling) return;
    polling = true;
    try {
      const s = await send({ t: 'status' });
      if (s && s.ok === false && s.offline) {
        queueEl.innerHTML = '<span style="color:#dc2626">抓取服务未启动：双击工具目录里的 抓取服务.bat</span>';
        return;
      }
      if (!s || !s.dir) return;
      lastStatus = s;
      dirEl.textContent = s.dir;
      dirEl.title = s.dir;
      let html = '';
      if (s.now) {
        const p = Math.max(0, Math.min(100, Number(s.now.percent) || 0));
        html += '<div class="ws-job"><span class="ws-jn">' + esc(s.now.name) + '</span><span class="ws-js">' +
                p.toFixed(0) + '%' + (s.now.speed ? ' ' + esc(s.now.speed) : '') + '</span></div>' +
                '<div class="ws-bar"><i style="width:' + p + '%"></i></div>';
      }
      const done = (s.jobs || []).filter(j => j.state === '完成').slice(-1)[0];
      const bad = (s.jobs || []).filter(j => j.state === '失败').slice(-1)[0];
      const wait = (s.jobs || []).filter(j => j.state === '排队中').length;
      if (wait > 0) html += '<div style="margin-top:4px;color:#64748b">排队中 ' + wait + ' 个</div>';
      if (bad && (!done || bad.endedAt >= done.endedAt)) {
        html += '<div style="margin-top:4px;color:#dc2626">上次失败：' + esc(String(bad.msg || '').slice(0, 90)) + '</div>';
      } else if (done && !s.now) {
        html += '<div style="margin-top:4px;color:#16a34a">刚完成：' + esc(done.name) + ' ' + esc(done.size || '') + '</div>';
      }
      if (!html) html = '<span style="color:#94a3b8">队列空闲</span>';
      queueEl.innerHTML = html;
    } catch (e) { }
    finally { polling = false; }
  }

  function startPolling() {
    if (timer) return;
    timer = setInterval(() => { if (open && document.visibilityState !== 'hidden') poll(); }, 1600);
  }

  // ---- 事件 ----
  btn.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); setOpen(!open); });
  $('close').addEventListener('click', () => setOpen(false));
  $('chgdir').addEventListener('click', async () => {
    const cur = dirEl.textContent && dirEl.textContent !== '服务未启动' ? dirEl.textContent : '';
    const d = window.prompt('输入新的保存目录（可以是任意盘，不存在会自动建）：', cur);
    if (!d) return;
    const r = await send({ t: 'setdir', dir: d });
    if (r && r.ok) { dirEl.textContent = r.dir; toast('保存目录已改为：' + r.dir); }
    else toast('改目录失败：' + ((r && r.error) || ''));
  });
  $('opendir').addEventListener('click', async () => {
    const r = await send({ t: 'open' });
    if (!r || !r.ok) toast('打不开：' + ((r && r.error) || ''));
  });
  $('madd').addEventListener('click', () => {
    const v = ($('murl').value || '').trim();
    if (!v) return;
    download({ url: v, kind: (v.indexOf('.m3u8') >= 0 ? 'M3U8' : (v.indexOf('.mpd') >= 0 ? 'MPD' : 'MP4')) }, $('madd'));
  });

  // 面板拖动（按住标题栏）
  (function makeDraggable() {
    const head = $('head');
    let sx = 0, sy = 0, ox = 0, oy = 0, dragging = false;
    head.addEventListener('mousedown', (e) => {
      if (e.target && e.target.id === 'close') return;
      const r = panel.getBoundingClientRect();
      dragging = true; sx = e.clientX; sy = e.clientY;
      ox = r.left; oy = r.top;
      panel.style.left = r.left + 'px'; panel.style.top = r.top + 'px';
      panel.style.right = 'auto';
      e.preventDefault();
    });
    window.addEventListener('mousemove', (e) => {
      if (!dragging) return;
      panel.style.left = Math.max(4, ox + e.clientX - sx) + 'px';
      panel.style.top = Math.max(4, oy + e.clientY - sy) + 'px';
    }, true);
    window.addEventListener('mouseup', () => { dragging = false; }, true);
  })();

  // 小球拖动
  (function dragBtn() {
    let sx = 0, sy = 0, ox = 0, oy = 0, down = false, moved = false;
    btn.addEventListener('mousedown', (e) => {
      const r = btn.getBoundingClientRect();
      down = true; moved = false; sx = e.clientX; sy = e.clientY; ox = r.left; oy = r.top;
      e.preventDefault();
    });
    window.addEventListener('mousemove', (e) => {
      if (!down) return;
      if (!moved && Math.abs(e.clientX - sx) + Math.abs(e.clientY - sy) < 4) return;
      moved = true;
      btn.style.left = Math.max(4, ox + e.clientX - sx) + 'px';
      btn.style.top = Math.max(4, oy + e.clientY - sy) + 'px';
      btn.style.right = 'auto';
    }, true);
    window.addEventListener('mouseup', () => {
      if (down && moved) btn.dataset.noClick = '1';
      down = false;
      setTimeout(() => { delete btn.dataset.noClick; }, 60);
    }, true);
    btn.addEventListener('click', (e) => { if (btn.dataset.noClick) { e.stopPropagation(); } }, true);
  })();

  // ---- 和后台通信 ----
  chrome.runtime.onMessage.addListener((msg) => {
    if (!msg) return;
    if (msg.t === 'list') {
      candidates = (msg.list || []).slice();
      renderList();
      if (candidates.length && !autoShown) { autoShown = true; setOpen(true); }
    } else if (msg.t === 'toggle') {
      setOpen(!open);
    }
  });

  send({ t: 'get' }).then((r) => {
    if (r && r.ok && r.list && r.list.length) {
      candidates = r.list;
      renderList();
      if (!autoShown) { autoShown = true; setOpen(true); }
    } else {
      renderList();
    }
  });
  refreshDir();
  startPolling();
})();
