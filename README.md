# Youyou Downloader (悠悠下载器)

**English** | [简体中文](#简体中文)

A lightweight Windows tool for downloading web videos and images: a **browser extension + local PowerShell service**.

It adds a download button to the top-right corner of `<video>` elements and images on web pages. One click hands the job to the local service, which parses, downloads and merges the file with local download engines. Pasting a link manually is also supported.

## Features

- **One-click download**: the Chrome / Edge and Firefox extensions inject a download button into the top-right of videos and images; clicking it submits the job.
- **Supported sites**: page URLs from YouTube / X (Twitter) / Instagram / TikTok / Facebook / Vimeo / Twitch / Reddit are handled by `yt-dlp`; `.m3u8` / `.mpd` by `N_m3u8DL-RE`; direct `.mp4/.flv/.ts/.mkv/.webm/.mov` links and direct image URLs go through ffmpeg / a dedicated image channel.
- **Images & bulk**: multiple images in one X or Instagram post; bulk Instagram profile downloads (`gallery-dl`); bulk X profile / likes / media pages.
- **Manual download window**: paste a video page URL, an m3u8 URL or a direct image link.
- **Configurable download folder**; existing files are never overwritten (`_2`, `_3` suffixes or numeric names).
- **Automatic proxy detection** (7897 / 7890 / 10809 / 10808), or set it in `config.json`.
- **No compilation required**: plain Windows PowerShell scripts + browser extensions.

## Third-party engines (not included)

For size and license reasons, the following 4 third-party executables are not included in this repository. Download them from their official release pages and put them in place:

| File | Location | Purpose | Official page |
|---|---|---|---|
| `yt-dlp.exe` | repo root | Parse and download from YouTube / X / Instagram / TikTok etc. | https://github.com/yt-dlp/yt-dlp |
| `ffmpeg.exe` | repo root | Merge segments / remux | https://ffmpeg.org/ |
| `N_m3u8DL-RE.exe` | repo root | m3u8 / mpd download engine | https://github.com/nilaoda/N_m3u8DL-RE |
| `gallery-dl.exe` | `_tools\` subfolder | Bulk Instagram / X profile scraping | https://github.com/mikf/gallery-dl |

## Quick start

1. Download and extract this repository to any folder (Chinese characters in the path are fine).
2. Place the 4 third-party engines as shown in the table above.
3. Double-click **`启动.cmd`** to open the menu:
   - `1` Start the capture service (keep the console window open)
   - `5` Show Chrome extension install steps (`chrome://extensions` → Developer mode → Load unpacked → select the `抓取插件` folder)
   - `4` Set the download folder
   - `7` / `8` Bulk download from an Instagram / X profile
   - `2` Paste a link manually
4. Browse the web as usual; a download button appears at the top-right of videos / images — click it.

The Firefox extension lives in `抓取插件-firefox`; see `抓取使用说明.txt` for installation.

Detailed documentation (Chinese):

- `抓取使用说明.txt` — full guide for the browser extension + local service
- `使用说明.txt` — m3u8 manual download window, INS / X bulk download
- `INS使用说明.txt` — Instagram guide

## Repository layout

```
启动.cmd                 Menu entry
抓取服务.bat             Start the local capture service (default port 18632)
下载视频.bat             Manual link download entry
INS下载.bat / X下载.bat  Profile bulk download entries
停止抓取服务.bat          Stop the local service
sniff_server.ps1        Local HTTP service (PowerShell)
download.ps1            m3u8 / direct link download loop
ins_dl.ps1 / x_dl.ps1   Instagram / X bulk download
image_dl.ps1            Image download child process
pickdir.ps1             Folder picker dialog
ensure_service.ps1      Check and start the service
check-update.ps1        Check N_m3u8DL-RE updates
抓取插件\               Chrome / Edge extension (Manifest V3)
抓取插件-firefox\       Firefox extension
config.json             Port / download folder / threads / proxy settings
ins_settings.json       Instagram download settings example
```

## Configuration (`config.json`)

| Key | Description |
|---|---|
| `Port` | Local service port, default `18632` |
| `DownloadDir` | Download folder; leave empty to use `output\` under this folder |
| `Proxy` | Proxy, e.g. `http://127.0.0.1:7897`; empty = auto-detect common proxy ports |
| `NameMode` | `title` = name files after the page title, `num` = number files 1, 2, 3… |
| `Threads` | Download threads per job, default `64` |
| `MaxParallel` | Parallel jobs, default `2` |

## Notes & disclaimer

- This tool only invokes the third-party download engines already present on your system (yt-dlp / ffmpeg / N_m3u8DL-RE / gallery-dl). It **does not bundle** those engines and contains no login cookies — `cookies.txt` / `ins_cookies.txt` are exported and kept locally by the user (they are git-ignored).
- For content that requires login, requests carry the login state (cookies) already present in your browser; only use it for content you are entitled to access.
- For personal study and lawful use only. Respect the terms of service of target websites and local laws. Do not download or distribute infringing content; you are solely responsible for any consequences of using this tool.

## License

[MIT](LICENSE)

---

## 简体中文

一个 Windows 下的网页视频 / 图片下载小工具：**浏览器扩展 + 本地 PowerShell 服务**。

在网页的 `<video>`、图片上悬浮一个下载按钮，点一下就把任务交给本地服务，由本地下载内核完成解析、下载与合并；也支持手动粘贴链接下载。

### 功能特性

- **一键下载**：Chrome / Edge 与 Firefox 扩展会在视频、图片右上角注入下载按钮，点击即提交任务。
- **站点支持**：YouTube / X（Twitter）/ Instagram / TikTok / Facebook / Vimeo / Twitch / Reddit 等一整页地址交给 `yt-dlp`；`.m3u8` / `.mpd` 走 `N_m3u8DL-RE`；直链 `.mp4/.flv/.ts/.mkv/.webm/.mov` 与图片直链走 ffmpeg / 独立图片通道。
- **图片与批量**：X 单帖多图、Instagram 帖子多图；Instagram 博主主页批量（`gallery-dl`）；X 博主主页 / 点赞页 / 媒体页批量。
- **手动下载窗口**：直接粘贴视频页地址、m3u8 地址或图片直链。
- **下载目录可配置**，同名文件不覆盖（自动追加 `_2`、`_3` 或数字编号）。
- **代理自动探测**：自动探测本机常见代理端口（7897 / 7890 / 10809 / 10808），也可在 `config.json` 里指定。
- **零编译依赖**：全部是 Windows 自带的 PowerShell 脚本 + 浏览器扩展。

### 使用前准备：第三方内核（不随仓库提供）

由于体积和各自许可的原因，下面 4 个第三方可执行文件不放进仓库，请从官方发布页下载后放到指定位置：

| 文件 | 放置位置 | 用途 | 官方地址 |
|---|---|---|---|
| `yt-dlp.exe` | 根目录 | YouTube / X / Instagram / TikTok 等站点解析下载 | https://github.com/yt-dlp/yt-dlp |
| `ffmpeg.exe` | 根目录 | 合并切片 / 转封装 | https://ffmpeg.org/ |
| `N_m3u8DL-RE.exe` | 根目录 | m3u8 / mpd 下载内核 | https://github.com/nilaoda/N_m3u8DL-RE |
| `gallery-dl.exe` | `_tools\` 子目录 | Instagram / X 主页批量抓取 | https://github.com/mikf/gallery-dl |

### 快速开始

1. 下载本仓库并解压到任意目录（路径里可以有中文）。
2. 按上表把 4 个第三方内核放到对应位置。
3. 双击 **`启动.cmd`**，打开菜单：
   - `1` 启动抓取服务（黑窗口保持打开）
   - `5` 查看安装 Chrome 扩展的步骤（`chrome://extensions` → 开发者模式 → 加载已解压的扩展程序 → 选择 `抓取插件` 文件夹）
   - `4` 设置下载目录
   - `7` / `8` 分别是 Instagram / X 的博主主页批量下载
   - `2` 手动粘贴链接下载
4. 正常浏览网页，视频 / 图片右上角出现下载按钮，点击即可。

Firefox 扩展在 `抓取插件-firefox` 目录，安装方式见 `抓取使用说明.txt`。

更详细的中文说明见：

- `抓取使用说明.txt` —— 浏览器扩展 + 本地服务的完整使用说明
- `使用说明.txt` —— m3u8 手动下载窗口、INS / X 批量下载
- `INS使用说明.txt` —— Instagram 使用说明

### 说明与免责声明

- 本工具只负责调用系统里已有的第三方下载内核（yt-dlp / ffmpeg / N_m3u8DL-RE / gallery-dl），**不包含**这些内核本身，也不包含任何登录 Cookie——`cookies.txt`、`ins_cookies.txt` 由使用者自行导出并保存在本机（`.gitignore` 已忽略它们）。
- 需要登录才能看的内容，会在请求时携带你在浏览器中已有的登录状态（Cookie）；请只用于你本人有权访问的内容。
- 本工具仅供个人学习与合法用途使用。请遵守目标网站的条款与所在地区法律，不要下载或传播侵权内容；因使用本工具产生的一切后果由使用者自行承担。

### 许可证

[MIT](LICENSE)