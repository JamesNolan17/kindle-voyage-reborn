#!/bin/sh
# 触屏记录器的起停（步骤 646）。以 root 运行。用法：touchrec.sh sync | stop | status
#   sync    没放 no-touchrec 就保证它在跑（已经在跑就什么都不做）；放了就停掉
#   记录在 /mnt/us/claude/touchrec.log（满 1 MB 换一份，旧的是 .1）。它只旁听触摸屏，不抢占、不改任何东西。
# 为什么常驻：2026-11-28 出过一次"每一下点按都被当成两根手指"的触屏失灵，原因没定位；等它再出现时靠这份记录分清是哪一层的问题。
# 不想要：放一个 /mnt/us/claude/no-touchrec 再跑 touchrec.sh sync。
D=/mnt/us/claude; KO=/mnt/us/koreader; P=/tmp/claude-touchrec.pid; LOG=$D/touchrec.log
alive() { p=$(cat $P 2>/dev/null); case "$p" in ''|*[!0-9]*) return 1 ;; esac; [ "$( { tr '\000' ' ' < /proc/$p/cmdline; } 2>/dev/null )" = "./luajit $D/touchrec.lua $LOG " ]; }
stop() { alive && kill "$(cat $P)" 2>/dev/null; rm -f $P; }
case "${1:-status}" in
  sync)
    if [ -f $D/no-touchrec ]; then stop; exit 0; fi
    alive && exit 0
    [ -x $KO/luajit ] && [ -s $D/touchrec.lua ] || exit 1
    ( cd $KO && setsid sh -c "echo \$\$ > $P; exec ./luajit $D/touchrec.lua $LOG" > /tmp/claude-touchrec.err 2>&1 < /dev/null & )
    i=0; while [ $i -lt 10 ] && ! alive; do usleep 200000; i=$((i + 1)); done
    alive ;;
  stop) stop ;;
  status) if alive; then echo "在记录（进程 $(cat $P)）；日志 $(wc -l < $LOG 2>/dev/null) 行；⚠ $(grep -c "⚠" $LOG 2>/dev/null) 次"; else echo "没在记录"; fi ;;
  *) echo "用法：touchrec.sh sync | stop | status"; exit 2 ;;
esac
