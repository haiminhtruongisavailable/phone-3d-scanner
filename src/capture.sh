#!/bin/bash
# baseline v0 capture: phone IP Webcam -> Pi pi_grab (keyframes) -> laptop laptop_recv -> frames/
# usage: PHONE_IP=<phone ip> PI_IP=<pi ip> PI_SSH=<pi-user>@<pi-host> bash capture.sh
# ROOT defaults to $HOME/3dgs; the repo is expected at $ROOT/phone-3d-scanner.
# (no set -u: conda activate scripts use unset vars)
ROOT=${ROOT:-$HOME/3dgs}
B=${B:-$ROOT/phone-3d-scanner}
PHONE=${PHONE_IP:?set PHONE_IP to the phone IP}
PI=${PI_IP:?set PI_IP to the Pi IP}
PI_SSH=${PI_SSH:?set PI_SSH to <pi-user>@<pi-host>}
LAPTOP_RECV=${LAPTOP_RECV:-$B/build/laptop_recv}
MAXKF=90; MAXS=150; SHARP=-0.7; DIFF=4; KFPS=3
mkdir -p $B/frames $B/logs $B/build; rm -f $B/frames/*.jpg
S() { ssh -o BatchMode=yes $PI_SSH "$@"; }
echo "[capture] $(date '+%F %T %Z') phone=$PHONE maxkf=$MAXKF maxs=$MAXS sharp=$SHARP diff=$DIFF kfps=$KFPS" | tee $B/logs/capture_log.txt
S "pkill -x pi_grab; echo boot=\$(uptime -s) \$(vcgencmd get_throttled) \$(vcgencmd measure_temp)" | tee -a $B/logs/capture_log.txt
S "for k in \$(seq 0 6); do echo \"t=\$((k*30))s \$(date +%T) \$(vcgencmd measure_temp) \$(vcgencmd get_throttled) \$(vcgencmd measure_clock arm) \$(vcgencmd measure_volts core) cpu_load=\$(cut -d' ' -f1 /proc/loadavg)\"; sleep 30; done" > $B/logs/pi_temp_throttle.txt 2>&1 &
TP=$!
S "timeout $((MAXS+15)) ~/bv0/pi_grab $PHONE 8080 0.0.0.0 5600 ~/bv0/pi_stage_ms.csv $MAXKF $MAXS $SHARP $DIFF $KFPS" > $B/logs/pi_grab_out.txt 2>&1 &
sleep 3
$LAPTOP_RECV $PI 5600 $B/frames | tee $B/logs/laptop_recv_out.txt
sleep 2; kill $TP 2>/dev/null
scp -q $PI_SSH:bv0/pi_stage_ms.csv $B/logs/pi_stage_ms.csv
tr '\r' '\n' < $B/logs/pi_grab_out.txt | tail -1 | tee -a $B/logs/capture_log.txt
S "echo after: \$(vcgencmd get_throttled) \$(vcgencmd measure_temp)" | tee -a $B/logs/capture_log.txt
(cd $B/frames && sha256sum *.jpg > ../frames.sha256); echo "frames=$(ls $B/frames/*.jpg | wc -l)" | tee -a $B/logs/capture_log.txt
