# 哪些东西不是这个项目自己写的

这个仓库里绝大部分文件是这个项目自己写的（脚本、插件、工具、测试、文档）。下面列的是例外：**别人的代码、别人的图、从设备上取出来再改的东西**。
每一项都写了：是什么、从哪来、许可证（文件里写明了的才写，没核对过的标"待核实"）、这个项目改了哪里。

先说两件还没定的事，公开发布之前要机主拍板：

1. **这个仓库自己的许可**：代码 AGPL-3.0-or-later（根目录 `LICENSE`），文档和图片 CC BY-NC-SA 4.0（`LICENSE-docs.md`）。
   选 AGPL 的原因：`koreader/` 下的插件直接调用 KOReader（AGPL-3.0）的内部模块，带着的 azwreader 是 GPL-3.0-or-later，AGPL 和两者都相容，也是最严格的一档。
2. **第 2、3 节的东西（亚马逊的程序包和图标、一本书的商业封面）没有再分发的授权，版权归各自的权利人。**
   机主决定这一版随仓库带上它们，目的是让同型号的机器能直接装；它们不在上面两份许可的范围内。权利人提出要求时会撤下——
   每一项下面都写了拿掉之后怎么用自己的机器重新做出来。

---

## 1. 带在仓库里的第三方代码

### azwreader.koplugin（让 KOReader 直接读 AZW3）

| | |
| --- | --- |
| 位置 | `koreader/azwreader.koplugin/`（改过的，装到设备上的就是这份）；`koreader/azwreader.koplugin.orig-0.10.1/`（上游原版，只留作对照，不安装） |
| 上游 | GitHub `Darthagnon/azwreader-koreader`，版本 0.10.1（`_meta.lua` 里的版本号） |
| 许可证 | 目录里的 `LICENSE` 文件只有一行：`GPL-3.0-or-later`。机主的操作日志（不在本仓库）里当时记的是"AGPLv3"，两处不一致，**没有回上游核对过** |
| 上游文件的指纹 | `koreader/azwreader.md5`（10 个文件，是**原版**的；原版目录逐个对得上，改版目录有两个文件对不上——正是下面改过的那两个） |

这个项目对它的改动（其余 8 个文件和原版逐字节相同）：

| 文件 | 改了什么 |
| --- | --- |
| `azwcache.lua` | **新增**，这个项目写的：解包结果的缓存（文件没变就不重新解） |
| `azw3document.lua` | 3 行改动：解包改走 `azwcache`，日志里注明是不是用了缓存；另加 21 行：封面墙优先用服务器增强过的封面（`/mnt/us/claude/thumb-cache/`），没有就用书里自带的 |
| `kf8extractor.lua` | 加 1 行：解包时多留一份原始正文 `raw.ml`，给 `kindlesync` 插件做位置换算用 |

想看确切的差别：`diff -r koreader/azwreader.koplugin.orig-0.10.1 koreader/azwreader.koplugin`。改动处的注释都带着"步骤 611 / 614"和"Claude 加"的字样。

---

## 2. 从亚马逊固件里取出来、改过的东西

### 四个顶栏程序包

| | |
| --- | --- |
| 位置 | `assets/system-ui-fw5.13.6/kaf.jar`、`kaf-zh.jar`、`searchbar-assets.jar`、`Reader-utils.jar` |
| 来源 | Kindle Voyage 固件 5.13.6 的 `/opt/amazon/ebook/lib/` 下的同名文件，亚马逊的专有程序，**没有再分发的授权** |
| 指纹 | `orig.md5` = 亚马逊原包；`new.md5` = 改过的包（`device/ui/` 下有同样的两份，装到设备上用） |
| 怎么做出来的 | `device/ui/build_ui.py`，输入是原包目录。脚本自己核对"除了下面列的，其余条目逐字节不变" |

改了什么（依据 `device/ui/build_ui.py` 开头的说明）：

| 包 | 改动 |
| --- | --- |
| `searchbar-assets.jar` | `discovery*.png`（goodreads 图标）换成系统自带的同步图标（取自同一固件的 `systembarresources.jar`，缩到 50×50）；`store*.png`（商店图标）换成这个项目自己画的 K |
| `kaf-zh.jar` | 一个字符串："商店" → "KOReader" |
| `kaf.jar` | 一个字符串："goodreads" → "同步"；几个类里 Goodreads / 商店的应用名 → `com.claude.sync` / `com.claude.koreader` |
| `Reader-utils.jar` | `SwitchAppUtils` 等三个类里 Goodreads / 商店的应用名 → 同上（管"在书里点这两个按钮"） |

不想带这四个包的做法：从自己的设备上取 `/opt/amazon/ebook/lib/`，按 `orig.md5` 核对，自己跑 `build_ui.py`（用法见 [docs/features/system-ui-buttons.md](docs/features/system-ui-buttons.md)）。

### 含亚马逊原图标的对照图

- `device/ui/图标-原来和新的.png`：换按钮时做的"原来 / 新的"对照图，里面有亚马逊的原图标。只是过程记录，不安装。

### 只在设备上、没进仓库的

- `/mnt/us/claude/ui/kindleui-icons/` 下的原生图标（从设备自己的 `searchbar-assets.jar`、`systembarresources.jar` 里解出来的二十几张 PNG）：**不在仓库里**。
  仓库里的 `device/ui/k-badge.png`、`night-on.png`、`night-off.png` 是这个项目自己画的（`device/ui/make_topbar_icons.py`），不含系统素材。
- 屏幕的波形表（`/proc/eink/waveform/data`）和由它生成的夜间补丁 `wf/night.patch`：面板厂的标定数据，**不在仓库里**，也不通用，各人用 `tools/` 从自己的设备生成。

---

## 3. 别人的图

| 文件 | 是什么 | 说明 |
| --- | --- | --- |
| `device/covers/1q84-butterfly.jpg` | 一本书的商业封面 | 版权属于出版方。机主给自己那本书挂的封面；`install.sh` 会把它推到设备上，`covers/apply.sh` 按机主那本书在书架库里的标识去登记，别人的设备上对不上任何条目 |
| `device/covers/koreader-logo-official.png` | KOReader 的官方标志 | 来自 KOReader 官方仓库的 `resources/koreader.png`（`make_covers.py` 的注释）。标志能不能再分发**待核实** |
| `device/covers/koreader-launcher-original.png` | 文件名说是 KOReader 启动脚本原来带的图标 | 来历只有文件名这一条线索，**没有核对** |
| `device/covers/koreader*.jpg`、`koreader-icon.png`、`koreader-icon-line.txt` | 这个项目用上面的标志做的几版 KOReader "封面"和写进启动脚本的图标 | 是标志的派生图 |
| `device/covers/clippings*.jpg` | 自画的"我的剪贴"封面（多版候选） | 图是这个项目画的，但上面印着机主划过的句子（出自一本在版的小说），用的是机主自己装的一款商业字体渲染的。字体文件本身不在仓库里 |

`device/covers/dictionary*.jpg` 和锁屏背景（`server/make_backgrounds.py` 现做）是这个项目自己画的。

---

## 4. 不在仓库里、但这套东西要用到的别人的软件

都要自己去取，仓库不分发。版本是原环境实际用的。

| 软件 | 用它做什么 | 来源 / 许可证 |
| --- | --- | --- |
| WinterBreak2 越狱和它带来的环境（`/var/local/kmc`：包管理器 KPM、脚本启动器、FBInk、fbdepth） | 一切的前提；锁屏和提示条用 FBInk 画，老办法的夜间用 fbdepth | kindlemodding.org。许可证各组件不同，这里没逐个核对 |
| KOReader v2026.07.1 | 第二个阅读器；它自带的 `luajit` 和 `dropbear` 还被这个项目的设备端脚本直接拿来用 | koreader.rocks / GitHub `koreader/koreader`，AGPL-3.0 |
| Project: Title v3.8.3 | KOReader 的封面墙 | GitHub `joshuacant/ProjectTitle`。许可证**待核实** |
| Tailscale 1.104.7（linux arm） | 不在家时 Kindle 连回家里的服务器 | tailscale.com 的官方静态包，BSD-3-Clause |
| 霞鹜文楷 v1.530 | KOReader 的正文字体、服务器上给封面写书名 | GitHub `lxgw/LxgwWenKai`，SIL OFL 1.1 |
| Calibre-Web-Automated v4.0.8 | 家里的书库（`server/ebook-library.compose.yaml` 里钉了镜像摘要） | Docker Hub `crocodilestick/calibre-web-automated`。许可证这里没核对 |
| ImageMagick、Python 3、Pillow | 服务器上做封面增强（ImageMagick）、跑服务和工具（Python）；几个出图的工具要 Pillow | 各自的许可证 |

设备上还用到固件自带的东西（`sqlite3`、`lipc-*`、`wget`、`curl`、系统中文字体）——都是按路径调用，没有复制。

---

## 5. 参考过的资料

代码注释里提到的、帮了忙的公开资料（没有复制它们的代码）：

- 按操作日志当时的记录和 azwreader 自己 README 里的说法，它的 KF8 解包参照了 Calibre 的 MOBI8 读取代码。
- KOReader 的源码（`koreader/kindleui.koplugin/check_kindleui.py`、`koreader/menu/check_menu_ids.py` 会对着一份 v2026.07.1 的源码树做静态检查）。
- Tailscale 官方博客讲越狱 Kindle 的文章（用户态模式的做法）。
- 夜间模式那几步（[docs/features/night-mode.md](docs/features/night-mode.md)、[waveform-anatomy.md](docs/features/waveform-anatomy.md)）：公开项目 kindle-kdc（在一台 PW4 上做自定义波形，对 `/proc/eink/waveform/data` 的结构和重新加载入口的描述）；KOReader 显示代码 `framebuffer_mxcfb.lua` 里对各代 Kindle 的注释、FBInk 收录的内核头文件 `mxcfb-kindle.h`；MobileRead 上的 Fake Night Mode 讨论。
- 风险说明（[docs/risks.md](docs/risks.md)）里引用的 E Ink 专利：US 10,163,406、US 10,475,396、US 9,726,957、US 2013/0194250。引的是原文片段，结论是我们自己的推断。
