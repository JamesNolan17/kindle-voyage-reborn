#!/bin/sh
# sync.sh 防重入的模拟测试（步骤 601）：sh tests/test_sync_lock.sh
# 做法同 test_sync_clip.sh：路径换到临时目录，fetch.sh 换成从"假 NAS"拷文件的替身（每本书故意慢 1 秒，并记下谁拉了什么），然后同时起两个真的 sync.sh。
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fails=0
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
setup() {
  rm -rf "$W"/*; mkdir -p "$W/d" "$W/docs/NAS" "$W/nas/books" "$W/up" "$W/bin"
  sed -e "s#^D=/mnt/us/claude;#D=$W/d;#" -e "s#DST=/mnt/us/documents/NAS#DST=$W/docs/NAS#" -e "s#^C=\"/mnt/us/documents/My Clippings.txt\"#C=\"$W/docs/My Clippings.txt\"#" \
      -e "s#/var/local/cc.db#$W/none.db#" -e "s#sleep 2#sleep 0#" -e "s#sleep 25#sleep 0#" -e "s#/tmp/claude-#$W/tmp-claude-#g" "$HERE/../device/core/sync.sh" > "$W/d/sync.sh"
  grep -q "^D=$W/d;" "$W/d/sync.sh" && grep -q "^LOCK=$W/tmp-claude-sync.lock" "$W/d/sync.sh" && grep -q "rmdir $W/tmp-claude-sync.lock" "$W/d/sync.sh" || { echo "路径替换没生效"; exit 2; }
  printf '#!/bin/sh\ncase "$1" in books/*) echo "$1" >> "%s/fetch.log"; sleep 1 ;; esac\n[ -s "%s/nas/$1" ] && cp "%s/nas/$1" "$2"\n' "$W" "$W" "$W" > "$W/d/fetch.sh"
  printf '#!/bin/sh\nexit 0\n' > "$W/d/push.sh"; printf '#!/bin/sh\nexit 0\n' > "$W/bin/sqlite3"; cp "$W/bin/sqlite3" "$W/bin/lipc-set-prop"; cp "$W/bin/sqlite3" "$W/bin/lipc-get-prop"; chmod +x "$W/bin/"*
  : > "$W/nas/books.txt"; echo 0 > "$W/nas/hold.txt"
  for n in a b c; do head -c $((3000 + $(printf '%d' "'$n"))) /dev/urandom > "$W/nas/books/$n.azw3"; echo "$(wc -c < "$W/nas/books/$n.azw3" | tr -d ' ')|$n.azw3|$n.azw3" >> "$W/nas/books.txt"; done
}
run() { PATH="$W/bin:$PATH" sh "$W/d/sync.sh" > "$W/out$1.txt" 2>&1; }
same() { for n in a b c; do cmp -s "$W/nas/books/$n.azw3" "$W/docs/NAS/$n.azw3" || { echo "$n 不一样"; return; }; done; echo 都一样; }

echo "场景 1：两个同步同时起"
setup; run 1 & sleep 0.3; run 2 & wait
check "每本书只被拉了一次" "$(sort "$W/fetch.log" | uniq -c | awk '{print $1}' | tr '\n' ' ')" "1 1 1 "
check "三本都在，内容和 NAS 上的一样" "$(same)" "都一样"
check "“已拉过”清单里三行，没有重复" "$(sort "$W/d/synced.txt" | uniq | wc -l | tr -d ' ') $(wc -l < "$W/d/synced.txt" | tr -d ' ')" "3 3"
check "第二个记了一笔“已经有一个在跑”" "$(grep -c '已经有一个在跑' "$W/d/agent.log")" "1"
check "跑完锁没了，也没留下临时文件" "$(ls -d "$W/tmp-claude-sync.lock" 2>/dev/null | wc -l | tr -d ' ') $(ls -a "$W/docs/NAS" | grep -c part)" "0 0"
check "两个都没有报错" "$(cat "$W/out1.txt" "$W/out2.txt" | grep -c -i 'not found\|syntax\|arith')" "0"
echo "场景 2：跑完之后再同步一次照常（锁不会留下来挡路）"
head -c 4000 /dev/urandom > "$W/nas/books/d.azw3"; echo "4000|d.azw3|d.azw3" >> "$W/nas/books.txt"; run 3
check "新加的一本拉下来了" "$(cmp -s "$W/nas/books/d.azw3" "$W/docs/NAS/d.azw3" && echo ok)" "ok"
echo "场景 3：连不上 NAS 提前退出，锁也要放掉"
setup; rm "$W/nas/books.txt"; run 1
check "锁没了" "$(ls -d "$W/tmp-claude-sync.lock" 2>/dev/null | wc -l | tr -d ' ')" "0"
echo "场景 4：留着一个 30 分钟前的锁（上一个同步死了）→ 接手"
setup; mkdir "$W/tmp-claude-sync.lock"; touch -d '30 minutes ago' "$W/tmp-claude-sync.lock"; run 1
check "照常同步了" "$(same)" "都一样"; check "记了一笔“接手”" "$(grep -c '接手' "$W/d/agent.log")" "1"; check "锁没了" "$(ls -d "$W/tmp-claude-sync.lock" 2>/dev/null | wc -l | tr -d ' ')" "0"
echo "场景 5：留着一个新的锁（真的有一个在跑）→ 不同步、不动那个锁"
setup; mkdir "$W/tmp-claude-sync.lock"; ( sleep 2; rmdir "$W/tmp-claude-sync.lock" ) & run 1; wait
check "没有拉书" "$(ls "$W/docs/NAS" | wc -l | tr -d ' ')" "0"
echo "场景 6：只补封面的模式不受锁影响"
setup; mkdir "$W/tmp-claude-sync.lock"; PATH="$W/bin:$PATH" sh "$W/d/sync.sh" thumbs > "$W/out.txt" 2>&1; check "thumbs 模式立刻返回，锁还在" "$? $(ls -d "$W/tmp-claude-sync.lock" | wc -l | tr -d ' ')" "0 1"; rmdir "$W/tmp-claude-sync.lock"
[ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
