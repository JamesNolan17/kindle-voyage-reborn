#!/bin/sh
# 把 Kindle 上"会变的个人数据"打成一个小包交给 NAS（步骤 583，用户要求：充电时自动备份）。由小管家在充电、Wi-Fi 连着时调用；也可以手动跑：sh /mnt/us/claude/backup.sh
# 包里有什么（一共一两 MB）：
#   · 每本书的记录文件夹（*.sdr：划线、笔记、读到哪）和"我的剪贴"
#   · 数据库的快照（用 sqlite 的在线备份取一致的一份，放在包里的 mnt/us/claude/backup-tmp/db/ 下）：
#     书架库 cc.db、应用登记表 appreg.db、生词本 vocab.db、KOReader 的阅读统计和生词
#   · KOReader 的设置、历史（不含能重新生成的封面缓存）
#   · 小管家自己的小状态文件（阅读时长、剪贴的历史备份、各种开关）和开机钩子
#   · 一份清单 MANIFEST（每个文件的指纹 + 路径）。NAS 收到后照着清单逐个核对，少一个、错一个都不收。
# 书本身、字体、程序不在里面：它们不变，在整机备份里（NAS ~/nas-admin/archive/kindle-voyage/userstore-*.tar）。
# 内容和上次成功备份完全一样时不上传，只把"上次备份成功"的时间往后挪。
# 结果记在：backup-last-ok（上次成功的时间，秒）、backup-last-fail（上次失败的时间）、backup.sig（上次成功那份的内容指纹）。锁屏的提醒看这几个文件（draw.sh）。
# 任何一步不对都算失败（宁可多报一次失败，也不把缺了东西的包记成成功）。停用：放一个 /mnt/us/claude/no-backup 文件。
ROOT=/
D=${ROOT}mnt/us/claude; W=$D/backup-tmp; LOG=$D/agent.log; LOCK=/tmp/claude-backup.pid
MAXKB=8192                    # 压缩后超过 8 MB 就不传（正常是一两 MB；超了说明混进了不该有的大文件，要人看）
log() { echo "$(date '+%F %T') $*" >> $LOG; }
num() { v=$(cat "$1" 2>/dev/null | sed 's/^0*//'); case "$v" in ''|*[!0-9]*|????????????????*) echo "$2" ;; *) echo "$v" ;; esac; }      # 读一个只该有数字的小文件；空的、坏的、长得离谱的都用默认值
now=$(date +%s); iv=$(num $D/backup-interval 14400)
fail() { echo $now > $D/backup-last-fail; echo $((now - iv + 900)) > $D/backup-last-try; log "备份没成：$1（15 分钟后再试）"; rm -rf $W; rm -f $LOCK; exit 1; }
[ -f $D/no-backup ] && exit 0
[ "$(lipc-get-prop com.lab126.volumd driveModeState 2>/dev/null)" = 1 ] && exit 0          # 正连着电脑当 U 盘：不碰用户分区
# 同一时间只跑一个：锁是 /tmp 里的进程号文件（重启即清空）；里面的进程还活着就让开
old=$(num $LOCK 0)
[ "$old" != 0 ] && kill -0 "$old" 2>/dev/null && [ -n "$(find $LOCK -mmin -30 2>/dev/null)" ] && exit 0      # 超过 30 分钟的锁不认（进程号可能已经是别的程序）
rm -f $LOCK
( set -C; echo $$ > $LOCK ) 2>/dev/null || exit 0                    # 两个同时起来的：只有一个能建成锁文件，另一个让开
rm -rf $W; mkdir -p $W/db || fail "建不了临时目录"
cd $ROOT || fail "进不了根目录"
# 数据库：取一致的快照（它们正被系统或 KOReader 用着，直接拷可能拷到写了一半的）。库在、快照却没取成 → 失败。
for db in var/local/cc.db var/local/appreg.db mnt/us/system/vocabulary/vocab.db mnt/us/koreader/settings/*.sqlite3; do
  [ -f $db ] || continue
  case $db in */bookinfo_cache*) continue ;; esac                    # KOReader 的封面缓存：能重新生成，不备份
  out=$W/db/$(basename $db)
  sqlite3 $db ".backup $out" 2>$W/sq.err; rc=$?
  { [ $rc = 0 ] && [ -s $out ]; } || fail "取不到 $(basename $db) 的快照（返回 $rc）：$(head -c 120 $W/sq.err)"
done
# 要备份的文件清单（只列文件，一行一个，相对根目录）
{
  find mnt/us/documents -type d -name '*.sdr' | while IFS= read -r d; do find "$d" -type f; done      # 出错不吞：读不全就算失败
  for p in mnt/us/koreader/settings mnt/us/claude/reading mnt/us/claude/clip-backup mnt/us/claude/launchers mnt/us/claude/backup-tmp/db; do
    [ -d "$p" ] && find "$p" -type f ! -name '*.sqlite3' ! -name '*.sqlite3-*' ! -name 'bookinfo_cache*'
  done
  find mnt/us/claude/backup-tmp/db -type f -name '*.sqlite3'
  for p in "mnt/us/documents/My Clippings.txt" mnt/us/koreader/settings.reader.lua mnt/us/koreader/history.lua mnt/us/koreader/defaults.custom.lua mnt/us/emergency.sh; do
    [ -f "$p" ] && echo "$p"
  done
  find mnt/us/claude -maxdepth 1 -type f -size -200k ! -name '*.pre-step*' ! -name '*.log' ! -name '*.log.*' ! -name '*.new' ! -name 'backup-last-*' ! -name 'backup.sig' ! -name 'last-sync' ! -name 'dash.txt' ! -name 'quotes.txt' ! -name 'keep-*' ! -name 'thumbs.done'
} 2>$W/find.err | sort -u > $W/list
[ -s $W/find.err ] && fail "列文件时出错：$(head -c 160 $W/find.err)"
n=$(wc -l < $W/list | tr -d ' ')
[ "$n" -ge 5 ] || fail "要备份的文件只有 $n 个，不对劲"
# 清单：每个文件的指纹 + 路径。它既是给 NAS 核对用的，也是"内容变没变"的依据。
while IFS= read -r f; do md5sum "$f"; done < $W/list > $W/MANIFEST 2>$W/md5.err
[ -s $W/md5.err ] && fail "读文件时出错：$(head -c 160 $W/md5.err)"
[ "$(wc -l < $W/MANIFEST | tr -d ' ')" = "$n" ] || fail "清单行数和文件数对不上"
fp=$(md5sum < $W/MANIFEST | cut -c1-32)
if [ "$fp" = "$(cat $D/backup.sig 2>/dev/null)" ] && [ "$(num $D/backup-last-ok 0)" != 0 ]; then
  echo $now > $D/backup-last-ok; log "备份：和上次一样，不用再传"; rm -rf $W; rm -f $LOCK; exit 0
fi
echo mnt/us/claude/backup-tmp/MANIFEST >> $W/list
tar cf $W/data.tar -T $W/list 2>$W/tar.err; rc=$?
{ [ $rc = 0 ] && [ ! -s $W/tar.err ]; } || fail "打包出错（返回 $rc）：$(head -c 160 $W/tar.err)"
gzip $W/data.tar 2>$W/gz.err && mv $W/data.tar.gz $W/kindle-data.tgz || fail "压缩出错：$(head -c 120 $W/gz.err)"
gzip -t $W/kindle-data.tgz 2>/dev/null || fail "压缩包自检不过"
got=$(tar tzf $W/kindle-data.tgz 2>/dev/null | wc -l | tr -d ' ')
[ "$got" = "$((n + 1))" ] || fail "包里有 $got 项，应该是 $((n + 1)) 项"
kb=$(( $(wc -c < $W/kindle-data.tgz) / 1024 ))
[ $kb -le $MAXKB ] || fail "备份包有 ${kb} KB，超过 ${MAXKB} KB 的上限（混进了大文件？要人看一下）"
sh $D/push.sh $W/kindle-data.tgz kindle-data.tgz 150 || fail "传不到 NAS，或 NAS 核对不过（${kb} KB）"
echo $now > $D/backup-last-ok; echo "$fp" > $D/backup.sig
log "备份好了：${kb} KB、$n 个文件交给了 NAS，NAS 已逐个核对"
rm -rf $W; rm -f $LOCK
exit 0
