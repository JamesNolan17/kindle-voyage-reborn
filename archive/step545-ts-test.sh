#!/bin/bash
# 步骤 545：等 Kindle 连上手机热点（不在家里网段）后，经 Tailscale 登录并测试同步。普通用户在 NAS 上跑，最多等 25 分钟。只读 + 跑一次同步，不改设置。
K=~/nas-admin/bin/kindle-ssh; TS=/var/packages/Tailscale/target/bin/tailscale; O=~/nas-admin/agent/work/tmp/kindle-shots
end=$(( $(date +%s) + 1500 )); n=0
while :; do
  [ $(date +%s) -ge $end ] && { echo "$(date '+%T') 25 分钟内没等到 Kindle 出现在外网"; $TS status 2>&1 | grep kindle; exit 3; }
  a=$(KINDLE_IP=100.87.231.2 $K "ip -4 addr show wlan0 | grep -o 'inet [0-9.]*'" 2>/dev/null)
  n=$((n+1)); [ $((n % 10)) -eq 1 ] && echo "$(date '+%T') 第 $n 次探测：${a:-连不上}"
  case "$a" in ""|"inet 192.168.1."*) sleep 6 ;; *) break ;; esac
done
echo "$(date '+%T') Kindle 在外网了：$a"
$TS status 2>&1 | grep kindle
$TS ping --c 3 --timeout 5s 100.87.231.2 2>&1 | tail -n 3
KINDLE_IP=100.87.231.2 $K "date +%T; ip route | grep default; lipc-get-prop com.lab126.wifid cmState; lipc-get-prop com.lab126.powerd battLevel; wget -q -T 6 -O /dev/null http://192.168.1.2:8490/dash.txt && echo 局域网地址能通 || echo 局域网地址不通（符合预期）; echo --- 经 Tailscale 取数据; sh /mnt/us/claude/fetch.sh dash.txt /tmp/ts-test-dash.txt; echo fetch=\$? \$(wc -c < /tmp/ts-test-dash.txt) 字节; echo --- 跑一次完整同步; sh /mnt/us/claude/sync.sh; cat /tmp/claude-sync.result; tail -n 8 /mnt/us/claude/agent.log"
echo "--- NAS 上 Tailscale 地址那个服务的访问记录"
grep "100.87.231.2" ~/nas-admin/logs/kindle-feed-http.log | tail -n 6
KINDLE_IP=100.87.231.2 $K "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null" > $O/ts-test-screen.raw; ls -la $O/ts-test-screen.raw
echo 192.168.1.155 > ~/nas-admin/state/kindle/last_ip
echo "$(date '+%T') 完成"
