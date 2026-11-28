#!/bin/sh
# "点 AZW3 时由谁来开"的切换（步骤 622）。以 root 运行。用法：open-assoc.sh sync | native | status | remove
#   sync    按当前阅读模式摆好：KOReader 模式（总开关 mode-toggle-on 在、reader-mode 是 koreader、没有 no-open-app）→ 交给接管程序 com.claude.open；
#           其余情况 → 原样交给原生阅读器。已经是对的就什么都不写。
#   native  无条件摆回原生阅读器（出厂的样子）
#   status  打印现在是谁
#   remove  摆回原生，并把接管程序的登记删干净
# 改的是系统的应用登记表 /var/local/appreg.db 里 AZW3（MT:application/x-mobi8-ebook）那一类的"默认打开方式"。应用管理器每次开书现查这张表，改了立刻生效，不用重启界面
#（步骤 622 真机上验证过）。只动 application 这一种用途的这一类内容；别的格式（azw、mobi、pdf、txt、kfx）和别的用途（详情页、下载）一律不碰。
# 接管程序本体装在 /var/local/claude/open-app.lua（从 /mnt/us/claude/open-app.lua 拷过去）：放系统分区，用户分区出什么事它都还在。
# 停用整个功能：放一个 /mnt/us/claude/no-open-app 文件，再跑 open-assoc.sh sync（之后 KOReader 模式回到老办法：原生先开、看守再换过去）。
D=/mnt/us/claude; DB=/var/local/appreg.db; H=com.claude.open; MT=MT:application/x-mobi8-ebook; RD=com.lab126.booklet.reader
SRC=$D/open-app.lua; APP=/var/local/claude/open-app.lua; CMD="/usr/bin/lua $APP"
log() { echo "$(date '+%F %T') $*" >> $D/agent.log; }
q() { sqlite3 $DB "$1" 2>/dev/null; }
who() { q "select handlerId from associations where interface='application' and contentId='$MT' and defaultAssoc='true'" | tr '\n' ' ' | sed 's/ $//'; }
registered() { [ "$(q "select value from properties where handlerId='$H' and name='command'")" = "$CMD" ] && [ "$(q "select count(*) from properties where handlerId='$H'")" = 10 ] && [ "$(q "select count(*) from handlerIds where handlerId='$H'")" = 1 ]; }
# 装好接管程序并登记。条件不齐（没有系统 Lua、没有消息库、源文件不在）就返回失败，什么都不改。
install() {
  [ -x /usr/bin/lua ] && [ -e /usr/lib/lua/liblipclua.so ] || return 1
  if [ -s $SRC ] && ! cmp -s $SRC $APP; then mkdir -p /var/local/claude && cp $SRC $APP.new && mv -f $APP.new $APP && chmod 644 $APP || return 1; fi
  [ -s $APP ] || return 1
  registered && return 0
  q "begin;
insert or ignore into handlerIds(handlerId) values('$H');
delete from properties where handlerId='$H';
insert into properties(handlerId,name,value) values
 ('$H','command','$CMD'),('$H','extend-start','Y'),('$H','unloadPolicy','unloadOnPause'),
 ('$H','maxGoTime','60'),('$H','maxPauseTime','60'),('$H','maxUnloadTime','60'),('$H','maxLoadTime','60'),
 ('$H','default-chrome-style','NH'),('$H','supportedOrientation','U'),('$H','searchbar-mode','transient');
insert or replace into associations(handlerId,interface,contentId,defaultAssoc) values('$H','application','none','false');
commit;"
  registered && log "接管程序 com.claude.open 已登记"
}
to_native() {
  [ "$(who)" = $RD ] && [ "$(q "select count(*) from associations where handlerId='$H' and contentId='$MT'")" = 0 ] && return 0
  q "begin;
insert or replace into associations(handlerId,interface,contentId,defaultAssoc) values('$RD','application','$MT','true');
delete from associations where handlerId='$H' and contentId='$MT';
commit;"
  [ "$(who)" = $RD ] && log "点 AZW3 → 原生阅读器（登记表已摆回原样）" || { log "登记表没改成：现在是 [$(who)]"; return 1; }
}
to_koreader() {
  install || { log "接管程序装不上，保持原生阅读器来开"; to_native; return 1; }
  [ "$(who)" = $H ] && return 0
  q "begin;
insert or replace into associations(handlerId,interface,contentId,defaultAssoc) values('$H','application','$MT','true');
insert or replace into associations(handlerId,interface,contentId,defaultAssoc) values('$RD','application','$MT','false');
commit;"
  [ "$(who)" = $H ] && log "点 AZW3 → 接管程序（直接进 KOReader）" || { log "登记表没改成：现在是 [$(who)]，摆回原生"; to_native; return 1; }
}
case "${1:-status}" in
  sync)
    if [ -f $D/mode-toggle-on ] && [ "$(cat $D/reader-mode 2>/dev/null)" = koreader ] && [ ! -f $D/no-open-app ]; then to_koreader; else to_native; fi ;;
  native) to_native ;;
  status) echo "点 AZW3 时由 [$(who)] 打开；接管程序$(registered && echo 已登记 || echo 没登记)；本体$([ -s $APP ] && echo 在 || echo 不在) $APP" ;;
  remove) to_native; q "begin; delete from associations where handlerId='$H'; delete from properties where handlerId='$H'; delete from handlerIds where handlerId='$H'; commit;"; rm -f $APP; log "接管程序的登记已删除" ;;
  *) echo "用法：open-assoc.sh sync | native | status | remove"; exit 2 ;;
esac
