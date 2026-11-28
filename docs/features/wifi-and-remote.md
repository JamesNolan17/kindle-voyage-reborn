# Wi-Fi 省电策略、外出时的 Tailscale 和远程维护

这一篇讲三件互相牵着的事：

1. **电池优先**：这台 Voyage 已经用了 12 年，电池不如以前，Wi-Fi 又是耗电大头，所以用电池时 Wi-Fi 一直关，只有机主点"同步"才开；
2. **在家 / 不在家都能同步**：在家走局域网，在外走 Tailscale；
3. **管理员（服务器上的 AI 助手）怎么在不破坏第 1 条的前提下连进来干活**。

## 0. 为什么这么保守

真机实测（步骤 531）：电量计的瞬时电流在 Wi-Fi 传数据时到过 276 mA，另一个读数 74 mA；电池自报满电容量 1293 mAh、循环 480 次。步骤 548 量过待机电流（每种状态 55 个样本的中位数，机主当时在看书，读数有翻页噪声）：Wi-Fi 连着待机 -51 mA，飞行模式 -44 mA。结论：**Wi-Fi 连着不传数据时差别不大，但传数据时是大头，而且保持联网会阻止休眠**。

## 1. 规则（现行，2026-11-26 步骤 547 定稿，之后只补了自愈）

| 情况 | Wi-Fi |
| --- | --- |
| 用电池 | 平时关（飞行模式）。只有机主要同步时才开：开 -> 同步 -> **立刻关** |
| 充电 | **一直在线**（不关 Wi-Fi，进了锁屏也不真休眠），每小时同步一次并换一句锁屏句子 |
| 远程维护中（NAS 上的 hold 开着、或有 SSH 连着） | 不关；锁屏时先不休眠，一次最多撑 3 小时 |
| 开着但没流量（每 30 秒发出不到 6 KB）超过 `wifi-idle` 秒（默认 300） | 关（除非有上面的例外理由）。只在屏幕亮着时检查；锁屏后机器休眠，Wi-Fi 跟着断 |

规则是机主分几次说出来的，每一条都有原话：

- "Wi-Fi 费电，希望每小时自动开一下同步，或者手动开；同步后没流量 5 分钟自动关"（步骤 531）；
- "同步完立刻关 Wi-Fi；以后只在点'同步您的 Kindle'时开关；我需要调试时先告诉他，这边做好'迎接 Kindle'的准备，他一点同步我就能勾上、不让它关 Wi-Fi"（步骤 547）；
- "在充电的时候也可以不关啊"（步骤 547 补）：充电时一直在线保留；
- "每次你进去调试的时候，都自动让这个 Wi-Fi 保持开启呀，在锁屏状态下也是如此……结束的时候你记得把所有的连接都断了"（步骤 566）。

```mermaid
stateDiagram-v2
  state "关（飞行模式）" as wOff
  state "开着，等连上" as wOn
  state "同步中" as wSync
  state "保持在线" as wKeep
  [*] --> wOff: 用电池，平时
  wOff --> wOn: 点同步（四条路，见第 2 节）
  wOn --> wSync: 连上（最多等 40 秒）
  wSync --> wOff: 同步完立刻关
  wSync --> wKeep: 例外，在充电、hold 开着或 SSH 连着
  wOn --> wOff: 40 秒没连上，这次不立刻关，等 5 分钟没流量
  wOff --> wKeep: 插上充电
  wKeep --> wOff: 拔了电、例外都没了，按没流量的规则关
```

## 2. 触发同步的四条路

四条路最后都调小管家 `agent.sh` 里的同一个函数 `manual_sync`。

1. **顶栏"同步"按钮**（推荐）。`btn-sync.sh` 放记号 `/tmp/claude-sync-now`，小管家每秒看一次。不经系统菜单，没有弹窗。见 [system-ui-buttons.md](system-ui-buttons.md)。
2. **菜单里的"同步您的 Kindle"**：系统发 lipc 事件 `com.lab126.kaf SyncMyKindle`，小管家监听它。11-26 中午（步骤 543）是翻 Kindle 系统日志找到机主 11:51 点的那一下，才知道有这个事件。
3. **机主自己打开无线**：监听 `com.lab126.cmd wirelessEnableChanged`，看到总开关被用户（不是小管家自己；小管家每次动开关前写 `/tmp/claude-wifi-self`，8 秒内的算自己）打开、且不在充电，就直接同步。
4. **系统弹出"打开无线连接？"（`turnWirelessOnAlert`）**：用电池时点菜单里的同步，系统先弹这个提示，**这时并不发同步事件**，机主要点三下（点同步 -> 点"是" -> 再点同步）。这个弹窗没有事件可订阅，小管家只能看窗口列表：屏幕亮着、前台是主页、无线关着时，每秒 `xwininfo -root -tree` 查一次（约 0.03 秒）有没有 `pillowAlert … simpleAlertShow` 窗口；看到就用

   ```
   lipc-set-prop com.lab126.pillow pillowAlert '{"clientParams":{"alertId":"turnWirelessOnAlert","hide":true}}'
   ```

   把这一个弹窗收起来；一秒后窗口确实没了，说明就是它，于是同步。弹着的是别的弹窗时这条命令不起作用、窗口还在，就不管。

### `manual_sync` 做什么

1. 三分钟内已有一次在跑就返回；
2. 清掉"尽快关 Wi-Fi"的遗留标记；
3. 画提示条"正在和 NAS 同步…"；
4. Wi-Fi 没开就开（`wirelessEnable 1`），最多等 40 秒连上（`wifid cmState == CONNECTED`）；
5. 连上：取数据、跑 `sync.sh`（见 [library-sync.md](library-sync.md)），按 `/tmp/claude-sync.result` 组织提示语；
6. 没连上：提示"Wi-Fi 没连上，没同步成"，**这次不关 Wi-Fi**（机主可能正在选网络）；
7. 同步完立刻关 Wi-Fi，例外：在充电、hold、有 SSH 会话；
8. 4 秒后擦掉提示条。

### 提示条（`device/core/toast.sh`）

直接画在屏幕**最下面 84 像素高**的一条上，不经过系统界面：`show` 时先把这一条帧缓冲原样存下来（`dd if=/dev/fb0 … skip=1364 count=84`），用 FBInk 画字后局部刷新；`hide` 时如果这一条没被系统重画过（和刚画完的比对一致），才把存的原样放回去，否则不放，免得把旧画面盖上去。

![提示条：上 light，下 dark](../../assets/images/sys-toast-light-dark.jpg)

提示语（`agent.sh`）：

| 情况 | 提示 |
| --- | --- |
| 开始 | 正在和 NAS 同步… |
| 成功 | 已和 NAS 同步 · 新书 N 本 · 划线已归档（没有就省略；都没有则"· 没有新东西"） |
| NAS 没连上 | 连不上 NAS，稍后再试 |
| Wi-Fi 没连上 | Wi-Fi 没连上，没同步成 |

默认样式 `light`：白底、顶上一条 2 像素黑线、居中黑字（仿系统界面）；`TOAST_STYLE=dark` 黑底白字。`toast.sh keep "话" 秒数`：显示这么多秒，期间每半秒检查，被系统重画盖掉了就重新存底、再画（步骤 615：K 按钮的提示画出来两三秒就被主页重画盖掉，机主没看到）。

**这个样式经过一次打回**：第一版是黑带上白底黑字的色块（给画图工具的前景 / 背景色参数没按预期生效），机主拍照说"丑啊"。上线前没在真机上看过。从此规矩：新的屏幕样式先在真机上看再上线。

## 3. 关 Wi-Fi 的方式：只用飞行模式，以及那次事故

`wifi_off()` 只做 `lipc-set-prop com.lab126.cmd wirelessEnable 0`（同时停掉 tailscaled）。`wifi_on()` 先把"接口启用"拨回、再打开总开关。

### 事故（步骤 548 -> 551 -> 562）

起因是想省掉"打开无线连接？"那个弹窗。机主问"飞行模式有啥好处，为什么不只关 Wi-Fi"，于是试了：`com.lab126.cmd` 的哈希属性 `disableInterfaces` 设成 `{wifi=(1)}`，让系统以为没开飞行模式，只把 Wi-Fi 接口停掉。

1. **实验**（步骤 548，运行中测了约一分钟）：`wirelessEnable` 仍是 1，`wifid.enable` = 0，`wifid` 日志 "Powered down"，ath6kl 驱动卸载，wpa_supplicant 和 udhcpc 都停；电流中位数 -45 mA，和飞行模式一样；设回 `wifi=(0)` 后 6 秒连上。**底层状态和飞行模式一样，就设成了默认。** 顺便还试过 `com.lab126.wifid enable=0` 单独设，命令返回 0 但无效（它跟着总开关走）。
2. **事故**（11-26 13:19）：机主在外面、只有电池。他点"同步您的 Kindle"，小管家启用接口、等 40 秒没连上（没有认识的网络），就按"同步结束"把接口又停用了；而机主这时正开着系统的"选择 Wi-Fi 网络"窗口，列表全灰卡死。我给了三步办法，最后一步是"再不行就长按电源键重启"，并写明重启后是否恢复我没验证过。13:30 机主："重启了。。。砖头了"，照片是一块空白屏。之后只有空白屏或我的锁屏图，进不了系统。

   <img src="../../assets/images/sys-incident-blank-screen.jpg" alt="重启后的空白屏（机主拍的照片）" width="360">

3. **当时能确定的**：能画出我的锁屏，说明系统起来了、开机钩子执行了、小管家在跑；不正常的是醒着时界面没画出来。**不能确定原因**，也连不上它（用电池时小管家不会自己开 Wi-Fi，这是步骤 547 自己定的规则，所以没有任何联网触发方式）。头号推断：那个"总开关显示开 + 接口被停用"的状态在重启后还在（被系统记住了），界面启动时卡在等无线上。
4. **恢复**（21:33）：机主到家、插上充电头。小管家检测到充电 -> `wifi_on`（把接口重新启用）-> 连上家里 Wi-Fi -> 21:34:06 NAS 的守候脚本接到它，自动取证。21:35 机主发来"他活过来了 快修"，抓屏是正常主屏。**这个状态跨过了两次重启，约 8 小时。**

   <img src="../../assets/images/sys-rescue-home-recovered.jpg" alt="恢复：插上充电头后主屏回来（Kindle 截屏）" width="360">

   （主页上还有 goodreads 和商店按钮，那是换装之前。）这就是 [backup-and-rescue.md](backup-and-rescue.md) 里"救援路径"的起因。
5. **我承认的错**：① 用一个没有任何文档的系统开关，只在运行中测一分钟就设成默认；② 明知"重启 / 休眠后的表现没验证"，还在机主出门在外、只有电池时推上去；③ 没推演"没有认识的网络时点同步"这条流程；④ 用电池时小管家没有任何不依赖界面的联网触发方式，出了问题我进不去；⑤ 把"重启"当最后的办法建议给机主，而我并不知道这个状态下它开机会怎样。**我没有、也不会为了"证明"而把它再设回去试一次。**
6. **之后**：关 Wi-Fi 只用飞行模式，"停用接口"的分支删掉；`iface_set` 只接受 0（启用），别的值一律不执行；**每次启动都检查一次，发现接口被停用就启用并记日志**（即使再出现那个状态，开机到界面就绪时会自己纠正）；手动同步没连上时不再关 Wi-Fi。仓库里的 `archive/exp548*.sh`、`archive/step548-*.sh` 是当时的实验脚本，**不要运行**。

教训的落点：**用电池时，机器上必须有一个不依赖界面、不依赖 Wi-Fi 的恢复路径**，这在救援那篇里。

## 4. 远程维护：小管家的 SSH 和 NAS 上的三个工具

### 4.1 常驻 SSH

小管家主循环每 30 秒保证一个 dropbear（用 KOReader 自带的那个程序，`./dropbear -E -R -s -p 2233 -P /tmp/dropbear_claude.pid`）在端口 2233，只认密钥（`-s` 关密码）；Kindle 防火墙 INPUT 默认丢弃所有入站，所以用 `iptables -A INPUT -p tcp --dport 2233 -j ACCEPT` 放行。公钥放在 KOReader 的 SSH 设置目录 `/mnt/us/koreader/settings/SSH/authorized_keys`。**只有 Wi-Fi 开着、没休眠时连得上。**

刚越狱、小管家还没装时，走 KOReader 自己的 SSH（端口 2222）。第一次放公钥时用了"免密码登录"模式：dropbear 仍走密码认证但不校验，提交了一个空字符串（不是任何真实密码）登进去，只做了一件事——把 NAS 上新生成的专用公钥追加进去；随后请机主把"不使用密码登录"关掉、改成"仅使用密钥登录"。

### 4.2 `kindle-ssh`（NAS）

用专用密钥登录 root@Kindle。**地址不写死**，按顺序找：环境变量 `KINDLE_IP` -> 邻居表里这台 Kindle 的网卡地址（按 MAC 找）-> 它最近一次来取数据时留在访问日志里的地址（`GET /dash.txt` 的来源）-> 上次用过的 -> 兜底的局域网地址。这样不必去路由器上固定 IP。端口默认 2233，`KINDLE_PORT=2222` 走 KOReader 的。

### 4.3 `kindle-hold on|off|status`（NAS）

改数据目录里的 `hold.txt`（`kindle-feed/hold.txt`）。Kindle 每次同步时取它，是 1 就放 `keep-wifi` + `keep-by-hold`（`keep-wifi` **两小时**有效，每次同步续一次），变回 0 就撤销。服务器侧保险：`feed_gen.py` 的 `hold_file()` 保证文件一直存在，并且 **1 超过 6 小时自动改回 0**。

**局限**：Kindle 睡着（休眠）时 Wi-Fi 是断的，只有它醒着我才连得上；hold 只能在它"下次同步"时被看到（屏幕亮着且联网时最多十分钟一次，充电在线时每 5 分钟一次；用电池、Wi-Fi 关着时只有机主点同步那一次）。所以真正的流程不是"我想连就连"，而是"先说一声，等机主点同步"。

### 4.4 `kindle-when-online [-m 分钟] [-k] 脚本`（NAS）

"迎接 Kindle"。

```mermaid
sequenceDiagram
  participant A as 管理员（AI）
  participant U as 机主
  participant W as kindle-when-online
  participant K as Kindle
  A->>U: 先在聊天里说「我要连一下，请点一次同步」
  A->>W: 挂守候（最多等 110 分钟）
  W->>W: kindle-hold on
  U->>K: 点同步
  K->>W: 同步时读到 hold=1，不关 Wi-Fi
  W->>K: 局域网和 Tailscale 两个地址每 6 秒轮流探测
  W->>K: 连上后 bash 脚本（KINDLE_IP 已设）
  W->>W: kindle-hold off
  W->>K: 跑一次 sync.sh，删掉 keep-wifi 和 keep-by-hold，放下 claude-wifi-off-asap 标记
  K->>K: SSH 断开后 30 秒内关 Wi-Fi
```

- 探测地址：`192.168.1.155`（局域网）和 `100.87.231.2`（Tailscale）轮流。
- 退出码：脚本自己的退出码；`3` = 等到超时 Kindle 也没上线（hold 已撤销）。`-k` = 干完不放它下线。
- **约定的收工流程**：先告诉机主 -> 挂守候 -> 机主点一次同步 -> 连上干活 -> 放它下线、确认 NAS 上没有进程连着 Kindle、**趁还连着把 Kindle 上的 `keep-wifi`、`keep-by-hold` 删掉并看一眼小管家日志**（见下面步骤 626）。

### 4.5 "尽快关 Wi-Fi"标记和它打过的架（步骤 575）

收尾时 `kindle-when-online` 在 Kindle 上放 `/tmp/claude-wifi-off-asap`：SSH 一断开、又没有别的理由在线，30 秒内关 Wi-Fi。问题：放下它的时候 Wi-Fi 要是已经关了，标记就一直留着，等机主下一次开 Wi-Fi 的那一刻立刻把 Wi-Fi 关掉，正好和手动同步打架：00:18:45"你打开了无线：直接替你同步" -> 00:18:46"关 Wi-Fi（远程维护结束）" -> 00:18:48"手动同步：打开 Wi-Fi"，50 秒里开关了几轮，机主又点了两次同步，发来语音"反而是在之后瞎点一通"。现在：Wi-Fi 本来就关着、或正在手动同步、或标记已放了 10 分钟以上，标记直接作废；`manual_sync` 一开始也清掉它。

### 4.6 锁屏时不断网（步骤 566）

起因：机主 22:03 锁了屏，Kindle 用电池休眠，我正在传的截图连接当场挂住。现在系统问"可以休眠了吗"（`readyToSuspend`）时，只要远程维护还在进行（`keep-wifi` 两小时内有效，或常驻 SSH 上有连接），就像充电时一样 `deferSuspend 600` 推迟，用 `/tmp/claude-defer-since` 计时，**一次锁屏里最多撑 3 小时**（防止一条没断干净的连接把电耗光）；`outOfScreenSaver` 清掉计时。"有没有 SSH 连着"靠看 dropbear 有没有子进程（`ps -o ppid,comm`）。

**步骤 626（11-28）出过一次漏**：我 14:33 关了 NAS 上的 hold，但 Kindle 要到下一次同步才看到；它上一次同步是 14:23（那时 hold 还开着，留下了两小时有效的 `keep-wifi`），之后一直没同步，于是用电池、锁着屏保持联网约 40 分钟（电量 47% -> 46%）。**是我收工时没核对"Kindle 那边确实撤了"。**

## 5. 外出时：Tailscale 按需启动

### 5.1 为什么只能用户态模式

Kindle 内核 3.0.35-lab126 里 `CONFIG_TUN is not set`，没有 `/dev/net/tun`，所以只能 `--tun=userspace-networking`。Go 运行时在 3.0 内核上居然能跑：官方 arm 版 1.104.7（go1.27.4）放在 `/mnt/us/claude/tailscale/`，启动脚本 `start.sh`（套接字 `/tmp/tailscaled.sock`，本机 SOCKS5 1055 / HTTP 代理 1056），常驻内存约 21.5 MB（登录前 17.6 MB）。程序约 70 MB（32 + 38），Kindle 自己从 NAS 的数据服务上 `wget`（经 SSH 推太慢），md5 与 NAS 一致。

`tailscale/` 这个目录（两个程序、`start.sh`、登录状态）**不在本仓库里**，只在设备和整机备份里；怎么自己备一份见 [install.md](../install.md) 第 7 节。

### 5.2 访问规则

Kindle 在 tailnet 里叫 `kindle-voyage`（`100.87.231.2`）。ACL（v2.11）只加了两条 grant：**Kindle -> NAS 只开 8490 和 8083；NAS -> Kindle 只开 2233**。NAS 的数据服务同时监听局域网和 Tailscale 两个地址。

### 5.3 什么时候启动

**只在连不上家里时才启动，关 Wi-Fi 时一起停。** `fetch.sh` 先试局域网，不通再起；判断"是不在家还是文件不存在"的办法见 [library-sync.md](library-sync.md)。`tailscale-always` 文件 = Wi-Fi 开着就让它在线。

### 5.4 实测

11-26 12:19，机主出门，让 Kindle 连手机热点（IP 172.20.10.6）：NAS -> Kindle 经 Tailscale 登录成功，**走的是中继**（peer-relay，109-321 ms，直连没建立）；Kindle -> NAS 经 Tailscale 取数据、完整同步都成功。**两个方向都通。** 机主随后点"同步您的 Kindle"，7 秒同步完，提示"已和 NAS 同步 · 没有新东西"。给机主提了两点：Voyage 只有 2.4 GHz，iPhone 热点要开"最大兼容性"并停在热点设置页。

### 5.5 有的网络会挡住它（遇到过一次）

2026-11-28 17:30-17:37（步骤 640），机主在学校的 Wi-Fi 下点了很多次同步，服务器这边一次都没收到。他提醒这是学校网络的老毛病，换了网络，17:37 Kindle 就上线了。我一开始没想到这一层，只在排查"热点休眠 / Tailscale 没起来 / 小管家卡住"。

能说的只有这么多：**这一个网络、这一次**。它具体拦的是什么（UDP、到中继服务器的连接，还是别的）没有查；那几次 Kindle 屏幕上提示的是什么，操作日志没有记（按代码，连不上服务器时提示条应当是"连不上 NAS，稍后再试"）。别的校园网、公司网会不会一样，没有依据。

项目的规矩：不绕过学校或别处的防火墙，被挡住就等回到能用的网络。

### 5.6 那次把 Tailscale 一起杀掉

步骤 548 的岔子：经 Tailscale 推新版并重启小管家时，我的连接卡死。原因：`tailscaled` 是从小管家的进程里拉起来的，和它**同一个进程组**（核对时 `tailscaled` 的 pgid = 小管家的 pid），我"按进程组结束旧小管家"把 Tailscale 也结束了，而我正是经它连进去的。后果：Wi-Fi 多开了约 8 分钟，收尾命令没执行。步骤 562 修：`start.sh` 用 `setsid` 启动 `tailscaled`。

## 6. 经验 / 约定

- **失联时先问设备的物理状态**（步骤 527 更正）：00:44 那次失联，我先怪自己留下的 8 秒休眠超时，其实是机主把 Kindle 插到了 NAS 的 USB 口，它进了"USB 驱动器模式"（用户分区被卸载、Wi-Fi 侧的服务跟着断），拔下来 00:59 就恢复了。**Kindle 插在电脑或 NAS 的 USB 口上 = U 盘模式，小管家的同步、锁屏和 SSH 都会暂停；要它在线得插充电头。**
- **改任何运行时设置，先把原值写下来，收尾逐项恢复并读回核对**（步骤 530 之后的规矩）：当晚忘了两次——`touchScreenSaverTimeout` 设成 8 秒、`preventScreenSaver` 设成 1 都没改回。测试脚本必须在 Kindle 本机独立运行、带 `trap` 自动改回，不能接在 SSH 上（连接一断就留在错误的值上）。
- 经 SSH 起后台进程要用 `( nohup setsid 命令 > 日志 2>&1 < /dev/null & )`，否则会话挂住。
- 守候挂着的时候不要改它要跑的脚本。

## 7. 附：充电上限（目前关着）

护电池做过的一个功能：小管家每 30 秒核对 `/sys/devices/system/wario_charger/wario_charger0/cv_prm`（充电截止电压，出厂 4350 mV），和 `charge-cv` 文件里的毫伏数不一样就写进去（只接受 4000-4350）。**文件不存在时小管家用的默认值是 4200，不是出厂值**（`install.sh code` 发现没有这个文件时会写一个 4350 进去，所以照本仓库装出来默认是不限）；放 `charge-full` 文件 = 这一次充满（充到 99% 或拔电后自动撤销）。

- 采用的办法：调低 `cv_prm`，机器改由充电器供电、电池不再反复充放。实测写 4200 仍在充、电压钳在 4.19 V 左右；写 4100 电流变成约 -80 mA。
- **没采用**：`allow_charging=0`（直接停充）：实测写 0 后电流从 +281 mA 变成约 -55 mA，机器改由电池供电，在"充电常在线"下会一天来回充放很多次，而且 `powerd` 认为没在充电，60 秒后就要去休眠。测这个时我又犯了错：直接在 SSH 会话里跑"关 -> 等 -> 恢复"，写 0 之后连接断了，恢复那一行没执行，充电被关了约一分钟。
- **当前状态：关着。** 11-27 凌晨（步骤 577）机主要求恢复满充，`charge-cv` 写成了 4350（重启前后读到的都是 4350 mV）。之前的限制确实生效过：上限 4250 mV、电池停在 4241 mV。

## 8. 开关一览（`/mnt/us/claude/` 下的小文件）

| 文件 | 作用 |
| --- | --- |
| `no-auto-yes` | 不替用户收起"打开无线连接？"（要重启小管家） |
| `no-sync-on-wireless` | 用户打开无线时不自动同步 |
| `wifi-interval` | 写秒数 = 用电池时每隔这么久自己开一次 Wi-Fi 同步；默认 0 = 不开 |
| `wifi-idle` | 没流量多久关 Wi-Fi，默认 300 秒 |
| `sleep-on-charge` | 充电时不保持在线 |
| `tailscale-always` | Wi-Fi 开着就让 Tailscale 在线 |
| `charge-cv` / `charge-full` | 充电上限 |
| `keep-wifi` / `keep-by-hold` | hold 放的标记（不要手放；手放过一次被当成"悄悄续了两小时"，步骤 545） |

## 9. 没验证

- 系统自己弹提示时，小管家是把它"收起来"而不是"回答"，主页程序那边还在等回答，会不会有后遗症（如菜单卡住）：模拟弹出的那条路是通的，真实流程只测过一次通了。
- 每秒查一次窗口对耗电的影响（只在主页亮屏且无线关着时查）：没测。
- 睡着时的耗电（只量了醒着的）。
- 学校那个网络具体拦的是什么（见 5.5）：没查，也不打算绕。

## 10. 相关文件

`device/core/agent.sh`、`device/core/fetch.sh`、`device/core/push.sh`、`device/core/toast.sh`、`device/ui/btn-sync.sh`、`server/kindle-ssh`、`server/kindle-hold`、`server/kindle-when-online`、`server/feed_gen.py`（`hold_file()`）、`archive/exp548*.sh`（事故实验，勿运行）。

## 相关文档

- [library-sync.md](library-sync.md)：连上之后 `sync.sh` 一步步做什么，怎么判断"不在家"。
- [system-ui-buttons.md](system-ui-buttons.md)：顶栏"同步"按钮是怎么换上去的。
- [backup-and-rescue.md](backup-and-rescue.md)：空白屏事故之后备下的救援路径，充电时的自动备份。
- [lockscreen.md](lockscreen.md)：锁屏、休眠事件和充电时不休眠的那一段。
- [reading-time.md](reading-time.md)：远程调试时怎么不把调试算成机主在读。
- [../install.md](../install.md)：Tailscale 和专用 SSH 密钥怎么从零备起来。
