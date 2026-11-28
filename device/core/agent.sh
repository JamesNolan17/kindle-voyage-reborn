#!/bin/sh
# Claude 放在这台 Kindle 上的小管家（第三版，步骤 531：加上省电的 Wi-Fi 策略）。开机后由 /mnt/us/emergency.sh 启动。
#  1. 常驻一个只认密钥的 SSH（端口 2233），方便 NAS 上的 Claude 远程维护（只有 Wi-Fi 开着时连得上）
#  2. 锁屏：一进屏保就画（用缓存，不联网）。用电池时睡着就不再醒
#  2b. 充电时一直在线：不关 Wi-Fi，进了锁屏也不真休眠（方便 Claude 随时连进来），每小时同步一次并换一句话；拔电后恢复省电
#  2c. 远程维护时（NAS 的 hold 开着，或 Claude 的 SSH 正连着）：用电池、锁着屏也先不休眠、不断网，一次最多撑 3 小时（步骤 566）
#  2d. 官方锁屏壁纸换成纯白（步骤 567）：只在内存里盖住系统的壁纸目录，重启即还原；放 no-ss-white 文件可停用
#  2e. 用电池点同步时，系统弹的"打开无线连接？"由小管家替你点"是"（步骤 576；放 no-auto-yes 文件可停用）
#  2f. 顶栏按钮换成 同步 / KOReader（步骤 577，ui-buttons.sh）；顶栏"同步"按钮的记号 /tmp/claude-sync-now 由这里接
#  3. Wi-Fi 省电（步骤 547 起）：
#       · 用电池时 Wi-Fi 一直关着。只有你点菜单里的"同步您的 Kindle"才开：开 → 同步 → 立刻关
#       · 你自己手动打开 Wi-Fi（包括在"打开无线连接？"里点"是"）：立刻替你同步一次，同步完就关（步骤 574；放 no-sync-on-wireless 文件可停用，那样就是 5 分钟没流量自动关）
#       · 不关的例外：在充电；NAS 上的 hold 开关开着（同步时会放 keep-wifi，两小时内有效）；Claude 正通过 SSH 连着
#       · 想恢复"每隔一段时间自己开一次"：往 wifi-interval 里写秒数（默认 0 = 不自己开）
#       · 关 Wi-Fi 一律用飞行模式；"只停用接口"的做法出过事故，已删（见下面 wifi_off 前的说明）
#  4. Tailscale 只在需要时启动（连不上家里的 NAS、说明不在家）；关 Wi-Fi 时一起停掉。放一个 tailscale-always 文件 = Wi-Fi 开着就让它在线
#  6. 护电池：充电上限约九成（见下面 charge-cv / charge-full）
#  5. 阅读计时：屏幕亮着、前台是原生阅读器时累计，按天记在 reading/（远程调试期间不计：dbg.sh，步骤 621）
# 可调的数（都是 /mnt/us/claude/ 下的小文件，里面写秒数）：interval（充电待机时多久同步一次，默认 3600）、wifi-interval（用电池时多久自己开一次 Wi-Fi，默认 0 = 不开）、wifi-idle（默认 300）
# 停掉小管家：删除 /mnt/us/emergency.sh 后重启；或 kill $(cat /tmp/claude-agent.pid) 并 killall lipc-wait-event
D=/mnt/us/claude; LOG=$D/agent.log; T=$D/tailscale
[ -f /tmp/claude-agent.pid ] && kill -0 $(cat /tmp/claude-agent.pid) 2>/dev/null && exit 0
echo $$ > /tmp/claude-agent.pid
log() { echo "$(date '+%F %T') $*" >> $LOG; }
cfg() { v=$(cat $D/$1 2>/dev/null); [ -n "$v" ] && echo $v || echo $2; }
# 步骤 583：读一个"只该有一个数"的小文件。空的、带别的字符的、多行的一律用默认值，开头的 0 去掉——
# 这台机器的 sh 遇到 $((08 + 1)) 这种算式会整个脚本退出（2026-11-27 在真机上试过），小管家不能死在一个写坏的状态文件上。
num() { v=$(cat $D/$1 2>/dev/null | sed 's/^0*//'); case "$v" in ''|*[!0-9]*|????????????????*) echo $2 ;; *) echo $v ;; esac; }
# 步骤 583（用户要求）：充电时自动把划线、阅读位置、书架数据库、设置备份到 NAS（backup.sh，一两 MB；内容没变就不传）。
# 主循环在"充电中"那一段每拍调一次，用到主循环里的 now 和 charge_since（这一次是什么时候插上电的）。
# 插上电先等 2 分钟（要是线接的是电脑，系统这时要把用户分区交给电脑，别去占着它）；Wi-Fi 连着就起一次备份，之后每 4 小时看一眼（backup-interval）。
# 充了 10 分钟 Wi-Fi 还没连上算一次失败（锁屏会按规则提醒），15 分钟后再试。停用：放一个 no-backup 文件。
backup_tick() {
  biv=$(num backup-interval 14400)
  [ ! -f $D/no-backup ] && [ -f $D/backup.sh ] && [ $((now - charge_since)) -ge 120 ] && [ $((now - $(num backup-last-try 0))) -ge $biv ] || return 0
  if wifi_up; then echo $now > $D/backup-last-try; ( sh $D/backup.sh >/dev/null 2>&1 & )
  elif [ $((now - charge_since)) -ge 600 ]; then
    echo $((now - biv + 900)) > $D/backup-last-try; echo $now > $D/backup-last-fail; log "备份没成：充电 10 分钟了 Wi-Fi 还没连上（15 分钟后再试）"
  fi
}
[ -f $LOG ] && [ $(wc -c < $LOG) -gt 200000 ] && tail -300 $LOG > $LOG.1 && mv $LOG.1 $LOG
log "小管家启动（pid $$）"
mkdir -p $D/reading

# ---- 官方锁屏壁纸换成纯白（步骤 567，用户要求）----
# 锁屏时系统先画它自己的壁纸，一两秒后我们才画上自己的；官方那张图案深，会在我们的画面上留残影。
# 做法：把系统壁纸目录里的每张 PNG 换成同样规格的纯白图——但不改系统文件：在内存盘（/tmp）里备一套，用"绑定挂载"盖在那个目录上。
# 重启后挂载自动消失、一切还原；小管家每次启动时再盖一次。想停用：放一个 /mnt/us/claude/no-ss-white 文件后重启。
# 不从 /mnt/us 直接挂：那样插 USB 当 U 盘用时系统卸不掉用户分区。
ss_white() {
  SS=/usr/share/blanket/screensaver; WH=$D/ss-white.png; TMPSS=/tmp/claude-ss
  [ -s $WH ] && [ -d $SS ] && [ ! -f $D/no-ss-white ] || return 0
  grep -q " $SS " /proc/mounts && return 0                                  # 已经盖上了
  rm -rf $TMPSS; mkdir -p $TMPSS || return 0
  for f in $SS/*; do
    [ -f "$f" ] || continue
    case "$f" in *.png) cp $WH "$TMPSS/$(basename "$f")" ;; *) cp "$f" "$TMPSS/$(basename "$f")" ;; esac || { rm -rf $TMPSS; log "纯白壁纸没备齐，不盖"; return 0; }
  done
  [ "$(ls $TMPSS | wc -l)" = "$(ls $SS | wc -l)" ] || { rm -rf $TMPSS; log "纯白壁纸数目对不上，不盖"; return 0; }
  mount -o bind $TMPSS $SS && log "官方锁屏壁纸已换成纯白（只在内存里盖住，重启即还原）"
}
ss_white
# 开机后补一遍主页上的自定义项（步骤 577 补）：系统每次启动界面都会把"Kindle 反馈"卡片重新放出来（11-27 重启测试发现）；
# 封面登记万一掉了也在这里补。apply.sh 是幂等的。真的重新隐藏了卡片、而且正停在主页，就切一下页面让主页重读。
( sleep 20; out=$(sh $D/covers/apply.sh 2>&1)
  case "$out" in *重新隐藏*|*放回主页*)
    log "主页上的卡片有调整：$(echo "$out" | grep "重新隐藏\|放回主页" | cut -c1-40 | tr '\n' ' ')"
    if [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = active ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.home ]; then
      lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.settings; sleep 4; lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home
    fi ;;
  esac ) >/dev/null 2>&1 &
# 顶栏按钮换装（步骤 577）：用户确认过没问题（有 ui-buttons-on 文件）才在开机时自动换；用 setsid 脱开，因为它做完会重启小管家
[ -f $D/ui-buttons-on ] && [ ! -f $D/no-ui-buttons ] && ! grep -q " /opt/amazon/ebook/lib/kaf.jar " /proc/mounts && ( sleep 30; setsid sh $D/ui-buttons.sh apply >/dev/null 2>&1 & ) &

# 关 Wi-Fi 只用飞行模式（无线总开关 wirelessEnable=0）。
# 步骤 548 试过"只停用 Wi-Fi 接口"（cmd 的 disableInterfaces 里 wifi=1，系统不认为在飞行模式）：2026-11-26 出了事故——
# 选网络的窗口卡死；重启后主屏画不出来，只剩空白屏和锁屏，直到插上充电头、小管家把接口重新启用才恢复（步骤 551、562）。
# 所以：那个开关只许往"启用"的方向拨（iface_set 0），绝不再设成 1；每次启动都拨一次，防止它被系统记住。
# Wi-Fi 实际通没通电看 wifid 的 enable（飞行模式时是 0）。
wifi_enabled() { [ "$(lipc-get-prop com.lab126.wifid enable 2>/dev/null)" = 1 ]; }
iface_set() { [ "$1" = 0 ] && echo "{wifi=(0)}" | lipc-hash-prop com.lab126.cmd disableInterfaces >/dev/null 2>&1; }      # 只接受 0（启用）；别的值一律不执行
wifi_on() {
  date +%s > /tmp/claude-wifi-self                       # 记一下"这次是小管家自己动的开关"，下面监听总开关变化时用来区分是不是你手动拨的
  iface_set 0
  [ "$(lipc-get-prop com.lab126.cmd wirelessEnable 2>/dev/null)" = 1 ] || lipc-set-prop com.lab126.cmd wirelessEnable 1
}
wifi_up() { [ "$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)" = CONNECTED ]; }
wait_wifi() { i=0; while [ $i -lt ${1:-40} ]; do wifi_up && return 0; sleep 1; i=$((i+1)); done; return 1; }
wifi_off() {
  killall tailscaled 2>/dev/null; date +%s > /tmp/claude-wifi-self
  iface_set 0                                   # 保险：接口永远保持启用，关 Wi-Fi 只靠下面的总开关
  lipc-set-prop com.lab126.cmd wirelessEnable 0
  log "关 Wi-Fi（$1）"
}
charging() { [ "$(lipc-get-prop com.lab126.powerd isCharging 2>/dev/null)" = 1 ]; }
# 充电时"一直在线"（步骤 534，用户要求）：不关 Wi-Fi、进了锁屏也不真休眠。放一个 sleep-on-charge 文件可以关掉这个行为
online_on_charge() { charging && [ ! -f $D/sleep-on-charge ]; }
# 有没有人正通过常驻 SSH 连着（步骤 547）：常驻 dropbear 每来一个连接就生一个子进程，看它有没有子进程
ssh_active() { p=$(cat /tmp/dropbear_claude.pid 2>/dev/null); [ -n "$p" ] && ps -o ppid,comm 2>/dev/null | awk -v p="$p" '$1 == p && $2 == "dropbear" { f = 1 } END { exit !f }'; }
# 这些情况下不关 Wi-Fi：在充电（常在线）；keep-wifi 标记两小时内有效（NAS 的 hold 开关会放它）；Claude 正连着
keep() { online_on_charge || [ -n "$(find $D/keep-wifi -mmin -120 2>/dev/null)" ] || ssh_active; }
last_sync() { num last-sync 0; }
do_sync() {
  sh $D/fetch.sh dash.txt $D/dash.new && mv $D/dash.new $D/dash.txt && date +%s > $D/last-sync
  sh $D/sync.sh
  [ -f $D/tailscale-always ] && [ -x $T/start.sh ] && sh $T/start.sh >/dev/null 2>&1
}

# ---- 电源事件：屏保 / 休眠 / 唤醒 ----
(
  lipc-wait-event -m com.lab126.powerd goingToScreenSaver,readyToSuspend,wakeupFromSuspend,outOfScreenSaver 2>/dev/null | while read ev rest; do
    chg=$(lipc-get-prop com.lab126.powerd isCharging 2>/dev/null)
    case "$ev" in
      goingToScreenSaver)
        log "进屏保（充电 $chg）"; sleep 2; sh $D/draw.sh nofetch ;;
      readyToSuspend)
        if online_on_charge; then
          lipc-set-prop -i com.lab126.powerd deferSuspend 600            # 充电中：推迟休眠，停在锁屏画面但保持联网（系统会反复来问，每次都推迟）
        elif keep; then
          # 步骤 566（用户要求）：Claude 正在远程维护（NAS 的 hold 开着，或 SSH 正连着）→ 用电池、锁着屏也先不休眠、不断网，
          # 让它把活干完。维护结束（hold 撤销、连接都断开）后，系统下一次来问就正常休眠，Wi-Fi 由主循环照常关掉。
          # 保险：一次锁屏里最多这样撑 3 小时——防止一条没断干净的连接把电耗光。
          now=$(date +%s); since=$(cat /tmp/claude-defer-since 2>/dev/null || echo 0)
          [ "$since" -gt 0 ] || { since=$now; echo $now > /tmp/claude-defer-since; log "锁屏了，但远程维护还在进行：先不休眠、保持联网"; }
          if [ $((now - since)) -lt 10800 ]; then
            lipc-set-prop -i com.lab126.powerd deferSuspend 600
          elif [ ! -f /tmp/claude-defer-capped ]; then
            touch /tmp/claude-defer-capped; log "远程维护在锁屏里已经撑了 3 小时，不再推迟休眠"
          fi
        elif [ -f $D/wake-on-battery ] && [ ! -f $D/no-wake ]; then
          lipc-set-prop -i com.lab126.powerd rtcWakeup $(cfg interval 3600)
        fi ;;
      wakeupFromSuspend)
        ( sleep 3
          [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = active ] && exit 0      # 是你按醒的，不是定时醒的：交给主循环
          wiv=$(cfg wifi-interval 0)
          if [ "$wiv" -gt 0 ] && [ $(( $(date +%s) - $(last_sync) )) -ge $(( wiv - 120 )) ]; then
            was=1; wifi_enabled || { was=0; wifi_on; }
            if wait_wifi 45; then do_sync; log "屏保中定时同步了一次"; else log "屏保中想同步，但 Wi-Fi 没连上"; fi
            [ $was = 0 ] && ! keep && wifi_off "定时同步完"
          fi
          sh $D/draw.sh nofetch ) & ;;
      outOfScreenSaver) rm -f /tmp/claude-defer-since /tmp/claude-defer-capped ;;
    esac
  done
) &

# ---- 菜单里的"同步您的 Kindle"（步骤 543）----
# 点它的时候系统会发一个 SyncMyKindle 事件（亚马逊那边已经没什么可同步的了）。这里接到我们自己的同步上：
# 开 Wi-Fi（没开的话）→ 拉新书和封面、上传划线、更新锁屏数据 → 屏幕底部显示结果，几秒后消失。
# 同步完立刻关 Wi-Fi（步骤 547）；NAS 上 hold 开着或 Claude 正连着时不关，留给远程维护。
# 手动同步的全过程（步骤 574 抽成函数，两处用：点了"同步您的 Kindle"；在"打开无线连接？"里点了"是"）。参数：记进日志的一句话
manual_sync() {
  [ -n "$(find /tmp/claude-manual-sync -mmin -3 2>/dev/null)" ] && return 0        # 上一次还在跑
  ( touch /tmp/claude-manual-sync; rm -f /tmp/claude-wifi-off-asap; nooff=""        # 用户自己要同步：之前留下的"尽快关 Wi-Fi"标记作废（步骤 575）
    log "$1"
    sleep 2                                                                      # 等菜单收起来再画提示
    sh $D/toast.sh show "正在和 NAS 同步…"
    wifi_enabled || { wifi_on; log "手动同步：打开 Wi-Fi"; }
    if wait_wifi 40; then
      do_sync
      r=$(cat /tmp/claude-sync.result 2>/dev/null)
      case "$r" in
        ""|fail) msg="连不上 NAS，稍后再试" ;;
        *) set -- $r; msg="已和 NAS 同步"
           [ "${1:-0}" -gt 0 ] && msg="$msg  ·  新书 $1 本"
           [ "${2:-0}" = 1 ] && msg="$msg  ·  划线已归档"
           [ "${1:-0}" = 0 ] && [ "${2:-0}" = 0 ] && msg="$msg  ·  没有新东西" ;;
      esac
    else
      msg="Wi-Fi 没连上，没同步成"; nooff=1      # 步骤 562：没连上时不关 Wi-Fi——你可能正在选网络（11-26 就是在这里把选网络的窗口关死的）；留给"5 分钟没流量自动关"
    fi
    log "手动同步结果：$msg"
    sh $D/toast.sh show "$msg"
    # 步骤 547（用户要求）：同步完立刻关 Wi-Fi，不等"5 分钟没流量"。例外：在充电、NAS 那边要求保持在线（hold）、Claude 正连着、这次没连上
    if [ -z "${nooff:-}" ] && wifi_enabled && ! keep; then wifi_off "手动同步完"; fi
    sleep 4; sh $D/toast.sh hide
    rm -f /tmp/claude-manual-sync ) &
}
(
  lipc-wait-event -m com.lab126.kaf SyncMyKindle 2>/dev/null | while read ev rest; do
    manual_sync "点了「同步您的 Kindle」"
  done
) &

# ---- 顶栏"同步"按钮（步骤 577）----
# 按钮点下去，系统经"脚本启动器"运行 /mnt/us/claude/btn-sync.sh，它只放一个记号 /tmp/claude-sync-now；这里每秒看一眼，看到就同步。
# 这条路不经过系统自己的同步菜单，所以不会弹"打开无线连接？"。
( while :; do [ -f /tmp/claude-sync-now ] && { rm -f /tmp/claude-sync-now; manual_sync "点了顶栏的「同步」"; }; sleep 1; done ) &

# ---- 替你点"打开无线连接？"里的"是"（步骤 576，用户要求）----
# 用电池时点"同步您的 Kindle"，系统会先弹一个"打开无线连接？"。这个弹窗出现时没有任何事件可以订阅，只能看窗口列表：
# 屏幕亮着、前台是主页、无线关着时，每秒看一眼有没有系统弹窗（一次约 0.03 秒）；别的时候每 4 秒才看一次条件。
# （第一版还要求"没在充电"，结果用户插着电手动开飞行模式来测试时它不工作——11-27 00:53。充不充电不该是条件。）
# 看到弹窗 → 叫界面把"打开无线连接？"这一个弹窗收起来。如果弹着的是别的弹窗，这条命令对它不起作用、窗口还在，那就什么都不做；
# 窗口确实消失了 → 说明就是它 → 直接做同步（开 Wi-Fi、同步、关 Wi-Fi，和你点了"是"再点同步一样）。
# 停用：放一个 /mnt/us/claude/no-auto-yes 文件后重启小管家。
alert_up() { DISPLAY=:0 xwininfo -root -tree 2>/dev/null | grep -q 'N:pillowAlert_.*simpleAlertShow.*IsViewable'; }
[ -f $D/no-auto-yes ] || (
  while :; do
    if [ "$(lipc-get-prop com.lab126.powerd state 2>/dev/null)" = active ] && [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.booklet.home ] && ! wifi_enabled; then
      n=0
      while [ $n -lt 4 ]; do
        if alert_up; then
          lipc-set-prop com.lab126.pillow pillowAlert '{"clientParams":{"alertId":"turnWirelessOnAlert","hide":true}}' 2>/dev/null
          sleep 1
          if alert_up; then log "有个系统弹窗，但不是「打开无线连接？」，不管它"; sleep 15
          else manual_sync "替你点了「打开无线连接？」的「是」"; sleep 20; fi
          break
        fi
        sleep 1; n=$((n+1))
      done
    else
      sleep 4
    fi
  done
) &

# ---- 你自己拨飞行模式开关（步骤 548）----
# Wi-Fi 是被"停用接口"关着的时候，界面上的飞行模式开关显示的是"没开飞行模式"。你要是想手动上网，把飞行模式开一下再关掉：
# 这里看到总开关被拨回"开"、而接口还停用着，就把接口也启用。之后按"手动开 Wi-Fi"处理（顺便同步，5 分钟没流量自动关）。
(
  lipc-wait-event -m com.lab126.cmd wirelessEnableChanged 2>/dev/null | while read ev val rest; do
    self=$(cat /tmp/claude-wifi-self 2>/dev/null || echo 0)
    [ $(( $(date +%s) - self )) -le 8 ] && continue                          # 小管家自己刚动过开关：不是你拨的
    if [ "$val" = 1 ] && ! wifi_enabled; then iface_set 0; log "你关掉了飞行模式：把 Wi-Fi 接口也启用"; fi
    # 步骤 574（用户要求"那一下能不能你代劳"）：用电池时点同步，系统先弹"打开无线连接？"；点了"是"以后本来还得再点一次同步。
    # 现在：无线一被你打开，这里直接把同步做完（提示条、同步、关 Wi-Fi 都和点同步一样），不用再点第三下。
    # 不想要这个行为：放一个 /mnt/us/claude/no-sync-on-wireless 文件。
    if [ "$val" = 1 ] && [ ! -f $D/no-sync-on-wireless ] && ! charging; then manual_sync "你打开了无线：直接替你同步"; fi
  done
) &

# 启动时：把 Wi-Fi 接口拨回"启用"（步骤 562）。它如果被留在"停用"，主屏会画不出来；这一步让每次开机都自己纠正。
if lipc-hash-prop -n com.lab126.cmd disableInterfaces 2>/dev/null | grep -q "wifi = (1)"; then
  iface_set 0; log "启动时发现 Wi-Fi 接口被停用着，已启用（这个状态会让主屏空白）"
fi

# ---- 主循环（每 30 秒一拍）----
acc=0; lastapp=""; last_try=0; last_books=0; last_act=$(date +%s); last_tx=0; charge_since=0
while :; do
  if ! { [ -f /tmp/dropbear_claude.pid ] && kill -0 $(cat /tmp/dropbear_claude.pid) 2>/dev/null; }; then
    ( cd /mnt/us/koreader && ./dropbear -E -R -s -p 2233 -P /tmp/dropbear_claude.pid ) >/dev/null 2>&1
  fi
  iptables -S INPUT 2>/dev/null | grep -q -- "--dport 2233" || iptables -A INPUT -p tcp --dport 2233 -j ACCEPT
  pst=$(lipc-get-prop com.lab126.powerd state 2>/dev/null); app=$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null); now=$(date +%s)

  # 阅读计时
  [ "$app" != "$lastapp" ] && { log "前台应用 → $app"; lastapp=$app; }
  # 步骤 621（用户要求）：远程调试期间不计时。有调试标记时问 dbg.sh：冻结中返回 0；标记太久没人碰、或屏幕睡了，它会顺手收掉并记下这一段。
  frozen=0; if [ -f /tmp/claude-debug ] && sh $D/dbg.sh tick "$pst"; then frozen=1; fi
  if [ "$pst" = active ] && [ "$app" = com.lab126.booklet.reader ] && [ $frozen = 0 ]; then acc=$((acc + 30)); fi
  if [ $acc -ge 60 ]; then f=$D/reading/$(date +%F); echo $(( $(num reading/$(date +%F) 0) + acc )) > $f; acc=0; fi

  if [ "$pst" = active ]; then
    # 到点了：自己开 Wi-Fi 同步一次
    aiv=$(cfg wifi-interval 0)      # 步骤 547：默认 0 = 用电池时不自己开 Wi-Fi，只在你点"同步您的 Kindle"时开；写个秒数进去可以恢复定时同步
    if [ "$aiv" -gt 0 ] && ! wifi_enabled && [ $((now - $(last_sync))) -ge $aiv ] && [ $((now - last_try)) -ge 600 ]; then
      last_try=$now
      wifi_enabled || { wifi_on; log "到点了，开 Wi-Fi 同步"; }
      if wait_wifi 40; then do_sync; else log "Wi-Fi 没连上，下次再试"; fi
      last_act=$(date +%s)
    # 你手动开了 Wi-Fi：顺便同步（十分钟内同步过就不重复）
    elif wifi_up && [ $((now - $(last_sync))) -ge 600 ] && [ $((now - last_try)) -ge 600 ]; then
      last_try=$now; do_sync; log "Wi-Fi 开着，顺便同步了一次"
    fi
    # Wi-Fi 开着但没什么流量：到时间就关
    if wifi_enabled; then
      tx=$(cat /sys/class/net/wlan0/statistics/tx_bytes 2>/dev/null || echo 0)
      [ $((tx - last_tx)) -gt 6000 ] && last_act=$now          # 这一拍发出去超过 6KB 才算"在用"
      last_tx=$tx
      if [ $((now - last_act)) -ge $(cfg wifi-idle 300) ] && ! keep; then wifi_off "$(( (now - last_act) / 60 )) 分钟没有流量"; last_act=$now; fi
    else
      last_act=$now
    fi
  fi
  # 充电上限（步骤 538，护电池）：把充电器的"充到多少伏为止"从出厂的 4350mV 调低（默认 4200mV，大约九成电）。
  # 到了这个电压充电器就不再往电池里灌，但仍然给机器供电，电池不会反复充放。重启后系统会恢复出厂值，所以每一拍都核对一次。
  # 调整：charge-cv 文件里写毫伏数；放一个 charge-full 文件 = 这一次充满（到 99% 或拔电后自动撤销）
  CH=/sys/devices/system/wario_charger/wario_charger0
  if [ -f $D/charge-full ]; then
    want=4350
    { [ "$(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null)" -ge 99 ] || [ "$(cat $CH/connected 2>/dev/null)" != 1 ]; } && { rm -f $D/charge-full; log "充满一次的标记已撤销"; }
  else
    want=$(cfg charge-cv 4200)
  fi
  curcv=$(cat $CH/cv_prm 2>/dev/null | sed 's/mV//')
  if [ -n "$curcv" ] && [ "$curcv" != "$want" ] && [ "$want" -ge 4000 ] && [ "$want" -le 4350 ]; then
    echo $want > $CH/cv_prm 2>/dev/null && log "充电上限电压 ${curcv}mV → ${want}mV（电量 $(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null)%）"
  fi
  # 充电中：保证 Wi-Fi 开着；停在锁屏里时每小时同步一次并换一句话
  if online_on_charge; then
    wifi_enabled || { wifi_on; log "在充电，打开 Wi-Fi 保持在线"; }
    [ $charge_since -gt 0 ] || charge_since=$now
    backup_tick                                   # 步骤 583：充电时自动备份（见上面的 backup_tick）
    # 在线的时候每 5 分钟看一眼有没有新书（只取一个很小的清单）
    if wifi_up && [ $((now - last_books)) -ge 300 ]; then last_books=$now; sh $D/sync.sh; fi
    if [ "$pst" != active ] && [ $((now - $(last_sync))) -ge $(cfg interval 3600) ] && [ $((now - last_try)) -ge 600 ]; then
      last_try=$now; wait_wifi 30 && do_sync; sh $D/draw.sh nofetch; log "充电待机中，同步并换了一句（电量 $(lipc-get-prop com.lab126.powerd battLevel 2>/dev/null)%，电压 $(cat /sys/class/power_supply/max77696-battery/voltage_now 2>/dev/null)mV）"
    fi
  fi
  online_on_charge || charge_since=0
  # 远程维护收尾（步骤 547）：Claude 干完活会放这个标记；等它断开连接、也没有别的理由保持在线，就马上关 Wi-Fi
  # 步骤 575：这个标记以前会"过期不作废"——放下它的时候 Wi-Fi 要是已经关了，它就一直留着，等用户下一次开 Wi-Fi（点同步）时
  # 立刻把 Wi-Fi 关掉，正好和手动同步打架（11-27 00:18 出过：用户点了"是"，一秒后 Wi-Fi 被它关掉，同步又把它打开）。
  # 现在：Wi-Fi 本来就关着、或者正在手动同步、或者标记已经放了 10 分钟以上 → 标记直接作废，什么都不做。
  if [ -f /tmp/claude-wifi-off-asap ]; then
    if ! wifi_enabled || [ -n "$(find /tmp/claude-manual-sync -mmin -3 2>/dev/null)" ] || [ -z "$(find /tmp/claude-wifi-off-asap -mmin -10 2>/dev/null)" ]; then rm -f /tmp/claude-wifi-off-asap
    elif ! keep; then rm -f /tmp/claude-wifi-off-asap; wifi_off "远程维护结束"; fi
  fi
  sleep 30
done
