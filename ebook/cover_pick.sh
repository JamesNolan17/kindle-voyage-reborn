#!/bin/bash
# 用户选好了：cover_pick.sh 书号 编号   → 把那张候选图设成封面（NAS 上的 ebook_covers.py apply）
set -u
url=$(python3 -c "import json,sys; print(json.load(open('/work/tmp/covers/cands-%s.json' % sys.argv[1]))[int(sys.argv[2])-1]['url'])" "$1" "$2") || exit 1
ssh -o ConnectTimeout=10 synology "python3 ~/nas-admin/bin/ebook_covers.py apply $1 '$url'"
