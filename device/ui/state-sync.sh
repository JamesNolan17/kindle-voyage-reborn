#!/bin/sh
# 把"跟着状态走"的三样东西一次摆好（步骤 632：原来分散在五个脚本里各调各的）。以 root 运行，幂等，可以随便多调。
#   1. 点 AZW3 由谁来开（open-assoc.sh）：KOReader 模式 → 接管程序直接进 KOReader；原生模式 → 出厂的样子
#   2. 全局夜间模式的屏幕标志（night.sh）：摆成状态文件 night-mode 说的样子
#   3. 顶栏上的 K 徽标和月亮按钮（topbar.sh）
# 谁会调它：看守 mode-watch.sh 启动时和放弃启动 KOReader 时、模式切换 mode-toggle.sh、KOReader 退出或藏到后台之后的 ko-after.sh、
# 开机流程 covers/apply.sh。（看守每十几秒的例行核对只调后两样，不查登记表。）缺了哪个脚本就跳过哪个。
# 步骤 646 顺带：保证触屏记录器在跑（touchrec.sh；和"状态"无关，只是借这个开机和切模式都会走到的地方）。
D=/mnt/us/claude
for s in open-assoc.sh night.sh topbar.sh touchrec.sh; do [ -f $D/$s ] && sh $D/$s sync > /dev/null 2>&1; done
exit 0
