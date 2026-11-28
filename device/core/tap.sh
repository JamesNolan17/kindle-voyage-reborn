#!/bin/sh
# 模拟手指在屏幕上点一下（步骤 578，用户让我"自己点一下试试"）。用法：tap.sh X Y     坐标是屏幕像素（1072×1448，左上角是 0,0）
# 做法：往触摸屏设备 /dev/input/event1（cyttsp4_mt，多点触控协议 B）写一组"按下"事件，0.15 秒后写"抬起"。
# 每个事件 16 字节：时间 8 字节（写 0，内核自己填）+ 类型 2 + 代码 2 + 值 4，小端。
DEV=/dev/input/event1
le16() { printf "\\$(printf '%03o' $(($1 & 255)))\\$(printf '%03o' $((($1 >> 8) & 255)))"; }
le32() { printf "\\$(printf '%03o' $(($1 & 255)))\\$(printf '%03o' $((($1 >> 8) & 255)))\\$(printf '%03o' $((($1 >> 16) & 255)))\\$(printf '%03o' $((($1 >> 24) & 255)))"; }
ev() { printf '\000\000\000\000\000\000\000\000'; le16 $1; le16 $2; le32 $3; }
X=$1; Y=$2; [ -n "$X" ] && [ -n "$Y" ] || { echo "用法：tap.sh X Y"; exit 2; }
# 步骤 635 加的保险：TAP_APP=应用名 时，前台不是它就不点（退出码 3）。写成批的点屏脚本时必须带上，每一下都会查。
# 起因：我以为测试书还开着，其实屏幕已经回到主页，一串"翻页"点开了主人的书并翻了二十多页。
if [ -n "$TAP_APP" ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" != "$TAP_APP" ]; then echo "前台不是 $TAP_APP，没点"; exit 3; fi
# 步骤 621：模拟点屏 = 有人在调试，不是主人在读——碰一下调试标记，这段时间不计入阅读时间（见 dbg.sh）。
M=/tmp/claude-debug; if [ -s $M ]; then touch $M; else sh /mnt/us/claude/dbg.sh on 2>/dev/null; fi
# 步骤 616：先按在 (X+3, Y+3) 再挪到 (X, Y)。原因：内核会丢掉"和上一次一样的坐标值"——连着两次点同一个 X 或同一个 Y 时，
# 那一轴就不上报；KOReader 平时记得住上一次的值，但它重排版面后会清空触摸状态，于是下一次点击缺一轴、被整个丢掉
#（表现为"重排之后同一行 / 同一列的点击没反应"，害我以为是界面的毛病）。挪一下保证两轴都重新上报，3 像素在点击的容差之内。
# 设备要求每次写入都是整事件（16 字节的整数倍）：零碎写会被拒。所以先拼到文件里，再用 cat 一次写进去。
T=/tmp/claude-tap.$$
{ ev 3 47 0; ev 3 57 4242; ev 3 53 $((X + 3)); ev 3 54 $((Y + 3)); ev 1 330 1; ev 1 325 1; ev 0 0 0; ev 3 53 $X; ev 3 54 $Y; ev 0 0 0; } > $T.down      # 槽 0、跟踪号、X、Y、BTN_TOUCH、BTN_TOOL_FINGER、同步
{ ev 3 47 0; ev 3 57 4294967295; ev 1 330 0; ev 1 325 0; ev 0 0 0; } > $T.up                          # 跟踪号 -1 = 抬起
[ "$(wc -c < $T.down)" = 160 ] && [ "$(wc -c < $T.up)" = 80 ] || { echo "事件没拼对"; rm -f $T.down $T.up; exit 1; }
cat $T.down > $DEV
usleep 150000 2>/dev/null || sleep 1
cat $T.up > $DEV
rm -f $T.down $T.up
