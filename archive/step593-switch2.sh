#!/bin/bash
# 步骤 593（第二版，按独立审查的意见重写）：把 Kindle 上的《撒哈拉的故事》从旧版换成典藏版，划线 / 读到哪迁过去。
# 由 kindle-when-online 调用（KINDLE_IP 已设好）。前提：典藏版已经放行，Kindle 这一轮同步会把它当成一本"新书"拉下来
#（文件名和旧版不同：旧版 "Sa Ha La De Gu Shi - San Mao.azw3"，典藏版 "撒哈拉的故事 - 三毛.azw3"）。
#
# 做法（每一步失败都停下，停下时 Kindle 上要么什么都没变，要么只是多了点东西，不会少东西）：
#   1. 等这一轮同步跑完、书合上（查不到前台是谁 = 当作书开着，不动）
#   2. 核对：旧书是我算过位置的那一份；典藏版已经在 Kindle 上、指纹对；典藏版还没有自己的记录文件（有 = 已经被打开过，不覆盖，停）
#   3. 取旧书现在的记录文件 → 现算新位置。记录文件不是这本旧书的（比如已经迁过）、或者结果和审过的不一样（多出"找不到"的、读到的位置对不上）→ 停
#   4. 新记录文件传到典藏版的 .sdr 里（先用临时名字，核对指纹）→ 再确认书合着、旧记录文件这期间没变 → 改成正式名字（典藏版从没打开过，所以这里没有东西可覆盖）
#   5. 核对新记录文件的指纹 → 把旧书和它的 .sdr 整个挪到 /mnt/us/claude/backup-step593/（挪，不是删；那里已经有同名的就停）
#   6. NAS 这边：同步文件夹里旧版那份撤掉（书库里书号 6 还在）；划线档案登记迁移
# 可以重复跑：做过的步骤靠 Kindle 上的标记文件跳过（sidecar-installed / done），不会把迁好的再迁一遍（remap 自己也会拒绝）。
# 退出码：0 = 全部做完；3 = 书一直开着；其它 = 中途停下（看输出）。
# （K / W / T / FEEDBOOKS / DRY / WAITN / SHOTS 可以从环境里换掉：只给离线演练用）
K=${K:-~/nas-admin/bin/kindle-ssh}
W=${W:-~/nas-admin/agent/work/tmp/sanmao/kindle}; T=${T:-~/nas-admin/agent/work/homelab/nas/kindle/tools}
FEEDBOOKS=${FEEDBOOKS:-~/Books/Kindle同步}
# 步骤 599 起可以换一组参数再用一次（见 step599-switch.sh）：ON / NN = 现在在 Kindle 上的那本 / 新来的那本的文件名（不带 .azw3）；
# BK = Kindle 上的备份目录；OLDCOPY = NAS 上"现在在 Kindle 上的那本"的拷贝；REMAP = 算新位置的程序（参数：旧书 新书 旧记录文件夹 输出文件夹）；
# GATE = 检查迁移报告的 python 程序（参数：report.json；退出码非 0 = 不放行）；NAS_SIDE = 换完之后 NAS 端要做的事（bash 脚本，参数：W）；DONE_MSG = 换完的提示
HASH=a0fa26966d378817f10781d54379e97d; DOCS=/mnt/us/documents/NAS; BK=${BK:-/mnt/us/claude/backup-step593}
ON=${ON:-Sa Ha La De Gu Shi - San Mao}; NN=${NN:-撒哈拉的故事 - 三毛}
OLDCOPY=${OLDCOPY:-$W/old.azw3}; REMAP=${REMAP:-python3 $T/remap_sidecar.py}; GATE=${GATE:-$T/../step593-gate.py}
DONE_MSG=${DONE_MSG:-《撒哈拉》已换成典藏版，划线迁好了，可以打开看}
OB="$DOCS/$ON.azw3"; OS="$DOCS/$ON.sdr"; NB="$DOCS/$NN.azw3"; NS="$DOCS/$NN.sdr"
TS=$(date +%Y%m%d-%H%M%S)
say() { echo "$(date '+%T') $*"; }
nap() { [ -n "$DRY" ] || sleep $1; }                        # 演练时不真的等
k() { timeout 120 $K "$@"; }
fp() { md5sum < "$1" | cut -c1-32; }
rfp() { k "md5sum < '$1' | cut -c1-32" 2>/dev/null | tr -cd 'a-f0-9'; }               # Kindle 上一个文件的指纹；读不到是空串
app() { k "lipc-get-prop com.lab126.appmgrd activeApp" 2>/dev/null | tr -d '\r\n '; }
closed() { [ "$1" = com.lab126.booklet.home ]; }                                          # 只有明确查到前台是主页才算"书合着"；别的、查不到的，一律当作不能动
OLD=$(fp "$OLDCOPY"); [ ${#OLD} = 32 ] && [ -s "$OLDCOPY" ] || { say "NAS 上找不到 Kindle 上现在那本的拷贝（$OLDCOPY），不做"; exit 2; }
[ -f "$FEEDBOOKS/$NN.azw3" ] || { say "同步文件夹里没有典藏版（还没放行？），不做"; exit 2; }
NEW=$(fp "$FEEDBOOKS/$NN.azw3"); cp -p "$FEEDBOOKS/$NN.azw3" $W/new-$TS.azw3 && [ "$(fp $W/new-$TS.azw3)" = "$NEW" ] || { say "拷不出典藏版"; exit 2; }

nas_side() {   # 第 6 步（可以单独重跑）
  [ -n "$DRY" ] && { say "（演练：跳过 NAS 端的撤旧版、登记迁移）"; return 0; }
  [ -n "$NAS_SIDE" ] && { bash "$NAS_SIDE" "$W"; return $?; }
  rm -f "$FEEDBOOKS/$ON.azw3"
  rep=$(ls -t $W/out-*/report.json 2>/dev/null | head -1); [ -n "$rep" ] || { say "找不到迁移报告，划线档案没登记"; return 20; }
  python3 ~/nas-admin/bin/kindle_clippings.py > /dev/null 2>&1          # 先把这次同步传上来的剪贴收进档案
  python3 ~/nas-admin/bin/kindle_clippings.py --move "$rep" 撒哈拉的故事; rc=$?
  [ $rc = 0 ] || { say "划线档案登记迁移没成（退出码 $rc）——Kindle 上已经换好，这一步要人看"; return 21; }
  say "划线档案已登记迁移"; return 0
}

# ---- 以前已经全部做完了？ ----
if [ "$(k "[ -f $BK/done ] && echo yes" 2>/dev/null | tr -d '\r\n ')" = yes ]; then say "Kindle 上以前已经换好了，只补 NAS 端"; nas_side; exit $?; fi

# ---- 1) 等同步跑完、书合上（最多 WAITN × 15 秒）----
ready=0
for i in $(seq 1 ${WAITN:-100}); do
  a=$(app); n=$(k "ps | grep -c '[s]ync\.sh'" 2>/dev/null | tr -cd '0-9')
  if closed "$a" && [ "$n" = 0 ]; then ready=1; break; fi
  say "前台 ${a:-查不到}，正在跑的同步 ${n:-查不到}：等书合上、同步跑完"
  [ -n "$a" ] && [ $((i % 8)) = 1 ] && k "sh /mnt/us/claude/toast.sh show '请回到主页，我来把《撒哈拉》换成典藏版'" >/dev/null 2>&1
  nap 15
done
k "sh /mnt/us/claude/toast.sh hide" >/dev/null 2>&1
[ $ready = 1 ] || { say "书一直开着（或查不到状态、同步没跑完），这次不换"; exit 3; }

# ---- 2) 核对两本书 ----
cur=$(rfp "$OB"); [ "$cur" = "$OLD" ] || { say "Kindle 上的旧版不是我算过位置的那一份（指纹 ${cur:-读不到}），不动"; exit 4; }
got=$(rfp "$NB")
if [ "$got" != "$NEW" ]; then
  say "典藏版还没到 Kindle（指纹 ${got:-没有这个文件}）：再同步一次"; timeout 900 $K "sh /mnt/us/claude/sync.sh >/dev/null 2>&1"; got=$(rfp "$NB")
  [ "$got" = "$NEW" ] || { say "典藏版还是没到（${got:-没有}），不动"; exit 4; }
fi
installed=$(k "[ -f $BK/sidecar-installed ] && echo yes" 2>/dev/null | tr -d '\r\n ')
if [ "$installed" != yes ]; then
  has=$(k "ls '$NS' 2>/dev/null | grep -c 'azw3[rf]\$'" 2>/dev/null | tr -cd '0-9'); [ -n "$has" ] || { say "查不到典藏版的记录文件夹状态，不动"; exit 4; }
  [ "$has" = 0 ] || { say "典藏版已经有自己的记录文件了（被打开过？），不覆盖。什么都没换，要人看"; exit 11; }

  # ---- 3) 取旧书的记录文件，现算新位置 ----
  mkdir -p $W/cur-$TS $W/out-$TS || exit 5
  for e in azw3r azw3f; do
    k "cat '$OS/$ON$HASH.$e'" > "$W/cur-$TS/$ON$HASH.$e"; [ -s "$W/cur-$TS/$ON$HASH.$e" ] && [ "$(rfp "$OS/$ON$HASH.$e")" = "$(fp "$W/cur-$TS/$ON$HASH.$e")" ] || { say "取不到 $e，或取回来的和 Kindle 上的不一样"; exit 5; }
  done
  $REMAP "$OLDCOPY" $W/new-$TS.azw3 $W/cur-$TS $W/out-$TS || { say "迁移工具没成（退出码 $?），什么都没换"; exit 6; }
  # 闸：结果要和审过的一致——"找不到"的最多一条，而且必须是《妈妈的一封信》里那句；读到的位置必须对上
  python3 "$GATE" "$W/out-$TS/report.json" || { say "迁移结果和审过的不一样，什么都没换，要人看"; exit 6; }
  R1=$(fp "$W/cur-$TS/$ON$HASH.azw3r"); F1=$(fp "$W/cur-$TS/$ON$HASH.azw3f")
  RN=$(fp "$W/out-$TS/$ON$HASH.azw3r"); FN=$(fp "$W/out-$TS/$ON$HASH.azw3f")

  # ---- 4) 新记录文件传到典藏版的 .sdr 里（临时名字），核对，再改成正式名字 ----
  tmpclean() { k "rm -f '$NS/$NN$HASH.azw3r.new593' '$NS/$NN$HASH.azw3f.new593'; rmdir '$NS' 2>/dev/null; true"; }
  k "mkdir -p '$NS'" || { say "建不了典藏版的记录文件夹"; exit 8; }
  for e in azw3r azw3f; do
    timeout 120 $K "cat > '$NS/$NN$HASH.$e.new593'" < "$W/out-$TS/$ON$HASH.$e" && [ "$(rfp "$NS/$NN$HASH.$e.new593")" = "$(fp "$W/out-$TS/$ON$HASH.$e")" ] || { say "新的 $e 传上去指纹不对，撤掉临时文件，什么都没换"; tmpclean; exit 8; }
  done
  out=$(k "a=\$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)
[ \"\$a\" = com.lab126.booklet.home ] || { echo STOP-OPEN; exit 3; }
[ \"\$(md5sum < '$OS/$ON$HASH.azw3r' | cut -c1-32)\" = $R1 ] && [ \"\$(md5sum < '$OS/$ON$HASH.azw3f' | cut -c1-32)\" = $F1 ] || { echo STOP-CHANGED; exit 7; }
[ ! -e '$NS/$NN$HASH.azw3r' ] && [ ! -e '$NS/$NN$HASH.azw3f' ] || { echo STOP-EXISTS; exit 11; }
mkdir -p $BK || { echo STOP-BK; exit 9; }
mv '$NS/$NN$HASH.azw3r.new593' '$NS/$NN$HASH.azw3r' || { echo STOP-MV1; exit 12; }
mv '$NS/$NN$HASH.azw3f.new593' '$NS/$NN$HASH.azw3f' || { rm -f '$NS/$NN$HASH.azw3r'; echo STOP-MV2; exit 12; }
echo '$R1 $F1 $RN $FN' > $BK/sidecar-installed && sync && echo OK-SIDECAR"); rc=$?
  echo "$out" | grep -q '^OK-SIDECAR$' && [ $rc = 0 ] || { say "新记录文件没装上（$out，退出码 $rc；如果其实装上了，重跑会接着做）。旧书和旧记录没动"; tmpclean; [ $rc = 3 ] && exit 3; exit 12; }
else
  say "新记录文件上次已经装好，接着做后面的"
  set -- $(k "cat $BK/sidecar-installed" 2>/dev/null | tr -cd 'a-f0-9 '); R1=$1; F1=$2; RN=$3; FN=$4      # 上次装的时候记下的四个指纹
fi
# 复审（必须改）：四个指纹缺一个都不往下做（空串等于空串不算核对过）
for v in "$R1" "$F1" "$RN" "$FN"; do [ ${#v} = 32 ] || { say "上次迁移时记下的指纹读不全，旧书不挪，要人看"; exit 13; }; done

# ---- 5) 核对新记录文件，然后把旧书和它的记录文件夹挪进备份目录 ----
[ "$(rfp "$NS/$NN$HASH.azw3r")" = "$RN" ] && [ "$(rfp "$NS/$NN$HASH.azw3f")" = "$FN" ] || { say "典藏版的记录文件指纹和我算的不一样（被阅读器改了？），旧书先不挪，要人看"; exit 13; }
out=$(k "a=\$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)
[ \"\$a\" = com.lab126.booklet.home ] || { echo STOP-OPEN; exit 3; }
[ \"\$(md5sum < '$OS/$ON$HASH.azw3r' | cut -c1-32)\" = $R1 ] && [ \"\$(md5sum < '$OS/$ON$HASH.azw3f' | cut -c1-32)\" = $F1 ] || { echo STOP-CHANGED; exit 7; }
[ ! -e '$BK/$ON.azw3' ] && [ ! -e '$BK/$ON.sdr' ] || { echo STOP-BKEXISTS; exit 13; }
mv '$OS' '$BK/$ON.sdr' || { echo STOP-MVSDR; exit 14; }
mv '$OB' '$BK/$ON.azw3' || { mv '$BK/$ON.sdr' '$OS'; echo STOP-MVBOOK; exit 14; }
date '+%F %T' > $BK/done && sync
echo \"\$(date '+%F %T') 换书：$ON → $NN，划线和进度已迁；换下来的那本和它的记录在 $BK\" >> /mnt/us/claude/agent.log
lipc-set-prop com.lab126.scanner doFullScan 1 2>/dev/null       # 让书架重新扫一遍（和同步脚本删书后做的一样），免得留一个打不开的旧条目
echo OK-DONE"); rc=$?
if ! { echo "$out" | grep -q '^OK-DONE$' && [ $rc = 0 ]; }; then
  [ $rc = 7 ] && { say "新记录装好之后，旧版又被读过 / 划过（旧记录文件变了）。旧书不挪。要人看：撤掉典藏版的新记录和 $BK/sidecar-installed 后重迁"; exit 7; }
  say "旧书没挪走（$out，退出码 $rc）。典藏版和新记录已经在位，旧书还在书架上，要人看"; [ $rc = 3 ] && exit 3; exit 14
fi
say "Kindle 上换好了。现状："
k "ls -la '$NS/' '$NB' $BK/ 2>&1; ls '$DOCS' | grep -c 'Sa Ha La'"

# ---- 6) NAS 端 ----
nas_side; nrc=$?

# ---- 7) 告诉拿着 Kindle 的人；之后三分钟里如果他打开了书，截一张屏留作核对（只读屏幕，不点任何东西）----
k "sh /mnt/us/claude/toast.sh show '$DONE_MSG'" >/dev/null 2>&1
for i in $(seq 1 ${SHOTS:-18}); do
  nap 10
  if [ "$(app)" = com.lab126.booklet.reader ]; then
    nap 5; timeout 60 $K "cat /dev/fb0 | gzip -1" > $W/shot-after-$TS.gz && say "截了一张屏：$W/shot-after-$TS.gz（$(wc -c < $W/shot-after-$TS.gz) 字节）"; break
  fi
done
k "sh /mnt/us/claude/toast.sh hide" >/dev/null 2>&1
exit $nrc
