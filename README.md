# 悠悠下载器（Youyou Downloader）

一个 Windows 下的网页视频 / 图片下载小工具：**浏览器扩展 + 本地 PowerShell 服务**。

在网页的 `<video>`、图片上悬浮一个下载按钮，点一下就把任务交给本地服务，由本地下载内核完成解析、下载与合并；也支持手动粘贴链接下载。

## 功能特性

- **一键下载**：Chrome / Edge 与 Firefox 扩展会在视频、图片右上角注入下载按钮，点击即提交任务。
- **站点支持**：YouTube / X（Twitter）/ Instagram / TikTok / Facebook / Vimeo / Twitch / Reddit 等一整页地址交给 `yt-dlp`；`.m3u8` / `.mpd` 走 `N_m3u8DL-RE`；直链 `.mp4/.flv/.ts/.mkv/.webm/.mov` 与图片直链走 ffmpeg / 独立图片通道。
- **图片与批量**：X 单帖多图、Instagram 帖子多图；Instagram 博主主页批量（`gallery-dl`）；X 博主主页 / 点赞页 / 媒体页批量。
- **手动下载窗口**：直接粘贴视频页地址、m3u8 地址或图片直链。
- **下载目录可配置**，同名文件不覆盖（自动追加 `_2`、`_3` 或数字编号）。
- **代理自动探测**：自动探测本机常见代理端口（7897 / 7890 / 10809 / 10808），也可在 `config.json` 里指定。
- **零编译依赖**：全部是 Windows 自带的 PowerShell 脚本 + 浏览器扩展。

## 使用前准备：第三方内核（不随仓库提供）

由于体积和各自许可的原因，下面 4 个第三方可执行文件不放进仓库，请从官方发布页下载后放到指定位置：

| 文件 | 放置位置 | 用途 | 官方地址 |
|---|---|---|---|
| `yt-dlp.exe` | 根目录 | YouTube / X / Instagram / TikTok 等站点解析下载 | https://github.com/yt-dlp/yt-dlp |
| `ffmpeg.exe` | 根目录 | 合并切片 / 转封装 | https://ffmpeg.org/ |
| `N_m3u8DL-RE.exe` | 根目录 | m3u8 / mpd 下载内核 | https://github.com/nilaoda/N_m3u8DL-RE |
| `gallery-dl.exe` | `_tools\` 子目录 | Instagram / X 主页批量抓取 | https://github.com/mikf/gallery-dl |

## 快速开始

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

## 目录结构

```
启动.cmd                 菜单入口
抓取服务.bat            启动本地抓取服务（默认端口 18632）
下载视频.bat            手动粘贴链接下载入口
INS下载.bat / X下载.bat  主页批量下载入口
停止抓取服务.bat         停止本地服务
sniff_server.ps1        本地 HTTP 服务本体（PowerShell）
download.ps1            m3u8 / 直链 下载循环
ins_dl.ps1 / x_dl.ps1   Instagram / X 批量下载
image_dl.ps1            图片下载子进程
pickdir.ps1             目录选择对话框
ensure_service.ps1      检查并启动服务
check-update.ps1        检查 N_m3u8DL-RE 更新
抓取插件\               Chrome / Edge 扩展（Manifest V3）
抓取插件-firefox\       Firefox 扩展
config.json             端口 / 下载目录 / 线程 / 代理等配置
ins_settings.json       Instagram 下载配置示例
```

## 配置说明（`config.json`）

| 键 | 说明 |
|---|---|
| `Port` | 本地服务端口，默认 `18632` |
| `DownloadDir` | 下载目录；留空则使用本目录下的 `output\` |
| `Proxy` | 代理，如 `http://127.0.0.1:7897`；留空 = 自动探测常见代理端口 |
| `NameMode` | `title` = 用网页标题命名，`num` = 用 1、2、3 编号 |
| `Threads` | 单任务下载线程数，默认 `64` |
| `MaxParallel` | 并行任务数，默认 `2` |

## 说明与免责声明

- 本工具只负责调用系统里已有的第三方下载内核（yt-dlp / ffmpeg / N_m3u8DL-RE / gallery-dl），**不包含**这些内核本身，也不包含任何登录 Cookie——`cookies.txt`、`ins_cookies.txt` 由使用者自行导出并保存在本机（`.gitignore` 已忽略它们）。
- 需要登录才能看的内容，会在请求时携带你在浏览器中已有的登录状态（Cookie）；请只用于你本人有权访问的内容。
- 本工具仅供个人学习与合法用途使用。请遵守目标网站的条款与所在地区法律，不要下载或传播侵权内容；因使用本工具产生的一切后果由使用者自行承担。

## 许可证

[MIT](LICENSE)