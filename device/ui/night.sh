#!/bin/sh
# 全局夜间模式（步骤 631）。以 root 运行。用法：night.sh on | off | toggle | sync | status
# 一个开关管所有画面：改的是屏幕驱动的全局"灰度方式"标志（1 = 正常，2 = 整屏反色）。它对之后所有的刷屏都生效——
# 原生界面、原生阅读器、KOReader、锁屏、提示条全都跟着变；系统画的仍是白底黑字，显示出来是黑底白字（截屏 / 显存里看不出来）。
#   · KOReader 的夜间模式改的就是同一个标志。所以 KOReader 在前台时这里不碰标志，只记状态；kindleui 插件在开书、
#     从后台回来、点月亮时对照状态文件，让 KOReader 自己的"夜间模式"设置和它一致。
#   · KOReader 真的退出时会把标志改回正常；藏到后台 / 被结束时不会改。两种情况之后都会调 night.sh sync 摆成状态文件说的样子。
#   · 试过窗口管理器自带的"反色"属性（com.lab126.winmgr epdcMode = Y8INV）：这台机器上它拒绝（系统日志 Failed to set EPDC MODE），没用它。
# 状态文件 /mnt/us/claude/night-mode：内容 on / off。没有这个文件 = 还没用过这个功能，sync 不改标志。
# 顶栏上的月亮按钮是另一回事（topbar.lua / topbar.sh）：它只负责在被点的时候调 night.sh toggle。
# 步骤 635：夜间时原生阅读器换一种刷屏方式（只更新变了的像素、每隔几页整屏刷一次），由 night-reader.lua 负责，这里管它的起停。
#   · 每几页整屏刷一次：/mnt/us/claude/night-flash-pages 里写一个数（没有这个文件 = 6；0 = 不刷）。改完跑 night.sh sync。
#   · 不想要这个功能：放一个 /mnt/us/claude/no-night-reader 再跑 night.sh sync（夜间翻页回到系统原来的刷法）。
# 不想要月亮按钮：放一个 /mnt/us/claude/no-night-btn 再跑 topbar.sh sync（三个点会回来）。整个功能停用：night.sh off，再去掉月亮按钮。
D=/mnt/us/claude; F=$D/night-mode; KO=/mnt/us/koreader
log() { echo "$(date '+%F %T') $*" >> $D/agent.log; }
state() { s=$(cat $F 2>/dev/null); case "$s" in on|off) echo $s ;; *) echo unset ;; esac; }
FBD=/var/local/kmc/bin/fbdepth
# KOReader 在前台（不是藏着的）时不碰标志：它自己管，而且那时窗口管理器是停着的，催不了窗口重画
ko_front() { pidof reader.lua > /dev/null && [ ! -f /tmp/claude-ko-resident ]; }
flag() { ( cd $KO && ./luajit $D/fbgray.lua 2>/dev/null ) | sed -n 's/^grayscale=\([0-9]*\).*/\1/p'; }      # 1 = 正常，2 = 反色
# 把标志摆成 $1（on / off）；变了才动，变了之后让所有窗口重画一遍（新方式只对之后画的东西生效）
apply() {
  ko_front && return 0
  if [ "$1" = on ]; then want=2; else want=1; fi
  [ "$(flag)" = "$want" ] && return 0
  $FBD -H $1 > /dev/null 2>&1 || return 1
  ( cd $KO && DISPLAY=:0.0 ./luajit $D/x-expose.lua > /dev/null 2>&1 )
}
# ---- 夜间时原生阅读器的刷屏方式（night-reader.lua）----
NRP=/tmp/claude-night-reader.pid
nr_n() { n=$(cat $D/night-flash-pages 2>/dev/null); case "$n" in ''|*[!0-9]*) n=6 ;; esac; echo $n; }
# 记号文件里那个进程的完整命令行（进程不在 = 空）
nr_cmd() { p=$(cat $NRP 2>/dev/null); case "$p" in ''|*[!0-9]*) return 0 ;; esac; { tr '\000' ' ' < /proc/$p/cmdline; } 2>/dev/null; }
nr_stop() { case "$(nr_cmd)" in "./luajit $D/night-reader.lua watch $NRP "*) kill "$(cat $NRP)" 2>/dev/null; usleep 300000 ;; esac; rm -f $NRP; }
# 摆成 $1（on / off）该有的样子：夜间 → 确保它在跑；否则 → 停掉它，并把它改过的窗口标题改回去。已经是对的就什么都不做。
nr_sync() {
  if [ "$1" = on ] && [ ! -f $D/no-night-reader ] && [ -x $KO/luajit ] && [ -s $D/night-reader.lua ]; then
    [ "$(nr_cmd)" = "./luajit $D/night-reader.lua watch $NRP $(nr_n) " ] && return 0
    nr_stop
    # 它说的话（正常时没有）留在 /tmp/claude-night-reader.err，每次启动覆盖。界面没起来时它连不上、自己退出，下次 sync 再起。
    ( cd $KO && DISPLAY=:0.0 setsid ./luajit $D/night-reader.lua watch $NRP $(nr_n) > /tmp/claude-night-reader.err 2>&1 < /dev/null & )
    i=0; while [ $i -lt 10 ] && [ ! -s $NRP ]; do usleep 200000; i=$((i + 1)); done      # 等它记下进程号：紧接着的"关"才找得到它
  else
    [ -f $NRP ] || return 0        # 没起过（或者已经收拾过）就没有要改回去的
    nr_stop
    ( cd $KO && DISPLAY=:0.0 ./luajit $D/night-reader.lua restore > /dev/null 2>&1 )
  fi
}
# ---- 两种做法（步骤 640）----
#   新：夜间波形表（wf-night.sh）。系统照常画白底黑字，由波形表把黑白对调；黑底上有残影清理，翻页不整片闪。只在内存里，重启还原。
#   老：屏幕驱动反色（上面的 apply）+ 阅读器改成局部更新（nr_sync）。新做法用不了时的保底——
#       缺文件、放了 /mnt/us/claude/no-wf-night、换表没成（比如 KOReader 正开着它自己的夜间模式）、以及**重启之后**（开机时不自动往内核内存里写，要再点一次月亮才回到新做法）。
# 两种不能同时开（会反两次）。WFM 这个记号在 = 现在用的是夜间波形表。
WF=$D/wf-night.sh; WFM=/tmp/claude-wf-night
wf_ok() { [ ! -f $D/no-wf-night ] && [ -s $WF ] && [ -s $D/wf/night.patch ] && [ -s $D/wf-apply.lua ] && [ -s $D/wf-init.lua ]; }
# 摆成 $1（on / off）。$2 = toggle 时才允许换波形表（要闪一下屏）；sync 只做不闪屏的事
arrange() {
  if [ "$1" = on ]; then
    if [ ! -f $WFM ] && [ "$2" = toggle ] && wf_ok; then
      apply off; nr_sync off                        # 先把老做法撤干净
      sh $WF on > /tmp/claude-wf-night.out 2>&1 || log "夜间波形表没换成，退回老做法：$(tail -n 1 /tmp/claude-wf-night.out)"
    fi
    if [ -f $WFM ]; then apply off; nr_sync off; else apply on; nr_sync on; fi
  else
    if [ -f $WFM ]; then
      [ "$2" = toggle ] && { sh $WF off > /tmp/claude-wf-night.out 2>&1 || log "原厂波形表没换回去：$(tail -n 1 /tmp/claude-wf-night.out)"; }
      [ -f $WFM ] && return 0                     # 还在夜间表上（sync 不换表；或者没换回去）：别的都不动
    fi
    apply off; nr_sync off
  fi
}
set_state() {
  echo $1 > $F.tmp && mv -f $F.tmp $F
  arrange $1 toggle
  log "夜间模式 → $1"
}
case "${1:-status}" in
  on|off) set_state $1 ;;
  toggle) if [ "$(state)" = on ]; then set_state off; else set_state on; fi ;;
  sync)
    case "$(state)" in on|off) arrange "$(state)" sync ;; esac ;;
  status) echo "夜间模式：$(state)；做法：$([ -f $WFM ] && echo 夜间波形表 || echo 驱动反色)；屏幕标志：$(flag)（1 正常 / 2 反色）；阅读器夜间刷法：$(case "$(nr_cmd)" in "./luajit $D/night-reader.lua watch $NRP "*) echo "在跑（每 $(nr_n) 页整屏刷一次）" ;; *) echo 没在跑 ;; esac)" ;;
  *) echo "用法：night.sh on | off | toggle | sync | status"; exit 2 ;;
esac
