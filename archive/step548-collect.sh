#!/bin/bash
# 步骤 548：用户在"只停用 Wi-Fi 接口"的状态下点了同步之后，取回当时的记录和一张屏幕。由 kindle-when-online 调用（只读）。
K=~/nas-admin/bin/kindle-ssh; O=~/nas-admin/agent/work/tmp/kindle-shots; mkdir -p $O
$K 'echo "== 小管家日志"; tail -n 14 /mnt/us/claude/agent.log
echo "== 状态"; echo "wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) wifid.enable=$(lipc-get-prop com.lab126.wifid enable) cmState=$(lipc-get-prop com.lab126.wifid cmState) 屏幕=$(lipc-get-prop com.lab126.powerd state) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp) 充电=$(lipc-get-prop com.lab126.powerd isCharging) 电量=$(lipc-get-prop com.lab126.powerd battLevel)"
lipc-hash-prop -n com.lab126.cmd disableInterfaces | tr -d "\t" | tr "\n" " "; echo
echo "== 系统日志：弹窗 / 同步事件 / 飞行模式（最近 25 行）"; grep -i -E "show-system-alert|SyncMyKindle.*Event sent|Toggling airplane|wifi_wizard|WifiWizard|interfaceChange|statechange" /var/log/messages | tail -n 25 | cut -c1-200'
$K "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null | gzip -c" > $O/step548-after-sync.gz; ls -la $O/step548-after-sync.gz
