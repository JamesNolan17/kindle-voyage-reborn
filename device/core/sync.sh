#!/bin/sh
# 把 NAS 上 ~/Books/Kindle同步 里的书拉进 Kindle 原生书库（/mnt/us/documents/NAS）（步骤 527）。
# 只增不删；拉过的记在 synced.txt 里，你在 Kindle 上删掉的书不会再被拉回来。
# 步骤 543 起顺带把划线文件传给 NAS。
D=/mnt/us/claude; NAS=http://192.168.1.2:8490; DST=/mnt/us/documents/NAS
# ---- 封面缩略图（步骤 541 / 544 / 546；步骤 570 改成函数）----
# 这些书在原生书库里默认只有占位图：把 NAS 准备好的缩略图写到 Kindle 登记的缩略图位置。
# 系统每次重新扫描一本书都会把缩略图换回 961 字节的占位图，所以每次都比对，不对就重写。
# 步骤 570：取到的缩略图在本机留一份（thumb-cache/），重写时先用本机这份——这样换书之后等系统扫描完再补封面，不用联网。
thumbs() {
  touch $D/thumbs.done; mkdir -p $D/thumb-cache
  [ -s $D/books.new ] || return 0
  [ -f $D/covers.new ] || : > $D/covers.new
  sqlite3 /var/local/cc.db "select p_location, p_thumbnail from Entries where p_location like '/mnt/us/documents/NAS/%' and p_thumbnail is not null" 2>/dev/null > /tmp/claude-thumbs.txt
  while IFS='|' read -r loc th; do
    [ -n "$th" ] || continue
    name=$(basename "$loc"); line=$(grep -F "|$name" $D/books.new | head -1)
    [ -n "$line" ] || continue
    key=$(echo "$line" | cut -d'|' -f1,2); enc=$(echo "$line" | cut -d'|' -f2)
    cv=$(grep -F "|$enc" $D/covers.new | head -1 | cut -d'|' -f1); [ -n "$cv" ] && key="$cv|$enc"
    # 本机留的那份：没有、或者 NAS 那边封面换了（指纹对不上），联网时就取一份新的
    cache="$D/thumb-cache/$enc.jpg"
    fresh() { [ -s "$cache" ] && { [ -z "$cv" ] || [ "$(md5sum < "$cache" | cut -c1-16)" = "$cv" ]; }; }
    if ! fresh && [ "${1:-}" != offline ]; then
      sh $D/fetch.sh "covers/$enc.jpg" /tmp/claude-th.jpg && [ "$(wc -c < /tmp/claude-th.jpg)" -gt 2000 ] && cp /tmp/claude-th.jpg "$cache"
    fi
    sz=$(wc -c < "$th" 2>/dev/null || echo 0)
    cur=$(md5sum < "$th" 2>/dev/null | cut -c1-16)
    if [ -s "$cache" ] && { [ "$sz" -lt 2000 ] || [ "$cur" != "$(md5sum < "$cache" | cut -c1-16)" ]; }; then
      cp "$cache" "$th" && { grep -qxF "$key" $D/thumbs.done || echo "$key" >> $D/thumbs.done; echo "$(date '+%F %T') 写了封面缩略图：$name" >> $D/agent.log; }
    fi
  done < /tmp/claude-thumbs.txt
}
[ "${1:-}" = thumbs ] && { thumbs offline; exit 0; }      # sync.sh thumbs = 只补封面，不联网（换书后等系统扫描完再跑一次）
# 步骤 601（用户要求，2026-11-27）：同一时间只跑一个同步。以前没有这一段：你点"同步"的那次和小管家"无线一开就替你同步"的那次会同时跑，
# 两边往同一个临时文件里下载，书会拉不成、甚至写坏（步骤 600）。锁是 /tmp 里的一个文件夹（重启即清空）；
# 已经有一个在跑：等它跑完就退出（这样调用的人看到的是那一次的结果），不另跑一遍；锁超过 20 分钟算上一个死了，接手。
LOCK=/tmp/claude-sync.lock
if ! mkdir $LOCK 2>/dev/null; then
  if [ -n "$(find $LOCK -maxdepth 0 -mmin +20 2>/dev/null)" ]; then
    rmdir $LOCK 2>/dev/null; mkdir $LOCK 2>/dev/null || exit 0
    echo "$(date '+%F %T') 同步：上一个同步的锁超过 20 分钟了，接手" >> $D/agent.log
  else
    echo "$(date '+%F %T') 同步：已经有一个在跑，等它跑完，这次不另跑" >> $D/agent.log
    w=0; while [ -d $LOCK ] && [ $w -lt 200 ]; do sleep 3; w=$((w+1)); done
    exit 0
  fi
fi
trap 'rmdir /tmp/claude-sync.lock 2>/dev/null' EXIT
trap 'exit 1' INT TERM HUP
# 结果写在 /tmp/claude-sync.result：fail = 没连上 NAS；否则是"新拉的书数 划线这次有没有上传(0/1)"，给"同步您的 Kindle"的提示条用
echo fail > /tmp/claude-sync.result
sh $D/fetch.sh books.txt $D/books.new || exit 0
mkdir -p $DST; touch $D/synced.txt; new=0; got=0; clip=0
while IFS='|' read size enc name; do
  [ -n "$size" ] && [ -n "$enc" ] || continue
  grep -qxF "$size|$enc" $D/synced.txt && continue
  # 步骤 570：这本书 Kindle 上已经有（NAS 那边出了新版），而现在正开着阅读器 → 先不换，免得把正在看的文件从底下抽走；下次不在看书时再换
  if [ -f "$DST/$name" ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.reader ]; then
    grep -qsxF "$size|$enc" /tmp/claude-deferred-books || { echo "$size|$enc" >> /tmp/claude-deferred-books; echo "$(date '+%F %T') 正在看书，新版先不换：$name" >> $D/agent.log; }
    continue
  fi
  if sh $D/fetch.sh "books/$enc" "$DST/.part" && [ "$(wc -c < "$DST/.part")" = "$size" ]; then
    mv "$DST/.part" "$DST/$name"; echo "$size|$enc" >> $D/synced.txt; new=$((new+1)); got=$((got+1))
    echo "$(date '+%F %T') 同步了一本：$name" >> $D/agent.log
  else
    rm -f "$DST/.part"; echo "$(date '+%F %T') 没拉成：$name" >> $D/agent.log
  fi
done < $D/books.new
# NAS 那边撤回的旧文件（书库里改了书名导致文件名变了，或那本书被删了）：这里也删掉，连同它的标注文件夹
if sh $D/fetch.sh removed.txt $D/removed.new 2>/dev/null; then
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    grep -qxF "$name" $D/removed.done 2>/dev/null && continue
    case "$name" in */*|..*) continue ;; esac
    if [ -f "$DST/$name" ]; then rm -f "$DST/$name"; rm -rf "$DST/${name%.*}.sdr"; new=$((new+1)); echo "$(date '+%F %T') 删掉了旧文件：$name" >> $D/agent.log; fi
    echo "$name" >> $D/removed.done
  done < $D/removed.new
fi
# 远程维护开关（步骤 545）：NAS 上的 hold.txt 是 1 = Claude 有活要连进来，让 Wi-Fi 保持在线（keep-wifi 两小时内有效，每次同步续一次）；
# 变回 0 就撤销由它放的标记。平时是 0，什么都不做。
if sh $D/fetch.sh hold.txt /tmp/claude-hold.txt 2>/dev/null; then
  if [ "$(head -c 1 /tmp/claude-hold.txt)" = 1 ]; then
    [ -f $D/keep-by-hold ] || echo "$(date '+%F %T') NAS 要求保持在线（hold）" >> $D/agent.log
    touch $D/keep-wifi $D/keep-by-hold
  elif [ -f $D/keep-by-hold ]; then
    rm -f $D/keep-wifi $D/keep-by-hold; echo "$(date '+%F %T') NAS 撤销了保持在线" >> $D/agent.log
  fi
fi
# 锁屏用的全部划线（步骤 547）：带下来放在本机，锁屏每小时自己换一句，不用联网
sh $D/fetch.sh quotes.txt $D/quotes.new 2>/dev/null && mv $D/quotes.new $D/quotes.txt
# 划线：把"我的剪贴"原文件交给 NAS 归档（步骤 543）。内容没变就不传。NAS 那边去重、按章节整理、生成网页。
C="/mnt/us/documents/My Clippings.txt"
if [ -s "$C" ]; then
  sig="$(wc -c < "$C" | tr -d ' ')-$(md5sum < "$C" | cut -c1-16)"
  if [ "$sig" != "$(cat $D/clip.sig 2>/dev/null)" ]; then
    if sh $D/push.sh "$C" clippings.txt; then echo "$sig" > $D/clip.sig; clip=1; echo "$(date '+%F %T') 划线已交给 NAS" >> $D/agent.log
    else echo "$(date '+%F %T') 划线没传成" >> $D/agent.log; fi
  fi
fi
# 步骤 564：NAS 把"我的剪贴"整理好（合并几分钟内反复重划的同一句、照书的原文把句子补全）后放回来。
# clippings-clean.sig 的内容是"整理时用的那份的指纹|整理后的指纹"。只有 Kindle 上这份和整理时用的那份一模一样
# （这期间没有新划线）才换；换之前留备份（$D/clip-backup，留最近 10 份）。原始记录在 NAS 的档案里永远留着。
if [ -s "$C" ]; then
  cur="$(wc -c < "$C" | tr -d ' ')-$(md5sum < "$C" | cut -c1-16)"; i=0
  while :; do
    from=""; to=""
    sh $D/fetch.sh clippings-clean.sig /tmp/claude-clean.sig 2>/dev/null && IFS='|' read -r from to < /tmp/claude-clean.sig
    [ "$from" = "$cur" ] && break
    [ $clip = 1 ] && [ $i -lt 6 ] || break            # 这次刚上传：NAS 整理要一两秒，等它一下；没上传就不等
    i=$((i+1)); sleep 2
  done
  if [ -n "$to" ] && [ "$from" = "$cur" ] && [ "$to" != "$cur" ] && sh $D/fetch.sh clippings-clean.txt /tmp/claude-clean.txt 2>/dev/null; then
    fp() { echo "$(wc -c < "$1" | tr -d ' ')-$(md5sum < "$1" | cut -c1-16)"; }
    mkdir -p $D/clip-backup; T=$D/clip.tmp; B="$D/clip-backup/My Clippings.$(date +%Y%m%d-%H%M%S).txt"
    # 顺序：新文件先拷到同一个分区的临时位置并核对 → 备份并核对 → 最后一刻再确认 Kindle 上那份没变 → 改名顶替（一瞬间）
    if grep -q "==========" /tmp/claude-clean.txt && cp /tmp/claude-clean.txt $T && [ "$(fp $T)" = "$to" ] \
       && cp "$C" "$B" && [ "$(fp "$B")" = "$cur" ] && [ "$(fp "$C")" = "$cur" ] && mv -f $T "$C"; then
      sync; echo "$to" > $D/clip.sig; echo "$(date '+%F %T') 剪贴已换成整理过的（$cur → $to），原来的留在 clip-backup" >> $D/agent.log
    else
      [ -f "$B" ] && [ "$(fp "$C")" = "$cur" ] && rm -f "$B"          # 没换成：这份备份和现在的文件一样，不留
      echo "$(date '+%F %T') 整理过的剪贴没换（核对没过）" >> $D/agent.log
    fi
    rm -f $T
    ls -t $D/clip-backup/* 2>/dev/null | tail -n +11 | while IFS= read -r f; do rm -f "$f"; done
  fi
  rm -f /tmp/claude-clean.sig /tmp/claude-clean.txt
fi
# 每张缩略图在 NAS 上的指纹（步骤 544）：NAS 那边封面换了，这里才知道要重新取。
# 步骤 587：这一行在步骤 570 把写缩略图改成函数时被我弄丢了，结果 11-27 换了《撒哈拉的故事》的封面，Kindle 一直用本机缓存的旧图。
# 取不到（没连上）就沿用上一份清单，不清空。
sh $D/fetch.sh covers.txt $D/covers.tmp 2>/dev/null && [ -s $D/covers.tmp ] && mv -f $D/covers.tmp $D/covers.new
thumbs
# 有新书：让原生书库重新扫描一遍
[ $new -gt 0 ] && lipc-set-prop com.lab126.scanner doFullScan 1 2>/dev/null
# 步骤 570：系统扫描新换的书时会把封面缩略图换回占位图——等它扫完，用本机留的那份再补一次（不联网）
[ $new -gt 0 ] && ( sleep 25; sh $D/sync.sh thumbs ) >/dev/null 2>&1 &
# 步骤 589：每次同步完补一遍主页上的自定义项（隐藏的卡片、封面登记）——和亚马逊同步可能把它们改回去。放后台，不拖慢同步。
( sh $D/covers/apply.sh >/dev/null 2>&1 & )
echo "$got $clip" > /tmp/claude-sync.result
exit 0
