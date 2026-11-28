#!/bin/sh
# sync.sh 里"写封面缩略图"那一段的模拟测试（步骤 587）：sh tests/test_sync_thumbs.sh
# 起因：NAS 上换了封面，Kindle 主页一直是旧图——同步脚本没有取 NAS 的封面清单（covers.txt），不知道封面换了。
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fails=0
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
fp() { md5sum < "$1" | cut -c1-16; }
mkdir -p "$W/d" "$W/docs/NAS" "$W/nas/covers" "$W/bin" "$W/thumbs"
sed -e "s#^D=/mnt/us/claude;#D=$W/d;#" -e "s#DST=/mnt/us/documents/NAS#DST=$W/docs/NAS#" -e "s#^C=\"/mnt/us/documents/My Clippings.txt\"#C=\"$W/docs/My Clippings.txt\"#" \
    -e "s#/var/local/cc.db#$W/none.db#" -e "s#sleep 2#sleep 0#" -e "s#sleep 25#sleep 0#" -e "s#/tmp/claude-#$W/tmp-claude-#g" "$HERE/../device/core/sync.sh" > "$W/d/sync.sh"
grep -q "^D=$W/d;" "$W/d/sync.sh" || { echo "路径替换没生效"; exit 2; }
printf '#!/bin/sh\n[ -f "%s/offline" ] && exit 1\n[ -s "%s/nas/$1" ] && cp "%s/nas/$1" "$2"\n' "$W" "$W" "$W" > "$W/d/fetch.sh"
printf '#!/bin/sh\nexit 0\n' > "$W/d/push.sh"
# 替身 sqlite3：问缩略图时回答"这本书 | 它的缩略图文件"，别的查询不回答
printf '#!/bin/sh\ncase "$*" in *p_thumbnail*) echo "/mnt/us/documents/NAS/Shu A.azw3|%s/thumbs/a.jpg" ;; esac\nexit 0\n' "$W" > "$W/bin/sqlite3"
printf '#!/bin/sh\necho com.lab126.booklet.home\n' > "$W/bin/lipc-get-prop"; printf '#!/bin/sh\nexit 0\n' > "$W/bin/lipc-set-prop"; chmod +x "$W/bin/"*
run() { PATH="$W/bin:$PATH" sh "$W/d/sync.sh" > "$W/out.txt" 2>&1; sleep 0.3; }
book() { dd if=/dev/urandom of="$W/nas/books/Shu A.azw3" bs=1024 count=$1 2>/dev/null; echo "$(wc -c < "$W/nas/books/Shu A.azw3" | tr -d ' ')|Shu%20A.azw3|Shu A.azw3" > "$W/nas/books.txt"; }
cover() { dd if=/dev/urandom of="$W/nas/covers/Shu%20A.azw3.jpg" bs=1024 count=$1 2>/dev/null; echo "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")|Shu%20A.azw3" > "$W/nas/covers.txt"; }
mkdir -p "$W/nas/books"; echo 0 > "$W/nas/hold.txt"; printf 'x' > "$W/thumbs/a.jpg"      # 系统刚扫描完：缩略图是个很小的占位图

echo "场景 1：新书第一次同步 → 取封面、写进缩略图"
book 20; cover 30; run
check "缩略图换成了 NAS 的封面" "$(fp "$W/thumbs/a.jpg")" "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")"
check "本机留了一份缓存" "$(fp "$W/d/thumb-cache/Shu%20A.azw3.jpg")" "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")"
check "封面清单取下来了" "$(cat "$W/d/covers.new")" "$(cat "$W/nas/covers.txt")"

echo "场景 2：NAS 上换了封面（书的文件也跟着变）→ 下次同步缩略图换成新封面（步骤 587 的回归）"
old=$(fp "$W/thumbs/a.jpg"); book 21; cover 31; run
check "缩略图是新封面" "$(fp "$W/thumbs/a.jpg")" "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")"
check "和旧的不一样" "$([ "$(fp "$W/thumbs/a.jpg")" != "$old" ] && echo 是)" "是"

echo "场景 3：只换封面、书的文件没变 → 也会换"
cover 32; run
check "缩略图是新封面" "$(fp "$W/thumbs/a.jpg")" "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")"

echo "场景 4：系统重新扫描把缩略图换回占位图 → 不联网也能用缓存补回来"
printf 'x' > "$W/thumbs/a.jpg"; PATH="$W/bin:$PATH" sh "$W/d/sync.sh" thumbs > /dev/null 2>&1
check "补回来了" "$(fp "$W/thumbs/a.jpg")" "$(fp "$W/nas/covers/Shu%20A.azw3.jpg")"

echo "场景 5：连不上 NAS → 封面清单不清空、缩略图不动"
before=$(fp "$W/thumbs/a.jpg"); list=$(cat "$W/d/covers.new"); : > "$W/offline"; run; rm "$W/offline"
check "封面清单还在" "$(cat "$W/d/covers.new")" "$list"; check "缩略图没动" "$(fp "$W/thumbs/a.jpg")" "$before"

[ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
