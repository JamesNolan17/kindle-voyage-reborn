#!/bin/bash
# 步骤 599 / 600 / 601：用户点一次同步，Kindle 上线后依次做（由 kindle-when-online 调用）：
#   1. 装带防重入的同步脚本，并在真机上试一次并发   2. 核对每本书是否完整，缺的 / 坏的重拉
#   3. 《撒哈拉》换成补全版                         4. 再核对一遍
# ⚠️ 守候挂着的时候不要改这个文件和它调用的脚本（2026-11-27 18:31 我正改到一半，Kindle 上线了，bash 读到半新半旧的文件，流程断在中间）。
#    要改：先停守候，改完（写到临时文件再改名）再重新挂。
D=$(cd "$(dirname "$0")" && pwd)
echo "$(date +%T) 先等 25 秒，让 Kindle 自己那次同步开始并跑起来"; sleep ${SETTLE:-25}
echo "===== 同步脚本防重入（步骤 601） ====="; bash $D/step601-push-sync.sh < /dev/null; echo "（同步脚本：退出码 $?）"
echo "===== 核对书（步骤 600） ====="; bash $D/kindle-verify-books.sh < /dev/null; echo "（核对书：退出码 $?）"
echo "===== 换《撒哈拉》补全版（步骤 599） ====="; bash $D/step599-switch.sh < /dev/null; rc=$?; echo "（换书：退出码 $rc）"
echo "===== 换完再核对一遍 ====="; bash $D/kindle-verify-books.sh check < /dev/null; echo "（退出码 $?）"
exit $rc
