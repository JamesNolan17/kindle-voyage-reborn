#!/bin/sh
# Kindle 锁屏（步骤 530，极简版）：一张背景 + 一句你自己划过的线 + 一行阅读时间。
# 用法：draw.sh [nofetch]     nofetch = 不联网，用上次取到的那一句（进屏保那一刻要快）
#       draw.sh stat          只打印"今天秒数 近七天秒数 其中KOReader今天秒数"，不画屏
D=/mnt/us/claude
FB=/var/local/kmc/bin/fbink
KAI=/var/local/font/mnt/zh-Hans_font/fonts/STKaiMedium.ttf
YUAN=/var/local/font/mnt/zh-Hans_font/fonts/STYuanMedium.ttf
case "${1:-}" in nofetch|stat) ;; *) sh $D/fetch.sh dash.txt $D/dash.new && mv $D/dash.new $D/dash.txt ;; esac
[ -s $D/dash.txt ] || exit 1
sec() { sed -n "/^@@$1\$/,/^@@/p" $D/dash.txt | sed '1d;/^@@/d'; }
Q=$(sec quote); SRC=$(sec src); QS=$(sec qsize)
# 步骤 547：Wi-Fi 现在只在手动同步时开，靠联网换句子的话一句会挂好几天。同步时把整理好的全部划线带下来（quotes.txt，每行"句子<Tab>书名"），
# 这里每小时在本机换一句。
if [ -s $D/quotes.txt ]; then
  n=$(wc -l < $D/quotes.txt); k=$(( ( $(date +%s) / 3600 * 7919 ) % n + 1 ))
  line=$(sed -n "${k}p" $D/quotes.txt); q=$(printf '%s' "$line" | cut -f1); b=$(printf '%s' "$line" | cut -f2)
  # 步骤 565：NAS 已经把行排好、字号定好（第三栏是字号，句子里的 \n 是换行）。老格式的清单没有第三栏，照旧办法画。
  z=$(printf '%s' "$line" | cut -f3)
  # 步骤 597（用户要求：锁屏也写划线日期）：第四栏是划线那天的日期（如 2016.2.6），接在出处后面；老格式的清单没有这一栏就不写。只认数字和点。
  qd=$(printf '%s' "$line" | cut -f4 | tr -cd '0-9.' | cut -c1-10)
  [ -n "$q" ] && { Q=$q; SRC="——《$b》"; [ -n "$qd" ] && SRC="$SRC  $qd"; QS=""; case "$z" in 10|12|14) QS=$z; Q=$(printf '%b' "$q") ;; esac; }
fi

# ---- 阅读时间：小管家每分钟记一次（原生阅读器在前台且屏幕亮着才算）；KOReader 的从它自己的统计库里加上 ----
# 读一个只该有一个数的小文件 / 一段只该是一个数的输出：空的、写坏的、长得离谱的用默认值。
# 这台机器的 sh 遇到坏算式（比如 $((08 + 1))、$((12 34 + 1))）会整个退出，那样锁屏就画不完（步骤 583 在真机上试过）。
onlynum() { v=$(printf '%s' "$1" | sed 's/^0*//'); case "$v" in ''|*[!0-9]*|????????????????*) echo $2 ;; *) echo $v ;; esac; }
bnum() { onlynum "$(cat $D/$1 2>/dev/null)" $2; }
secs_of() { bnum reading/$1 0; }
# 步骤 621 / 622（用户要求）：远程调试的时段不算阅读时间。
#   · 原生阅读器这边：小管家在调试期间不往 reading/<日期> 里加（agent.sh 问 dbg.sh）。
#   · KOReader 这边：KOReader 里的 kindleui 插件在调试期间让它的阅读统计"暂停"，调试的时间根本不会进统计库——所以这里直接求和就行。
#     步骤 621 的第一版是在这里按"调试时段"去扣统计库里的记录，真机上发现扣不准：KOReader 暂停过的页，记录里的开始时刻是往后挪过的，
#     不等于真实的钟点，按钟点比对会漏扣（实测漏了 120 秒），反过来也可能把主人真读的时间扣掉。改成在源头不记。
#     reading/debug-windows 仍然由 dbg.sh 记着每段调试的起止，只作备查，这里不再读它。
KODB=/mnt/us/koreader/settings/statistics.sqlite3
ko_secs() { onlynum "$(sqlite3 $KODB "select coalesce(sum(duration),0) from page_stat_data where start_time >= $1" 2>/dev/null)" 0; }
now=$(date +%s); midnight=$(( now - $(date +%H | sed 's/^0//') * 3600 - $(date +%M | sed 's/^0//') * 60 - $(date +%S | sed 's/^0//') ))
today=$(( $(secs_of $(date +%F)) + $(ko_secs $midnight) ))
week=$(ko_secs $(( midnight - 6 * 86400 )))
i=0; while [ $i -lt 7 ]; do week=$(( week + $(secs_of $(date -d "@$(( now - i * 86400 ))" +%F 2>/dev/null || echo none) ) )); i=$((i+1)); done
fmt() { m=$(( $1 / 60 )); if [ $m -ge 60 ]; then echo "$(( m / 60 )) 小时 $(( m % 60 )) 分"; else echo "$m 分钟"; fi; }
BOOK=$(sqlite3 /var/local/cc.db "select p_titles_0_nominal from Entries where p_type='Entry:Item' and p_cdeType in ('EBOK','PDOC','EBSP') and p_titles_0_nominal not like '%剪贴%' and p_titles_0_nominal not like '%Clippings%' and p_lastAccess > 0 order by p_lastAccess desc limit 1" 2>/dev/null)
if [ $today -ge 60 ]; then STAT="今天读了 $(fmt $today)"; else STAT="今天还没翻开书"; fi
# 步骤 621：draw.sh stat = 只把算出来的时间打出来（今天秒数、近七天秒数、其中 KOReader 今天的），不画屏。核对计时用。
[ "${1:-}" = stat ] && { echo "$today $week $(ko_secs $midnight)"; exit 0; }
[ $week -ge 60 ] && STAT="$STAT  ·  近七天 $(fmt $week)"
[ -n "$BOOK" ] && STAT="$STAT  ·  《$BOOK》"

# ---- 画：背景每天换一张；句子越长字越小；文字用"叠印"方式，自动和背景反色 ----
n=$(ls $D/bg/*.png 2>/dev/null | wc -l)
if [ "$n" -gt 0 ]; then
  k=$(( $(date +%j | sed 's/^0*//') % n + 1 )); BG=$(ls $D/bg/*.png | sed -n "${k}p")
  $FB -q -b -g file=$BG >/dev/null 2>&1
else
  $FB -q -b -k >/dev/null 2>&1
fi
case "$QS" in
  10|12|14) SZ=$QS ;;
  *) L=${#Q}; if [ $L -le 110 ]; then SZ=14; elif [ $L -le 250 ]; then SZ=12; else SZ=10; fi ;;
esac
$FB -q -b -o -m -M -t regular=$KAI,size=$SZ,top=330,bottom=640,left=130,right=130 "$Q" >/dev/null 2>&1
$FB -q -b -o -m -t regular=$KAI,size=8,top=830,bottom=560,left=130,right=130 "$SRC" >/dev/null 2>&1
# 步骤 592（用户要求：底下小字上下居中）：每张背景最下面那条带子的高度略有不同，生成背景时算好了这行小字该放的位置，
# 存在背景图旁边的 .pos 文件里（make_backgrounds.py）；读不到就用 1385（8 张的中间值）。原来固定在 1366，偏上。
SP=$(onlynum "$(cat "${BG%.png}.pos" 2>/dev/null)" 1385); { [ $SP -ge 1300 ] && [ $SP -le 1410 ]; } || SP=1385
$FB -q -b -o -m -t regular=$YUAN,size=7,top=$SP,left=50,right=50 "$STAT" >/dev/null 2>&1
# 步骤 583（用户要求）：太久没备份成功时，在最下面那行上方加一行小字提醒。平时不显示。
# 规则：上次成功备份距今 ≥ backup-remind-days 天（默认 7）；或者最近一次尝试失败了、而且已经 1 天以上没成功过。停用：no-backup 文件。
if [ ! -f $D/no-backup ] && [ -f $D/backup.sh ]; then
  bok=$(bnum backup-last-ok 0); bfail=$(bnum backup-last-fail 0); brd=$(bnum backup-remind-days 7)
  bage=$(( (now - bok) / 86400 )); REM=""
  if [ "$bok" = 0 ]; then REM="还没有备份过  ·  充上电、连着 Wi-Fi 会自动备份"
  elif [ $bage -ge $brd ] || { [ $bfail -gt $bok ] && [ $bage -ge 1 ]; }; then REM="已经 $bage 天没备份  ·  充上电、连着 Wi-Fi 会自动备份"; fi
  [ -n "$REM" ] && $FB -q -b -o -m -t regular=$YUAN,size=7,top=$((SP - 48)),left=50,right=50 "$REM" >/dev/null 2>&1
fi
$FB -q -s -f -W GC16 >/dev/null 2>&1            # 整屏、带一次黑白闪的完整刷新（步骤 567：明确用 GC16，把上一幅画面清干净）
echo "$(date '+%F %T') 画了锁屏（今天 $today 秒，近七天 $week 秒）" >> $D/agent.log
