#!/bin/bash
# capture.sh SERIAL PKG OUT.perfetto-trace : one cold launch under Perfetto
set -e
S=$1; P=$2; O=$3
D=$(dirname "$0")
ACT=$(adb -s $S shell cmd package resolve-activity --brief -c android.intent.category.LAUNCHER $P | tail -1 | tr -d '\r')
adb -s $S shell am force-stop $P; sleep 1.5
adb -s $S shell 'perfetto --txt -c - -o /data/misc/perfetto-traces/sb.perfetto-trace --background' < $D/${CFG:-config.pbtx} >/dev/null
sleep 1.5
adb -s $S shell am start-activity -W -n $ACT | grep TotalTime
sleep 6.5
adb -s $S pull /data/misc/perfetto-traces/sb.perfetto-trace $O >/dev/null
adb -s $S shell am force-stop $P
echo saved $O
