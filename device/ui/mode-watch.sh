#!/bin/sh
# 阅读模式的看守（步骤 612；步骤 622 起多了"直接开"）。
# KOReader 模式下在原生书架上点一本 AZW3，有两条路进 KOReader：
#   1. 直接开（步骤 622，正常走这条）：系统把书交给接管程序 open-app.lua，它把路径写进 /tmp/claude-open-req，这里一看到就启动 KOReader 开这本书。
#      原生阅读器不启动。0.2 秒看一次请求。
#   2. 老办法（保底）：原生阅读器已经把某本 AZW3 打开了（接管没生效、或者从别的入口开的书），就把它换到 KOReader 里打开。
# 用法：mode-watch.sh               常驻（同时只会有一个；由 K 按钮、covers/apply.sh 拉起）
#       mode-watch.sh current-book  打印原生阅读器现在开着的那本书的路径（没有就什么都不打印）
# 只在三个条件都满足时才动手：有总开关 mode-toggle-on、reader-mode 里是 koreader、KOReader 没在跑。别的时候只是空等。
# 保险：换过去之后 45 秒内 KOReader 没起来，就自动把模式改回 native 并提示——免得"点书就弹回主页"把你困住。
D=/mnt/us/claude; PIDF=/tmp/claude-mode-watch.pid; LOG=$D/agent.log; REQ=/tmp/claude-open-req
current_book() {
  # 原生阅读器排 AZW3 用的是一个单独的进程 webreader：书开着时它拿着那本书的文件，回到主页就放手（步骤 612 真机上看到的）。
  # 不能看系统界面进程 cvm：它会一直拿着以前开过的书。用 readlink 取路径（ls 会把中文文件名显示成问号）。
  for p in $(pidof webreader 2>/dev/null); do
    for l in /proc/$p/fd/*; do
      t=$(readlink "$l" 2>/dev/null)
      case "$t" in /mnt/us/documents/*.azw3) echo "$t"; return 0 ;; esac
    done
  done
}
[ "$1" = current-book ] && { current_book; exit 0; }
# 同时只跑一个：记号文件里的进程还活着、而且确实是这个脚本，就退出
if [ -f $PIDF ]; then
  o=$(cat $PIDF 2>/dev/null)
  case "$o" in ''|*[!0-9]*) ;; *) if [ "$o" != $$ ] && [ -r /proc/$o/cmdline ] && tr '\000' ' ' < /proc/$o/cmdline | grep -q "mode-watch.sh"; then exit 0; fi ;; esac
fi
echo $$ > $PIDF
RES=/tmp/claude-ko-resident       # 步骤 624：有它 = 有一个藏在后台（冻结着）的 KOReader
# KOReader 在前台吗（进程在、而且不是藏着的）
ko_visible() { pidof reader.lua >/dev/null && [ ! -f $RES ]; }
want() { [ -f $D/mode-toggle-on ] && [ "$(cat $D/reader-mode 2>/dev/null)" = koreader ] && ! ko_visible; }
# 等一秒；期间每 0.2 秒看一眼有没有开书请求或 K 按钮的记号，有就提前回来
nap() { i=0; while [ $i -lt 5 ]; do { [ -f $REQ ] || [ -f /tmp/claude-k-now ]; } && return 0; usleep 200000; i=$((i + 1)); done; }
# KOReader 在前台的这段时间守着它，直到它退出、或者藏到后台（步骤 624）。
#   它留了"藏起来"的请求（/tmp/claude-ko-hide）：0.3 秒内接手——冻结它、让原生界面回来，然后做退出之后的那些事（不含"逼主页重画"）。
#   这期间冒出来的开书请求、K 按钮记号都不算数。
ko_wait() {
  j=0
  while :; do
    if [ -f /tmp/claude-ko-hide ]; then
      sh $D/ko-resident.sh hide; sh $D/ko-after.sh hidden
      rm -f /tmp/claude-k-now $REQ; return 0
    fi
    j=$((j + 1)); if [ $((j % 10)) = 0 ]; then ko_visible || break; rm -f $REQ; fi
    usleep 300000
  done
  rm -f /tmp/claude-k-now                                                  # KOReader 里误触留下的记号不算
  sleep 6                                                                  # 真的退出了：系统要回主页、重画，等它稳定
  return 0
}
# 等 KOReader 起来（最多 45 秒）。起来了：守到它退出或藏起来，返回 0。没起来：返回 1。
ko_cycle() {
  n=0; while [ $n -lt 45 ] && ! pidof reader.lua >/dev/null; do rm -f $REQ; sleep 1; n=$((n + 1)); done
  pidof reader.lua >/dev/null || return 1
  ko_wait
}
# 把一本书交给 KOReader：后台有藏着的就叫它回来（快），没有或者叫不回来就从头启动。$1 = 书，$2 = 来由（direct / native / redirect）
open_in_ko() {
  if sh $D/ko-resident.sh hidden && sh $D/ko-resident.sh show "$2" "$1"; then ko_wait; return 0; fi
  ( setsid sh $D/ko-launch.sh "$1" direct "$2" >/dev/null 2>&1 < /dev/null & )
  ko_cycle || give_up
}
# 后台的 KOReader 什么时候彻底结束：藏够了时间（ko-resident-secs，默认 1800 秒）；刚插上电源（线的另一头可能是电脑，
# 系统要把用户分区交出去，不能有进程占着）；或者记号在、进程却不对了。
res_gc() {
  [ -f $RES ] || { prev_chg=; return 0; }
  ts=$(cut -f1 $RES 2>/dev/null | tr -cd 0-9); [ -n "$ts" ] || ts=0
  lim=$(cat $D/ko-resident-secs 2>/dev/null | tr -cd 0-9); [ -n "$lim" ] || lim=1800
  age=$(( $(date +%s) - ts )); chg=$(lipc-get-prop com.lab126.powerd isCharging 2>/dev/null)
  if [ $age -ge $lim ]; then sh $D/ko-resident.sh kill "藏了 $((age / 60)) 分钟，到时间了"
  elif [ "$chg" = 1 ] && [ "$prev_chg" = 0 ]; then sh $D/ko-resident.sh kill "插上了电源"
  elif ! sh $D/ko-resident.sh hidden; then sh $D/ko-resident.sh kill "记号在但进程不对"
  fi
  prev_chg=$chg
}
# KOReader 没起来的保险：模式改回 native、登记表摆回原生，免得"点书没反应"把人困住
give_up() {
  echo native > $D/reader-mode; sh $D/state-sync.sh
  echo "$(date "+%F %T") KOReader 45 秒没起来，模式改回 native" >> $LOG
  # 这时前台停在一个没有画面的应用上，屏幕是一片白（步骤 612 真机上看到的）：先切回主页，等它画出来，再提示
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null
  sleep 4
  ( setsid sh -c "sh $D/toast.sh show \"KOReader 没启动，已换回原生模式\"; sleep 8; sh $D/toast.sh hide" >/dev/null 2>&1 < /dev/null & )
  sleep 10
}
# 接管程序能不能用（步骤 622）
open_app_ok() { [ -s /var/local/claude/open-app.lua ] && [ ! -f $D/no-open-app ]; }
sh $D/state-sync.sh                               # 启动时把跟着状态走的东西摆好：谁来开 AZW3、夜间模式的屏幕标志、顶栏的徽标和月亮（重启、装新版之后都会走到这里）
tick=0; prev_chg=
while :; do
  # 每十几圈核对一次（界面框架重启后顶栏是新窗口，徽标和月亮的进程会自己退出；屏幕标志也可能被别人改回去——这里补回来）。
  # 不调整个 state-sync.sh："谁来开 AZW3"只在模式变的时候才会变，不用每十几秒去查一遍登记表
  tick=$((tick + 1)); [ $((tick % 15)) = 0 ] && { sh $D/night.sh sync > /dev/null 2>&1; sh $D/topbar.sh sync > /dev/null 2>&1; }
  res_gc
  # 步骤 622：接管程序交来的开书请求（"时间<TAB>路径<TAB>来由"）。先改名认领——接管程序等不到会自己撤回请求改走原生，改名成功才算归这里。
  if [ -f $REQ ]; then
    if mv -f $REQ $REQ.taken 2>/dev/null; then
      IFS='	' read -r ts book why < $REQ.taken; rm -f $REQ.taken
      case "$why" in native|redirect|direct) ;; *) why=direct ;; esac
      if ko_visible; then :                                                # KOReader 已经在前台：不理
      elif want && [ -f "$book" ]; then
        echo "$(date "+%F %T") KOReader 模式：${book##*/} 直接用 KOReader 打开（$why）" >> $LOG
        open_in_ko "$book" "$why"
      elif [ -f "$book" ]; then                                            # 认领之后模式恰好变了：交还给原生阅读器
        lipc-set-prop com.lab126.appmgrd start "app://com.lab126.booklet.reader$book" 2>/dev/null
      fi
    fi
    continue
  fi
  # 每秒看一眼：有没有 K 按钮的记号；KOReader 模式下前台是不是原生阅读器
  # 步骤 616：顶栏 K 按钮留的记号——一秒内接手，以 root 身份去切换模式、画提示条
  if [ -f /tmp/claude-k-now ]; then
    rm -f /tmp/claude-k-now; sh $D/mode-toggle.sh >/dev/null 2>&1
    if [ -f /tmp/claude-ko-launching ]; then      # 切换时把正开着的书带进了 KOReader
      rm -f /tmp/claude-ko-launching
      if open_app_ok; then
        # 步骤 624：这本书是经接管程序交过来的——等它的开书请求出现（最多 5 秒），回到上面去处理；这期间不要走下面的"老办法"
        i=0; while [ $i -lt 25 ] && [ ! -f $REQ ]; do usleep 200000; i=$((i + 1)); done
      else
        ko_cycle
      fi
    fi
    continue
  fi
  if ! want; then nap; continue; fi
  if [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" != com.lab126.booklet.reader ]; then nap; continue; fi
  book=; n=0
  while [ $n -lt 6 ] && [ -z "$book" ]; do book=$(current_book); [ -n "$book" ] || sleep 1; n=$((n + 1)); done
  if [ -z "$book" ] || [ ! -f "$book" ]; then sleep 3; continue; fi      # 开的不是 AZW3（词典、剪贴、PDF…）：不管，等它离开阅读器
  want || continue
  [ -f $REQ ] && continue                                                # 已经有开书请求在路上了
  echo "$(date "+%F %T") KOReader 模式：原生打开了 ${book##*/}，换到 KOReader" >> $LOG
  if open_app_ok; then
    # 步骤 624：老办法也经接管程序转一道（前台换成一个没有画面的应用，KOReader 才能安全地画在上面；也能用上后台的 KOReader）
    lipc-set-prop com.lab126.appmgrd start "app://com.claude.open$book?why=redirect" 2>/dev/null
    i=0; while [ $i -lt 25 ] && [ ! -f $REQ ]; do usleep 200000; i=$((i + 1)); done
    [ -f $REQ ] || sleep 3
    continue
  fi
  ( setsid sh $D/ko-launch.sh "$book" redirect >/dev/null 2>&1 < /dev/null & )
  ko_cycle || give_up
done
