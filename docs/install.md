# 从零到装好

先说实话：**这个仓库没有"一键安装"。** `install/install.sh` 是为了"机主那一台 Kindle 被重置后怎么恢复"写的，
它能把设备端的脚本推上去、让它们生效、逐个核对，但服务器那一侧、KOReader 那一侧、每台屏幕自己的夜间波形补丁，都要手工做。
而且整条路**没有在一台真正重置过的机器上从头走过**（原因和已经验证到的程度见最后一节）。

所以这份文档按"能自动的"和"要自己动手的"分开写，哪一步依赖原环境也直说。建议的装法：一个功能一个功能地开，开一个、确认一个。
把这件事交给自己的 AI agent 做的话，先让它读 [agent-guide.md](agent-guide.md)。

相关文档：每个文件装到哪里看 [file-map.md](file-map.md)；自己的设备能照搬多少看 [porting.md](porting.md)；风险看 [risks.md](risks.md)。

---

## 0. 你需要有什么

| 需要 | 说明 | 从哪来 |
| --- | --- | --- |
| Kindle Voyage，固件 **5.13.6** | 顶栏按钮的四个程序包只对这个固件有效（脚本会核对指纹，对不上就拒绝，不会硬盖）。其它功能对型号的依赖见 [porting.md](porting.md) | — |
| 已经越狱 | 原环境用的是 WinterBreak2。越狱带来 `/var/local/kmc`（包管理器 KPM、脚本启动器、FBInk、fbdepth）和开机钩子（界面就绪后执行 `/mnt/us/emergency.sh`），这些本项目都用到 | kindlemodding.org 的向导。**越狱不在本仓库范围内** |
| KOReader | 原环境是 v2026.07.1（`;kpm install koreader` 装的）。设备端脚本直接用它自带的 `luajit` 和 `dropbear`，所以**即使不打算用 KOReader 读书也要装** | KPM |
| 一台一直开着的家用服务器 | 原环境是一台 NAS（Linux，Python 3.8，ImageMagick，bash）。同步、封面、划线归档、备份都靠它。只想要设备上的功能（夜间模式、顶栏、直开）可以不要服务器，但 `install.sh` 本身是在服务器上跑的 | — |
| 服务器能用 SSH 连上 Kindle | 一把专用密钥；公钥放进 Kindle 的 `/mnt/us/koreader/settings/SSH/authorized_keys` | 自己生成 |
| 书库（可选） | 原环境是 Calibre-Web-Automated，把书转成 AZW3 放进一个"同步目录" | `server/ebook-library.compose.yaml` |

不在仓库里、要另外取的东西（完整清单和许可证见 [`THIRD-PARTY.md`](../THIRD-PARTY.md)）：

| 东西 | 谁要用 | 怎么得到 |
| --- | --- | --- |
| 夜间波形补丁 `wf/night.patch` | 夜间模式的新做法 | **每台设备自己生成**，见第 6 节。没有它夜间模式照样能用，只是走老做法（翻页会整片闪） |
| 锁屏背景 `bg/bg00.png` … `bg07.png` | 锁屏 | `python3 server/make_backgrounds.py 输出目录 8`（要 Pillow），再手工拷到 Kindle 的 `/mnt/us/claude/bg/`。仓库里只有配套的 `.pos`（底部小字的位置） |
| 原生图标 `/mnt/us/claude/ui/kindleui-icons/*.png` | KOReader 里的仿原生界面 | 在设备上从自己的 `searchbar-assets.jar`、`systembarresources.jar` 里 `unzip -p` 解出来。**没有也能用**，插件会退回 KOReader 自带的近似图标（对照表在 `koreader/kindleui.koplugin/说明.md` 的"图标"一节）。原环境当时具体解了哪 24 个文件、各叫什么名字，没有留下可重放的脚本 |
| Tailscale（`tailscale`、`tailscaled`，linux arm 静态包） | 不在家时同步 | tailscale.com。原环境用 1.104.7，见第 7 节 |
| Project: Title 插件 | KOReader 的封面墙 | GitHub `joshuacant/ProjectTitle` 的发布包，要和 KOReader 版本对应（原环境 v3.8.3） |
| 字体 | KOReader 正文（霞鹜文楷）、服务器给封面写书名（`~/nas-admin/state/kindle/fonts/`）、设备上的系统中文字体（锁屏和提示条按路径引用） | 霞鹜文楷在 GitHub `lxgw/LxgwWenKai`；系统中文字体是固件自带的内容包 |

---

## 1. 哪些是现成的，哪些写死了原环境

| 部分 | 现状 |
| --- | --- |
| 设备端脚本的**安装位置** | 现成。全部装在 `/mnt/us/claude/` 下，`install.sh code` 一条命令推完并核对指纹 |
| 顶栏按钮（同步 / KOReader） | 固件 5.13.6 上现成：四个改好的包在 `assets/system-ui-fw5.13.6/`，`install.sh code` 会推，`post` 会换上 |
| 夜间模式（老做法：驱动反色）、月亮按钮、K 徽标、直开、常驻 | 脚本现成；要手工放几个开关文件（第 5 节）和 KOReader 那一侧的文件（第 4 节） |
| 夜间波形表 | 要自己生成补丁，**还要改 `wf-night.sh` 里两个写死的指纹**（第 6 节） |
| **服务器地址** | **写死。** 设备端 `fetch.sh`、`push.sh` 里是 `192.168.1.2:8490`（局域网）和 `100.93.205.123:8490`（Tailscale）；`sync.sh` 里是 `192.168.1.2:8490`。服务器端 `kindle_feed.sh` 监听的也是这两个地址。要改成自己的 |
| **服务器上的目录** | **写死。** 家目录 `/volume1/homes/JamesNolan17`、管理目录 `~/nas-admin/`（`bin/`、`state/kindle/`、`kindle-feed/`、`logs/`、`archive/kindle-voyage/`）、书库 `~/Books/书库`、同步目录 `~/Books/Kindle同步`。出现在 `server/` 和 `ebook/` 的大部分文件开头 |
| **`install.sh` 自己** | 连 Kindle 用的是 `~/nas-admin/bin/kindle-ssh`（写死，不能用环境变量换）。`kindle-ssh` 里又写死了那台 Kindle 的网卡地址（用来在邻居表里找它）和兜底地址 `192.168.1.155`——**别人用时每次都带上 `KINDLE_IP=你的Kindle地址`** 最省事 |
| `install.sh restore` / `data` | 只对机主有用：它们恢复的是机主的整机备份和个人数据备份。新装的人用不到 |
| 主页封面 `covers/apply.sh` | 里面按机主那本书在书架库里的标识登记封面；别人的设备上那一条对不上任何条目（不报错）。"我的剪贴"封面、KOReader 图标、隐藏反馈卡片 / 字典 / 用户指南这几项是通用的 |
| 服务器端的安装 | **没有安装脚本。** 文件名对应关系见 [file-map.md](file-map.md) |

要改写死的地址和目录，就得改脚本。改之前请读 [agent-guide.md](agent-guide.md)：这些脚本每一份都是在真机上按现在的样子测过的。

---

## 2. 服务器这一侧（手工）

1. **建目录**（按原环境的结构；想换结构就要改代码里的路径）：
   `~/nas-admin/bin`、`~/nas-admin/state/kindle`、`~/nas-admin/kindle-feed`、`~/nas-admin/logs`、`~/nas-admin/archive/kindle-voyage/data`（最后这个是服务器上放备份的目录，和仓库里的 `archive/` 无关）。
2. **放文件**。注意服务器上的文件名和仓库里的不一样（多了前缀），代码之间是按服务器上的名字互相引用的：

   | 仓库里 | 服务器上 `~/nas-admin/bin/` |
   | --- | --- |
   | `server/kindle_feed.sh` `kindle-ssh` `kindle-hold` `kindle-when-online` `kindle-verify-books.sh` | 同名 |
   | `server/feed_server.py` `feed_gen.py` `clippings.py` `cover_enh.py` `kosync_server.py` `kosync_books.py` | `kindle_` + 原名（如 `kindle_feed_server.py`） |
   | `ebook/autofix.py` `intake.py` `covers.py` `declutter.py` `footnotes.py` `toc_from_headings.py` `replace_content.py` | `ebook_` + 原名（如 `ebook_autofix.py`） |

   `ebook/` 下其余的（`chapters_from_titles.py`、`split_collection.py`、`cover_sheet.py`、`cover_pick.sh`、`verify_kindle_file.py`、`cwa_*.py`）是手工用的工具，不在循环里，原环境没有固定的安装位置。
3. **改地址和家目录**：`kindle_feed.sh` 开头的 `H=`，以及里面的 `192.168.1.2`、`100.93.205.123`（没有 Tailscale 就只留局域网那两行）；`server/`、`ebook/` 各文件开头的路径。
4. **书库**（可选）：`server/ebook-library.compose.yaml` 是原环境的 compose 文件，卷的路径要改。没有书库也可以：手工把 AZW3 放进同步目录。
5. **启动**：`nohup setsid bash ~/nas-admin/bin/kindle_feed.sh &`。它拉起 8490（给 Kindle 取数据和上传）和 8491（进度同步）两个服务，每分钟跑一轮入库 / 整理 / 导出 / 划线归档。
   开机自启要自己接到服务器的开机任务里。
6. **确认**：浏览器或 `curl http://服务器地址:8490/hold.txt` 能取到内容。

这一节**没实测**过"在一台新服务器上从零搭"：原环境是一步步长出来的。离线测试（`tests/` 下的 Python 测试）覆盖了这些程序的逻辑，不覆盖部署。

---

## 3. 设备这一侧：`install.sh` 能做的

在服务器上、仓库目录里运行。Kindle 要醒着、联着网。

**准备**

1. 生成密钥并让服务器能连上：`ssh-keygen -t ed25519 -f ~/nas-admin/state/kindle/id_ed25519`；把 `.pub` 的内容写进 Kindle 的 `/mnt/us/koreader/settings/SSH/authorized_keys`（插 USB 拷）。
2. 在 Kindle 上打开 KOReader → 网络 → SSH 服务器 → 启动（端口 2222）。小管家装好之后会有一个常驻的 SSH（端口 2233），那时就不用再开 KOReader 的了。
3. 试一下：`KINDLE_IP=<Kindle 的地址> KINDLE_PORT=2222 ~/nas-admin/bin/kindle-ssh "echo ok"`。
4. **改设备端脚本里的服务器地址**：`device/core/fetch.sh`、`push.sh`、`sync.sh` 开头的 `LAN=` / `TS=` / `NAS=`。
5. 在 Kindle 上先建两个脚本不会自己建的目录：`mkdir -p /mnt/us/claude/backup-step563 /mnt/us/claude/wf`。
   （`ui-buttons.sh` 和 `covers/apply.sh` 第一次运行时会往 `backup-step563/` 里留改动前的原件——应用登记表、KOReader 启动脚本；目录不在的话**备份留不下，脚本却照样往下走**。）

**推代码：`install.sh code`**

```
cd <仓库>/install
KINDLE_IP=<地址> KINDLE_PORT=2222 ./install.sh code
```

它做的事（只放文件，不启动、不重启任何东西）：

- `device/core/` 下 11 个脚本和 `ss-white.png` → `/mnt/us/claude/`
- `device/ui/` 下 21 个脚本（`.sh` / `.lua`）→ **也是** `/mnt/us/claude/`（不是 `ui/` 子目录）
- `device/covers/` 里的 `apply.sh` 和 5 个封面 / 图标文件 → `/mnt/us/claude/covers/`
- `device/core/emergency.sh` → `/mnt/us/emergency.sh`（开机钩子）
- `device/ui/orig.md5`、`new.md5` 和 `assets/system-ui-fw5.13.6/` 的四个程序包（按 `new.md5` 核对后）→ `/mnt/us/claude/ui/`
- `device/bg/*.pos` → `/mnt/us/claude/bg/`
- 每个文件传完在 Kindle 上算指纹，对上才改成正式名字；最后对脚本做一遍语法检查
- 顺手写两个默认值（文件已经有内容就不动）：`charge-cv` = 4350（满充。注意：**没有这个文件时小管家默认把充电上限调到 4200 mV**，约九成电，见 `agent.sh` 里"充电上限"那一段）、`wifi-off-mode` = airplane（后者现在的小管家已经不读了）

**生效：`install.sh post`**

```
KINDLE_IP=<地址> KINDLE_PORT=2222 ./install.sh post
```

1. 启动小管家 `agent.sh`（已经在跑就不动）。
2. 跑 `covers/apply.sh`（封面、KOReader 图标、隐藏几张卡片；可以反复跑）。
3. 放 `ui-buttons-on`（以后每次开机自动换按钮），然后换上顶栏按钮：**界面会重启一次，约一分半**；200 秒内主页和顶栏没起来会自动撤销、回到原样。

**核对：`install.sh check`**（只读，随时可以跑）

```
KINDLE_IP=<地址> ./install.sh check
```

先逐个比对 Kindle 上的文件和仓库是不是同一份，再报各项改动现在是否生效。其中这几项是按机主的设备写的，别人看到"没有"是正常的：
"1Q84 的封面登记"、"锁屏背景 8 张"（没拷背景图时）、"Tailscale 程序在"（没装时）。
另有一项是脚本自己的毛病：登记表那一项数的是"`com.claude.` 开头的应用正好 2 个"，开了点书直开之后是 3 个，会一直报"没有"——不影响功能（`ui-buttons.sh` 里同样的判断已经修了，`install.sh check` 这一处还没跟上）。

`install.sh` **不做**的：KOReader 的插件和设置（第 4 节）、各功能的开关文件（第 5 节）、夜间波形补丁（第 6 节）、锁屏背景图、Tailscale（第 7 节）。

---

## 4. KOReader 这一侧（手工）

KOReader 必须是退出状态。都是把文件拷到 `/mnt/us/koreader/` 下：

| 仓库里 | 拷到 | 作用 |
| --- | --- | --- |
| `koreader/azwreader.koplugin/` 整个目录 | `plugins/azwreader.koplugin/` | 直接读原生书目录里的 AZW3（第三方插件的改版，见 `THIRD-PARTY.md`） |
| `koreader/kindlesync.koplugin/` 整个目录 | `plugins/kindlesync.koplugin/` | 和原生阅读器互相接续进度、导入原生划线 |
| `koreader/kindleui.koplugin/` 里的 `.lua` 文件（9 个） | `plugins/kindleui.koplugin/` | 仿原生的阅读界面；常驻后台和夜间模式也靠它配合 |
| `koreader/patches/2-kindle-direct-open.lua` | `patches/` | 点书直接进 KOReader 时跳过书架页 |
| `koreader/menu/reader_menu_order.lua` `filemanager_menu_order.lua` | `settings/` | 精简菜单（删掉这两个文件就回到默认菜单） |
| `koreader/settings.reader.lua` | `settings.reader.lua` | **这是机主设备的设置快照**（书架目录、字体、停用的插件、最近打开的书……）。直接用等于照搬他的全部偏好；更稳妥的做法是只对照着改自己需要的几项。`koreader/mkset.py` 是当时在 KOReader 写出的设置文件上改若干项用的脚本 |
| `koreader/tools/typo.lua` | 临时传上去跑一次 | 把正文排版调成和原生一致：`./luajit typo.lua 27 139 45 36 26 24 1.75` |

另外：

- 封面墙插件 Project: Title 自己下载，解到 `plugins/projecttitle.koplugin/`；启动一次 KOReader 再退出后，按 `install/重装手册.md` 第三节第 1 小节的第 3 步执行那条 `sqlite3` 命令（把显示方式设成封面墙）。
- 装完可以在 Kindle 上跑真机测试（不开界面）：`cd /mnt/us/koreader && export LD_LIBRARY_PATH=/mnt/us/koreader/libs:$LD_LIBRARY_PATH`，
  把 `koreader/azw-cache-test.lua`、`kindlesync-test.lua` 传到 `/tmp`，各跑 `./luajit /tmp/脚本 /mnt/us/documents/NAS`，最后一行应是 `fail=0`。
  这两个测试是对着机主的书写的（有具体书名的断言），在别人的书上会有不通过的项——**没实测**过在别的书库上的表现。

---

## 5. 逐个打开功能（开关文件）

开关都是 `/mnt/us/claude/` 下的小文件，除注明外放一个空文件即可。`install.sh post` 只放了 `ui-buttons-on`，下面这些要自己放。

| 想要 | 做法 |
| --- | --- |
| K 按钮变成"原生 / KOReader 模式切换"，KOReader 模式下点书自动用 KOReader 开 | `touch mode-toggle-on`；`echo native > reader-mode`；然后 `sh /mnt/us/claude/covers/apply.sh`——看守 `mode-watch.sh` 是它拉起来的（每次开机，小管家启动 20 秒后也会跑它，所以重启一次也行） |
| KOReader 退到主页时留在后台（再进来快） | `touch ko-resident-on`；时长默认 1800 秒，改的话往 `ko-resident-secs` 里写秒数 |
| 夜间模式 | 不用放开关。顶栏"三个点"的位置会出现月亮按钮；点一下开，再点一下关。命令行：`sh /mnt/us/claude/night.sh on|off|status` |
| 充电只充到九成左右 | `echo 4200 > charge-cv`（`install.sh code` 写的默认值是 4350 = 充满） |
| 用电池时定时自己开 Wi-Fi 同步 | 往 `wifi-interval` 里写秒数（默认 0 = 不自己开） |

停用某个功能的开关（"后路"）见下一大节。

---

## 6. 给自己的屏幕生成夜间波形补丁

夜间模式有两种做法，`night.sh` 自己选：

- **老做法**（驱动反色）：什么都不用准备，任何时候都能用。缺点是翻页整片闪、黑底上有残影。
- **新做法**（夜间波形表）：把内核内存里的波形表换成一张"黑白对调"的表。需要 `/mnt/us/claude/wf/night.patch`，而这个补丁**只对生成它的那一块屏有效**——
  波形表是面板厂按批次标定的，仓库里没有也不该有别人的补丁。

先读 [risks.md](risks.md) 和 [features/night-mode.md](features/night-mode.md)：新做法里有一小段清理序列是这个项目自己编的，不是面板厂的数据；
它往内核内存里写东西（只在内存里，重启还原）；只在一台 Voyage、26℃ 左右验证过。

**步骤**（下面的命令在服务器或电脑上跑，要 Python 3；用机主那台设备的波形文件实际走过一遍，输出的指纹和设备上正在用的一致）：

1. 把波形表取回来（只读，约 6.7 MB）：
   ```
   KINDLE_IP=<地址> ~/nas-admin/bin/kindle-ssh "cat /proc/eink/waveform/data" > stock.bin
   KINDLE_IP=<地址> ~/nas-admin/bin/kindle-ssh "md5sum < /proc/eink/waveform/data"      # 和本地 md5sum stock.bin 对一下
   ```
   （`tools/kindle-wf-dump.sh` 做的是同一件事，外加取面板信息，但输出路径是原环境的。）
   这一节生成的 `stock.bin`、`night.bin` 请放在仓库目录之外：波形数据是面板厂的东西，不该进 git（仓库的 `.gitignore` 只排除了 `*.wbf` 和 `night.patch` 这两种名字）。
2. 看一眼它是不是工具认识的结构（可选）：`python3 tools/kindle_waveform.py info stock.bin`。
   这个解析器是对着 Voyage 的文件一步步验证出来的；**别的型号的波形文件结构是否相同没实测**，解析不对就不要往下做。
3. 生成夜间表并自检：
   ```
   python3 tools/night_waveform.py gen stock.bin night.bin
   ```
   应该打印"自检 N 项全过"（任何一项不过就不写文件）。清理序列默认就是最后定下来的那一版（`--cleanup=topoff`，并保证每个温度段至少净往黑 3 帧），不用带参数；`--cleanup=pulse` / `refresh` 是在真机上残影很重的前两版，只留着做对照。
4. 做补丁（它会先重跑一遍自检，对不上就不出补丁；如果第 3 步带了 `--cleanup=…`，这里要带同一个）：
   ```
   python3 tools/night_waveform.py patch stock.bin night.bin night.patch
   ```
   最后一行会打印"整份 md5 原厂 … 夜间 …"，记下这两个值。
5. **把这两个值写进 `device/ui/wf-night.sh`**：开头那一行 `STOCK=…; NIGHT=…` 现在是机主那块屏的指纹。不换的话 `wf-night.sh` 会认为"现在不是原厂表"而拒绝动手——这是保险，不是故障。
   这是整套安装里唯一**必须改设备端脚本**的地方（改完 `install.sh check` 会报这个文件和仓库不同，除非你把改动提交到自己的仓库副本里）。
6. 把 `night.patch` 放到 Kindle 的 `/mnt/us/claude/wf/night.patch`（约 2.3 MB；Kindle 的 Wi-Fi 慢，传完比一下 md5），重新 `install.sh code` 推一次改过的 `wf-night.sh`。
7. **先演练，再上真内存**。在 Kindle 上拿波形文件的副本试（`wf-apply.lua` 支持对着普通文件走完全相同的路；起点 63 = 48 字节文件头 + 14 个温度段 + 1，别的面板温度段数不同时要按 `kindle_waveform.py info` 的输出重算）：
   ```
   cp /proc/eink/waveform/data /tmp/wf-copy
   cd /mnt/us/koreader && ./luajit /mnt/us/claude/wf-apply.lua night /mnt/us/claude/wf/night.patch /tmp/wf-copy 63
   md5sum /tmp/wf-copy          # 应该等于上面的"夜间"指纹
   ./luajit /mnt/us/claude/wf-apply.lua stock /mnt/us/claude/wf/night.patch /tmp/wf-copy 63
   md5sum /tmp/wf-copy          # 应该回到"原厂"指纹
   ```
8. 真机切换：`sh /mnt/us/claude/wf-night.sh on`（整屏会闪一次，约 1.5 秒），`sh /mnt/us/claude/wf-night.sh status` 看结果；`off` 换回。
   之后点月亮按钮就会优先走这条路。

**重启之后**：波形表回到原厂（改动只在内存里），夜间状态如果是"开"，会自动落在老做法上；要回到新做法，点两下月亮（关、开）。开机路径上不会自动往内核内存里写，这是有意的。2026-11-28 在机主的设备上真重启后确认过这一段（按表的指纹、屏幕标志、进程判断）。

---

## 7. 不在家也能同步：Tailscale（可选）

设备上要有 `/mnt/us/claude/tailscale/` 目录，里面放官方 linux arm 静态包里的 `tailscale` 和 `tailscaled`（各三十多 MB，让 Kindle 自己从服务器 `wget` 比经 SSH 推快得多），
以及一个启动脚本 `start.sh`。**`start.sh` 不在仓库里**（原环境只存在设备和整机备份里）；下面是 2026-11-26 从设备上读到的内容，之后有没有改过没有核对：

```sh
#!/bin/sh
# 启动 Tailscale（用户态模式：这台 Kindle 的内核没有虚拟网卡）。状态存在 state/，套接字在 /tmp。
T=/mnt/us/claude/tailscale
[ -S /tmp/tailscaled.sock ] && $T/tailscale --socket=/tmp/tailscaled.sock status >/dev/null 2>&1 && exit 0
nohup $T/tailscaled --tun=userspace-networking --statedir=$T/state --socket=/tmp/tailscaled.sock --socks5-server=127.0.0.1:1055 --outbound-http-proxy-listen=127.0.0.1:1056 > /tmp/tailscaled.log 2>&1 &
```

第一次登录：`/mnt/us/claude/tailscale/tailscale --socket=/tmp/tailscaled.sock up --hostname=<起个名字> --accept-dns=false`，按它给的链接授权。
然后在 Tailscale 的访问规则里只放行 Kindle → 服务器的 8490（和书库端口）、服务器 → Kindle 的 2233。`fetch.sh` / `push.sh` 在局域网连不上时才会启动它。

---

## 8. 后路：开关、撤销、哪些会留下

### 最重要的一条

**插 USB，删掉 Kindle 盘根目录的 `emergency.sh`，重启。** 这个项目的一切都不再启动；所有"看起来改了系统"的效果（顶栏按钮、白壁纸、夜间模式、波形表）都只活在内存里，重启就没了。
系统界面彻底起不来时，还有固件自带的保险：往盘根目录放一个 `DONT_START_FRAMEWORK` 文件再查原因。

### 单项开关（都在 `/mnt/us/claude/` 下）

| 想做什么 | 怎么做 |
| --- | --- |
| 顶栏按钮变回 goodreads / 商店 | `sh ui-buttons.sh undo`（界面重启一次）；不想开机再自动换：删 `ui-buttons-on` 或放 `no-ui-buttons` |
| 官方锁屏壁纸变回原样 | 放 `no-ss-white`，重启 |
| 关夜间模式 | `sh night.sh off` |
| 不用夜间波形表（只用老做法） | 放 `no-wf-night`；正在用的话先 `sh wf-night.sh off` 换回原厂表 |
| 不要月亮按钮（三个点回来） | 放 `no-night-btn`，再 `sh topbar.sh sync` |
| 不要 K 徽标 | 放 `no-k-badge`，再 `sh topbar.sh sync` |
| 夜间时原生阅读器不要换刷法 | 放 `no-night-reader`，再 `sh night.sh sync`；只想改"每几页整屏刷一次"：往 `night-flash-pages` 里写数字（默认 6，0 = 不刷） |
| K 按钮变回"直接进 KOReader 书架" | 删 `mode-toggle-on` |
| KOReader 模式下点书走老办法（原生先开、再换过去） | 放 `no-open-app`，再 `sh open-assoc.sh sync`；彻底删掉登记：`sh open-assoc.sh remove` |
| KOReader 每次都真的退出、不留后台 | 删 `ko-resident-on` |
| 不要把 KOReader 的位置写回原生 | KOReader 退出后，在 `/mnt/us/koreader/settings.reader.lua` 里加 `["kindlesync_writeback"] = false,` |
| 不要小管家替你点"打开无线连接？" | 放 `no-auto-yes`，重启小管家 |
| 手动开 Wi-Fi 后不要自动同步 | 放 `no-sync-on-wireless` |
| 不要充电时自动备份 | 放 `no-backup` |
| 主页上要显示字典 / 用户指南 / KOReader 卡片 | 放 `show-dictionary-card` / `show-user-guide` / `show-koreader-card`，再 `sh covers/apply.sh` |

### 重启后自动消失的（只在内存里）

- 顶栏按钮：四个程序包是绑定挂载盖在 `/opt/amazon/ebook/lib/` 上的。
- 纯白锁屏壁纸：绑定挂载盖在 `/usr/share/blanket/screensaver` 上。
- 夜间波形表（内核内存里的表）、屏幕的反色标志。
- 防火墙放行 2233 的那一条规则；所有常驻进程；`/tmp` 下的记号。
- **系统分区没有改过。**

### 重启后还在的（要手工撤）

| 位置 | 留下了什么 | 怎么撤 |
| --- | --- | --- |
| `/mnt/us/emergency.sh`、`/mnt/us/claude/` | 开机钩子和全部脚本、状态、开关 | 删掉。**完整卸载没有做过，也没有卸载脚本** |
| `/var/local/appreg.db`（应用登记表） | 新增 `com.claude.sync`、`com.claude.koreader`（顶栏按钮）、`com.claude.open`（直开）。只新增，不改已有项 | 直开那一项：`open-assoc.sh remove`。按钮那两项：改之前的整表在 `backup-step563/appreg.db.before-577`；直接删这两项的做法没试过 |
| `/var/local/claude/open-app.lua` | 直开接管程序实际运行的副本 | 删掉（先 `open-assoc.sh remove`） |
| `/var/local/cc.db`（书架数据库） | 几个条目的封面路径；反馈卡片、字典卡片、用户指南云端条目设成不在主页显示 | 放对应的 `show-*` 文件再跑 `apply.sh`；封面路径在系统重新扫描后回到默认 |
| `/mnt/us/documents/KOReader.sh` | 第 4 行内嵌的图标被换掉；按钮生效时整个文件被挪到 `/mnt/us/claude/launchers/` | 原件在 `backup-step563/KOReader.sh.orig`（前提是那个目录当时存在，见第 3 节） |
| `/mnt/us/documents/My Clippings.txt` | 同步时被服务器整理过的版本替换 | 每次替换前的版本在 `clip-backup/`（留最近 10 份） |
| 每本书 `.sdr/` 里的 `*.azw3f` | KOReader 的进度写回会改里面"最后读到的位置" | 第一次写之前的原件在 `/mnt/us/koreader/kindlesync-backup/` |
| `/mnt/us/system/thumbnails/` | 同步来的书的缩略图被服务器准备的封面覆盖 | 系统重新扫描那本书会写回占位图 |
| `/mnt/us/koreader/` 下 | 三个插件、补丁、菜单文件、设置、解包缓存 `cache/azwreader/` | 删对应的目录和文件；设置改之前自己留一份 |
| 充电截止电压 | 小管家按 `charge-cv` 里的数设；`install.sh code` 写的是 4350 mV = 出厂值（没有这个文件时小管家会用 4200） | 不用撤；系统重启后自己回到出厂值 |

更细的逐项清单（每个状态文件、每个 `/tmp` 记号）见 [file-map.md](file-map.md) 的后半部分。

---

## 9. 没实测的地方

- **整条"从零安装"的路没有走过。** 这个项目只有一台设备，不会为了演练去重置它。`install.sh` 各子命令在那台设备上验证到的程度：
  `check` 跑过；`code` 跑过（内容和设备上相同，等于原样覆盖）；`post` 跑过，但每一项都已经在了，走的都是"已经在、不动"的分支——"启动小管家"和"换上顶栏按钮"这两个真动作没有经这个脚本做过（它们用的命令和开机时小管家自己做的相同；开机那条路 2026-11-28 重启了两次才走通：第一次发现自动换按钮悄悄没做，修了 `ui-buttons.sh` 之后第二次重启确认，见 [features/system-ui-buttons.md](features/system-ui-buttons.md)）；`restore`、`data` 只恢复到临时目录演练过。
  这些验证是仓库改成现在的目录结构**之前**做的；改结构之后只做了离线演练（`tests/test_install_layout.sh`：用一个假的 Kindle 目录核对"文件找得到、装的位置没变、指纹逐个一致"），没有再连真机跑。
- 第 2 节（服务器从零搭）、第 3 节的"准备"第 5 步（没有 `backup-step563/` 时的表现是读代码得出的）、第 4 节在别人的书上跑真机测试、第 7 节的 `start.sh` 是否还是那几行。
- 第 6 节：在机主的波形文件上，用仓库里的工具重新生成，夜间表的指纹等于 `device/ui/wf-night.sh` 里写的 `NIGHT`；但"换一台设备照着做"没有人做过。别的型号更没有。
- Lua 写的部分（`device/ui/*.lua`、`koreader/` 下的插件）在这个仓库的测试环境里没有解释器可跑，只有 Python 写的静态检查；它们的验证都在真机上。
