#!/bin/bash
# Kindle 的数据源（步骤 527）：每 10 分钟生成一次仪表盘数据，并在局域网上开一个只读的小网页服务给 Kindle 取（端口 8490）。
# 2026-11-26（步骤 529）起同时监听 NAS 的 Tailscale 地址 100.93.205.123:8490。
# 普通用户运行：nohup setsid bash ~/nas-admin/bin/kindle_feed.sh &   只提供 ~/nas-admin/kindle-feed 这一个目录（里面的 books 是 ~/Books/Kindle同步 的软链接）。
H=/volume1/homes/JamesNolan17; F=$H/nas-admin/kindle-feed
mkdir -p $F "$H/Books/Kindle同步"; [ -e $F/books ] || ln -s "$H/Books/Kindle同步" $F/books
exec 9>$H/nas-admin/state/kindle/feed-v2.lock; flock -n 9 || exit 0     # 子进程都关掉这个句柄（9>&-），免得主循环被结束后锁还被 sleep 占着
echo $$ > $H/nas-admin/state/kindle/feed.pid
serve() { # serve 地址 记进程号的文件：这个地址上还没人监听 8490 就起一个只读服务
  netstat -tln 2>/dev/null | grep -q "$1:8490 " && return 0
  # 步骤 543：换成自己的小服务——只读提供 $F，另外只收 Kindle 传上来的 /up/clippings.txt 和 /up/status.json（存到 state/kindle/up）
  ( cd $F && exec python3 -u $H/nas-admin/bin/kindle_feed_server.py $F $H/nas-admin/state/kindle/up $1 8490 >> $H/nas-admin/logs/kindle-feed-http.log 2>&1 9>&- ) &
  echo $! > $H/nas-admin/state/kindle/$2
}
serve_sync() { # serve_sync 地址 记进程号的文件：阅读进度同步服务（步骤 554，端口 8491，给手机上的 Readest / KOReader 用）
  netstat -tln 2>/dev/null | grep -q "$1:8491 " && return 0
  ( exec python3 -u $H/nas-admin/bin/kindle_kosync_server.py $H/nas-admin/state/kosync $1 8491 >> $H/nas-admin/logs/kosync-http.log 2>&1 9>&- ) &
  echo $! > $H/nas-admin/state/kindle/$2
}
serve 192.168.1.2 feed-http.pid
n=0
while :; do
  serve 192.168.1.2 feed-http.pid
  ip -4 addr show tailscale0 2>/dev/null | grep -q 100.93.205.123 && serve 100.93.205.123 feed-http-ts.pid   # Tailscale 地址：给不在家的 Kindle 用（访问规则只放行 Kindle）
  serve_sync 192.168.1.2 kosync-http.pid
  ip -4 addr show tailscale0 2>/dev/null | grep -q 100.93.205.123 && serve_sync 100.93.205.123 kosync-http-ts.pid   # 手机不在家时走 Tailscale
  # 每分钟：收新书（Telegram 收件夹、下载目录）、把转好的书送进 Kindle同步、更新清单；每 10 分钟另外重新生成锁屏用的数据
  if [ $((n % 10)) -eq 0 ]; then mode=""; else mode=quick; fi
  python3 $H/nas-admin/bin/ebook_autofix.py >> $H/nas-admin/logs/ebook-autofix.log 2>&1 9>&-            # 新书自动整理：补目录、改脚注（步骤 553）；每本只查一次
  python3 $H/nas-admin/bin/kindle_clippings.py >> $H/nas-admin/logs/kindle-clippings.log 2>&1 9>&-     # 划线归档：来源没变就什么都不做（步骤 543）
  python3 $H/nas-admin/bin/kindle_feed_gen.py $mode >> $H/nas-admin/logs/kindle-feed.log 2>&1 9>&-
  # 每 10 分钟：给没封面或封面太小的书自动找一张（固定来源 + 固定打分，拿不准的不动，记进待选清单）
  [ -z "$mode" ] && python3 $H/nas-admin/bin/ebook_covers.py auto >> $H/nas-admin/logs/ebook-covers.log 2>&1 9>&-
  [ -z "$mode" ] && python3 $H/nas-admin/bin/kindle_kosync_books.py > /dev/null 2>> $H/nas-admin/logs/kosync-books.log 9>&-      # 每 10 分钟：更新"文件指纹 → 哪本书"的对照表（步骤 554）
  n=$((n + 1)); sleep 60 9>&-
done
