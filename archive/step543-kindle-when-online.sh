#!/bin/bash
# 步骤 543/544：等 Kindle 上线后，装上新的提示条脚本、重启小管家（让"同步您的 Kindle"的监听生效），在锁屏时测试提示条并抓屏。
# 普通用户在 NAS 上跑；最多等 110 分钟。临时改动只有一处：Kindle 上放 keep-wifi 标记防止中途断网，结束时删掉（原来没有这个文件）。
K=~/nas-admin/bin/kindle-ssh; W=~/nas-admin/agent/work/homelab/nas/kindle; O=~/nas-admin/agent/work/tmp/kindle-shots; mkdir -p $O
end=$(( $(date +%s) + 6600 ))
while :; do
  [ $(date +%s) -ge $end ] && { echo "等了 110 分钟 Kindle 都没上线，放弃"; exit 3; }
  had=$($K "[ -f /mnt/us/claude/keep-wifi ] && echo had || echo none; touch /mnt/us/claude/keep-wifi" 2>/dev/null)
  [ -n "$had" ] && break
  sleep 5
done
echo "$(date '+%F %T') Kindle 上线了（keep-wifi 原来：$had）"
for f in toast.sh sync.sh; do cat $W/$f | $K "cat > /mnt/us/claude/$f.new && mv /mnt/us/claude/$f.new /mnt/us/claude/$f && md5sum /mnt/us/claude/$f"; md5sum $W/$f; done
$K "lipc-get-prop com.lab126.powerd state; lipc-get-prop com.lab126.powerd isCharging; lipc-get-prop com.lab126.powerd battLevel; tail -n 6 /mnt/us/claude/agent.log"
st=$($K "lipc-get-prop com.lab126.powerd state" 2>/dev/null)
echo "--- 重启小管家"
$K "old=\$(cat /tmp/claude-agent.pid); ( setsid sh -c \"kill -- -\$old; sleep 1; exec sh /mnt/us/claude/agent.sh\" >/dev/null 2>&1 & ); sleep 6; echo 旧 \$old 新 \$(cat /tmp/claude-agent.pid); ps -o pid,ppid,pgid,args | grep -E \"agent.sh|lipc-wait\" | grep -v grep"
if [ "$st" = screenSaver ]; then
  echo "--- 锁屏中：测试提示条"
  $K "cd /mnt/us/claude; sh toast.sh show \"已和 NAS 同步  ·  新书 2 本  ·  划线已归档\"; echo show=\$?; ls -la /tmp/claude-toast.raw /tmp/claude-toast.drawn 2>&1" 
  $K "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null" > $O/toast-show.raw
  $K "cd /mnt/us/claude; sh toast.sh hide; echo hide=\$?; ls /tmp/claude-toast.* 2>&1"
  $K "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null" > $O/toast-hide.raw
  ls -la $O
  echo "--- 试着自己发一次 SyncMyKindle 事件（多半会因为这个名字属于系统而发不出去，发不出去不要紧）"
  $K "lipc-send-event com.lab126.kaf SyncMyKindle 2>&1; echo rc=\$?; sleep 25; tail -n 5 /mnt/us/claude/agent.log; cat /tmp/claude-sync.result 2>&1"
else
  echo "--- 屏幕状态是 $st（你可能正在用），不在你眼前画测试条；等你自己点一次同步时看效果"
fi
echo "--- 步骤 544：跑一次同步，取新规格的封面缩略图"
$K "sh /mnt/us/claude/sync.sh; cat /tmp/claude-sync.result; tail -n 8 /mnt/us/claude/agent.log; cat /mnt/us/claude/thumbs.done; sqlite3 /var/local/cc.db \"select p_thumbnail from Entries where p_location like '/mnt/us/documents/NAS/%'\" | while read t; do ls -la \"\$t\"; done"
[ "$had" = none ] && $K "rm -f /mnt/us/claude/keep-wifi; ls /mnt/us/claude/keep-wifi 2>&1"
echo "$(date '+%F %T') 完成"
