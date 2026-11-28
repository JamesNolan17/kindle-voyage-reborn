#!/bin/bash
# 核对 Kindle 上从 NAS 同步来的书是不是完整（步骤 600）：逐本比对指纹；缺的、坏的重新拉。由 kindle-when-online 或别的会话脚本调用（KINDLE_IP 已设）。
# 起因：2026-11-27 一次同步里 Kindle 同时跑了两个 sync.sh（它没有防重入），两边往同一个临时文件里下载，有几本没拉成、有几本被两边同时写。
# 坏的书只有在"从没打开过"（没有 .sdr 记录文件夹）时才删掉重拉；打开过的不动，报出来。
# 退出码：0 = 全部一致（或修好了）；1 = 还有不一致的。
K=${K:-~/nas-admin/bin/kindle-ssh}; FEED=${FEED:-~/nas-admin/kindle-feed}; DOCS=/mnt/us/documents/NAS; D=/mnt/us/claude
k() { timeout 300 $K "$@"; }
scan() {   # 输出：状态<Tab>文件名     状态 = ok / 缺 / 坏
  k "cd $DOCS && for f in *.azw3; do [ -f \"\$f\" ] && echo \"\$(md5sum < \"\$f\" | cut -c1-32)  \$f\"; done" > /tmp/kvb.$$ 2>/dev/null || { echo "读不到 Kindle 上的书单"; return 2; }
  [ -s /tmp/kvb.$$ ] || { echo "Kindle 上的书单是空的（连不上？）"; return 2; }
  while IFS='|' read -r size enc name; do
    [ -f "$FEED/books/$name" ] || continue
    want=$(md5sum < "$FEED/books/$name" | cut -c1-32); got=$(awk -v n="$name" 'substr($0, 35) == n { print substr($0, 1, 32) }' /tmp/kvb.$$)
    if [ -z "$got" ]; then printf '缺\t%s\t%s\n' "$name" "$enc"; elif [ "$got" != "$want" ]; then printf '坏\t%s\t%s\n' "$name" "$enc"; else printf 'ok\t%s\t%s\n' "$name" "$enc"; fi
  done < $FEED/books.txt
  rm -f /tmp/kvb.$$
}
# 先等 Kindle 上正在跑的同步跑完（不能和它抢）。刚上线的头十几秒它可能还没开始，所以先等一会儿（SETTLE 秒）再看。
sleep ${SETTLE:-0}
for i in $(seq 1 ${WAITN:-80}); do
  n=$(k "ps | grep -c '[s]ync\.sh'" 2>/dev/null | tr -cd '0-9'); [ "$n" = 0 ] && break
  echo "$(date +%T) Kindle 上同步还在跑（${n:-查不到}），等它跑完"; sleep ${NAP:-15}
done
[ "$n" = 0 ] || { echo "等不到同步跑完，这次不核对"; exit 1; }
res=$(scan) || { echo "$res"; exit 1; }
echo "$res" | awk -F'\t' '{c[$1]++} END{printf "Kindle 上的书：一致 %d 本，缺 %d 本，坏 %d 本\n", c["ok"], c["缺"], c["坏"]}'
echo "$res" | grep -v "^ok" | cut -f1,2
echo "$res" | grep -q -v "^ok" || exit 0
[ "$1" = check ] && exit 1
# 修：把这些书从"已经拉过"的清单里去掉（坏的而且没打开过的先删），再同步一次
echo "$res" | grep -v "^ok" | while IFS=$'\t' read -r st name enc; do
  k "cd $DOCS || exit 1
if [ '$st' = 坏 ]; then if [ -d '${name%.azw3}.sdr' ]; then echo '打开过，不删：$name'; exit 0; fi; rm -f '$name'; fi
grep -vF '|$enc' $D/synced.txt > $D/synced.tmp; mv $D/synced.tmp $D/synced.txt; echo '重拉：$name'" < /dev/null
done
timeout 1200 $K "sh $D/sync.sh >/dev/null 2>&1; echo 同步跑完" < /dev/null
res=$(scan) || { echo "$res"; exit 1; }
if echo "$res" | grep -q "^缺"; then          # 还有缺的（比如刚才正好有另一个同步在跑，这一次让开了）：再来一次
  timeout 1200 $K "sh $D/sync.sh >/dev/null 2>&1; echo 又同步了一次" < /dev/null; res=$(scan) || { echo "$res"; exit 1; }
fi
echo "$res" | awk -F'\t' '{c[$1]++} END{printf "修完之后：一致 %d 本，缺 %d 本，坏 %d 本\n", c["ok"], c["缺"], c["坏"]}'
echo "$res" | grep -v "^ok" | cut -f1,2
echo "$res" | grep -q -v "^ok" && exit 1; exit 0
