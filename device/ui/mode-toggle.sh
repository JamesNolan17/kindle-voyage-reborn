#!/bin/sh
# 切换阅读模式（步骤 616 从 btn-koreader.sh 里挪出来）。**必须以 root 运行**——由看守 mode-watch.sh 在看到 /tmp/claude-k-now 时调用。
# 为什么挪：顶栏按钮的脚本是系统以普通身份启动的，写不了屏幕（提示条画不出来——用户点了 K 看不到任何提示就是这个原因），
# 也读不了别的进程打开的文件（判断"现在开着哪本书"要用）。和"同步"按钮一样：按钮只留记号，真正的活交给 root 的常驻进程。
#   KOReader 模式：在原生书架上点一本 AZW3，自动改用 KOReader 打开
#   原生模式    ：点书照常用原生阅读器打开
D=/mnt/us/claude
# 提示条：刚从 KOReader 退出时主页会被重画一遍（ko-after.sh，期间有 /tmp/claude-redraw-busy），等它完了再画，不然会被盖掉（步骤 615）
say() { ( setsid sh -c "n=0; while [ -f /tmp/claude-redraw-busy ] && [ \$n -lt 15 ]; do sleep 1; n=\$((n + 1)); done; sh $D/toast.sh keep \"$1\" 5" >/dev/null 2>&1 < /dev/null & ); }
cur=$(cat $D/reader-mode 2>/dev/null)
if [ "$cur" = koreader ]; then new=native; else new=koreader; fi
echo $new > $D/reader-mode.tmp && mv $D/reader-mode.tmp $D/reader-mode
echo "$(date "+%F %T") 阅读模式 → $new" >> $D/agent.log
sh $D/state-sync.sh                               # 模式变了：点 AZW3 由谁来开、顶栏 K 的徽标都跟着变（步骤 622、624；步骤 632 收成一个入口）
if [ $new = koreader ]; then
  # 正开着一本书时切到 KOReader 模式：这本书立刻换到 KOReader 里接着看
  if [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.reader ]; then
    book=$(sh $D/mode-watch.sh current-book)
    case "$book" in *.azw3) [ -f "$book" ] && {
      : > /tmp/claude-ko-launching
      # 步骤 624：走接管程序这条路（和主页点书同一条，能用上藏在后台的 KOReader）；它用不了时才走脚本启动器的老路
      if [ -s /var/local/claude/open-app.lua ] && [ ! -f $D/no-open-app ]; then lipc-set-prop com.lab126.appmgrd start "app://com.claude.open$book?why=native"; exit 0; fi
      exec sh $D/ko-launch.sh "$book" native; } ;; esac     # 记号：告诉看守"KOReader 正在起来，别再换一次"
  fi
  say "KOReader 模式：点书用 KOReader 打开（再点 K 换回原生）"
else
  say "原生模式：点书用原生阅读器打开（再点 K 换成 KOReader）"
fi
