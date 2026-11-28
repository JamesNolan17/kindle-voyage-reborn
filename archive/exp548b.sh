#!/bin/sh
# 步骤 548 实验二（Kindle 上独立运行，约 4 分钟，自己恢复）：试"只停用 Wi-Fi 接口、不进飞行模式"——
# 无线管理服务 cmd 有个 disableInterfaces 属性（wan / wifi 各一个 0/1），和飞行模式的总开关 wirelessEnable 是分开的。
# 只改运行时状态。结束或 5 分钟看门狗到点时恢复：disableInterfaces wifi=0、wirelessEnable=1。
L=/mnt/us/claude/exp548b.log; B=/sys/class/power_supply/max77696-battery
exec >> $L 2>&1
rd() { lipc-hash-prop -n com.lab126.cmd disableInterfaces 2>&1 | tr -d '\t' | tr '\n' ' '; }
echo "===== 实验二开始 $(date '+%F %T')  原始：wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) disableInterfaces=[$(rd)]"
restore() {
  echo '{wifi=(0), wan=(0)}' | lipc-hash-prop com.lab126.cmd disableInterfaces >/dev/null 2>&1
  lipc-set-prop com.lab126.cmd wirelessEnable 1 2>/dev/null
  echo "$(date '+%T') 已恢复：wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable) disableInterfaces=[$(rd)]"
}
( sleep 300; echo "$(date '+%T') 看门狗到点"; restore ) & WD=$!
wait_conn() { i=0; while [ $i -lt ${1:-60} ]; do [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" = CONNECTED ] && return 0; sleep 1; i=$((i+1)); done; return 1; }
info() {
  echo "  wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable 2>&1) wifid.enable=$(lipc-get-prop com.lab126.wifid enable 2>&1) cmState=$(lipc-get-prop com.lab126.wifid cmState 2>&1) activeInterface=$(lipc-get-prop com.lab126.cmd activeInterface 2>&1) disableInterfaces=[$(rd)]"
  echo "  屏幕=$(lipc-get-prop com.lab126.powerd state) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp) 驱动模块=$(lsmod | grep -c ath6kl_sdio) wpa_supplicant=$(ps | grep -c '[w]pa_supplicant') udhcpc=$(ps | grep -c '[u]dhcpc') wifim：$(initctl status wifim 2>&1 | tr '\n' ' ') wifis：$(initctl status wifis 2>&1 | tr '\n' ' ')"
  echo "  网卡：$(ifconfig wlan0 2>&1 | sed -n 3p | sed 's/^ *//')"
}
measure() {
  n0=$(wc -l < /var/log/messages); t0=$(date +%s); : > /tmp/exp-cur.txt
  while [ $(( $(date +%s) - t0 )) -lt $2 ]; do cat $B/current_now >> /tmp/exp-cur.txt; sleep 1; done
  n1=$(wc -l < /var/log/messages)
  sort -n /tmp/exp-cur.txt | awk -v name="$1" '{ a[NR] = $1; s += $1 } END { printf "  [%s] 样本 %d  中位数 %d mA  平均 %.1f mA  范围 %d ~ %d\n", name, NR, a[int((NR + 1) / 2)], s / NR, a[1], a[NR] }'
  echo "  [$1] 系统日志新增 $((n1 - n0)) 行，其中无线相关 $(tail -n $((n1 - n0 + 1)) /var/log/messages | grep -c -i -E 'wifid|wpa_supp|cmd\[|ath6kl|wlan')"
}
sleep 20
echo "--- 设 disableInterfaces 的 wifi=1（依次试几种写法，读回来是 1 就停）$(date '+%T')"
n0=$(wc -l < /var/log/messages)
for v in '{wifi=(1)}' '{wifi=(1), wan=(0)}' '{"wifi"=(1)}' '{wifi="1"}'; do
  out=$(echo "$v" | lipc-hash-prop com.lab126.cmd disableInterfaces 2>&1 | tr -d '\t' | tr '\n' ' '); echo "  写法 $v → 返回 [$out] 读回 [$(rd)]"
  rd | grep -q "wifi = (1)" && break
done
sleep 20; info
echo "  这 20 秒里 cmd / wifid 说了什么："; tail -n $(( $(wc -l < /var/log/messages) - n0 + 1 )) /var/log/messages | grep -i -E "cmd\[|wifid\[|Airplane|wirelessEnable" | tail -n 14 | cut -c1-210
dd if=/dev/fb0 of=/mnt/us/claude/exp548b-screen.raw bs=1088 count=1448 2>/dev/null
measure 停用接口 60
info
echo "--- 恢复 $(date '+%T')"
t=$(date +%s); echo '{wifi=(0), wan=(0)}' | lipc-hash-prop com.lab126.cmd disableInterfaces >/dev/null 2>&1
wait_conn 60 && echo "  重新连上用了 $(( $(date +%s) - t )) 秒" || echo "  60 秒没连上"
kill $WD 2>/dev/null; restore; info
echo "===== 实验二结束 $(date '+%F %T')"
