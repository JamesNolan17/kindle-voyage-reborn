#!/bin/sh
# topbar.sh 的模拟测试（步骤 632）：sh tests/test_topbar.sh
# 做法：路径换到临时目录；luajit 用一个 perl 写的替身（把自己的命令行伪装成"./luajit 脚本 参数…"、写进程号文件、然后一直睡）；
# xwininfo 用替身（有没有 no-bar 文件决定顶栏窗口"在不在"）。真程序 topbar.lua 要在 Kindle 上才能跑，这里只测起停的逻辑。
# 以前这个测试偶尔会失败一项（25 次里 1 次："原生模式：只有月亮"得到 night：不在）。原因在替身，不在 topbar.sh：
#   · usleep 的替身原来什么都不做就返回，topbar.sh 里"最多等 10 × 0.2 秒让进程写出进程号"实际上一眨眼就过去了，替身进程慢一点就赶不上；
#   · luajit 的替身原来先写进程号文件、后改命令行，中间有一小段"文件有了、命令行还不对"的时间。
# 现在：usleep 的替身真的睡那么久（和设备上一样）；luajit 的替身先改命令行、再写进程号文件（文件一出现，命令行已经是对的）；
# 起旧版替身之后不再死等 1 秒，而是等到它们的进程号文件出现。检查项一条没少、一条没放宽。
HERE=$(cd "$(dirname "$0")" && pwd); fails=0
command -v perl > /dev/null || { echo "跳过：这台机器没有 perl（替身要用）"; exit 0; }
T=$(mktemp -d /tmp/tbtest.XXXXXX); trap 'for f in "$T"/tmp/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done; rm -rf "$T"' EXIT
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
mkdir -p "$T/d" "$T/ko" "$T/bin" "$T/tmp"
sed -e "s#^D=/mnt/us/claude; KO=/mnt/us/koreader;#D=$T/d; KO=$T/ko;#" -e "s#/tmp/claude-#$T/tmp/claude-#g" "$HERE/../device/ui/topbar.sh" > "$T/d/topbar.sh"
grep -q "^D=$T/d; KO=$T/ko;" "$T/d/topbar.sh" || { echo "路径替换没生效"; exit 2; }
cat > "$T/ko/luajit" <<'P'
#!/usr/bin/perl
$0 = "./luajit " . join(" ", @ARGV);
my $pidf = $ARGV[-1]; open(my $f, ">", $pidf); print $f "$$\n"; close($f);
sleep 300;
P
printf '#!/bin/sh\n[ -f %s/no-bar ] || echo "0x1 \\"L:C_N:searchBar_ID:system\\""\n' "$T" > "$T/bin/xwininfo"
printf '#!/usr/bin/perl\nselect(undef, undef, undef, $ARGV[0] / 1000000);\n' > "$T/bin/usleep"; chmod +x "$T/ko/luajit" "$T/bin/"*
echo x > "$T/d/topbar.lua"; echo x > "$T/d/topbar-icons.lua"
run() { PATH="$T/bin:$PATH" sh "$T/d/topbar.sh" "$@" 2>&1; }
st() { run status | sed 's/（进程.*//' | tr '\n' ' '; }
B=$T/tmp/claude-topbar-badge.pid
appear() { for f in "$@"; do i=0; while [ $i -lt 50 ] && [ ! -s "$f" ]; do "$T/bin/usleep" 100000; i=$((i + 1)); done; done; }   # 等进程号文件出现（最多 5 秒）

run sync; check "原生模式：只有月亮" "$(st)" "badge：不在 night：在 "
touch "$T/d/mode-toggle-on"; echo koreader > "$T/d/reader-mode"; run sync
check "KOReader 模式：徽标和月亮都在" "$(st)" "badge：在 night：在 "
p1=$(cat $B); run sync; check "再 sync 一次：不重复起进程" "$(cat $B)" "$p1"
echo native > "$T/d/reader-mode"; run sync; sleep 1
check "切回原生：徽标的进程被停掉" "$(st)$(kill -0 $p1 2>/dev/null && echo 活着 || echo 没了)" "badge：不在 night：在 没了"
touch "$T/d/no-night-btn"; run sync; check "放了 no-night-btn：月亮也停" "$(st)" "badge：不在 night：不在 "; rm "$T/d/no-night-btn"
echo koreader > "$T/d/reader-mode"; touch "$T/d/no-k-badge"; run sync; check "放了 no-k-badge：KOReader 模式也不起徽标" "$(st)" "badge：不在 night：在 "; rm "$T/d/no-k-badge"; run off
touch "$T/no-bar"; s=$(date +%s); run sync
check "顶栏窗口不在：不起进程，也不白等" "$(st)$([ $(( $(date +%s) - s )) -le 1 ] && echo 快)" "badge：不在 night：不在 快"; rm "$T/no-bar"
# 步骤 632 之前的两个程序留下的进程：按旧的命令行起两个替身
( cd "$T/ko" && setsid ./luajit "$T/d/k-badge.lua" "$T/tmp/claude-k-badge.pid" > /dev/null 2>&1 < /dev/null & )
( cd "$T/ko" && setsid ./luajit "$T/d/night-btn.lua" "$T/tmp/claude-night-btn.pid" > /dev/null 2>&1 < /dev/null & ); appear "$T/tmp/claude-k-badge.pid" "$T/tmp/claude-night-btn.pid"
o1=$(cat "$T/tmp/claude-k-badge.pid"); o2=$(cat "$T/tmp/claude-night-btn.pid"); run sync; sleep 1
check "旧版遗留的两个进程被清掉，记号文件也删了" "$(kill -0 $o1 2>/dev/null && echo 在)$(kill -0 $o2 2>/dev/null && echo 在)$(ls "$T/tmp/claude-k-badge.pid" "$T/tmp/claude-night-btn.pid" 2>/dev/null | wc -l | tr -d ' ')" "0"
sleep 300 & inn=$!; echo $inn > "$T/tmp/claude-k-badge.pid"; run sync
check "旧记号文件指向不相干的进程：不误杀，只删记号文件" "$(kill -0 $inn 2>/dev/null && echo 活着)$(ls "$T/tmp/claude-k-badge.pid" 2>/dev/null | wc -l | tr -d ' ')" "活着0"; kill $inn 2>/dev/null
run off; sleep 1; check "off：两个都停" "$(st)" "badge：不在 night：不在 "
echo; [ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
