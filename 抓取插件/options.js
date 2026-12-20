// 设置页：状态展示 + 目录选择 + 手动下载
const $ = (id) => document.getElementById(id);

function send(msg) {
  return new Promise((resolve) => {
    try {
      chrome.runtime.sendMessage(msg, (r) => {
        if (chrome.runtime.lastError) { resolve({ ok: false, offline: true, error: chrome.runtime.lastError.message }); return; }
        resolve(r || { ok: false });
      });
    } catch (e) { resolve({ ok: false, offline: true, error: String(e) }); }
  });
}

function setMsg(text, cls) {
  const el = $('msg');
  el.textContent = text || '';
  el.className = 'msg' + (cls ? ' ' + cls : '');
}

function dot(ok, text) {
  return '<span class="dot ' + (ok ? 'ok' : 'bad') + '"></span>' + text;
}

async function refresh() {
  const p = await send({ t: 'ping' });
  if (p && p.ok) {
    $('svc').innerHTML = dot(true, '运行中（端口 ' + (p.port || 18632) + '）');
    $('yt').innerHTML = p.ytdlp ? dot(true, '就绪（YouTube / X / INS / TikTok）') : dot(false, '缺失：目录里没有 yt-dlp.exe');
    $('px').innerHTML = p.proxy ? dot(true, p.proxy) : dot(false, '未检测到本地代理（墙外站点会失败）');
    $('dir').textContent = p.dir || '—';
    $('dir').title = p.dir || '';
    if (!$('dirInput').value) $('dirInput').value = p.dir || '';
  } else {
    $('svc').innerHTML = dot(false, '未启动：请先双击「启动.cmd」（或桌面悠悠下载器图标）');
    $('yt').innerHTML = dot(false, '未知');
    $('px').innerHTML = dot(false, '未知');
  }
}

$('pick').addEventListener('click', async () => {
  const btn = $('pick');
  btn.disabled = true;
  btn.textContent = '请在弹窗中选择…';
  setMsg('已弹出目录选择框，选好后会自动保存。', '');
  const r = await send({ t: 'pickdir' });
  btn.disabled = false;
  btn.textContent = '选择文件夹…';
  if (r && r.ok) {
    $('dir').textContent = r.dir;
    $('dirInput').value = r.dir;
    setMsg('下载目录已改为：' + r.dir, 'ok');
  } else {
    setMsg('没有改成目录：' + ((r && r.error) || '已取消'), 'err');
  }
});

$('open').addEventListener('click', async () => {
  const r = await send({ t: 'open' });
  if (!r || !r.ok) setMsg('打不开目录：' + ((r && r.error) || ''), 'err');
});

$('save').addEventListener('click', async () => {
  const d = ($('dirInput').value || '').trim();
  if (!d) { setMsg('请输入目录路径', 'err'); return; }
  const r = await send({ t: 'setdir', dir: d });
  if (r && r.ok) { $('dir').textContent = r.dir; setMsg('已保存：' + r.dir, 'ok'); }
  else setMsg('保存失败：' + ((r && r.error) || ''), 'err');
});

$('dl').addEventListener('click', async () => {
  const u = ($('url').value || '').trim();
  if (!u) { setMsg('请先粘贴链接', 'err'); return; }
  const btn = $('dl');
  btn.disabled = true;
  btn.textContent = '发送中…';
  const r = await send({ t: 'add', url: u, title: '', pageUrl: u, ua: navigator.userAgent, kind: '' });
  btn.disabled = false;
  btn.textContent = '下载';
  if (r && r.ok) {
    setMsg('已加入队列：' + (r.name || '') + '  →  ' + (r.dir || ''), 'ok');
    $('url').value = '';
  } else {
    setMsg('失败：' + ((r && r.error) || '本地服务未启动'), 'err');
  }
});

refresh();
setInterval(refresh, 4000);
