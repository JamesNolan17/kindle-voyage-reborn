#!/bin/sh
# 顶栏"KOReader"按钮点下去跑的就是这个（系统经应用登记表里的 com.claude.koreader 启动它，身份是普通用户，不是 root）。
# 步骤 612：按钮从"进 KOReader"改成"切换阅读模式"。步骤 616：这里只留一个记号 /tmp/claude-k-now，
# 真正的切换（改模式、画提示条、把正开着的书带进 KOReader）由 root 的看守 mode-watch.sh 一秒内接手去做（mode-toggle.sh）。
# 总开关：有 /mnt/us/claude/mode-toggle-on 才是"切换模式"；没有这个文件，按钮和以前一样——直接进 KOReader 的书架。
D=/mnt/us/claude
[ -f $D/mode-toggle-on ] || exec sh $D/ko-launch.sh
touch /tmp/claude-k-now
sleep 6        # 多活几秒再退出：立刻退出的话系统会弹"应用程序出错"
