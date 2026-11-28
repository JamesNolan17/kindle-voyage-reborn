#!/bin/sh
# Kindle 界面精简（步骤 573，用户要求去掉从来不用的按钮）。只在内存里盖文件，不改系统文件；重启 Kindle 一切还原。
#   ui-tweaks.sh apply     按 /mnt/us/claude/ui-hide 里列的按钮名（每行一个，比如 discovery = Goodreads、store = 商店）隐藏顶栏按钮
#   ui-tweaks.sh undo      撤销（卸掉盖上去的文件，重启界面进程）
#   ui-tweaks.sh status    看现在盖没盖
# 原理：顶栏是系统里的一张网页（search_bar.html）。在内存盘里放一份加了一行隐藏样式的副本，绑定挂载盖住原文件，
#       再让界面进程（pillow，系统自己会拉起）重启一次读到新文件。
# 后路：① undo ② 重启 Kindle（挂载消失）③ 放一个 /mnt/us/claude/no-ui-tweaks 文件，小管家开机时就不再做
D=/mnt/us/claude; SRC=/usr/share/webkit-1.0/pillow/search_bar.html; T=/tmp/claude-ui; OV=$T/search_bar.html
log() { echo "$(date '+%F %T') $*" >> $D/agent.log; }
mounted() { grep -q " $SRC " /proc/mounts; }
pillow_restart() {
  old=$(initctl status pillow 2>/dev/null | sed -n 's/.*process \([0-9]*\).*/\1/p')
  initctl restart pillow >/dev/null 2>&1 || return 1
  i=0; while [ $i -lt 20 ]; do
    new=$(initctl status pillow 2>/dev/null | sed -n 's/.*process \([0-9]*\).*/\1/p')
    [ -n "$new" ] && [ "$new" != "$old" ] && return 0
    sleep 1; i=$((i+1))
  done
  return 1
}
case "${1:-status}" in
  apply)
    [ -f $D/no-ui-tweaks ] && { echo "有 no-ui-tweaks 文件，不做"; exit 0; }
    ids=$(grep -E '^[a-zA-Z][a-zA-Z0-9_-]*$' $D/ui-hide 2>/dev/null | tr '\n' ' ')
    [ -n "$ids" ] || { echo "ui-hide 里没有要隐藏的按钮"; exit 0; }
    mounted && { echo "已经盖着了（先 undo 再 apply 才会按新名单重做）"; exit 0; }
    sel=$(for i in $ids; do printf '#%s,' "$i"; done | sed 's/,$//')
    mkdir -p $T || exit 1
    grep -q '</head>' $SRC || { echo "系统的顶栏文件和预想的不一样，不动"; exit 1; }
    sed "s|</head>|<style type=\"text/css\">$sel { display: none !important; }</style></head>|" $SRC > $OV || exit 1
    # 自检：只多了一行样式，别的一个字节不差
    [ "$(grep -c 'display: none !important' $OV)" = 1 ] && [ $(( $(wc -c < $OV) - $(wc -c < $SRC) )) -gt 40 ] && [ $(( $(wc -c < $OV) - $(wc -c < $SRC) )) -lt 400 ] || { echo "生成的副本不对，不动"; rm -f $OV; exit 1; }
    mount -o bind $OV $SRC || { echo "盖不上"; exit 1; }
    if pillow_restart; then log "顶栏按钮已隐藏：$ids（只在内存里盖住，重启即还原）"; echo "已隐藏：$ids"
    else umount $SRC; log "界面进程没重启成，已撤销顶栏的修改"; echo "界面进程没重启成，已撤销"; exit 1; fi ;;
  undo)
    mounted || { echo "本来就没盖"; exit 0; }
    umount $SRC && pillow_restart && { log "顶栏按钮的隐藏已撤销"; echo "已撤销"; } ;;
  status)
    if mounted; then echo "盖着：$(grep -o '<style[^<]*</style>' $SRC)"; else echo "没盖（官方原样）"; fi
    echo "界面进程：$(initctl status pillow 2>/dev/null)" ;;
esac
