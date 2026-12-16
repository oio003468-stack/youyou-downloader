// 后台：和本机下载服务通信（嗅探逻辑保留，作为手动入口的后备）
const HOST = 'http://127.0.0.1:18632';

// 这些站点必须走 yt-dlp：页面地址整条交给服务端解析
const EXTRACTOR = /(^|\.)(youtube\.com|youtu\.be|instagram\.com|twitter\.com|x\.com|tiktok\.com|facebook\.com|fb\.watch|vimeo\.com|twitch\.tv|reddit\.com)$/i;

const KINDS = [
  ['.m3u8', 'M3U8'],
  ['.mpd', 'MPD'],
  ['.mp4', 'MP4'],
  ['.flv', 'FLV'],
  ['.jpg', 'IMG'],
  ['.jpeg', 'IMG'],
  ['.png', 'IMG'],
  ['.webp', 'IMG'],
  ['.gif', 'IMG'],
  ['.avif', 'IMG']
];

function kindOf(url) {
  const u = String(url).split('#')[0].toLowerCase();
  for (const [ext, kind] of KINDS) {
    if (u.indexOf(ext) >= 0) return kind;
  }
  return '';
}

async function api(path, body) {
  const opt = body
    ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }
    : { method: 'GET' };
  let lastErr = null;
  // 连不上时重试一次：服务刚启动、或系统短暂忙时能自愈
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const ctl = new AbortController();
      const timer = setTimeout(() => ctl.abort(), 5000);
      const res = await fetch(HOST + path, Object.assign({ signal: ctl.signal, cache: 'no-store' }, opt));
      clearTimeout(timer);
      return await res.json();
    } catch (e) {
      lastErr = e;
      await new Promise(r => setTimeout(r, 300));
    }
  }
  throw lastErr || new Error('fetch failed');
}

async function cookieHeader(url) {
  try {
    const cs = await chrome.cookies.getAll({ url: url });
    if (!cs || !cs.length) return '';
    return cs.map(c => c.name + '=' + c.value).join('; ');
  } catch (e) { return ''; }
}

// 点工具栏图标 = 打开设置页
chrome.action.onClicked.addListener(() => {
  chrome.runtime.openOptionsPage();
});

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  (async () => {
    try {
      if (msg.t === 'add') {
        const pageUrl = msg.pageUrl || (sender.tab ? sender.tab.url : '');
        let kind = msg.kind || '';
        let url = msg.url;
        try {
          const host = new URL(pageUrl || url).hostname;
          if (EXTRACTOR.test(host) && kind !== 'IMG' && kind !== 'IMGSET') { kind = 'YTDLP'; url = pageUrl || url; }
        } catch (e) { }
        if (!kind) kind = kindOf(url);
        const ck = await cookieHeader(pageUrl || url);
        sendResponse(await api('/add', {
          url: url,
          title: msg.title || '',
          pageUrl: pageUrl,
          cookie: ck,
          ua: msg.ua || '',
          kind: kind,
          images: msg.images || []
        }));
        return;
      }
      if (msg.t === 'status') { sendResponse(await api('/status')); return; }
      if (msg.t === 'ping') { sendResponse(await api('/ping')); return; }
      if (msg.t === 'open') { sendResponse(await api('/open', {})); return; }
      if (msg.t === 'setdir') { sendResponse(await api('/setdir', { dir: msg.dir })); return; }
      if (msg.t === 'pickdir') { sendResponse(await api('/pickdir', {})); return; }
      if (msg.t === 'clear') { sendResponse(await api('/clear', {})); return; }
      sendResponse({ ok: false, error: 'bad request' });
    } catch (e) {
      sendResponse({ ok: false, error: String(e && e.message || e), offline: true });
    }
  })();
  return true;
});
