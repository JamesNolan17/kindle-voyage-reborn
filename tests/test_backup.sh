#!/bin/sh
# 充电时备份（步骤 583）的模拟测试：sh tests/test_backup.sh
# 做法同 test_sync_clip.sh：把脚本里的根目录换到临时目录，push.sh / sqlite3 / lipc-get-prop / fbink 换成替身，然后跑真的 backup.sh 和 draw.sh。
# 注意：这里用的是本机的 sh 和 GNU 工具，不是 Kindle 上的 BusyBox；BusyBox 的行为另外在真机上探测过（步骤 583 的证据）。
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fails=0
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
D=$W/root/mnt/us/claude
setup() {
  rm -rf "$W"/*; mkdir -p "$D/reading" "$D/clip-backup" "$W/root/mnt/us/documents/NAS/书 A.sdr" "$W/root/mnt/us/documents/旧书.sdr" "$W/root/mnt/us/koreader/settings" "$W/root/mnt/us/system/vocabulary" "$W/root/var/local" "$W/nas" "$W/bin"
  sed -e "s#^ROOT=/\$#ROOT=$W/root/#" -e "s#LOCK=/tmp/claude-backup.pid#LOCK=$W/lock.pid#" "$HERE/../device/core/backup.sh" > "$D/backup.sh"
  grep -q "^ROOT=$W/root/\$" "$D/backup.sh" && grep -q "LOCK=$W/lock.pid" "$D/backup.sh" || { echo "路径替换没生效"; exit 2; }
  printf '#!/bin/sh\n[ -f "%s/push-fails" ] && exit 1\ncp "$1" "%s/nas/$2" && echo "$3" >> "%s/nas/count"\n' "$W" "$W" "$W" > "$D/push.sh"
  # 替身：sqlite3 "库" ".backup 目标" = 拷一份（有 sqlite-fails 文件时什么都不做）；lipc-get-prop 回答"是否连着电脑当 U 盘"
  printf '#!/bin/sh\n[ -f "%s/sqlite-fails" ] && { echo "Error: database is locked" >&2; exit 1; }\ncp "$1" "${2#.backup }"\n' "$W" > "$W/bin/sqlite3"
  printf '#!/bin/sh\ncat "%s/drive-mode" 2>/dev/null || echo 0\n' "$W" > "$W/bin/lipc-get-prop"; chmod +x "$W/bin/"*
  echo "划线一" > "$W/root/mnt/us/documents/NAS/书 A.sdr/书 Aabc.azw3r"; echo "位置" > "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"
  echo "剪贴内容" > "$W/root/mnt/us/documents/My Clippings.txt"; echo "一本书的正文，不该进备份" > "$W/root/mnt/us/documents/NAS/书 A.azw3"
  echo "设置" > "$W/root/mnt/us/koreader/settings.reader.lua"; echo "统计库" > "$W/root/mnt/us/koreader/settings/statistics.sqlite3"; echo "手势" > "$W/root/mnt/us/koreader/settings/gestures.lua"
  echo "封面缓存，不该进备份" > "$W/root/mnt/us/koreader/settings/bookinfo_cache.sqlite3"; echo "程序，不该进备份" > "$W/root/mnt/us/koreader/reader.lua"
  echo "书架库" > "$W/root/var/local/cc.db"; echo "登记表" > "$W/root/var/local/appreg.db"; echo "生词本" > "$W/root/mnt/us/system/vocabulary/vocab.db"; echo "钩子" > "$W/root/mnt/us/emergency.sh"
  echo 1200 > "$D/reading/2026-11-27"; echo 4350 > "$D/charge-cv"; echo "老版本" > "$D/agent.sh.pre-step500"; echo "日志" > "$D/agent.log"; echo "仪表盘" > "$D/dash.txt"
  dd if=/dev/zero of="$D/big.bin" bs=1024 count=300 2>/dev/null
}
run() { PATH="$W/bin:$PATH" sh "$D/backup.sh" > "$W/out.txt" 2>&1; echo $?; }
uploads() { wc -l < "$W/nas/count" 2>/dev/null | tr -d ' ' || echo 0; }
members() { tar tzf "$W/nas/kindle-data.tgz" 2>/dev/null | sort; }      # 包里的路径是相对根目录的（mnt/us/…、不带开头的斜杠）
has() { members | grep -c -x -F "$1"; }
clean() { ls -d "$D/backup-tmp" "$W/lock.pid" 2>/dev/null | wc -l | tr -d ' '; }
nascheck() { python3 - "$HERE/../server/feed_server.py" "$W/nas/kindle-data.tgz" <<'PY'
import importlib.util, sys
sys.argv = [sys.argv[0], "/tmp", "/tmp", "127.0.0.1", "0"] + sys.argv[1:]
spec = importlib.util.spec_from_file_location("fs", sys.argv[5]); fs = importlib.util.module_from_spec(spec); spec.loader.exec_module(fs)
n, why = fs.check_backup(sys.argv[6]); print("%d %s" % (n, why))
PY
}

echo "场景 1：第一次备份 → 上传，记下成功时间和指纹；包里是该有的、没有不该有的；NAS 的核对函数认它"
setup; rc=$(run)
check "返回成功" "$rc" "0"; check "传了一次，给的时限是 150 秒" "$(cat "$W/nas/count")" "150"
check "记了成功时间" "$([ -s "$D/backup-last-ok" ] && echo 有)" "有"; check "记了指纹（32 位）" "$(wc -c < "$D/backup.sig" | tr -d ' ')" "33"
check "包能读通" "$(gzip -t "$W/nas/kindle-data.tgz" && echo 好)" "好"
check "有：书的记录文件（名字带空格）" "$(has "mnt/us/documents/NAS/书 A.sdr/书 Aabc.azw3r")" "1"
check "有：另一本的阅读位置" "$(has "mnt/us/documents/旧书.sdr/x.azw3f")" "1"
check "有：我的剪贴" "$(has "mnt/us/documents/My Clippings.txt")" "1"
check "有：KOReader 设置、手势" "$(has mnt/us/koreader/settings.reader.lua)$(has mnt/us/koreader/settings/gestures.lua)" "11"
check "有：五个数据库的快照（书架、登记表、生词本、KOReader 统计）" "$(has mnt/us/claude/backup-tmp/db/cc.db)$(has mnt/us/claude/backup-tmp/db/appreg.db)$(has mnt/us/claude/backup-tmp/db/vocab.db)$(has mnt/us/claude/backup-tmp/db/statistics.sqlite3)" "1111"
check "有：阅读时长、充电设置、开机钩子、清单" "$(has mnt/us/claude/reading/2026-11-27)$(has mnt/us/claude/charge-cv)$(has mnt/us/emergency.sh)$(has mnt/us/claude/backup-tmp/MANIFEST)" "1111"
check "没有：书本身、KOReader 程序、正在用的原始数据库、封面缓存、大文件、旧版本脚本、日志、仪表盘" "$(members | grep -c -E "书 A\.azw3$|koreader/reader\.lua$|settings/statistics\.sqlite3$|bookinfo_cache|big\.bin|pre-step|agent\.log|dash\.txt" | tr -d ' ')" "0"
check "包里没有目录项和重复项（每行一个文件）" "$(members | grep -c '/$' | tr -d ' ')|$(members | uniq -d | wc -l | tr -d ' ')" "0|0"
check "NAS 的核对函数：清单里的文件都在、指纹都对" "$(nascheck | cut -d' ' -f1)" "$(( $(members | wc -l) - 1 ))"
check "没留下临时目录和锁" "$(clean)" "0"
check "日志里有一句" "$(grep -c "备份好了" "$D/agent.log")" "1"

echo "场景 2：什么都没变再跑 → 不上传，只把成功时间往后挪（文件的修改时间变了、内容没变也不算变）"
echo 1 > "$D/backup-last-ok"; touch "$W/root/mnt/us/documents/旧书.sdr/x.azw3f" "$W/root/var/local/cc.db"; rc=$(run)
check "返回成功" "$rc" "0"; check "还是只传过一次" "$(uploads)" "1"; check "成功时间更新了" "$([ "$(cat "$D/backup-last-ok")" -gt 1000 ] && echo 是)" "是"
: > "$D/keep-wifi"; : > "$D/keep-by-hold"; echo x > "$D/thumbs.done"; echo x > "$D/agent.log.1"; rc=$(run); check "只多了几个不重要的标记文件（keep-wifi、keep-by-hold、thumbs.done、日志轮转）：不重传" "$(uploads)" "1"

echo "场景 3：多了一条划线 → 再传一次，包里是新内容"
echo "划线二" >> "$W/root/mnt/us/documents/NAS/书 A.sdr/书 Aabc.azw3r"; rc=$(run)
check "传了第二次" "$(uploads)" "2"
check "包里是新内容" "$(tar xzOf "$W/nas/kindle-data.tgz" "mnt/us/documents/NAS/书 A.sdr/书 Aabc.azw3r" | tail -1)" "划线二"
echo "书架库改了" >> "$W/root/var/local/cc.db"; rc=$(run); check "书架库内容变了：也会重传" "$(uploads)" "3"

echo "场景 4：传不到 NAS → 记失败、15 分钟后重试、不动上次成功的记录、不留锁"
okbefore=$(cat "$D/backup-last-ok"); sigbefore=$(cat "$D/backup.sig"); echo "划线三" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; : > "$W/push-fails"; rc=$(run)
now=$(date +%s)
check "返回失败" "$rc" "1"; check "记了失败时间" "$([ "$(cat "$D/backup-last-fail")" -ge $((now - 5)) ] && echo 是)" "是"
check "成功时间和指纹没动" "$(cat "$D/backup-last-ok")|$(cat "$D/backup.sig")" "$okbefore|$sigbefore"
t=$(cat "$D/backup-last-try"); check "下次尝试排在 15 分钟后（默认间隔 4 小时）" "$([ $((t + 14400 - now)) -ge 880 ] && [ $((t + 14400 - now)) -le 900 ] && echo 是)" "是"
check "不留锁和临时目录" "$(clean)" "0"
rm "$W/push-fails"; rc=$(run); check "网络好了再跑：补传成功" "$rc|$(uploads)" "0|4"

echo "场景 5：停用开关、并发、失效的锁、连着电脑"
: > "$D/no-backup"; echo "划线四" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; rc=$(run); check "有 no-backup：什么都不做" "$rc|$(uploads)" "0|4"; rm "$D/no-backup"
sleep 300 & alive=$!; echo $alive > "$W/lock.pid"; rc=$(run); check "另一个正在跑（锁里的进程活着）：让开，不传" "$rc|$(uploads)" "0|4"
check "别人的锁没被动" "$(cat "$W/lock.pid")" "$alive"
touch -d "40 minutes ago" "$W/lock.pid"; rc=$(run); check "锁已经 40 分钟（进程号多半早就是别的程序了）：不认，接手并传" "$rc|$(uploads)" "0|5"
kill $alive 2>/dev/null; echo "划线五" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; echo 99999999 > "$W/lock.pid"; rc=$(run); check "锁里的进程已经不在了（上次被重启打断）：接手并传" "$rc|$(uploads)" "0|6"
echo "划线六" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; echo 1 > "$W/drive-mode"; rc=$(run); check "正连着电脑当 U 盘：不动" "$rc|$(uploads)|$(clean)" "0|6|0"; rm "$W/drive-mode"

echo "场景 5b：任何一步出错都算失败，绝不把缺东西的包记成成功（审查意见 1）"
okbefore=$(cat "$D/backup-last-ok"); sigbefore=$(cat "$D/backup.sig")
printf '#!/bin/sh\n# 坏掉的 tar：漏掉所有 .sdr 里的文件，返回 1\ncase "$1" in cf) grep -v "\\.sdr/" "$4" > "%s/short"; /bin/tar cf "$2" -T "%s/short"; echo "tar: error exit delayed from previous errors" >&2; exit 1 ;; *) exec /bin/tar "$@" ;; esac\n' "$W" "$W" > "$W/bin/tar"; chmod +x "$W/bin/tar"
rc=$(run); check "tar 报错并漏了文件：失败，不上传" "$rc|$(uploads)" "1|6"
check "成功时间和指纹没动；日志写了原因" "$(cat "$D/backup-last-ok")|$(cat "$D/backup.sig")|$(grep -c "打包出错" "$D/agent.log")" "$okbefore|$sigbefore|1"
printf '#!/bin/sh\n# 更坏的 tar：漏文件但不吭声、返回 0\ncase "$1" in cf) grep -v "\\.sdr/" "$4" > "%s/short"; exec /bin/tar cf "$2" -T "%s/short" ;; *) exec /bin/tar "$@" ;; esac\n' "$W" "$W" > "$W/bin/tar"
rc=$(run); check "tar 悄悄漏了文件：数目对不上，失败，不上传" "$rc|$(uploads)|$(grep -c "包里有" "$D/agent.log")" "1|6|1"
rm "$W/bin/tar"
: > "$W/sqlite-fails"; rc=$(run); check "书架库的快照取不到：失败，不上传" "$rc|$(uploads)|$(grep -c "取不到 cc.db 的快照" "$D/agent.log")" "1|6|1"; rm "$W/sqlite-fails"
chmod 000 "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"
if [ "$(id -u)" != 0 ]; then rc=$(run); check "有个文件读不出来：失败，不上传" "$rc|$(uploads)" "1|6"; else echo "  跳过：以 root 运行，读不出来的情况测不了"; fi
chmod 644 "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"
mkdir -p "$W/root/mnt/us/documents/坏掉的目录/深处.sdr"; echo "划线" > "$W/root/mnt/us/documents/坏掉的目录/深处.sdr/a.azw3r"; chmod 000 "$W/root/mnt/us/documents/坏掉的目录"
if [ "$(id -u)" != 0 ]; then rc=$(run); check "书的目录有一块读不进去（里面还有记录文件）：失败，不上传（复审意见 A）" "$rc|$(uploads)|$(grep -c "列文件时出错" "$D/agent.log")" "1|6|1"; else echo "  跳过：以 root 运行"; fi
chmod 755 "$W/root/mnt/us/documents/坏掉的目录"; rm -rf "$W/root/mnt/us/documents/坏掉的目录"
printf '#!/bin/sh\n# 坏掉的 sqlite3：留下一个文件但返回 1\necho half > "${2#.backup }"; echo "Error: disk I/O error" >&2; exit 1\n' > "$W/bin/sqlite3"
rc=$(run); check "快照程序报错但留下了半截文件：失败，不上传" "$rc|$(uploads)" "1|6"
printf '#!/bin/sh\n[ -f "%s/sqlite-fails" ] && { echo "Error: database is locked" >&2; exit 1; }\ncp "$1" "${2#.backup }"\n' "$W" > "$W/bin/sqlite3"
echo "第三个库" > "$W/root/mnt/us/koreader/settings/newplugin.sqlite3"; rc=$(run); check "KOReader 以后多出来的数据库也会被快照进包" "$rc|$(has mnt/us/claude/backup-tmp/db/newplugin.sqlite3)|$(has mnt/us/claude/backup-tmp/db/bookinfo_cache.sqlite3)" "0|1|0"
rm "$W/root/mnt/us/koreader/settings/newplugin.sqlite3"; rm -f "$W/nas/count"; i=0; while [ $i -lt 6 ]; do echo 150 >> "$W/nas/count"; i=$((i+1)); done
dd if=/dev/urandom of="$D/clip-backup/huge" bs=1024 count=9000 2>/dev/null; rc=$(run); check "混进一个 9MB 的文件：超过上限，失败，不上传" "$rc|$(uploads)|$(grep -c "超过 8192 KB" "$D/agent.log")" "1|6|1"; rm "$D/clip-backup/huge"
check "这些失败之后都不留锁和临时目录" "$(clean)" "0"
rc=$(run); check "都恢复正常后：成功补传，NAS 核对通过" "$rc|$(uploads)|$(nascheck | cut -d' ' -f2)" "0|7|"

echo "场景 5c：状态文件被写坏也不出错（这台机器的 sh 遇到坏算式会整个退出）"
for junk in "12 34" "1.5" "08" "1764200000x" "" "abc" "99999999999999999999"; do
  printf '%s\n' "$junk" > "$D/backup-interval"; printf '%s\n' "$junk" > "$D/backup-last-ok"
  if [ "$junk" = 08 ]; then echo 099999998 > "$W/lock.pid"; else printf '%s\n' "$junk" > "$W/lock.pid"; fi      # "08" 读出来是 8 号进程，本机上它可能真的活着；换一个开头带 0、肯定不存在的进程号
  echo "改一下 $junk" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; before=$(uploads); rc=$(run)
  check "backup-interval / backup-last-ok / 锁文件里是「$junk」：照常备份" "$rc|$(( $(uploads) - before ))|$(grep -c -i "arithmetic\|syntax" "$W/out.txt")" "0|1|0"
done
rm -f "$D/backup-interval"
: > "$W/push-fails"; printf '08\n' > "$D/backup-interval"; echo "再改" >> "$W/root/mnt/us/documents/旧书.sdr/x.azw3f"; rc=$(run); rm "$W/push-fails" "$D/backup-interval"
check "间隔文件是「08」时失败的那条路也不出算式错误" "$rc|$(grep -c -i "arithmetic\|syntax" "$W/out.txt")|$(clean)" "1|0|0"

echo "场景 6：锁屏提醒的规则（draw.sh，fbink 换成只记参数的替身）"
drawsetup() {
  sed -e "s#^D=/mnt/us/claude\$#D=$D#" -e "s#^FB=.*#FB=$W/bin/fbink#" -e "s#/var/local/cc.db#$W/none.db#" -e "s#/mnt/us/koreader/settings/statistics.sqlite3#$W/none.sqlite3#" "$HERE/../device/core/draw.sh" > "$D/draw.sh"
  grep -q "^D=$D\$" "$D/draw.sh" && grep -q "^FB=$W/bin/fbink\$" "$D/draw.sh" || { echo "draw.sh 路径替换没生效"; exit 2; }
  printf '#!/bin/sh\nfor a in "$@"; do last=$a; done; echo "$last" >> "%s/fb.log"\n' "$W" > "$W/bin/fbink"; printf '#!/bin/sh\necho 0\n' > "$W/bin/sqlite3"; chmod +x "$W/bin/"*      # 真机上 sqlite3 总会输出一个数
  printf '@@quote\n一句话。\n@@src\n——《书》\n@@qsize\n\n' > "$D/dash.txt"; rm -f "$D/quotes.txt"
}
rem() { rm -f "$W/fb.log"; PATH="$W/bin:$PATH" sh "$D/draw.sh" nofetch >/dev/null 2>&1; grep -E "备份" "$W/fb.log" 2>/dev/null | sed 's/  ·  .*//'; }
drawsetup; now=$(date +%s)
echo $now > "$D/backup-last-ok"; rm -f "$D/backup-last-fail"; check "刚备份过：不提醒" "$(rem)" ""
check "锁屏其余内容照常画了（句子、出处、阅读时间）" "$(grep -c -E "一句话。|——《书》|今天" "$W/fb.log")" "3"
echo $((now - 6 * 86400)) > "$D/backup-last-ok"; check "6 天前备份过、没有失败：不提醒" "$(rem)" ""
echo $((now - 8 * 86400)) > "$D/backup-last-ok"; check "8 天没备份：提醒" "$(rem)" "已经 8 天没备份"
echo 3 > "$D/backup-remind-days"; echo $((now - 4 * 86400)) > "$D/backup-last-ok"; check "天数改成 3，4 天没备份：提醒" "$(rem)" "已经 4 天没备份"; rm "$D/backup-remind-days"
echo $((now - 2 * 86400)) > "$D/backup-last-ok"; echo $((now - 3600)) > "$D/backup-last-fail"; check "2 天前成功、一小时前试了没成：提醒" "$(rem)" "已经 2 天没备份"
echo $((now - 7200)) > "$D/backup-last-ok"; echo $((now - 3600)) > "$D/backup-last-fail"; check "两小时前成功、一小时前失败（不到 1 天）：不提醒" "$(rem)" ""
echo $((now - 2 * 86400)) > "$D/backup-last-fail"; echo $((now - 86400 - 60)) > "$D/backup-last-ok"; check "失败在前、之后成功过：不提醒" "$(rem)" ""
rm -f "$D/backup-last-ok" "$D/backup-last-fail"; check "从没备份过：提醒" "$(rem)" "还没有备份过"
: > "$D/no-backup"; check "停用了备份：不提醒" "$(rem)" ""; rm "$D/no-backup"
mv "$D/backup.sh" "$D/backup.sh.off"; check "备份脚本不在（没装）：不提醒" "$(rem)" ""; mv "$D/backup.sh.off" "$D/backup.sh"

for junk in "12 34" "17642x" "08" "1.5" "" "99999999999999999999"; do
  printf '%s\n' "$junk" > "$D/backup-last-ok"; printf '%s\n' "$junk" > "$D/backup-last-fail"; printf '%s\n' "$junk" > "$D/backup-remind-days"
  printf '%s\n' "$junk" > "$D/reading/$(date +%F)"; printf '%s\n' "$junk" > "$D/reading/$(date -d yesterday +%F)"
  rm -f "$W/fb.log"; PATH="$W/bin:$PATH" sh "$D/draw.sh" nofetch > "$W/draw.out" 2>&1; rc=$?
  check "三个状态文件里是「$junk」：锁屏照样画完（最后的整屏刷新也执行了）" "$rc|$(grep -c -i "arithmetic\|syntax" "$W/draw.out")|$(grep -c -x "GC16" "$W/fb.log")" "0|0|1"
done
rm -f "$D/backup-last-ok" "$D/backup-last-fail" "$D/backup-remind-days" "$D/reading/"*
printf '#!/bin/sh\n# 坏掉的 sqlite3：什么都不输出\nexit 0\n' > "$W/bin/sqlite3"; echo $(date +%s) > "$D/backup-last-ok"
rm -f "$W/fb.log"; PATH="$W/bin:$PATH" sh "$D/draw.sh" nofetch > "$W/draw.out" 2>&1; rc=$?
check "KOReader 统计库读不出数（sqlite3 什么都没输出）：锁屏照样画完" "$rc|$(grep -c -i "arithmetic\|syntax" "$W/draw.out")|$(grep -c -x "GC16" "$W/fb.log")" "0|0|1"
printf '#!/bin/sh\necho 0\n' > "$W/bin/sqlite3"

echo "场景 6b：锁屏出处后面的划线日期（步骤 597；quotes.txt 的第四栏）"
src() { printf "$1" > "$D/quotes.txt"; rm -f "$W/fb.log"; PATH="$W/bin:$PATH" sh "$D/draw.sh" nofetch >/dev/null 2>&1; grep "^——" "$W/fb.log"; }
check "有第四栏：出处后面带日期" "$(src '一句划线。\t书甲\t14\t2016.2.6\n')" "——《书甲》  2016.2.6"
check "老格式三栏：不写日期" "$(src '一句划线。\t书甲\t14\n')" "——《书甲》"
check "老格式两栏：不写日期" "$(src '一句划线。\t书甲\n')" "——《书甲》"
check "第四栏是空的：不写日期" "$(src '一句划线。\t书甲\t14\t\n')" "——《书甲》"
check "第四栏混进了别的字符：只留数字和点" "$(src '一句划线。\t书甲\t14\t2016.2.6$(x)`y`;rm\n')" "——《书甲》  2016.2.6"
check "画完整屏刷新照常执行" "$(grep -c -x GC16 "$W/fb.log")" "1"
rm -f "$D/quotes.txt"

echo "场景 7：小管家读数用的 num()（从 agent.sh 里原样取出来测）"
sed -n '/^num() {/p' "$HERE/../device/core/agent.sh" > "$W/num.sh"; [ -s "$W/num.sh" ] || { echo "agent.sh 里没找到 num()"; exit 2; }
t() { printf '%s' "$1" > "$D/numtest"; ( D=$D; . "$W/num.sh"; echo "$(( $(num numtest 7) + 1 ))" ) 2>&1; }
check "正常的数" "$(t 1764200000)" "1764200001"; check "开头带 0（08）" "$(t 08)" "9"; check "空文件用默认值" "$(t "")" "8"
check "两行" "$(t "12
34")" "8"; check "带字母" "$(t 17x)" "8"; check "小数" "$(t 1.5)" "8"; check "负号" "$(t -5)" "8"; check "全是 0" "$(t 000)" "8"
check "长得离谱的一串数字（会让算式溢出）" "$(t 99999999999999999999)" "8"; check "15 位以内的大数照常" "$(t 123456789012345)" "123456789012346"
check "文件不存在" "$(rm -f "$D/numtest"; ( D=$D; . "$W/num.sh"; echo "$(( $(num numtest 7) + 1 ))" ) 2>&1)" "8"

echo "场景 8：小管家主循环里的备份那一拍（backup_tick，从 agent.sh 里原样取出来，wifi_up / log 换成替身）"
sed -n '/^num() {/p; /^backup_tick() {/,/^}/p' "$HERE/../device/core/agent.sh" > "$W/tick.sh"; grep -q "^backup_tick() {" "$W/tick.sh" || { echo "agent.sh 里没找到 backup_tick()"; exit 2; }
tick() {   # tick 现在距插电多少秒  Wi-Fi(1/0)   → 打印 "是否起了备份|backup-last-try 距现在|是否记了失败"
  rm -f "$D/ran" "$D/backup-last-fail"; printf '#!/bin/sh\n: > %s/ran\n' "$D" > "$D/backup.sh"
  ( D=$D; now=1800000000; charge_since=$((now - $1)); wifi_up() { [ "$2" = 1 ]; }; log() { :; }; . "$W/tick.sh"; WIFI=$2; wifi_up() { [ "$WIFI" = 1 ]; }; backup_tick ) > "$W/tick.out" 2>&1
  sleep 0.2; lt=$(cat "$D/backup-last-try" 2>/dev/null); echo "$([ -f "$D/ran" ] && echo 起了 || echo 没起)|$([ -n "$lt" ] && echo $((1800000000 - lt)) || echo 无)|$([ -f "$D/backup-last-fail" ] && echo 记了失败 || echo 没记)|$(grep -c -i "arithmetic\|syntax\|illegal" "$W/tick.out")"
}
rm -f "$D/backup-last-try" "$D/backup-interval" "$D/no-backup"
check "插上电 60 秒、Wi-Fi 连着：还不动（先等 2 分钟）" "$(tick 60 1)" "没起|无|没记|0"
check "插上电 130 秒、Wi-Fi 连着：起一次备份，记下尝试时间" "$(tick 130 1)" "起了|0|没记|0"
check "30 秒后的下一拍：不重复起（间隔 4 小时）" "$(tick 160 1)" "没起|0|没记|0"
echo $((1800000000 - 14400)) > "$D/backup-last-try"; check "上次尝试是 4 小时前：再起一次" "$(tick 20000 1)" "起了|0|没记|0"
rm -f "$D/backup-last-try"; check "插电 5 分钟、Wi-Fi 没连上：先不算失败" "$(tick 300 0)" "没起|无|没记|0"
check "插电 10 分钟 Wi-Fi 还没连上：记一次失败，排在 15 分钟后重试" "$(tick 600 0)" "没起|13500|记了失败|0"
check "紧接着的下一拍：不重复记失败" "$(tick 630 0)" "没起|13500|没记|0"
for junk in "08" "12 34" "1.5" "abc" "99999999999999999999"; do
  printf '%s\n' "$junk" > "$D/backup-last-try"; printf '%s\n' "$junk" > "$D/backup-interval"
  check "backup-last-try / backup-interval 里是「$junk」：不出算式错误，照常起备份" "$(tick 130 1 | cut -d'|' -f1,4)" "起了|0"
done
rm -f "$D/backup-last-try" "$D/backup-interval"; : > "$D/no-backup"; check "停用了备份：不动" "$(tick 130 1)" "没起|无|没记|0"; rm "$D/no-backup"
( D=$D; now=1800000000; charge_since=$((now - 130)); wifi_up() { true; }; log() { :; }; . "$W/tick.sh"; rm -f "$D/backup.sh" "$D/ran"; backup_tick ); check "备份脚本没装：不动" "$([ -f "$D/backup-last-try" ] && echo 写了 || echo 没写)" "没写"

[ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
