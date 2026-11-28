# 我的机器能用多少？

先说一句实话：这套东西**只在一台机器上跑过**——一台 Kindle Voyage（2014 年款，固件 5.13.6，已越狱）。下面所有关于"别的型号"的说法都是**推断**，不是实测。表里的"照搬 / 改参数 / 让 agent 重做 / 做不了"是我们按代码依赖了什么做的判断，用来帮你决定从哪里下手，不是保证。

四个词的意思：

- **照搬**：不依赖这台机器的特殊东西，复制过去应该就能跑（仍然建议先在测试书上试）。
- **改参数**：逻辑一样，要改地址、路径、坐标、分辨率这类数字。
- **让 agent 重做**：思路能用，但里面有按这台机器标定的数据或接口，需要你的 agent 在你的机器上重新查、重新生成。重做什么，表里写明。
- **做不了**：这台机器上靠的东西别的机器没有，或者我们没有办法验证。

配套文档：怎么把仓库交给自己的 agent 见 [agent-guide.md](agent-guide.md)；风险见 [risks.md](risks.md)；安装见 [install.md](install.md)；每个文件装到哪里见 [file-map.md](file-map.md)。

## 0. 先判断你的设备

```mermaid
flowchart TD
    A["你的设备"] --> B{"是 Kindle 吗"}
    B -->|"不是"| K["Kobo 等：只有 KOReader 侧和服务器侧的想法能借用<br/>见第 1 节第④列"]
    B -->|"是"| C{"是 Voyage 吗"}
    C -->|"是"| D{"固件是 5.13.6 吗"}
    D -->|"是"| E["同款：按 install.md 装<br/>先改地址，见第 3 节<br/>夜间波形补丁要自己生成"]
    D -->|"不是"| E2["大部分脚本能跑<br/>顶栏换装的程序包指纹会对不上<br/>要用 build_ui.py 对着你的固件重做"]
    C -->|"不是"| F{"是 PW2、PW3、KT3、Oasis 1 这一代吗"}
    F -->|"是"| G["同一类屏幕驱动，但没试过<br/>夜间波形表必须在你的机器上重新生成<br/>其余让 agent 逐项核对"]
    F -->|"不是，更新的型号"| H["Oasis 2 / 3、PW4、KT4 之后<br/>多数已有官方深色模式<br/>夜间波形这块不需要也不能照搬"]
```

怎么确认自己属于哪一类（都是只读命令，SSH 或 KUAL 的终端里跑）：

```sh
cat /etc/prettyversion.txt          # 固件版本
uname -r                            # Voyage 是 3.0.35 一类的老内核
ls /sys/devices/platform/ | grep -i epdc     # Voyage 上有 imx_epdc_fb
ls /proc/eink/waveform/ 2>&1        # 波形表入口（没有就没法走夜间波形那条路）
cat /sys/devices/platform/imx_epdc_fb/mxc_epdc_waveform_modes
```

## 1. 总表

列的含义：① 同款设备（另一台 Voyage，固件 5.13.6，简体中文界面，已越狱）；② 其他"同一代驱动"的 Kindle（我们推断 PW2 / PW3 / KT3 / Oasis 1 同属 i.MX6SL 这一代，**没有任何一台试过**）；③ 更新的 Kindle（Oasis 2/3、PW4、KT4 之后，以及联发科平台的 PW5 / Scribe / Kindle 11 等）；④ 不是 Kindle 的阅读器（Kobo 等，只考虑能跑 KOReader 的）；⑤ 是否需要一台家里常开的服务器（NAS、树莓派都行）。

"夜间"相关的单独拆在第 2 节。

| 功能 | ① 同款 | ② 同代 Kindle | ③ 新 Kindle | ④ 非 Kindle | ⑤ 要服务器？ |
| --- | --- | --- | --- | --- | --- |
| 开机钩子 + 小管家（[agent.sh](../device/core/agent.sh)） | 照搬 | 改参数：越狱后"开机跑脚本"的挂钩点不同机型不一样；里面有 Voyage 专有的 sysfs 路径 | 让 agent 重做：挂钩点和 init 系统不同 | 做不了（整个是 Kindle 的 upstart / lipc 体系） | 否 |
| 顶栏按钮换装（goodreads → 同步、商店 → KOReader）[详](features/topbar-overlays.md) [详](features/system-ui-buttons.md) | 照搬（需固件 5.13.6，指纹对不上会拒绝） | 让 agent 重做：要对着你的固件取原包、跑 `build_ui.py`，按钮图标、资源名、类名都可能不同 | 让 agent 重做，且新固件的界面框架可能已大改，没有任何依据说一定做得出来 | 做不了 | 否 |
| 顶栏上盖 K 徽标 / 月亮（X 子窗口） | 照搬 | 让 agent 重做：窗口名、尺寸、坐标按 Voyage 的 1072×106 顶栏量出来的 | 做不了（没验证新框架是否还是 X 窗口） | 做不了 | 否 |
| 阅读模式切换 + 点书直开 KOReader [详](features/direct-open.md) | 照搬 | 让 agent 重做：靠 `appreg.db` 的关联表、原生阅读器进程 `webreader`、lipc 属性名，同系固件上很可能相似，但没试过 | 让 agent 重做（推断：属性名和进程名会变） | 做不了 | 否 |
| 常驻 KOReader（冻结在后台，秒回） [详](features/resident-koreader.md) | 照搬 | 让 agent 重做：依赖 X 窗口层次和触屏抓取行为 | 同左 | 做不了 | 否 |
| KOReader 仿原生界面（kindleui 插件）[详](features/kindleui.md) | 照搬 | 改参数：分辨率不同（Voyage 是 1072×1448，300ppi）；图标素材要在你自己机器上从系统包里解出来 | 改参数 + 让 agent 重做 | 改参数：Lua 插件本身可借用，素材和坐标要重做；原生外观的参照物没有了 | 否 |
| KOReader 读 AZW3（第三方 azwreader 插件 + 解包缓存） | 照搬 | 照搬（推断：只是 KOReader 插件） | 照搬（推断） | 改参数（推断：KOReader 平台无关，性能要自己看） | 否 |
| 原生 ⇄ KOReader 进度接续 / 写回 [详](features/reader-sync.md) | 照搬；KOReader → 原生的位置写回**默认开**，怎么关见 [risks.md](risks.md) 4.1 | 让 agent 重做：靠 `.sdr/*.azw3f` 的格式和"位置 = 字节偏移 − 16"这个换算，别的固件版本没验证 | 同左，更不确定 | 做不了（这是 Kindle 原生记录格式） | 否 |
| 锁屏（极简壁纸 + 句子）[详](features/lockscreen.md) | 照搬 | 改参数：屏幕尺寸、字体、`/dev/fb0` 的行宽（Voyage 是 1088 字节一行取左 1072 列） | 让 agent 重做 | 做不了（靠 Kindle 的屏保机制） | 句子由服务器出；纯白锁屏不需要 |
| Wi-Fi 省电 + 点"同步"才联网 [详](features/wifi-and-remote.md) | 照搬 | 改参数（推断） | 让 agent 重做 | 做不了 | 同步本身要 |
| 书库同步（NAS → Kindle）[详](features/library-sync.md) | 改参数：地址、目录（第 3 节） | 改参数 | 改参数（脚本只用 curl 和 shell） | 让 agent 重做：把"拉文件进文档目录"换成你设备的办法 | 要 |
| 封面缩略图 + 封面增强 [详](features/covers.md) | 改参数：330×504 是按 Voyage 主页缩略图量的 | 改参数 | 让 agent 重做：新系统缩略图尺寸和缓存机制不同 | 做不了 / 重做 | 要（服务器上生成） |
| 划线归档（clippings）[详](features/clippings.md) | 改参数（路径） | 照搬（推断：`My Clippings.txt` 格式通用） | 照搬（推断） | 让 agent 重做：Kobo 的划线在 sqlite 里，格式不同 | 要 |
| 进度同步服务（kosync，给手机阅读器用） | 改参数；**目前没有客户端实际在用它做 Kindle 进度接力** | 同左 | 同左 | 照搬（KOReader 自带 kosync 协议） | 要 |
| 充电时自动备份个人数据 | 改参数（地址、路径） | 改参数 | 改参数 | 让 agent 重做 | 要 |
| 阅读时间统计 + 调试冻结 [详](features/reading-time.md) | 照搬 | 让 agent 重做：靠原生阅读器前台判断 | 同左 | 做不了 | 否 |
| 压感翻页键（只有 Voyage 有）| 照搬 | 做不了（PW2/PW3/KT3 没有压感键；Oasis 1 是实体键，另一回事） | 做不了 | 做不了 | 否 |
| 充电上限（约九成）| 照搬（`install.sh code` 默认写成不限；想限就往 `charge-cv` 里写 4200） | 让 agent 重做：sysfs 路径 `wario_charger` 是这一代的，别的型号可能没有 | 做不了（推断） | 做不了 | 否 |
| 远程维护（SSH + Tailscale 用户态）[详](features/wifi-and-remote.md) | 改参数 | 照搬（推断） | 让 agent 重做 | 让 agent 重做 | 要（或者你自己的电脑） |
| 备份与救援 [详](features/backup-and-rescue.md) | 照搬 | 改参数 | 改参数 | 让 agent 重做 | 要 |
| 新书入库（电子书整理）[详](features/ebook-intake.md) | 改参数 | 同 | 同 | 同 | 要（NAS 侧程序） |
| **夜间模式：全局反色标志 + 月亮按钮**（保底做法）[详](features/night-mode.md) | 照搬 | 让 agent 重做（见第 2 节） | 不需要：官方有深色模式 | 不适用 | 否 |
| **夜间模式：夜间波形表** | **让 agent 重做一小步**：方法、工具、写入程序照搬；补丁必须从你这块屏自己的表生成，再改 `wf-night.sh` 里的两个指纹（见第 2 节和 [install.md](install.md) 第 6 节） | **让 agent 重做**（必须在你的机器上重新生成，不能用我们的补丁） | **做不了 / 不需要** | 做不了 | 生成可在任何电脑上 |
| **夜间模式：原生阅读器换刷法（night-reader）** | 照搬 | 让 agent 重做 | 不需要 | 不适用 | 否 |

### 表里几条要多说的

- **"同代 Kindle"一栏是最不确定的。** 按社区的分法，Voyage 和 PW2 / PW3 / KT3 / Oasis 1 都是 Cortex-A9 一代、用同一类 `mxc_epdc_fb` 驱动，所以我们推断：窗口系统（X + 窗口管理器 awesome）、lipc、appmgrd 这套结构类似。但"类似"不等于"同一个属性名、同一个路径"，连固件小版本不同都可能变。**我们没有任何一台别的机器做过验证。**
- **需要固件 5.13.6 的只有"顶栏换装"这一项**（而且改的是简体中文的资源表），其他功能不靠固件包的内容，只靠系统服务接口。
- **"照搬"不等于"有人照搬过"**：到现在只有一台设备，也没有在一台重置过的机器上从头装过。还没做、没验证的清单在 [ROADMAP.md](../ROADMAP.md)。
- **服务器那一列**：没有服务器也能用的是——顶栏、直开、常驻、kindleui、夜间、压感键、阅读时间。要服务器的是"书从哪里来、划线往哪里去"。你可以只装设备侧，不装服务器侧。
- **地址和路径**写死在哪里，见第 3 节。

## 2. 夜间波形表：哪些是这台设备特有的

这是最容易被误当成"通用技术"的一块，所以单独讲。机制本身见 [night-mode.md](features/night-mode.md) 和 [waveform-anatomy.md](features/waveform-anatomy.md)；风险见 [risks.md](risks.md) 第 3 节。

一句话原理：不让驱动把画面反色，而是让屏幕的波形表自己"黑白对调"（新表[逻辑 s→d] = 原厂表[实际 30−s → 30−d]）。系统照常画白底黑字，屏上是黑底白字。

### 哪些东西是这台设备特有的

| 东西 | 为什么特有 | 在你的机器上怎么查 |
| --- | --- | --- |
| **波形表本身** | 是面板厂按这块面板、这个批次标定的数据。我们生成的补丁只对 `md5 = d9dc80b9…`（`wf-night.sh` 里的 `STOCK`）这一张原厂表有效；**面板厂的数据不随仓库发布**，你必须从自己的机器上取、自己生成 | `md5sum < /proc/eink/waveform/data`；取回用 [tools/kindle-wf-dump.sh](../tools/kindle-wf-dump.sh) 的思路（只读） |
| **表的格式** | 我们解的是内核展开后的格式（48 字节头 + 温度分界 + 缓冲区；每个模式每个温度段 8 字节帧数 + 每帧 1024 字节，32×32 个格子，2 位一格）。不是压缩的 .wbf。别的内核代可能不同 | `python3 tools/kindle_waveform.py info 你的文件`；解不开就停 |
| **5 位还是 4 位灰度** | Voyage 的表是 32 级（0 黑 … 30 白，29 / 31 是 REAGL 清理用的特殊级）。有的机型是 16 级，"30 − L"对调的公式要改 | `kindle_waveform.py info` 看维度；帧数能被整除、净驱动矩阵反对称是我们用来确认"解对了"的检查 |
| **表在内存里的位置** | 读 `/sys/devices/platform/imx_epdc_fb/mxc_epdc_wvaddr`，我们这台是 `0x81800000`，经 `/dev/mem` 写。程序要求它是 `0x` 开头的十六进制、整张表落在 `0x80000000–0xA0000000`（这台机器 512 MB 内存）里 | `cat` 该文件；比较那块物理内存和 `/proc/eink/waveform/data` 去掉头之后是否逐字节相同 |
| **`/dev/mem` 能写** | 这台内核没开 STRICT_DEVMEM。新内核通常开了，写不进去 | 只读试：`wf-apply.lua status 补丁文件`（不写任何东西）|
| **没有 PW4 那种 `reload` 入口** | PW4 一类的机器可以往 `/proc/eink/waveform/source` 写 `reload` 让内核从 `/mnt/wfm/...` 重新载入（公开项目有记载）；Voyage 这条路在我们的探查里不可用（文件只读） | `ls -l /proc/eink/waveform/` ；**不要**在没查清之前往里写 |
| **模式编号** | GC16 / GL16 / REAGL / REAGLD 在这张表里的编号和"GL16、REAGL、REAGLD 三张逐字节相同"的现象是这台的；`gl16inv` 在这台只是 `gc16` 的别名（没有真正的反色专用表） | `cat .../mxc_epdc_waveform_modes` |
| **REAGL 清理标记** | 驱动给"刚擦掉的字旁边的像素"打 29 / 31 标记，这是我们用"诊断表"（把被标记像素推成白并留着，拍照）在这台上确认的。别的内核代是否同样打标记，**没有依据** | 复现我们的诊断：生成一张把 29 / 31 推到明显颜色的表，翻两页拍照 |
| **温度段、帧数** | 我们只在 24–27 ℃ 这一段（26 ℃ 左右）看过效果；表里 14 个温度段，别的段没看 | 在你常用的温度下自己看 |
| **自编的清理序列** | 那一小段（每次净往黑 3–6 帧，随温度段不同；24–27 ℃ 是 5 帧）是我们自己编的，不是原厂标定的；对你的面板是否合适，没有依据 | 见 [risks.md](risks.md) |

### 在你的设备上要做的核对（顺序固定，任何一步不对就停）

1. 只读取表：`cat /proc/eink/waveform/data > 副本`（写到临时文件再改名，成功了才算）。
2. 用 `kindle_waveform.py info` 确认能解、结构合理。解不开 = 这条路对你的机器不成立，停。
3. 确认 `mxc_epdc_wvaddr` 处的物理内存和 `/proc/eink/waveform/data` 去头后逐字节相同（`wf-apply.lua` 先全部比对再写，就是靠这个）。
4. 用 `night_waveform.py gen` 生成并跑它自带的自检（我们这台是 1096 项），`patch` 出补丁。
5. **先拿原厂文件的副本演练**：`wf-apply.lua` 支持把"设备"换成一个普通文件、给出表在文件里的起点，走完全相同的路径。我们先在副本上换过去、换回来，起点给错、补丁截断都被拒绝了，才碰真内存。
6. 在真机上换表，之后立刻拍照看效果；有问题 `wf-night.sh off`，不行就重启（重启后内核重新加载原厂波形；开机时具体从哪一份文件装入我们没查清，见 [waveform-anatomy.md](features/waveform-anatomy.md) 第 4 节）。

### 更新的型号不需要它

Oasis 2/3、PW4 之后的 Kindle 已经有官方深色模式，波形文件里带夜间专用的表（GLKW16、GCK16 等）和驱动里的配套处理。我们的调研也没有找到那些表的公开内容；而"把别的机器的夜间表搬到 Voyage 上"我们明确**没有做也不建议做**：波形是按面板标定的数据。反过来也一样：我们的补丁不能用到别的面板上。（这是对公开资料的转述，出处见 [waveform-anatomy.md](features/waveform-anatomy.md) 第 8 节；我们没有自己的新机器可以验证。）

## 3. 写死在代码里的环境

仓库里**没有脱敏**，主人的地址和路径原样在里面。你要用，就得改下面这些。下面按新目录布局列出。

### 地址

| 内容 | 值 | 在哪里 |
| --- | --- | --- |
| NAS 局域网地址（只读数据服务 8490） | `192.168.1.2` | `device/core/fetch.sh`、`device/core/push.sh`、`device/core/sync.sh`（变量 `LAN` / `NAS`）；`server/kindle_feed.sh`（`serve 192.168.1.2 …`）；`server/kosync_books.py`（8083 书库）；`server/kindle-ssh`（过滤自己的访问日志） |
| NAS 的 Tailscale 地址 | `100.93.205.123` | `device/core/fetch.sh`、`device/core/push.sh`（变量 `TS`）；`server/kindle_feed.sh`（第 5、24、26 行附近）；`install/重装手册.md` |
| Kindle 的局域网地址（兜底） | `192.168.1.155` | `server/kindle-ssh`（最后的兜底）、`server/kindle-when-online`（探测列表和 `last_ip`）、`device/rescue/on-contact.sh`（间接，用 `kindle-ssh`） |
| Kindle 的 Tailscale 地址 | `100.87.231.2` | `server/kindle-when-online`（探测列表） |
| 端口 | 8490（数据）、8491（kosync）、8083（书库）、2233（Kindle 上的 SSH）、2222（KOReader 自带 SSH） | `device/core/*.sh`、`device/core/agent.sh`（2233 和 `iptables` 放行）、`server/kindle_feed.sh` |

### 用户名和路径

| 内容 | 值 | 在哪里 |
| --- | --- | --- |
| NAS 用户主目录 | `/volume1/homes/JamesNolan17`（`H=`） | `server/feed_gen.py`、`server/clippings.py`、`server/kosync_books.py`、`server/kindle_feed.sh`、`ebook/intake.py`、`ebook/autofix.py`、`ebook/covers.py`、`ebook/verify_kindle_file.py`、`server/ebook-library.compose.yaml` |
| NAS 上的管理目录 | `~/nas-admin/`（`bin/`、`state/kindle/`、`logs/`、`kindle-feed/`、`archive/`） | `server/*`、`device/core/backup.sh`（说明）、`device/rescue/on-contact.sh`、`tools/kindle-wf-dump.sh` |
| 书库、同步目录 | `~/Books/书库`、`~/Books/Kindle同步`、`~/Books/新书丢这里` | `server/feed_gen.py`、`server/ebook-library.compose.yaml`、`device/core/sync.sh` |
| 卷名 | `/volume1`、`/volume2`、`/volume4`（"一号盘 / 二号盘 / 红盘"） | `server/feed_gen.py`（只用于已不再显示的仪表盘数据） |
| Kindle 上的目录 | `/mnt/us/claude/`（变量 `D`）、`/mnt/us/koreader/`、`/mnt/us/documents/NAS` | 几乎所有 `device/` 下的脚本。这是 Kindle 的标准位置，一般不用改；想换目录就全仓库替换 `/mnt/us/claude` |
| Python 版本 | 3.8，只用标准库 | `server/*.py`（别的版本通常没问题，但没试过） |

### 设备侧特有的数字（换机型必看）

| 内容 | 在哪里 |
| --- | --- |
| 屏幕 1072×1448；`/dev/fb0` 一行 1088 字节 | `device/core/toast.sh`、`device/ui/wf-init.lua`、`device/ui/topbar.lua`（提示条和显存相关代码）；`device/core/tap.sh`（触屏坐标） |
| 触屏 `/dev/input/event1`；压感键 `/dev/input/event2` 键码 109 / 104 | `device/core/tap.sh`、`device/core/key.sh` |
| 充电器 sysfs `/sys/devices/system/wario_charger/wario_charger0/cv_prm` | `device/core/agent.sh` |
| 顶栏窗口名 `N:searchBar`、1072×106，K 徽标位置 (588,17) 50×50、月亮 (962,3) 108×100 | `device/ui/topbar.lua`、`device/ui/topbar-icons.lua`、`device/ui/make_topbar_icons.py` |
| 系统程序包指纹（固件 5.13.6） | `device/ui/orig.md5`、`device/ui/new.md5`、`assets/system-ui-fw5.13.6/` |
| 波形表指纹、补丁 | `device/ui/wf-night.sh`（`STOCK` / `NIGHT`）、设备上的 `wf/night.patch`（**不在仓库里**） |
| 封面缩略图 330×504，角落 ✓ 和 ⋮ 的避让区域（约 62 px） | `server/feed_gen.py`、`server/cover_enh.py`、`device/covers/` |
| Tailscale 的 ACL | 主人在 Tailscale 后台设：Kindle → NAS 只开 8490 和 8083；NAS → Kindle 只开 2233。**你要按自己的网络重新设** |

## 4. 完全做不了的

- **非 Kindle 设备上的设备侧部分**（顶栏换装、原生阅读器接续、锁屏、小管家）：它们全部建立在 Kindle 的 lipc / appmgrd / upstart 之上。Kobo 等设备可以借用的是**思路**（写一个常驻脚本、用一个状态文件驱动、服务器侧的划线和书库处理），不是代码。
- **新 Kindle 上的自编波形**：多数没有可写的 `/dev/mem`，表的格式和驱动我们没见过；而且它们已有官方深色模式。
- **原生阅读器夜间的"完美"版本**：我们的自编表是"基本完美"（机主实拍的原话），不是 E Ink 标定的夜间表；真正的夜间表我们没找到公开的。
- **原生界面的官方深色模式**：这个固件里有它的入口（窗口管理器的 `epdcMode` 属性），但没有实现。设备能力表里没有任何和夜间 / 反色有关的项；显示库里对应的函数是个空壳，只打一句日志 `called for device where nightmode feature is not available` 就返回。没有可以打开的开关（细节见 [night-mode.md](features/night-mode.md) 第 1 节）。
- **KOReader 读 AZW3 的完美度**：靠第三方插件，不是我们写的。
- **没有越狱的设备**：全部做不了。越狱方法和各型号现状经常变，请看 [kindlemodding.org](https://kindlemodding.org/) 的当前说明，不要信本文的任何"现在能越狱"的暗示（本文没有这么说）。

## 5. 小结：给你自己的 agent 的建议顺序

1. 先读 [agent-guide.md](agent-guide.md)，把规矩定下来。
2. 只读摸底：上面第 0 节的命令，加 `docs/install.md` 里的 `install.sh check`。
3. 先装**低风险、纯文件**的部分（小管家的同步、封面、划线归档），在测试书上验证。
4. 再碰系统层的（顶栏、直开、常驻）：一项一项来，每项先确认回退办法在手边。
5. **最后**才考虑夜间波形表，而且要读完 [risks.md](risks.md) 第 3 节。
