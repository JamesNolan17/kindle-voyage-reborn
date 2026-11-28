#!/bin/bash
# 步骤 593 + 597：用户点一次同步，Kindle 上线后依次做两件事。由 kindle-when-online 调用。
#   1. 装带"划线日期"的锁屏脚本（step597-push-draw.sh；没成不影响第 2 件）
#   2. 《撒哈拉的故事》换成典藏版并迁移划线（step593-switch2.sh）
D=$(cd "$(dirname "$0")" && pwd)
echo "===== 锁屏脚本 ====="; bash $D/step597-push-draw.sh; echo "（锁屏脚本：退出码 $?）"
echo "===== 换《撒哈拉》 ====="; bash $D/step593-switch2.sh; rc=$?; echo "（换书：退出码 $rc）"
exit $rc
