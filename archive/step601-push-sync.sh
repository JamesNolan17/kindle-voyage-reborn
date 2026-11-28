#!/bin/bash
# 步骤 601：Kindle 上线后，把带防重入的 sync.sh 装上去，并在真机上试一次"两个同步同时起"。由会话脚本调用（KINDLE_IP 已设）。
# 只换 sync.sh 一个文件：Kindle 上现在那份必须是仓库的上一版（不是就不动）；传上去核对指纹、sh -n、备份后用 mv 替换（正在跑的那次同步用的是旧文件，不受影响）。
K=${K:-~/nas-admin/bin/kindle-ssh}; SRC=${SRC:-~/nas-admin/agent/work/homelab/nas/kindle/sync.sh}; D=/mnt/us/claude
PREV=f29b878843905d06e9384b6b13b5f92e; WANT=ee8d0e7afe3d901f6aaace73c7f03087
k() { timeout 120 $K "$@"; }
[ "$(md5sum < $SRC | cut -c1-32)" = $WANT ] || { echo "仓库里的 sync.sh 又变了，不装"; exit 2; }
for i in $(seq 1 ${WAITN:-80}); do n=$(k "ps | grep -c '[s]ync\.sh'" 2>/dev/null | tr -cd '0-9'); [ "$n" = 0 ] && break; echo "$(date +%T) Kindle 上同步还在跑，等它跑完"; sleep ${NAP:-15}; done
[ "$n" = 0 ] || { echo "等不到同步跑完，这次不装"; exit 3; }
cur=$(k "md5sum < $D/sync.sh | cut -c1-32" | tr -cd 'a-f0-9')
if [ "$cur" != $WANT ]; then
  [ "$cur" = $PREV ] || { echo "Kindle 上的 sync.sh（${cur:-读不到}）不是仓库的上一版，不动"; exit 3; }
  k "cat > $D/sync.sh.new" < $SRC || { echo 传不上去; exit 4; }
  out=$(k "[ \"\$(md5sum < $D/sync.sh.new | cut -c1-32)\" = $WANT ] || { echo 传坏了; rm -f $D/sync.sh.new; exit 5; }
sh -n $D/sync.sh.new || { echo 语法检查不过; rm -f $D/sync.sh.new; exit 6; }
cp -p $D/sync.sh $D/sync.sh.pre-step601 || { echo 备份没成; rm -f $D/sync.sh.new; exit 7; }
mv -f $D/sync.sh.new $D/sync.sh || exit 8
echo \"\$(date '+%F %T') 步骤 601：sync.sh 换成带防重入的版本\" >> $D/agent.log
echo OK-INSTALLED"); rc=$?
  echo "$out" | grep -q '^OK-INSTALLED$' && [ $rc = 0 ] || { echo "没装成（$out，退出码 $rc）"; exit ${rc:-9}; }
  [ "$(k "md5sum < $D/sync.sh | cut -c1-32" | tr -cd 'a-f0-9')" = $WANT ] || { echo "装完核对指纹不对"; exit 9; }
  echo "sync.sh 装好了"
else echo "Kindle 上已经是新版"; fi
# 真机上试：同时起两个同步，第二个应该让开
timeout 600 $K "sh $D/sync.sh >/dev/null 2>&1 & sleep 1; sh $D/sync.sh >/dev/null 2>&1; wait; echo \"让开的次数（最近 6 行日志里）：$(tail -n 6 $D/agent.log | grep -c '已经有一个在跑')\"; echo \"锁还在吗：$(ls -d /tmp/claude-sync.lock 2>/dev/null | wc -l)\"; tail -n 4 $D/agent.log"
exit 0
