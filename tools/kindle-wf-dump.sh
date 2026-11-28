#!/bin/bash
# 步骤 637：Kindle 上线时把它屏幕的波形文件（只读，/proc/eink/waveform/data）和相关信息取到 NAS。不改 Kindle 上任何东西。
K=~/nas-admin/bin/kindle-ssh; O=~/nas-admin/state/kindle/waveform-voyage
$K "cat /proc/eink/waveform/data" > $O.wbf.part 2>/dev/null
$K "echo md5=\$(md5sum < /proc/eink/waveform/data | cut -c1-32); cat /proc/eink/waveform/info /proc/eink/waveform/human_version /proc/eink/waveform/version; cat /sys/devices/platform/imx_epdc_fb/mxc_epdc_waveform_modes; for f in /proc/eink/panel/*; do echo \"== \$f\"; cat \$f 2>/dev/null | head -c 400; echo; done; echo == 固件里别的波形文件; find /opt /lib/firmware /usr/share /etc /var/local -iname \"*.wbf\" -o -iname \"*.wrf\" -o -iname \"*waveform*\" 2>/dev/null | head -20" > $O.info 2>&1
echo "本地 md5=$(md5sum < $O.wbf.part | cut -c1-32) 大小=$(stat -c %s $O.wbf.part)"; grep "^md5=" $O.info
mv -f $O.wbf.part $O.wbf
