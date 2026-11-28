#!/bin/sh
# 顶栏上两个小东西的起停（步骤 632：原来的 k-badge.sh 和 night.sh 里管月亮按钮的那一段并到这里）。以 root 运行。
# 用法：topbar.sh sync | off | status
#   sync    按现在的状态摆好：该在的确保在跑，不该在的停掉。已经是对的就什么都不做。
#           · K 徽标（badge）：阅读模式总开关 mode-toggle-on 在、reader-mode 是 koreader、没有 no-k-badge → 在
#           · 月亮按钮（night）：没有 no-night-btn → 在
#   off     两个都停掉（露出原来的 K 和三个点）
# 东西本身是 topbar.lua（一个进程管一个）；进程在 = 东西在。界面重启后它们会自己退出，看守每十几秒调一次 sync 补回来。
D=/mnt/us/claude; KO=/mnt/us/koreader; FB=/var/local/kmc/bin/fbink
pidf() { echo /tmp/claude-topbar-$1.pid; }
# 记号文件里的进程还在、而且确实是这个东西的进程（对完整命令行）
alive() { p=$(cat $(pidf $1) 2>/dev/null); case "$p" in ''|*[!0-9]*) return 1 ;; esac; [ "$( { tr '\000' ' ' < /proc/$p/cmdline; } 2>/dev/null )" = "./luajit $D/topbar.lua $1 $(pidf $1) " ]; }
want() {
  case $1 in
    badge) [ -f $D/mode-toggle-on ] && [ "$(cat $D/reader-mode 2>/dev/null)" = koreader ] && [ ! -f $D/no-k-badge ] ;;
    night) [ ! -f $D/no-night-btn ] ;;
  esac
}
# 让墨水屏把 K 图标那一小块重刷一下（窗口系统一般会自己刷；这是保险：只刷新屏幕上已有的内容，不画东西）
nudge() { [ $1 = badge ] && { sleep 1; $FB -q -s top=75,left=588,width=50,height=50 > /dev/null 2>&1; }; return 0; }
# 顶栏窗口现在在不在。不在（刚开机、界面正在重启）就不用起进程——起了也是立刻退出，还要白等
bar_exists() { DISPLAY=:0.0 xwininfo -root -tree 2>/dev/null | grep -q "N:searchBar"; }
# 步骤 632 之前这两个东西是另外两个程序（k-badge.lua、night-btn.lua），进程号记在别的文件里。升级时它们可能还在跑：
# 不清掉的话会和新的叠在一起，而且切回原生模式时旧的徽标没人管。按完整命令行点名清理，清过一次之后这里什么都不做。
legacy_cleanup() {
  for o in k-badge night-btn; do
    f=/tmp/claude-$o.pid; [ -f $f ] || continue
    p=$(cat $f 2>/dev/null); case "$p" in ''|*[!0-9]*) rm -f $f; continue ;; esac
    [ "$( { tr '\000' ' ' < /proc/$p/cmdline; } 2>/dev/null )" = "./luajit $D/$o.lua $f " ] && kill $p 2>/dev/null
    rm -f $f
  done
}
start() {
  alive $1 && return 0
  [ -x $KO/luajit ] && [ -s $D/topbar.lua ] && [ -s $D/topbar-icons.lua ] || return 1
  bar_exists || return 1
  # 它说的话（正常时没有；异常退出时会有一句原因）留在 /tmp/claude-topbar-<名字>.err，每次启动覆盖
  rm -f $(pidf $1); ( cd $KO && DISPLAY=:0.0 setsid ./luajit $D/topbar.lua $1 $(pidf $1) > /tmp/claude-topbar-$1.err 2>&1 < /dev/null & )
  i=0; while [ $i -lt 10 ] && [ ! -s $(pidf $1) ]; do usleep 200000; i=$((i + 1)); done
  alive $1 && nudge $1
}
stop() { alive $1 || { rm -f $(pidf $1); return 0; }; kill "$(cat $(pidf $1))" 2>/dev/null; rm -f $(pidf $1); nudge $1; }
case "${1:-status}" in
  sync) legacy_cleanup; for k in badge night; do if want $k; then start $k; else stop $k; fi; done ;;
  off) legacy_cleanup; for k in badge night; do stop $k; done ;;
  status) for k in badge night; do alive $k && echo "$k：在（进程 $(cat $(pidf $k))）" || echo "$k：不在"; done ;;
  *) echo "用法：topbar.sh sync | off | status"; exit 2 ;;
esac
