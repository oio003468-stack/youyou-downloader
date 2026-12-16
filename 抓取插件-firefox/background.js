// 后台：嗅探视频地址 + 和本机下载服务通信
// Firefox 版：浏览器按钮用 browserAction（Chrome MV2 同样是 browserAction，可通用）
const HOST = 'http://127.0.0.1:18632';
const MAX_PER_TAB = 10;

// tabId -> [ {url, kind, host, ts} ]  新的在前
const byTab = new Map();

const KINDS = [
  ['.m3u8', 'M3U8'],
  ['.mpd', 'MPD'],
  ['.mp4', 'MP4'],
  ['.flv', 'FLV']
];

function kindOf(url) {
  const u = url.split('#')[0].toLowerCase();
  for (const [ext, kind] of KINDS) {
    if (u.indexOf(ext) >= 0) return kind;
  }
  return '';
}

function hostOf(url) {
  try { return new URL(url).host; } catch (e) { return ''; }
}

function pushUri(tabId, url) {
  const kind = kindOf(url);
  if (!kind) return;
  if (/^(blob|data|chrome-extension):/i.test(url)) return;
  let list = byTab.get(tabId);
  if (!list) { list = []; byTab.set(tabId, list); }
  const key = url.split('#')[0];
  const pathKey = (() => { try { const u = new URL(url); return u.host + u.pathname; } catch (e) { return key; } })();
  for (const it of list) {
    if (it.pathKey === pathKey) {
      it.url = key; it.ts = Date.now();
      return;
    }
  }
  list.unshift({ url: key, kind: kind, host: hostOf(url), pathKey: pathKey, ts: Date.now() });
  while (list.length > MAX_PER_TAB) list.pop();
  notifyTab(tabId);
}

function notifyTab(tabId) {
  const list = byTab.get(tabId) || [];
  try {
    chrome.tabs.sendMessage(tabId, { t: 'list', list: list }, () => { void chrome.runtime.lastError; });
  } catch (e) { }
}

if (chrome.webRequest && chrome.webRequest.onBeforeRequest) {
  chrome.webRequest.onBeforeRequest.addListener(
    (d) => {
      if (d.tabId < 0) return;
      if (!/^(http|https):/i.test(d.url)) return;
      pushUri(d.tabId, d.url);
    },
    { urls: ['<all_urls>'] },
    []
  );
}

chrome.tabs.onUpdated.addListener((tabId, info) => {
  if (info.status === 'loading' && info.url) {
    byTab.delete(tabId);
  }
});
chrome.tabs.onRemoved.addListener((tabId) => { byTab.delete(tabId); });

// 点工具栏图标 -> 通知当前页面显示/隐藏面板
const ACTION_API = chrome.action || chrome.browserAction || null;
if (ACTION_API && ACTION_API.onClicked) {
  ACTION_API.onClicked.addListener((tab) => {
    if (!tab || !tab.id) return;
    try {
      chrome.tabs.sendMessage(tab.id, { t: 'toggle' }, () => { void chrome.runtime.lastError; });
    } catch (e) { }
  });
}

async function api(path, body) {
  const opt = body
    ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }
    : { method: 'GET' };
  const res = await fetch(HOST + path, opt);
  return await res.json();
}

async function cookieHeader(url) {
  try {
    const cs = await chrome.cookies.getAll({ url: url });
    if (!cs || !cs.length) return '';
    return cs.map(c => c.name + '=' + c.value).join('; ');
  } catch (e) { return ''; }
}

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  (async () => {
    try {
      if (msg.t === 'get') {
        const tabId = sender.tab ? sender.tab.id : -1;
        sendResponse({ ok: true, list: (byTab.get(tabId) || []) });
        return;
      }
      if (msg.t === 'add') {
        const url = msg.url;
        const pageUrl = msg.pageUrl || (sender.tab ? sender.tab.url : '');
        const ck = await cookieHeader(url);
        const r = await api('/add', {
          url: url,
          title: msg.title || '',
          pageUrl: pageUrl,
          cookie: ck,
          ua: msg.ua || '',
          kind: msg.kind || kindOf(url)
        });
        sendResponse(r);
        return;
      }
      if (msg.t === 'status') { sendResponse(await api('/status')); return; }
      if (msg.t === 'ping') { sendResponse(await api('/ping')); return; }
      if (msg.t === 'open') { sendResponse(await api('/open', {})); return; }
      if (msg.t === 'setdir') { sendResponse(await api('/setdir', { dir: msg.dir })); return; }
      if (msg.t === 'clear') { sendResponse(await api('/clear', {})); return; }
      sendResponse({ ok: false, error: 'bad request' });
    } catch (e) {
      sendResponse({ ok: false, error: String(e && e.message || e), offline: true });
    }
  })();
  return true;
});
