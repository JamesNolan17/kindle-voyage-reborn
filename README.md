# Kindle Voyage Reborn

一台 2014 年的 Kindle Voyage。原生系统原样留着，补上它一直缺的几样东西：**夜间模式**、**和原生阅读器无缝衔接的 KOReader**、**和家里书库的自动同步**。

> 状态：只在**一台**设备上跑过——Kindle Voyage、固件 5.13.6、简体中文界面。文档里写"没实测"的地方，就是真的没验证过。

<table>
<tr>
<td align="center"><img src="assets/images/readme-home-after.jpg" alt="改造后的主页截屏" width="250"><br><sub>主页：顶栏多了"同步""KOReader"和月亮，封面统一</sub></td>
<td align="center"><img src="assets/images/readme-night-3-clean.jpg" alt="夜间模式下的原生阅读器，机主用手机拍的" width="250"><br><sub>夜间模式（机主实拍）</sub></td>
<td align="center"><img src="assets/images/readme-lockscreen.jpg" alt="锁屏截屏：灰度背景、一句划线、阅读时间" width="250"><br><sub>锁屏：自己划过的一句话 + 阅读时间</sub></td>
</tr>
</table>

---

## 改完之后，一天是这样的

**晚上关了灯，躺在床上。** 点一下顶栏右上角的月亮，主页、菜单、书页、锁屏一起变成黑底白字。翻页时黑底不跟着闪，上一页的字不留影子。亚马逊从没给这一代机器做过夜间模式；这里的做法是把屏幕自己的波形表读出来、解开，用原厂标定的数据重做了一张"黑白对调"的表。机主实拍后的原话："基本完美"。→ [夜间模式](docs/features/night-mode.md)

**在书架上点一本书。** 它直接在 KOReader 里打开，原生阅读器不再先闪一下；读完回书架、再点回来，约 2 秒。最初这一下要 17 秒、闪过五六个画面。→ [直接开书](docs/features/direct-open.md) · [常驻后台](docs/features/resident-koreader.md)

**打开之后，你可能没发现自己在 KOReader 里。** 顶栏、Aa 面板、"前往"、底部的翻页条，都是照着原生一格一格量出来重做的。昨天在原生阅读器里读到哪、划了哪几句，这边接着就是；在这边读的进度也会写回去。→ [仿原生界面](docs/features/kindleui.md) · [进度和划线](docs/features/reader-sync.md)

**按一下电源键。** 锁屏上是你自己划过的一句话，下面一行小字：今天读了多久，这七天读了多久。→ [锁屏](docs/features/lockscreen.md)

**回到家，往书库里丢一本新书。** 点一下"同步"：书到了 Kindle，封面是统一规格、在墨水屏上看得清的；你划过的线回到家里的档案，按书、按章节排好。不在家时走 Tailscale，一样能同步。平时 Wi-Fi 是关着的，电池不为它掉。→ [书库同步](docs/features/library-sync.md) · [封面](docs/features/covers.md) · [划线归档](docs/features/clippings.md) · [Wi-Fi 与远程](docs/features/wifi-and-remote.md)

**想再改点什么。** 对着手机说一句话，或者拍一张屏幕的照片发过去。上面这些，机主没有写过一行代码：是一个常驻在他家 NAS 上的 AI agent 做的——写脚本、上真机测、请另一个 agent 审查、把每一步和自己犯的错都记下来。这个仓库也是给你的 agent 准备的。→ [把它交给你自己的 agent](docs/agent-guide.md)

> 上面每一条后面都有"怎么做到的"和"哪里还没验证"。只想知道风险的话，直接看 [风险说明](docs/risks.md)。

## 为什么要折腾一台 12 年前的阅读器

> **机主的话：** 这台 Voyage 是妈妈送我的礼物，从初三一直陪我到现在，是唯一一个陪了我这么久的电子产品。后来我发现，它的屏幕到今天还是最好的那一档；Kindle 又退出了中国。与其买一台新的，不如动手把它改成最适合我的样子。
>
> 它里面其实是一台小 Linux 电脑：512 MB 内存、4 GB 存储。跑下面这些，够用。

> [!NOTE]
> **Fun fact：只看文字书的话，这块 2014 年的屏到今天还在第一档**
>
> - **300 ppi**。Voyage 是第一台用上 300 ppi 墨水屏的阅读器<sup>[3]</sup>；2024 款 Kindle Paperwhite 仍然是 300 ppi<sup>[4]</sup>，2025 年的行业评述仍说电子书阅读器的屏"停在 300 ppi"<sup>[3]</sup>。我们 2026 年 11 月搜了一轮，也没找到更高 ppi 的量产黑白阅读器（是"没找到"，不敢说"没有"）。
> - **纯平玻璃面板**，表面做了微蚀刻来防眩光<sup>[1]</sup>。
> - **7.6 毫米厚、180 克**<sup>[1][2]</sup>。2024 款 Paperwhite 是 211 克<sup>[4]</sup>（它的屏更大，7 英寸，不是同尺寸对比）。
> - **PagePress 压感翻页**：边框下面有力传感器，捏一下就翻页<sup>[1]</sup>。
> - **自动亮度**：前光按环境光自己调<sup>[1]</sup>。
>
> 新机器有它没有的东西（更大的屏、暖色前光<sup>[4]</sup>）。但对"纯文字阅读"这一件事，我们的看法是：它的硬件没有需要升级的理由。这是看法，不是评测结论。

<sub>来源：[1] [Amazon 2014-09-17 新闻稿](https://press.aboutamazon.com/2014/9/amazon-introduces-two-all-new-kindles)（300 ppi、flush glass front、micro-etched、7.6 mm、PagePress、adaptive front light；10 月发货）· [2] [MobileRead Wiki: Kindle Voyage](https://wiki.mobileread.com/wiki/Kindle_Voyage)（1448×1072、180 g）· [3] [The eBook Reader, 2025-07-15](https://blog.the-ebook-reader.com/2025/07/15/should-e-ink-release-higher-resolution-screens-for-ereaders/) · [4] [The eBook Reader, 2024-10-16](https://blog.the-ebook-reader.com/2024/10/16/new-12th-gen-kindle-paperwhite-specs-and-features-summary/)（7 英寸、300 ppi、211 g、暖光）· [5] [The eBook Reader, 2020-06-04](https://blog.the-ebook-reader.com/2020/06/04/kindle-dark-mode-which-kindles-have-it-and-how-to-get-it/) · [6] [The eBook Reader, 2021-10-07](https://blog.the-ebook-reader.com/2021/10/07/new-kindle-update-5-14-1-released-with-new-navigation-options-to-go-back/) · [7] [中国新闻网, 2023-07-02](https://www.chinanews.com.cn/cj/2023/07-02/10035258.shtml)</sub>

硬件没过时，过时的是软件。亚马逊给它的最后一版固件停在 5.13.6<sup>[6]</sup>。用到今天，痛点很具体：

| 痛点 | 具体是什么 |
| --- | --- |
| **没有夜间模式** | 官方深色模式只给了更新的机型（Paperwhite 4、Oasis 2 / 3 起）<sup>[5]</sup>，Voyage 一直没有。 |
| **原生阅读器和 KOReader 只能二选一** | 原生阅读器顺手，但功能就那些；KOReader 功能多，但界面陌生，书架、进度、划线都和原生各管各的。很多 Kindle 老用户因此不愿意用它。 |
| **自己放进去的书，主页上很难看** | 系统不用书里自带的封面，只给一张占位图；彩色封面转成黑白小图后，书名常和底色糊成一片。 |
| **没有亚马逊云的地方，传书和导出划线都靠插线** | 比如中国区，Kindle 电子书店 2023 年 6 月 30 日已停止运营<sup>[7]</sup>。 |
| **顶栏上有两个用不上的按钮** | goodreads 和商店。 |
| **锁屏不是自己的** | 只有系统自带的那几张壁纸。 |

这个仓库是上面每一条的解法，以及做出这些解法的完整过程。

<table>
<tr>
<td align="center"><img src="assets/images/readme-home-before-photo.jpg" alt="改之前的主页，机主用手机拍的" width="300"><br><sub>改之前（机主实拍）：goodreads、商店按钮，封面大小不一</sub></td>
<td align="center"><img src="assets/images/readme-home-after.jpg" alt="改之后的主页截屏" width="300"><br><sub>改之后（截屏）：同步、KOReader、月亮；封面统一规格</sub></td>
</tr>
</table>

## 这是什么

**不换系统。** Kindle 的原生主页、原生阅读器、书架都原样留着；越狱之后，在旁边加了一个 KOReader、一个常驻的小管家脚本，再加家里服务器（NAS）上的几个小服务，让两个阅读器读同一份书、接着同一个进度往下看。本项目自己的改动不刷固件、不写只读的系统分区：要改系统程序包时，是在内存里放一份改过的副本盖住原件，重启即还原。

**它是一个 AI agent 在机主指挥下做出来的。** 2026 年 11 月 25 日深夜到 28 日，一个常驻在机主家 NAS 上的 AI 助手（Claude）做完了这里的全部东西。分工是这样的：

- 机主在 Telegram 上用语音和照片提要求、看屏幕、拍照反馈。原话比如"KOReader 里的 UI 要尽可能让我忘记是在 KOReader 里"。
- agent 经 SSH 连进 Kindle：写脚本、截屏、在截图上量像素、反汇编系统库、读内核里的波形表；大的改动先离线测试，再交给另一个独立的 agent 审查，然后才上真机。
- 每一步的命令、结果、**以及 agent 自己犯的错**都记在机主的操作日志里（Kindle 相关的有一百来步）。那份日志是机主私有的，**不在这个仓库里**；文档和代码注释里的"步骤 NNN"是它的编号，留着是为了以后能对上出处。
- 墨水屏上"干不干净"截屏看不出来（截到的是显存，不是屏幕），所以夜间模式那几版是机主用手机拍、agent 看照片改出来的。

```mermaid
flowchart LR
  owner["机主<br/>Telegram：语音、照片"]
  agent["AI agent<br/>常驻 NAS 的 Claude"]
  subgraph NAS["家里的 NAS"]
    lib["书库<br/>自动转 AZW3"]
    feed["数据服务 :8490<br/>书、封面、锁屏句子"]
    arch["划线档案、备份"]
  end
  subgraph KV["Kindle Voyage（已越狱）"]
    butler["小管家脚本<br/>同步、Wi-Fi、锁屏、备份"]
    native["原生主页和原生阅读器"]
    ko["KOReader<br/>kindleui + kindlesync"]
  end
  owner <--> agent
  agent -->|"SSH 2233：装代码、调试"| butler
  lib --> feed
  butler -->|"HTTP：取书和封面"| feed
  butler -->|"HTTP：交划线和备份"| arch
  native <-->|"同一份书，进度和划线互通"| ko
```

---

## 六块，稍微展开讲

### 1. 给一台从来没有夜间模式的机器，做了一个真的

点顶栏右上角的月亮，系统界面变成黑底白字：主页、菜单、原生阅读器、锁屏一起变。在原生阅读器里翻页**不再整片闪**，旧字的残影轮廓基本没有（机主实拍确认）。

难处在于，这不是"把屏幕反色"就完事的：

- **官方那条路是堵死的。** 这个固件里带着官方反色模式的入口，但 agent 反汇编显示库之后发现，那个函数只做一件事：打一句日志 `called for device where nightmode feature is not available`，然后返回。没有可以打开的开关。<!-- 步骤 633 -->
- **社区通行的"整屏反色"能用，但脏。** 原生阅读器翻页是整屏刷新；反色之后底是黑的，整片黑底每翻一页都被完整驱动一遍，于是闪、拖影。<!-- 步骤 635 -->
- **于是把面板的波形表读出来看。** 波形表是面板厂按面板型号和生产批次标定的数据，规定"从某个灰度变到另一个灰度，该加怎样的一串电压"。解开后看到：这块屏有 8 种刷新模式、14 个温度段；原厂只给"白底"准备了清残影的机关，"黑底"那一头是空的。<!-- 步骤 637、639 -->
- **最后的办法：让波形表自己"黑白对调"。** 用这块屏自己的原厂数据生成一张新表——系统照常画白底黑字，新表把它显示成黑底白字。每个变化用的仍是原厂为对应的实际变化标定的序列，驱动里清残影的逻辑照常工作，只是现在作用在黑底上。<!-- 步骤 640 -->

清残影那一小段序列试了三版，都是机主拍照、agent 看图改：

<table>
<tr>
<td align="center"><img src="assets/images/readme-night-1-ghosting.jpg" alt="第一版夜间表：黑底上叠着旧字轮廓" width="250"><br><sub><b>第一版</b>：黑底白字成立，但旧字的轮廓一页页叠在黑底上</sub></td>
<td align="center"><img src="assets/images/readme-night-2-diagnostic.jpg" alt="诊断表：被标记的像素显成白色轮廓" width="250"><br><sub><b>诊断表</b>：故意把"驱动标记要清理的像素"推成白色留在屏上——轮廓显形，证明标记确实在打，问题出在清理序列</sub></td>
<td align="center"><img src="assets/images/readme-night-3-clean.jpg" alt="第三版夜间表：黑底干净" width="250"><br><sub><b>第三版</b>：清理序列改成"净往黑推"。机主的原话："基本完美"</sub></td>
</tr>
</table>

一个具体的数：第三版的清理序列在 25℃ 时共 15 帧，其中净往黑推 5 帧（各温度段是 3–6 帧）。<!-- 步骤 640、641 -->前两版要么推得太弱（净 1 帧），要么一正一负相抵，都清不掉——这是 agent 对照片的解释，没有单独证实。

<details>
<summary>波形表长什么样（点开看图）</summary>

<img src="assets/images/waveform-tables.png" alt="Voyage 屏幕的波形表总览：几种刷新模式的电压序列和各温度段的帧数" width="620">

</details>

**必须说清楚的几点：**

- 第三版那一小段清理序列是**自己编的**，不是面板厂标定的，长期使用对屏幕的影响没有依据。其余部分全部来自原厂数据。见 [风险说明](docs/risks.md)。
- 新表只写在内存里（写之前把要改的每一段和内存逐字节比对，对不上就一个字节都不写），**重启即还原**。重启后先落在保底做法（整屏反色 + 阅读器局部刷新），再点两下月亮回到新做法。这段衔接真重启后测过。<!-- 步骤 641 -->
- 只在 26℃ 左右（24–27℃ 这一个温度段）看过屏上的效果；别的温度段的序列是按同一条规则生成的，没实拍。
- 波形表跟着面板走。换一台机器要从它自己身上读表、重新生成（写入程序发现内存里不是它认识的那张表会拒绝），工具在 `tools/`。
- KOReader 里也能用：用夜间波形表时，插件会关掉 KOReader 自己的反色，免得反两次；KOReader 工具栏上的月亮和主页上的是同一个开关。真机测过。<!-- 步骤 641 -->
- 月亮占的是顶栏原来"⋮"的位置，那个菜单因此点不到了；停用月亮它就回来。
- 上面几条"测过"里，除了机主拍的照片，都是 agent 按状态（表的指纹、屏幕标志、截屏）判断的——截屏里永远是白底黑字，墨水屏上实际的样子 agent 看不到。

细节：[夜间模式](docs/features/night-mode.md) · [波形表解剖](docs/features/waveform-anatomy.md) · [顶栏上的月亮和 K 徽标](docs/features/topbar-overlays.md)

### 2. 点一本书，直接进 KOReader；退出再进，约 2 秒

切到"KOReader 模式"之后，在**原生主页**上点封面，书直接在 KOReader 里打开，原生阅读器不再先闪出来。

- 最初的做法是等原生阅读器把书打开、再换到 KOReader：从点封面到看到书页 **17.3 秒**，中间闪过五六个画面。
- 现在让系统直接把"打开 AZW3"这件事交给一个接管程序：**7.6–7.9 秒**，画面只剩"主页 → 白 → 书页"。<!-- 步骤 622：同一本书，解包缓存已有 -->
- 再进一步，KOReader 退到主页时不真的退出，而是冻结在后台（不占 CPU；内存记录到的是 31–48 MB，这台机器共 512 MB）：同一本书回来 **1.9 秒**，换一本书 4.7 秒，冷启动约 8 秒。<!-- 步骤 624 -->

书必须打得开，所以每一环都有保险：接管程序、看守进程、KOReader 的启动，哪一环不对，都会改用原生阅读器打开同一本书。整机重启后这条路还通（测过一个来回）；<!-- 步骤 641 -->长时间使用和内存紧张时的表现没测过。

细节：[直接开书](docs/features/direct-open.md) · [KOReader 常驻后台](docs/features/resident-koreader.md)

### 3. 一个看起来、用起来都像原生的 KOReader

给不想离开原生界面的人准备的：自己写的 KOReader 插件 **kindleui** 把看书时的界面换成原生的样子，另一个插件 **kindlesync** 让两个阅读器的进度和划线接上。

<table>
<tr>
<td align="center"><img src="assets/images/koreader-toolbar.jpg" alt="KOReader 里仿原生的工具栏" width="250"><br><sub>这是 KOReader：点屏幕顶部弹出的工具栏，布局照原生量出来</sub></td>
<td align="center"><img src="assets/images/koreader-typography-native-vs-ko.png" alt="正文排版对比：原生阅读器和 KOReader" width="430"><br><sub>同一本书：上面是原生阅读器，下面是 KOReader（两段不是同一处文字，比的是字形、字号和行距）</sub></td>
</tr>
</table>

- **界面**：工具栏、"设置"快捷面板（飞行模式、同步、24 格亮度条、自动亮度）、Aa 面板、"前往"目录、书签小窗、页脚的"位置 #N"和百分比，都照原生截图画。第一次上真机时，三条分隔线的位置就和原生逐像素相同。<!-- 步骤 614 -->
- **排版**：字号、行距、边距、字重调到和原生同一页对齐（两边用的是同一款字体）。量出来的结果（原生 → KOReader）：行距 80 → 79–81 像素，段距 128 → 128，左右边界相同，首行位置差 1 像素。<!-- 步骤 614 -->
- **一份文件两边读**：KOReader 本体读不了 AZW3，靠第三方插件 azwreader 解开；本项目给它加了解包缓存（15 本书第一遍共 41 秒，第二遍 0 秒）。<!-- 步骤 611 -->
- **进度互通**：在 KOReader 里打开书，原生读得更晚就跳过去；关书、休眠时把位置写回原生的记录文件（默认开，可以关；写前备份，只改两个值，其余字节不动）。
- **原生的划线显示在 KOReader 里**：测试的一本书 21 条划线全部对上。<!-- 步骤 611 -->反方向（KOReader 的划线进原生）没做。

<img src="assets/images/koreader-aa-panel-native-vs-ko.jpg" alt="Aa 面板对比：左边原生，右边 KOReader" width="640">

<sub>Aa 面板：左边原生，右边 KOReader。</sub>

没复刻完的也有：Aa 面板"更多"页的开关和主题管理只画没接，搜索还是 KOReader 自己的，KOReader 的书架没改。位置换算里有一个"−16"是实测出来的规律，原因没弄清，只在书库转出来的无 DRM AZW3 上核对过。

细节：[kindleui](docs/features/kindleui.md) · [两个阅读器的进度和划线](docs/features/reader-sync.md) · [顶栏按钮换装](docs/features/system-ui-buttons.md)

### 4. 一个属于你自己的锁屏

<img src="assets/images/readme-lockscreen.jpg" alt="锁屏截屏" width="250" align="right">

按一下电源键，屏幕上是：一张灰度背景，一句**你自己划过的话**和出处，最下面一行今天和近七天的阅读时间。

- 背景是程序生成的 8 张灰度图（淡天、月亮、远山），每天换一张；句子每小时换一句，不需要联网。
- 中英文混排的折行在服务器端先排好（标点不上行首、英文单词不拆、放不下就停在句号），Kindle 只照着画。<!-- 步骤 565 -->
- 系统进锁屏时会先闪一下官方壁纸，深色图案会留残影。所以官方壁纸在内存里被换成了纯白。<!-- 步骤 567 -->
- 阅读时间**不算 agent 调试的时间**。agent 远程调试时会在书里点来点去，这些时段自动不计入；这条规矩来自它真的把自己的调试记成过机主的"阅读"。<!-- 步骤 620–622 -->

细节：[锁屏](docs/features/lockscreen.md) · [阅读计时](docs/features/reading-time.md)

<br clear="right">

### 5. 家里的书库 ⇄ Kindle，不用插线

把书丢进家里的书库，点一下顶栏的"同步"，书就到了 Kindle；划过的线自己回到家里的档案。

- **书**：书库自动转成 AZW3，Kindle 同步时拉下来。在 Kindle 上删掉的书不会被拉回来。
- **封面**：系统给自己放进去的书只显示一张 961 字节的占位图，而且每次扫描都会把它换回去。所以每次同步都按指纹比对，不对就重写成统一规格（330×504）的封面。<!-- 步骤 544、546 -->
- **封面增强**：按"字深还是字浅"提亮或压暗底色，让黑白小图上的书名看得清。<!-- 步骤 613–615 -->
- **划线**：Kindle 把"我的剪贴"交给服务器；服务器去重、合并反复重划的、照原文修齐划歪的标点，生成每本书一份 Markdown 和一页可搜索的网页。档案只增不减。
- **备份**：充电且连着 Wi-Fi 时，自动把划线、阅读位置、设置打成一个约 250 KB 的小包交给服务器，服务器逐个文件核对指纹后才收。太久没备份成功，锁屏上会多一行提醒。<!-- 步骤 583 -->

<img src="assets/images/readme-covers-enhance.jpg" alt="封面增强的三种样式对比" width="760">

<sub>原型阶段的对比图：第一行直接转灰度，第二行只增强（现在用的样式），第三行增强 + 书名条（可选）。上线后规则又调过一轮。</sub>

细节：[书库同步](docs/features/library-sync.md) · [封面](docs/features/covers.md) · [划线归档](docs/features/clippings.md) · [备份和救援](docs/features/backup-and-rescue.md) · [新书入库整理](docs/features/ebook-intake.md)

### 6. 电池优先的 Wi-Fi，不在家也能同步和维护

- **用电池时 Wi-Fi 一直关。** 点"同步"才开：开 → 同步 → 立刻关，屏幕底部一条提示告诉你结果。充电时一直在线。
- **不在家也行。** 连不上家里的局域网时，Kindle 才启动 Tailscale（内核没有 TUN，用的是用户态模式），同步完一起停。有的网络会拦它：机主学校的 Wi-Fi 下就同步不了，换网络才通。<!-- 步骤 640 -->
- **远程维护。** Kindle 上有一个只认密钥的 SSH（端口 2233）。服务器上的 `kindle-when-online` 会守着，等你点一次同步、Kindle 上线，就连进去干活，干完放它下线。
- **一次事故留下的规矩。** 早期为了少弹一个提示，试过"只停用 Wi-Fi 接口"，结果界面约 8 小时起不来，插上充电头才恢复。之后关 Wi-Fi 只用飞行模式，开机还会自检并自愈。<!-- 步骤 548、551、562 -->

细节：[Wi-Fi 和远程维护](docs/features/wifi-and-remote.md)

---

## 你的设备能用多少

✅ 照搬（不用改代码逻辑）　🛠 让你的 agent 改一改　❌ 做不了

| 功能 | Kindle Voyage<br>固件 5.13.6、中文界面 | 其他已越狱的 Kindle | 非 Kindle |
| --- | --- | --- | --- |
| 顶栏"同步 / KOReader"按钮 | ✅ 脚本先核对系统包指纹，对不上就拒绝 | 🛠 要对着你固件的原包重做；别的固件顶栏是不是同一套实现，没查过 | ❌ |
| 夜间模式：波形表 | 🛠 方法和工具照搬；补丁要从你这块屏自己的表生成 | 🛠 只对没有官方深色模式的老机型有意义；内核是否允许这样读写要逐机确认 | ❌ |
| 夜间模式：保底做法（反色 + 局部刷新） | ✅ | 🛠 反色开关是社区通用的；改刷新方式那部分没在别的机型试过 | ❌ |
| 点书直开 KOReader、KOReader 常驻 | ✅ | 🛠 依赖系统的应用登记表，原理上通用，没试过 | ❌ |
| 仿原生界面（kindleui） | ✅ 原生图标要在设备上从系统包里自己解出来（没有也能用，退回近似图标） | 🛠 坐标是在 1072×1448 的原生截图上量的，界面不同要重量 | 🛠 插件代码可以借用，但没有原生界面可参照，素材和坐标都要重做 |
| 原生 ⇄ KOReader 进度和划线 | ✅ 只在无 DRM 的 AZW3 上核对过 | 🛠 位置换算要重新核对 | ❌ |
| 锁屏 | ✅ | 🛠 背景和排版按 1072×1448 做的 | ❌ |
| Wi-Fi 省电、同步、充电备份 | ✅ | 🛠 用到的系统属性要逐个确认 | ❌ |
| 服务器侧：投书、封面增强、划线归档、新书整理 | ✅ | 🛠 封面规格等按机型调 | 🛠 新书整理和封面增强不依赖 Kindle，其余要改 |

两点说明：

- ✅ 的意思是"设计上不用改逻辑"，**不是**"有人在第二台机器上验证过"——到现在只有一台。代码里的服务器地址、目录是原机主环境的真实值，照搬之前要换成你自己的。
- 同是 Voyage，但固件不是 5.13.6 或界面不是简体中文：顶栏按钮那一项降为 🛠（改的是中文资源表，系统包指纹也会对不上）。
- "其他已越狱的 Kindle"一栏是合并写的。[porting.md](docs/porting.md) 把它拆成了"和 Voyage 同一代"与"更新的机型"：更新的机型（Oasis 2 / 3、PW4 之后）多数已有官方深色模式，夜间这几项不需要；顶栏、直开这几项在那一栏里有的判成了"做不了"。

逐项的理由和改法：[docs/porting.md](docs/porting.md)

## 快速开始

1. **确认前提**：Kindle Voyage、固件 5.13.6、简体中文界面。要用同步、封面、划线归档、备份，还需要一台家里常开的 Linux 机器。
2. **越狱并装 KOReader**：按 [kindlemodding.org](https://kindlemodding.org/) 的向导做（这台用的是 WinterBreak2）。越狱本身不是本项目的一部分。
3. **先备份**：把 Kindle 用户分区整份拷走。
4. **照 [docs/install.md](docs/install.md) 装**，一个功能一个开关，逐个打开、逐个确认。夜间波形表的补丁不在仓库里，要按那份文档第 6 节从你自己的屏生成。

如实说一句：这套安装流程是从"恢复这一台机器"整理出来的，还没有在一台真正重置过的 Kindle 上从头演练过。想知道每个文件装到哪里，看 [docs/file-map.md](docs/file-map.md)。

## 把它交给你自己的 AI agent

这个仓库本来就是 agent 写的，文档也是按"另一个 agent 读得懂"来写的：每个功能都写了它依赖系统的哪个机制、开关文件是哪个、怎么回退、踩过哪些坑、哪些没验证。把仓库和一条通往你 Kindle 的 SSH 交给你的 agent，让它先读 [docs/agent-guide.md](docs/agent-guide.md)。

那里面是我们用事故换来的纪律：动手前先备份；模拟点屏之前先看前台是什么（agent 一天里两次误点进了机主的书）；新的屏幕样式先在真机上看过再上线；没有文档的系统开关不做默认值。

## 风险，直说

- **要越狱。** 越狱脚本是社区网站提供的、以最高权限运行的程序，其中的二进制部分我们没法逐个审。
- **夜间波形表要往内核内存里写。** 写之前逐字节核对，只写在内存里，重启即还原；开机路径上不会自动写。
- **有一小段波形是自己编的**，长期使用对屏幕的影响未知。不想冒这个险，可以停用波形表、只用保底做法。
- **只有一台设备测过**，机龄 12 年。整机重启后的自启动在这一台上测过两次（第一次就抓到一个开机时才会出现的问题，已修）；从零装到一台重置过的机器，还没人做过。
- **出过事故**（见上面第 6 块）。总后路是：插 USB，删掉盘根目录的 `emergency.sh`，重启——本项目的东西就都不再启动。
- **会写原生阅读器的阅读位置文件**（写前备份，只改两个值）；原生的划线文件任何情况下都不写。

完整的说明：[docs/risks.md](docs/risks.md)

## 文档地图

| 想知道 | 看这里 |
| --- | --- |
| 从零装起来 | [install.md](docs/install.md) · [file-map.md](docs/file-map.md) |
| 我的设备能用多少 | [porting.md](docs/porting.md) |
| 让我的 agent 接手 | [agent-guide.md](docs/agent-guide.md) |
| 会不会弄坏 | [risks.md](docs/risks.md) · [备份和救援](docs/features/backup-and-rescue.md) |
| 夜间模式 | [night-mode](docs/features/night-mode.md) · [waveform-anatomy](docs/features/waveform-anatomy.md) · [topbar-overlays](docs/features/topbar-overlays.md) |
| 原生和 KOReader 怎么共存 | [direct-open](docs/features/direct-open.md) · [resident-koreader](docs/features/resident-koreader.md) · [kindleui](docs/features/kindleui.md) · [reader-sync](docs/features/reader-sync.md) |
| 系统界面的改动 | [system-ui-buttons](docs/features/system-ui-buttons.md) · [lockscreen](docs/features/lockscreen.md) · [reading-time](docs/features/reading-time.md) |
| 和家里书库打通 | [library-sync](docs/features/library-sync.md) · [covers](docs/features/covers.md) · [clippings](docs/features/clippings.md) · [ebook-intake](docs/features/ebook-intake.md) |
| 省电和远程 | [wifi-and-remote](docs/features/wifi-and-remote.md) |
| 还没做的、没验证的 | [ROADMAP.md](ROADMAP.md) |
| 哪些东西不是本项目写的 | [THIRD-PARTY.md](THIRD-PARTY.md) |
| 全部文档的目录（按读者分） | [docs/README.md](docs/README.md) |

文档和代码注释里常见"步骤 NNN"：那是机主私有操作日志里的编号，日志和它的证据目录不在这个仓库里。

仓库目录：`device/`（装到 Kindle 上的）· `koreader/`（插件、补丁、设置）· `server/`（服务器侧）· `ebook/`（新书整理）· `tools/`（波形表等离线工具）· `install/` · `tests/` · `archive/`（一次性的历史脚本）。

## 致谢

这里的每一块都站在别人的工作上：

- **[KOReader](https://github.com/koreader/koreader)**：另一个阅读器本体。本项目的两个插件是给它写的，常驻 SSH 和真机测试用的也是它自带的 dropbear 和 luajit。
- **[azwreader.koplugin](https://github.com/Darthagnon/azwreader-koreader)**（Darthagnon）：让 KOReader 读 AZW3。仓库里带着它 v0.10.1 的原版和加了解包缓存的改版。按它的说明，解包部分基于 Calibre 的代码。
- **[Project: Title](https://github.com/joshuacant/ProjectTitle)**（joshuacant、elfbutt）：KOReader 的封面墙。
- **[kindlemodding.org](https://kindlemodding.org/) 社区**：WinterBreak2 越狱、包管理器 KPM、"把脚本当书运行"的启动器。
- **[FBInk](https://github.com/NiLuJe/FBInk)**（NiLuJe）：锁屏和提示条用它画字。NiLuJe 在 KOReader 源码注释和 MobileRead 上对各代 Kindle 屏幕驱动的说明，是夜间模式那几步的主要资料。
- **[Tailscale](https://tailscale.com/)**、**[Calibre-Web-Automated](https://github.com/crocodilestick/Calibre-Web-Automated)**、**[霞鹜文楷](https://github.com/lxgw/LxgwWenKai)**、**MobileRead 论坛**。
- 顶栏按钮是在亚马逊系统程序包的副本上改的，"同步"图标取自系统自带图标。这些不是本项目的东西。

## 许可

- **代码**：[AGPL-3.0-or-later](LICENSE)。可以用、可以改、可以再分享，但改过的版本也必须用同样的许可公开源码（包括拿它做成网络服务的情况）。
- **文档和图片**：[CC BY-NC-SA 4.0](LICENSE-docs.md)。署名、非商业、相同方式共享。
- **第三方的东西**各按各的许可，见 [THIRD-PARTY.md](THIRD-PARTY.md)：仓库里带着改过的 azwreader 插件（GPL-3.0-or-later）；两个自写的 KOReader 插件调用 KOReader（AGPL-3.0）的内部接口。
- **没有任何担保。** 这是在一台机器上做出来的个人项目，照着做的后果自己承担，先看 [风险说明](docs/risks.md)。

Copyright © 2026 JamesNolan17

代码里是原机主环境的真实地址和路径（家里的局域网地址、Tailscale 地址、目录名），要换成你自己的，清单见 [docs/porting.md](docs/porting.md)。
