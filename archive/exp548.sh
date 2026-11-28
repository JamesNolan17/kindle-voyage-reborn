#!/bin/sh
# 步骤 548 实验（在 Kindle 上独立运行，约 6 分钟，自己恢复原状）：比较三种状态下的耗电和系统表现
#   S0 Wi-Fi 连着待机    S1 飞行模式（无线总开关 wirelessEnable=0）    S2 "假装开着"（总开关=1，但 wifid 的 enable=0）
# 只改运行时状态，不写任何开机生效的东西。结束（或 10 分钟看门狗到点）时恢复：wifid enable=1、wirelessEnable=1。
L=/mnt/us/claude/exp548.log; B=/sys/class/power_supply/max77696-battery
exec >> $L 2>&1
echo "===== 实验开始 $(date '+%F %T')  原始值：wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) wifid.enable=$(lipc-get-prop com.lab126.wifid enable) preventScreenSaver=$(lipc-get-prop com.lab126.powerd preventScreenSaver)"
restore() {
  lipc-set-prop com.lab126.wifid enable 1 2>/dev/null
  lipc-set-prop com.lab126.cmd wirelessEnable 1 2>/dev/null
  echo "$(date '+%T') 已恢复：wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) wifid.enable=$(lipc-get-prop com.lab126.wifid enable)"
}
( sleep 600; echo "$(date '+%T') 看门狗到点"; restore ) & WD=$!
wait_conn() { i=0; while [ $i -lt ${1:-50} ]; do [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" = CONNECTED ] && return 0; sleep 1; i=$((i+1)); done; return 1; }
info() {
  echo "  wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable 2>&1) wifid.enable=$(lipc-get-prop com.lab126.wifid enable 2>&1) cmState=$(lipc-get-prop com.lab126.wifid cmState 2>&1) 屏幕=$(lipc-get-prop com.lab126.powerd state) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp) 前灯=$(lipc-get-prop com.lab126.powerd flIntensity)"
  echo "  驱动模块=$(lsmod | grep -c ath6kl_sdio) wpa_supplicant=$(ps | grep -c '[w]pa_supplicant') udhcpc=$(ps | grep -c '[u]dhcpc') 任务：$(initctl status wifim 2>&1 | tr '\n' ' ') $(initctl status wifis 2>&1 | tr '\n' ' ')"
  echo "  网卡：$(ifconfig wlan0 2>&1 | sed -n 3p | sed 's/^ *//')"
}
measure() { # measure 名字 秒数：每秒读一次电流（负数=放电，单位 mA），给出中位数、平均、最小最大；同时数这段时间系统日志新增了多少行（越多说明后台越折腾）
  n0=$(wc -l < /var/log/messages); t0=$(date +%s); : > /tmp/exp-cur.txt; st=""
  while [ $(( $(date +%s) - t0 )) -lt $2 ]; do cat $B/current_now >> /tmp/exp-cur.txt; st="$st$(lipc-get-prop com.lab126.powerd state | cut -c1)"; sleep 1; done
  n1=$(wc -l < /var/log/messages)
  sort -n /tmp/exp-cur.txt | awk -v name="$1" '{ a[NR] = $1; s += $1 } END { printf "  [%s] 样本 %d  中位数 %d mA  平均 %.1f mA  范围 %d ~ %d\n", name, NR, a[int((NR + 1) / 2)], s / NR, a[1], a[NR] }'
  echo "  [$1] 这段时间系统日志新增 $((n1 - n0)) 行，其中无线相关 $(tail -n $((n1 - n0 + 1)) /var/log/messages | grep -c -i -E 'wifid|wpa_supp|cmd\[|ath6kl|wlan')；屏幕状态序列（a=亮 s=屏保）：$(echo $st | sed 's/\(.\)\1*/\1/g')"
  echo "  [$1] 电量计的平均电流 current_avg=$(cat $B/current_avg) mA  电压=$(cat $B/voltage_now)"
}
shot() { dd if=/dev/fb0 of=/mnt/us/claude/exp548-$1.raw bs=1088 count=110 2>/dev/null; }

sleep 25                                   # 等 Claude 的 SSH 断开、网络安静下来
echo "--- S0 Wi-Fi 连着待机 $(date '+%T')"; info; shot S0; measure S0 60

echo "--- S1 飞行模式 $(date '+%T')"
lipc-set-prop com.lab126.cmd wirelessEnable 0; sleep 20; info; shot S1; measure S1 60

echo "--- S2 假装开着：先正常打开并连上，再把 wifid 的 enable 设成 0  $(date '+%T')"
lipc-set-prop com.lab126.cmd wirelessEnable 1; wait_conn 50 && echo "  连上了，用时到 $(date '+%T')" || echo "  50 秒没连上"
lipc-set-prop com.lab126.wifid enable 0; echo "  设 enable=0 返回 $?"; sleep 20; info; shot S2; measure S2 60
echo "  再量一分钟，看它会不会自己折腾"; measure S2b 60; info
echo "  S2 期间 wifid / cmd 的日志（最后 12 行）："; grep -i -E "wifid|cmd\[" /var/log/messages | tail -n 12 | cut -c1-200

echo "--- 恢复，并量一下从 enable=0 回到连上要多久 $(date '+%T')"
t=$(date +%s); lipc-set-prop com.lab126.wifid enable 1; lipc-set-prop com.lab126.cmd wirelessEnable 1
wait_conn 60 && echo "  重新连上用了 $(( $(date +%s) - t )) 秒" || echo "  60 秒没连上"
kill $WD 2>/dev/null; restore; info
echo "===== 实验结束 $(date '+%F %T')"
