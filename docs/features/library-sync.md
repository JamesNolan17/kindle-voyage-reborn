# 书库同步：Kindle 和家里服务器怎么对话

Kindle 平时 Wi-Fi 是关的（原因见 [wifi-and-remote.md](wifi-and-remote.md)），只有机主点"同步"那十几秒才上线。所以同步协议的设计前提是：**Kindle 主动来拉，一次说完，说完就走**；服务器永远不去敲 Kindle 的门。

一次同步能做的事：拉新书、删被撤回的书、取锁屏句子和封面缩略图、上传划线、顺便告诉 Kindle"现在有人要连你"（hold）。协议极简：服务器放一个目录，Kindle 用 `wget` 取几个固定名字的小文本文件，再按里面的清单取书。

```mermaid
flowchart LR
  subgraph NAS["家里服务器"]
    L["书库 Calibre-Web-Automated<br/>EPUB 和 AZW3"] -->|"export_books 硬链接"| F["Kindle同步 文件夹"]
    F --> G["feed_gen.py 生成清单"]
    G --> D[("kindle-feed 目录<br/>books.txt removed.txt<br/>hold.txt covers.txt<br/>quotes.txt dash.txt<br/>covers 和 books 两个子目录")]
    D --> H["feed_server.py，端口 8490<br/>只读，外加 3 个固定上传口"]
  end
  subgraph KV["Kindle"]
    S["sync.sh"] -->|"wget，局域网优先"| H
    S -->|"PUT 到 /up/ 下的固定名字"| H
    S --> M["Kindle 上的 documents/NAS 目录"]
  end
```

---

## 1. 服务器这一侧

### 1.1 投喂循环（`server/kindle_feed.sh`）

一个常驻 bash 循环，每分钟一轮。用 `flock` 保证只有一个实例（锁文件的句柄传给子进程会让"主循环被结束后锁还被 `sleep` 占着"，所以所有子进程都用 `9>&-` 关掉这个句柄）。每轮按顺序做：

1. 确保两个 HTTP 服务在跑：8490（下面 1.2）和 8491（第 6 节的进度同步），各在局域网地址和 Tailscale 地址上起一个进程，哪个地址上没人监听就补起哪个；
2. `ebook_autofix.py`：新书自动整理（见 [ebook-intake.md](ebook-intake.md)）；
3. `kindle_clippings.py`：划线归档，来源没变就什么都不做（见 [clippings.md](clippings.md)）；
4. `kindle_feed_gen.py`：生成清单；
5. 每 10 轮（`n % 10 == 0`）才做的：完整模式（天气等）、`ebook_covers.py auto`（给没封面或封面太小的书自动找图）、`kindle_kosync_books.py`；其余 9 轮走 `quick` 模式（只收书、送书、更新清单）。

NAS 开机时由开机任务在 2 分钟后以普通用户启动它（步骤 528），不是 root。

### 1.2 HTTP 服务（`server/feed_server.py`，端口 8490）

Python 3.8 标准库，`ThreadingHTTPServer`，同时监听局域网地址（`192.168.1.2`）和 NAS 的 Tailscale 地址（`100.93.205.123`），各起一个进程。

- **只读**提供 `~/nas-admin/kindle-feed` 这一个目录（`books` 是软链接到 `~/Books/Kindle同步`）。**局域网内不设密码**。
- **只收三个固定名字的上传**，`PUT /up/<name>`：

  | 名字 | 上限 | 用途 |
  | --- | --- | --- |
  | `clippings.txt` | 16 MB | Kindle 的"我的剪贴"原文件 |
  | `status.json` | 64 KB | 留给将来的阅读进度接力，目前没有人用 |
  | `kindle-data.tgz` | 32 MB | 充电时的个人数据备份包，见 [backup-and-rescue.md](backup-and-rescue.md) |

  上传写到**另一个目录** `state/kindle/up/`（不在对外提供的目录里，所以传上来的东西不会被再发出去），先写 `.part` 临时文件再改名；`Content-Length` 缺失或超限回 413；名单之外的名字、`..` 路径都回 404。传上来的东西只当数据解析，不执行。收到 `clippings.txt` 立刻触发一次划线归档，这样 Kindle 在**同一次同步里**就能把整理好的版本取回去。
- 这个"上传口不认证、靠固定名字 + 大小上限 + 备份包逐文件核对"的设计，是步骤 543 当场选的：Kindle 没有别的办法把东西交给 NAS，而"NAS 用 SSH 去拉"在 Kindle 每小时只上线十几秒的情况下赶不上。代价是 NAS 上多了一个能写文件的入口。
- 测试：`tests/test_feed_server.py`，起真进程、真的 HTTP 上传，2026-11-28 重跑 41 项全过（含坏包返回 422、名单外名字被拒）。

### 1.3 清单怎么生成（`server/feed_gen.py`）

| 函数 | 产出 / 作用 |
| --- | --- |
| `import_books()` | 把"送上门"的书收进书库入库目录：机主在 Telegram 发来的文件（收件夹）、搜索机器人的下载目录。收过的记在 `imported.txt`（路径\|大小）。刚写完不到 45 秒的、小于 4096 字节的不收 |
| `export_books()` | 书库里每本书的 AZW3（没有就 MOBI / PDF）**硬链接**进 `Kindle同步`；维护 `exported.json`（书库相对路径 -> 送出去的文件名）；发现改名 / 删书，撤回旧文件并写 `removed.txt` |
| `write_covers()` | 封面缩略图 `covers/<文件名>.jpg` 和 `covers.txt`，见 [covers.md](covers.md) |
| `hold_file()` | 保证 `hold.txt` 一直存在；值为 1 超过 6 小时自动改回 0 |
| `quotes_file()` | `quotes.txt`，锁屏句子，见 [lockscreen.md](lockscreen.md) |
| `write_dash()` | `dash.txt`（天气、磁盘占用等仪表盘数据，只在完整模式生成） |
| `write_books_list()` | `books.txt`：每行 `大小\|网址编码名\|原名` |

**为什么不让 Kindle 直接看书库**：书库（Calibre-Web-Automated）的目录结构、文件名（改书名会变）都不是给 Kindle 设计的。`Kindle同步` 是一层稳定的"交接区"，可以人为冻结、拦截、撤回。

**放行闸门**（`export_books()` 里的 `ready()` / `waiting()`）：新书要先等自动整理检查过才送（免得 Kindle 先拉一版没整理的、几分钟后又被换掉、阅读位置丢了；整理程序没装或这本书等了 20 分钟还没被检查就照常送）；机主在 Telegram 发来的书还要等"放行"（12 小时没人放行自动放行）。详见 [ebook-intake.md](ebook-intake.md)。

---

## 2. Kindle 这一侧（`device/core/sync.sh`、`fetch.sh`、`push.sh`）

### 2.1 怎么连：局域网优先，Tailscale 兜底

`fetch.sh 路径 存到哪`：

1. 先走局域网（`wget -T 6`）。
2. 局域网没取到时，**用一个一定存在的小文件（`hold.txt`）判断是"这个文件不存在"还是"根本不在家"**（`wget -T 4`）：在家 -> 直接返回失败，不为一个不存在的文件去启动 Tailscale；不在家 -> 写 `/tmp/claude-away`，**5 分钟内**直接走 Tailscale，不再每个文件白等局域网超时。
3. 启动 Tailscale（`tailscale/start.sh`），最多等 25 秒它起来，然后 `http_proxy=http://127.0.0.1:1056 wget -T 25` 访问 `100.93.205.123:8490`。

这是步骤 545 的改进：不在家时一次同步十几个文件，每个都先白等 6 秒局域网超时，约 40 秒；改后不在家的同步首次 15 秒、之后 4 秒。同一个步骤里发现的另一个问题：在家时一个不存在的文件（没封面的书）会让它每次同步都去启动 Tailscale。

`push.sh 本地文件 名字 [秒数]` 同理：局域网 `curl -T`（带 `-H "Expect:"` 避免 100-continue），不行再走代理；默认 30 秒时限，备份包给 150 秒（`backup.sh` 调用时带的）；走 Tailscale 那一程时限加倍。

### 2.2 一次同步按顺序做什么（`sync.sh`）

```mermaid
sequenceDiagram
  participant K as Kindle sync.sh
  participant N as NAS feed_server
  K->>K: mkdir /tmp/claude-sync.lock 抢锁
  K->>N: GET books.txt
  loop 每本没拉过的书
    K->>N: GET books/编码名，先存成 .part
    K->>K: 大小对上才 mv 成正式文件，记 synced.txt
  end
  K->>N: GET removed.txt
  K->>K: 删文件和它的 .sdr，记 removed.done
  K->>N: GET hold.txt
  K->>K: 是 1 就 touch keep-wifi
  K->>N: GET quotes.txt
  K->>N: PUT /up/clippings.txt（内容变了才传）
  N->>N: 立刻跑划线归档
  K->>N: GET clippings-clean.sig 和 clippings-clean.txt
  K->>K: 指纹对得上才换掉 My Clippings.txt
  K->>N: GET covers.txt 和需要更新的封面图
  K->>K: 覆盖 cc.db 里登记的缩略图文件
  K->>K: 有新书就 doFullScan，25 秒后补一次封面
  K->>K: 后台跑 covers/apply.sh
  K->>K: 结果写 /tmp/claude-sync.result
```

要点：

1. **抢锁**：`/tmp/claude-sync.lock` 是一个文件夹（`mkdir` 抢，重启即清空）。已有一个在跑就等它跑完后退出（最多等 600 秒），不另跑；锁超过 20 分钟算上一个死了，接手；退出时（含被信号打断）放锁。`sync.sh thumbs`（只补封面）不走锁。
2. **拉新书**：每行 `大小|编码名|原名`，`synced.txt` 里记了 `大小|编码名` 的跳过。下载到 `/mnt/us/documents/NAS/.part`，**大小对上才改名**。用户在 Kindle 上删掉的书不会被拉回来（因为 `synced.txt` 记着）。
3. **书已经有、NAS 出了新版，而此刻原生阅读器在前台** -> 这次不换（记在 `/tmp/claude-deferred-books`），免得把正在看的文件从底下抽走；下次不在看书时再换。
4. **撤回**：取 `removed.txt`，逐行：文件名里带 `/` 或以 `..` 开头的拒绝；在 `removed.done` 里的跳过；否则删文件**连同 `<名>.sdr` 整个文件夹**。
5. **hold**：`hold.txt` 第一个字符是 `1` -> `touch keep-wifi keep-by-hold`（`keep-wifi` 两小时内有效，每次同步续一次）；变回 0 -> 撤销由它放的标记。
6. **划线**：`documents/My Clippings.txt` 的指纹（`大小-md5 前 16 位`，记在 `clip.sig`）变了才上传。上传后若 NAS 整理出了新版本（`clippings-clean.sig` 的内容是"整理时用的那份的指纹|整理后的指纹"），**只有 Kindle 上这份和整理时用的那份一模一样（期间没有新划线）才换**：新文件先拷到同一分区的临时位置并核对指纹 -> 备份到 `clip-backup/`（留最近 10 份）-> 最后一刻再确认 Kindle 上那份没变 -> `mv` 顶替。刚上传的话最多等 12 秒（`i < 6`，每次 `sleep 2`）让 NAS 整理完。
7. **封面**：见 [covers.md](covers.md)。
8. **`doFullScan`**：有新书时让原生书库重新扫描；扫描会把封面换回占位图，所以 25 秒后用本机缓存再补一次（不联网）。
9. **`covers/apply.sh`**：每次同步完在后台补一遍主页上的自定义项，见 [system-ui-buttons.md](system-ui-buttons.md)。

结果写在 `/tmp/claude-sync.result`：`fail`（没连上 NAS）或 `新书数 划线是否上传(0/1)`，小管家按它组织底部提示条的文字。

> 同步脚本里 NAS 的地址（`192.168.1.2`、`100.93.205.123`）是写死的，因为这是一个个人项目；换环境要全局替换，见 [../porting.md](../porting.md)。

---

## 3. 删除和改名的传播，以及 `removed.txt` 陷阱

书库里每本书的导出文件名由书库决定。机主在书库里改书名、换格式、换正文，导出文件名就可能变。`export_books()` 的做法：

- 书库里**现在没有**的旧文件（`state[rel]` 里有、`current` 里没有）：从 `Kindle同步` 删掉，并**追加**写进 `removed.txt`；
- 同名的新文件马上会补上的，不写；
- 保险：**找不到书库的 `metadata.db`，或一次要撤回超过 3 本，什么都不删**；
- `removed.txt` 只追加不清空；Kindle 靠 `removed.done` 保证每个名字只处理一次。

**陷阱**：Kindle 收到撤回清单就会**删书和它的 `.sdr`（划线和阅读位置都在里面）**。任何导致导出文件名变化的操作都可能触发：书库里改书名、换格式、重新转换、给这本书加进"不导出"名单。步骤 593 审查时特别查了一次：把《撒哈拉》进 `no-export` 后旧文件名有没有被写进 `removed.txt`（没有；`removed.txt` 自 11-26 没变）。

对付它的三样东西（前两个是 `~/nas-admin/state/kindle/` 下的 JSON 名单，第三个是手工改 `kindle-feed/removed.txt` 本身）：

| 文件 | 内容 | 效果 |
| --- | --- | --- |
| `no-export.json` | 书号列表 | 留在书库里，但不送去 Kindle（旧版本、参考版本放这里）。**注意**：已经送过去的书，加进名单后旧文件名会被"撤回" |
| `export-frozen.json` | 导出文件名列表 | 名单里的文件，书库重写了、甚至文件暂时没了（换正文时旧格式会先被删），都不动 `Kindle同步` 里那份、不写 `removed.txt`。换完把名字去掉 |
| `removed.txt`（手工） | 一行一个文件名 | 手工清理：步骤 605 换书时，发现 `removed.txt` 里留着上一次换书遗留的同名行，如果 Kindle 还没处理，这次同名的新书刚下载完会被它删掉，所以先把这一行去掉（原样留 `.pre-step605`） |

**规矩**：给读过的书换正文，先冻结导出，再换书库里的文件，用换书脚本在 Kindle 上一次性换书加换划线记录，最后解冻。完整流程见 [clippings.md](clippings.md) 第 8 节（给读过的书换正文）。

---

## 4. 事故：两个 `sync.sh` 同时跑（步骤 600/601）

11-27 18:12，机主说"数量不对"。NAS 的访问日志显示 18:12:19 和 18:12:32 各有一次取书单，之后两路请求交错：Kindle 上**同时跑了两个 `sync.sh`**（多半是机主点的那次，加上小管家"无线一开就替你同步"的那次；当时脚本没有防重入）。两边往同一个临时文件 `.part` 里下载：《送你一匹马》《万水千山走遍》《温柔的夜》《我的宝贝》第一轮没拉成，另有的被两边同时写坏。

- 补救：写了 `server/kindle-verify-books.sh`：等 Kindle 上正在跑的同步跑完 -> 逐本比对指纹（Kindle 上的 vs `Kindle同步` 里的）-> 缺的、坏的（而且**从没打开过**，没有 `.sdr`）从 `synced.txt` 去掉并重拉；打开过的坏书不删、只报出来。逐本核对结果："一致 14 本、缺 1 本（《亲爱的三毛》）、坏 1 本（《雨季不再来》）"，重拉后 16 本全部一致。
- 根治：步骤 601 给 `sync.sh` 加锁（上面第 2.2 节第 1 点），`tests/test_sync_lock.sh` 真的同时起两个 `sync.sh`，每本书只拉一次、第二个让开、锁不残留、过期锁被接手，2026-11-28 重跑 13 项全过。**测试是在容器的 sh 里跑的，不是 Kindle 的 BusyBox ash**，所以装上真机后又实际同时起两个同步试了一次，行为一致。
- 核对脚本第一次真机运行暴露三个毛病：文件名里连续两个空格的被 `awk` 重拼字段并成一个空格，误报"缺"；循环里的 `ssh` 吃掉了循环的标准输入，只处理了第一本；刚上线时 Kindle 自己的同步还没开始，"等同步跑完"等了个空。
- 同一晚的另一个教训：守候脚本挂着的时候我在原地改了它要跑的脚本，bash 读到半新半旧的文件，跑完"核对书"就报语法错退出。此后规矩：要改先停守候，写到临时文件再改名。

## 5. 另一个自己造成的 bug：NAS 换了封面 Kindle 不更新（步骤 587）

步骤 570 把"写缩略图"改成函数时，**弄丢了"取 `covers.txt`"那一行**。Kindle 的清单停在 11-26 23:13，NAS 换了封面它不知道，一直用本机缓存的旧图。机主早上选的 3 号封面在主页上一直没换，才查出来。现在 `sync.sh` 保留这一行（取不到时沿用旧清单、不清空），并有 `tests/test_sync_thumbs.sh` 兜着（用修之前的版本跑会失败 5 项；2026-11-28 重跑 9 项通过）。

---

## 6. KOSync 进度同步服务（目前没有客户端在用）

`server/kosync_server.py`（端口 8491）+ `server/kosync_books.py`：KOReader 进度同步协议的自己的实现。

**为什么自己写**：书库（Calibre-Web-Automated）自带的 `/kosync` 只认它自己的登录方式（HTTP Basic，配它自己的 KOReader 插件），标准客户端（请求头 `x-auth-user` / `x-auth-key`）连不上（2026-11-26 实测 401）。而且以后想把 Kindle 原生阅读器的位置换算后写进来，自己的服务才好动。

- 接口和官方 koreader-sync-server 一样：`POST /users/create`、`GET /users/auth`、`PUT /syncs/progress`、`GET /syncs/progress/<document>`、`GET /healthcheck`。
- 只存密码的 md5（协议如此，客户端发来的就是 md5）；**只允许有第一个账号**（注册，或没有账号时第一次登录即注册），之后自动关门；要再开，放 `allow-register` 文件。
- `kosync_books.py` 照 KOReader 的 `util.partialMD5` 给书库里每个文件算指纹（隔着越来越大的间距取 12 小块、每块 1024 字节算 md5），存成"指纹 -> 哪本书"的表，每 10 分钟更新。手机经 OPDS 下载的 EPUB 和书库里存的不是同一份（书库下载时改写 `content.opf`），所以每本 EPUB 记"书库版 / 下载版"两个指纹。
- 每个请求都记进 `requests.log`（不含密码），为了等手机第一次连上时看清客户端到底发什么格式。
- **没验证**：Readest 实际能不能连上、它发的指纹和算出来的是否一致、进度是什么格式——都要等机主在手机上配一次。Kindle 这一头（把原生阅读器位置报上来）**没做**。算法是照 KOReader 源码写的，是否和手机阅读器实际发来的一致，记录里写的是"要等第一次同步后对一下"。

---

## 7. 没验证 / 局限

- 局域网内 8490 的只读服务和划线网页不设密码。
- 在外面经 Tailscale 的完整同步，专门测过的只有一次（步骤 545：11-26 12:19，手机热点，走的是中继 peer relay，109-321 ms，直连没建立）。之后在外面经它连过几次（步骤 592、640），没有再逐项记录耗时和走的线路。
- 有的网络拦 Tailscale，这已经遇到过：2026-11-28 机主学校的 Wi-Fi 上，机主点了很多次同步，NAS 这边什么都没收到，换了网络才通（步骤 640；Kindle 屏幕上当时提示的是什么，日志没记）。见 [wifi-and-remote.md](wifi-and-remote.md)。
- KOReader 开着时原生的索引服务是停的，新书要等退出 KOReader 才出现在原生书库。
- "放行 -> 进 `Kindle同步` -> Kindle 拉到"这一整段，自制测试书没有走过（不想让测试书上机主的 Kindle）；真书走过多次。

## 8. 相关文件

`device/core/sync.sh`、`device/core/fetch.sh`、`device/core/push.sh`、`server/kindle_feed.sh`、`server/feed_server.py`、`server/feed_gen.py`、`server/kosync_server.py`、`server/kosync_books.py`、`server/kindle-verify-books.sh`、`tests/test_sync_lock.sh`、`tests/test_sync_clip.sh`、`tests/test_sync_thumbs.sh`、`tests/test_feed_server.py`。

## 相关文档

- [ebook-intake.md](ebook-intake.md)：一本新书在进 `Kindle同步` 之前经过的整理、选封面、放行。
- [covers.md](covers.md)：同步时顺带做的封面缩略图，为什么每次都要比对重写。
- [clippings.md](clippings.md)：上传的"我的剪贴"在服务器上怎么归档，以及换正文时怎样避开 `removed.txt` 陷阱。
- [wifi-and-remote.md](wifi-and-remote.md)：Wi-Fi 什么时候开、hold 开关、Tailscale 和远程维护。
- [backup-and-rescue.md](backup-and-rescue.md)：第三个上传口收的个人数据备份包。
- [../file-map.md](../file-map.md)：这里提到的每个脚本在服务器和 Kindle 上叫什么、放哪。
