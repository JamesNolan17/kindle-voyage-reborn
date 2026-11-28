#!/bin/sh
# 在屏幕最下面显示一条提示（步骤 543；546 重做了样子）：toast.sh show "一句话"   /   toast.sh hide   /   toast.sh keep "一句话" [秒数]
# 直接画在屏幕上，不经过系统界面，所以要自己负责擦掉：show 时先把那一条屏幕原样存起来，hide 时放回去。
# hide 时如果那一条已经被系统重画过了（你翻页了、换界面了），就不放回去，免得把旧画面盖上去。
# 样子（TOAST_STYLE，默认 light）：
#   light = 仿系统界面：白底、顶上一条细黑线、居中的黑字        dark = 黑底白字
FB=/var/local/kmc/bin/fbink; FD=/var/local/font/mnt/zh-Hans_font/fonts
FONT=$FD/STHeitiMedium.ttf; [ -f $FONT ] || FONT=$FD/STYuanMedium.ttf
W=1088; HH=84; Y0=$((1448 - HH)); RAW=/tmp/claude-toast.raw; DRAWN=/tmp/claude-toast.drawn
grab() { dd if=/dev/fb0 of=$1 bs=$W skip=$Y0 count=$HH 2>/dev/null; }
fill() { # fill 起始行 行数 black|white ：把这几行屏幕内存直接写成黑或白（只动这几行）
  if [ "$3" = black ]; then dd if=/dev/zero of=/dev/fb0 bs=$W seek=$1 count=$2 conv=notrunc 2>/dev/null
  else dd if=/dev/zero bs=$W count=$2 2>/dev/null | tr '\000' '\377' | dd of=/dev/fb0 bs=$W seek=$1 conv=notrunc 2>/dev/null; fi
}
case "$1" in
  show)
    [ -f $RAW ] || grab $RAW
    if [ "${TOAST_STYLE:-light}" = dark ]; then
      fill $Y0 $HH black
      $FB -q -b -o -m -M -t regular=$FONT,size=7,top=$Y0,bottom=0,left=30,right=30 "$2" >/dev/null 2>&1      # -o：按底色反色画字，黑底上就是白字
    else
      fill $Y0 $HH white; fill $Y0 2 black
      $FB -q -b -O -m -M -t regular=$FONT,size=7,top=$((Y0 + 2)),bottom=0,left=30,right=30 "$2" >/dev/null 2>&1   # -O：只画字，不画字的底色块
    fi
    $FB -q -s top=$Y0,left=0,width=1072,height=$HH >/dev/null 2>&1
    grab $DRAWN ;;
  hide)
    [ -f $RAW ] || exit 0
    grab /tmp/claude-toast.now
    if cmp -s /tmp/claude-toast.now $DRAWN; then
      dd if=$RAW of=/dev/fb0 bs=$W seek=$Y0 count=$HH conv=notrunc 2>/dev/null
      $FB -q -s top=$Y0,left=0,width=1072,height=$HH >/dev/null 2>&1
    fi
    rm -f $RAW $DRAWN /tmp/claude-toast.now ;;
  keep)
    # keep "一句话" [秒数=5]：显示这么多秒；期间被系统重画盖掉了就再画上（步骤 615：K 按钮的提示画出来两三秒就被主页重画盖掉，用户没看到）
    sh "$0" show "$2"; n=0; t=$(( ${3:-5} * 2 ))
    while [ $n -lt $t ]; do
      usleep 500000 2>/dev/null || sleep 1
      grab /tmp/claude-toast.now
      cmp -s /tmp/claude-toast.now $DRAWN || { rm -f $RAW; sh "$0" show "$2"; }      # 被盖掉了：底下那一条已经是新画面，重新存一份再画
      n=$((n + 1))
    done
    sh "$0" hide ;;
esac
