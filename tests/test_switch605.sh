#!/bin/bash
# step605-switch.sh 的离线演练（补全版 → 改回《结婚记》那句的版本）。用法：bash test_switch605.sh /work/tmp/sanmao/kindle
HERE=$(cd "$(dirname "$0")" && pwd); S=$1; F=$(mktemp -d); ok=0; bad=0
V2="Sa Ha La De Gu Shi - San Mao"; V3="撒哈拉的故事 - 三毛"; H=a0fa26966d378817f10781d54379e97d
R=$F/root/mnt/us; DOCS=$R/documents/NAS; BK=$R/claude/backup-step605
check() { if [ "$2" = "$3" ]; then ok=$((ok+1)); echo "  通过：$1"; else bad=$((bad+1)); echo "  ✗ $1"; echo "      得到：$2"; echo "      应为：$3"; fi; }
fp() { md5sum < "$1" | cut -c1-32; }
fresh() {   # 步骤 599 做完之后的 Kindle：补全版（拼音名）+ 记录在位；新版本（中文名）已同步下来、没打开过；备份目录里有前两次换下来的
  rm -rf $F/root $F/w $F/feed; mkdir -p "$DOCS/$V2.sdr" $R/claude/backup-step593 $R/claude/backup-step599 $F/bin $F/w $F/feed
  echo 以前的 > $R/claude/backup-step593/done; echo 以前的 > $R/claude/backup-step599/done
  cp $S/v2.azw3 "$DOCS/$V2.azw3"; cp $S/out-20261127-183822/*.azw3r "$DOCS/$V2.sdr/$V2$H.azw3r"; cp $S/out-20261127-183822/*.azw3f "$DOCS/$V2.sdr/$V2$H.azw3f"
  cp $S/v3.azw3 "$DOCS/$V3.azw3"; cp $S/v3.azw3 "$F/feed/$V3.azw3"
  cp $S/v2.azw3 $S/old.azw3 $F/w/; cp -r $S/cur-20261127-181312 $S/out-20261127-183822 $F/w/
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
run() { mkdir -p $F/bin; cp $F/lipc-get-prop $F/bin/; chmod +x $F/bin/* $F/fake-k; K=$F/fake-k W=$F/w T=$HERE/../tools FEEDBOOKS=$F/feed DRY=1 WAITN=2 SHOTS=1 bash $HERE/../archive/step605-switch.sh > $F/out.log 2>&1 < /dev/null; echo $?; }
snap() { ( cd $R && find . -type f ! -name toast.log | sort | while IFS= read -r f; do echo "$(md5sum < "$f" | cut -c1-12) $f"; done ) | md5sum | cut -c1-12; }
show() { python3 -I - "$HERE/../tools" "$1" "$2" <<'EOF2'
import sys, re; sys.path.insert(0, sys.argv[1]); import krds, kf8text, remap_sidecar as R
raw = kf8text.rawml(sys.argv[2]); tk = krds.parse(open(sys.argv[3], "rb").read()); out = []
for name, s, e in R.blocks(tk):
    if name == "annotation.personal.highlight":
        a, b = int(tk[s + 1][1]), int(tk[s + 2][1]); out.append(re.sub(r"<[^>]+>", "", raw[a + 16:b + 16].decode("utf-8"))[:12])
print(len(out), "|".join(sorted(out)))
EOF2
}
echo "场景 1：正常"
fresh; before=$(show $S/v2.azw3 "$DOCS/$V2.sdr/$V2$H.azw3r"); rc=$(run); grep -v "^[d-]\|^total\|^$" $F/out.log | sed 's/^/    | /' | head -30
check "退出码 0" "$rc" 0
check "新版本的记录里 12 条划线，落在和原来一样的句子上" "$(show $S/v3.azw3 "$DOCS/$V3.sdr/$V3$H.azw3r")" "$before"
check "换下来的那本和它的记录在 backup-step605，一个字节没变" "$(fp "$BK/$V2.azw3") $(fp "$BK/$V2.sdr/$V2$H.azw3r")" "$(fp $S/v2.azw3) $(fp $S/out-20261127-183822/*.azw3r)"
check "书架上只剩新版本" "$(ls "$DOCS" | tr '\n' '|')" "$V3.azw3|$V3.sdr|"
check "前两次的备份目录没被碰" "$(cat $R/claude/backup-step593/done $R/claude/backup-step599/done | tr '\n' ' ')" "以前的 以前的 "
echo "场景 2：再跑一遍"
s0=$(snap); rc=$(run); check "退出码 0，什么都没再动" "$rc|$(snap)" "0|$s0"
echo "场景 3：书开着"
fresh; echo com.lab126.booklet.reader > $F/app; s0=$(snap); rc=$(run); check "退出码 3，什么都没动" "$rc|$(snap)" "3|$s0"
echo "场景 4：新版本已经被打开过"
fresh; mkdir -p "$DOCS/$V3.sdr"; echo x > "$DOCS/$V3.sdr/$V3$H.azw3f"; s0=$(snap); rc=$(run); check "退出码 11，什么都没动" "$rc|$(snap)" "11|$s0"
rm -rf $F
echo; [ $bad = 0 ] && echo "全部通过：$ok 项" || { echo "有 $bad 项没过"; exit 1; }
