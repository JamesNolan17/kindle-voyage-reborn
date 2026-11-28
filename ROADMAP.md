# 还没做的 / 已知的毛病

这份清单是实话：哪些东西没验证过、哪些地方写得不够好、哪些想法还停在纸上。想接着做的人可以从这里挑。
每条后面括号里是它在代码里的位置或相关文档。

## 没验证过的（最该先补的）

- **只在一台机器上跑过**：Kindle Voyage、固件 5.13.6、中文界面。别的机型、固件、语言都没试。（[docs/porting.md](docs/porting.md)）
- **从零安装没演练过**：`install/install.sh` 是从"恢复这一台"整理出来的，没有在一台重置过的机器上从头跑通。（[docs/install.md](docs/install.md)）
- **夜间波形表只在 24–27℃ 这一个温度段看过实际效果**。别的温度段的清理序列是按同一条规则生成的，冷的时候、热的时候清不清得干净不知道。（[docs/features/night-mode.md](docs/features/night-mode.md)）
- **自编的那一小段清理脉冲的长期影响没有数据**。（[docs/risks.md](docs/risks.md)）
- KOReader 藏在后台时把 Kindle 接到电脑；KOReader 工具栏的充电图标随插拔变化；接电脑当 U 盘时充电备份是否让开——都要动手插线才能测，还没测。
- **一次没查清原因的触屏失灵**（2026-11-28：在原生阅读器里调字体时，之后每一下点按都被系统当成"两根手指"，重启后恢复，再试没有重现）。现在有一个常驻的触屏记录器等它再出现。（[docs/features/touch-recorder.md](docs/features/touch-recorder.md)）
- 救援版开机钩子本身、服务器端的救援脚本没有真机执行过。（[docs/features/backup-and-rescue.md](docs/features/backup-and-rescue.md)）
- Lua 代码没有离线测试环境：`night-reader.lua selftest` 和 KOReader 的三个设备上测试只能在 Kindle 上跑。

## 开箱即用还差的

- **地址和路径写死了**：服务器地址（192.168.1.2、100.93.205.123）、目录、书库结构散在脚本里，应该收成一个配置文件。（清单见 [docs/porting.md](docs/porting.md)）
- **`device/ui/wf-night.sh` 里写死了这一台机器的波形表指纹**（`STOCK=`、`NIGHT=`）。别人生成自己的补丁后要手改这两行；应该改成从补丁旁边的一个小文件里读。
- `device/covers/apply.sh` 开头要求三张特定的封面图都在，否则直接退出，后面的隐藏卡片、拉起看守都不执行。
- `device/ui/ui-buttons.sh`、`device/covers/apply.sh` 往 `backup-step563/` 里放备份但不建这个目录，新机器上备份会悄悄没做。
- 没有 `charge-cv` 文件时 `device/core/agent.sh` 默认把充电限制在 4200 mV；只有走 `install.sh code` 才会写成不限。
- `install/install.sh` 里手抄的语法检查清单漏了 `wf-night.sh`；`kindle-ssh` 的路径写死、不能用环境变量换。
- Kindle 上的 Tailscale 程序和启动脚本、提取出来的系统图标、锁屏背景原图不在仓库里。（[docs/file-map.md](docs/file-map.md)）
- `server/feed_server.py` 按自己所在的位置推算备份和日志目录，直接从仓库的 `server/` 运行会把东西写进仓库目录。

## 功能上想做还没做的

- 点书直开时加载的那几秒显示封面过渡（现在是白屏）。
- 在 KOReader 里读过的书，原生主页的"最近"排序和进度角标是否跟着更新——没核对；需要的话在退出 KOReader 时写回书架库。
- KOReader 里自己划的线进划线档案；原生的笔记导入 KOReader。
- azwreader 的解包缓存：旧版本留下的缓存目录不会自己清。
- 充电备份的范围：应排除封面缓存库和解包缓存，纳入写回前的位置备份。
- kindleui 还没复刻的：⋮ 菜单（代码还在，但那一格已经换成月亮，点不到了）、Aa "更多"页的几个开关、原生样子的搜索和书架（清单见 [docs/features/kindleui.md](docs/features/kindleui.md) 第 11 节）。
- 夜间时自动调暗前光。
- 界面重启后系统有时会重装一次中文字体包（37.7 MB），原因没查清；重装结束后锁屏会停在纯白，直到下次锁屏才重画。
- 换书时迁移划线（`tools/remap_sidecar.py`）的近似匹配：两处候选分数接近、边缘两个字碰巧匹配、正文里真有替换字符——这三种情况的歧义检查还没补。

## 代码质量

- 设备上的脚本为了"和真机上测过的逐字节一致"没有做任何重排和改名；可以改进但这次没动的地方逐条记在 [docs/file-map.md](docs/file-map.md) 末尾。
- `koreader/kindleui.koplugin/check_kindleui.py` 是静态检查，不分作用域（声明在别的函数里的名字也算"声明过"），`kindleui_bg.lua` 不在检查范围内。它漏过两次真问题。
- 几个文件头的注释过时了（比如 `device/core/agent.sh` 还写着"每小时自动开 Wi-Fi"），为了保持和设备一致没有改。
- 第三方组件各自的许可和来源见 [THIRD-PARTY.md](THIRD-PARTY.md)；仓库里带着的亚马逊程序包没有再分发的授权，权利人要求时会撤下。
