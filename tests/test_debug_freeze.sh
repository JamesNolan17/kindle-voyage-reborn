#!/bin/sh
# 调试冻结的模拟测试（步骤 621）：sh tests/test_debug_freeze.sh
# 做法：dbg.sh、draw.sh 的路径换到临时目录；小管家那几行计时代码从 agent.sh 里原样抠出来跑。
# 电脑上没有 sqlite3 命令时用一个 python 替身（读真的 SQLite 库）。也能直接在 Kindle 上跑（用它自己的 sh 和 sqlite3，不碰真的数据）：
#   把 dbg.sh draw.sh agent.sh 和本文件放进 /tmp/t621/ 和 /tmp/t621/tests/，然后 sh /tmp/t621/tests/test_debug_freeze.sh
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d /tmp/dbgtest.XXXXXX); trap 'rm -rf "$W"' EXIT; fails=0
ago() { date -d "@$(( $(date +%s) - $1 * 60 ))" '+%Y-%m-%d %H:%M:%S'; }      # GNU 和 BusyBox 的 touch -d 都认这种写法
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
mkdir -p "$W/d/reading" "$W/bin" "$W/tmp"
M=$W/tmp/claude-debug; WIN=$W/d/reading/debug-windows; DB=$W/stat.sqlite3
sed -e "s#^D=/mnt/us/claude; M=/tmp/claude-debug;#D=$W/d; M=$M;#" "$HERE/../device/core/dbg.sh" > "$W/d/dbg.sh"
grep -q "^D=$W/d; M=$M;" "$W/d/dbg.sh" || { echo "dbg.sh 路径替换没生效"; exit 2; }
sed -e "s#^D=/mnt/us/claude\$#D=$W/d#" -e "s#^KODB=.*#KODB=$DB#" -e "s#/tmp/claude-debug#$M#g" -e "s#/var/local/cc.db#$W/none.db#" "$HERE/../device/core/draw.sh" > "$W/d/draw.sh"
grep -q "^D=$W/d\$" "$W/d/draw.sh" && grep -q "^KODB=$DB\$" "$W/d/draw.sh" || { echo "draw.sh 路径替换没生效"; exit 2; }
command -v sqlite3 > /dev/null || cat > "$W/bin/sqlite3" <<'PY'
#!/usr/bin/env python3
import sys, os, sqlite3
db, sql = sys.argv[1], sys.argv[2]
if not os.path.exists(db): sys.exit(1)
for row in sqlite3.connect(db).execute(sql): print("|".join("" if v is None else str(v) for v in row))
PY
[ -f "$W/bin/sqlite3" ] && chmod +x "$W/bin/sqlite3"; echo x > "$W/d/dash.txt"
dbg() { sh "$W/d/dbg.sh" "$@"; }
lines() { [ -f "$1" ] && wc -l < "$1" | tr -d ' ' || echo 0; }
now=$(date +%s)

echo "一、dbg.sh"
dbg on; s1=$(cat $M)
check "on：标记里是开始时刻" "$([ "$s1" -ge "$now" ] && [ "$s1" -le $((now + 2)) ] && echo ok)" "ok"
sleep 1; dbg on
check "再 on：开始时刻不变，日志只记一次“开始”" "$(cat $M) $(grep -c '调试冻结：开始' "$W/d/agent.log")" "$s1 1"
dbg tick active; check "tick（屏幕亮、刚动过）：冻结中" "$?" "0"
sleep 1; dbg tick screenSaver; check "tick（屏幕睡了）：不冻结，并收掉这一段" "$? $(ls $M 2>/dev/null | wc -l | tr -d ' ') $(lines $WIN)" "1 0 1"
dbg tick active; check "没有标记时 tick：不冻结" "$?" "1"
old() { echo $((now - 900)) > $M; touch -d "$(ago $1)" $M; }      # 一段 15 分钟前开始、最后一次动作在 $1 分钟前的调试
old 11; dbg tick active
check "标记 11 分钟没人碰：不冻结，收掉" "$? $(ls $M 2>/dev/null | wc -l | tr -d ' ') $(lines $WIN)" "1 0 2"
old 9; dbg tick active; check "标记 9 分钟：还在冻结" "$?" "0"
echo 60 > "$W/d/debug-grace"; dbg tick active; check "debug-grace 改成 60 秒后：收掉" "$? $(lines $WIN)" "1 3"; rm -f "$W/d/debug-grace"
echo "0x12 乱写" > "$W/d/debug-grace"; old 9; dbg tick active; check "debug-grace 写坏了：按默认 600 秒，不报错" "$?" "0"; rm -f "$W/d/debug-grace"
dbg off; check "off：记下一段，标记没了" "$(ls $M 2>/dev/null | wc -l | tr -d ' ') $(lines $WIN)" "0 4"
dbg off; check "再 off：不多记" "$(lines $WIN)" "4"
echo "不是数字" > $M; dbg off; check "标记内容写坏：丢掉，不记，不报错" "$(ls $M 2>/dev/null | wc -l | tr -d ' ') $(lines $WIN) $(grep -c '读不出开始时刻' "$W/d/agent.log")" "0 4 1"
dbg on; dbg off; check "同一秒里开始又结束：不记" "$(lines $WIN) $(grep -c '不到 1 秒' "$W/d/agent.log")" "4 1"
dbg on; sleep 1; dbg off & dbg off & wait
check "两个同时 off：只记一行" "$(lines $WIN)" "5"
printf '%s\n' "$((now - 10 * 86400 - 50)) $((now - 10 * 86400))" "乱七八糟 的一行" "123" "$((now - 3 * 86400 - 50)) $((now - 3 * 86400))" > $WIN
dbg on; sleep 1; dbg off
check "收的时候顺手清理：十天前的、写坏的行去掉，三天前的留着" "$(lines $WIN) $(head -n 1 $WIN)" "2 $((now - 3 * 86400 - 50)) $((now - 3 * 86400))"
check "日志里没有报错字样" "$(grep -c -i 'not found\|syntax\|arith' "$W/d/agent.log")" "0"

echo "二、小管家的计时那几行（从 agent.sh 原样抠出来）"
sed -n '/^  # 步骤 621（用户要求）：远程调试期间不计时/,/^  if \[ \$acc -ge 60 \]/p' "$HERE/../device/core/agent.sh" | sed "s#/tmp/claude-debug#$M#g" > "$W/snip.sh"
check "抠到了 4 行" "$(lines "$W/snip.sh")" "4"
cat > "$W/agent-harness.sh" <<H
D=$W/d; acc=0; pst=\$1; app=\$2
num() { v=\$(cat \$D/\$1 2>/dev/null | sed 's/^0*//'); case "\$v" in ''|*[!0-9]*) echo \$2 ;; *) echo \$v ;; esac; }
i=0; while [ \$i -lt \$3 ]; do
$(cat "$W/snip.sh")
i=\$((i+1)); done; echo \$acc
H
rm -f $M $WIN "$W/d/reading/"*; R=$W/d/reading/$(date +%F)
tick() { sh "$W/agent-harness.sh" "$@" > /dev/null 2>> "$W/harness.err"; cat $R 2>/dev/null || echo 0; }
check "没在调试、原生阅读器在前台：4 拍记 120 秒" "$(tick active com.lab126.booklet.reader 4)" "120"
dbg on
check "调试中：4 拍一秒不加" "$(tick active com.lab126.booklet.reader 4)" "120"
dbg off
check "收工后：2 拍又加 60 秒" "$(tick active com.lab126.booklet.reader 2)" "180"
check "前台不是阅读器：不加" "$(tick active com.lab126.booklet.home 2)" "180"
echo $((now - 900)) > $M; touch -d "$(ago 11)" $M
check "标记过期了：这一拍起恢复计时，并记下这一段" "$(tick active com.lab126.booklet.reader 2) $(lines $WIN)" "240 1"
mv "$W/d/dbg.sh" "$W/d/dbg.sh.off"; echo $now > $M
check "dbg.sh 不在时（装坏了）：照常计时，不会卡住" "$(tick active com.lab126.booklet.reader 2)" "300"
mv "$W/d/dbg.sh.off" "$W/d/dbg.sh"; rm -f $M
check "除了“找不到 dbg.sh”那两句，没有别的报错" "$(grep -vc 'dbg.sh' "$W/harness.err")" "0"

echo "三、锁屏的时间（draw.sh stat）"
rm -f $WIN "$W/d/reading/"*
PATH="$W/bin:$PATH" sqlite3 "$DB" "select 1" > /dev/null 2>&1      # 替身遇到不存在的库会直接退出，所以库用下面两种办法之一建
if command -v python3 > /dev/null; then python3 -c "
import sys, sqlite3
c = sqlite3.connect(sys.argv[1]); now = int(sys.argv[2])
c.execute('create table page_stat_data(id_book integer, page integer, start_time integer, duration integer, total_pages integer)')
c.executemany('insert into page_stat_data values(1,1,?,?,10)', [(now-2400,100), (now-2000,120), (now-1500,60), (now-1000,90), (now-3*86400,300), (now-8*86400,999)]); c.commit()" "$DB" "$now"
else sqlite3 "$DB" "create table page_stat_data(id_book integer, page integer, start_time integer, duration integer, total_pages integer);
  insert into page_stat_data values(1,1,$((now-2400)),100,10),(1,1,$((now-2000)),120,10),(1,1,$((now-1500)),60,10),(1,1,$((now-1000)),90,10),(1,1,$((now-3*86400)),300,10),(1,1,$((now-8*86400)),999,10);"
fi
stat() { PATH="$W/bin:$PATH" sh "$W/d/draw.sh" stat 2>&1; }
wk() { stat | cut -d' ' -f2; }
check "近七天 = 统计库里七天内的总和 100+120+60+90+300" "$(wk)" "670"
echo "$((now - 1950)) $((now - 1700))" > $WIN; echo $((now - 1010)) > $M
check "有调试时段记录、有没收掉的标记：锁屏不按时段扣（步骤 622 起由 KOReader 自己在调试时暂停统计）" "$(wk)" "670"
rm -f $M; echo 600 > "$W/d/reading/$(date +%F)"
check "加上原生阅读器记的 600 秒" "$(wk)" "1270"
if [ $(( now - $(date -d "$(date +%F) 00:00:00" +%s) )) -gt 2500 ]; then
  check "今天 = 原生 600 + KOReader 今天的 100+120+60+90" "$(stat | cut -d' ' -f1,3)" "970 370"
else echo "  跳过：现在离零点太近，“今天”那一项不好比"; fi
rm -f "$DB"; check "KOReader 的统计库不在：只算原生的，不报错" "$(stat)" "600 600 0"
echo; [ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
