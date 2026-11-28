#!/bin/sh
# 调试时不让屏保出来（步骤 614 起一直在用的临时脚本，步骤 621 收进正式工具）。用法：nosleep.sh [最多几分钟=60]
# 要在 Kindle 上独立运行（步骤 587 的教训：接在 SSH 上跑，连接一断开关就留在 1）：
#   ( nohup setsid sh /mnt/us/claude/nosleep.sh 90 > /dev/null 2>&1 < /dev/null & )
# 结束：touch /tmp/claude-test-done，或者到时间。无论怎么结束都把 preventScreenSaver 拨回 0，并结束调试冻结。
# 运行期间每 10 秒碰一次调试标记（dbg.sh）：这段时间在书里的停留不算阅读时间。
D=/mnt/us/claude; P=/tmp/claude-nosleep.pid
[ -f $P ] && kill -0 "$(cat $P)" 2>/dev/null && { echo "已经有一个在跑"; exit 0; }
MAX=$(printf '%s' "${1:-60}" | sed 's/^0*//'); case "$MAX" in ''|*[!0-9]*|????*) MAX=60 ;; esac
rm -f /tmp/claude-test-done
M=/tmp/claude-debug
trap 'lipc-set-prop com.lab126.powerd preventScreenSaver 0; rm -f $P; sh $D/dbg.sh off' EXIT
trap 'exit 0' INT TERM
echo $$ > $P
lipc-set-prop com.lab126.powerd preventScreenSaver 1
sh $D/dbg.sh on      # 一启动就先开冻结（哪怕屏幕还睡着）：接下来多半是调试的人去点亮屏幕，KOReader 醒来那一刻就要看到标记
# 屏幕睡着时不碰标记（比如测试里模拟按了电源键）：那时本来就不计时，小管家已经把这一段收掉了；醒来后下一圈再接着冻结。
n=0; while [ $n -lt $(( MAX * 6 )) ] && [ ! -f /tmp/claude-test-done ]; do
  if [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = active ]; then if [ -s $M ]; then touch $M; else sh $D/dbg.sh on; fi; fi
  sleep 10; n=$((n + 1))
done
