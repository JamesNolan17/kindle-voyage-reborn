#!/bin/bash
# 步骤 605：用户点一次同步，Kindle 上线后依次做（由 kindle-when-online 调用）：
#   1. 核对每本书是否完整，缺的 / 坏的重拉（《稻草人手记》这次换了内容，同步会自己换上新的）
#   2. 《撒哈拉》换成"照皇冠版改回《结婚记》那句"的版本，划线和进度跟过去
#   3. 再核对一遍
# ⚠️ 守候挂着的时候不要改这个文件和它调用的脚本（步骤 599 的教训）。
D=$(cd "$(dirname "$0")" && pwd)
echo "$(date +%T) 先等 25 秒，让 Kindle 自己那次同步开始并跑起来"; sleep ${SETTLE:-25}
echo "===== 核对书 ====="; bash $D/kindle-verify-books.sh < /dev/null; echo "（核对书：退出码 $?）"
echo "===== 换《撒哈拉》（步骤 605） ====="; bash $D/step605-switch.sh < /dev/null; rc=$?; echo "（换书：退出码 $rc）"
echo "===== 换完再核对一遍 ====="; bash $D/kindle-verify-books.sh check < /dev/null; echo "（退出码 $?）"
exit $rc
