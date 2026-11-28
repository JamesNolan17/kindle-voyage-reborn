#!/bin/sh
# 从 NAS 取一个文件：fetch.sh 路径 存到哪。先走家里局域网；连不上（不在家）才启动 Tailscale，走它的本机代理。
# 环境变量 FORCE_TS=1 = 跳过局域网，只走 Tailscale（测试用）。
D=/mnt/us/claude; T=$D/tailscale; LAN=http://192.168.1.2:8490; TS=http://100.93.205.123:8490
# 步骤 545：不在家时每取一个文件都要先白等 6 秒局域网超时，一次同步十来个文件就是一分多钟。
# 现在：局域网没取到时，用一个一定存在的小文件（hold.txt）判断是"这个文件不存在"还是"根本不在家"——
#   在家：直接返回失败（以前会为一个不存在的文件去启动 Tailscale）；不在家：记 5 分钟，这期间直接走 Tailscale。
if [ "${FORCE_TS:-0}" != 1 ] && [ -z "$(find /tmp/claude-away -mmin -5 2>/dev/null)" ]; then
  wget -q -T 6 -O "$2" "$LAN/$1" 2>/dev/null && [ -s "$2" ] && exit 0
  if wget -q -T 4 -O /dev/null "$LAN/hold.txt" 2>/dev/null; then exit 1; else touch /tmp/claude-away; fi
fi
[ -x $T/start.sh ] || exit 1
sh $T/start.sh >/dev/null 2>&1
i=0; while [ $i -lt 25 ]; do $T/tailscale --socket=/tmp/tailscaled.sock status >/dev/null 2>&1 && break; sleep 1; i=$((i+1)); done
http_proxy=http://127.0.0.1:1056 wget -q -T 25 -O "$2" "$TS/$1" 2>/dev/null && [ -s "$2" ]
