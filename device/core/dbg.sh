#!/bin/sh
# 调试冻结（步骤 621，用户要求："以后你自己进来调试的时候，就自动冻结屏幕时间的增加……我很在意这个数"）。
# 锁屏上的"今天读了 / 近七天"只该算主人自己读的。远程调试的人（或程序）在书里点来点去的那段时间不算。
#
# 怎么知道"正在调试"：有 /tmp/claude-debug 这个标记，而且它刚被碰过。
#   · 模拟点屏（tap.sh）、模拟翻页键（key.sh）每用一次都会碰它；调试时防屏保的 nosleep.sh 运行期间每 10 秒碰一次——这三样主人自己用不到，所以是自动的。
#   · 测试脚本如果不点屏就把书打开了（比如用命令直接开书），开头自己调一次：dbg.sh on
#   · 调试收工：dbg.sh off（马上恢复计时）。忘了也行：标记 10 分钟没人碰、或者屏幕睡了，小管家会自己收掉。
# 标记的内容 = 这一段调试的开始时刻；文件的修改时间 = 最后一次调试动作的时刻。
#
# 冻结期间：
#   · 原生阅读器：小管家（agent.sh）每拍先问一下 dbg.sh tick，冻结中就不往 reading/<日期> 里加。
#   · KOReader：它里面的 kindleui 插件每 10 秒看一眼这个标记，新鲜就让 KOReader 的阅读统计"暂停"（和锁屏时一样，这段时间不进统计库）。
#     （步骤 621 的第一版是让锁屏按调试时段去扣统计库里的记录，真机上发现扣不准，步骤 622 改成在源头不记。）
#   · 每段调试的起止时刻记在 reading/debug-windows（每行"开始 结束"），备查用。
# 用法：dbg.sh on | off | status | tick <电源状态>      想改"多久没动算结束"：把秒数写进 /mnt/us/claude/debug-grace（默认 600）。
D=/mnt/us/claude; M=/tmp/claude-debug; W=$D/reading/debug-windows; LOG=$D/agent.log
onlynum() { v=$(printf '%s' "$1" | sed 's/^0*//'); case "$v" in ''|*[!0-9]*|?????????????*) echo $2 ;; *) echo $v ;; esac; }
log() { echo "$(date '+%F %T') $*" >> $LOG; }
grace() { onlynum "$(cat $D/debug-grace 2>/dev/null)" 600; }
mark() {
  if [ -s $M ]; then touch $M
  else date +%s > $M.new.$$ && mv -f $M.new.$$ $M && log "调试冻结：开始（阅读时间暂停累计）"; fi
}
# 收掉当前这一段：$1 = 结束时刻，$2 = 原因。先把标记改名"认领"，两个进程同时来收也只会记一行。
close() {
  mv -f $M $M.closing.$$ 2>/dev/null || return 0
  s=$(onlynum "$(cat $M.closing.$$ 2>/dev/null)" 0); rm -f $M.closing.$$
  [ $s -gt 0 ] || { log "调试冻结：标记读不出开始时刻，丢掉（$2）"; return 0; }
  [ $1 -gt $s ] || { log "调试冻结：结束（$2），不到 1 秒，不用记"; return 0; }
  mkdir -p $D/reading; cut=$(( $1 - 9 * 86400 ))      # 锁屏只看近七天：九天以前的时段不留
  {
    [ -f $W ] && while read a b rest; do
      case "$a" in ''|*[!0-9]*|?????????????*) continue ;; esac; case "$b" in ''|*[!0-9]*|?????????????*) continue ;; esac
      [ $b -ge $cut ] && echo "$a $b"
    done < $W
    echo "$s $1"
  } > $W.new.$$ && mv -f $W.new.$$ $W
  log "调试冻结：结束（$2），这 $(( $1 - s )) 秒不计入阅读时间"
}
case "${1:-status}" in
  on) mark ;;
  off) close $(date +%s) "调试收工" ;;
  tick)                                   # 返回 0 = 冻结中（这一拍不要计时）；返回 1 = 没在调试
    [ -f $M ] || exit 1
    now=$(date +%s); mt=$(onlynum "$(date -r $M +%s 2>/dev/null)" 0)
    if [ "$2" != active ]; then close $now "屏幕睡了"; exit 1; fi
    if [ $(( now - mt )) -gt $(grace) ]; then close $now "$(( $(grace) / 60 )) 分钟没有调试动作"; exit 1; fi
    exit 0 ;;
  status)
    if [ -s $M ]; then now=$(date +%s); echo "冻结中：从 $(date -d "@$(onlynum "$(cat $M)" 0)" '+%F %T' 2>/dev/null) 起，最后一次动作在 $(( now - $(onlynum "$(date -r $M +%s 2>/dev/null)" 0) )) 秒前"
    else echo "没在冻结"; fi
    echo "记下的调试时段：$( [ -f $W ] && wc -l < $W || echo 0 ) 段"; [ -f $W ] && tail -n 5 $W ;;
  *) echo "用法：dbg.sh on | off | status | tick <电源状态>"; exit 2 ;;
esac
