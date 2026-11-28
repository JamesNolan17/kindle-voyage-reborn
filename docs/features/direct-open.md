# 点书直开：在原生书架上点一本书，直接进 KOReader

在原生主页点一本 AZW3，屏幕上不再出现"原生阅读器闪一下 → KOReader 没排好的书架页 → 横幅"，而是白屏几秒 → 直接是书页。
做法是：把"谁来打开 AZW3"这件事在系统的应用登记表里改给我们自己的一个小应用，原生阅读器全程不启动。

这个功能是整个"原生 + KOReader 共存"里最绕的一块，因为 Kindle 的应用管理器对"怎么启动一个程序、怎么把书的路径交给它"有一套自己的规矩，
而这些规矩没有任何文档，是在真机上一条条试出来的。下面按"先有问题、再有开关、再有机制、再有保险"的顺序写。

两个紧挨着的话题另有文档：KOReader 退出后留在后台、再进来更快，见 [resident-koreader.md](resident-koreader.md)；进来之后阅读位置怎么接上，见 [reader-sync.md](reader-sync.md)。

![原生主页顶栏：K 按钮和月亮按钮](../../assets/images/topbar-home-moon-k.jpg)

*原生主页顶栏。"KOReader"那一格就是阅读模式开关；最右边的月亮是夜间模式（见 [night-mode.md](night-mode.md)）。*

## 1. 出发点：原来的路有多"丑"

最早的"KOReader 模式"（步骤 612）是这样工作的：用户在原生书架上点书 → **原生阅读器照常把书打开** → 一个常驻看守发现了（每秒看一次前台应用）→ 把前台切回主页 →
经"脚本启动器"起 KOReader → KOReader 先画自己的书架页 → 书架页就绪后插件再去"打开那本书"，弹一条"正在打开文件"横幅 → 书页。

机主（2026-11-28 12:58 的语音）的原话大意：点开之后它会先跳到官方阅读器，再闪进一个没加载好的丑主页，然后才闪一个 banner 说正在打开。
"即使总的时间没法缩短，我还是希望它不显示这些乱七八糟的"，并且问"阻止原生阅读器打开会不会更快一点，毕竟原生阅读器也占内存"。

先量（步骤 622 的 `timeline.sh`：点测试书封面后每 0.12 秒看一次进程，画面一变就存图，配合系统日志和 KOReader 日志对时间）：

| 路径 | 点封面 → 书页画出来 | 中间看到的画面 |
| --- | --- | --- |
| 老路（解包缓存已有） | **17.3 秒** | 主页 → 原生书页 → 主页 → 白 → 书架页 → 横幅 → 书页 |
| 只加 KOReader 补丁（不画书架页、不显示横幅） | 13.5 秒 | 书架页和横幅没了，其余不变 |
| 直接开（本文的主角） | **7.6–7.9 秒**（原型阶段三次计时是 10.5、7.6、7.9 秒，正式版 7.8 秒） | 主页 → 白 → 书页 |

（第一次量老路是 26 秒，那次包含测试书第一次解包，不作数。另外，计时器第一版每圈去问"前台应用是谁"，切换应用时那个查询自己卡了 11 秒，把中间的画面全漏了；改成看进程之后才对。）

剩下的这七八秒怎么分：三次计时的进程记录里，点封面后 2.4–3.6 秒 KOReader 进程才出现，之后到书页画出来还要 4.2–5.2 秒（KOReader 自己启动、载入插件、排版；步骤 624 的记录写的是"约 5 秒"）。
这是冷启动；让它更快要靠"常驻后台"，见 [resident-koreader.md](resident-koreader.md)（同一本书从后台回来 1.9 秒）。

下面两张是同一本测试书、不同路径的"画面时间线"（每格是画面发生变化的一个时刻，不是等间隔）。左边的老路能看到中间的"正在打开文件"横幅；右边的直开没有。

![老路的画面序列](../../assets/images/koreader-direct-open-old-path.jpg)

*老路：书架页的残影 → 白 → "正在打开文件"横幅 → 书页。*

![直开的画面序列](../../assets/images/koreader-direct-open-new-path.jpg)

*直开：白 → 白 → 白 → 书页。*

## 2. 阅读模式：K 按钮和 `reader-mode`

不是所有人、所有时候都想用 KOReader，所以"点书用谁来开"是一个**模式**，由顶栏上的 K 按钮切换（顶栏按钮本身怎么做出来的，见 [system-ui-buttons.md](system-ui-buttons.md)，这里只讲模式）：

- 状态文件 `/mnt/us/claude/reader-mode`：内容 `koreader` 或 `native`，没有这个文件就是 native。
- 总开关 `/mnt/us/claude/mode-toggle-on`：没有它，K 按钮退回最初的行为——直接进 KOReader 书架，看守不动手。
- 原生模式：点书用原生阅读器。KOReader 模式：点书用 KOReader。
- 正开着一本书时切到 KOReader 模式：这本书立刻换进 KOReader 接着看（位置听原生的，见 reader-sync.md 的"来由"）。

```mermaid
stateDiagram-v2
    native: 原生模式（AZW3 交给 com.lab126.booklet.reader）
    koreader: KOReader 模式（AZW3 交给 com.claude.open）
    [*] --> native
    native --> koreader: 点顶栏 K
    koreader --> native: 点顶栏 K，或 KOReader 工具栏里的 K
    koreader --> native: 保险，KOReader 45 秒没起来时看守自动改回
```

（"AZW3 交给谁"指应用登记表里 AZW3 的默认打开方式，见第 3 节；点顶栏 K 之后真正动手的是 `mode-toggle.sh`。）

### 2.1 按钮自己什么都做不了：只留记号

K 按钮脚本 `device/ui/btn-koreader.sh` 只做三件事：没有总开关 `mode-toggle-on` 就照旧直接进 KOReader 书架（`ko-launch.sh`）；有，就 `touch /tmp/claude-k-now`，再睡 6 秒（立刻退出的话系统会弹"应用程序出错"），结束。
真正的切换由 **root 身份的常驻看守** `device/ui/mode-watch.sh` 在 1 秒内接手，调 `device/ui/mode-toggle.sh`：翻转 `reader-mode`、调 `state-sync.sh`（把"跟着状态走"的三样东西摆好：谁来开 AZW3、屏幕反色标志、顶栏徽标和月亮）、画提示条。

为什么这么绕？因为系统是以**普通用户**身份启动顶栏按钮脚本的：它写不了 `/dev/fb0`（只有 root 和 video 组能写），所以画不出提示条；它也读不了别的进程打开的文件，没法判断"现在开着哪本书"。

> **我犯的错（步骤 612、615、616）**：步骤 612、615 我一直以 root 身份直接跑切换脚本来测，**从来没有真的去点那个按钮**。结果机主点 K "没有任何提示"——模式其实切了，只是提示条画不出来；在书架上点 K 之后再点书仍进 KOReader，他以为没切成功。
> 步骤 616 才改成"按钮只留记号，root 看守接手"，并用真实点击（点顶栏 K 的坐标）重测。教训：**测"系统以别的身份启动的东西"，必须真的从那条路触发，以 root 直接跑测不出来。**
> 同一步还发现提示条画出来两三秒内会被系统的重画擦掉（主页刚回来、进屏保等），所以 `toast.sh` 加了 `keep "话" 秒数`：显示期间每半秒看一眼，被盖掉就重画。

### 2.2 "现在开着哪本书"怎么知道

KOReader 模式下，如果原生阅读器已经把某本 AZW3 打开了（比如从别的入口开的），看守要能找出是哪本。`mode-watch.sh current-book` 的做法：
原生阅读器排 AZW3 用的是一个单独的进程 `webreader`，书开着时它拿着那本书的文件，回主页就放手——遍历 `/proc/<pid>/fd/*`，`readlink` 出指向 `/mnt/us/documents/*.azw3` 的那个路径。

> **走过的弯路（步骤 612）**：最初看的是系统界面进程 `cvm` 拿着的文件。真机上不行：`cvm` 会一直拿着以前开过的书。而且 `ls` 把中文文件名显示成问号，必须用 `readlink`。

## 3. Kindle 怎么决定"谁来开这个文件"

应用登记表 `/var/local/appreg.db`（SQLite）里有张 `associations` 表。AZW3 的内容类型是 `MT:application/x-mobi8-ebook`。
系统开书时找 `interface='application'` 且 `defaultAssoc='true'` 的那一行，得到应用名，然后请应用管理器 `appmgrd` 启动 `app://<应用名>/<书的路径>?ref=…`。

关键事实（步骤 622 真机验证）：**应用管理器每次开书现查这张表，改了立刻生效，不用重启界面。** 所以"谁来开 AZW3"可以像开关一样随模式切换。

`device/ui/open-assoc.sh` 负责这个开关（root 运行，幂等，事务写）：

| 命令 | 作用 |
| --- | --- |
| `sync` | KOReader 模式（总开关在、`reader-mode` 是 koreader、没有 `no-open-app`）→ 交给接管程序；其余情况 → 原样摆回原生阅读器。已经对了就什么都不写 |
| `native` | 无条件摆回出厂样子 |
| `status` | 打印现在是谁 |
| `remove` | 摆回原生，把接管程序的登记删干净，并删掉系统分区里的本体 `/var/local/claude/open-app.lua` |

它只动 `application` 这一种用途的 AZW3 这一类；别的格式（azw、mobi、pdf、txt、kfx）、别的用途（详情页、下载）一律不碰。
接管程序登记时写入 10 条属性（`command`、`extend-start`、`unloadPolicy=unloadOnPause`、四个 `max*Time=60`、`default-chrome-style=NH`、`supportedOrientation=U`、`searchbar-mode=transient`），
并插一条 `contentId='none'`、`defaultAssoc='false'` 的关联，让它有个合法的身份。`registered()` 要求属性正好 10 条、`command` 的值对、`handlerIds` 里有它那一行，才算登记好。系统没有 `/usr/bin/lua` 或消息库、或者登记没成，`sync` 就保持由原生阅读器来开。

谁来调 `open-assoc.sh sync`：看守启动时和它放弃启动 KOReader 时、`mode-toggle.sh`（点 K）、`ko-after.sh`（在 KOReader 里点 K 会改模式）、开机流程 `device/covers/apply.sh`——它们都经 `device/ui/state-sync.sh` 这一个入口。

## 4. 为什么不能用一个普通脚本接：接管程序 `open-app.lua`

先试的是"借现有的同步按钮的登记试试"：应用管理器启动"只有一条命令"的应用时，**不给任何参数、不给环境变量**。
书的路径只通过一套消息协议交给"会按规矩说话"的应用。所以普通脚本接不了这个活。

好消息是：系统自带 Lua 5.1（`/usr/bin/lua`）和消息库 `liblipclua`（`/usr/lib/lua/liblipclua.so`，窗口管理器自己就在用它），**不用交叉编译任何东西**。
`device/ui/open-app.lua`（104 行，登记名 `com.claude.open`）就是这样一个小应用。

### 4.1 它按什么规矩说话

应用管理器通过四个字符串属性给它下指令：`load`、`go`、`pause`、`unload`。值形如：

```
113:app://com.claude.open/mnt/us/documents/书.azw3?ref=…
```

前面的数字是指令编号。每条指令要回一句"收到"，往应用管理器的 `loadresult` / `goresult` / `pauseresult` / `unloadresult` 写 `<编号>:0:`（代码里的 `reply()`）。
启动后先往 `runresult` 写 `0:com.claude.open`。KOReader 退出、系统切回主页时它收到 `unload`，回话、关闭 lipc 句柄、退出。

几个试出来的细节：

- `lipc.run_event_loop()` **不带参数会立刻返回**；要写成 `run_event_loop(1)` 套一个 `while true`（每一圈顺便检查"请求有没有被取走"）。
- 注册的属性对象必须留着引用（`keep` 表），否则会被垃圾回收，指令就收不到了。
- 日志只留最近的：`/tmp/claude-open.log` 超过 20 KB 就清空重记。

### 4.2 它是普通权限，所以只写一个请求文件

应用管理器以 `framework` 用户启动它，它不能（也不该）直接启动 KOReader、碰屏幕。它在 `go` 回调里：

1. 从地址里取出路径（百分号解码），判断"该不该交给 KOReader"（见 4.3）；
2. 把一行 `时间<TAB>路径<TAB>来由` 写进 `/tmp/claude-open-req`（先写 `.tmp` 再 `rename`）。来由取地址里的 `?why=native|redirect`，没有就是 `direct`；
3. 记下 4 秒的截止时间，等看守取走。

### 4.3 保险：书必须打得开

"点书没反应"是最坏的结果，所以接管程序遇到下面**任何一条**不满足，就立刻请应用管理器改用原生阅读器打开同一个地址（显式写 `app://com.lab126.booklet.reader/…`，不查登记表）：

- 总开关 `mode-toggle-on` 在，而且 `reader-mode` 是 `koreader`；
- 路径是 `.azw3`，文件存在；
- 看守进程活着（`/tmp/claude-mode-watch.pid` 里的进程在 `/proc` 里）；
- 请求写出去后 4 秒内被取走。没取走就自己撤回请求——**`os.remove` 成功才算数**：删不掉说明看守正好在这一刻取走了，那就不要两边都开。

接管程序之外还有三道：

- 接管程序本体装在系统分区 `/var/local/claude/open-app.lua`（`open-assoc.sh` 从 `/mnt/us/claude/open-app.lua` 拷过去）。就算 `/mnt/us/claude` 整个没了，它还在，并且会因为"总开关不在"而走原生。
- 看守认领了请求、却发现模式恰好在这一刻变了（或者总开关被拿掉了）：书还在的话，它自己请原生阅读器打开这本书（`mode-watch.sh` 主循环里认领之后的那个分支）。
- 看守那边：KOReader 45 秒没起来 → 模式改回 native、登记表摆回原样、切回主页、弹提示（`give_up()`）。

KOReader 里面还有两处"退一步"：补丁登记不上 AZW3 引擎就不动，照常从书架页启动，由 kindlesync 走老路打开（5.2 节）；后台藏着的那个 KOReader 叫不回来就杀掉、改成冷启动（[resident-koreader.md](resident-koreader.md)）。这两处退回的是"慢一点的 KOReader"，不是原生阅读器。

设计原则：**宁可多绕一下，不能出现点书没反应。**

## 5. 完整流程：从手指到第一页

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant H as 原生主页
    participant AM as appmgrd 应用管理器
    participant OA as open-app.lua（普通权限）
    participant W as mode-watch.sh（root 看守）
    participant KL as ko-launch.sh direct
    participant KO as KOReader（补丁 + kindlesync）
    U->>H: 点封面
    H->>AM: 开这本 AZW3
    AM->>AM: 现查 appreg.db：MT:application/x-mobi8-ebook → com.claude.open
    AM->>OA: 启动 /usr/bin/lua open-app.lua，写 load / go
    OA->>OA: 检查：模式、是 .azw3 且文件在、看守活着
    OA->>W: 写 /tmp/claude-open-req（时间 路径 来由）
    W->>W: 0.2 秒内 mv 认领（改名成功才算数）
    alt 后台有藏着的 KOReader
        W->>KO: ko-resident.sh show（见 resident-koreader.md）
    else 冷启动
        W->>KL: ko-launch.sh 书 direct 来由
        KL->>KL: 写 /tmp/kindlesync-open，root 直接 sh -l KOReader.sh
        KL->>KO: 启动
        KO->>KO: 补丁读请求：登记 AZW3 引擎、顶替 lastfile / start_with、横幅不可见
        KO->>U: 第一幅画面就是书页
        KO->>KO: kindlesync 对位原生进度（reader-sync.md）
    end
    Note over OA,W: 4 秒没人认领 → OA 自己撤回请求，改请原生阅读器开这本书
    KO-->>AM: 退出时启动脚本请系统切回主页
    AM->>OA: unload → 它回话并退出
```

### 5.1 `ko-launch.sh direct`：不切主页、不经脚本启动器

老路要先切回主页（让"上一个应用"是主页，退出时系统才会让主页恢复重画——这是步骤 579 的白屏教训），再请"脚本启动器"去运行 KOReader 的启动脚本。
直开时前台已经是接管程序（一个**没有画面的应用**），所以：

- 不先切回主页；
- 不经脚本启动器（它把文件当脚本执行，让它接 AZW3 很危险——这是备选方案里被否掉的一条），看守直接以 root 运行 `sh -l /mnt/us/claude/launchers/KOReader.sh`（和脚本启动器内部执行的是同一条命令；主页上 KOReader 卡片没隐藏时脚本在 `documents/` 里，代码会按存在与否选）；
- "KOReader 退出之后"的小看守改成盯进程：等 `reader.lua` 进程消失、再等 `/var/tmp/koreader.sh`（启动脚本运行期间的副本）消失（最多 20 秒）才调 `ko-after.sh`。启动脚本退出时自己会请系统切回主页，接管程序随之收到 `unload`。

压感翻页键的小看守（每 10 秒把三个 `fsrkeypad*Enable` 属性拨回 1，见 [kindleui.md](kindleui.md)）也在 `ko-launch.sh` 里一起起。

### 5.2 KOReader 这边：用户补丁 `koreader/patches/2-kindle-direct-open.lua`

KOReader 支持"用户补丁"：`koreader/patches/` 下的 Lua 文件，文件名以 `2-` 开头表示"界面就绪后、显示任何东西之前"执行（补丁在 `pcall` 里跑，出错 KOReader 记一笔日志并照常从书架页启动）。

补丁读 `/tmp/kindlesync-open`（`时间<TAB>来由<TAB>路径`），请求超过 120 秒、书不存在就什么都不做，然后：

1. **提前登记 AZW3 引擎**。AZW3 的阅读引擎是第三方插件 `azwreader` 注册的，平时要等书架页或阅读页建起来才登记。补丁自己调 `PluginLoader:loadPlugins()`，对 `azwreader` 调一次 `init`。登记不上就退回书架页（留给 kindlesync 走老路）。
2. **把来由交给 kindlesync**：写进 `package.loaded["kindlesync.pending"][路径]`（放模块表里是因为 KOReader 从书架切到阅读页时会重新执行插件的 `main.lua`，局部变量会丢），然后删掉请求文件。
3. **顶替两项设置，各一次**：启动流程要读 `lastfile` 和 `start_with` 来决定先显示什么。补丁重写 `G_reader_settings.readSetting`，让 `lastfile` 返回请求的书、`start_with` 返回 `"last"`，各只生效一次，然后恢复。**只在内存里，不改任何保存的设置**（设置文件里 `start_with` 一直是 `filemanager`）。
4. **横幅不可见**：包一层 `ReaderUI.showReaderCoroutine`，对这本书调原函数时把 `seamless` 参数设成 `true`（横幅不可见），并把 `doShowReader` 的最后一个参数设成 `false`（第一幅画面做一次完整刷新，不留上一幅的残影）。
5. 十秒后无论如何把顶替都撤掉（万一启动流程没走到开书那一步，比如先弹了别的确认框），不留尾巴。

补丁里还留了一个调试开关：有 `/tmp/claude-ko-timing` 时，把每个插件载入花的时间和几个关键时刻记进日志（"启动慢在哪"就是这么查的）。平时不记。

来由 `direct` 在 kindlesync 里按"平常从 KOReader 书架打开"处理：原生没碰过这本书，它记的时间可信。

### 5.3 其他进法也走同一条路

主页点书、在原生书里点 K、老路（原生先开了、看守发现再换）三种进法，在步骤 624 之后**全部**经接管程序（后两种在地址后面带 `?why=native` / `?why=redirect`，由看守 / `mode-toggle.sh` 发 `lipc-set-prop com.lab126.appmgrd start "app://com.claude.open<路径>?why=…"`）。
理由有两个：前台总是那个没有画面的应用，KOReader 才能安全地画在上面；也都能用上后台藏着的那一个 KOReader。
脚本启动器那条老路只在接管程序被停用（`no-open-app`、或 `/var/local/claude/open-app.lua` 不在）时才走。

## 6. 开关、回退

| 想做什么 | 怎么做 |
| --- | --- |
| 停用直开（回到老路：原生先开、看守再换） | `touch /mnt/us/claude/no-open-app && sh /mnt/us/claude/open-assoc.sh sync` |
| 彻底删掉登记 | `sh /mnt/us/claude/open-assoc.sh remove` |
| 只去掉"不画书架页、不显示横幅" | 删掉或改名 `koreader/patches/2-kindle-direct-open.lua`，下次启动 KOReader 生效 |
| 整个阅读模式关掉 | 删 `mode-toggle-on`：K 按钮立刻恢复成"直接进 KOReader 书架"，看守不再动手 |
| 手动换模式 | 直接改 `reader-mode` 文件，再跑 `state-sync.sh` |

改之前的 `appreg.db` 等文件备份在设备的 `backup-step622/`（步骤 622 的记录）。

## 7. 试过但没走通 / 没选的路

- **改 `.azw3` 的默认打开方式去指向"脚本启动器"**：它会把书当脚本执行，危险，没选。
- **改主页的 Java 程序**：工程太大，没选。
- **杀掉原生的排版进程 `webreader` 来阻止它**：会弹错，没选。
- **给启动脚本加参数直接带文件名**：启动链（脚本启动器 → kpm → `koreader.sh`）不好传参，而且 AZW3 引擎是插件登记的，直接带文件名启动时还没登记。所以改成补丁。
- **借"同步按钮"那种普通命令应用来接路径**：拿不到参数，见第 4 节开头。
- **画一个封面过渡图盖住白屏**：想过。系统在切换应用时会把屏幕刷白两次，过渡图要么被盖掉，要么得抢在窗口管理器前面把它停住。**没试**。所以"白屏几秒"目前还在。
- **直接开的测试过程中，我把自己搅进了坏状态（步骤 622）**：故意停掉看守再点书，接管程序 1 秒内改请原生阅读器（日志"看守没在跑"，保险按设计工作）。
  但随后小管家的例行同步把看守重新拉起来，它看到原生开着书又把书换进了 KOReader——系统自己恢复了；**而我的测试脚本这时还照常请系统切回主页，把自己搅成了"KOReader 开着、系统却以为前台是主页"的状态**，正常退出 KOReader 后才恢复。
  教训：**KOReader 起来的过程中不要再发切换应用的命令**（这条也是"强行回主页"这类做法不可行的原因）。
- **直开后锁屏测试第一次锁不了屏**：防屏保开着时模拟电源键不生效，要先停防屏保（测试方法的问题，不是功能的问题）。

## 8. 实测过什么（步骤 622、624，测试书，全程调试冻结开着）

- 直开 7.8 秒，原生排版进程 `webreader` 没有为这次点击启动。
- 退出回主页正常；主页点 K → 原生模式、登记表回出厂样子、点书由原生阅读器打开，没有被换走。
- 在原生书里点 K → 书被带进 KOReader、模式 koreader、登记表指向接管程序；在 KOReader 里点 K → 回原生阅读器接着看、登记表回原样。
- 故意停掉看守再点书 → 接管程序 1 秒内改请原生（见上）。
- 直开进去后模拟电源键锁屏 → 锁屏图正常 → 唤醒 → 书页回来、翻页键可用，接管程序没收到多余指令。
- 保险机制：把 KOReader 的启动脚本临时挪开，模式 45 秒后改回 native（步骤 612 测过）。第一次测这个时**屏幕停在一片白上**（前台停在脚本启动器上），改成"先切回主页、等它画出来、再提示"后重测通过；提示条仍会被随后的主页重画盖掉，这一点没再改。

## 9. 没验证 / 已知不足

- **整机重启后的表现：2026-11-28 实测过**（步骤 641，重启了两次）。接管程序在登记表里的登记还在，看守 `mode-watch.sh` 自己起来；切到 KOReader 模式后让接管程序打开一本测试书，约 2 秒后 KOReader 进程出现、截图是书页，夜间波形表开着时屏幕标志保持 1（没有反两次）；从工具栏点"主页"，KOReader 照常藏到后台（31 MB）。这一轮是模拟点击、测试书、调试冻结开着做的，做完清理了；机主自己手指点的情况没有记录。
- 加载那几秒屏幕是白的（见第 7 节）。
- **KOReader 启动失败的保险只读了代码**（`give_up()`），没有真的让它失败去测第二遍；步骤 612 的"挪走启动脚本"测的是老路上的同一段逻辑。
- 主页上的"最近"排序和进度角标：原生阅读器不再过手之后，在 KOReader 里读过的书**不更新**（步骤 624 亲眼看到：书在 KOReader 里开过，仍排第三）。
- 用户自己手指点的效果、夜间模式下那一下白屏的观感：没有记录。
- 耗电：KOReader 模式下看守每秒查一次前台应用（老路保底用；代码里没有对屏幕状态的判断），没量过。
- 一个相关的隐患（步骤 614 观察到一次，原因是推断，没有完全证实）：原生阅读器每开一次书，界面进程里会起一个线程去问亚马逊的身份服务。Wi-Fi 被连续保持几个小时、又在原生里反复开书做测试之后，五十来个线程卡在同一把锁上，线程池耗尽，看门狗把界面进程重启了（开机画面约 25 秒后自己恢复）。
  老路下每点一次书原生都要过一下手，所以更容易触发；**直开不启动原生阅读器，理论上应当减轻这个问题，但没有专门验证**。
- 只在这一台机器（Voyage，固件 5.13.6）上跑过；`appreg.db` 的表结构、`liblipclua` 的行为在别的固件上没验证过。

## 10. 相关文件

| 文件 | 作用 |
| --- | --- |
| `device/ui/open-app.lua` | 接管程序（装到设备 `/var/local/claude/open-app.lua`） |
| `device/ui/open-assoc.sh` | 改应用登记表：谁来开 AZW3 |
| `device/ui/mode-watch.sh` | root 常驻看守：认领请求、守 KOReader、保险 |
| `device/ui/mode-toggle.sh`、`device/ui/btn-koreader.sh` | K 按钮：记号 + 切换 |
| `device/ui/ko-launch.sh`、`device/ui/ko-after.sh` | 启动 KOReader / 退出之后的收尾 |
| `device/ui/state-sync.sh` | 把"跟着状态走"的东西一次摆好（幂等） |
| `koreader/patches/2-kindle-direct-open.lua` | KOReader 用户补丁 |

## 相关文档

- [resident-koreader.md](resident-koreader.md)：建在直开之上——KOReader 退到主页时冻结在后台，再点书 1.9 秒回来。
- [reader-sync.md](reader-sync.md)：进了 KOReader 之后阅读位置听谁的（"来由"的三种取值在那边怎么用）。
- [system-ui-buttons.md](system-ui-buttons.md)：顶栏上的 K 按钮本身是怎么换上去、怎么登记的。
- [topbar-overlays.md](topbar-overlays.md)：K 徽标怎么随阅读模式变（叠在顶栏上的子窗口）。
- [kindleui.md](kindleui.md)：KOReader 里仿原生的工具栏，上面的 K 就是"换回原生接着看"；压感翻页键的看守也在那里讲。
- [porting.md](../porting.md)：别的机型 / 固件上这一套能照搬多少（依赖 `appreg.db` 的结构和 `liblipclua`）。
