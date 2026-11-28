#!/bin/sh
# 夜间波形表的开关（步骤 640）。以 root 运行。平时由 night.sh 调用（点月亮）；它自己不在开机路径上，也不会自动执行。
# 用法：wf-night.sh on | off | status
#   on   把内核里的波形表换成夜间表（黑白对调）→ 整屏归零一次（约 1.5 秒，会闪）→ 各窗口重画。之后系统照常画白底黑字，屏上是黑底白字。
#   off  换回原厂表 → 整屏归零 → 重画。
# 换表只在内存里：重启后一切还原。任何一步不对就停下并尽量换回原厂表。
# 和老办法（night.sh：驱动反色）不能同时开——那样会反两次。这里发现屏幕标志是反色就先拒绝。
D=/mnt/us/claude; KO=/mnt/us/koreader; P=$D/wf/night.patch
# /proc/eink/waveform/data 的 md5：原厂 / 夜间（第三版：清理序列 = 收尾往黑压，tools/night_waveform.py --cleanup=topoff）。
# 这两个值和补丁是一套的，只对这一台机器的这块屏有效；换了补丁要一起换。
STOCK=d9dc80b940ca230f9e6d689b659e473f; NIGHT=2f722f92e223d6f084cdc91e4aa54c14
MARK=/tmp/claude-wf-night        # 夜间表正在用的记号（给 night.sh 便宜地查；重启后 /tmp 清空，表也正好还原）
log() { echo "$(date '+%F %T') $*" >> $D/agent.log; }
lj() { ( cd $KO && ./luajit "$@" ); }
now() { md5sum < /proc/eink/waveform/data | cut -c1-32; }          # 内核自己看到的表
flag() { lj $D/fbgray.lua 2>/dev/null | sed -n 's/^grayscale=\([0-9]*\).*/\1/p'; }
state() { case "$(now)" in $STOCK) echo stock ;; $NIGHT) echo night ;; *) echo unknown ;; esac; }
switch() {      # $1 = night / stock，$2 = 归零时填的灰度
  [ -s $P ] && [ -s $D/wf-apply.lua ] && [ -s $D/wf-init.lua ] || { echo "缺文件"; return 1; }
  lj $D/wf-apply.lua $1 $P || { echo "换表没成（上面有原因），没有继续"; return 1; }
  s=$(state); [ "$s" = "$1" ] || { echo "换完之后内核看到的不是预期的表（$s），换回原厂"; lj $D/wf-apply.lua stock $P; return 1; }
  lj $D/wf-init.lua $2 || echo "整屏归零没成"
  # KOReader 在前台（不是藏着的）时不催系统窗口重画：那时窗口管理器停着，它们画出来的东西会盖在 KOReader 的画面上；
  # KOReader 自己会整屏重画（kindleui 的 toggleNight）。
  if pidof reader.lua > /dev/null && [ ! -f /tmp/claude-ko-resident ]; then :; else ( cd $KO && DISPLAY=:0.0 ./luajit $D/x-expose.lua > /dev/null 2>&1 ); fi
  if [ "$1" = night ]; then touch $MARK; else rm -f $MARK; fi
  log "波形表 → $1"
}
case "${1:-status}" in
  on)  [ "$(flag)" = 1 ] || { echo "屏幕标志现在是反色（老办法的夜间开着），先 night.sh off"; exit 1; }
       [ "$(state)" = stock ] || { echo "现在不是原厂表（$(state)），不动"; exit 1; }
       switch night 0 ;;
  off) [ "$(state)" = stock ] && { echo "已经是原厂表"; exit 0; }
       switch stock 255 ;;        # 不是原厂就试着换回（写到一半断掉的情况也能收拾；内容对不上时 wf-apply.lua 自己会拒绝）
  status) s=$(state); if [ "$s" = night ]; then touch $MARK; else rm -f $MARK; fi       # 顺便把记号摆对
          echo "波形表：$s；屏幕标志：$(flag)（1 正常 / 2 反色）" ;;
  *) echo "用法：wf-night.sh on | off | status"; exit 2 ;;
esac
