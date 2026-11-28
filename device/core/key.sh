#!/bin/sh
# 模拟按一下 Voyage 侧边的压感翻页键（步骤 608，测 KOReader 认不认它）。用法：key.sh fwd|back [次数=1]
# 往压感键设备 /dev/input/event2（fsr_keypad）写"按下 / 抬起"两组事件；键码 109 = 下一页，104 = 上一页。
DEV=/dev/input/event2
case "$1" in fwd) C=109 ;; back) C=104 ;; *) echo "用法：key.sh fwd|back [次数]"; exit 2 ;; esac
N=${2:-1}
# 步骤 621：模拟按键 = 有人在调试——碰一下调试标记，这段时间不计入阅读时间（见 dbg.sh）。
# 步骤 635 加的保险：TAP_APP=应用名 时，前台不是它就不点（退出码 3）。写成批的点屏脚本时必须带上，每一下都会查。
# 起因：我以为测试书还开着，其实屏幕已经回到主页，一串"翻页"点开了主人的书并翻了二十多页。
if [ -n "$TAP_APP" ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" != "$TAP_APP" ]; then echo "前台不是 $TAP_APP，没点"; exit 3; fi
M=/tmp/claude-debug; if [ -s $M ]; then touch $M; else sh /mnt/us/claude/dbg.sh on 2>/dev/null; fi
le16() { printf "\\$(printf '%03o' $(($1 & 255)))\\$(printf '%03o' $((($1 >> 8) & 255)))"; }
le32() { printf "\\$(printf '%03o' $(($1 & 255)))\\$(printf '%03o' $((($1 >> 8) & 255)))\\$(printf '%03o' $((($1 >> 16) & 255)))\\$(printf '%03o' $((($1 >> 24) & 255)))"; }
ev() { printf '\000\000\000\000\000\000\000\000'; le16 $1; le16 $2; le32 $3; }
T=/tmp/claude-key.$$
{ ev 1 $C 1; ev 0 0 0; } > $T.down; { ev 1 $C 0; ev 0 0 0; } > $T.up
[ "$(wc -c < $T.down)" = 32 ] && [ "$(wc -c < $T.up)" = 32 ] || { echo "事件没拼对"; rm -f $T.down $T.up; exit 1; }
i=0
while [ $i -lt $N ]; do
  cat $T.down > $DEV; usleep 120000 2>/dev/null || sleep 1; cat $T.up > $DEV
  i=$((i + 1)); [ $i -lt $N ] && sleep 2
done
rm -f $T.down $T.up
