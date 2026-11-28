# KOReader 留在后台：退到主页再进来，快

KOReader 退出是整个进程结束，下次进来要冷启动（约 8 秒）；而原生阅读器退到主页后进程和书都还在内存里，所以"打开同一本书第二次很快"。
这个功能让 KOReader 也一样：点"主页 / 后退 / K"时它不退出，只是被**冻结**（`SIGSTOP`）留在内存里，再点书时解冻。

实测（步骤 624，Voyage）：冻结着占 31–37 MB 内存（当时的几次记录；同一天稍后设备日志里记到过 41–48 MB，见第 8 节）、不占 CPU；点主页到主页画出来约 2 秒；
**同一本书从后台回来 1.9 秒，换一本书 4.7 秒**，冷启动约 8 秒。

这个功能建立在"点书直开"之上（[direct-open.md](direct-open.md)），回来之后的位置接续见 [reader-sync.md](reader-sync.md)。

![从后台回来：同一本书](../../assets/images/koreader-resident-return-same-book.jpg)

*步骤 624 的实测截图：从后台回来后，页面和藏起来之前一致（位置 #2002）。*

## 1. 要解决的问题和设计选择

用户（2026-11-28 13:5x）："KOReader 每次退出到主页 / 从主页再切进去会慢，似乎原生会 cache，打开同一本书第二次很快。"

选项和选择（步骤 624 当场的取舍）：

- 让 KOReader 彻底不退出、一直显示：不行，原生界面要用屏幕和触摸。
- **冻结进程，让原生界面照常回来（选了这个）**：代价是占内存（这台机器共 512 MB），要实测；实现复杂，要处理锁屏、换书、原生改了进度、书被同步换了文件等情况。
- 默认方案里的保险：任何一步不对就回到现在的冷启动；藏太久自动彻底退出把内存还回去。

先做了**可行性实验**（冻结运行中的 KOReader，照它启动脚本退出那一段恢复原生界面 → 主页和设置页正常，KOReader 只占 37 MB；再照启动那一段让出界面、解冻 → 能接着翻页）。
这个实验有一个漏洞，见第 4 节。

## 2. 生命周期

```mermaid
stateDiagram-v2
    KoNone: 没有 KOReader 进程
    KoFront: KOReader 在前台
    KoHidden: 藏在后台（冻结）
    [*] --> KoNone
    KoNone --> KoFront: 点书，冷启动约 8 秒
    KoFront --> KoHidden: 点主页、后退或 K，约 2 秒
    KoHidden --> KoFront: 点书，同一本 1.9 秒，换书 4.7 秒
    KoHidden --> KoNone: 藏满 ko-resident-secs（默认 1800 秒）
    KoHidden --> KoNone: 刚插上电源
    KoHidden --> KoNone: 记号在但进程不对，或解冻后 6 秒没回话
    KoFront --> KoNone: KOReader 自己菜单里的退出（仍是真的退出）
```

（冷启动走 `ko-launch.sh … direct`；藏起来是 `Bg.hide` + `ko-resident.sh hide`；叫回来是 `ko-resident.sh show`；后三条"藏在后台 → 没有"都是 `ko-resident.sh kill`。）

总开关：`/mnt/us/claude/ko-resident-on`（步骤 624 结束时是开着的）。没有它就不藏，KOReader 照老办法真的退出。藏多久：`ko-resident-secs`（秒，默认 1800）。

涉及的文件：

| 文件 | 角色 |
| --- | --- |
| `koreader/kindleui.koplugin/kindleui_bg.lua` | KOReader 这一侧：藏起来 / 回来时要做的事 |
| `device/ui/ko-resident.sh` | 设备 root 这一侧：`hide` / `show` / `kill` / `status` / `pid` / `hidden`（最后一个只用返回值回答"现在有没有一个藏着的"） |
| `device/ui/mode-watch.sh` | 看守：0.3 秒看一次"藏起来"的请求；开书时决定叫回来还是冷启动；回收 |
| `device/ui/ko-after.sh` | 藏起来之后的收尾（参数 `hidden`：不用逼主页重画） |

通信全靠 `/tmp` 里的几个记号文件：

| 文件 | 谁写 | 内容 / 含义 |
| --- | --- | --- |
| `/tmp/claude-ko-hide` | KOReader | `时间<TAB>书的路径`：请求"把我藏起来" |
| `/tmp/claude-ko-resident` | `ko-resident.sh hide` | `藏起来的时刻<TAB>进程号<TAB>书的路径`：有它 = 现在有一个藏着的 KOReader |
| `/tmp/claude-ko-show` | `ko-resident.sh show` | `时间<TAB>来由<TAB>书的路径`：请求"回来并打开这本" |
| `/tmp/claude-ko-shown` | KOReader | "回来了"的应答 |
| `/tmp/claude-ko-resident-killed` | `do_kill` | 告诉"等 KOReader 退出"的小看守：这是后台回收，别去动界面 |

## 3. "藏起来"一步一步做了什么

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant KO as KOReader（kindleui_bg.lua）
    participant W as mode-watch.sh
    participant R as ko-resident.sh hide
    participant S as 原生界面
    U->>KO: 点工具栏 主页 / 后退 / K
    KO->>KO: exitKOReader → Bg.hide（开关在、看守活着才走这条）
    KO->>KO: ui:saveSettings()（kindlesync 在这里把位置写回原生）
    KO->>KO: 统计：insertDB + onReadingPaused
    KO->>KO: 锁屏 / 唤醒 / 充电等 13 个事件的处理换成空函数
    KO->>KO: Device.input:inhibitInput(true)
    KO->>KO: EVIOCGRAB 0：放开触摸屏和压感键的独占
    KO->>W: 写 /tmp/claude-ko-hide
    W->>R: 0.3 秒内发现，调用 hide
    R->>KO: kill -STOP 主进程（冻结），写 /tmp/claude-ko-resident
    R->>S: SIGCONT 窗口管理器 awesome 和 volumd
    R->>S: pillow 重新启用，night.sh sync
    R->>S: 请系统切回主页
    R->>S: 重新 start 十来个被停掉的系统服务
    W->>W: ko-after.sh hidden（state-sync、covers/apply.sh）
```

逐项展开：

**KOReader 里（`Bg.hide`）**

1. 先判断能不能藏：开关在、看守进程活着（`/tmp/claude-mode-watch.pid` 指向的进程在）、当前开着文档。不满足 → 返回 false，调用方照老办法 `Exit`。
2. `ui:saveSettings()`：位置和设置存盘；**kindlesync 在这一步把位置写回原生**（见 reader-sync.md），所以藏起来之前原生那边的位置已经是新的。
3. 阅读统计：`insertDB`（把没落盘的翻页记录写进库）再 `onReadingPaused`（暂停计时，藏着的时间不算阅读时间）。
4. 记下这本书的路径、修改时间、大小（回来时用来判断"同一本书且文件没变"）。
5. 把 13 个事件（`Suspend`、`Resume`、`IntoSS`、`OutOfSS`、`ExitingSS`、`Charging`、`NotCharging`、`WakeupFromSuspend`、`ReadyToSuspend`、`PowerPress`、`PowerRelease`、`UsbPlugIn`、`UsbPlugOut`）的处理函数换成空函数。
   原因：冻结期间这些事件会攒在管道里，解冻那一刻一起涌进来，KOReader 会以为刚锁了屏、刚插了线。
6. `inhibitInput(true)`，并 **`EVIOCGRAB 0`** 放开对所有输入设备的独占（见第 4 节）。
7. 写 `/tmp/claude-ko-hide`。如果 **5 秒**后这个请求还在（看守不在了、没人接），就恢复原状并照老办法真的退出——最坏结果是回到原来的行为。

**设备 root 一侧（`ko-resident.sh hide`）**

1. 找 KOReader 主进程：名字是 `reader.lua`、**父进程命令行里有 `/var/tmp/koreader.sh`** 的那一个（另外两个同名的是它自己分出去收事件的小进程）。
2. `kill -STOP` 冻结它；写记号。
3. 照 KOReader 启动脚本**退出那一段**恢复原生界面：窗口管理器 `awesome` 和 `volumd` 发 `SIGCONT`、`lipc-set-prop com.lab126.pillow disableEnablePillow enable`；`night.sh sync`（在 KOReader 里点过月亮的话，原生界面回来时按新的显示方式）。
4. 请系统切回主页：`lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home`。
5. 把 KOReader 启动时为省内存停掉的系统服务再 `start` 起来：`stored webreader kfxreader kfxview todo tmd rcm archive scanner otav3 otaupd`（原生阅读器要用 `webreader`，所以等它们起来再返回）。
6. 日志（`agent.log`）里记"KOReader 藏到后台（进程 …，占 … MB）"。

随后 `mode-watch.sh` 的 `ko_wait` 调 `ko-after.sh hidden`：`state-sync.sh`（模式 / 夜间模式 / 徽标跟着状态走）、`covers/apply.sh`（系统会重新登记 KOReader 那张主页卡片，把"在主页隐藏"补回去）。主页是系统正常切回来的，自己会画，不用老路里那一下"切到设置再切回来"。

## 4. 叫回来（`show`）和那次 EVIOCGRAB 事故

### 4.1 叫回来

```mermaid
sequenceDiagram
    autonumber
    participant W as mode-watch.sh
    participant R as ko-resident.sh show
    participant KO as KOReader（冻结中）
    W->>R: show 来由 书路径（hidden 检查通过才调）
    R->>R: pillow 停用，awesome / volumd 发 SIGSTOP（把界面让出来）
    R->>KO: 写 /tmp/claude-ko-show，删记号，SIGCONT
    KO->>KO: 0.25 秒一次的轮询看到请求
    KO->>KO: 先空转 0.4 秒（攒在管道里的旧触摸 / 锁屏事件在这段被丢掉）
    KO->>KO: 恢复事件处理、重新独占输入设备、恢复统计
    alt 同一本书且文件没变
        KO->>KO: 重对一次原生进度和划线，同步亮度和夜间模式，整页重画
    else 换书（或这本被同步替换过）
        KO->>KO: ui:switchDocument(路径, 横幅不可见)，1.5 秒后整页重画
    end
    KO->>R: 写 /tmp/claude-ko-shown
    R->>R: 把那几个系统服务再停掉省内存（后台进行，不等它）
    Note over R,KO: 6 秒等不到"回来了" → 恢复原生界面、杀掉 KOReader、返回失败 → 看守改成冷启动
```

`show` 是否生效的判据是 `hidden_pid`：记号里的进程要还在、**确实是 KOReader 主进程**、而且 `/proc/<pid>/status` 里 `State:` 是 `T`（停止）。记号在但进程不对 → 直接 `kill` 清理。

### 4.2 我的严重疏漏：第一版藏起来之后触摸全死（步骤 624）

> 第一版藏起来之后，**原生界面一下都点不动**。
> 原因：KOReader 打开触摸屏和压感键时是"独占"的（`EVIOCGRAB`，所以平时触摸不会漏给下面的原生界面），冻结着的进程仍然占着这些设备。
> 可行性实验里我只截了屏、没有真的去点，所以没发现。测试时当场发现，立刻结束后台进程、关掉开关；改成"藏起来时放手、回来时再占上"（`kindleui_bg.lua` 里的 `grab(false)` / `grab(true)`，`EVIOCGRAB = 0x40044590`），再测通过。
> **在这一两分钟里 Kindle 的触摸是失灵的。**

教训：对"冻结 + 把别人放出来"这类设计，可行性实验必须真的去操作被放出来的那一边，不能只看画面。

另一个事故：我想"随便点一下"确认触摸恢复了，点的位置恰好是用户的书，它在 KOReader 里被打开了（没翻页，位置是它自己同步出来的 #2002）。顺势用它测了藏到后台 / 叫回来。

## 5. 什么时候彻底结束后台进程

`mode-watch.sh` 的主循环每一圈（约 1 秒）调 `res_gc`，三种情况会调 `ko-resident.sh kill`：

1. **藏满 `ko-resident-secs`**（默认 1800 秒）。
2. **刚插上电源**：线的另一头可能是电脑，系统要把用户分区导出给它，不能有进程占着用户分区上的文件。代码判断的是"上一圈 `isCharging` 是 0、这一圈是 1"这一次跳变。
   （从代码看：如果藏起来的时候就已经在充电，不会触发这一条——**推断，没实测**。）
3. 记号在、但进程不对（`hidden_pid` 失败）。

`do_kill` 是**点名杀**，而且有顺序：

1. 先写 `/tmp/claude-ko-resident-killed`（让"等 KOReader 退出"的小看守别去动界面——用户这时在干别的）；
2. 先杀它上面的启动脚本（`koreader.sh`、kpm 的 `launch.sh`、`KOReader.sh`，最多往上找 4 层，只杀命令行匹配的），不让它们在 KOReader 没了之后跑收尾（收尾里有一步"切回主页"）；
3. 再 `kill -9` KOReader 自己和它分出去的小进程（收事件的那两个，以及它们开的监听）；
4. 清掉记号文件、`/var/tmp/koreader.sh`、`/var/tmp/fbink`、`/var/tmp/koreader-fb.dump`；
5. 删掉启动脚本当初加的一条防火墙规则（`iptables -D INPUT -i wlan0 -p udp --dport 8134 -j ACCEPT`），它没机会自己删了；
6. 日志记原因。

KOReader 藏起来之前已经把设置和位置存过盘，所以被杀不丢进度。

## 6. 和别的功能的配合

- **直开**：`mode-watch.sh` 的 `open_in_ko` 先试 `ko-resident.sh hidden && ko-resident.sh show 来由 书`，成功就 `ko_wait`；失败才 `ko-launch.sh 书 direct 来由` 冷启动。所以"主页点书 / 原生里点 K / 老路"三种进法都能用上后台那一个（它们都经接管程序）。
- **压感翻页键看守**：`ko-launch.sh` 里每 10 秒拨一次 `fsrkeypad*Enable` 的小看守，发现 `/tmp/claude-ko-resident` 在就不动（藏着时压感键是原生的事）。
- **夜间模式**：KOReader 自己的夜间模式用的是屏幕驱动的反色标志；它开着这个被冻结或被结束，标志不会自己改回去，整个系统会一直反色。所以藏起来时 `night.sh sync`，之后 `ko-after.sh` 调 `state-sync.sh`，把屏幕反色标志摆成状态文件说的样子。回来时 `kindleui` 的 `syncNight` 把 KOReader 自己的夜间设置摆成 `wantOwnNight()` 说的样子：**夜间波形表在用（`/tmp/claude-wf-night` 在）就关，否则跟全局开关走**（[kindleui.md](kindleui.md) 第 7 节、[night-mode.md](night-mode.md)）。
  步骤 624 上线后机主问过"原生菜单现在也是深色模式？"，我当时答"原生不受影响"；到步骤 631 才想到：那时 KOReader 的夜间模式开着，而后台的 KOReader 是被 `kill -9` 结束的，没机会把标志改回去，原生界面很可能真的一直是反色的。这是事后的推断，没法再证实。
- **阅读时间统计**：藏起来时暂停统计；回来时 `onReadingResumed`，如果这是我（调试的人）叫回来的，随即再暂停（`debugCheck`）。
- **亮度**：藏着时亮度可能在原生里被改过，回来时 `syncFrontlight` 重新读一次。
- **kindlesync**：回来时同一本书会 `onReaderReady` 重对一次原生的进度和划线——所以在原生里翻了几页再点 K，回到 KOReader 会接上。

## 7. 实测过什么（步骤 624）

- 藏 → 同书回来；藏 → 换书回来。
- 在 KOReader 里点 K（藏起来 + 原生接着开）→ 在原生里点 K（从后台回来，按原生位置跳）。
- 藏着时锁屏再唤醒 → 叫回来，翻页键可用。
- 回收时间临时设成 20 秒 → 自动结束，界面没被打扰 → 再点书从头启动成功。
- 统计库里调试期间没有新增记录（KOReader 侧的暂停起作用了）。

## 8. 没验证 / 已知风险

- **整机重启**：2026-11-28 重启过两次（步骤 641）。重启后在 KOReader 模式下开测试书、从工具栏点"主页"，KOReader 照常藏到后台（31 MB）。只走了这一个来回，藏着的时候再重启、重启后长时间使用都没测。
- **藏着时把 Kindle 接到电脑上**：设计是"一插电就结束后台进程"，但看守每秒才看一次，可能慢一步；万一慢了，系统导出用户分区时会发现有进程占着。**没实测。**
- **长时间使用、内存紧张时**的表现没测；内存数字只是零散的几次记录（见本节最后一条），不是长期占用曲线。
- 墨水屏上的观感：从后台回来的第一幅画面、夜间模式下，只看了显存截图，没有逐帧看屏。
- `kindleui_bg.lua` **不在静态检查脚本的范围里**（脚本的输出第一行就标明了），它只在真机上测过。
- 主页"最近"排序在 KOReader 里读过之后不更新（原生阅读器不再过手造成的，见 direct-open.md）。
- 内存数字有几个说法，都是冻结那一刻主进程的常驻内存（`VmRSS`）：步骤 624 的可行性实验量到 37 MB；正式版当时几次藏到后台，设备上 `agent.log` 里"KOReader 藏到后台（进程 …，占 … MB）"那一行记的是 31–36 MB；同一天 15:43–15:50 又记到 41、42、48 MB；设备脚本 `ko-resident.sh` 开头的注释写的是"37–40 MB"。也就是说见过的范围是 31–48 MB，随开的是哪本书、开了多久而变，没有再统一成一个数。

## 相关文档

- [direct-open.md](direct-open.md)：这个功能的地基——点书直接进 KOReader、接管程序和看守 `mode-watch.sh`。
- [kindleui.md](kindleui.md)：工具栏上的"主页 / 后退 / K"就是藏起来的入口；`kindleui_bg.lua` 是这个插件的一部分。
- [reader-sync.md](reader-sync.md)：藏起来之前把位置写回原生、回来时重对原生进度和划线的那套规则。
- [night-mode.md](night-mode.md)：藏到后台、被结束之后为什么都要 `night.sh sync`，以及夜间波形表和 KOReader 自己的夜间模式不能叠着开。
- [reading-time.md](reading-time.md)：藏着的时间不算阅读时间；调试的人把它叫回来时也不算。
- [risks.md](../risks.md)：各功能的停用开关一览（含这一项），以及"KOReader 开着夜间模式被冻结或强行结束，系统会一直反色"那一条。
