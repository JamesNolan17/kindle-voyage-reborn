#!/bin/bash
# 步骤 599 换完之后 NAS 端要做的：解冻导出（同步文件夹里一版那份会被撤掉——Kindle 上它已经挪进备份了），划线档案改登记成"原版 → 补全版"。
W=$1
echo "[]" > ~/nas-admin/state/kindle/export-frozen.json
rep=$(ls -t $W/out-*/report-archive.json 2>/dev/null | head -1); [ -n "$rep" ] || { echo "找不到给划线档案用的对照表，没登记"; exit 20; }
python3 ~/nas-admin/bin/kindle_clippings.py > /dev/null 2>&1
python3 ~/nas-admin/bin/kindle_clippings.py --move "$rep" 撒哈拉的故事 || { echo "划线档案登记没成（Kindle 上已经换好，这一步要人看）"; exit 21; }
echo "划线档案已改登记成补全版的位置"
