#!/bin/bash
# step599-switch.sh 的离线演练（参数换成"典藏版 → 补全版"之后的那一遍）。用法：bash test_switch599.sh /work/tmp/sanmao/kindle
HERE=$(cd "$(dirname "$0")" && pwd); S=$1; F=$(mktemp -d); ok=0; bad=0
V1="撒哈拉的故事 - 三毛"; V2="Sa Ha La De Gu Shi - San Mao"; H=a0fa26966d378817f10781d54379e97d
R=$F/root/mnt/us; DOCS=$R/documents/NAS; BK=$R/claude/backup-step599
check() { if [ "$2" = "$3" ]; then ok=$((ok+1)); echo "  通过：$1"; else bad=$((bad+1)); echo "  ✗ $1"; echo "      得到：$2"; echo "      应为：$3"; fi; }
fp() { md5sum < "$1" | cut -c1-32; }
fresh() {   # 步骤 593 做完之后的 Kindle：典藏版 + 迁过去的记录在位；补全版已同步下来、没打开过；备份目录里有原版
  rm -rf $F/root $F/w $F/feed; mkdir -p "$DOCS/$V1.sdr" $R/claude/backup-step593 $F/bin $F/w $F/feed
  cp $S/new-20261127-181312.azw3 "$DOCS/$V1.azw3"; cp $S/out-20261127-181312/*.azw3r "$DOCS/$V1.sdr/$V1$H.azw3r"; cp $S/out-20261127-181312/*.azw3f "$DOCS/$V1.sdr/$V1$H.azw3f"
  cp $S/v2.azw3 "$DOCS/$V2.azw3"; cp $S/v2.azw3 "$F/feed/$V2.azw3"
  cp $S/new-20261127-181312.azw3 $S/old.azw3 $F/w/; cp -r $S/cur-20261127-181312 $S/out-20261127-181312 $F/w/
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
run() { mkdir -p $F/bin; cp $F/lipc-get-prop $F/bin/; chmod +x $F/bin/* $F/fake-k; K=$F/fake-k W=$F/w T=$HERE/../tools FEEDBOOKS=$F/feed DRY=1 WAITN=2 SHOTS=1 bash $HERE/../archive/step599-switch.sh > $F/out.log 2>&1; echo $?; }
snap() { ( cd $R && find . -type f ! -name toast.log | sort | while IFS= read -r f; do echo "$(md5sum < "$f" | cut -c1-12) $f"; done ) | md5sum | cut -c1-12; }
count() { python3 -I - "$HERE/../tools" "$1" <<'EOF2'
import sys; sys.path.insert(0, sys.argv[1]); import krds
tk = krds.parse(open(sys.argv[2], "rb").read()); print(sum(1 for t in tk if t == ("{", "annotation.personal.highlight")))
EOF2
}
echo "场景 1：正常"
fresh; rc=$(run); sed 's/^/    | /' $F/out.log | grep -v "^    | [d-]\|total\|^    | $" | head -40
check "退出码 0" "$rc" 0
check "补全版的记录里有 12 条划线（原来 11 条 + 补回 1 条）" "$(count "$DOCS/$V2.sdr/$V2$H.azw3r")" 12
check "典藏版那本和它的记录挪进了 backup-step599，一个字节没变" "$(fp "$BK/$V1.azw3") $(fp "$BK/$V1.sdr/$V1$H.azw3r")" "$(fp $S/new-20261127-181312.azw3) $(fp $S/out-20261127-181312/*.azw3r)"
check "书架上只剩补全版" "$(ls "$DOCS" | tr '\n' '|')" "$V2.azw3|$V2.sdr|"
check "步骤 593 的备份目录没被碰" "$(ls $R/claude/backup-step593 | wc -l)" 0
check "给划线档案的对照表写出来了（原版 → 补全版，12 条都迁成）" "$(python3 -c "import json,glob; r=json.load(open(glob.glob('$F/w/out-2*/report-archive.json')[-1])); print(len(r['annotations']), sum(1 for a in r['annotations'] if a['how'] in ('exact','near')))")" "12 12"
echo "场景 2：再跑一遍"
s0=$(snap); rc=$(run); check "退出码 0，什么都没再动" "$rc|$(snap)" "0|$s0"
echo "场景 3：书开着"
fresh; echo com.lab126.booklet.reader > $F/app; s0=$(snap); rc=$(run); check "退出码 3，什么都没动" "$rc|$(snap)" "3|$s0"
echo "场景 4：补全版已经被打开过（有了自己的记录）"
fresh; mkdir -p "$DOCS/$V2.sdr"; echo x > "$DOCS/$V2.sdr/$V2$H.azw3f"; s0=$(snap); rc=$(run); check "退出码 11，什么都没动" "$rc|$(snap)" "11|$s0"
echo "场景 5：用户换书之后在典藏版里自己删了一条划线 → 不会被补回来"
fresh; python3 -I - "$HERE/../tools" "$DOCS/$V1.sdr/$V1$H.azw3r" <<'EOF2'
import sys; sys.path.insert(0, sys.argv[1]); import krds, remap_sidecar as R
tk = krds.parse(open(sys.argv[2], "rb").read()); name, s, e = [b for b in R.blocks(tk) if b[0] == "annotation.personal.highlight"][0]
tree = max((b for b in R.blocks(tk) if b[0] == "saved.avl.interval.tree" and b[1] < s and b[2] > e), key=lambda b: b[1]); tk[tree[1] + 1] = ("I", tk[tree[1] + 1][1] - 1); del tk[s:e + 1]
open(sys.argv[2], "wb").write(krds.dump(tk))
EOF2
rc=$(run); check "退出码 0" "$rc" 0; check "补全版里 11 条（10 条 + 补回《妈妈的一封信》那条；用户删的那条不回来）" "$(count "$DOCS/$V2.sdr/$V2$H.azw3r")" 11
rm -rf $F
echo; [ $bad = 0 ] && echo "全部通过：$ok 项" || { echo "有 $bad 项没过"; exit 1; }
