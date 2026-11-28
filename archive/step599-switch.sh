#!/bin/bash
# 步骤 599：Kindle 上的《撒哈拉的故事》从典藏版（步骤 593 换上去的）再换成"补全版"（多了两篇代序、补回了猪肉干那半句），划线和进度跟过去，
# 上次没迁成的那条（《妈妈的一封信》里的）和只迁了前半句的那条补回来。由 kindle-when-online 调用。做法和步骤 593 一样（同一个脚本，换一组参数）：
# 补全版在书库里的文件名又变回了拼音（"Sa Ha La De Gu Shi - San Mao.azw3"），所以它会被同步当成一本新书拉下来，没有记录文件；
# 给它装上迁好的记录 → 核对 → 把典藏版那本和它的记录挪进 /mnt/us/claude/backup-step599/。
D=$(cd "$(dirname "$0")" && pwd)
export W=${W:-~/nas-admin/agent/work/tmp/sanmao/kindle} T=${T:-$D/tools}
export ON="撒哈拉的故事 - 三毛" NN="Sa Ha La De Gu Shi - San Mao" BK=/mnt/us/claude/backup-step599
export OLDCOPY=${OLDCOPY:-$W/new-20261127-181312.azw3} REMAP="bash $D/step599-remap.sh" GATE=$D/step599-gate.py NAS_SIDE=$D/step599-nas.sh
export DONE_MSG="《撒哈拉》已换成补全版：两篇代序和那半句都回来了"
exec bash $D/step593-switch2.sh
