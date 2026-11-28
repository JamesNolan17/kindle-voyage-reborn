#!/bin/sh
# KOReader 退出之后要做的事（步骤 615 从 ko-launch.sh 的看守里拆出来，并加了"换回原生接着看"）。由 ko-launch.sh 的看守在 KOReader 退出时调用。
#  1. 在 KOReader 里点了 K（kindleui 插件把模式写成 native，并留下 /tmp/claude-open-native：时间<TAB>书的路径）：
#     直接让原生阅读器打开这本书（KOReader 退出时已把读到的位置写回原生，所以是接着看），再弹一条提示。
#  2. 否则和以前一样：补一遍主页上的隐藏项；停在主页就切一下页面逼它重画（步骤 579 的白屏问题）。
# 做这些的期间放一个记号 /tmp/claude-redraw-busy：K 按钮的提示条会等它消失再画，免得被重画盖掉（步骤 615：用户点了 K 没看到提示）。
D=/mnt/us/claude; BUSY=/tmp/claude-redraw-busy; REQ=/tmp/claude-open-native
sh $D/state-sync.sh                               # 在 KOReader 里可能点过 K（模式变了）、点过月亮（夜间模式变了）：原生这边跟上（步骤 622、624、631）
: > $BUSY; trap 'rm -f $BUSY' EXIT
book=
if [ -f $REQ ]; then
  IFS='	' read -r ts book < $REQ; rm -f $REQ
  now=$(date +%s)
  case "$ts" in ''|*[!0-9]*) book= ;; *) [ $((now - ts)) -le 90 ] || book= ;; esac
  [ -n "$book" ] && [ -f "$book" ] && [ "$(cat $D/reader-mode 2>/dev/null)" = native ] || book=
fi
sleep 2
front=$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null); pw=$(lipc-get-prop com.lab126.powerd state 2>/dev/null)
if [ -n "$book" ] && [ "$front" = com.lab126.booklet.home ] && [ "$pw" = active ]; then
  lipc-set-prop com.lab126.appmgrd start "app://com.lab126.booklet.reader$book"
  echo "$(date "+%F %T") 从 KOReader 换回原生：用原生阅读器打开 ${book##*/}" >> $D/agent.log
  sleep 6
  sh $D/toast.sh keep "原生模式：已换回原生阅读器（再点 K 换成 KOReader）" 5
  sh $D/covers/apply.sh >/dev/null 2>&1
  exit 0
fi
sleep 1
# 步骤 624：KOReader 是"藏到后台"的（参数 hidden）：主页是系统正常切回来的，自己会画，不用下面那一下"切到设置再切回来"
[ "$1" = hidden ] && { sh $D/covers/apply.sh >/dev/null 2>&1; exit 0; }
sh $D/covers/apply.sh >/dev/null 2>&1      # 步骤 588：KOReader 跑过之后系统会重新登记它那张卡片，把"在主页隐藏"补回去
if [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.home ] && [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = active ]; then
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.settings; sleep 3; lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home; sleep 3
  echo "$(date "+%F %T") 从 KOReader 退出后让主页重画了一遍" >> $D/agent.log
fi
