#!/bin/bash
# step593-switch2.sh 的离线演练：一个假的 Kindle（本机目录 + 假的 lipc / toast / sync），真的旧书、典藏版和旧记录文件。
# 用法：bash test_switch2.sh 旧书.azw3 典藏版.azw3 旧记录文件夹      （三样东西在 /work/tmp/sanmao/kindle/ 下：old.azw3 new.azw3 sdr/*/）
HERE=$(cd "$(dirname "$0")" && pwd); OLDB=$1; NEWB=$2; SDR=$3
[ -f "$OLDB" ] && [ -f "$NEWB" ] && [ -d "$SDR" ] || { echo "用法见文件头"; exit 2; }
F=$(mktemp -d); ok=0; bad=0
ON="Sa Ha La De Gu Shi - San Mao"; NN="撒哈拉的故事 - 三毛"; H=a0fa26966d378817f10781d54379e97d
R=$F/root/mnt/us; DOCS=$R/documents/NAS; BK=$R/claude/backup-step593
check() { if [ "$2" = "$3" ]; then ok=$((ok+1)); echo "  通过：$1"; else bad=$((bad+1)); echo "  ✗ $1"; echo "      得到：$2"; echo "      应为：$3"; fi; }
fresh() {   # 重新摆一台"Kindle"：旧书 + 旧记录在位，典藏版已同步下来、没打开过
  rm -rf $F/root $F/w $F/feed; mkdir -p "$DOCS/$ON.sdr" $R/claude $F/bin $F/w $F/feed
  cp "$OLDB" "$DOCS/$ON.azw3"; cp "$SDR"/*.azw3r "$DOCS/$ON.sdr/$ON$H.azw3r"; cp "$SDR"/*.azw3f "$DOCS/$ON.sdr/$ON$H.azw3f"
  cp "$NEWB" "$DOCS/$NN.azw3"; cp "$OLDB" $F/w/old.azw3; cp "$NEWB" "$F/feed/$NN.azw3"
  echo com.lab126.booklet.home > $F/app
  printf '#!/bin/sh\necho "[toast] $*" >> %s/toast.log\n' $F > $R/claude/toast.sh; printf '#!/bin/sh\nexit 0\n' > $R/claude/sync.sh
}
cat > $F/lipc-get-prop <<EOF2
#!/bin/sh
a=\$(cat $F/app); [ "\$a" = FAIL ] && exit 1; echo "\$a"
EOF2
cat > $F/fake-k <<EOF2
#!/bin/bash
cmd=\$(printf '%s' "\$*" | sed "s#/mnt/us#$R#g; s#/dev/fb0#/dev/null#g")
PATH=$F/bin:\$PATH sh -c "\$cmd"
EOF2
run() { mkdir -p $F/bin; cp $F/lipc-get-prop $F/bin/; chmod +x $F/bin/* $F/fake-k; K=$F/fake-k W=$F/w T=$HERE/../tools GATE=$HERE/../archive/step593-gate.py FEEDBOOKS=$F/feed DRY=1 WAITN=2 SHOTS=1 bash $HERE/../archive/step593-switch2.sh > $F/out.log 2>&1; echo $?; }
snap() { ( cd $R && find . -type f ! -name toast.log | sort | while IFS= read -r f; do echo "$(md5sum < "$f" | cut -c1-12) $f"; done ) | md5sum | cut -c1-12; }
fp() { md5sum < "$1" | cut -c1-32; }

echo "场景 1：正常"
fresh; rc=$(run); cat $F/out.log | sed 's/^/    | /' | head -30
check "退出码 0" "$rc" 0
check "旧书和它的记录文件夹不在书架上了" "$(ls "$DOCS" | grep -c 'Sa Ha La')" 0
check "旧书在备份目录里，一个字节没变" "$(fp "$BK/$ON.azw3")" "$(fp "$OLDB")"
check "旧记录文件在备份目录里，一个字节没变" "$(fp "$BK/$ON.sdr/$ON$H.azw3r")" "$(fp "$SDR"/*.azw3r)"
check "典藏版的记录文件 = 迁移工具算出来的那份" "$(fp "$DOCS/$NN.sdr/$NN$H.azw3r") $(fp "$DOCS/$NN.sdr/$NN$H.azw3f")" "$(fp $F/w/out-*/"$ON$H.azw3r") $(fp $F/w/out-*/"$ON$H.azw3f")"
check "没有留下临时文件" "$(find $R -name '*.new593' | wc -l)" 0
check "典藏版本身没被动过" "$(fp "$DOCS/$NN.azw3")" "$(fp "$NEWB")"
check "两个标记都在" "$(ls $BK | grep -c -x -e done -e sidecar-installed)" 2
echo "场景 2：再跑一遍"
s0=$(snap); rc=$(run); check "退出码 0、说以前已经换好" "$rc|$(grep -c '以前已经换好' $F/out.log)" "0|1"; check "Kindle 上什么都没再动" "$(snap)" "$s0"

echo "场景 3：查不到前台是谁（lipc 失败）→ 当作书开着"
fresh; echo FAIL > $F/app; s0=$(snap); rc=$(run); check "退出码 3" "$rc" 3; check "什么都没动" "$(snap)" "$s0"
echo "场景 4：书开着"
fresh; echo com.lab126.booklet.reader > $F/app; s0=$(snap); rc=$(run); check "退出码 3" "$rc" 3; check "什么都没动" "$(snap)" "$s0"; check "提示过请回主页" "$(grep -c '请回到主页' $F/toast.log)" 1
echo "场景 5：典藏版已经被打开过（有了自己的记录文件）→ 不覆盖"
fresh; mkdir -p "$DOCS/$NN.sdr"; echo x > "$DOCS/$NN.sdr/$NN$H.azw3r"; s0=$(snap); rc=$(run); check "退出码 11" "$rc" 11; check "什么都没动" "$(snap)" "$s0"
echo "场景 6：旧书的记录文件其实已经迁过一遍（位置是典藏版的）→ 拒绝再迁"
fresh; rc=$(run); cp "$DOCS/$NN.sdr/$NN$H.azw3r" $F/migrated.azw3r; fresh; cp $F/migrated.azw3r "$DOCS/$ON.sdr/$ON$H.azw3r"; s0=$(snap); rc=$(run)
check "退出码 6" "$rc" 6; check "什么都没动" "$(snap)" "$s0"; check "说明了原因" "$(grep -c '不在旧书的字边界上' $F/out.log)" 1
echo "场景 7：典藏版没同步下来"
fresh; rm "$DOCS/$NN.azw3"; s0=$(snap); rc=$(run); check "退出码 4" "$rc" 4; check "什么都没动" "$(snap)" "$s0"
echo "场景 8：Kindle 上的旧书不是我算过位置的那份"
fresh; echo x >> "$DOCS/$ON.azw3"; s0=$(snap); rc=$(run); check "退出码 4" "$rc" 4; check "什么都没动" "$(snap)" "$s0"
echo "场景 9：新记录装好了，但旧书挪不走（备份目录里已有同名的）→ 停；排除后重跑能接着做完"
fresh; mkdir -p $BK; echo 占位 > "$BK/$ON.azw3"; rc=$(run)
check "退出码 14" "$rc" 14; check "旧书和旧记录还在书架上、没变" "$(fp "$DOCS/$ON.azw3") $(fp "$DOCS/$ON.sdr/$ON$H.azw3r")" "$(fp "$OLDB") $(fp "$SDR"/*.azw3r)"
check "新记录已经在位" "$(ls "$DOCS/$NN.sdr" | grep -c 'azw3[rf]$')" 2; check "备份目录里那个占位文件没被覆盖" "$(cat "$BK/$ON.azw3")" "占位"
m0=$(fp "$DOCS/$NN.sdr/$NN$H.azw3r"); rm "$BK/$ON.azw3"; rc=$(run)
check "排除后重跑：退出码 0" "$rc" 0; check "新记录没有被再迁一遍" "$(fp "$DOCS/$NN.sdr/$NN$H.azw3r")" "$m0"; check "旧书进了备份目录" "$(fp "$BK/$ON.azw3")" "$(fp "$OLDB")"
echo "场景 10：迁移结果和审过的不一样（多了一条典藏版里找不到的划线）→ 闸拦住"
fresh; python3 -I - "$HERE/../tools" "$OLDB" "$DOCS/$ON.sdr/$ON$H.azw3r" "$NEWB" <<'EOF2'
import sys; sys.path.insert(0, sys.argv[1]); import krds, kf8text, remap_sidecar as R
d = R.Doc(kf8text.rawml(sys.argv[2])); n = R.Doc(kf8text.rawml(sys.argv[4]))
j = d.n.find("那天早晨在联副上"); assert j > 0; i = j + 150; q = d.n[i:i + 30]       # 《妈妈的一封信》里靠后的另一段，典藏版没有
assert n.n.find(q[:12]) < 0 and n.n.find(q[-12:]) < 0, q; b0, b1 = d.bytes_of_span(i, i + len(q))
tk = krds.parse(open(sys.argv[3], "rb").read()); k = tk.index(("{", "annotation.personal.highlight"))
tk[k + 1], tk[k + 2] = ("U", str(b0 - 16)), ("U", str(b1 - 16)); open(sys.argv[3], "wb").write(krds.dump(tk))
EOF2
s0=$(snap); rc=$(run); check "退出码 6" "$rc" 6; check "什么都没动" "$(snap)" "$s0"; check "闸说了是哪一条" "$(grep -c '闸：不通过' $F/out.log)" 1
echo "场景 11（复审）：新记录装好后停在挪旧书那一步，之后旧版又被读过（旧记录文件变了）→ 重跑时不挪、不报成功"
fresh; mkdir -p $BK; echo 占位 > "$BK/$ON.azw3"; rc=$(run); check "先停在第 5 步" "$rc" 14
printf 'x' >> "$DOCS/$ON.sdr/$ON$H.azw3f"; rm "$BK/$ON.azw3"; rc=$(run)
check "退出码 7" "$rc" 7; check "旧书和旧记录还在书架上" "$(ls "$DOCS" | grep -c 'Sa Ha La')" 2; check "没有 done 标记" "$(ls $BK | grep -c -x done)" 0; check "说明了原因" "$(grep -c '旧版又被读过' $F/out.log)" 1
echo "场景 12（复审）：标记文件里的指纹读不全 → 不挪旧书"
fresh; mkdir -p $BK; echo 占位 > "$BK/$ON.azw3"; rc=$(run); echo "2026-11-27 18:00:00" > $BK/sidecar-installed; rm "$BK/$ON.azw3"; rc=$(run)
check "退出码 13" "$rc" 13; check "旧书和旧记录还在书架上" "$(ls "$DOCS" | grep -c 'Sa Ha La')" 2
echo "场景 13（复审）：前台是没见过的应用 → 当作不能动"
fresh; echo com.lab126.booklet.readerX > $F/app; s0=$(snap); rc=$(run); check "退出码 3" "$rc" 3; check "什么都没动" "$(snap)" "$s0"
rm -rf $F
echo; [ $bad = 0 ] && echo "全部通过：$ok 项" || { echo "有 $bad 项没过"; exit 1; }
