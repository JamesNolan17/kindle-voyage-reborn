#!/bin/bash
# install/install.sh 的离线演练（整理仓库布局时加的）：bash tests/test_install_layout.sh
# 要回答的问题：仓库换了目录结构之后，install.sh 还找得到它要推的每个文件吗？推到 Kindle 上的位置变了没有？
# 做法：HOME 指到临时目录，里面放一个假的 ~/nas-admin/bin/kindle-ssh——把命令里的 /mnt/us 换成临时目录，然后在本机执行。
# 只测"文件找得到、推过去的和仓库逐个一致、清单不缺不多"。真机上的事（小管家、挂载、数据库、界面重启）这里测不了，
# 所以 check 输出里"各项改动现在是否生效"那一段在这里全是"没有"，不算失败。restore / data / post 三个子命令这里不跑。
HERE=$(cd "$(dirname "$0")" && pwd); R=$(cd "$HERE/.." && pwd); I=$R/install/install.sh; fails=0
W=$(mktemp -d /tmp/insttest.XXXXXX); trap 'rm -rf "$W"' EXIT
check() { if [ "$2" = "$3" ]; then echo "  通过：$1"; else echo "  失败：$1（得到 [$2]，应为 [$3]）"; fails=$((fails+1)); fi; }
mkdir -p "$W/home/nas-admin/bin" "$W/root/mnt/us"
cat > "$W/home/nas-admin/bin/kindle-ssh" <<EOF
#!/bin/bash
set -o pipefail
cmd=\$(printf '%s' "\$*" | sed "s#/mnt/us#$W/root/mnt/us#g")
sh -c "\$cmd" | sed "s#$W/root/mnt/us#/mnt/us#g"          # 输出里的路径换回 Kindle 上的样子（check 是按路径对指纹的）
EOF
chmod +x "$W/home/nas-admin/bin/kindle-ssh"
D=$W/root/mnt/us/claude
eval "$(grep -E '^(CODE|UI|COVERS)=' "$I")"          # 三张清单直接从 install.sh 里取，不在这里另抄一份

echo "清单和仓库对得上"
miss=""; for f in $CODE; do [ -f "$R/device/core/$f" ] || miss="$miss core/$f"; done
for f in $UI; do [ -f "$R/device/ui/$f" ] || miss="$miss ui/$f"; done
for f in $COVERS; do [ -f "$R/device/covers/$f" ] || miss="$miss covers/$f"; done
check "清单里的文件仓库里都有" "$miss" ""
extra=""; for p in "$R"/device/core/*.sh; do f=$(basename "$p"); [ "$f" = emergency.sh ] && continue; case " $CODE " in *" $f "*) ;; *) extra="$extra core/$f" ;; esac; done
for p in "$R"/device/ui/*.sh "$R"/device/ui/*.lua; do f=$(basename "$p"); case " $UI " in *" $f "*) ;; *) extra="$extra ui/$f" ;; esac; done
check "device/core、device/ui 里的脚本（.sh / .lua）都在清单里，没有漏装的" "$extra" ""
check "步骤 640 的三个文件在清单里" "$(for f in wf-night.sh wf-apply.lua wf-init.lua; do case " $UI " in *" $f "*) printf 有 ;; *) printf 缺 ;; esac; done)" "有有有"
jars=""; for j in kaf.jar kaf-zh.jar searchbar-assets.jar Reader-utils.jar; do [ "$(md5sum < "$R/assets/system-ui-fw5.13.6/$j" 2>/dev/null | cut -c1-32)" = "$(grep " $j\$" "$R/device/ui/new.md5" | cut -c1-32)" ] || jars="$jars $j"; done
check "assets/ 里的四个程序包和 device/ui/new.md5 对得上" "$jars" ""
check "assets/ 里的两份指纹清单和 device/ui/ 里的相同" "$(cmp -s "$R/assets/system-ui-fw5.13.6/new.md5" "$R/device/ui/new.md5" && cmp -s "$R/assets/system-ui-fw5.13.6/orig.md5" "$R/device/ui/orig.md5" && echo 相同)" "相同"

echo "install.sh code（推到假的 Kindle 上）"
HOME=$W/home bash "$I" code > "$W/code.log" 2>&1; check "退出码" "$?" "0"
n_pos=$(ls "$R"/device/bg/*.pos | wc -l | tr -d ' ')
want=$(( $(echo $CODE | wc -w) + $(echo $UI | wc -w) + $(echo $COVERS | wc -w) + 2 + 1 + n_pos + 4 ))        # 两份指纹清单、开机钩子、.pos、四个程序包
check "放好的文件数" "$(grep -c '已放好' "$W/code.log")" "$want"
check "没有放不成的、没有语法有问题的" "$(grep -c '没放成\|语法有问题\|没推' "$W/code.log")" "0"
bad=""
for f in $CODE; do cmp -s "$R/device/core/$f" "$D/$f" || bad="$bad $f"; done
for f in $UI; do cmp -s "$R/device/ui/$f" "$D/$f" || bad="$bad $f"; done                    # 注意：ui 下的脚本在 Kindle 上直接放在 /mnt/us/claude/，不在 ui/ 里
for f in $COVERS; do cmp -s "$R/device/covers/$f" "$D/covers/$f" || bad="$bad covers/$f"; done
for f in orig.md5 new.md5; do cmp -s "$R/device/ui/$f" "$D/ui/$f" || bad="$bad ui/$f"; done
for j in kaf.jar kaf-zh.jar searchbar-assets.jar Reader-utils.jar; do cmp -s "$R/assets/system-ui-fw5.13.6/$j" "$D/ui/$j" || bad="$bad ui/$j"; done
for p in "$R"/device/bg/*.pos; do cmp -s "$p" "$D/bg/$(basename "$p")" || bad="$bad bg/$(basename "$p")"; done
cmp -s "$R/device/core/emergency.sh" "$W/root/mnt/us/emergency.sh" || bad="$bad emergency.sh"
check "Kindle 上的位置没变，内容和仓库逐个一致" "$bad" ""
check "顺手写的两个默认值" "$(cat "$D/charge-cv") $(cat "$D/wifi-off-mode")" "4350 airplane"

echo "install.sh check"
HOME=$W/home bash "$I" check > "$W/check.log" 2>&1
check "文件全部一致" "$(grep -c '^文件全部一致$' "$W/check.log") $(grep -c '^   不同' "$W/check.log")" "1 0"
check "核对的文件数" "$(grep -c '^   一致' "$W/check.log")" "$(( $(echo $CODE | wc -w) + $(echo $UI | wc -w) + $(echo $COVERS | wc -w) + 3 ))"
echo "# 改了一行" >> "$D/night.sh"; rm "$D/wf-init.lua"
HOME=$W/home bash "$I" check > "$W/check2.log" 2>&1
check "Kindle 上改了一个、少了一个：都报出来" "$(grep '^   不同' "$W/check2.log" | sed 's/（.*//; s#.*/##' | tr '\n' ' ')$(grep -c '^有 2 个文件和仓库不同' "$W/check2.log")" "night.sh wf-init.lua 1"

echo; [ $fails = 0 ] && echo "全部通过" || { echo "有 $fails 项失败"; exit 1; }
