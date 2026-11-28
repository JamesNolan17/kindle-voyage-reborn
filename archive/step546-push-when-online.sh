#!/bin/bash
# 步骤 546：等 Kindle 下次能连上（在家走局域网，不在家走 Tailscale），把 toast.sh、sync.sh 推过去并跑一次同步。
# 普通用户在 NAS 上跑，最多等 115 分钟。不改任何设置。
K=~/nas-admin/bin/kindle-ssh; W=~/nas-admin/agent/work/homelab/nas/kindle
end=$(( $(date +%s) + 6900 )); n=0
while :; do
  [ $(date +%s) -ge $end ] && { echo "$(date '+%T') 115 分钟内 Kindle 没上线，没推成"; exit 3; }
  for ip in 100.87.231.2 192.168.1.155; do
    if KINDLE_IP=$ip $K "echo up" 2>/dev/null | grep -q up; then export KINDLE_IP=$ip; break 2; fi
  done
  n=$((n+1)); [ $((n % 30)) -eq 1 ] && echo "$(date '+%T') 第 $n 次探测：还没上线"
  sleep 8
done
echo "$(date '+%T') 连上了（$KINDLE_IP）"
for f in toast.sh sync.sh; do cat $W/$f | $K "cat > /mnt/us/claude/$f.new && mv /mnt/us/claude/$f.new /mnt/us/claude/$f && md5sum /mnt/us/claude/$f"; md5sum $W/$f; done
$K "rm -f /tmp/toast-test.sh; sh /mnt/us/claude/sync.sh; cat /tmp/claude-sync.result; tail -n 4 /mnt/us/claude/agent.log; md5sum /mnt/us/system/thumbnails/thumbnail_b647cd47*; lipc-get-prop com.lab126.powerd state; lipc-get-prop com.lab126.appmgrd activeApp; lipc-get-prop com.lab126.powerd battLevel"
echo 192.168.1.155 > ~/nas-admin/state/kindle/last_ip
echo "$(date '+%T') 完成"
