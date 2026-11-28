#!/bin/sh
# 步骤 563：给 Kindle 主页上几个条目登记自画封面。幂等，封面掉了就手动再跑一次：sh /mnt/us/claude/covers/apply.sh
# 做法：封面图放在 /mnt/us/claude/covers/，把书架数据库（/var/local/cc.db）里对应条目的 p_thumbnail 指过去；
# KOReader 的图标是 KOReader.sh.sdr/icon.png，直接换文件。最后碰一下剪贴文件，让主页重新读一遍。
# 字典（Entry:Item:ADC / HDC）是系统自己画的卡片，不认 p_thumbnail（步骤 563 试过，已撤回），所以这里不管它。
# 不动任何书的文件本身，也不用 reScanFile（那个会把封面重置成占位图）。
C=/mnt/us/claude/covers; D=/mnt/us/documents
[ -f $C/1q84-butterfly.jpg ] && [ -f $C/clippings.jpg ] && [ -f $C/koreader-icon.png ] || { echo "封面文件不全，不动"; exit 1; }
n=$(sqlite3 /var/local/cc.db "
update Entries set p_thumbnail='$C/1q84-butterfly.jpg' where p_cdeKey='11C0E0504918409FB851515968540B28' and p_cdeType='PDOC' and ifnull(p_thumbnail,'')<>'$C/1q84-butterfly.jpg'; select changes();
update Entries set p_thumbnail='$C/clippings.jpg' where p_location='$D/My Clippings.txt' and ifnull(p_thumbnail,'')<>'$C/clippings.jpg'; select changes();" | tr '\n' ' ')
echo "补登记的条目数（1Q84 / 剪贴）：$n"
# "Kindle 反馈"卡片：用户要求从主页去掉（步骤 563）。只改"是否在主页显示"这一个标志，原值是 1；想恢复就把 0 改回 1。
h=$(sqlite3 /var/local/cc.db "update Entries set p_isVisibleInHome=0 where p_type='Entry:Item:Feedback' and p_isVisibleInHome=1; select changes();")
[ "$h" = 1 ] && echo "Kindle 反馈卡片重新隐藏了（要切到别的页面再回主页才会消失）"
# KOReader：封面来自启动脚本 KOReader.sh 第 4 行内嵌的图标（"# Icon: data:image/png;base64,…"），每次启动 KOReader 都会用它重新生成 icon.png。
# 所以光换 icon.png 不持久（11-27 用户发现"封面又被改了"）：把第 4 行换成我们的图标，其余行一字不动；原脚本备份在 backup-step563/KOReader.sh.orig。
KS="$D/KOReader.sh"; IL=$C/koreader-icon-line.txt
if [ -f "$KS" ] && [ -s $IL ] && [ "$(sed -n 4p "$KS" | cut -c1-30)" = "# Icon: data:image/png;base64," ] && [ "$(sed -n 4p "$KS" | md5sum)" != "$(md5sum < $IL)" ]; then
  [ -f /mnt/us/claude/backup-step563/KOReader.sh.orig ] || cp "$KS" /mnt/us/claude/backup-step563/KOReader.sh.orig
  { sed -n 1,3p "$KS"; cat $IL; sed -n '5,$p' "$KS"; } > /mnt/us/claude/KOReader.sh.tmp
  # 自检：除第 4 行外逐字相同（原脚本最后一行没有换行符，拼出来的多一个结尾换行，不影响）；第 4 行是我们的图标
  if [ "$(sed -n '1,3p;5,$p' /mnt/us/claude/KOReader.sh.tmp | md5sum)" = "$(sed -n '1,3p;5,$p' "$KS" | md5sum)" ] && [ "$(sed -n 4p /mnt/us/claude/KOReader.sh.tmp | md5sum)" = "$(md5sum < $IL)" ] && [ "$(sed -n '$=' /mnt/us/claude/KOReader.sh.tmp)" = "$(sed -n '$=' "$KS")" ]; then
    mv -f /mnt/us/claude/KOReader.sh.tmp "$KS"; echo "KOReader 启动脚本里的图标已换成我们的"
  else rm -f /mnt/us/claude/KOReader.sh.tmp; echo "KOReader 启动脚本和预想的不一样，没动"; fi
fi
if [ -d "$D/KOReader.sh.sdr" ] && ! cmp -s $C/koreader-icon.png "$D/KOReader.sh.sdr/icon.png"; then cp $C/koreader-icon.png "$D/KOReader.sh.sdr/icon.png"; echo "KOReader 图标已换回"; fi
# KOReader 那张"书"（步骤 588，用户要求）：顶栏已经有 KOReader 按钮了，主页上这张卡片就不用占位置。
# 试过把书架数据库里的"在主页显示"标志改成 0：对"Kindle 反馈"管用，对普通条目不管用（卡片还在）。所以改成挪文件：
#   顶栏按钮确实生效时（改过的 kaf.jar 正盖着）→ 把启动脚本从书架目录挪到 /mnt/us/claude/launchers/，系统发现文件没了，卡片自己消失；
#                                                 顶栏按钮从新位置启动它（btn-koreader.sh；实测启动器不要求脚本在书架目录里）
#   按钮没生效（开机换装失败、被撤销、放了 no-ui-buttons）→ 挪回书架目录，卡片回来——那时它是进 KOReader 的唯一入口
#   每次开机时开机钩子（emergency.sh）也会先把它放回去，等按钮确认换上了这里再挪走：小管家起不来时卡片也在
# 想让卡片一直显示：放一个 /mnt/us/claude/show-koreader-card 文件。
L=/mnt/us/claude/launchers
if grep -q " /opt/amazon/ebook/lib/kaf.jar[ \\]" /proc/mounts && [ ! -f /mnt/us/claude/show-koreader-card ]; then
  if [ -f "$KS" ] && mkdir -p $L && mv -f "$KS" $L/KOReader.sh; then
    if [ -d "$D/KOReader.sh.sdr" ]; then rm -rf $L/KOReader.sh.sdr; mv "$D/KOReader.sh.sdr" $L/; fi
    echo "KOReader 卡片重新隐藏了（顶栏有它的按钮；启动脚本挪到了 $L）"
  fi
elif [ ! -f "$KS" ] && [ -f $L/KOReader.sh ] && mv -f $L/KOReader.sh "$KS"; then
  if [ -d $L/KOReader.sh.sdr ] && [ ! -d "$D/KOReader.sh.sdr" ]; then mv $L/KOReader.sh.sdr "$D/"; fi
  echo "KOReader 卡片放回主页了（顶栏按钮现在没生效）"
fi
# 步骤 589（用户要求）：主页上系统自带的两样也隐藏——"字典"卡片和《Kindle 用户指南》。
#   字典：两张集合卡片（"全部"视图里的 ADC、"已下载"视图里的 HDC）的"在主页显示"改成 0。字典文件不动，书里查词照常。
#   用户指南：本机那份文件挪到 /mnt/us/claude/attic/（不删）；它在"全部"视图里还有一张云端条目，同样把"在主页显示"改成 0。
#   （删条目不行：这台机器的 sqlite3 命令行缺 icu 排序组件，删这张表的行会报错；改这个标志可以。）
# 这些标志在系统启动界面、和亚马逊同步时可能被改回去，用户指南联网时也可能被重新下载——所以开机后、每次同步后都会跑一遍这里。
# 想留着：放 /mnt/us/claude/show-dictionary-card、show-user-guide 文件（放了会把它们恢复显示）。
changed=0; A=/mnt/us/claude/attic
num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
if [ ! -f /mnt/us/claude/show-dictionary-card ]; then
  k=$(sqlite3 /var/local/cc.db "update Entries set p_isVisibleInHome=0 where p_type in ('Entry:Item:ADC','Entry:Item:HDC') and p_isVisibleInHome=1; select changes();" 2>/dev/null)
  [ "$(num "$k")" -gt 0 ] && { echo "字典卡片重新隐藏了"; changed=1; }
else
  k=$(sqlite3 /var/local/cc.db "update Entries set p_isVisibleInHome=1 where p_type in ('Entry:Item:ADC','Entry:Item:HDC') and p_isVisibleInHome=0; select changes();" 2>/dev/null)
  [ "$(num "$k")" -gt 0 ] && { echo "字典卡片放回主页了"; changed=1; }
fi
if [ ! -f /mnt/us/claude/show-user-guide ]; then
  for g in "$D"/*_B010O0SM9G.azw3; do
    [ -f "$g" ] || continue
    if mkdir -p $A && mv -f "$g" $A/; then
      s="${g%.azw3}.sdr"; if [ -d "$s" ]; then rm -rf "$A/$(basename "$s")"; mv "$s" $A/; fi
      echo "《Kindle 用户指南》本机那份挪到存档目录了（重新隐藏）"; changed=1
    fi
  done
  k=$(sqlite3 /var/local/cc.db "update Entries set p_isVisibleInHome=0 where p_cdeKey='B010O0SM9G' and p_isArchived=1 and p_isVisibleInHome=1; select changes();" 2>/dev/null)
  [ "$(num "$k")" -gt 0 ] && { echo "《Kindle 用户指南》的云端条目重新隐藏了"; changed=1; }
else
  for g in $A/*_B010O0SM9G.azw3; do
    [ -f "$g" ] || continue
    if [ ! -f "$D/$(basename "$g")" ] && mv "$g" "$D/"; then
      s="${g%.azw3}.sdr"; if [ -d "$s" ] && [ ! -d "$D/$(basename "$s")" ]; then mv "$s" "$D/"; fi
      echo "《Kindle 用户指南》放回主页了"; changed=1
    fi
  done
fi
# 主页只在书架真的有增删时才重新查询（11-27 实测：光改数据库里的标志、切到别的页面再回来、碰一下剪贴文件都不够）。
# 有标志被改过，就放一个临时小文件进书架目录、等系统登记上、再删掉，触发一次真正的变更。主页上会闪过一张临时卡片约十秒。
if [ $changed = 1 ] || [ "$h" = 1 ]; then
  T="$D/zz-claude-refresh.txt"; echo x > "$T"; sleep 10; rm -f "$T"; sleep 6; rm -rf "$D/zz-claude-refresh.sdr"
  echo "已让主页重新查询"
fi
case "$n" in "0 0 ") ;; *) touch "$D/My Clippings.txt"; echo "已让主页刷新";; esac

# 步骤 612：阅读模式的看守（KOReader 模式下点书改用 KOReader 打开）。开了总开关就确保它在跑——这个脚本开机时、每次从 KOReader 退出后都会被调到，
# 所以重启之后看守会自己回来。已经在跑的话 mode-watch.sh 自己会退出。
# 步骤 622："点 AZW3 由谁来开"按当前模式摆好（没开阅读模式总开关时 = 出厂的样子）。看守启动时也会做一遍；这里是给"总开关不在、看守不启动"的情况兜底。
[ -f /mnt/us/claude/state-sync.sh ] && sh /mnt/us/claude/state-sync.sh
[ -f /mnt/us/claude/mode-toggle-on ] && [ -f /mnt/us/claude/mode-watch.sh ] && ( setsid sh /mnt/us/claude/mode-watch.sh >/dev/null 2>&1 < /dev/null & )
:   # 让脚本的返回值是 0（上面那行在总开关没开时返回 1）；不用 exit，万一有人用 . 引用这个脚本也不会把调用方带走
