# 归档：一次性的步骤脚本和旧报告

这个目录里的东西**不属于现在这套系统**：都是某一步操作当时用过一次的脚本（部署、实验、会话编排、给某一本书换正文），留着只为查"当时是怎么做的"。
安装和日常使用都用不到它们；`install/install.sh` 不会碰这个目录。

脚本的内容和当时用的一字不差（没有为新的目录结构改过）。里面写的路径是原环境的位置（`~/nas-admin/…`、`…/homelab/nas/kindle/…`），
有具体的书名和文件指纹，**不保证还能直接运行**。对应哪一步看文件名里的步骤号。

## 不要运行的

- `exp548.sh`、`exp548b.sh`、`step548-*.sh`：试"只停用 Wi-Fi 接口、不进飞行模式"的实验脚本。这个做法后来出过事故（Kindle 连不回 Wi-Fi），已经禁用，现在关 Wi-Fi 一律走飞行模式。
- `step593-switch.sh`：换书脚本的第一版，被独立审查拦下，开头有一道闸（不带 `DRY=1` 直接退出）。由 `step593-switch2.sh` 取代。
- `ui-tweaks.sh`：最早认错了顶栏归属时写的（盖 `search_bar.html`），对固件 5.13.6 无效。

## 分组

| 文件 | 当时做什么 |
| --- | --- |
| `step543-kindle-when-online.sh` `step545-ts-test.sh` `step546-push-when-online.sh` | Wi-Fi 策略、Tailscale、`kindle-when-online` 上线时的部署和测试 |
| `step548-check.sh` `step548-collect.sh` `step548-probe.sh` `exp548.sh` `exp548b.sh` | 步骤 548 的无线开关实验（见上，不要运行） |
| `step593-switch2.sh` `step593-gate.py` | **换书**：给一本已经读过、划过线的书换正文，把划线和阅读位置迁到新文件上（第二版，按审查意见重写）。`gate` 是放行前核对迁移报告的闸 |
| `step599-switch.sh` `step599-remap.sh` `step599-gate.py` `step599-nas.sh` `step605-switch.sh` | 同一本书后来又换了两次正文：用同一个 `step593-switch2.sh`，换一组参数 |
| `step593-session.sh` `step599-session2.sh` `step605-session.sh` `step597-push-draw.sh` `step601-push-sync.sh` | 三次换书时"Kindle 一上线就依次做几件事"的会话编排，和顺带推送的两个脚本 |
| `step609-fsr-fix.sh` | 把压感翻页键的三个开关拨回 1（修一次测试留下的状态） |
| `step610-azwreader.sh` | 第一次安装 azwreader 插件并逐本试解。它按 `koreader/azwreader.md5` 核对插件文件，而那份清单是**上游原版**的指纹；仓库里的 `koreader/azwreader.koplugin/` 后来改过两个文件，所以这个脚本现在会在第一步停下 |
| `ui-tweaks.sh` | 见上 |
| `Kindle-Voyage-玩透报告.md` | 动手之前做的调研报告（这台机器能怎么折腾），留作背景 |

## 换书这一组和测试的关系

`tests/test_switch2.sh`、`tests/test_switch599.sh`、`tests/test_switch605.sh` 还在演练这一组脚本（用假的 Kindle 目录 + 真的书文件）。
它们需要的书和记录文件不在仓库里（是机主的书），所以别人跑不了；留着是因为换书用到的通用工具
（`tools/remap_sidecar.py`、`tools/remap_restore.py`、`tools/krds.py`、`tools/kf8text.py`）靠它们做过端到端的验证。
通用工具自己的测试是 `tests/test_remap_sidecar.py`，那个不需要外部文件。

脚本里默认的工具目录写的是原环境的路径；测试通过环境变量（`T`、`GATE`、`K`、`W` 等）把它们指到仓库里的位置，没有改脚本本身。
要把换书做成正式功能，得把书名、指纹、备份目录这些写死的东西改成参数——这次没做。
