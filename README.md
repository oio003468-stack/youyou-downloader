# Youyou Downloader (悠悠下载器)

**English** | [简体中文](#简体中文)

A lightweight Windows tool for downloading web videos and images: a **browser extension + local PowerShell service**, with a one-click launcher, a system-tray icon and a browser-based control panel.

It adds a download button to the top-right corner of `<video>` elements and images on web pages. One click hands the job to the local service, which parses, downloads and merges the file with local download engines. Pasting a link manually is also supported.

## Features

- **One-click launch**: double-click `启动.cmd` — it starts the local service in the background (`127.0.0.1:18632`, no console window), shows a tray icon (right-click menu: open control panel / open download folder / open extension settings / restart service / start with Windows / stop service and exit), and opens the control panel in Chrome.
- **Web control panel** (`http://127.0.0.1:18632/`): service status (download folder / yt-dlp ready / current proxy), download tasks with progress, speed and history ("clear finished"), paste-a-link download (YouTube / X / INS page URLs, `.m3u8` / `.mpd`, direct mp4, images), download folder (open / choose folder / type a path), browser-extension status with a one-click setup guide, entries for manual paste / Instagram bulk / X bulk, and a "stop service" button.
- **One-click download in the browser**: the Chrome / Edge and Firefox extensions inject a download button into the top-right of videos and images; clicking it submits the job.
- **Supported sites**: page URLs from YouTube / X (Twitter) / Instagram / TikTok / Facebook / Vimeo / Twitch / Reddit are handled by `yt-dlp`; `.m3u8` / `.mpd` by `N_m3u8DL-RE`; direct `.mp4/.flv/.ts/.mkv/.webm/.mov` links and direct image URLs go through ffmpeg / a dedicated image channel.
- **Images & bulk**: multiple images in one X or Instagram post; bulk Instagram profile downloads (`gallery-dl`); bulk X profile / likes / media pages.
- **Manual download window** (`备用入口\下载视频.bat` or `高级菜单.cmd`): paste a video page URL, an m3u8 URL or a direct image link.
- **Extension packages for sharing**: ready-to-share packages (Chrome/Edge zip, Firefox xpi) and installation guide in `插件安装包\`.
- **Configurable download folder**; existing files are never overwritten (`_2`, `_3` suffixes or numeric names).
- **Automatic proxy detection** (7897 / 7890 / 7891 / 10808 / 10809 / 1080 / 8888 / 8080), or set it in `配置\config.json`.
- **No compilation required**: plain Windows PowerShell scripts + browser extensions.

## Third-party engines (not included)

For size and license reasons, the following 4 third-party executables are not included in this repository. Download them from their official release pages and put them in the `工具\` folder:

| File | Location | Purpose | Official page |
|---|---|---|---|
| `yt-dlp.exe` | `工具\` | Parse and download from YouTube / X / Instagram / TikTok etc. | https://github.com/yt-dlp/yt-dlp |
| `ffmpeg.exe` | `工具\` | Merge segments / remux | https://ffmpeg.org/ |
| `N_m3u8DL-RE.exe` | `工具\` | m3u8 / mpd download engine | https://github.com/nilaoda/N_m3u8DL-RE |
| `gallery-dl.exe` | `工具\` | Bulk Instagram / X profile scraping | https://github.com/mikf/gallery-dl |

## Quick start

1. Download and extract this repository to any folder (Chinese characters in the path are fine).
2. Put the 4 third-party engines into the `工具\` folder as shown in the table above.
3. Double-click **`启动.cmd`**: the download service starts in the background, a tray icon appears, and the control panel opens at `http://127.0.0.1:18632/`.
4. Install the Chrome extension once (the launcher copies the extension path to the clipboard; the control panel also walks you through it):
   `chrome://extensions` → turn on Developer mode → Load unpacked → select the `抓取插件` folder. (Firefox extension source: `抓取插件-firefox`; packaged installers: `插件安装包\`.)
5. Browse the web as usual; a download button appears at the top-right of videos / images — click it.

`高级菜单.cmd` keeps the old numbered menu (manual window / Instagram / X / plugin install / download folder / debug window).

Detailed documentation (Chinese):

- `使用说明.txt` — launch, tray, control panel, download methods, FAQ
- `说明文档\抓取使用说明.txt` — full guide for the browser extension + local service
- `说明文档\INS使用说明.txt` — Instagram guide
- `插件安装包\安装说明.txt` — extension installation guide for Chrome / Edge / Firefox

## Repository layout

```
启动.cmd                  One-click launcher (background service + tray + control panel)
高级菜单.cmd              Legacy numbered menu
停止抓取服务.bat           Stop the background service and exit the tray
使用说明.txt               Main manual (Chinese)
程序\                      All scripts and the web control panel
  launch.vbs              Windowless launch wrapper
  launcher.ps1            Launcher: start / tray / stop / stopquiet / restart / status
  tray.ps1                Tray icon and right-click menu
  sniff_server.ps1        Local HTTP service (127.0.0.1:18632)
  panel.html              Web control panel page
  download.ps1            Manual link download loop
  ins_dl.ps1 / x_dl.ps1   Instagram / X bulk download
  image_dl.ps1            Image download child process
  pickdir.ps1             Folder picker dialog
  ensure_service.ps1      Check and start the service
  check-update.ps1        Check N_m3u8DL-RE updates
抓取插件\                  Chrome / Edge extension (Manifest V3, load unpacked)
抓取插件-firefox\          Firefox extension
插件安装包\                Packaged extensions (zip / xpi) + install guide
配置\                      config.json / ins_settings.json / 图标.ico (cookies are git-ignored)
说明文档\                  Detailed manuals (Chinese)
备用入口\                  Legacy command-line entries (manual window, INS, X, debug service, update check)
```

## Configuration (`配置\config.json`)

| Key | Description |
|---|---|
| `Port` | Local service port, default `18632` |
| `DownloadDir` | Download folder; leave empty to use `output\` under this folder |
| `Proxy` | Proxy, e.g. `http://127.0.0.1:7897`; empty = auto-detect common proxy ports |
| `NameMode` | `title` = name files after the page title, `num` = number files 1, 2, 3… |
| `Threads` | Download threads per job, default `64` |
| `MaxParallel` | Parallel jobs, default `2` |

## X (Twitter) downloads need `cookies.txt`

X (Twitter) requires a logged-in session for most video downloads. If X downloads fail (for example "login required", 403, or the video simply won't download), export your x.com login cookies in **Netscape cookie format** and save the file as `配置\cookies.txt`, then try again:

- The file stays on your own PC and is listed in `.gitignore` — never upload or share it.
- Without `配置\cookies.txt`, X downloads may not work.

## What's new (2026-12-20)

- Added the **one-click launcher** (`启动.cmd` + `程序\launcher.ps1`, `tray.ps1`, `launch.vbs`): no console window, tray icon with menu (including start with Windows) and automatic opening of the control panel.
- Added the **web control panel** (`程序\panel.html`): service status, task progress and history, paste-link download, download folder picker, extension status / setup guide, bulk entry points and stop button.
- Added **extension install packages** (`插件安装包\`: Chrome/Edge zip, Firefox xpi and installation guide).
- Reorganized the folder layout: scripts → `程序\`, engines → `工具\`, configs → `配置\`, docs → `说明文档\`, legacy entries → `备用入口\`.

## Notes & disclaimer

- This tool only invokes the third-party download engines you place in `工具\` (yt-dlp / ffmpeg / N_m3u8DL-RE / gallery-dl). It **does not bundle** those engines and contains no login cookies — `cookies.txt` / `ins_cookies.txt` are exported and kept locally by the user (they are git-ignored).
- For content that requires login, requests carry the login state (cookies) already present in your browser; only use it for content you are entitled to access.
- For personal study and lawful use only. Respect the terms of service of target websites and local laws. Do not download or distribute infringing content; you are solely responsible for any consequences of using this tool.

## License

[MIT](LICENSE)

---

## 简体中文

一个 Windows 下的网页视频 / 图片下载小工具：**浏览器扩展 + 本地 PowerShell 服务**，带一键启动、系统托盘图标和浏览器控制面板。

在网页的 `<video>`、图片上悬浮一个下载按钮，点一下就把任务交给本地服务，由本地下载内核完成解析、下载与合并；也支持手动粘贴链接下载。

### 功能特性

- **一键启动**：双击 `启动.cmd` —— 后台启动本地下载服务（`127.0.0.1:18632`，无黑窗口），右下角出现托盘图标（右键菜单：打开控制面板 / 打开下载目录 / 打开插件设置 / 重启下载服务 / 开机自动启动 / 停止服务并退出），并用 Chrome 打开控制面板。
- **网页控制面板**（`http://127.0.0.1:18632/`）：服务状态（下载目录 / yt-dlp 是否就绪 / 当前代理）、下载任务进度与历史（可「清空已结束」）、粘贴链接直接下载（YouTube / X / INS 整页链接、`.m3u8` / `.mpd`、直链 mp4、图片）、下载目录（打开 / 选择文件夹 / 手填路径）、浏览器插件状态检测与一键安装引导、手动粘贴窗口 / INS 博主批量 / X 博主批量的入口，以及「停止服务」按钮。
- **网页一键下载**：Chrome / Edge 与 Firefox 扩展会在视频、图片右上角注入下载按钮，点击即提交任务。
- **站点支持**：YouTube / X（Twitter）/ Instagram / TikTok / Facebook / Vimeo / Twitch / Reddit 等一整页地址交给 `yt-dlp`；`.m3u8` / `.mpd` 走 `N_m3u8DL-RE`；直链 `.mp4/.flv/.ts/.mkv/.webm/.mov` 与图片直链走 ffmpeg / 独立图片通道。
- **图片与批量**：X 单帖多图、Instagram 帖子多图；Instagram 博主主页批量（`gallery-dl`）；X 博主主页 / 点赞页 / 媒体页批量。
- **手动下载窗口**（`备用入口\下载视频.bat` 或 `高级菜单.cmd`）：直接粘贴视频页地址、m3u8 地址或图片直链。
- **插件安装包**：`插件安装包\` 里提供打包好的 Chrome/Edge zip、Firefox xpi 及安装说明，方便分享给别人。
- **下载目录可配置**，同名文件不覆盖（自动追加 `_2`、`_3` 或数字编号）。
- **代理自动探测**：自动探测本机常见代理端口（7897 / 7890 / 7891 / 10808 / 10809 / 1080 / 8888 / 8080），也可在 `配置\config.json` 里指定。
- **零编译依赖**：全部是 Windows 自带的 PowerShell 脚本 + 浏览器扩展。

### 使用前准备：第三方内核（不随仓库提供）

由于体积和各自许可的原因，下面 4 个第三方可执行文件不放进仓库，请从官方发布页下载后放进 `工具\` 目录：

| 文件 | 放置位置 | 用途 | 官方地址 |
|---|---|---|---|
| `yt-dlp.exe` | `工具\` | YouTube / X / Instagram / TikTok 等站点解析下载 | https://github.com/yt-dlp/yt-dlp |
| `ffmpeg.exe` | `工具\` | 合并切片 / 转封装 | https://ffmpeg.org/ |
| `N_m3u8DL-RE.exe` | `工具\` | m3u8 / mpd 下载内核 | https://github.com/nilaoda/N_m3u8DL-RE |
| `gallery-dl.exe` | `工具\` | Instagram / X 主页批量抓取 | https://github.com/mikf/gallery-dl |

### 快速开始

1. 下载本仓库并解压到任意目录（路径里可以有中文）。
2. 按上表把 4 个第三方内核放进 `工具\` 目录。
3. 双击 **`启动.cmd`**：后台服务启动，托盘图标出现，控制面板自动打开（`http://127.0.0.1:18632/`）。
4. 首次使用安装一次 Chrome 扩展（启动器会把插件路径复制到剪贴板，控制面板里也有引导）：
   `chrome://extensions` → 打开「开发者模式」→「加载已解压的扩展程序」→ 选择 `抓取插件` 文件夹。（Firefox 扩展源码在 `抓取插件-firefox`；打包好的安装包在 `插件安装包\`。）
5. 正常浏览网页，视频 / 图片右上角出现下载按钮，点击即可。

`高级菜单.cmd` 保留原来的编号菜单（手动窗口 / INS / X / 安装插件 / 设置目录 / 调试窗口）。

更详细的中文说明见：

- `使用说明.txt` —— 一键启动、托盘、控制面板、各种下载方式与常见问题
- `说明文档\抓取使用说明.txt` —— 浏览器扩展 + 本地服务的完整使用说明
- `说明文档\INS使用说明.txt` —— Instagram 使用说明
- `插件安装包\安装说明.txt` —— Chrome / Edge / Firefox 插件安装说明

### 目录结构

```
启动.cmd                  一键启动（后台服务 + 托盘 + 控制面板）
高级菜单.cmd              旧版编号菜单
停止抓取服务.bat           停止后台服务并退出托盘
使用说明.txt               主使用说明
程序\                      所有脚本与控制面板页面
  launch.vbs              无窗口启动包装
  launcher.ps1            启动器：start / tray / stop / stopquiet / restart / status
  tray.ps1                托盘图标与右键菜单
  sniff_server.ps1        下载服务本体（127.0.0.1:18632）
  panel.html              网页控制面板
  download.ps1            手动粘贴链接下载逻辑
  ins_dl.ps1 / x_dl.ps1   INS / X 博主批量下载
  image_dl.ps1            图片下载子进程
  pickdir.ps1             目录选择框
  ensure_service.ps1      守护脚本
  check-update.ps1        检查 N_m3u8DL-RE 更新
抓取插件\                  Chrome / Edge 扩展（加载已解压的扩展程序）
抓取插件-firefox\          Firefox 扩展
插件安装包\                打包好的扩展（zip / xpi）与安装说明
配置\                      config.json / ins_settings.json / 图标.ico（登录 Cookie 已被 .gitignore 忽略）
说明文档\                  详细功能说明
备用入口\                  旧式命令行入口（手动窗口、INS、X、调试服务、检查更新）
```

### 配置说明（`配置\config.json`）

| 键 | 说明 |
|---|---|
| `Port` | 本地服务端口，默认 `18632` |
| `DownloadDir` | 下载目录；留空则使用本目录下的 `output\` |
| `Proxy` | 代理，例如 `http://127.0.0.1:7897`；留空 = 自动探测常见代理端口 |
| `NameMode` | `title` = 按网页标题命名，`num` = 按 1、2、3… 编号 |
| `Threads` | 每个任务的下载线程数，默认 `64` |
| `MaxParallel` | 同时下载的任务数，默认 `2` |

### X（推特）下载需要 `cookies.txt`

X（推特）的视频下载需要登录态。如果 X 的下载失败（例如提示需要登录、403、下不了），请把登录 x.com 后的 Cookie 导出为 **Netscape 格式**，保存为 `配置\cookies.txt`，然后重试：

- 该文件只保存在你自己电脑上，且已被 `.gitignore` 忽略——请勿上传或分享。
- 没有 `配置\cookies.txt` 时，X 的下载可能无法使用。

### 本次更新（2026-12-20）

- 新增**一键启动**（`启动.cmd` + `程序\launcher.ps1`、`tray.ps1`、`launch.vbs`）：无黑窗口，托盘图标右键菜单（含开机自动启动），自动打开控制面板。
- 新增**网页控制面板**（`程序\panel.html`）：服务状态、任务进度与历史、粘贴链接下载、下载目录选择、插件状态检测与安装引导、批量下载入口、停止服务按钮。
- 新增**插件安装包**（`插件安装包\`：Chrome/Edge zip、Firefox xpi 及安装说明）。
- 目录重新整理：脚本 → `程序\`，下载内核 → `工具\`，配置 → `配置\`，文档 → `说明文档\`，旧式入口 → `备用入口\`。

### 说明与免责声明

- 本工具只负责调用你放进 `工具\` 的第三方下载内核（yt-dlp / ffmpeg / N_m3u8DL-RE / gallery-dl），**不包含**这些内核本身，也不包含任何登录 Cookie——`cookies.txt`、`ins_cookies.txt` 由使用者自行导出并保存在本机（`.gitignore` 已忽略它们）。
- 需要登录才能看的内容，会在请求时携带你在浏览器中已有的登录状态（Cookie）；请只用于你本人有权访问的内容。
- 本工具仅供个人学习与合法用途使用。请遵守目标网站的条款与所在地区法律，不要下载或传播侵权内容；因使用本工具产生的一切后果由使用者自行承担。

### 许可证

[MIT](LICENSE)