# 文档目录

按"你是谁"分。每份文档一句话；功能文档可以单独读，互相有链接。

文档和代码注释里常见"步骤 NNN"：那是机主私有操作日志里的编号，日志和它的证据目录不在这个仓库里，留着编号是为了以后能对上出处。

## 只想知道这是什么

| 文档 | 一句话 |
| --- | --- |
| [../README.md](../README.md) | 门面：为什么折腾这台 2014 年的 Kindle、做成了什么、你的设备能用多少 |
| [risks.md](risks.md) | 会不会弄坏：每一项风险是什么、怎么防、还剩什么、怎么关掉 |
| [../ROADMAP.md](../ROADMAP.md) | 还没做的、没验证的、已知的毛病 |

## 想装到自己的设备上

| 文档 | 一句话 |
| --- | --- |
| [porting.md](porting.md) | 同款 Voyage、别的 Kindle、非 Kindle：各能照搬什么、要重做什么、做不了什么 |
| [install.md](install.md) | 从零到装好的步骤；哪些能自动、哪些要手工、哪些写死了原环境 |
| [file-map.md](file-map.md) | 仓库里每个文件装到设备 / 服务器的哪里；全部开关和状态文件 |
| [features/backup-and-rescue.md](features/backup-and-rescue.md) | 动手之前先看：备份、恢复、界面起不来时怎么救 |
| [../THIRD-PARTY.md](../THIRD-PARTY.md) | 哪些东西不是本项目写的、要自己另外取的 |

## 想知道每个功能是怎么做出来的

**夜间模式**

| 文档 | 一句话 |
| --- | --- |
| [features/night-mode.md](features/night-mode.md) | 从"整屏反色"到"换一张黑白对调的波形表"，三版清理序列和走过的弯路 |
| [features/waveform-anatomy.md](features/waveform-anatomy.md) | 把这块屏的波形表读出来拆开：格式、8 个模式、29 / 31 两个特殊级 |
| [features/topbar-overlays.md](features/topbar-overlays.md) | 顶栏上的月亮和 K 徽标：不改系统文件，盖一个子窗口 |

**原生阅读器和 KOReader 共存**

| 文档 | 一句话 |
| --- | --- |
| [features/direct-open.md](features/direct-open.md) | 在原生主页点一本书，直接进 KOReader：17 秒是怎么降到 8 秒的 |
| [features/resident-koreader.md](features/resident-koreader.md) | KOReader 退出时冻结在后台，回来约 2 秒 |
| [features/kindleui.md](features/kindleui.md) | 让 KOReader 看起来、用起来像原生阅读器的插件 |
| [features/reader-sync.md](features/reader-sync.md) | 一个文件两个阅读器：进度互跳、原生划线进 KOReader、位置写回 |

**系统界面**

| 文档 | 一句话 |
| --- | --- |
| [features/system-ui-buttons.md](features/system-ui-buttons.md) | 把顶栏的 goodreads / 商店换成"同步 / KOReader"，主页卡片整理 |
| [features/lockscreen.md](features/lockscreen.md) | 锁屏：灰度背景 + 一句自己划过的话 + 阅读时间 |
| [features/reading-time.md](features/reading-time.md) | 阅读时间怎么记，以及怎么保证 agent 调试不算进去 |

**和家里书库打通**

| 文档 | 一句话 |
| --- | --- |
| [features/library-sync.md](features/library-sync.md) | Kindle 和家里服务器怎么对话：取书、删书、撤回 |
| [features/covers.md](features/covers.md) | 占位图、缩略图改写、统一大小、给墨水屏做的封面增强 |
| [features/clippings.md](features/clippings.md) | "我的剪贴"怎么变成去重、修齐的 Markdown 和网页 |
| [features/ebook-intake.md](features/ebook-intake.md) | 新书入库：去广告、修注释、建目录、选封面、放行 |

**省电和远程**

| 文档 | 一句话 |
| --- | --- |
| [features/wifi-and-remote.md](features/wifi-and-remote.md) | 用电池时 Wi-Fi 常关、不在家走 Tailscale、远程维护，以及那次事故 |
| [features/touch-recorder.md](features/touch-recorder.md) | 一次没查清原因的触屏失灵，和为它常驻的触屏记录器 |

## 想把它交给自己的 AI agent

| 文档 | 一句话 |
| --- | --- |
| [agent-guide.md](agent-guide.md) | 给 agent 的开场白、权限、十五条踩出来的规矩、换机型的核对清单 |
| [porting.md](porting.md) | 让 agent 先判断你的机器属于哪一列 |
| [risks.md](risks.md) | 哪些动作要先问人、出了事怎么退 |
| [../ROADMAP.md](../ROADMAP.md) | 想让 agent 接着往前做，可以从这里挑 |
