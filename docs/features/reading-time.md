# 阅读计时：怎么记，怎么显示，以及怎么保证"我在调试"不算机主在读

锁屏最下面那一行写着"今天读了 20 分钟 · 近七天 1 小时 24 分"。机主的原话是"**我很在意这个数**"（步骤 621）：漏记和多记一样是错。这篇讲这个数的来源，以及这台机器上有个"另一个使用者"——常驻在服务器上的 AI 助手要远程调试——他在书里点来点去的那几分钟，怎么才能不算进去。

先把结论放在前面：

- **原生阅读器**：小管家每 30 秒看一眼，"屏幕亮着且前台是 `com.lab126.booklet.reader`"就累计，按天存成文件。
- **KOReader**：用它自己的阅读统计库 `statistics.sqlite3`，锁屏时直接求和。
- **调试冻结**：远程调试时，通过一个标记文件让两边都"在源头不记"。
- 这套冻结**不是一次做对的**：第一版在真机上漏了 120 秒；后来又出过一次"我的模拟点屏点进了机主的书、翻了二十多页"的事故，由此加了一道前台应用的保险。

---

## 1. 原生阅读器怎么计

`device/core/agent.sh` 主循环，每 30 秒一拍（节选，省略了各处的 `2>/dev/null`）：

```sh
pst=$(lipc-get-prop com.lab126.powerd state)          # active / screenSaver / ...
app=$(lipc-get-prop com.lab126.appmgrd activeApp)
frozen=0; if [ -f /tmp/claude-debug ] && sh $D/dbg.sh tick "$pst"; then frozen=1; fi
if [ "$pst" = active ] && [ "$app" = com.lab126.booklet.reader ] && [ $frozen = 0 ]; then acc=$((acc + 30)); fi
if [ $acc -ge 60 ]; then f=$D/reading/$(date +%F); echo $(( $(num reading/$(date +%F) 0) + acc )) > $f; acc=0; fi
```

- 文件是 `/mnt/us/claude/reading/<YYYY-MM-DD>`，里面一个数：当天累计的**秒数**。累计到 60 秒才落盘一次，所以重启会丢最多不到 60 秒。
- "在读"的定义很窄：屏幕是亮的、前台是原生阅读器。**停在主页、停在设置里、屏保里都不算**；KOReader 在前台时这一路不累计（它由第 2 节的统计库管）。
- 数字文件读取一律走 `num()`：空的、带别的字符的、多行的、超过 15 位的都用默认值，并去掉开头的 0。**原因**：这台机器的 `sh`（BusyBox ash）遇到坏算式（如 `$((08 + 1))`）会让**整个脚本退出**，状态文件里写坏一个数，小管家主循环就没了（2026-11-27 在真机上试过，见步骤 583）。
- 为什么是"从现在开始自己记"：Kindle 本机没有现成的阅读历史（`readingstreams.db` 是空的上传队列）。所以**最早的记录是 11-26 的**（步骤 530），再早的没有。

## 2. KOReader 怎么计

KOReader 自带阅读统计插件，数据在 `/mnt/us/koreader/settings/statistics.sqlite3` 的 `page_stat_data` 表。`draw.sh` 只做一条求和：

```sql
select coalesce(sum(duration),0) from page_stat_data where start_time >= <零点或六天前零点>
```

- "今天" = 原生文件 + KOReader 今天的和；"近七天" = 原生近七天（逐天文件，用 `date -d "@$(( now - i*86400 ))"` 找日期）+ KOReader 从六天前零点起的和。
- 不足 5 秒的页 KOReader 本来就不记。
- KOReader 的统计库不在、`sqlite3` 失败时，`onlynum` 回 0，**只算原生的、不报错**（`tests/test_debug_freeze.sh` 有这一项）。
- `draw.sh stat` 只打印"今天秒数 近七天秒数 其中 KOReader 今天秒数"，不画屏。调试前后各看一次，**数字不该因为调试而变**。

---

## 3. 调试冻结

### 3.1 怎么知道"我正在调试"

**选项**（步骤 621 当场取舍）：

1. 只要 SSH 连着就冻结：最省事，但管理员连着看日志、截屏时机主常常正在读（比如 11-27 傍晚），会把他真读的时间漏掉。**不选。**
2. **认"只有调试的人会用的动作"**：模拟点屏（`tap.sh`）、模拟翻页键（`key.sh`）、调试用的防屏保脚本（`nosleep.sh`）。机主自己用不到这三样，所以一出现就是调试。**选这个**，另给一个手动 `dbg.sh on|off`，给"不点屏就把书打开"的测试脚本用。
3. 分辨真手指和模拟触摸：要常驻监听触摸设备，复杂、费电。不做。

### 3.2 标记文件

`/tmp/claude-debug`（`dbg.sh` 维护）：

- **内容** = 这一段调试的开始时刻（秒）；
- **修改时间** = 最后一次调试动作的时刻。

`tap.sh`、`key.sh` 每用一次都 `touch` 它（没有就调 `dbg.sh on`）；`nosleep.sh` 一启动就开，运行期间每 10 秒碰一次（屏幕睡着时不碰）。

**结束**的三种方式：`dbg.sh off`；标记超过 10 分钟没人碰（`debug-grace` 文件里写秒数可改，默认 600）；屏幕睡了。后两种由小管家每拍调 `dbg.sh tick "$pst"` 时顺手收掉：冻结中返回 0，没在调试返回 1。

每收一段，在 `reading/debug-windows` 记一行"开始 结束"（只留 9 天）。收的时候先把标记改名"认领"，两个进程同时来收也只记一行。

```mermaid
stateDiagram-v2
  state "没在调试" as idle
  state "冻结中" as frozen
  [*] --> idle
  idle --> frozen: 用了 tap.sh、key.sh、nosleep.sh 或 dbg.sh on
  frozen --> frozen: 每次动作 touch 标记
  frozen --> idle: dbg.sh off
  frozen --> idle: 10 分钟没动作（tick 收掉）
  frozen --> idle: 屏幕睡了（tick 收掉）
```

### 3.3 冻结时两边怎么停

```mermaid
flowchart LR
  M{"标记文件 claude-debug<br/>新鲜吗"} --> N["原生阅读器<br/>agent.sh 每拍问 dbg.sh tick<br/>冻结中 acc 不增加"]
  M --> K["KOReader<br/>kindleui 插件每 10 秒看标记<br/>新鲜就调 onReadingPaused<br/>不新鲜就调 onReadingResumed"]
  N --> D["reading 目录下当天的文件不涨"]
  K --> E["statistics.sqlite3 不记这几页"]
  D & E --> L["draw.sh 只求和，不再扣除"]
```

- 原生：见第 1 节代码里的 `frozen`。真机验证：调试中原生阅读器几次在前台，计时文件一秒没涨（步骤 622 补上了步骤 621 没做的这项真机验证）。
- KOReader：`koreader/kindleui.koplugin/main.lua` 的 `debugCheck()` 每 10 秒看一眼标记；新鲜就调**阅读统计插件自己的"暂停"**（和锁屏时走的是同一个接口），调试期间翻的页不进统计库。统计插件每次从屏保醒来会自己"恢复"，所以醒来后 0.3 秒、4 秒各补看一次（`onResume`）。没有这个标记的机器上，这一段只是每 10 秒查一次文件是否存在。
- `nosleep.sh` 在 Kindle 上**独立运行**（`( nohup setsid sh /mnt/us/claude/nosleep.sh 90 > /dev/null 2>&1 < /dev/null & )`），`touch /tmp/claude-test-done` 或到时间结束，`trap` 保证无论怎么结束都把 `preventScreenSaver` 拨回 0 并 `dbg.sh off`。

### 3.4 走过的弯路：第一版"事后扣除"漏了 120 秒

步骤 621 的第一版思路是：`draw.sh` 算 KOReader 的时间时，按 `debug-windows` 里的时段，**把统计库里落在调试时段内的记录扣掉**（一条 SQL，重叠部分才扣）。离线测试 36 项全过，真机上第一次看似也对。

步骤 622 在真机上实测发现漏了：机主的书在 KOReader 里开着，管理员两次点亮屏幕，KOReader 把这段算成了他那一页的阅读时间，锁屏上"今天"多出 **120 秒**。原因：KOReader 对**暂停过的页**，记录里的"开始时刻"是往后挪过的（开始时刻 + 累计暂停时长），不等于真实钟点，所以按钟点和调试时段比对，对不上。反过来还可能把机主真读的时间扣掉。

改成"在源头不记"：KOReader 的页根本不进库，`draw.sh` 只求和。（现在 `draw.sh` 注释里还保留着这段说明；`debug-windows` 仍由 `dbg.sh` 记着，只作备查，`draw.sh` 不再读它。）

真机验证（步骤 622）：调试中开测试书、翻 3 页再翻回、退出——统计库里测试书的记录前后都是 13 条 851 秒；KOReader 日志有 `reading statistics paused`。清理：那条 120 秒的记录和测试书的全部记录已删（先备份）；`draw.sh stat` 回到调试前的三个数。

### 3.5 追溯扣除（只做了一次，是手工的）

机主 12:55："昨天的调试时间也扣掉。"对着小管家日志里"前台应用"的切换逐段分：11-27 的 11:15-11:30 之间原生阅读器在前台的 6 段（60+60+150+30+30+90 = 420 秒）是做顶栏按钮测试；其余是机主自己。原生计时文件和近七天合计都相应减去这 420 秒。**这次是按日志逐段数的，不是按比例估的**。11-26 的 3600 秒没动：那天还没有模拟点屏的工具，也不会用命令开书，阅读器在前台都是机主。KOReader 统计库里 11-27 没有记录（那天还没用它读）。

---

## 4. 事故：我点进了机主的书（步骤 635，2026-11-28）

背景：在做夜间时原生阅读器的新刷法（`night-reader.lua`），需要在原生阅读器里翻页看效果。我用命令打开测试书、截图确认后，用 `tap.sh` 一批批模拟"翻页"点屏。

**发生了什么**：测试书被关掉、屏幕回到主页，但我写的批处理脚本没有再看屏幕。第一下"翻页"点开了机主书架上的一本书，接着在里面翻了约 **28 页**（开头 -> 位置 #163，6%）。脚本自己打印了"前台 = home"，我看到了却没停。

这是当天第二次（上午点开过另外两本书）；"先截图、看了再点"的规矩我自己记着却没守。

**处理**：

1. 停止点屏。这本书的位置记录文件，我在被改写之前取到了原件（位置在开头、没读过），已原样放回；没有误触出划线；字号没变。
2. **白记了 180 秒阅读时间**：我解除调试冻结时那本书还开在前台，没人碰屏幕的 3 分钟被算成阅读。已改回，`draw.sh stat` 的三个数和开始前一致。
3. 试验脚本多写了一个窗口属性（`_NET_WM_NAME`），会让阅读器以后自己改标题失效；发现后删掉并核对。

**改进**：`tap.sh` 和 `key.sh` 加了 **`TAP_APP` 保险**：

```sh
if [ -n "$TAP_APP" ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" != "$TAP_APP" ]; then echo "前台不是 $TAP_APP，没点"; exit 3; fi
```

写成批的点屏脚本时必须带 `TAP_APP=应用名`，每一下都会查前台是不是它，不是就退出码 3、不点。实测在主页上带 `TAP_APP=com.lab126.booklet.reader` 点，被拒绝。

**更早的同类事故**（步骤 587，11-27）：我想用命令直接开书，URI 写法不对，屏幕上弹了"应用程序出错"；改成模拟点封面。后来已经在书里时又"点封面"，那一下落在页面上翻了一页（#9 -> #14）；翻回去后界面重启把这次翻页丢了，我第二次往回翻时没先看当前页，一下翻到了扉页（#3）并退出保存了。最后逐页截图核对，停在原来那页（#9 就在这一页里）。**动了机主的阅读位置两次。**

**这些事故合在一起定下的"界面测试规矩"**（[agent-guide.md](../agent-guide.md) 里有同一套）：点之前先核对前台应用；在书里做任何点按之前记下当前位置，翻页一步一截图；不要用命令直接打开书，点封面进；等机主连续几分钟没有触摸和按键再开始。**这些规矩每一条背后都有一次动了机主阅读位置或点到他正在操作的界面的记录。**

---

## 5. 局限（照实说）

- **忘了 `dbg.sh off`、屏幕又一直亮着**时，最后一次调试动作之后的 10 分钟里，机主自己的阅读也不计。所以收工必须 `off`（`nosleep.sh` 结束时会自动 `off`）。
- 不点屏、不开防屏保、只用命令把书打开的测试，要自己先 `dbg.sh on`，否则照计。
- 冻结开始前最后那一拍（最多 30 秒）可能已经记进去了。
- 调试的人把屏幕点亮到插件看到标记之间有零点几秒到几秒会计入（不足 5 秒的页 KOReader 本来就不记）。
- 原生阅读器计时的时间精度是 30 秒一拍、60 秒落盘；不是真正的"翻页级"统计。
- `dbg.sh` 不在（装坏了）时，小管家照常计时，不会因为它缺失而不工作。
- 真正"把原生阅读器开到前台、看着计时文件在冻结时不涨"的真机验证，步骤 621 当时没做，靠"在真机的 sh 上跑从 `agent.sh` 抠出来的那四行原文"顶替；步骤 622 里才补上。

## 6. 测试

`tests/test_debug_freeze.sh`：本次重跑 **29 项**全过（电脑上用 dash；也传到 Kindle 的 `/tmp` 用它自己的 sh 和 sqlite3 跑过，不碰真数据）。覆盖：`dbg.sh` 的 on / off / tick / status、标记写坏、时段文件有乱行、时段重复；小管家那几行从 `agent.sh` 原样抠出来跑；锁屏求和（含统计库不在）。步骤 621 时是 36 项，步骤 622 把"按时段扣除"那一节改写成"求和"后是 29 项。

第一遍在电脑上有 7 项失败：6 项是测试自己写得不对（开始和结束在同一秒），顺带发现 `dbg.sh` 对"同一秒开始又结束"记的日志是"读不出开始时刻"，不对，改成单独一句。

## 7. 相关文件

`device/core/agent.sh`（计时那一段）、`device/core/draw.sh`（`stat`）、`device/core/dbg.sh`、`device/core/tap.sh`、`device/core/key.sh`、`device/core/nosleep.sh`、`koreader/kindleui.koplugin/main.lua`（`debugCheck()`）、`tests/test_debug_freeze.sh`。

## 相关文档

- [lockscreen.md](lockscreen.md)：这个数显示在哪，锁屏那一行是怎么画的。
- [kindleui.md](kindleui.md)：KOReader 这边负责"暂停统计"的插件，它别的工作。
- [../agent-guide.md](../agent-guide.md)：界面测试规矩的完整版，交给自己的 agent 之前先读。
- [backup-and-rescue.md](backup-and-rescue.md)：`reading/` 目录和 KOReader 统计库怎么备份。
- [direct-open.md](direct-open.md)：不点屏就把书打开的那几条路，测它们要先手动 `dbg.sh on`。
- [wifi-and-remote.md](wifi-and-remote.md)：远程调试的人是怎么连进来的。
