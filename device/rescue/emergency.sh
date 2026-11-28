#!/bin/sh
# 救援版开机钩子（步骤 552）。放在 Kindle 用户分区根目录，替换平时那个 emergency.sh；每次开机在界面就绪时由越狱环境执行一次。
# 背景：2026-11-26 下午把"关 Wi-Fi"换成了"停用 Wi-Fi 接口"之后，Kindle 重启后只有空白屏 / 锁屏图，进不了界面。
# 这个钩子做三件事，全部在后台，立刻返回，不会拖住开机：
#   1. 取证：修之前的无线状态、进程、磁盘、系统日志、屏幕画面，存到 /mnt/us/claude/rescue/（插 USB 就能读）
#   2. 修复：把 Wi-Fi 接口重新启用、无线总开关打开；把小管家的关 Wi-Fi 方式改回飞行模式；两小时内不自动关 Wi-Fi
#   3. 启动昨晚真实重启验证过的那一版小管家（agent.sh.pre-step543），让 NAS 上的 Claude 能连进来接手
# 撤掉：删除这个文件即可（那样 Kindle 上不再有任何开机自启的东西）。
D=/mnt/us/claude; R=$D/rescue
mkdir -p $R
(
  exec >> $R/rescue.log 2>&1
  echo "===== 救援钩子开始 $(date '+%F %T') ====="
  snap() {
    echo "--- $1 $(date '+%T')"
    echo "  wirelessEnable=$(lipc-get-prop com.lab126.cmd wirelessEnable 2>&1) wifid.enable=$(lipc-get-prop com.lab126.wifid enable 2>&1) cmState=$(lipc-get-prop com.lab126.wifid cmState 2>&1)"
    echo "  disableInterfaces=[$(lipc-hash-prop -n com.lab126.cmd disableInterfaces 2>&1 | tr -d '\t' | tr '\n' ' ')]"
    echo "  屏幕=$(lipc-get-prop com.lab126.powerd state 2>&1) 前台=$(lipc-get-prop com.lab126.appmgrd activeApp 2>&1) 电量=$(lipc-get-prop com.lab126.powerd battLevel 2>&1) 充电=$(lipc-get-prop com.lab126.powerd isCharging 2>&1)"
    echo "  界面进程：cvm=$(ps | grep -c '[c]vm') pillow=$(ps | grep -c '[p]illow') Xorg=$(ps | grep -c '[X]org') awesome=$(ps | grep -c '[a]wesome')"
    dd if=/dev/fb0 of=$R/screen-$2.raw bs=1088 count=1448 2>/dev/null
  }
  snap "修复之前" 1-before
  ps > $R/ps-before.txt 2>&1
  df -h > $R/df.txt 2>&1
  cp /var/log/messages $R/messages-before.txt 2>/dev/null
  for f in $(ls -t /var/local/log/messages_*.gz 2>/dev/null | head -n 4); do cp $f $R/ 2>/dev/null; done      # 上一次开机（出事那次）的系统日志
  ls -la /var/local /var/local/system > $R/varlocal.txt 2>&1
  [ -f /tmp/wifid.err ] && cp /tmp/wifid.err $R/ 2>/dev/null

  echo "--- 修复 $(date '+%T')"
  echo '{wifi=(0)}' | lipc-hash-prop com.lab126.cmd disableInterfaces; echo "  启用 Wi-Fi 接口：返回 $?"
  lipc-set-prop com.lab126.cmd wirelessEnable 1; echo "  打开无线总开关：返回 $?"
  echo airplane > $D/wifi-off-mode
  touch $D/keep-wifi
  sleep 45
  snap "修复之后 45 秒" 2-after45s
  cp /var/log/messages $R/messages-after.txt 2>/dev/null

  A=$D/agent.sh.pre-step543; [ -f $A ] || A=$D/agent.sh.pre-step547; [ -f $A ] || A=$D/agent.sh
  echo "--- 启动小管家 $A $(date '+%T')"
  setsid sh $A >/dev/null 2>&1 &
  sleep 120
  snap "三分钟后" 3-after3min
  echo "  小管家进程：$(cat /tmp/claude-agent.pid 2>/dev/null)；它的日志最后几行："; tail -n 5 $D/agent.log
  echo "===== 救援钩子结束 $(date '+%F %T') ====="
) &
exit 0
