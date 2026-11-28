#!/bin/bash
# 步骤 552：Kindle 重新联网的第一时间（由 kindle-when-online 调用）：先取证，再做两件确定安全的事。不重启小管家，不动界面。
K=~/nas-admin/bin/kindle-ssh; O=~/nas-admin/kindle-rescue/contact-$(date +%Y%m%d-%H%M%S); mkdir -p $O
$K 'echo "== 状态 $(date "+%F %T")"
echo "wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable 2>&1) wifid.enable=$(lipc-get-prop com.lab126.wifid enable 2>&1) cmState=$(lipc-get-prop com.lab126.wifid cmState 2>&1)"
echo "disableInterfaces=[$(lipc-hash-prop -n com.lab126.cmd disableInterfaces 2>&1 | tr -d "\t" | tr "\n" " ")]"
echo "屏幕=$(lipc-get-prop com.lab126.powerd state 2>&1) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp 2>&1) 电量=$(lipc-get-prop com.lab126.powerd battLevel 2>&1) 充电=$(lipc-get-prop com.lab126.powerd isCharging 2>&1)"
echo "界面进程：cvm=$(ps | grep -c "[c]vm") pillow=$(ps | grep -c "[p]illow") Xorg=$(ps | grep -c "[X]org")"
echo "开机到现在：$(cat /proc/uptime | cut -d" " -f1) 秒"; df -h /var/local /mnt/us | tail -n 2
echo "== 小管家日志（最后 40 行）"; tail -n 40 /mnt/us/claude/agent.log
echo "== 小管家进程"; cat /tmp/claude-agent.pid; ps -o pid,ppid,pgid,args | grep -E "agent.sh|lipc-wait|tailscaled|dropbear" | grep -v grep | cut -c1-140
echo "== 安全动作"
echo airplane > /mnt/us/claude/wifi-off-mode; echo "wifi-off-mode=$(cat /mnt/us/claude/wifi-off-mode)"
echo "{wifi=(0)}" | lipc-hash-prop com.lab126.cmd disableInterfaces >/dev/null 2>&1; echo "disableInterfaces=[$(lipc-hash-prop -n com.lab126.cmd disableInterfaces 2>&1 | tr -d "\t" | tr "\n" " ")]"
touch /mnt/us/claude/keep-wifi' > $O/state.txt 2>&1
$K "cat /var/log/messages" > $O/messages-current.txt 2>/dev/null
$K 'for f in $(ls -t /var/local/log/messages_*.gz 2>/dev/null | head -n 6); do zcat $f; done' > $O/messages-rotated.txt 2>/dev/null
$K "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null | gzip -c" > $O/screen.gz 2>/dev/null
ls -la $O; cat $O/state.txt | cut -c1-200
