#!/bin/bash
# Kindle Voyage 重装脚本（步骤 580）。在 NAS 上以普通用户运行；Kindle 要已经越狱、能用 ~/nas-admin/bin/kindle-ssh 连上。
# 配套的说明在 install/重装手册.md（机主本人的恢复手册）和 docs/install.md（给别人看的安装说明），先读那个。
#
#   install.sh check                  只读：Kindle 上我放的每个文件和仓库里的是不是同一份；各项改动现在是否生效
#   install.sh restore 备份.tar [要一起恢复的部分…]
#                                     从整机备份里把 /mnt/us/claude 和开机钩子恢复到 Kindle，传完逐个文件核对指纹。可加：
#                                     fonts（你装的字体）、documents（书、划线、阅读进度）、koreader-settings（KOReader 的设置和统计）
#                                     演练（不动现有文件）：RESTORE_ROOT=/mnt/us/restore-test install.sh restore 备份.tar
#   install.sh data 数据备份.tgz      把一份"个人数据备份"（NAS ~/nas-admin/archive/kindle-voyage/data/kindle-data-*.tgz，充电时自动传上来的，步骤 583）
#                                     里的划线和阅读位置（*.sdr）、我的剪贴、KOReader 设置、阅读时长放回 Kindle，传完逐个文件核对。
#                                     包里的数据库快照（书架库等）不自动放回，留作参考。演练同样可以加 RESTORE_ROOT=…
#   install.sh code                   把仓库里最新的脚本和封面推到 Kindle（不动数据、不重启任何东西）
#   install.sh post                   让一切生效：启动小管家 → 补封面和隐藏项 → 登记并换上顶栏按钮（界面会重启一次）
#   一台刚越狱好的机器：restore（整机备份）→ data（最新的个人数据备份）→ code → post → check
#
# 刚越狱、小管家还没装时走 KOReader 自带的 SSH：先在 Kindle 上打开 KOReader 并开启 SSH，然后 KINDLE_PORT=2222 install.sh …
set -u
K=~/nas-admin/bin/kindle-ssh
R=$(cd "$(dirname "$0")/.." && pwd)              # 仓库根目录（这个脚本在 install/ 下）
D=/mnt/us/claude
# 仓库里的文件 → Kindle 上的位置：CODE 在 device/core/，UI 在 device/ui/（装到 Kindle 上都是直接放在 $D/ 下），COVERS 在 device/covers/
CODE="agent.sh draw.sh sync.sh fetch.sh push.sh toast.sh tap.sh key.sh dbg.sh nosleep.sh backup.sh touchrec.sh touchrec.lua ss-white.png"
UI="ui-buttons.sh btn-sync.sh btn-koreader.sh ko-launch.sh ko-after.sh mode-watch.sh mode-toggle.sh open-assoc.sh open-app.lua ko-resident.sh state-sync.sh night.sh night-reader.lua wf-night.sh wf-apply.lua wf-init.lua x-expose.lua fbgray.lua topbar.sh topbar.lua topbar-icons.lua"
COVERS="apply.sh 1q84-butterfly.jpg clippings.jpg koreader.jpg koreader-icon.png koreader-icon-line.txt"
say() { echo "== $*"; }
kk() { timeout "${T:-90}" $K "$@"; }
need_ssh() { kk "echo ok" 2>/dev/null | grep -q ok || { echo "连不上 Kindle（它要醒着、联着网；刚越狱的机器用 KINDLE_PORT=2222 并先打开 KOReader 的 SSH）"; exit 1; }; }
md5() { md5sum < "$1" | cut -c1-32; }

do_check() {
  need_ssh; bad=0
  say "文件是否和仓库一致"
  list=""; for f in $CODE; do list="$list $D/$f"; done; for f in $UI; do list="$list $D/$f"; done; for f in $COVERS; do list="$list $D/covers/$f"; done
  kk "for f in $list /mnt/us/emergency.sh $D/ui/orig.md5 $D/ui/new.md5; do [ -f \$f ] && echo \"\$(md5sum < \$f | cut -c1-32) \$f\" || echo \"-------------------------------- \$f\"; done" > /tmp/kindle-check.$$ || exit 1
  cmp_one() { want=$(md5 "$1"); got=$(grep " $2\$" /tmp/kindle-check.$$ | cut -c1-32); if [ "$want" = "$got" ]; then echo "   一致  $2"; else echo "   不同  $2（仓库 ${want:0:8}，Kindle ${got:0:8}）"; bad=$((bad+1)); fi; }
  for f in $CODE; do cmp_one "$R/device/core/$f" "$D/$f"; done
  for f in $UI; do cmp_one "$R/device/ui/$f" "$D/$f"; done
  for f in $COVERS; do cmp_one "$R/device/covers/$f" "$D/covers/$f"; done
  cmp_one "$R/device/core/emergency.sh" /mnt/us/emergency.sh; cmp_one "$R/device/ui/orig.md5" "$D/ui/orig.md5"; cmp_one "$R/device/ui/new.md5" "$D/ui/new.md5"
  rm -f /tmp/kindle-check.$$
  say "各项改动现在是否生效"
  kk 'D=/mnt/us/claude; ok() { if eval "$2" >/dev/null 2>&1; then echo "   正常  $1"; else echo "   没有  $1"; fi; }
ok "小管家在跑" "kill -0 \$(cat /tmp/claude-agent.pid)"
ok "三个事件监听都在" "[ \$(ps -o pid,args | grep -c \"[l]ipc-wait-event -m com.lab126\") = 3 ]"
ok "常驻 SSH（2233）" "kill -0 \$(cat /tmp/dropbear_claude.pid)"
ok "官方锁屏壁纸是纯白（内存里盖着）" "grep -q \" /usr/share/blanket/screensaver \" /proc/mounts"
ok "顶栏按钮换成了 同步 / KOReader（内存里盖着）" "grep -q \" /opt/amazon/ebook/lib/kaf.jar \" /proc/mounts"
ok "书里的顶栏按钮也换了（Reader-utils.jar 盖着，步骤 587）" "grep -q \" /opt/amazon/ebook/lib/Reader-utils.jar \" /proc/mounts"
ok "开机自动换顶栏按钮（ui-buttons-on）" "[ -f \$D/ui-buttons-on ]"
ok "应用登记表里有 com.claude.sync / com.claude.koreader" "[ \$(sqlite3 -readonly /var/local/appreg.db \"select count(*) from properties where handlerId in (\\\"com.claude.sync\\\",\\\"com.claude.koreader\\\") and name=\\\"command\\\"\") = 2 ]"
ok "1Q84 的封面登记" "[ -n \"\$(sqlite3 -readonly /var/local/cc.db \"select 1 from Entries where p_thumbnail=\\\"\$D/covers/1q84-butterfly.jpg\\\"\")\" ]"
ok "剪贴的封面登记" "[ -n \"\$(sqlite3 -readonly /var/local/cc.db \"select 1 from Entries where p_thumbnail=\\\"\$D/covers/clippings.jpg\\\"\")\" ]"
ok "Kindle 反馈卡片已隐藏" "[ \"\$(sqlite3 -readonly /var/local/cc.db \"select p_isVisibleInHome from Entries where p_type=\\\"Entry:Item:Feedback\\\"\")\" = 0 ]"
ok "主页上的 KOReader 卡片：顶栏按钮生效时隐藏（启动脚本在 launchers/）、没生效时显示（步骤 588）" "if grep -q \" /opt/amazon/ebook/lib/kaf.jar \" /proc/mounts && [ ! -f \$D/show-koreader-card ]; then [ -f \$D/launchers/KOReader.sh ] && [ ! -f /mnt/us/documents/KOReader.sh ]; else [ -f /mnt/us/documents/KOReader.sh ]; fi"
ok "字典卡片在主页隐藏着（步骤 589）" "[ -f \$D/show-dictionary-card ] || [ \"\$(sqlite3 -readonly /var/local/cc.db \"select count(*) from Entries where p_type in (\\\"Entry:Item:ADC\\\",\\\"Entry:Item:HDC\\\") and p_isVisibleInHome=1\")\" = 0 ]"
ok "《Kindle 用户指南》在主页隐藏着（本机那份在 attic，云端条目不显示；步骤 589）" "[ -f \$D/show-user-guide ] || { ! ls /mnt/us/documents/*_B010O0SM9G.azw3 >/dev/null 2>&1 && [ \"\$(sqlite3 -readonly /var/local/cc.db \"select count(*) from Entries where p_cdeKey=\\\"B010O0SM9G\\\" and p_isVisibleInHome=1\")\" = 0 ]; }"
ok "KOReader 启动脚本里是我们的图标" "f=/mnt/us/documents/KOReader.sh; [ -f \$f ] || f=\$D/launchers/KOReader.sh; [ \"\$(sed -n 4p \$f | md5sum)\" = \"\$(md5sum < \$D/covers/koreader-icon-line.txt)\" ]"
ok "锁屏背景 8 张" "[ \$(ls \$D/bg/*.png | wc -l) = 8 ]"
ok "Tailscale 程序在" "[ -x \$D/tailscale/tailscale ]"
echo "   上次备份到 NAS 成功：$(t=$(cat $D/backup-last-ok 2>/dev/null); [ -n "$t" ] && date -d @$t "+%F %T" 2>/dev/null || echo 还没有)"
echo "   充电上限电压：$(cat /sys/devices/system/wario_charger/wario_charger0/cv_prm 2>/dev/null)（charge-cv 文件：$(cat $D/charge-cv 2>/dev/null)）"
echo "   固件：$(cat /etc/prettyversion.txt 2>/dev/null)"'
  [ $bad = 0 ] && echo "文件全部一致" || echo "有 $bad 个文件和仓库不同（跑 install.sh code 可以统一成仓库版）"
}

do_restore() {
  tar=$1; shift; [ -f "$tar" ] || { echo "找不到备份 $tar"; exit 1; }
  need_ssh
  root=${RESTORE_ROOT:-/}                         # 演练时指到一个临时目录，例如 RESTORE_ROOT=/mnt/us/restore-test
  members="mnt/us/claude mnt/us/emergency.sh"
  for part in "$@"; do case "$part" in
    fonts) members="$members mnt/us/fonts" ;;
    documents) members="$members mnt/us/documents" ;;
    koreader-settings) members="$members mnt/us/koreader/settings" ;;
    *) echo "不认识的部分：$part（可用 fonts / documents / koreader-settings）"; exit 1 ;;
  esac; done
  say "从 $tar 恢复到 Kindle 的 $root ：$members"
  echo "Kindle 上同名的文件会被备份里的覆盖。5 秒内按 Ctrl-C 可以取消。"; sleep 5
  # 先在 NAS 上把要恢复的部分挑出来（整包有几百 MB，Kindle 的 Wi-Fi 慢，不整包传）
  tmp=$(dirname "$tar")/.restore-tmp.$$; mkdir "$tmp" || exit 1
  tar xf "$tar" -C "$tmp" $members || { echo "从备份里取文件失败（上面是 tar 的原话），没有动 Kindle"; rm -rf "$tmp"; exit 1; }
  ( cd "$tmp" && find $members -type f -exec md5sum {} + | LC_ALL=C sort -k2 ) > "$tmp.want"
  echo "   要恢复 $(wc -l < "$tmp.want") 个文件，$(du -sm "$tmp" | cut -f1) MB"
  tar cf - -C "$tmp" $members | T=3600 kk "mkdir -p $root && cd $root && tar xf - && sync && echo '   已写入 Kindle'"
  rc="${PIPESTATUS[*]}"; rm -rf "$tmp"
  [ "$rc" = "0 0" ] || { echo "传输没有完成（返回值 $rc），Kindle 上可能只恢复了一部分；修好连接后重跑同一条命令即可"; rm -f "$tmp.want"; exit 1; }
  say "逐个文件核对（Kindle 上算指纹，要一两分钟）"
  T=1200 kk "cd $root && find $members -type f -exec md5sum {} +" | LC_ALL=C sort -k2 > "$tmp.got"
  if cmp -s "$tmp.want" "$tmp.got"; then echo "   恢复完成，$(wc -l < "$tmp.got") 个文件全部和备份一致"; rm -f "$tmp.want" "$tmp.got"
  else echo "   有文件和备份不一致："; diff "$tmp.want" "$tmp.got"; echo "   （两份清单留在 $tmp.want 和 $tmp.got）"; exit 1; fi
}

do_data() {
  tgz=$1; [ -f "$tgz" ] || { echo "找不到数据备份 $tgz"; exit 1; }
  need_ssh
  root=${RESTORE_ROOT:-/}
  tmp=$(dirname "$tgz")/.data-tmp.$$; mkdir "$tmp" || exit 1
  tar xzf "$tgz" -C "$tmp" || { echo "这份数据备份读不通（上面是 tar 的原话），没有动 Kindle"; rm -rf "$tmp"; exit 1; }
  members=""
  for m in mnt/us/documents mnt/us/koreader mnt/us/claude/reading mnt/us/claude/clip-backup; do [ -e "$tmp/$m" ] && members="$members $m"; done
  [ -n "$members" ] || { echo "这份备份里没有可放回的内容"; rm -rf "$tmp"; exit 1; }
  say "从 $tgz 放回到 Kindle 的 $root ：$members"
  echo "Kindle 上同名的文件（划线、阅读位置、KOReader 设置）会被备份里的覆盖。5 秒内按 Ctrl-C 可以取消。"; sleep 5
  ( cd "$tmp" && find $members -type f -exec md5sum {} + | LC_ALL=C sort -k2 ) > "$tmp.want"
  echo "   要放回 $(wc -l < "$tmp.want") 个文件"
  tar cf - -C "$tmp" $members | T=600 kk "mkdir -p $root && cd $root && tar xf - && sync && echo '   已写入 Kindle'"
  rc="${PIPESTATUS[*]}"; rm -rf "$tmp"
  [ "$rc" = "0 0" ] || { echo "传输没有完成（返回值 $rc）；修好连接后重跑同一条命令即可"; rm -f "$tmp.want"; exit 1; }
  # 只核对备份里有的那些文件（Kindle 上同目录里别的文件不管）
  T=600 kk "cd $root && while IFS= read -r f; do md5sum \"\$f\"; done" < <(cut -c35- "$tmp.want") | LC_ALL=C sort -k2 > "$tmp.got"
  if cmp -s "$tmp.want" "$tmp.got"; then echo "   放回完成，$(wc -l < "$tmp.got") 个文件全部和备份一致"; rm -f "$tmp.want" "$tmp.got"
  else echo "   有文件和备份不一致："; diff "$tmp.want" "$tmp.got" | head -20; echo "   （两份清单留在 $tmp.want 和 $tmp.got）"; exit 1; fi
  echo "包里的数据库快照（mnt/us/claude/backup-tmp/db/：书架库、登记表、生词本、KOReader 统计）没有自动放回；需要时手工处理。"
}

do_code() {
  need_ssh; say "把仓库里的脚本和封面推到 Kindle"
  kk "mkdir -p $D/covers $D/ui $D/bg" || exit 1
  put() { want=$(md5 "$1"); kk "cat > '$2.new' && [ \"\$(md5sum < '$2.new' | cut -c1-32)\" = $want ] && mv -f '$2.new' '$2' && echo '   已放好 $2' || { rm -f '$2.new'; echo '   没放成 $2'; }" < "$1"; }
  for f in $CODE; do put "$R/device/core/$f" "$D/$f"; done
  for f in $UI; do put "$R/device/ui/$f" "$D/$f"; done
  for f in $COVERS; do put "$R/device/covers/$f" "$D/covers/$f"; done
  put "$R/device/ui/orig.md5" "$D/ui/orig.md5"; put "$R/device/ui/new.md5" "$D/ui/new.md5"
  put "$R/device/core/emergency.sh" /mnt/us/emergency.sh
  kk "cd $D && for f in agent.sh draw.sh sync.sh fetch.sh push.sh toast.sh tap.sh key.sh dbg.sh nosleep.sh backup.sh touchrec.sh ui-buttons.sh btn-sync.sh btn-koreader.sh ko-launch.sh ko-after.sh mode-watch.sh mode-toggle.sh open-assoc.sh ko-resident.sh state-sync.sh night.sh wf-night.sh topbar.sh covers/apply.sh; do sh -n \$f || echo \"   语法有问题：\$f\"; done; [ -s $D/charge-cv ] || echo 4350 > $D/charge-cv; [ -s $D/wifi-off-mode ] || echo airplane > $D/wifi-off-mode; echo '   脚本语法检查完'"
  for f in "$R"/device/bg/*.pos; do [ -f "$f" ] && put "$f" "$D/bg/$(basename "$f")"; done      # 每张锁屏背景底部小字的位置（步骤 592）；背景图本身随整机备份
  # 改好的顶栏程序包在仓库的 assets/system-ui-fw5.13.6/（只适用于固件 5.13.6）；那里没有就退回原环境 NAS 归档目录里另存的那份。按 new.md5 核对后才推
  J=$R/assets/system-ui-fw5.13.6; [ -d "$J" ] || J=~/nas-admin/archive/kindle-voyage/ui-built-fw5.13.6
  if [ -d "$J" ]; then
    for j in kaf.jar kaf-zh.jar searchbar-assets.jar Reader-utils.jar; do
      [ -f "$J/$j" ] && [ "$(md5 "$J/$j")" = "$(grep " $j\$" "$R/device/ui/new.md5" | cut -c1-32)" ] && put "$J/$j" $D/ui/$j || echo "   归档里没有 $j 或指纹不对，没推"
    done
  fi
  echo "锁屏背景（bg/*.png）和 Tailscale 不在仓库里：它们随整机备份恢复（install.sh restore）。"
}

do_post() {
  need_ssh
  say "启动小管家（已经在跑就不动）"
  kk "kill -0 \$(cat /tmp/claude-agent.pid 2>/dev/null) 2>/dev/null && echo '   已经在跑' || { ( setsid sh /mnt/us/claude/agent.sh >/dev/null 2>&1 & ); sleep 8; echo \"   已启动，监听 \$(ps -o pid,args | grep -c '[l]ipc-wait-event -m com.lab126') 个\"; }"
  say "封面、KOReader 图标、隐藏 Kindle 反馈（幂等）"
  kk "sh $D/covers/apply.sh"
  say "顶栏按钮：同步 / KOReader（界面会重启一次，约一分半；失败会自动回到原样）"
  kk "touch $D/ui-buttons-on; grep -q ' /opt/amazon/ebook/lib/kaf.jar ' /proc/mounts && echo '   已经换着了' || { ( nohup setsid sh $D/ui-buttons.sh apply > /tmp/ui-apply.log 2>&1 < /dev/null & ); echo '   已开始，结果看 Kindle 上的 /tmp/ui-apply.log 和小管家日志'; }"
  echo "过两三分钟后跑一次 install.sh check。"
}

case "${1:-}" in
  check) do_check ;;
  restore) shift; [ $# -ge 1 ] || { echo "用法：install.sh restore 备份.tar [fonts] [documents] [koreader-settings]"; exit 2; }; do_restore "$@" ;;
  data) shift; [ $# -eq 1 ] || { echo "用法：install.sh data 数据备份.tgz"; exit 2; }; do_data "$1" ;;
  code) do_code ;;
  post) do_post ;;
  *) sed -n 2,18p "$0"; exit 2 ;;
esac
