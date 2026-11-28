# 顶栏按钮换装与主页整理

Kindle 原生界面顶上有一排按钮：主页、后退、设置、goodreads、商店、搜索。这台 Kindle 的主人从来不用 goodreads 和商店，却想要两样东西：一个"同步"，一个进 KOReader 的入口。于是这两个按钮被换了：图标、文字、点下去做的事，全换了。主页上几张用不到的卡片（"Kindle 反馈""字典""用户指南"、KOReader 启动脚本那张"书"）也一并藏掉。

![顶栏图标：上排原来的，下排新的](../../assets/images/sys-toolbar-icons-before-after.png)

上排是系统原来的 50x50 灰度图标（goodreads、购物车），下排是换上去的（同步取自系统自带的同步图标，K 是程序画的）。每个按钮三张：平时、按下、禁用。

![整理到一半的主页：顶栏已换，KOReader 卡片已藏，字典和用户指南还在](../../assets/images/sys-home-after-tidy.jpg)

整理到一半的主页（截屏上的时间是上午 11:38，对应 11-27 的步骤 588）：顶栏已经是"主页 / 后退 / 设置 / 同步 / KOReader / 搜索"，反馈卡片和 KOReader 那张"书"不见了；**字典和用户指南这时还在**，它们是下一步（步骤 589）才藏掉的，藏掉之后的截屏没有收进本仓库。（左右两张是同一页，右边是点过顶栏 KOReader 再退出之后，KOReader 卡片仍然隐藏。）

**一条底线：系统分区一个字节都没写。** 换装靠的是"在内存里放一份改过的程序包，用 bind mount 盖在原文件上"，重启就还原，开机后由小管家再盖一次。

---

## 1. 顶栏是谁画的（先认对这件事）

固件 5.13.6 的顶栏是系统的 Java 框架（CVM / KIWI）画的，窗口名形如 `L:C_N:searchBar_ID:system_RC:true_KIWI:CVM`。

系统里另有一张网页 `/usr/share/webkit-1.0/pillow/search_bar.html`，名字和样子都像顶栏，但这个固件不用它。这是第一条弯路（见第 6 节）。

一个按钮由三样东西构成，散在 `/opt/amazon/ebook/lib/` 的几个程序包里：

| 要改什么 | 在哪 | 怎么存的 |
| --- | --- | --- |
| 图标 | `searchbar-assets.jar` | 50x50 灰度 PNG，每个按钮 3 张：`discovery*.png`（goodreads）、`store*.png`（商店） |
| 文字 | `kaf.jar` 的 `ChromeLayoutResourceBundle`（"goodreads"）、`kaf-zh.jar` 的 `ChromeResources_zh`（"商店"） | Java 类文件常量池里的字符串 |
| 点了去哪 | 一个应用名：`com.lab126.booklet.discovery`、`com.lab126.store` | 同一个名字在好几个类里各有一份，真正起作用的只有其中几处 |

---

## 2. 离线做出四个改过的程序包

脚本：`device/ui/build_ui.py`，离线运行，依赖 Pillow。用法是 `build_ui.py 原包目录 输出目录 logo.png`：原包目录是设备上 `/opt/amazon/ebook/lib` 的副本（要有下面四个包，外加取同步图标用的 `systembarresources.jar`）。第三个参数是第一版用的 KOReader 标志图，现在的脚本不再读它，但位置上仍要给一个。

```mermaid
flowchart LR
  A["从 Kindle 取回<br/>原程序包"] --> B["build_ui.py"]
  B --> C1["searchbar-assets.jar<br/>6 张图标重画"]
  B --> C2["kaf-zh.jar<br/>商店 → KOReader<br/>2 个应用名"]
  B --> C3["kaf.jar<br/>goodreads → 同步<br/>另 4 个类里的应用名"]
  B --> C4["Reader-utils.jar<br/>3 个类里的应用名"]
  C1 & C2 & C3 & C4 --> D["脚本自检：其余条目<br/>逐字节不变"]
  D --> E["指纹记进<br/>orig.md5 和 new.md5"]
```

改法是**直接改 Java 类文件常量池里的 UTF-8 字符串条目**（`patch_class()`）：要求每个旧字符串在类里**正好出现一次**，常量池之后的内容原样；重新打包后核对包里其余文件逐字节不变，否则整个脚本断言失败。不需要反编译，也不需要 Java 工具链。

四个包各改了什么：

- `searchbar-assets.jar`：`discovery*.png` 换成系统自带的同步图标（取自 `systembarresources.jar` 里的 `ic_actions_sync_*`，86x86 缩到 50x50，照原图标的底色和前景色重画成三态）；`store*.png` 换成程序画的 K（竖笔下端带一个书签缺口，线条粗细和旁边的"主页""后退"一致）。第一版用的是 KOReader 标志的实心剪影，太重，改掉了。
- `kaf-zh.jar`：`ChromeResources_zh` 里"商店"→"KOReader"，两个应用名换掉。
- `kaf.jar`：`ChromeLayoutResourceBundle` 里"goodreads"→"同步"；`ChromeResources`、`ChromeBarController`、`GoodreadsWidgetController$1`、`StoreWidgetController$1` 里的应用名换掉。**主页上真正决定"点了去哪"的是最后两个类**，前面几处单改都没用。
- `Reader-utils.jar`：`SwitchAppUtils`、`SwitchAppUtils$GrokAction`、`SwitchAppUtils$StoreAction` 里的应用名换掉。**在书里点顶栏按钮走的是这一套**（`ReaderSDK-impl.jar` 的 `ReaderUIImpl` 调它），主页那套管不到。

做好的包放在 `assets/system-ui-fw5.13.6/`（`install.sh code` 把它们推到设备的 `/mnt/us/claude/ui/`，换装脚本从那里取）。两份指纹清单 `orig.md5` / `new.md5` 在 `device/ui/` 和 `assets/system-ui-fw5.13.6/` 各有一份，内容相同。指纹：

| 包 | 原包 md5 (`orig.md5`) | 改后 md5 (`new.md5`) | 改后大小 |
| --- | --- | --- | --- |
| `kaf.jar` | `b3f218466c124a594b4f43a5caca9bea` | `2b26c90efd78027cd50468919945c3e3` | 2,580,365 B |
| `kaf-zh.jar` | `9b83a0d77cd3c0c5a4678b1f31b46502` | `d8e3a4df63d63470d4460a21dd2ca7eb` | 34,041 B |
| `searchbar-assets.jar` | `da85d9a38066880d5f44226d91c7819c` | `f22d14d9fa0b4b62b1d762e54fa2975e` | 109,275 B |
| `Reader-utils.jar` | `601c658c23b1754a5a8b679bd2388702` | `3ea7206bdec88dd0415f3fbcbaeeb1c9` | 285,490 B |

这些包**只适用于固件 5.13.6**。别的固件版本：原包指纹对不上，换装脚本会拒绝执行；要用 `build_ui.py` 对着新固件的原包重做（常量池里的字符串名字在别的版本上是否还是这几处，没验证）。

---

## 3. 在应用登记表里登记两个新应用

按钮的目标只能是**不带路径的应用名**：试过写成"脚本启动器地址 + 脚本路径"，斜杠被系统转义，应用管理器报 `registry_lookup_fail`。所以在 `/var/local/appreg.db` 里新增两项"命令型应用"（`ui-buttons.sh` 的 `register`）：

- `com.claude.sync` -> `/bin/sh /mnt/us/claude/btn-sync.sh`
- `com.claude.koreader` -> `/bin/sh /mnt/us/claude/btn-koreader.sh`

涉及三张表：`handlerIds`、`properties`（`command`、`unloadPolicy = unloadOnPause`）、`associations`。只新增（`insert or ignore / replace`），不动已有的 200 项；第一次改之前把原表备份到 `backup-step563/appreg.db.before-577`。系统自己也有十几个 `command = /usr/bin/mesquite …` 这样直接写命令的登记项，这是这条路能走的依据。

---

## 4. 在内存里盖住原包（`device/ui/ui-buttons.sh apply`）

界面框架开着这些包的时候**卸不掉**（`umount: device is busy`），所以顺序是死的：先停框架，再动挂载，再启动框架。

```mermaid
flowchart TD
  S(["apply"]) --> P1{"有 no-ui-buttons 文件吗"}
  P1 -->|"有"| X(["不做"])
  P1 -->|"没有"| P2["把两个 com.claude 应用<br/>登记进 appreg.db"]
  P2 --> P3["核对 ui 目录里 4 个包<br/>和 new.md5 一致"]
  P3 --> F1["stop framework<br/>killall -KILL cvm"]
  F1 --> U["umount 旧的盖层"]
  U --> P4{"系统里的原包<br/>和 orig.md5 一致吗"}
  P4 -->|"不一致"| R1["启动框架，保持原样<br/>拒绝换"]
  P4 -->|"一致"| M["4 个包拷进内存盘<br/>逐个 mount -o bind"]
  M --> F2["start framework<br/>最多等 200 秒"]
  F2 --> OK{"前台是主页<br/>且顶栏窗口可见吗"}
  OK -->|"是"| D(["完成，重启小管家"])
  OK -->|"否"| B["停框架、卸载、再启动<br/>回到原样"]
```

细节（都在 `ui-buttons.sh`）：

- 框架启动后先睡 20 秒，再每 5 秒检查一次，最多 36 次，合计最多约 200 秒。"成功"的判断是：`appmgrd activeApp` 是 `com.lab126.booklet.home`，并且 `xwininfo` 里能看到可见的 `searchBar_` 窗口。
- 盖层放在内存盘 `/tmp/claude-ui-jars/` 而不是用户分区：Kindle 插 USB 当 U 盘时，系统要卸载用户分区，被 bind 挂载引用着会卸不掉。
- "已经换着了"的判断要求四个包都盖着（只盖了老的三个说明还没升级到带 `Reader-utils.jar` 的版本）。
- **开机自动换**：`agent.sh` 启动时，如果有 `ui-buttons-on` 文件、没有 `no-ui-buttons`、而且 `kaf.jar` 还没被盖，就起一个 `setsid` 的后台任务，30 秒后跑 `ui-buttons.sh apply`（用 `setsid` 是因为它做完会重启小管家）。代价是开机后界面多重新加载一次，**开机到全部就绪约 3 分钟**（11-27 01:09:49 小管家启动，01:11:14 顶栏按钮自动换上，随后小管家重启）。
- 回到原样的四条路：`ui-buttons.sh undo`（界面重启一次）；重启 Kindle（盖层本来就在内存里）；放一个 `no-ui-buttons` 文件（开机和手动 apply 都不做）；删掉 `ui-buttons-on`（不再开机自动换）。`ui-buttons.sh status` 看现在盖没盖。

---

## 5. 按钮点下去会发生什么

```mermaid
sequenceDiagram
  participant U as 手指
  participant B as 顶栏（Java 框架）
  participant AM as appmgrd 应用管理器
  participant S as btn-sync.sh
  participant A as agent.sh 小管家
  U->>B: 点「同步」
  B->>AM: 启动应用 com.claude.sync
  AM->>S: 运行 btn-sync.sh（普通用户身份）
  S->>S: touch /tmp/claude-sync-now
  Note over S: 多活 7 秒再退出，否则系统弹「应用程序出错」
  A->>A: 每秒查一次记号，看到就删掉并调 manual_sync
  A-->>U: 底部提示条，先是「正在和 NAS 同步…」，然后是结果
```

- **同步按钮**：`btn-sync.sh` 只做一件事——放记号 `/tmp/claude-sync-now`，然后多活 7 秒。小管家另起了一个每秒一轮的后台小循环看这个记号，看到就调 `manual_sync`（流程见 [wifi-and-remote.md](wifi-and-remote.md)）。这条路**不经过系统的"同步您的 Kindle"菜单，所以不会弹"打开无线连接？"**；也不切界面，所以在书里点"同步"，书页原地不动。
- **KOReader 按钮**：`btn-koreader.sh`。没有 `mode-toggle-on` 文件时，直接交给 `ko-launch.sh`（先请系统切回主页，再用脚本启动器 `app://tech.hackerdude.shell_integration.launcher<脚本路径>` 启动 KOReader 的启动脚本，另起两个脱离的小看守：退出后让主页重画；压感翻页键）。有 `mode-toggle-on` 时，这个按钮变成"阅读模式切换"，只放记号 `/tmp/claude-k-now`，由 root 的看守接手（这一段属于阅读模式功能，本文不展开）。顶栏上 K 图标随模式变化，用的是顶栏窗口里叠一个子窗口的办法（详见 [topbar-overlays.md](topbar-overlays.md)）：步骤 624 试过"原地替换图标包里的图标"，包本身完全合法，但界面进程把图标读进内存后就不再读包，换了也不变。点书直接进 KOReader 见 [direct-open.md](direct-open.md)。

---

## 6. 弯路和事故（按时间）

走错的路和出过的事，按时间列在这里。

1. **认错了顶栏的归属**（11-26 23:43-00:05，步骤 573）。看到 `search_bar.html` 和 `search_bar.js` 里有 `#discovery`、`#store`，就认定顶栏是那张网页，写了 `ui-tweaks.sh`：内存里放一份多一行"隐藏"样式的网页，bind mount 盖上，重启 pillow。执行后截图里 goodreads 按钮还在。用 `xwininfo` 看窗口才发现顶栏窗口归 `KIWI:CVM`（Java），不归 pillow。该脚本留在 `archive/ui-tweaks.sh`，**对 5.13.6 无效**。教训：改之前先核对屏幕上的东西到底是谁画的。
2. **凭印象说错一次**：先告诉机主"可以让顶栏网页直接执行一小段脚本"。读了系统代码才知道那个接口（pillow 的 `interrogatePillow`）只是测试查询用的，不能执行脚本。已更正。
3. **"点了去哪"找了五处才对**（11-27 01:15-01:52，步骤 578，由"我自己模拟点按"测出来）。只改中文资源表不行；加 `ChromeBarController` 不行；再加基础表 `ChromeResources` 还不行；离线把所有"既带应用名、又会发起切换"的类列出来，才找到 `GoodreadsWidgetController$1`。商店按钮同理又找了三次：`kafui` 的 `ComponentResources`（不是）、`SwitchAppAction` 自己的常量（不是，那只用来记一条统计）、最后是 `StoreWidgetController$1`。
4. **目标带路径被转义**：见第 3 节。
5. **命令型应用立刻退出会弹错**：脚本马上退出时系统弹"应用程序出错：无法启动选定的应用程序"（alert id `appmgrAppFailedFatal`）。让脚本多活 6-7 秒再退出就没有提示。
6. **第一版 reapply 半途而废**：框架开着包的时候卸不掉（见第 4 节）。界面没受影响，只是没换成。
7. **在书里点按钮是另一套代码**（步骤 587）：第一版只改了主页用的 `kaf.jar`，进到书里点按钮又跳回 goodreads / 商店。多做了第四个包 `Reader-utils.jar`。同一天顺手把 `btn-sync.sh` 改成不再切界面：原来固定请系统切回主页，在书里点"同步"会被带出书。
8. **"不要用后退回到原处"**：试过让按钮脚本"回到原来的界面"。`appmgrd backward` 等于系统后退键，从书里触发退到主页，从主页触发反而进了上一本书；明确启动阅读器不带路径会报"内容无法打开"。结论：命令型应用启动后前台根本不变，**什么都不切最好**。
9. **从按钮进 KOReader，退出后一片白**（步骤 579）：KOReader 退出时把屏幕清成白的，而系统记的"上一个应用"是早已退出的按钮脚本，没有通知主页重画。办法：启动前先切回主页；另起看守，等脚本启动器退出后，如果停在主页就切到设置页再切回来，逼主页重画。机主确认"成功了"。
10. **界面框架被我重启了约 9 次**（一晚上，每次约一分半），每次都起来了，系统日志里没有类加载错误。
11. **重启框架会引出"字体更新"**（步骤 590/591，只读调查）：11-27 机主看到"突然更新字体然后纯白"。查明是系统的内容包服务把亚马逊签名的中文字体包（zh-Hans.bin，37.7 MB）重新验签、安装，期间显示"字体更新"画面；装的是同一个版本（指纹相同，20181023），不是在"把我的改动改回去"。但确实是我重启框架引出来的：昨晚 01:08 的重启测试加上之后三次重新换按钮，四个界面进程四次都判成"要更新"，白白下载了 4 x 37.7 MB。为什么判成"要更新"没查清（推测是强行结束界面进程导致某个设置没存盘，**没证实**）。更新结束后锁屏露出的是被我换成纯白的官方壁纸，所以机主看到"纯白"（见 [lockscreen.md](lockscreen.md)）。 后来（2026-11-28，步骤 641）两次整机重启和一次界面重启都**没有**触发字体包重装，所以"有时会重装"这件事仍然没有解释。
12. **开机自动换装悄悄失效了一天多，是重启测试抓到的**（2026-11-28，步骤 641）。第一次整机重启后，顶栏还是 goodreads / 商店，日志里一行相关的都没有。原因在 `ui-buttons.sh` 的 `register()`：它检查"`com.claude.` 开头、带 `command` 的应用正好 2 个"；步骤 622 给点书直开登记了第三个应用（`com.claude.open`）之后，这个检查永远不成立，脚本在写日志之前就退出了，而开机时它的输出又被丢到 `/dev/null`。运行中用 `reapply` 换按钮不走开机这条路，所以一直没暴露。这是我的错：加第三个应用时没有回头看谁在数应用个数；"四个包的重启测试"也从步骤 587 一直欠到这一天。修法：只数 `com.claude.sync` 和 `com.claude.koreader` 两项。修后手动 `apply` 成功；第二次重启确认开机这条路——小管家启动后 87 秒写下"顶栏按钮已换成 同步 / KOReader"，四个包都挂着，界面正常。

---

## 7. 主页整理（隐藏卡片）

**做什么**：从主页拿掉 Kindle 反馈卡片、"字典"集合卡片、《Kindle 用户指南》，以及 KOReader 启动脚本那张"书"（顶栏已经有按钮了）。

由一个幂等脚本 `device/covers/apply.sh` 完成，在三个时机被调用：小管家启动后 20 秒、每次同步完（在后台跑）、每次 KOReader 退出后。

| 要藏的东西 | 做法 | 为什么这样 |
| --- | --- | --- |
| Kindle 反馈 | `cc.db` 的 `Entries` 表里 `p_type='Entry:Item:Feedback'` 的 `p_isVisibleInHome` 改成 0 | 系统**每次启动界面都把它改回 1**（11-27 重启测试发现），所以开机后要补 |
| 字典 | `Entry:Item:ADC`（"全部"视图）、`Entry:Item:HDC`（"已下载"视图）两张集合卡片的 `p_isVisibleInHome` 改成 0 | 字典文件不动，查词照常 |
| 用户指南 | 本机文件连同 `.sdr` 挪到 `/mnt/us/claude/attic/`；它在"全部"视图里还有一张云端条目，按 `p_cdeKey='B010O0SM9G'` 且 `p_isArchived=1` 把 `p_isVisibleInHome` 改成 0 | 单改标志不够，挪走本机文件后它变成云端卡片 |
| KOReader 那张"书" | 把 `documents/KOReader.sh` 和它的 `.sdr` 挪到 `/mnt/us/claude/launchers/` | 改标志对普通条目试过不管用（见下）；挪文件，卡片自己消失 |

两个关键机制：

**让主页重新查询。** 主页只在书架**真的有增删**时才重新读列表。11-27 实测：光改数据库里的标志、切走再回主页、碰一下"我的剪贴"文件，都不够。所以改过标志后，往书架目录放一个临时小文件 `zz-claude-refresh.txt`，等 10 秒让系统登记，再删掉（共约 16 秒）。代价是主页上会闪过一张临时卡片约十秒。

**KOReader 卡片和"按钮是否生效"联动。** 顶栏按钮只活在内存里。所以：

```mermaid
flowchart TD
  H["开机钩子 emergency.sh<br/>先把 launchers 里的 KOReader.sh<br/>放回 documents"] --> A["小管家启动，30 秒后换顶栏按钮"]
  A --> Q{"kaf.jar 盖着<br/>且没有 show-koreader-card 文件吗"}
  Q -->|"是"| M["apply.sh 把启动脚本挪到 launchers<br/>卡片消失，按钮从新位置启动"]
  Q -->|"否"| K["留在 documents<br/>卡片是进 KOReader 的唯一入口"]
```

（这里的开机钩子是平时那一份：仓库里的 `device/core/emergency.sh`，装在设备的 `/mnt/us/emergency.sh`。）

这样"小管家起不来 / 按钮没换上"时，KOReader 卡片仍在，不会把机主锁在门外。`apply.sh` 还负责：把启动脚本第 4 行内嵌的图标（`# Icon: data:image/png;base64,…`）换成自画图标——因为每次启动 KOReader 都会用这一行重新生成 `KOReader.sh.sdr/icon.png`，光换 `icon.png` 不持久（11-27 用户发现"封面又被改了"）；换之前核对除第 4 行外逐字相同，原脚本备份在 `backup-step563/KOReader.sh.orig`。

### 弯路

- **"改标志对普通条目不管用"其实只是主页没重新查询**（步骤 588 -> 589）：KOReader 那张卡片当时改标志、切页、碰文件都没消失，就改成了挪文件；一天后隐藏用户指南云端条目时才发现真正的原因，改标志其实一直在生效。挪文件的办法已上线并验证，没再改回。
- **`Entries` 表的行删不了**：这台机器的 `sqlite3` 命令行缺 icu 排序组件，`DELETE` 报 `no such collation sequence: icu`。`UPDATE` 不带排序字段的列可以，所以全程只改标志。
- **字典卡片换不了封面**：它是系统自己画的"虚拟合集"卡片，不看 `p_thumbnail`；`home.jar` 里有它自己的显示代码（`HDCDisplayController` / `ADCDisplayController`），素材包里也没有它的图。想换只能改主页的 Java 程序，改坏了主页起不来，所以放弃，改成隐藏。
- 往 `sync.sh` 里加"同步完跑一遍 `apply.sh`"时，第一次加在了脚本最后的 `exit 0` 后面（永远执行不到），部署前自己看输出才发现。
- 改 `apply.sh` 时删掉字典那一行，连带删掉了那条命令的收尾，脚本成了语法错误；在 Kindle 上跑直接报错退出、没造成影响。此后规矩：改脚本后先 `sh -n` 再上设备。

### 开关（放了之后跑一遍 `sh /mnt/us/claude/covers/apply.sh`）

- `show-koreader-card`：KOReader 卡片一直显示
- `show-dictionary-card`：字典卡片放回主页
- `show-user-guide`：用户指南放回主页

---

## 8. 没验证的

- **带四个包的开机自动换装**：现在测过了。三个包时过了真实重启测试（11-27 01:08）；四个包在 2026-11-28 重启了两次——第一次发现它悄悄没做（第 6 节第 12 条），修好后第二次通过。只在这一台上、这一次。
- 系统里其他会跳去 Goodreads / 商店的入口（例如书末推荐）现在会变成同步 / KOReader，没有逐个试。
- "⋮"菜单里的 Goodreads、Amazon Kids、商店三项没动。
- 重启后"开机钩子放回卡片 -> 按钮换上 -> 再挪走"这一整轮：11-28 两次重启后隐藏的卡片都自己藏好了，中间每一步没有逐个看；`kpm` 升级 KOReader 后会不会在书架目录里重新放一份启动脚本；和亚马逊同步后用户指南会不会被重新下载。
- "第二个要隐藏的是用户指南"是从一条有识别错误的语音（"字典和字典"）推断的，记录里没有机主的明确确认。

## 9. 测试

- `tests/test_topbar.sh`：顶栏小东西（K 徽标、月亮按钮）起停逻辑的模拟测试，用 perl 写的 luajit 替身。它以前偶尔会失败一项（日志里记的是四次里一次；测试文件开头写的是 25 次里 1 次），原因在替身的时序，不在 `topbar.sh`，替身已改；2026-11-28 整理仓库时重跑了一遍，10 项全过。
- 换装本身（`ui-buttons.sh`）没有离线测试，只能在真机上跑，所以每一步都带了"失败自动回到原样"。
- 真机测试靠模拟点按（`device/core/tap.sh`），规矩见 [reading-time.md](reading-time.md) 的"我自己的调试怎么不算进阅读时间"一节。

## 10. 相关文件

`device/ui/build_ui.py`、`device/ui/ui-buttons.sh`、`device/ui/btn-sync.sh`、`device/ui/btn-koreader.sh`、`device/ui/ko-launch.sh`、`device/ui/ko-after.sh`、`device/ui/orig.md5`、`device/ui/new.md5`、`device/covers/apply.sh`、`device/core/emergency.sh`、`assets/system-ui-fw5.13.6/`、`archive/ui-tweaks.sh`（无效，留作记录）。

## 相关文档

- [wifi-and-remote.md](wifi-and-remote.md)：点了"同步"之后 `manual_sync` 做什么，Wi-Fi 什么时候开、什么时候关。
- [topbar-overlays.md](topbar-overlays.md)：顶栏上的 K 徽标和月亮按钮，是叠在顶栏窗口里的子窗口。
- [direct-open.md](direct-open.md)：K 按钮变成"阅读模式切换"之后，点书怎么直接进 KOReader。
- [covers.md](covers.md)：`covers/apply.sh` 的另一半工作，给主页条目登记自画封面。
- [backup-and-rescue.md](backup-and-rescue.md)：开机钩子、换装失败的自动回退在整套后路里的位置。
- [../file-map.md](../file-map.md)：这里提到的每个文件装在设备的哪里。
