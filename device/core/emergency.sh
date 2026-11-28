#!/bin/sh
# 这个文件会在 Kindle 每次开机、界面起来之后被越狱环境（/etc/upstart/kmc.conf）执行一次。
# 这里只做两件很小的事，然后立刻返回。出任何问题：插 USB 把这个文件删掉，重启即可恢复原状。
#
# 1.（步骤 588）主页上的 KOReader 卡片平时是隐藏的（它的启动脚本被挪到了 /mnt/us/claude/launchers/，顶栏有按钮可用）。
#    顶栏按钮只活在内存里，每次开机要重新换上；换上之前、或者万一小管家起不来，卡片是进 KOReader 的唯一入口——所以开机先把它放回书架目录。
#    等小管家确认按钮换好了，会再把它挪走（covers/apply.sh）。
[ -f /mnt/us/claude/launchers/KOReader.sh ] && [ ! -f /mnt/us/documents/KOReader.sh ] && mv /mnt/us/claude/launchers/KOReader.sh /mnt/us/documents/KOReader.sh
# 2. 在后台启动 Claude 的小管家。
[ -f /mnt/us/claude/agent.sh ] && ( setsid sh /mnt/us/claude/agent.sh >/dev/null 2>&1 & )
exit 0
