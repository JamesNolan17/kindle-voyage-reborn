#!/bin/sh
# 启动 KOReader（步骤 612 从 btn-koreader.sh 里原样拆出来的；启动步骤一个字没改）。用法：ko-launch.sh [要直接打开的书的完整路径]
# 给了书：把"时间<TAB>来由<TAB>路径"写进 /tmp/kindlesync-open，KOReader 起来后由 kindlesync 插件读到并直接打开那本书（两分钟内有效）。
# 第二个参数说明这次是怎么来的：native = 你正在原生里看这本书时点了 K（原生的位置说了算）；redirect = KOReader 模式下在书架上点了书（原生只是过了一下手）；
# direct = 步骤 622 的"直接开"：书是接管程序交过来的，原生阅读器没启动过。这时前台已经是接管程序（一个没有画面的应用），所以
#   · 不用先切回主页；· 不经"脚本启动器"，直接以 root 运行 KOReader 的启动脚本（和脚本启动器内部做的是同一条命令）；
#   · 等 KOReader 退出的看守改成盯进程（没有脚本启动器的退出事件可等）。KOReader 的启动脚本退出时自己会请系统切回主页，接管程序随之退出。
WHY=${2:-redirect}
rm -f /tmp/claude-ko-resident-killed      # 上一轮留下的"后台回收"记号（如果有）和这一次启动无关
# 步骤 624：direct 时第三个参数是真正的来由（native / redirect / direct），写给 KOReader 的就是它
TELL=${2:-redirect}; [ "$WHY" = direct ] && TELL=${3:-direct}
if [ -n "$1" ] && [ -f "$1" ]; then printf '%s\t%s\t%s\n' "$(date +%s)" "$TELL" "$1" > /tmp/kindlesync-open.tmp && mv /tmp/kindlesync-open.tmp /tmp/kindlesync-open; else rm -f /tmp/kindlesync-open; fi
# ---- 以下是步骤 577 / 579 / 588 / 608 的原内容 ----
# 顶栏"KOReader"按钮点下去跑的就是这个（步骤 577）。系统经应用登记表里的 com.claude.koreader 启动它。
# 它请系统用"脚本启动器"去运行 KOReader 的启动脚本（和你在主页点 KOReader 那本"书"是同一条路），自己多活几秒再退出。
#
# 步骤 579：从这个按钮进 KOReader、再退出来之后屏幕一片白（用户 11-27 01:52 报的）。原因：KOReader 退出时把屏幕清成白的，
# 而系统以为"上一个应用"是这个小脚本（早就退出了），没有通知主页重画。两手准备：
#   1. 先请系统切回主页，再启动 KOReader——这样"上一个应用"就是主页，退出时系统会让它恢复并重画
#   2. 另起一个脱离出去的小看守：等脚本启动器退出（= KOReader 退了），如果停在主页，就切一下页面逼主页重画一遍
[ "$WHY" = direct ] || { lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home; sleep 1; }
if [ "$WHY" = direct ]; then
  # KOReader 的启动脚本运行时会把自己拷到 /var/tmp/koreader.sh，全部收尾做完（恢复界面、切回主页）才删掉它：等它消失再做退出之后的事
  ( setsid sh -c '
    n=0; while [ $n -lt 60 ] && ! pidof reader.lua >/dev/null; do sleep 1; n=$((n+1)); done
    while pidof reader.lua >/dev/null; do sleep 1; done
    n=0; while [ $n -lt 20 ] && [ -f /var/tmp/koreader.sh ]; do sleep 1; n=$((n+1)); done
    # 步骤 624：是"后台的 KOReader 到时间被回收"的话，用户这时在干别的，不要去动界面
    [ -f /tmp/claude-ko-resident-killed ] && { rm -f /tmp/claude-ko-resident-killed; exit 0; }
    sh /mnt/us/claude/ko-after.sh
    ' >/dev/null 2>&1 < /dev/null & )
else
( setsid sh -c '
    n=0
    while [ $n -lt 40 ]; do
      ev=$(lipc-wait-event com.lab126.appmgrd processExited 2>/dev/null) || break
      case "$ev" in *shell_integrati*) break ;; esac
      n=$((n+1))
    done
    [ -f /tmp/claude-ko-resident-killed ] && { rm -f /tmp/claude-ko-resident-killed; exit 0; }      # 步骤 624：后台回收，不动界面
    sh /mnt/us/claude/ko-after.sh       # 步骤 615：退出之后的事挪到单独的脚本里（补隐藏项、重画主页；或者按请求用原生阅读器接着打开这本书）
    ' >/dev/null 2>&1 < /dev/null & )
fi
# 步骤 608：压感翻页键。KOReader 启动时会把压感键打开，但系统在切换应用之后又把它关掉（实测：KOReader 开着时 fsrkeypadEnable=0），
# 结果在 KOReader 里按侧边没反应。这里另起一个小看守：KOReader 开着的时候每 10 秒看一眼，三个开关不是 1 就拨回 1。
# KOReader 退出后不去"恢复"：这三个开关本来就是系统自己随前台应用改的，我拿旧值去盖反而可能盖掉原生阅读器刚设好的值。
( setsid sh -c '
    n=0; while [ $n -lt 30 ] && ! pidof reader.lua >/dev/null; do sleep 2; n=$((n+1)); done
    while pidof reader.lua >/dev/null; do
      [ -f /tmp/claude-ko-resident ] && { sleep 10; continue; }          # 步骤 624：KOReader 藏在后台时不管压感键（那是原生的事）
      for p in fsrkeypadEnable fsrkeypadPrevEnable fsrkeypadNextEnable; do
        [ "$(lipc-get-prop com.lab126.deviced $p 2>/dev/null)" = 1 ] || lipc-set-prop -i com.lab126.deviced $p 1 2>/dev/null
      done
      sleep 10
    done' >/dev/null 2>&1 < /dev/null & )
# 步骤 588：主页上的 KOReader 卡片隐藏时，启动脚本在 /mnt/us/claude/launchers/；没隐藏时还在书架目录里。哪个在用哪个。
S=/mnt/us/claude/launchers/KOReader.sh; [ -f $S ] || S=/mnt/us/documents/KOReader.sh
if [ "$WHY" = direct ]; then
  ( setsid sh -l "$S" >/dev/null 2>&1 < /dev/null & )
else
  lipc-set-prop com.lab126.appmgrd start "app://tech.hackerdude.shell_integration.launcher$S"
  sleep 6
fi
