#!/bin/bash
# 步骤 548：重启小管家时我的连接断了（怀疑 Tailscale 进程和小管家同组、被一起结束）。重新连上后只读核对。由 kindle-when-online 调用。
K=~/nas-admin/bin/kindle-ssh
$K 'echo "== 小管家"; cat /tmp/claude-agent.pid; ps -o pid,ppid,pgid,args | grep -E "agent.sh|lipc-wait|tailscaled" | grep -v grep | cut -c1-150
echo "== 状态"; echo "wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) wifid.enable=$(lipc-get-prop com.lab126.wifid enable) cmState=$(lipc-get-prop com.lab126.wifid cmState) 屏幕=$(lipc-get-prop com.lab126.powerd state) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp) 充电=$(lipc-get-prop com.lab126.powerd isCharging) 电量=$(lipc-get-prop com.lab126.powerd battLevel) preventScreenSaver=$(lipc-get-prop com.lab126.powerd preventScreenSaver)"
lipc-hash-prop -n com.lab126.cmd disableInterfaces | tr -d "\t" | tr "\n" " "; echo
echo "== 小管家日志"; tail -n 10 /mnt/us/claude/agent.log
echo "== tailscale/start.sh"; cat /mnt/us/claude/tailscale/start.sh
rm -f /mnt/us/claude/exp548-S?.raw /mnt/us/claude/exp548b-screen.raw'
