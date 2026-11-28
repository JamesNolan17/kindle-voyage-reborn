# 备份、重装包与救援

一台改过的 Kindle，最怕两件事：数据丢了（划线、阅读位置、设置），和"改坏了进不去"。这一篇讲对付它们的四层东西：

1. **充电时自动备份**个人数据（小，常换）；
2. **整机备份 / 增量备份**（大，偶尔做）；
3. **重装包**（`install/install.sh` + 手册）：重置后一步步放回去；
4. **救援路径**：界面起不来时怎么办，以及它是被哪次事故逼出来的。

```mermaid
flowchart TD
  A["每次充电、Wi-Fi 连上<br/>小管家 backup_tick"] --> B["backup.sh 打小包<br/>第一次实测 249 KB"]
  B --> C["PUT 到服务器的<br/>kindle-data.tgz 上传口"]
  C --> D{"NAS 照 MANIFEST<br/>逐文件核对 md5"}
  D -->|"全对"| E[("归档目录 kindle-voyage/data<br/>按日期时间命名的 tgz")]
  D -->|"不对"| F["回 422，Kindle 记失败"]
  F --> G["锁屏出现提醒行"]
  E --> H["install.sh data<br/>放回划线、位置、设置"]
  I[("整机备份 tar<br/>389 MB")] --> J["install.sh restore"]
  J --> H --> K["install.sh code，再 post，再 check"]
```

---

## 1. 充电时自动备份（步骤 583）

机主的话："每次那个充电的时候吧，就自动连 Wi-Fi 备份 NAS。如果没备份的话，比如说没有 Wi-Fi 的时候导致备份不成功的话，就在锁屏上提醒我要充个电备份一下。"

### 1.1 什么时候备份（`agent.sh` 的 `backup_tick()`）

小管家主循环在"充电中"那一段每拍调一次：

- 插电满 **2 分钟**才开始（线接的可能是电脑，系统这时要把用户分区交给电脑，别去占着它）；
- Wi-Fi 连着 -> 起一次 `backup.sh`；之后每 `backup-interval` 秒（默认 14400 = 4 小时）看一眼；
- 充了 **10 分钟** Wi-Fi 还没连上记一次失败（`backup-last-fail`），15 分钟后再试；
- `backup.sh` 自己再查一次 `volumd driveModeState`：正连着电脑当 U 盘就让开，不碰用户分区。

### 1.2 包里有什么（`device/core/backup.sh`）

**只放"会变的个人数据"**，书、字体、程序不在里面（它们不变，在整机备份里）：

| 类别 | 内容 |
| --- | --- |
| 每本书的记录 | `documents/` 下所有 `*.sdr`（划线、笔记、阅读位置）；`My Clippings.txt` |
| 数据库快照（`sqlite3 .backup` 取一致的一份，因为它们正被系统或 KOReader 用着） | 书架库 `cc.db`、应用登记表 `appreg.db`、生词本 `vocab.db`、KOReader 设置目录里的 sqlite 库（阅读统计等；封面缓存 `bookinfo_cache*` 除外，能重新生成） |
| KOReader | `settings/`、`settings.reader.lua`、`history.lua`、`defaults.custom.lua` |
| 小管家的小状态 | `claude/` 根目录下小于 200 KB 的文件（各种开关和状态），另加 `reading/`（阅读时长）、`clip-backup/`（剪贴备份）、`launchers/` 三个目录；根目录文件排除 `*.pre-step*`、日志、`*.new`、备份自己的状态、`last-sync`、`dash.txt`、`quotes.txt`、`keep-*`、`thumbs.done` |
| 开机钩子 | `/mnt/us/emergency.sh` |
| 清单 | `MANIFEST`：每个文件的 md5 + 路径 |

实测：第一次手动跑 2 秒、249 KB、78 个文件。

### 1.3 "内容没变就不传"

清单的 md5 和上次成功那份一样 -> 只把"上次成功"的时间往后挪，不重传。观测：步骤 587 时 NAS 上从 03:39 起没有新包，Kindle 07:39 的那次判定"和上次一样"，空闲时不会无故重传。

### 1.4 "宁可多报一次失败"：任何一步不对都算失败

`fail()`：数据库快照没取成（库在、快照没成）、列文件出错、读文件出错、清单行数对不上、打包报错、压缩自检不过、包里条目数 != 文件数 + 1、**压缩后超过 8 MB**（`MAXKB=8192`；代码注释里估的正常大小是"一两 MB"，第一次实测是 249 KB，超了说明混进了大文件，要人看）、传不上去或 NAS 核对不过，**都记失败，不把缺了东西的包记成成功**。失败时写 `backup-last-fail`，并把"上次尝试"设成"15 分钟后再试"。锁用 `/tmp/claude-backup.pid`（进程号文件，`set -C` 抢；超过 30 分钟的锁不认）。

### 1.5 NAS 怎么收（`server/feed_server.py` 的 `check_backup()`）

`PUT /up/kindle-data.tgz`（上限 32 MB）。**这个上传口不认证**，所以收包时防得很严：

- 包里必须有一份 `mnt/us/claude/backup-tmp/MANIFEST`（每行"md5  路径"），清单里的**每个文件都得在包里、md5 对得上**，清单至少 5 个文件，全对才存；不合格回 **422**，Kindle 记失败。
- 只读、**不解到磁盘、不执行**；`Guard` 包在解压流外面：单次读取不超过 4 MB（防"声明自己有一个巨大文件名"撑爆内存），解压后总量不超过 256 MB，条目不超过 20000。读到压缩流结尾，尾部校验和不对也会报错。
- 按时间存成 `kindle-data-YYYYMMDD-HHMMSS.tgz`（先写 `.part` 再改名），存在机主服务器的 `~/nas-admin/archive/kindle-voyage/data/`（代码里是按"脚本所在目录的上一级"算出来的，换一台服务器会跟着变）。
- **保留策略**（`prune()`）：最新 **30 份** + 近 **90 天**每天的最后一份 + **每月**的最后一份（一直留）。定这条规则时每份约 250 KB，留多了也不占地方。

### 1.6 锁屏提醒

见 [lockscreen.md](lockscreen.md) 第 3.4 节：上次成功距今满 `backup-remind-days` 天（默认 7），或最近一次尝试失败且已 1 天以上没成功，最下面一行上方多一行小字。状态文件：`backup-last-ok`、`backup-last-fail`、`backup-last-try`、`backup.sig`。

### 1.7 开关

`no-backup`（不备份也不提醒）、`backup-interval`（秒）、`backup-remind-days`（天）。回退：把 `agent.sh.pre-step583`、`draw.sh.pre-step583`、`push.sh.pre-step583` 拷回去重启小管家。

### 1.8 这件事的审查和教训

同一个独立的审查 agent 看了两轮（只给代码和背景，不给我的结论）：

- **第一轮：结论"先别部署"**。2 条必须修：① 打包中途出错时，缺文件的包会被记成成功，而且之后因为"内容没变不重传"永远不会补；原因是 Kindle 端不看 `tar` 的返回值，NAS 端只要包里有 3 个文件就收；② 状态文件里写坏一个数（如 `08`），小管家主循环会整个退出——**我在真机上验证了：这台机器的 `sh` 遇到 `$((08 + 1))` 直接退出**。另有 9 条该修的：锁屏同样的问题、小包能让 NAS 检查时吃掉 600 多 MB 内存、只按份数保留、等等。
- 第二轮：11 条确认修好；又查出 1 条必须修（列文件时的报错仍被吞掉一处，目录读不全时包不全却算成功）和 3 条该修的。
- **第二轮的意见我都改了，但改完的版本没有再送审**；离线测试当时是 Kindle 端 97 项、NAS 端 41 项（2026-11-28 整理仓库时重跑：`tests/test_backup.sh` 103 项、`tests/test_feed_server.py` 41 项，全过）。
- 我自己的小错：NAS 的坏包测试第一次用了从标准输入上传，得到 413 而不是预期的 422，是测试写法问题（没有长度头）。

### 1.9 没验证

连着电脑当 U 盘时是否让开（代码里看 `driveModeState`，没接电脑实测）；在外面经 Tailscale 备份；重启后的第一次备份；真等 7 天出现提醒（只用临时改时间的办法看过）；KOReader 开着时取它的库。

---

## 2. 整机备份和增量备份

### 2.1 整机备份（步骤 580，2026-11-27）

放在服务器 `~/nas-admin/archive/kindle-voyage/`：

| 文件 | 内容 |
| --- | --- |
| `userstore-20261127-customized.tar` | 整个 `/mnt/us`：越狱文件、KOReader 和设置、字体、书和划线、阅读进度、`/mnt/us/claude`。**389 MB、1624 个条目**，能从头读到尾 |
| `system-state-20261127.tar` | 关键系统状态：`appreg.db`、`cc.db`、`/var/local/kmc`（越狱工具）、开机钩子定义。24 MB、57 个条目 |
| `system-ebook-packages-fw5.13.6-original.tar` | 系统程序包原件（`/opt/amazon/ebook` 的 lib、booklet、config），做顶栏按钮时用的原包 |
| `ui-built-fw5.13.6/` | 改好的四个顶栏程序包（见 [system-ui-buttons.md](system-ui-buttons.md)） |
| `SHA256SUMS-20261127.txt` | 校验值 |
| `userdata-20261126-after-jailbreak.tar`（更早的） | 刚越狱完、还没改动时的用户分区，回到"只越狱"状态用 |

没有包含 macOS 留在盘上的索引目录（`.Spotlight-V100`、`.fseventsd`）；**系统分区本身没有备份**，因为没有改过它，重置后和出厂一样。

**我的错**：第一次整机打包我写了 `timeout 900`，没先看 `/mnt/us` 有多大（380 MB）、也没估传输速度（**Kindle 往外只有约 300 KB/s**）。15 分钟到点被截断，留下一个 278 MB、读到一半就报 `Unexpected EOF` 的包，**里面还没轮到 `/mnt/us/claude`——也就是最要紧的部分一个字节都没有**。命令返回值是 0（后面的 `ls` 成功了），是我对包做完整性检查（`tar tf` 的返回值和错误输出）才发现的。当时已经在手册草稿里把这个包写成了"整机备份"。规矩：**往外传大文件时限别设短，传完必须 `tar tf` 验完整**。

### 2.2 增量备份（步骤 641，2026-11-28）

机主要求"需要备份 Kindle 整个设置的话也 go ahead，最好是增量"。选的办法：只打包自 11-27 整机备份以来变过的文件，放到 NAS 同一目录。动手前盘点到的是用户分区 508 个文件约 87 MB、系统侧 `/var/local` 881 个文件约 4.8 MB。

**已完成**：NAS 上落下两个包，用户分区增量 8.7 MB（排除了大的、能重建的东西），系统状态 5.6 MB，都列过清单核对。`install.sh` 没有专门处理增量包的子命令；"整机备份 + 增量"一起恢复没有演练过。

---

## 3. 重装包（`install/install.sh` + `install/重装手册.md`）

**做法的选择**（步骤 580）：① 只留仓库里的脚本（缺 Tailscale 程序和登录状态、改好的顶栏程序包、锁屏背景、书和划线、字体）；② 只留整机备份（脚本以后改了，备份就旧了）；③ **两样都留，再加一个脚本把"从备份恢复 -> 用仓库最新脚本覆盖 -> 让各项生效 -> 逐项核对"串起来**。选了③。

```text
install.sh check                  只读：Kindle 上我放的每个文件和仓库里的是不是同一份；各项改动现在是否生效
install.sh restore 备份.tar [fonts] [documents] [koreader-settings]
                                  从整机备份恢复 /mnt/us/claude 和开机钩子，传完逐个文件核对指纹
install.sh data 数据备份.tgz      把一份"个人数据备份"里的划线、阅读位置、剪贴、KOReader 设置、阅读时长放回
install.sh code                   把仓库里最新的脚本和封面推到 Kindle（不动数据、不重启任何东西）
install.sh post                   启动小管家 -> 补封面和隐藏项 -> 登记并换上顶栏按钮（界面重启一次）
```

一台刚越狱好的机器：`restore`（整机备份）-> `data`（最新的个人数据备份）-> `code` -> `post` -> `check`。刚越狱、小管家还没装时走 KOReader 自带的 SSH：`KINDLE_PORT=2222 install.sh …`。

细节：

- `restore`：先在服务器上把要恢复的部分挑出来再传（整包有几百 MB，Kindle 的 Wi-Fi 慢，不整包传），传完在 Kindle 上算指纹逐个核对，对不上就 `diff` 出来、退出 1。**演练**：`RESTORE_ROOT=/mnt/us/restore-test install.sh restore …`。
- `data`：只核对备份里有的那些文件；包里的数据库快照**不自动放回**，留作参考。
- `code`：每个文件先传成 `.new`、核对 md5 再 `mv`。推的是 `device/core/`、`device/ui/`、`device/covers/` 三张清单里的文件（`ui/` 下的脚本在设备上直接放在 `/mnt/us/claude/`，不在子目录里）、两份指纹清单、`device/bg/*.pos`，以及平时那份开机钩子：`device/core/emergency.sh` 装成 `/mnt/us/emergency.sh`。改好的顶栏包从仓库的 `assets/system-ui-fw5.13.6/` 推（那里没有才退回服务器归档目录里的那份），按 `new.md5` 核对。**`device/rescue/` 不在清单里，平时不装。** 锁屏背景图和 Tailscale 不在仓库里，随整机备份恢复。
- `check`：先逐个比对 42 个文件的指纹，再做 17 项"正常 / 没有"的检查：小管家在跑、三个事件监听都在、常驻 SSH、官方壁纸是纯白、顶栏按钮盖着（含 `Reader-utils.jar`）、应用登记表有 `com.claude.*`、封面登记、主页上几张卡片的隐藏状态、KOReader 启动脚本里是我们的图标、锁屏背景 8 张、Tailscale 程序在。最后打印三行信息：上次备份时间、充电上限电压、固件版本。

重装手册（`install/重装手册.md`）按主题列了机主提过的每条要求和现状、这台机器和出厂相比改了什么（分越狱层、用户分区、只在内存里生效的、留在系统数据区的、系统分区、服务器侧）、重置后的恢复步骤、后路和开关一览。

### 验证到什么程度（照手册原话）

**这套恢复流程没有在一台真的重置过的机器上演练过**（没有第二台，也不会为了演练去重置机主的）。2026-11-27 在这台上验证到的：

- `check`：跑过，20 个文件和仓库一致、13 项改动都生效；用必然不成立的条件反向试过，它会报"没有"。
- `restore`：演练过。把备份里的 `/mnt/us/claude` 和开机钩子（132 个文件、79 MB）恢复到 Kindle 上的临时目录，逐个文件指纹和备份一致；带 `fonts / documents / koreader-settings` 的恢复没演练（同一段代码，多几个目录）。
- `code`：跑过（内容相同，原样覆盖）。
- `data`：演练过（步骤 583）：49 个文件指纹一致。
- `post`：跑过，但每一项都已经在了，走的都是"已经在、不动"的分支。**"启动小管家""换上顶栏按钮"这两个真动作没有经这个脚本跑过**；它们用的命令和开机时小管家自己做的相同，那条路在 11-27 01:08 的重启测试里走通过。
- **没法验证的**：重新越狱这一步、重置后系统重新扫描书架的时间点、Tailscale 登录状态在重置后的机器上是否还被认。

上面这些数字是 11-27 的。之后清单变长了（现在 `check` 比对 42 个文件、查 17 项），仓库也换成了现在的目录布局，`install.sh` 的取文件位置跟着改过。换布局之后的 `code` 和 `check` 用 `tests/test_install_layout.sh` 离线演练过（假的 `kindle-ssh`，推到本机临时目录；2026-11-28 整理仓库时重跑，13 项全过）；**操作日志里没有它在真机上重跑的记录。**

---

## 4. 救援路径

### 4.1 被什么事故逼出来的

事故的完整经过在 [wifi-and-remote.md](wifi-and-remote.md) 第 3 节：11-26 13:06 起 Kindle 用"只停用 Wi-Fi 接口"的办法关 Wi-Fi，13:19 选网络窗口卡死，13:30 重启后只有空白屏，直到 21:33 机主到家插上充电头才恢复，**约 8 小时**。当时能画出我的锁屏、系统起来了，但醒着时界面画不出来；我连不上它，因为用电池时小管家不会自己开 Wi-Fi。

<img src="../../assets/images/sys-incident-blank-screen.jpg" alt="逼出救援路径的那块空白屏（机主拍的照片，和 Wi-Fi 那篇里是同一张）" width="320">

### 4.2 救援三件套（步骤 552，在机主回家前备好）

仓库里有**两份 `emergency.sh`**，别弄混：`device/core/emergency.sh` 是平时那份，`install.sh code` 把它装成设备上的 `/mnt/us/emergency.sh`；`device/rescue/emergency.sh` 是救援版，`install.sh` 不装它，出事时要手工（USB，或下面第 2 条的 root 脚本）拿它顶替 `/mnt/us/emergency.sh`。

1. **救援版开机钩子** `device/rescue/emergency.sh`，替换平时那个 `/mnt/us/emergency.sh`。它在开机后台做三件事，立刻返回，不拖住开机：
   - **取证**：修之前的无线状态、进程、磁盘、系统日志（含上一次开机的）、屏幕画面，存到 `/mnt/us/claude/rescue/`（插 USB 就能读）；
   - **修复**：把 Wi-Fi 接口重新启用、无线总开关打开，把 `wifi-off-mode` 改回飞行模式（这个文件是事故那天的小管家读的，现在的 `agent.sh` 已经不读它），放一个 `keep-wifi`，两小时内不自动关 Wi-Fi；
   - **启动昨晚真实重启验证过的那一版小管家**（`agent.sh.pre-step543`）：理由是当天的三个新版都没经历过重启。设备上没有这个文件时，脚本退回 `agent.sh.pre-step547`，再没有就用现行的 `agent.sh`。
2. **服务器的 root 脚本**（步骤 552，没有进本仓库：它要 root 审批执行）：只认卷标 Kindle 的 USB 盘 -> 把 Kindle 上的日志和脚本拷到服务器 -> 把根目录 `emergency.sh` 换成救援版（原件备份、写入后校验 md5，不对不替换）-> 同步卸载。写好后**没提交审批**，等 Kindle 插到服务器上再提交。
3. **联网守候** `device/rescue/on-contact.sh`（虽然放在 `device/` 下，它是在服务器上跑的 bash 脚本，经 `kindle-ssh` 连进去；由 `kindle-when-online -m 720` 调用，最多 12 小时）：Kindle 一旦联网，取证到服务器，把 `wifi-off-mode` 改回 `airplane`、接口设回启用、放 `keep-wifi`；**不重启小管家、不动界面**。

最后**把它救回来的不是这三件**：21:33 机主插上充电头，小管家检测到充电 -> `wifi_on`（把接口重新启用）-> 连上 Wi-Fi，界面自己回来了。三件里只有第 3 件真的跑了：21:34:06 守候脚本接到它，取证、确认接口状态；前两件没用上。机主随后发来"他活过来了"。（取证结果在服务器 `~/nas-admin/kindle-rescue/contact-<时间>/`。）

### 4.3 现在常驻的后路

```mermaid
flowchart TD
  X["界面起不来，或者空白屏"] --> A{"能插充电头吗"}
  A -->|"能"| B["插充电头<br/>小管家检测到充电就调 wifi_on<br/>并保持在线，管理员可连进来"]
  A -->|"不行"| C["USB 插电脑，认成 U 盘"]
  C --> D["删掉根目录的 emergency.sh<br/>重启，小管家不再启动"]
  D --> E{"还是不行吗"}
  E -->|"是"| F["根目录放 DONT_START_FRAMEWORK<br/>系统自带的保险"]
  C --> G["插服务器，root 重新扫描 USB<br/>跑救援脚本，换上救援版钩子"]
```

- **总后路**：插 USB，删掉盘根目录的 `emergency.sh`，重启。本项目的一切都不再启动；只在内存里的改动（顶栏按钮、纯白壁纸）本来就随重启消失。
- **开机自愈**（步骤 562，常驻）：小管家每次启动都检查 `disableInterfaces`，发现 Wi-Fi 接口被停用就启用并记日志，防止"空白屏"那个状态再出现；`iface_set` 只接受 0（启用）。
- **开机钩子本身极小**（`device/core/emergency.sh`，设备上的 `/mnt/us/emergency.sh`，11 行）：只做两件事——把 KOReader 启动脚本放回书架目录，后台启动小管家 `setsid sh agent.sh`，立刻 `exit 0`。越狱环境（`/etc/upstart/kmc.conf`）在系统界面就绪时执行它一次。
- **顶栏按钮换装带自动回退**：界面框架 200 秒内没起来，自动停框架、卸盖层、再启动，回到原样（见 [system-ui-buttons.md](system-ui-buttons.md)）。
- 系统自带的保险：根目录放 `DONT_START_FRAMEWORK` 让界面不启动（本项目没用过）。
- 备选：服务器上的 root 救援脚本。**Kindle 插服务器 USB 的流程**（步骤 523/524 摸出来的）：Kindle 刚插上头几秒报告"没有介质"，DSM 的内核随即把这个 SCSI 设备删掉、不再轮询，所以要 root 重新扫描一次（`echo "- - -" > /sys/class/scsi_host/hostN/scan`），等几十秒 DSM 自动挂到 `/volumeUSB1/usbshare`（读写），弹出要 root（`synousbdisk -umount`）。这一段是 Synology DSM 特有的。

### 4.4 事故带来的规矩（都已执行）

- **系统级改动要在家、插着电、救援手段在手边**（步骤 551 之后定的）；
- **不在家、只有电池时不做重启界面 / 重启机器这类试验**；
- 不用没有文档的系统开关做默认；**"重启"不能当成最后手段随便建议**；
- 改任何运行时设置前先记原值，收尾读回核对。

## 5. 没验证 / 局限

- 救援钩子 `device/rescue/emergency.sh` 和 `on-contact.sh` 的取证部分在步骤 562 的恢复里**真实跑过的只有联网后取证那一段**；救援版开机钩子本身、服务器 root 救援脚本都**没有真机执行过**（语法检查通过，照步骤 524 的脚本改的）。
- 界面卡住时 Kindle 还进不进得了 USB 驱动器模式：没验证。
- 恢复流程没有在重置过的机器上演练（见上）。
- 整机备份是 11-27 的，增量是 11-28 的；之后新产生的划线和进度靠"充电时自动备份"。
- 充电时自动备份的包现在有多大没有重新量（249 KB 是 11-27 第一次的数）。

## 6. 相关文件

`device/core/backup.sh`、`device/core/agent.sh`（`backup_tick()`、开机自愈）、`device/core/emergency.sh`（平时的开机钩子）、`device/rescue/emergency.sh`（救援版，平时不装）、`device/rescue/on-contact.sh`、`server/feed_server.py`、`server/kindle-when-online`、`install/install.sh`、`install/重装手册.md`、`tests/test_backup.sh`、`tests/test_feed_server.py`、`tests/test_install_layout.sh`。

## 相关文档

- [wifi-and-remote.md](wifi-and-remote.md)：空白屏事故的完整经过，远程维护怎么连进来。
- [lockscreen.md](lockscreen.md)：太久没备份时锁屏上那一行提醒怎么画。
- [system-ui-buttons.md](system-ui-buttons.md)：顶栏换装和它自带的失败回退。
- [../install.md](../install.md)：给别人看的从零安装步骤。
- [../file-map.md](../file-map.md)：仓库里每个文件装到设备和服务器的哪里。
- [../risks.md](../risks.md)：风险一览，出事时按什么顺序试。
