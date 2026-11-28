#!/bin/bash
# 步骤 597：Kindle 上线后，把带"划线日期"的 draw.sh 装上去。由 kindle-when-online 调用（KINDLE_IP 已设）。
# 只换 draw.sh 一个文件：先核对 Kindle 上现在那份就是仓库的上一版（不是的话不动），传上去核对指纹、语法检查，备份后替换。
K=${K:-~/nas-admin/bin/kindle-ssh}; SRC=${SRC:-~/nas-admin/agent/work/homelab/nas/kindle/draw.sh}; D=/mnt/us/claude      # K / SRC 可从环境换掉：只给离线演练用
PREV=69243c4b7f855a89b49e96d9222b6566; WANT=b9db9603e25ede54dce6d178550500e7
[ "$(md5sum < $SRC | cut -c1-32)" = $WANT ] || { echo "仓库里的 draw.sh 又变了，不装"; exit 2; }
cur=$(timeout 60 $K "md5sum < $D/draw.sh | cut -c1-32")
[ "$cur" = $WANT ] && { echo "Kindle 上已经是新版"; exit 0; }
[ "$cur" = $PREV ] || { echo "Kindle 上的 draw.sh（${cur:-读不到}）不是仓库的上一版，不动"; exit 3; }
timeout 60 $K "cat > $D/draw.sh.new" < $SRC || { echo 传不上去; exit 4; }
timeout 60 $K "[ \"\$(md5sum < $D/draw.sh.new | cut -c1-32)\" = $WANT ] || { echo 传坏了; rm -f $D/draw.sh.new; exit 5; }
sh -n $D/draw.sh.new || { echo 语法检查不过; rm -f $D/draw.sh.new; exit 6; }
cp -p $D/draw.sh $D/draw.sh.pre-step597 || { echo 备份没成; rm -f $D/draw.sh.new; exit 7; }
mv -f $D/draw.sh.new $D/draw.sh || exit 8
echo \"\$(date '+%F %T') 步骤 597：draw.sh 换成带划线日期的版本\" >> $D/agent.log
echo 装好了; md5sum < $D/draw.sh | cut -c1-32"
rc=$?; [ $rc = 0 ] || { echo "没装成（退出码 $rc）"; exit $rc; }
[ "$(timeout 60 $K "md5sum < $D/draw.sh | cut -c1-32")" = $WANT ] || { echo "装完核对指纹不对"; exit 9; }
# 句子清单要等这一轮同步取到新的（带第四栏）才有日期：先同步一次，再看清单
timeout 300 $K "sh $D/sync.sh >/dev/null 2>&1; awk -F'\t' 'NF==4{n++} END{print \"带日期的句子\", n+0, \"/\", NR}' $D/quotes.txt; lipc-get-prop com.lab126.powerd status | head -3"
exit 0
