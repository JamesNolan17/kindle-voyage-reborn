# 仓库里每个文件装到哪里

仓库是按"这个文件在哪台机器上跑"分目录的，和它们在设备上的位置**不是一一对应**。最容易弄错的一点先说：

> `device/core/` 和 `device/ui/` 里的脚本，装到 Kindle 上都是**直接放在 `/mnt/us/claude/` 下**，没有 `core/`、`ui/` 这两层。
> Kindle 上的 `/mnt/us/claude/ui/` 目录里只放四个改好的程序包、两份指纹清单和原生图标。

约定：`$D` = Kindle 上的 `/mnt/us/claude/`；`$KO` = `/mnt/us/koreader/`；`~bin` = 服务器上的 `~/nas-admin/bin/`。
"谁来装"一栏：**code** = `install/install.sh code` 自动推；**手工** = 自己拷；**—** = 不部署，在电脑或服务器上直接用。

| 仓库目录 | 是什么 | 去向 |
| --- | --- | --- |
| `device/core/` | 小管家和基础脚本 | Kindle `$D/`（`emergency.sh` 例外：`/mnt/us/emergency.sh`） |
| `device/ui/` | 顶栏、阅读模式、直开、常驻、夜间、波形表 | Kindle `$D/`（指纹清单进 `$D/ui/`） |
| `device/covers/` `device/bg/` | 主页封面、锁屏背景的位置文件 | Kindle `$D/covers/`、`$D/bg/` |
| `device/rescue/` | 事故时准备的救援脚本 | 平时不装 |
| `koreader/` | KOReader 的插件、补丁、菜单、设置 | Kindle `$KO/` 下各处，全部手工 |
| `assets/system-ui-fw5.13.6/` | 改好的四个系统界面包 | Kindle `$D/ui/` |
| `server/` | 服务器上的服务和远程维护工具 | 服务器 `~bin`，手工，文件名加 `kindle_` 前缀 |
| `ebook/` | 新书入库的自动整理 | 服务器 `~bin`，手工，文件名加 `ebook_` 前缀 |
| `tools/` | 离线工具 | 不部署 |
| `install/` | 安装 / 恢复脚本和机主的恢复手册 | 在仓库里原地运行 |
| `tests/` | 测试 | 不部署 |
| `archive/` | 一次性的历史脚本 | 不部署，不要运行 |
| `assets/images/` | 文档里用的图（`raw/` 里是没裁剪的原始素材） | 不部署 |
| `docs/`，根目录的 `README.md` `ROADMAP.md` `THIRD-PARTY.md` `.gitignore` | 说明文档、还没做的事的清单、第三方来源说明、不进仓库的文件名单 | 不部署 |

---

## 1. `device/core/` → Kindle `$D/`

| 仓库里 | Kindle 上 | 谁来装 | 做什么 |
| --- | --- | --- | --- |
| `emergency.sh` | `/mnt/us/emergency.sh` | code | 开机钩子：越狱环境在界面就绪时执行它。先把 KOReader 启动脚本放回书架目录，再启动小管家。删掉它再重启 = 这个项目的一切都不启动 |
| `agent.sh` | `$D/agent.sh` | code | 小管家，常驻：SSH（2233）、Wi-Fi 策略、同步触发、锁屏、白壁纸、充电时备份、充电上限、阅读计时 |
| `sync.sh` | `$D/sync.sh` | code | 和服务器同步一轮：拉书、删撤回的书、上传剪贴、换回整理好的剪贴、写封面缩略图 |
| `fetch.sh` | `$D/fetch.sh` | code | 从服务器取一个文件：先局域网，连不上才走 Tailscale |
| `push.sh` | `$D/push.sh` | code | 把一个文件交给服务器（剪贴、状态、备份包） |
| `draw.sh` | `$D/draw.sh` | code | 画锁屏：背景 + 一句划线 + 阅读时间 + 备份提醒 |
| `toast.sh` | `$D/toast.sh` | code | 屏幕底部的提示条 |
| `backup.sh` | `$D/backup.sh` | code | 充电时把个人数据打成小包交给服务器 |
| `dbg.sh` | `$D/dbg.sh` | code | 调试冻结：远程调试的时段不计入阅读时间 |
| `tap.sh` | `$D/tap.sh` | code | 模拟点一下屏幕（测试用） |
| `key.sh` | `$D/key.sh` | code | 模拟按一下压感翻页键（测试用） |
| `nosleep.sh` | `$D/nosleep.sh` | code | 调试时不让屏保出来 |
| `touchrec.sh` | `$D/touchrec.sh` | code | 触屏记录器的起停（`sync` / `stop` / `status`）；`state-sync.sh` 每次都会叫它一声，保证记录器在跑 |
| `touchrec.lua` | `$D/touchrec.lua` | code | 触屏记录器本身（常驻，KOReader 的 luajit 运行）：旁听触摸屏设备，只在"按着的手指变了"时记一行（[说明](features/touch-recorder.md)） |
| `ss-white.png` | `$D/ss-white.png` | code | 一张纯白图：用来在内存里盖住官方锁屏壁纸 |

## 2. `device/ui/` → Kindle `$D/`（注意：不是 `$D/ui/`）

| 仓库里 | Kindle 上 | 谁来装 | 做什么 |
| --- | --- | --- | --- |
| `ui-buttons.sh` | `$D/ui-buttons.sh` | code | 顶栏按钮换装 / 撤销：登记两个应用名，把四个程序包绑定挂载盖住系统原包，重启界面 |
| `btn-sync.sh` | `$D/btn-sync.sh` | code | 顶栏"同步"按钮点下去跑的脚本：只留一个记号，小管家接手 |
| `btn-koreader.sh` | `$D/btn-koreader.sh` | code | 顶栏"K"按钮点下去跑的脚本：留记号，看守接手切换阅读模式 |
| `mode-watch.sh` | `$D/mode-watch.sh` | code | 阅读模式的看守（常驻）：接"直开"请求、接 K 按钮、管 KOReader 的冻结 / 唤醒、每十几秒摆一遍状态 |
| `mode-toggle.sh` | `$D/mode-toggle.sh` | code | 切换阅读模式（原生 ↔ KOReader），由看守以 root 调用 |
| `ko-launch.sh` | `$D/ko-launch.sh` | code | 启动 KOReader 的实际步骤，可带"直接打开这本书" |
| `ko-after.sh` | `$D/ko-after.sh` | code | KOReader 退出 / 藏到后台之后的收尾：换回原生接着看，或让主页重画 |
| `ko-resident.sh` | `$D/ko-resident.sh` | code | KOReader 留在后台：冻结、唤醒、到点回收 |
| `open-assoc.sh` | `$D/open-assoc.sh` | code | "点 AZW3 由谁来开"的切换：在应用登记表里登记 / 撤掉接管程序 |
| `open-app.lua` | `$D/open-app.lua`，再由 `open-assoc.sh sync` 拷到 `/var/local/claude/open-app.lua` | code + 自动 | 开书接管程序（系统自带的 Lua 运行）：把"要开哪本书"交给看守，原生阅读器不启动 |
| `state-sync.sh` | `$D/state-sync.sh` | code | 把跟着状态走的三样东西一次摆好：谁来开书、夜间标志、顶栏两个小东西；顺带保证触屏记录器在跑 |
| `topbar.sh` | `$D/topbar.sh` | code | 顶栏上 K 徽标和月亮按钮的起停 |
| `topbar.lua` | `$D/topbar.lua` | code | 徽标 / 月亮本身：一个贴在顶栏上的小窗口（KOReader 的 luajit 运行） |
| `topbar-icons.lua` | `$D/topbar-icons.lua` | code | 三张 50×50 图标的数据（由 `make_topbar_icons.py` 生成） |
| `night.sh` | `$D/night.sh` | code | 全局夜间模式的开关和状态；决定走波形表还是驱动反色 |
| `fbgray.lua` | `$D/fbgray.lua` | code | 读屏幕驱动的"灰度方式"标志（正常 / 反色） |
| `x-expose.lua` | `$D/x-expose.lua` | code | 让所有窗口重画一遍（切换夜间之后用） |
| `night-reader.lua` | `$D/night-reader.lua` | code | 夜间时让原生阅读器只更新变了的像素、每隔几页整屏刷一次 |
| `wf-night.sh` | `$D/wf-night.sh` | code | 夜间波形表的开关（`on` / `off` / `status`），平时由 `night.sh` 调用。**里面写死了机主那块屏的两个指纹**（`STOCK=d9dc80b9…` 原厂表、`NIGHT=2f722f92…` 夜间表），换设备要改（见 install.md 第 6 节） |
| `wf-apply.lua` | `$D/wf-apply.lua` | code | 把内核内存里的波形表换成夜间表 / 换回原厂表（先全量比对，全对上才写） |
| `wf-init.lua` | `$D/wf-init.lua` | code | 换表后用 INIT 序列整屏归零一次 |
| `orig.md5` `new.md5` | `$D/ui/orig.md5` `$D/ui/new.md5` | code | 四个系统包的指纹：原包 / 改过的包。`ui-buttons.sh` 换装前两头都核对 |
| `k-badge.png` `night-on.png` `night-off.png` | `$D/ui/kindleui-icons/` 下的 `koreader.png`、`night_on.png`、`night_off.png`（**改名**） | 手工 | KOReader 里仿原生工具栏用的 K 和月亮图标（自己画的） |
| `make_topbar_icons.py` | — | — | 生成 `topbar-icons.lua` 和上面三张 PNG（要 Pillow） |
| `build_ui.py` | — | — | 从设备原包做出四个改过的程序包（要 Pillow）；换固件时要重做 |
| `图标-原来和新的.png` | — | — | 换按钮时的对照图，过程记录（含亚马逊原图标，见 `THIRD-PARTY.md`） |

## 3. `device/covers/`、`device/bg/`、`device/rescue/`

| 仓库里 | Kindle 上 | 谁来装 | 做什么 |
| --- | --- | --- | --- |
| `covers/apply.sh` | `$D/covers/apply.sh` | code | 主页整理，可反复跑：登记自画封面、换 KOReader 图标、隐藏反馈 / 字典 / 用户指南卡片、按钮生效时挪走 KOReader 卡片；**顺带拉起看守 `mode-watch.sh`** |
| `covers/clippings.jpg` | `$D/covers/` 同名 | code | "我的剪贴"的自画封面（定稿） |
| `covers/koreader.jpg` `koreader-icon.png` `koreader-icon-line.txt` | `$D/covers/` 同名 | code | KOReader 的封面、图标、要写进它启动脚本第 4 行的那一行 |
| `covers/1q84-butterfly.jpg` | `$D/covers/` 同名 | code | 机主给自己一本书挂的封面（别人用不上，见 `THIRD-PARTY.md`） |
| `covers/make_covers.py` `make_covers_v2.py` `make_covers_v3.py` `make_covers_v4.py` | — | — | 历次画封面的脚本（v4 是定稿的画法） |
| `covers/clippings-a.jpg` `clippings-b.jpg` `clippings-c.jpg` `clippings-v3a.jpg` `clippings-v3b.jpg` `clippings-v3c.jpg` `clippings-v4b.jpg` `dictionary.jpg` `dictionary-a.jpg` `koreader-circle.jpg` `koreader-light.jpg` | — | — | 没选上的候选图，过程产物 |
| `covers/koreader-logo-official.png` `koreader-launcher-original.png` | — | — | 画 KOReader 封面用的素材（官方标志、启动脚本原来的图标） |
| `bg/bg00.pos` … `bg07.pos` | `$D/bg/` 同名 | code | 8 张锁屏背景各自"底部小字放多高"。背景图 `bg00.png` … `bg07.png` **不在仓库里**，用 `server/make_backgrounds.py` 现做 |
| `rescue/emergency.sh` | 出事时替换 `/mnt/us/emergency.sh` | 手工（USB） | 救援版开机钩子：取证 + 把无线拨回正常。2026-11-26 那次事故期间准备的，**最后没用上** |
| `rescue/on-contact.sh` | —（在服务器上跑） | — | 同一次事故：Kindle 重新联网的第一时间取证。路径是原环境的 |

## 4. `koreader/` → Kindle `$KO/`（全部手工，KOReader 要先退出）

这一节"仓库里"一栏的路径都相对 `koreader/`。只有一行写了全路径：`koreader/tools/typo.lua`——它在 `koreader/` 自己的 `tools/` 子目录里，和仓库根目录的 `tools/`（第 8 节）不是一个地方。

| 仓库里 | Kindle 上 | 做什么 |
| --- | --- | --- |
| `azwreader.koplugin/`：`_meta.lua` `main.lua` `azw3document.lua` `azwcache.lua` `kf8extractor.lua` `kfxextractor.lua` `legacyazwdocument.lua` `mobimeta.lua` `calibre-extensions.lua.example` `LICENSE` `README.md` | `$KO/plugins/azwreader.koplugin/` | 让 KOReader 直接读 AZW3。第三方插件的改版：`azwcache.lua` 是这个项目加的，`azw3document.lua`、`kf8extractor.lua` 改过（见 `THIRD-PARTY.md`） |
| `azwreader.koplugin.orig-0.10.1/`（同名的 10 个文件） | — | 上游原版，只留作对照 |
| `azwreader.md5` | — | 上游原版 10 个文件的指纹 |
| `kindlesync.koplugin/`：`_meta.lua` `main.lua` `krds.lua` `kindlepos.lua` | `$KO/plugins/kindlesync.koplugin/` | 两个阅读器之间接续：开书时读原生的位置和划线；退出时把位置写回原生 |
| `kindleui.koplugin/`：`_meta.lua` `main.lua` `kindleui_bar.lua` `kindleui_aa.lua` `kindleui_goto.lua` `kindleui_more.lua` `kindleui_loc.lua` `kindleui_util.lua` `kindleui_bg.lua` | `$KO/plugins/kindleui.koplugin/` | 仿原生的阅读界面（工具栏、快捷面板、Aa 面板、前往、⋮ 菜单、位置 #N）；`kindleui_bg.lua` 管留在后台；`main.lua` / `kindleui_util.lua` 里有夜间模式的配合 |
| `kindleui.koplugin/说明.md` | — | 这个插件的设计笔记：量到的原生尺寸、接管办法、图标和字体的退回规则、真机验证清单 |
| `kindleui.koplugin/check_kindleui.py` | — | 对着 KOReader 源码树做静态检查（这里没有 Lua 解释器）。源码树位置默认是原环境的路径，用 `--src` 换 |
| `kindleui.koplugin/check_output.txt` | — | 上面那个检查某一次的输出。**是旧的**：停在夜间适配（步骤 641）之前（996 项，插件目录还是原环境的路径），见本文最后一节 |
| `patches/2-kindle-direct-open.lua` | `$KO/patches/` 同名 | KOReader 用户补丁：启动时直接进书，不经过书架页 |
| `menu/reader_menu_order.lua` `menu/filemanager_menu_order.lua` | `$KO/settings/` 同名 | 精简菜单；删掉即恢复默认 |
| `menu/说明.md` `menu/check_menu_ids.py` `menu/check_output.txt` | — | 精简菜单的设计说明、静态检查、检查输出 |
| `settings.reader.lua` | `$KO/settings.reader.lua` | **机主设备的设置快照**，照搬前先看 install.md 第 4 节 |
| `mkset.py` | — | 当时在 KOReader 写出的设置文件上改若干项用的脚本 |
| `koreader/tools/typo.lua`（全路径） | 临时传到设备上跑一次 | 把正文排版参数写进总设置和每本书的记录，让版面和原生一致 |
| `azw-smoke.lua` `azw-cache-test.lua` `kindlesync-test.lua` | 临时传到设备 `/tmp` 跑 | 真机测试（不开界面）：逐本解包、解包缓存、记录文件解析和位置换算 |
| `stage_epub.py` | —（在服务器上跑） | 早期给 KOReader 另存一份 EPUB 的脚本，**已被 azwreader 取代**，留作记录 |

## 5. `assets/system-ui-fw5.13.6/` → Kindle `$D/ui/`

只适用于固件 5.13.6。`ui-buttons.sh` 换装前会核对：`$D/ui/` 里的包 = `new.md5`，系统里的原包 = `orig.md5`，任何一个对不上就不换。

| 仓库里 | Kindle 上 | 谁来装 | 改了什么 |
| --- | --- | --- | --- |
| `kaf.jar` | `$D/ui/kaf.jar`，运行时盖住 `/opt/amazon/ebook/lib/kaf.jar` | code | 顶栏的主程序包："goodreads" → "同步"；两个按钮指向的应用名改成 `com.claude.sync` / `com.claude.koreader` |
| `kaf-zh.jar` | `$D/ui/kaf-zh.jar` | code | 中文字符串："商店" → "KOReader" |
| `searchbar-assets.jar` | `$D/ui/searchbar-assets.jar` | code | 顶栏图标：goodreads 图标 → 系统自带的同步图标；商店图标 → 自己画的 K |
| `Reader-utils.jar` | `$D/ui/Reader-utils.jar` | code | 管"在书里点这两个按钮去哪"：三个类里的应用名同样改掉 |
| `orig.md5` | —（和 `device/ui/orig.md5` 是同一份） | — | 亚马逊原包的指纹 |
| `new.md5` | —（和 `device/ui/new.md5` 是同一份） | — | 改过的包的指纹 |

指纹清单在仓库里有两份（`device/ui/` 一份跟着脚本装到设备，这里一份跟着程序包）；`tests/test_install_layout.sh` 会核对两份相同、程序包和 `new.md5` 对得上。

## 6. `server/` → 服务器 `~bin`（手工；没有安装脚本）

服务器上的文件名和仓库里**不一样**，代码之间按服务器上的名字互相调用。

| 仓库里 | 服务器上 | 做什么 |
| --- | --- | --- |
| `kindle_feed.sh` | `~bin/kindle_feed.sh` | 投喂循环（常驻）：拉起下面两个服务；每分钟跑一轮入库 / 整理 / 导出 / 划线归档 |
| `feed_server.py` | `~bin/kindle_feed_server.py` | 8490 端口：只读提供数据目录 + 三个上传口（剪贴、状态、备份包；备份包照清单逐个核对指纹） |
| `feed_gen.py` | `~bin/kindle_feed_gen.py` | 生成书单、撤回清单、封面缩略图、锁屏句子和仪表盘数据 |
| `cover_enh.py` | `~bin/kindle_cover_enh.py` | 封面在黑白小图上的增强（被 `feed_gen` 调用；要 ImageMagick；字体放 `~/nas-admin/state/kindle/fonts/`） |
| `clippings.py` | `~bin/kindle_clippings.py` | 划线归档：去重、补全、按章节、出网页和 Markdown、生成放回 Kindle 的整理版 |
| `kosync_server.py` | `~bin/kindle_kosync_server.py` | 8491 端口：KOReader 进度同步协议的小服务（给手机上的阅读器用） |
| `kosync_books.py` | `~bin/kindle_kosync_books.py` | "文件指纹 → 哪本书"的对照表 |
| `kindle-ssh` | `~bin/kindle-ssh` | 用专用密钥登录 Kindle；自己找它的地址（里面写死了机主那台的网卡地址，别人用 `KINDLE_IP=`） |
| `kindle-hold` | `~bin/kindle-hold` | 远程维护开关：让 Kindle 下次同步后保持在线 |
| `kindle-when-online` | `~bin/kindle-when-online` | 守着等 Kindle 上线，连上就跑指定的脚本，跑完放它下线 |
| `kindle-verify-books.sh` | 原环境没有固定位置（由会话脚本调用） | 逐本核对 Kindle 上的书是否完整，缺的坏的重拉 |
| `make_backgrounds.py` | —（哪里有 Pillow 就在哪跑） | 生成锁屏背景 `bgNN.png` 和配套的 `.pos` |
| `ebook-library.compose.yaml` | 书库的 compose 文件 | Calibre-Web-Automated；卷的路径是原环境的 |

服务器上的数据目录（代码里写死，都在机主 NAS 的 `~/nas-admin/` 下，**不是本仓库里的路径**）：`~/nas-admin/kindle-feed/`（8490 提供的目录）、
`~/nas-admin/state/kindle/`（划线档案、上传暂存、导出状态、连 Kindle 的密钥）、`~/nas-admin/state/kosync/`、
`~/nas-admin/archive/kindle-voyage/`（整机备份、`data/` 下的个人数据备份）、`~/nas-admin/logs/`。
其中 `~/nas-admin/archive/kindle-voyage/` 只是和本仓库的 `archive/`（第 10 节的历史脚本）重名，两者没有关系。

注意：`feed_server.py` 存备份包和写日志的位置是按**它自己所在的目录**算的：相对它自己是 `../archive/kindle-voyage/data/` 和 `../logs/`。
放在 `~/nas-admin/bin/` 里运行时，就是上面说的 `~/nas-admin/archive/kindle-voyage/data/` 和 `~/nas-admin/logs/`。
直接在仓库的 `server/` 里启动的话，`..` 就成了仓库根目录：备份包会落进仓库的 `archive/` 下新建的 `kindle-voyage/data/`，日志落进新建的 `logs/`（`.gitignore` 已经排除这两处）。所以别在仓库里原地运行它。

## 7. `ebook/` → 服务器 `~bin`（手工）

| 仓库里 | 服务器上 | 做什么 |
| --- | --- | --- |
| `autofix.py` | `~bin/ebook_autofix.py` | 新书自动整理的总入口（投喂循环每分钟调）：去广告、补目录、改脚注 |
| `declutter.py` | `~bin/ebook_declutter.py` | 去掉分发站塞的广告 / 水印 |
| `toc_from_headings.py` | `~bin/ebook_toc_from_headings.py` | 给没有目录的 EPUB 按正文标题补目录 |
| `footnotes.py` | `~bin/ebook_footnotes.py` | 把夹在正文里的注释改成点一下弹出的脚注 |
| `replace_content.py` | `~bin/ebook_replace_content.py` | 把改好的 EPUB 换进书库，让书库重新生成 AZW3 |
| `intake.py` | `~bin/ebook_intake.py` | 机主发来的书"放行之前不送 Kindle"的登记和认领 |
| `covers.py` | `~bin/ebook_covers.py` | 书库封面：找候选、打分、自动换、手动选 |
| `cwa_delete.py` | 原环境没有固定位置 | 从书库删掉指定书号的书（依赖 `~bin/ebook_covers.py`） |
| `chapters_from_titles.py` | — | 手工工具：把"整本挤在一个文件里"的 EPUB 按篇名切章 |
| `split_collection.py` | — | 手工工具：把合集 EPUB 拆成一本本独立的书 |
| `cwa_settings_toggle.py` | — | 手工工具：看 / 改书库"CWA 设置"页上的开关 |
| `cover_sheet.py` `cover_pick.sh` | —（在 agent 的容器里跑） | 拼"候选封面对照图"给人挑；挑好后设成封面。里面经 `ssh synology` 调服务器，是原环境的主机名 |
| `verify_kindle_file.py` | —（在 agent 的容器里跑） | 把将要送去 Kindle 的那个 AZW3 取回来解包，报告实际的样子 |

## 8. `tools/`（不部署）

| 文件 | 做什么 |
| --- | --- |
| `kindle_waveform.py` | 解析 Kindle 屏幕的波形表（`/proc/eink/waveform/data`）：文件头、温度段、每个模式的帧数、典型变化的电压序列、出说明图 |
| `night_waveform.py` | 从一台设备自己的波形表生成"夜间表"、自检、做成给 `wf-apply.lua` 用的补丁。清理序列默认就是定稿的那一版（`--cleanup=topoff`，不用另外带参数），并保证每个温度段至少净往黑 3 帧（`MIN_NET = 3`）；`pulse`、`refresh` 两种只留着复现当时的对照 |
| `kindle-wf-dump.sh` | 把波形文件和面板信息取到服务器（只读）。输出路径是原环境的 |
| `krds.py` | 读写原生的记录文件（`.azw3f` / `.azw3r`，KRDS 格式），没改的部分逐字节原样 |
| `kf8text.py` | 解出 AZW3 的原始正文字节流（原生的位置就是这个字节流里的偏移） |
| `remap_sidecar.py` | 给读过的书换正文时，把划线 / 笔记 / 书签 / 读到哪迁到新正文里对应的地方 |
| `remap_restore.py` | 第二次换正文时，把上一次没迁成的划线按原版记录补回来 |
| `classconst.py` | 读 Java `.class` 常量池里的字符串（分析系统程序包用） |

## 9. `install/`、`tests/`

| 文件 | 做什么 |
| --- | --- |
| `install/install.sh` | 在服务器上运行：`check`（只读核对）、`code`（推设备端文件）、`post`（让它们生效）、`restore` / `data`（机主从备份恢复用）。它做什么、不做什么见 install.md |
| `install/重装手册.md` | 写给机主本人的恢复手册（备份在哪、提过哪些要求、重置后怎么恢复）。含原环境的具体信息 |

| 测试 | 怎么跑 | 测什么 | 需要 |
| --- | --- | --- | --- |
| `tests/test_install_layout.sh` | `bash` | `install.sh` 的文件清单和仓库对得上；推到假的 Kindle 目录后位置和指纹逐个一致 | — |
| `tests/test_backup.sh` | `sh` | `backup.sh`、小管家里的备份节拍、锁屏提醒行 | — |
| `tests/test_debug_freeze.sh` | `sh` | 调试冻结：`dbg.sh`、`draw.sh` 的统计、小管家的计时片段 | —（没有 `sqlite3` 命令时自带一个 Python 替身） |
| `tests/test_sync_lock.sh` `test_sync_clip.sh` `test_sync_thumbs.sh` | `sh` | `sync.sh` 的防重入、换剪贴、写缩略图 | — |
| `tests/touchrec-test.lua` | 在 Kindle 上：`cd /mnt/us/koreader && ./luajit <这个文件>` | 触屏记录器：喂一份造出来的触摸事件，核对正常记录、"可能卡住"的警告、日志换份。不碰真的触摸屏和真的日志 | 设备上的 `luajit` 和已装好的 `$D/touchrec.lua` |
| `tests/test_topbar.sh` | `sh` | `topbar.sh` 的起停逻辑（用替身进程） | `perl`、`setsid` |
| `tests/test_feed_server.py` | `python3` | 接收服务、备份包核对和清理 | — |
| `tests/test_clippings.py` | `python3` | 划线归档 | — |
| `tests/test_lock_layout.py` | `python3` | 锁屏句子的排版 | — |
| `tests/test_remap_sidecar.py` | `python3` | 划线迁移（用合成的书） | — |
| `tests/test_intake.py` `test_declutter.py` `test_footnotes_adopt.py` `test_chapters_from_titles.py` `test_split_collection.py` | `python3` | `ebook/` 下对应的程序 | — |
| `tests/test_switch2.sh` `test_switch599.sh` `test_switch605.sh` | `bash`，带参数 | `archive/` 里换书那一组脚本的端到端演练 | **机主的书和记录文件，不在仓库里**，别人跑不了 |

`sh` 的测试都是把被测脚本里的路径替换到临时目录、用假的系统命令顶替，然后跑真脚本；被测脚本本身一个字不改。
Lua 写的部分这里没有解释器可跑：`night-reader.lua` 有个 `selftest` 子命令、`koreader/` 下有三个真机测试，都要在 Kindle 上用 KOReader 的 `luajit` 跑。

## 10. `archive/`

一次性的历史脚本，不部署、不要运行，详见 [`archive/README.md`](../archive/README.md)。文件：

`README.md` `Kindle-Voyage-玩透报告.md` `exp548.sh` `exp548b.sh` `step543-kindle-when-online.sh` `step545-ts-test.sh` `step546-push-when-online.sh`
`step548-check.sh` `step548-collect.sh` `step548-probe.sh` `step593-gate.py` `step593-session.sh` `step593-switch.sh` `step593-switch2.sh`
`step597-push-draw.sh` `step599-gate.py` `step599-nas.sh` `step599-remap.sh` `step599-session2.sh` `step599-switch.sh` `step601-push-sync.sh`
`step605-session.sh` `step605-switch.sh` `step609-fsr-fix.sh` `step610-azwreader.sh` `ui-tweaks.sh`

---

## 11. 设备上有、仓库里没有的

| Kindle 上 | 是什么 | 怎么得到 |
| --- | --- | --- |
| `$D/wf/night.patch` | 夜间波形补丁（约 2.3 MB），只对那一块屏有效，和 `wf-night.sh` 里的两个指纹是一套。`.gitignore` 里排除了它 | 自己生成：install.md 第 6 节 |
| `$D/bg/bg00.png` … `bg07.png` | 锁屏背景 | `server/make_backgrounds.py` |
| `$D/ui/kindleui-icons/*.png` | 从设备自己的系统包里解出来的原生图标；外加从 `device/ui/` 拷来改名的三张 | 手工；没有也能用 |
| `$D/tailscale/`（`tailscale`、`tailscaled`、`start.sh`、`state/`） | Tailscale 程序、启动脚本、登录状态 | install.md 第 7 节 |
| `$KO/` 本体、`$KO/plugins/projecttitle.koplugin/` | KOReader 和封面墙插件 | KPM、上游发布包 |
| `/mnt/us/fonts/` | 自己装的字体 | 自己装 |
| `/var/local/kmc/` | 越狱环境（KPM、脚本启动器、FBInk、fbdepth） | 越狱带来的 |
| `$KO/settings/SSH/authorized_keys` | 服务器的公钥 | 自己放 |

## 12. 设备上运行中产生的东西

都在 `$D/` 下，除非写了完整路径。开关文件放一个空文件即生效，注明"写"的要写内容。

**开关文件**

| 文件 | 作用 |
| --- | --- |
| `ui-buttons-on` / `no-ui-buttons` | 开机自动换顶栏按钮 / 不换 |
| `mode-toggle-on` | 阅读模式总开关（有它 K 按钮才是"切换模式"，看守才启动） |
| `reader-mode` | 写 `koreader` 或 `native`：当前阅读模式 |
| `no-open-app` | KOReader 模式下点书不走"直开"，回到老办法 |
| `ko-resident-on`、`ko-resident-secs`（写秒数） | KOReader 留在后台、留多久（默认 1800） |
| `night-mode` | 写 `on` / `off`：夜间模式的状态（`night.sh` 自己写） |
| `no-wf-night` | 不用夜间波形表，只用驱动反色 |
| `no-night-reader`、`night-flash-pages`（写页数） | 夜间时原生阅读器不换刷法 / 每几页整屏刷一次（默认 6） |
| `no-night-btn`、`no-k-badge` | 不要月亮按钮 / 不要 K 徽标 |
| `no-ss-white` | 不把官方锁屏壁纸换成纯白 |
| `no-auto-yes`、`no-sync-on-wireless` | 不替你点"打开无线连接？" / 手动开 Wi-Fi 后不自动同步 |
| `wifi-interval`、`wifi-idle`、`interval`（写秒数） | 用电池时多久自己开一次 Wi-Fi（默认 0 = 不开）/ 多久没流量就关 / 充电待机时多久同步一次 |
| `tailscale-always`、`sleep-on-charge`、`wake-on-battery`、`no-wake` | Wi-Fi 和休眠策略的几个例外开关（含义见 `agent.sh` 开头的说明） |
| `keep-wifi` | 同步脚本按服务器的 hold 开关放 / 撤，不要手工动 |
| `no-backup`、`backup-interval`（写秒数）、`backup-remind-days`（写天数） | 不自动备份 / 多久看一次 / 多少天没备份就在锁屏提醒 |
| `charge-cv`（写毫伏数，4000–4350）、`charge-full` | 充电上限 / 这一次充满。小管家在**没有 `charge-cv` 时默认 4200**；但 `install.sh code` 发现没有这个文件时会写一个 `4350`（出厂值，等于不限），想要九成上限得自己改成 4200 |
| `show-koreader-card`、`show-dictionary-card`、`show-user-guide` | 主页上保留对应的卡片 |
| `wifi-off-mode` | 历史遗留：`install.sh` 还会写它，现在的小管家不读 |

**状态、缓存、备份**

| 文件 / 目录 | 是什么 |
| --- | --- |
| `agent.log` | 小管家和各脚本的日志 |
| `synced.txt`、`removed.done`、`thumbs.done`、`thumb-cache/`、`covers.new` | 同步的记录和封面缓存 |
| `clip.sig`、`clip-backup/` | 剪贴的上传指纹、每次被替换前的版本（留最近 10 份） |
| `quotes.txt`、`dash.txt`、`last-sync` | 锁屏句子、仪表盘数据、上次同步时间 |
| `reading/<日期>`、`reading/debug-windows` | 每天的阅读秒数、调试时段 |
| `backup-last-ok`、`backup-last-fail`、`backup-last-try`、`backup.sig`、`backup-tmp/` | 备份的状态和打包时的临时目录 |
| `launchers/`、`attic/` | 被挪出书架目录的 KOReader 启动脚本 / 用户指南等 |
| `backup-step563/` 等 `backup-step<号>/`、各脚本旁的 `*.pre-step<号>` | 历次改动前留的原件。目录名带着原环境的步骤号；`backup-step563/` 还被 `ui-buttons.sh`、`covers/apply.sh` 当作固定的备份位置在用 |
| `/var/local/claude/open-app.lua` | 接管程序实际运行的副本 |
| `$KO/cache/azwreader/`、`$KO/kindlesync-backup/` | 解包缓存（可删）；进度写回前的原生记录备份（**别删**，除非确认不回退） |
| `/tmp/claude-*`、`/tmp/kindlesync-open`、`/tmp/dropbear_claude.pid`、`/tmp/tailscaled.sock` | 各种进程号、记号、锁，重启即清空。其中 `/tmp/claude-wf-night` = 夜间波形表正在用；`/tmp/claude-ko-resident` = KOReader 藏在后台 |

这张表是从代码和手册里整理的，**没有对着设备上的目录逐个核对**。

---

## 可以改进但这次没动的地方

整理仓库时的规矩是：设备端和 KOReader 的代码一个字节都不改（它们都是按现在的样子在真机上测过的，这次没有条件重测）。
下面是搬的过程中看到的、值得以后改的地方。行号是这个仓库里现在的行号。

**安装时会绊到人的**

| 位置 | 问题 | 为什么没动 |
| --- | --- | --- |
| `device/ui/ui-buttons.sh:30`、`device/covers/apply.sh:20` | 往 `backup-step563/` 里留原件之前没有建目录。新设备上目录不存在，`cp` 失败但脚本继续——原件没留下 | 设备端代码。install.md 里让人先手工建目录 |
| `device/ui/wf-night.sh:11` | 原厂表 / 夜间表的两个指纹写死在脚本里，换一台设备必须改脚本。可以改成从补丁旁边的一个小文件里读 | 设备端代码，而且是往内核内存写东西之前的保险 |
| `device/ui/wf-apply.lua:45` | 内存范围写死 512 MB（`0x80000000–0x9fffffff`），别的机型不一定 | 同上 |
| `device/core/fetch.sh:4`、`push.sh:4`、`sync.sh:5` | 服务器地址在三个文件里各写了一遍。可以收进一个配置文件 | 设备端代码 |
| `device/covers/apply.sh:10` | 机主一本书在书架库里的标识写死；`apply.sh:8` 还要求那张封面文件在，否则整个脚本不干活 | 设备端代码 |
| `install/install.sh:19` | 连 Kindle 的程序写死 `~/nas-admin/bin/kindle-ssh`，不能用环境变量换（`archive/` 里后来的脚本已经是 `K=${K:-…}` 的写法） | 这次只许改路径 |
| `install/install.sh:126` | 推完之后做语法检查的脚本名单是手抄的，和上面的 `CODE` / `UI` 清单不同步：`wf-night.sh` 不在里面 | 同上 |
| `install/install.sh:51` | `check` 里"应用登记表里有 com.claude.sync / com.claude.koreader"这一项数的是"`com.claude.%` 正好 2 个"。点书直开登记了第三个应用（`com.claude.open`，见 `device/ui/open-assoc.sh`）之后，这一项会一直显示"没有"，其实没坏。`device/ui/ui-buttons.sh:39` 同样的写法已经改成只数那两个按钮，`install.sh` 这里还没跟上 | 这次只许改路径 |
| `install/install.sh:52`、`:59`、`:60` | `check` 里"1Q84 的封面登记""锁屏背景 8 张""Tailscale 程序在"是按机主的设备写的 | 同上 |
| `server/kindle-ssh:7,10`、`server/kindle-when-online:14,18`、`server/kindle_feed.sh:5` 等 | 网卡地址、IP、家目录写死。`server/` 和 `ebook/` 里一共二十来个文件带着原环境的路径 | 服务器上部署的是这些文件的原样副本，没有条件重测 |
| `server/feed_server.py:20`、`:111-112` | 备份和日志的位置按文件自己所在的目录推算，换个地方放就会写到意想不到的位置 | 同上 |
| `tools/kindle-wf-dump.sh:3` | 输出路径写死 | 没动工具的可执行行 |

**代码里残留的旧路径**

这些代码原来放在机主另一个私有仓库的 `nas/kindle/`、`nas/ebook/` 下，搬到这里之后，下面这些地方还写着原来的位置。
清单是用 `grep -rn "nas/kindle\|nas/ebook\|homelab" device koreader server ebook tools install tests archive` 找的（2026-11-28）；`device/`、`tools/` 里没有。
都没改：改了就和设备上、服务器上正在跑的那份不是同一个文件了。

| 位置 | 现在写的 | 应该是 |
| --- | --- | --- |
| `koreader/kindlesync.koplugin/krds.lua:1` | 注释："格式和 `nas/kindle/tools/krds.py` 一致" | `tools/krds.py` |
| `ebook/verify_kindle_file.py:3` | 用法里的 `/work/homelab/nas/ebook/verify_kindle_file.py` | `ebook/verify_kindle_file.py` |
| `server/ebook-library.compose.yaml:1` | 注释："仓库副本：`homelab/nas/compose/ebook-library.compose.yaml`"（原环境另一个仓库里的位置） | `server/ebook-library.compose.yaml` |
| `koreader/kindleui.koplugin/check_output.txt:3` | "插件目录：`/work/homelab/nas/kindle/koreader/kindleui.koplugin`" | 重新生成这份输出就对了（见下面"检查工具"一栏） |
| `archive/step543-kindle-when-online.sh:4`、`step546-push-when-online.sh:4`、`step593-switch.sh:13`、`step593-switch2.sh:17`、`step597-push-draw.sh:4`、`step601-push-sync.sh:4`、`step610-azwreader.sh:5` | 默认的源目录是 `~/nas-admin/agent/work/homelab/nas/kindle/…` | 不改：`archive/` 里的脚本按当时的原样留着，[`archive/README.md`](../archive/README.md) 开头说明了这一点 |
| `install/重装手册.md:25` | "原来在 `homelab/nas/kindle/`、`homelab/nas/ebook/`" | 这一句是有意写的来历说明，不算残留 |

`tests/` 里搜到的 `$W/nas/kindle-data.tgz`（`test_backup.sh`）是测试自己的临时目录名，不是旧路径。

另外有一批不是"旧仓库路径"、而是**原环境的工作目录**（`/work/tmp/…`、`/work/tools/…`），别人照着跑会找不到：
`ebook/verify_kindle_file.py:1`（解释器写成 `/work/tools/ebook-venv/bin/python`）和 `:17`（临时目录 `/work/tmp`）；
`ebook/cover_sheet.py:14`、`:40`、`:47`（往 `/work/tmp/covers/` 写）和 `:19`（字体 `/work/tools/fonts/`）；`ebook/cover_pick.sh:4`（读 `/work/tmp/covers/`）；
`koreader/menu/说明.md:205`、`koreader/menu/check_output.txt:2-3`、`koreader/kindleui.koplugin/check_output.txt:2`（KOReader 源码树在 `/work/tmp/kor/…`）；
`tests/test_switch2.sh:3`、`test_switch599.sh:2`、`test_switch605.sh:2`（用法注释里的 `/work/tmp/sanmao/kindle`）；
`server/feed_gen.py:171`（收件夹 `~/nas-admin/agent/work/inbox`）。两个检查脚本的默认值见下面"检查工具"一栏。

**注释 / 说明过时了的**（同样留着没改）

| 位置 | 问题 |
| --- | --- |
| `koreader/kindleui.koplugin/main.lua:1`、`kindleui_aa.lua:1`、`kindleui_more.lua:1` | 开头还写着"没在真机上跑过"；按操作日志，这个插件后来上了真机（步骤 614 起）。具体哪几个界面在真机上验证到什么程度，以 `docs/features/kindleui.md` 为准 |
| `install/重装手册.md` 第二节 | 要求清单停在 2026-11-27，"换内容时划线跟着挪""夜间模式按钮"两行已经过时（文件开头加了说明，正文没重写） |

**检查工具跟不上代码的**

| 位置 | 问题 |
| --- | --- |
| `koreader/kindleui.koplugin/check_kindleui.py` | 夜间适配（步骤 641）加的调用现在是 `pcall(function() local U = require("kindleui_util"); return U.wantOwnNight() end)` 这种写法（`main.lua:85`、`:93`、`:611`）。2026-11-28 对着 KOReader 2026.07.1 的源码重跑：退出码 0，"没有发现问题，1008 项"；`:85` 的 `U.wantOwnNight`、`:93` 的 `U.nightOn` 都对到了 `kindleui_util.lua:218`、`:208` 的定义，`:611` 那一处输出里只看到 `require` 被认出来。脚本仍然不查 `kindleui_bg.lua`（它自己开头就说明了） |
| `koreader/kindleui.koplugin/check_output.txt` | 是步骤 641 之前的输出（"没有发现问题，996 项"，插件目录写的是原环境的路径）。现在重跑是 1008 项、同样没有问题，这份存档该重新生成一次；它在代码目录里，这次没动 |
| `koreader/kindleui.koplugin/check_kindleui.py:24`、`koreader/menu/check_menu_ids.py:840-841` | KOReader 源码树和 Project: Title 的位置默认是原环境的路径 |
| `koreader/azwreader.md5` | 只有上游原版的指纹，没有"改版应该是什么样"的清单；`archive/step610-azwreader.sh` 拿它核对改版目录会失败 |

**结构上的**

| 位置 | 问题 |
| --- | --- |
| `archive/step593-switch2.sh` 这一组 | 换书（换正文并迁移划线）是个有用的功能，但现在只有"给某一本书用过三次"的脚本：书名、指纹、备份目录都写死。通用的部分在 `tools/remap_*.py`，还差一个带参数的正式入口 |
| `device/rescue/on-contact.sh`、`koreader/stage_epub.py`、`server/make_backgrounds.py` | 放的目录和"在哪跑"对不上：前两个在服务器上跑，第三个是离线出图工具。按原来的归属放的 |
| `device/ui/orig.md5`、`new.md5` 和 `assets/system-ui-fw5.13.6/` 里的同名文件 | 同一份东西存了两处（一处跟脚本、一处跟程序包），要一起改。现在靠测试盯着 |
| `device/covers/` | 定稿的 5 个文件和十几张候选图、4 版生成脚本混在一起 |
| `tests/test_switch*.sh` | 依赖仓库外的书文件，别人跑不了 |
| 卸载 | 没有卸载脚本，完整卸载也没做过 |
