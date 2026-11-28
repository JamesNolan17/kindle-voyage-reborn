#!/bin/sh
# 把一个文件交给 NAS（步骤 543）：push.sh 本地文件 名字 [最长秒数=30]     名字只有 clippings.txt、status.json、kindle-data.tgz（步骤 583）会被 NAS 接受。
# 先走家里局域网；连不上（不在家）才启动 Tailscale，走它的本机代理。
D=/mnt/us/claude; T=$D/tailscale; LAN=http://192.168.1.2:8490; TS=http://100.93.205.123:8490
[ -s "$1" ] && [ -n "$2" ] || exit 1
M=30; case "${3:-}" in ''|*[!0-9]*) ;; *) M=$3 ;; esac            # 步骤 583：备份包比剪贴大，调用时给长一点的时限
if [ -z "$(find /tmp/claude-away -mmin -5 2>/dev/null)" ]; then      # fetch.sh 刚判断过"不在家"的话，不再等局域网超时
  code=$(curl -s --connect-timeout 6 -m $M -H "Expect:" -o /dev/null -w '%{http_code}' -T "$1" "$LAN/up/$2" 2>/dev/null)
  [ "$code" = 200 ] && exit 0
fi
[ -x $T/start.sh ] || exit 1
sh $T/start.sh >/dev/null 2>&1
i=0; while [ $i -lt 25 ]; do $T/tailscale --socket=/tmp/tailscaled.sock status >/dev/null 2>&1 && break; sleep 1; i=$((i+1)); done
code=$(curl -s -x http://127.0.0.1:1056 -m $((M * 2)) -H "Expect:" -o /dev/null -w '%{http_code}' -T "$1" "$TS/up/$2" 2>/dev/null)
[ "$code" = 200 ]
