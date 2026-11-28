#!/bin/bash
# 步骤 548 第一阶段（只读）：摸清 Kindle 的无线是怎么开关的、电流从哪读、点同步时系统做了什么。由 kindle-when-online -k 调用。
K=~/nas-admin/bin/kindle-ssh
$K 'echo "== 状态"; date "+%F %T"; for p in state isCharging battLevel preventScreenSaver; do echo "$p=$(lipc-get-prop com.lab126.powerd $p 2>&1)"; done; echo "wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable)"; echo "cmState=$(lipc-get-prop com.lab126.wifid cmState)"
echo "== 电池读数"; for d in /sys/class/power_supply/*; do echo "[$d]"; for f in current_now current_avg voltage_now capacity status charge_now charge_full; do [ -f $d/$f ] && echo "  $f=$(cat $d/$f 2>&1)"; done; done
echo "== lipc wifid"; lipc-probe -v com.lab126.wifid 2>&1 | cut -c1-200
echo "== lipc cmd"; lipc-probe -v com.lab126.cmd 2>&1 | cut -c1-200
echo "== upstart 任务"; initctl list 2>/dev/null | grep -i -E "wifi|wpa|cmd|wan|net|dhcp|ath|ar6"
echo "== upstart 配置文件"; ls /etc/upstart | grep -i -E "wifi|wpa|cmd|wan|ath|ar6|network"
echo "== wifid.conf"; cat /etc/upstart/wifid.conf 2>/dev/null | head -n 80
echo "== 模块"; lsmod 2>/dev/null
echo "== 进程"; ps | grep -i -E "wifi|wpa|dhcp|cmd|udhcp" | grep -v grep
echo "== rfkill"; ls /sys/class/rfkill/ 2>&1; for r in /sys/class/rfkill/*; do echo "$r $(cat $r/name 2>/dev/null) state=$(cat $r/state 2>/dev/null)"; done
echo "== 网卡"; ifconfig wlan0 2>&1 | head -n 4; iwconfig wlan0 2>&1 | head -n 8
echo "== 相关脚本"; ls /usr/sbin /usr/bin /usr/local/bin /opt 2>/dev/null | grep -i -E "wifi|wlan|ar6|ath|wmi|rfkill" 
echo "== 小管家日志（最近 25 行）"; tail -n 25 /mnt/us/claude/agent.log
echo "== 系统日志里和飞行模式 / 同步有关的（最近 60 行）"; { for f in $(ls -tr /var/local/log/messages_* 2>/dev/null | tail -n 2); do zcat $f 2>/dev/null; done; cat /var/log/messages; } | grep -i -E "airplane|flightmode|wirelessEnable|SyncMyKindle|wirelessOn|AlertDialog|pillowAlert|wifiPopup|radio" | grep -v -E "tmd\[|claude" | tail -n 60 | cut -c1-260'
