#!/bin/bash
# 步骤 605：Kindle 上的《撒哈拉的故事》（步骤 599 的补全版）再换成"照皇冠版把《结婚记》那句改回来"的版本，划线和进度跟过去。
# 由 kindle-when-online 调用。做法和步骤 593 / 599 完全一样（同一个脚本 step593-switch2.sh，换一组参数）：
# 新版本在书库里的文件名是中文的（"撒哈拉的故事 - 三毛.azw3"），Kindle 上现在那本是拼音名，所以新版本会被同步当成一本新书拉下来；
# 给它装上迁好的记录 → 核对 → 把现在那本和它的记录挪进 /mnt/us/claude/backup-step605/。
D=$(cd "$(dirname "$0")" && pwd)
export W=${W:-~/nas-admin/agent/work/tmp/sanmao/kindle} T=${T:-$D/tools}
export ON="Sa Ha La De Gu Shi - San Mao" NN="撒哈拉的故事 - 三毛" BK=/mnt/us/claude/backup-step605
export OLDCOPY=${OLDCOPY:-$W/v2.azw3} REMAP="bash $D/step599-remap.sh" GATE=$D/step599-gate.py NAS_SIDE=$D/step599-nas.sh
export ORIGDIR=${ORIGDIR:-$W/cur-20261127-181312} INSTDIR=${INSTDIR:-$W/out-20261127-183822}
export DONE_MSG="《撒哈拉》已更新：结婚记那句照皇冠版改回来了"
exec bash $D/step593-switch2.sh
