#!/bin/bash
# ⛔ 2026-11-27 独立审查：这个脚本还不能在真机上用（三处必须改，见 操作日志-证据/step593-sanmao-split/审查-划线迁移.md）。
#    改好并补上自动测试之前，下面这一行不许删。另外：书号 14 现在在 no-export.json 里，真要换时先拿出来。
[ -n "$DRY" ] || { echo "step593-switch.sh 还没改完审查指出的问题，拒绝在真机上运行"; exit 99; }
# 步骤 593：Kindle 上线后，把《撒哈拉的故事》从旧版换成典藏版，同时把划线 / 读到哪迁过去。
# 由 kindle-when-online 调用（KINDLE_IP 已设好）：  kindle-when-online -m 110 step593-switch.sh
# 做法：书和两个记录文件先各传一份到 Kindle 上的临时名字、核对指纹，然后在 Kindle 上一条命令里一起换——
#       不会出现"新书配旧划线"的中间状态。只在书合着的时候换（书开着时阅读器把划线放在内存里，合上会写回去）。
# 换之前：记录文件备份在 Kindle 的 /mnt/us/claude/backup-step593/，也留在 NAS 的 $W/cur/。旧书在书库里（书号 6）。
# 退出码：0 = 换好了（或以前已经换过）；3 = 书一直开着没换；其它 = 中途停下，什么都没换（见输出）。
# （K / W / T / LIBNEW / DRY 可以从环境里换掉：只给离线演练用）
K=${K:-~/nas-admin/bin/kindle-ssh}
W=${W:-~/nas-admin/agent/work/tmp/sanmao/kindle}; T=${T:-~/nas-admin/agent/work/homelab/nas/kindle/tools}
NAME="Sa Ha La De Gu Shi - San Mao"
B="/mnt/us/documents/NAS/$NAME.azw3"; S="/mnt/us/documents/NAS/$NAME.sdr"; P="${NAME}a0fa26966d378817f10781d54379e97d"
BK=/mnt/us/claude/backup-step593
say() { echo "$(date '+%T') $*"; }
k() { timeout 120 $K "$@"; }
fp() { md5sum < "$1" | cut -c1-32; }
OLD=$(fp $W/old.azw3); NEW=$(fp $W/new.azw3)
LIBNEW=${LIBNEW:-$(ls ~/Books/书库/San\ Mao/*"(14)"/*.azw3)}
[ "$(fp "$LIBNEW")" = "$NEW" ] || { say "书库里典藏版的文件和我算过位置的那份不一样了（书库又改过？），不做"; exit 2; }

# 1) 等这一轮同步跑完、书合上（最多 25 分钟）
ready=0
for i in $(seq 1 100); do
  st=$(k "lipc-get-prop com.lab126.appmgrd activeApp; ps | grep -c '[s]ync\.sh'" 2>/dev/null | tr '\n' ' ')
  app=${st%% *}; syncing=$(echo $st | cut -d' ' -f2)
  if [ -n "$app" ] && [ "$app" != com.lab126.booklet.reader ] && [ "$syncing" = 0 ]; then ready=1; break; fi
  say "前台 ${app:-连不上}，同步进行中 ${syncing:-?}：等书合上、同步跑完"
  [ "$app" = com.lab126.booklet.reader ] && [ $((i % 8)) = 1 ] && k "sh /mnt/us/claude/toast.sh show '请回到主页，我来把《撒哈拉》换成典藏版'" >/dev/null 2>&1
  sleep 15
done
k "sh /mnt/us/claude/toast.sh hide" >/dev/null 2>&1
[ $ready = 1 ] || { say "等了 25 分钟，书一直开着（或同步没跑完），这次不换"; exit 3; }

# 2) Kindle 上现在是哪一版
cur=$(k "md5sum < '$B' | cut -c1-32")
if [ "$cur" = "$NEW" ] && k "[ -f $BK/done ]"; then say "以前已经换过了，不重复做"; exit 0; fi
[ "$cur" = "$OLD" ] || { say "Kindle 上那本不是我以为的旧版（指纹 ${cur:-读不到}），不动"; exit 4; }

# 3) 取现在的记录文件，按新旧正文算出新位置
rm -rf $W/cur $W/out; mkdir -p $W/cur $W/out
for e in azw3r azw3f; do k "cat '$S/$P.$e'" > "$W/cur/$P.$e" || { say "取不到 $e"; exit 5; }; [ -s "$W/cur/$P.$e" ] || { say "$e 是空的"; exit 5; }; done
for e in azw3r azw3f; do [ "$(k "md5sum < '$S/$P.$e' | cut -c1-32")" = "$(fp "$W/cur/$P.$e")" ] || { say "取回来的 $e 和 Kindle 上的不一样"; exit 5; }; done
python3 $T/remap_sidecar.py $W/old.azw3 $W/new.azw3 $W/cur $W/out || { say "迁移工具没成（退出码 $?），什么都没换"; exit 6; }

# 4) 三个文件传到临时名字，逐个核对指纹
k "mkdir -p $BK; rm -f '$B.new593' '$S/$P.azw3r.new593' '$S/$P.azw3f.new593'"
put() { timeout 600 $K "cat > '$2'" < "$1" && [ "$(k "md5sum < '$2' | cut -c1-32")" = "$(fp "$1")" ]; }
put $W/new.azw3 "$B.new593" && put "$W/out/$P.azw3r" "$S/$P.azw3r.new593" && put "$W/out/$P.azw3f" "$S/$P.azw3f.new593" \
  || { say "传上去的文件指纹不对，撤掉临时文件，什么都没换"; k "rm -f '$B.new593' '$S/$P.azw3r.new593' '$S/$P.azw3f.new593'"; exit 8; }

# 5) 在 Kindle 上一起换（再确认一次书是合着的、记录文件这期间没变）
R1=$(fp "$W/cur/$P.azw3r"); F1=$(fp "$W/cur/$P.azw3f")
k "tmp() { rm -f '$B.new593' '$S/$P.azw3r.new593' '$S/$P.azw3f.new593'; }
[ \"\$(lipc-get-prop com.lab126.appmgrd activeApp)\" != com.lab126.booklet.reader ] || { echo 书又打开了，不换; tmp; exit 3; }
[ \"\$(md5sum < '$S/$P.azw3r' | cut -c1-32)\" = $R1 ] && [ \"\$(md5sum < '$S/$P.azw3f' | cut -c1-32)\" = $F1 ] || { echo 记录文件在这期间变了，不换; tmp; exit 7; }
cp -p '$S/$P.azw3r' '$S/$P.azw3f' $BK/ || { echo 备份没成，不换; tmp; exit 9; }
mv -f '$S/$P.azw3r.new593' '$S/$P.azw3r' && mv -f '$S/$P.azw3f.new593' '$S/$P.azw3f' && mv -f '$B.new593' '$B' && date '+%F %T' > $BK/done && sync && echo 换好了 && ls -la '$S/' '$B' $BK/
echo \"\$(date '+%F %T') 步骤 593：《撒哈拉的故事》换成典藏版，划线和进度已迁\" >> /mnt/us/claude/agent.log"
rc=$?; [ $rc = 0 ] || { say "Kindle 上没换成（退出码 $rc）"; exit $rc; }
say "Kindle 上已换好；核对："
k "md5sum < '$B' | cut -c1-32; md5sum < '$S/$P.azw3r' | cut -c1-32; md5sum < '$S/$P.azw3f' | cut -c1-32"; echo "应为：$NEW $(fp "$W/out/$P.azw3r") $(fp "$W/out/$P.azw3f")"

# 6) NAS 这边：放行典藏版（同步文件夹里的同名文件换成它），登记划线迁移
if [ -z "$DRY" ]; then
  python3 ~/nas-admin/bin/ebook_intake.py release 14; python3 ~/nas-admin/bin/ebook_intake.py exported 14 240; say "放行并导出：退出码 $?"
  python3 ~/nas-admin/bin/kindle_clippings.py                       # 先把这次同步传上来的剪贴收进档案
  python3 ~/nas-admin/bin/kindle_clippings.py --move $W/out/report.json 撒哈拉的故事; say "登记划线迁移：退出码 $?"
fi

# 7) 告诉拿着 Kindle 的人；之后三分钟里如果他打开了书，截一张屏留作核对（只读屏幕，不点任何东西）
k "sh /mnt/us/claude/toast.sh show '《撒哈拉》已换成典藏版，划线迁好了，可以打开看'" >/dev/null 2>&1
for i in $(seq 1 ${SHOTS:-18}); do
  sleep ${DRY:+0}${DRY:-10}
  if [ "$(k "lipc-get-prop com.lab126.appmgrd activeApp" 2>/dev/null)" = com.lab126.booklet.reader ]; then
    sleep 5; timeout 60 $K "cat /dev/fb0 | gzip -1" > $W/shot-after.gz && say "截了一张屏：$W/shot-after.gz（$(wc -c < $W/shot-after.gz) 字节）"; break
  fi
done
k "sh /mnt/us/claude/toast.sh hide" >/dev/null 2>&1
exit 0
