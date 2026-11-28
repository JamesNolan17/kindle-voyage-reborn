#!/bin/sh
# sync.sh 里"换上整理过的剪贴"那一段的模拟测试（步骤 564）：sh tests/test_sync_clip.sh
# 做法：把 sync.sh 里的路径换到临时目录，fetch.sh / push.sh 换成从"假 NAS"目录拷文件的替身，然后跑真的 sync.sh。
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fails=0
sig() { echo "$(wc -c < "$1" | tr -d ' ')-$(md5sum < "$1" | cut -c1-16)"; }
setup() {
  rm -rf "$W"/*; mkdir -p "$W/d" "$W/docs/NAS" "$W/nas" "$W/up" "$W/bin"
  sed -e "s#^D=/mnt/us/claude;#D=$W/d;#" -e "s#DST=/mnt/us/documents/NAS#DST=$W/docs/NAS#" -e "s#^C=\"/mnt/us/documents/My Clippings.txt\"#C=\"$W/docs/My Clippings.txt\"#" \
      -e "s#/var/local/cc.db#$W/none.db#" -e "s#sleep 2#sleep 0#" -e "s#/tmp/claude-#$W/tmp-claude-#g" "$HERE/../device/core/sync.sh" > "$W/d/sync.sh"
  grep -q "^D=$W/d;" "$W/d/sync.sh" && grep -q "^C=\"$W/docs/My Clippings.txt\"" "$W/d/sync.sh" || { echo "路径替换没生效"; exit 2; }
  printf '#!/bin/sh\n[ -s "%s/nas/$1" ] && cp "%s/nas/$1" "$2"\n' "$W" "$W" > "$W/d/fetch.sh"
  printf '#!/bin/sh\ncp "$1" "%s/up/$2" && [ -x "%s/bin/on-upload" ] && "%s/bin/on-upload"; exit 0\n' "$W" "$W" "$W" > "$W/d/push.sh"
  printf '#!/bin/sh\nexit 0\n' > "$W/bin/sqlite3"; cp "$W/bin/sqlite3" "$W/bin/lipc-set-prop"; chmod +x "$W/bin/"*
  : > "$W/nas/books.txt.keep"; echo x > "$W/nas/books.txt"; echo 0 > "$W/nas/hold.txt"
  printf 'A (B)\r\n- 您在位置 #1-2的标注 | 添加于 2026年11月26日星期四 下午1:12:58\r\n\r\n旧的一\r\n==========\r\nA (B)\r\n- 您在位置 #1-2的标注 | 添加于 2026年11月26日星期四 下午1:13:33\r\n\r\n旧的二\r\n==========\r\n' > "$W/docs/My Clippings.txt"
  printf 'A (B)\r\n- 您在位置 #1-2的标注 | 添加于 2026年11月26日星期四 下午1:13:33\r\n\r\n“新的二。”\r\n==========\r\n' > "$W/clean.txt"
}
run() { PATH="$W/bin:$PATH" sh "$W/d/sync.sh" > "$W/out.txt" 2>&1; }
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }

echo "场景 1：上传后 NAS 给出对应的整理版 → 替换、留备份、记下新指纹"
setup; RAW=$(sig "$W/docs/My Clippings.txt")
printf '#!/bin/sh\ncp "%s/clean.txt" "%s/nas/clippings-clean.txt"; echo "%s|$(wc -c < "%s/clean.txt" | tr -d " ")-$(md5sum < "%s/clean.txt" | cut -c1-16)" > "%s/nas/clippings-clean.sig"\n' "$W" "$W" "$RAW" "$W" "$W" "$W" > "$W/bin/on-upload"; chmod +x "$W/bin/on-upload"
run
check "文件换成了整理版" "$(sig "$W/docs/My Clippings.txt")" "$(sig "$W/clean.txt")"
check "备份有一份，内容是原来的" "$(for f in "$W"/d/clip-backup/*; do sig "$f"; done)" "$RAW"
check "clip.sig 是新指纹" "$(cat "$W/d/clip.sig")" "$(sig "$W/clean.txt")"
check "没留下临时文件" "$(ls -a "$W/docs" "$W/d" | grep -c -E "claude-clip|clip.tmp")" "0"
check "给提示条的结果仍是“新书数 是否上传”（审查 5：变量撞名）" "$(cat "$W/tmp-claude-sync.result")" "0 1"
run
check "再同步一次：不再上传、不再替换（备份仍是一份）" "$(ls "$W/d/clip-backup" | wc -l | tr -d ' ')" "1"

echo "场景 2：NAS 的整理版是照旧文件做的（之后 Kindle 上又多了划线）→ 不换"
setup; echo "0-0000000000000000|$(sig "$W/clean.txt")" > "$W/nas/clippings-clean.sig"; cp "$W/clean.txt" "$W/nas/clippings-clean.txt"; RAW=$(sig "$W/docs/My Clippings.txt")
run
check "文件没动" "$(sig "$W/docs/My Clippings.txt")" "$RAW"
check "没有备份目录" "$(ls "$W/d/clip-backup" 2>/dev/null | wc -l | tr -d ' ')" "0"

echo "场景 3：下载到的整理版和 sig 里的指纹对不上（传坏了）→ 不换"
setup; RAW=$(sig "$W/docs/My Clippings.txt"); echo "$RAW|999-ffffffffffffffff" > "$W/nas/clippings-clean.sig"; cp "$W/clean.txt" "$W/nas/clippings-clean.txt"
run
check "文件没动" "$(sig "$W/docs/My Clippings.txt")" "$RAW"

echo "场景 4：整理版和现在的一样（没什么可整理）→ 不换、不留备份"
setup; RAW=$(sig "$W/docs/My Clippings.txt"); echo "$RAW|$RAW" > "$W/nas/clippings-clean.sig"; cp "$W/docs/My Clippings.txt" "$W/nas/clippings-clean.txt"
run
check "文件没动" "$(sig "$W/docs/My Clippings.txt")" "$RAW"
check "没有备份目录" "$(ls "$W/d/clip-backup" 2>/dev/null | wc -l | tr -d ' ')" "0"

echo "场景 5：NAS 上还没有 sig 文件（NAS 端没更新）→ 和以前一样只上传"
setup; RAW=$(sig "$W/docs/My Clippings.txt")
run
check "文件没动" "$(sig "$W/docs/My Clippings.txt")" "$RAW"
check "上传照常" "$(sig "$W/up/clippings.txt")" "$RAW"

echo "场景 6：整理版里没有分隔线（不像剪贴文件）→ 不换"
setup; RAW=$(sig "$W/docs/My Clippings.txt"); echo "hello" > "$W/nas/clippings-clean.txt"; echo "$RAW|$(sig "$W/nas/clippings-clean.txt")" > "$W/nas/clippings-clean.sig"
run
check "文件没动" "$(sig "$W/docs/My Clippings.txt")" "$RAW"
[ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; cat "$W/out.txt"; exit 1; }
