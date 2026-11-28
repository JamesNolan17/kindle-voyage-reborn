#!/bin/sh
# 顶栏按钮换装（步骤 577）：goodreads → 同步，商店 → KOReader。用法：ui-buttons.sh apply | reapply | undo | status
# 做法：改好的四个程序包（kaf.jar / kaf-zh.jar / searchbar-assets.jar，步骤 587 起加上 Reader-utils.jar——在书里点这两个按钮走的是它；
#       都在 /mnt/us/claude/ui/）拷进内存盘，绑定挂载盖住系统里的原包，
#       界面框架重新启动时读到的就是它们。系统分区一个字节不改。
# 顺序（11-27 第一次 reapply 学到的：界面框架开着这些包的时候卸不掉）：先停界面框架 → 卸旧的 / 盖新的 → 再启动界面框架。
# 后路：① 启动后 200 秒内主页和顶栏没起来 → 自动停框架、卸掉、再启动，回到原样
#       ② ui-buttons.sh undo   ③ 重启 Kindle（挂载消失）   ④ 放一个 /mnt/us/claude/no-ui-buttons 文件：开机不再自动换
D=/mnt/us/claude; L=/opt/amazon/ebook/lib; U=$D/ui; T=/tmp/claude-ui-jars; FILES="kaf.jar kaf-zh.jar searchbar-assets.jar Reader-utils.jar"
OLDFILES="kafui.jar kafui-zh.jar"                                             # 试过又不用了的：卸载时也要卸
log() { echo "$(date '+%F %T') $*" >> $D/agent.log; echo "$*"; }
mounted() { grep -q " $L/kaf.jar[ \\]" /proc/mounts; }                       # 挂载源被删掉后这里会显示成 "kaf.jar\040(deleted)"，也算
ui_ok() { [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.home ] && DISPLAY=:0 xwininfo -root -tree 2>/dev/null | grep -q 'N:searchBar_.*IsViewable'; }
fw_stop() { stop framework >/dev/null 2>&1; sleep 3; killall -KILL cvm 2>/dev/null; sleep 1; }
fw_start() {
  start framework >/dev/null 2>&1
  sleep 20; i=0
  while [ $i -lt 36 ]; do ui_ok && return 0; sleep 5; i=$((i+1)); done
  return 1
}
umount_all() {
  for f in $FILES $OLDFILES; do
    n=0; while grep -q " $L/$f[ \\]" /proc/mounts && [ $n -lt 5 ]; do umount $L/$f 2>/dev/null || sleep 1; n=$((n+1)); done
  done
  ! grep -q " $L/kaf" /proc/mounts && ! grep -q " $L/searchbar-assets" /proc/mounts && ! grep -q " $L/Reader-utils" /proc/mounts      # kafui 也以 kaf 开头
}
# 两个按钮的目标是应用名 com.claude.sync / com.claude.koreader：在应用登记表里登记成"直接跑一条命令"的应用（只新增这两项，不动已有的；
# 改之前的登记表备份在 backup-step563/appreg.db.before-577）。幂等。
register() {
  DB=/var/local/appreg.db; [ -f $D/backup-step563/appreg.db.before-577 ] || cp $DB $D/backup-step563/appreg.db.before-577
  for a in sync koreader; do
    sqlite3 $DB "insert or ignore into handlerIds(handlerId) values('com.claude.$a');
      insert or replace into properties(handlerId,name,value) values('com.claude.$a','command','/bin/sh /mnt/us/claude/btn-$a.sh');
      insert or replace into properties(handlerId,name,value) values('com.claude.$a','unloadPolicy','unloadOnPause');
      insert or replace into associations(handlerId,interface,contentId,defaultAssoc) values('com.claude.$a','application','none','false');" || return 1
  done
  # 只数这两个按钮自己的登记。步骤 641 的重启测试发现：原来写的是"com.claude.% 正好 2 个"，步骤 622 加了第三个应用（点书直开的
  # com.claude.open）之后这里永远不成立，开机自动换装就悄悄不做了（运行中用 reapply 换的不经过开机这条路，所以一直没暴露）。
  [ "$(sqlite3 $DB "select count(*) from properties where handlerId in ('com.claude.sync','com.claude.koreader') and name='command'")" = 2 ]
}
agent_restart() { old=$(cat /tmp/claude-agent.pid 2>/dev/null); ( setsid sh -c "[ -n '$old' ] && kill -- -$old; sleep 1; exec sh /mnt/us/claude/agent.sh" >/dev/null 2>&1 & ); }
back_to_stock() { fw_stop; umount_all; rm -rf $T; fw_start; }
case "${1:-status}" in
  apply|reapply)
    [ -f $D/no-ui-buttons ] && { echo "有 no-ui-buttons 文件，不做"; exit 0; }
    if mounted && grep -q " $L/Reader-utils.jar[ \\]" /proc/mounts && [ "$1" != reapply ]; then echo "已经换着了"; exit 0; fi      # 四个包都盖着才算（只盖了老的三个 = 还没升级到步骤 587）
    [ -f $D/btn-sync.sh ] && [ -f $D/btn-koreader.sh ] || { echo "缺 btn-sync.sh / btn-koreader.sh，不做"; exit 1; }
    register || { echo "应用登记表里登记不上，不做"; exit 1; }
    for f in $FILES; do
      [ -s $U/$f ] || { echo "缺 $U/$f"; exit 1; }
      [ "$(md5sum < $U/$f | cut -c1-32)" = "$(grep " $f\$" $U/new.md5 | cut -c1-32)" ] || { echo "$U/$f 的指纹不对，不做"; exit 1; }
    done
    fw_stop
    umount_all || { fw_start; log "旧的顶栏改动卸不掉，没换；界面已重新启动"; agent_restart; exit 1; }
    rm -rf $T
    for f in $FILES; do                                                      # 现在看到的是系统的原包：必须是制作改版时用的那一份
      [ "$(md5sum < $L/$f | cut -c1-32)" = "$(grep " $f\$" $U/orig.md5 | cut -c1-32)" ] || { fw_start; log "系统里的 $f 和制作改版时用的原包不一样，没换；界面已重新启动（原样）"; agent_restart; exit 1; }
    done
    mkdir -p $T && for f in $FILES; do cp $U/$f $T/ || { rm -rf $T; break; }; done; [ -d $T ] || { rm -rf $T; fw_start; log "内存盘放不下，没换；界面已重新启动（原样）"; agent_restart; exit 1; }
    for f in $FILES; do mount -o bind $T/$f $L/$f || { umount_all; rm -rf $T; fw_start; log "盖不上 $f，没换；界面已重新启动（原样）"; agent_restart; exit 1; }; done
    if fw_start; then log "顶栏按钮已换成 同步 / KOReader（只在内存里盖住，重启即还原）"; agent_restart
    else back_to_stock; log "换了顶栏按钮后界面没起来，已撤销并重新启动界面（现在是原样）"; agent_restart; exit 1; fi ;;
  undo)
    mounted || { echo "本来就没换"; exit 0; }
    back_to_stock; log "顶栏按钮已恢复原样"; agent_restart ;;
  status)
    if mounted; then echo "换着（同步 / KOReader）"; else echo "没换（官方原样）"; fi
    echo "界面：$(ui_ok && echo 正常 || echo 没就绪)；framework：$(initctl status framework 2>/dev/null)" ;;
esac
