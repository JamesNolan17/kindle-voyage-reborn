#!/bin/sh
# KOReader 留在后台（步骤 624）。以 root 运行，由看守 mode-watch.sh 调用。用法：ko-resident.sh hide | show <来由> <书> | kill [原因] | status | pid
# 为的是"退到主页再进来要快"：KOReader 退出时不结束进程，冻结（SIGSTOP）留在内存里，实测占 37–40 MB、不占 CPU；
# 再点书时解冻，省掉从头启动的那几秒。KOReader 那一侧的配合见 kindleui 插件的 kindleui_bg.lua。
#   hide  KOReader 留了"藏起来"的请求（/tmp/claude-ko-hide）之后调：冻结它，把它启动时停掉的系统服务和窗口管理器恢复，切回主页。
#         做的事和 KOReader 启动脚本退出时那一段一样（koreader.sh 末尾），只是不结束 KOReader。
#   show  把原生界面让出来（和 koreader.sh 开头那一段一样），留下开书请求 /tmp/claude-ko-show，解冻；等它回一句 /tmp/claude-ko-shown。
#         6 秒没回话：杀掉它，返回失败——调用方改成从头启动。
#   kill  彻底结束后台的 KOReader（超时、插上电源、出错时用）。它藏起来之前已经把设置和位置存过盘。
# 记号 /tmp/claude-ko-resident："藏起来的时刻<TAB>进程号<TAB>书的路径"——有它 = 现在有一个藏着的 KOReader。
# 总开关：/mnt/us/claude/ko-resident-on（没有就不藏，KOReader 照老办法真的退出）。藏多久自动回收：ko-resident-secs（秒，默认 1800）。
D=/mnt/us/claude; F=/tmp/claude-ko-resident; LOG=$D/agent.log
SERVICES="stored webreader kfxreader kfxview todo tmd rcm archive scanner otav3 otaupd"      # KOReader 启动脚本为省内存停掉的那几个系统服务
log() { echo "$(date '+%F %T') $*" >> $LOG; }
# KOReader 的主进程：名字是 reader.lua、父进程是它的启动脚本 koreader.sh 的那一个（另外两个同名的是它自己分出去收事件的小进程）
main_pid() {
  for p in $(pidof reader.lua 2>/dev/null); do
    pp=$(sed -n 's/^PPid:\t//p' /proc/$p/status 2>/dev/null)
    case "$(tr '\000' ' ' < /proc/$pp/cmdline 2>/dev/null)" in *"/var/tmp/koreader.sh"*) echo $p; return 0 ;; esac
  done
  return 1
}
hidden_pid() {      # 记号里的进程还在、而且确实是冻结着的 KOReader 主进程，才算数
  [ -f $F ] || return 1
  p=$(cut -f2 $F 2>/dev/null); case "$p" in ''|*[!0-9]*) return 1 ;; esac
  [ "$p" = "$(main_pid)" ] && grep -q '^State:.T' /proc/$p/status 2>/dev/null && echo $p
}
# 一个进程的直接子进程
kids() { for q in /proc/[0-9]*; do [ "$(sed -n 's/^PPid:\t//p' $q/status 2>/dev/null)" = "$1" ] && echo ${q#/proc/}; done; }
do_kill() {
  p=$(main_pid)
  if [ -n "$p" ]; then
    : > /tmp/claude-ko-resident-killed      # 告诉"等 KOReader 退出"的那个小看守：这是后台回收，别去动界面
    # 先结束它上面的启动脚本（koreader.sh、kpm 的 launch.sh、KOReader.sh）：不让它们在 KOReader 没了之后跑收尾（收尾里有一步"切回主页"）
    up=$(sed -n 's/^PPid:\t//p' /proc/$p/status); n=0
    while [ $n -lt 4 ] && [ -n "$up" ] && [ "$up" != 1 ]; do
      c=$( { tr '\000' ' ' < /proc/$up/cmdline; } 2>/dev/null ); [ -n "$c" ] || break          # 上一级可能刚好自己退了
      nx=$(sed -n 's/^PPid:\t//p' /proc/$up/status 2>/dev/null)
      case "$c" in *koreader.sh*|*"/koreader/launch.sh"*|*"KOReader.sh"*) kill -9 $up 2>/dev/null ;; *) break ;; esac
      up=$nx; n=$((n + 1))
    done
    # 再结束 KOReader 自己和它分出去的小进程（收事件的那两个，以及它们开的监听）
    all=$(pidof reader.lua 2>/dev/null); sub=; for q in $all; do for k in $(kids $q); do sub="$sub $k $(kids $k)"; done; done
    kill -9 $all $sub 2>/dev/null
  fi
  rm -f $F /tmp/claude-ko-hide /tmp/claude-ko-show /tmp/claude-ko-shown /var/tmp/koreader.sh /var/tmp/fbink /var/tmp/koreader-fb.dump
  iptables -D INPUT -i wlan0 -p udp --dport 8134 -j ACCEPT 2>/dev/null          # koreader.sh 启动时加的一条规则，它没机会自己删了
  log "后台的 KOReader 已结束（${1:-未说明}）"
}
case "${1:-status}" in
  pid) main_pid ;;
  hidden) hidden_pid > /dev/null ;;
  status)
    if p=$(hidden_pid); then echo "有一个藏着的 KOReader（进程 $p，占 $(awk '/VmRSS/ {print int($2/1024)}' /proc/$p/status) MB，已藏 $(( $(date +%s) - $(cut -f1 $F) )) 秒，书：$(cut -f3 $F)）"
    elif p=$(main_pid); then echo "KOReader 在前台（进程 $p）"; else echo "KOReader 没在跑"; fi ;;
  hide)
    IFS='	' read -r ts book < /tmp/claude-ko-hide 2>/dev/null; rm -f /tmp/claude-ko-hide
    p=$(main_pid) || { log "要藏 KOReader，但没找到它的主进程"; exit 1; }
    kill -STOP $p || exit 1
    printf '%s\t%s\t%s\n' "$(date +%s)" "$p" "$book" > $F
    killall -CONT awesome 2>/dev/null; killall -CONT volumd 2>/dev/null
    lipc-set-prop com.lab126.pillow disableEnablePillow enable
    sh $D/night.sh sync > /dev/null 2>&1          # 在 KOReader 里点过月亮的话，原生界面回来时就按新的显示方式（其余的由随后的 ko-after.sh 调 state-sync.sh 摆好）
    lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home
    for job in $SERVICES; do start $job > /dev/null 2>&1; done          # 原生阅读器要用其中的 webreader：等它们起来再返回
    log "KOReader 藏到后台（进程 $p，占 $(awk '/VmRSS/ {print int($2/1024)}' /proc/$p/status) MB）" ;;
  show)
    why=$2; book=$3
    p=$(hidden_pid) || { [ -f $F ] && do_kill "记号在但进程不对"; exit 1; }
    [ -f "$book" ] || exit 1
    rm -f /tmp/claude-ko-shown
    lipc-set-prop com.lab126.pillow disableEnablePillow disable
    killall -STOP awesome 2>/dev/null; killall -STOP volumd 2>/dev/null
    printf '%s\t%s\t%s\n' "$(date +%s)" "$why" "$book" > /tmp/claude-ko-show.tmp && mv -f /tmp/claude-ko-show.tmp /tmp/claude-ko-show
    rm -f $F; kill -CONT $p
    i=0; while [ $i -lt 30 ] && [ ! -f /tmp/claude-ko-shown ]; do usleep 200000; i=$((i + 1)); done
    if [ -f /tmp/claude-ko-shown ]; then
      rm -f /tmp/claude-ko-shown; log "KOReader 从后台回来：${book##*/}（$why，等了 $((i * 2)) 个 0.1 秒）"
      ( for job in $SERVICES; do stop $job > /dev/null 2>&1; done ) > /dev/null 2>&1 &          # 和从头启动时一样把那几个服务停掉省内存；不等它
      exit 0
    fi
    # 没回话：恢复原生界面，杀掉，让调用方从头启动
    killall -CONT awesome 2>/dev/null; killall -CONT volumd 2>/dev/null; lipc-set-prop com.lab126.pillow disableEnablePillow enable
    do_kill "解冻后 6 秒没回话"; exit 1 ;;
  kill) do_kill "$2" ;;
  *) echo "用法：ko-resident.sh hide | show <来由> <书> | kill [原因] | status"; exit 2 ;;
esac
