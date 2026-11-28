#!/bin/bash
# 步骤 609：把压感翻页键的三个开关拨回 1。由 kindle-when-online 调用（KINDLE_IP 已设）。只读、写三个系统属性，别的都不碰。
# 起因：步骤 608 我测看守时把 fsrkeypadPrevEnable 设成了 0，用户在原生阅读器里"上一页"键（左右两边上面那个）失灵。
K=~/nas-admin/bin/kindle-ssh
timeout 60 $K '
P="fsrkeypadEnable fsrkeypadPrevEnable fsrkeypadNextEnable"
for p in $P; do echo "改前 $p=$(lipc-get-prop com.lab126.deviced $p)"; done
for p in $P; do lipc-set-prop -i com.lab126.deviced $p 1; done
sleep 2
ok=1; for p in $P; do v=$(lipc-get-prop com.lab126.deviced $p); echo "改后 $p=$v"; [ "$v" = 1 ] || ok=0; done
echo "前台 $(lipc-get-prop com.lab126.appmgrd activeApp)，$(date "+%F %T")"
echo "$(date "+%F %T") 步骤 609：压感键三个开关拨回 1（结果 $ok）" >> /mnt/us/claude/agent.log
[ $ok = 1 ] && echo FSR-OK'
