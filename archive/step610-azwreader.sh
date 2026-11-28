#!/bin/bash
# 步骤 610：给 KOReader 装 azwreader 插件（让它直接读 AZW3），不开界面先把 Kindle 上每本书解一遍；全部通过才把 KOReader 的书架改回原生的书目录。
# 由 kindle-when-online 调用（KINDLE_IP 已设）。不碰屏幕、不启动 KOReader、不动原生的书和记录、不删 EPUB 文件夹。
# 退出码：0 = 装好、测过、书架已改；10 = 装好、测过，但 KOReader 一直开着没法改书架；其余 = 没成（看输出）。
K=~/nas-admin/bin/kindle-ssh; R=~/nas-admin/agent/work/homelab/nas/kindle/koreader; P=/mnt/us/koreader/plugins
k() { timeout ${T:-120} $K "$@"; }
cd $R/azwreader.koplugin && md5sum -c --quiet ../azwreader.md5 || { echo "仓库里的插件文件和清单对不上，不装"; exit 2; }
echo "== 装插件"
tar cf - -C $R azwreader.koplugin | k "rm -rf $P/azwreader.koplugin.new && mkdir -p $P/azwreader.koplugin.new && tar xf - -C $P/azwreader.koplugin.new && cd $P/azwreader.koplugin.new/azwreader.koplugin && md5sum *" > /tmp/step610.$$.md5 || { echo 传不上去; exit 3; }
cmp -s <(sort /tmp/step610.$$.md5) <(sort $R/azwreader.md5) || { echo "传上去的文件指纹不对"; cat /tmp/step610.$$.md5; rm -f /tmp/step610.$$.md5; k "rm -rf $P/azwreader.koplugin.new"; exit 4; }
rm -f /tmp/step610.$$.md5
k "rm -rf $P/azwreader.koplugin && mv $P/azwreader.koplugin.new/azwreader.koplugin $P/azwreader.koplugin && rmdir $P/azwreader.koplugin.new && ls $P/azwreader.koplugin | wc -l" || { echo 没装成; exit 5; }
echo "== 冒烟测试：逐本解包（不开界面）"
k "cat > /tmp/azw-smoke.lua" < $R/azw-smoke.lua || exit 6
T=900 k 'cd /mnt/us/koreader && export LD_LIBRARY_PATH=/mnt/us/koreader/libs:$LD_LIBRARY_PATH && ./luajit /tmp/azw-smoke.lua /mnt/us/documents/NAS 2>&1; echo "luajit 退出码 $?"; echo "缓存占用：$(du -sh cache/azwreader 2>/dev/null)"; for d in cache/azwreader/*/; do echo "$(grep -o 撒哈拉 $d/book.html | wc -l) 处“撒哈拉”，$(grep -o 的 $d/book.html | wc -l) 个“的”：$d"; done; df -h /mnt/us | tail -1' | tee /tmp/step610.$$.smoke
grep -q "^SMOKE total=[1-9][0-9]* bad=0$" /tmp/step610.$$.smoke && grep -q "^luajit 退出码 0$" /tmp/step610.$$.smoke; ok=$?; rm -f /tmp/step610.$$.smoke
[ $ok = 0 ] || { echo "冒烟测试没全过：插件留在 Kindle 上（不影响别的），书架不改"; exit 7; }
echo "== 把 KOReader 的书架改到原生的书目录"
for i in $(seq 1 20); do n=$(k "pidof reader.lua >/dev/null && echo 1 || echo 0" | tr -cd 01); [ "$n" = 0 ] && break; echo "$(date +%T) KOReader 开着，等它退出"; sleep 15; done
[ "$n" = 0 ] || { echo "KOReader 一直开着，书架这次不改"; exit 10; }
k 'cd /mnt/us/koreader && pidof reader.lua >/dev/null && { echo KOReader 又开了，不改; exit 1; }
sed -e "s#^\(    \[\"home_dir\"\] = \).*#\1\"/mnt/us/documents/NAS\",#" -e "s#^\(    \[\"lastdir\"\] = \).*#\1\"/mnt/us/documents/NAS\",#" settings.reader.lua > settings.reader.lua.s610.tmp
r=$(./luajit -e "local t = dofile(\"settings.reader.lua.s610.tmp\"); io.write(tostring(t.home_dir), \"|\", tostring(t.lastdir), \"|\", tostring(t.cre_font), \"|\", tostring(t.language))")
echo "新设置读出来：$r"
case "$r" in "/mnt/us/documents/NAS|/mnt/us/documents/NAS|"*"|zh_CN") ;; *) echo 新设置不对，不换; rm -f settings.reader.lua.s610.tmp; exit 1 ;; esac
[ "$(grep -vc "home_dir\|lastdir" settings.reader.lua)" = "$(grep -vc "home_dir\|lastdir" settings.reader.lua.s610.tmp)" ] || { echo 行数变了，不换; rm -f settings.reader.lua.s610.tmp; exit 1; }
cp -p settings.reader.lua settings.reader.lua.pre-step610 && mv settings.reader.lua.s610.tmp settings.reader.lua && sync
echo "$(date "+%F %T") 步骤 610：装了 azwreader 插件，KOReader 书架改到 /mnt/us/documents/NAS" >> /mnt/us/claude/agent.log
echo FLIP-OK' | tee /tmp/step610.$$.flip
grep -q "^FLIP-OK$" /tmp/step610.$$.flip; ok=$?; rm -f /tmp/step610.$$.flip
[ $ok = 0 ] || { echo "书架没改成"; exit 8; }
echo "全部完成"
