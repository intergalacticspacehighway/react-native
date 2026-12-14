#!/bin/zsh
# usage: block.sh <out-dir> <app-path> <label-prefix> <n> [extra-env-json]
# Installs the app (bundle dev.launchbench.rn), runs n cold launches (5 s each), copies bench.jsonl.
F=$1; APP=$2; P=$3; N=$4; EXTRA=$5
DEV=${DEV:-00008130-001A034C1110001C}; BID=dev.launchbench.rn
mkdir -p $F
timeout 180 xcrun devicectl device install app --device $DEV $APP > /dev/null 2>&1 || echo "install failed"
for i in $(seq 0 $N); do
  envj="{\"BENCH_LABEL\":\"$P-$i\"${EXTRA:+,$EXTRA}}"
  timeout 40 xcrun devicectl device process launch --device $DEV --terminate-existing --environment-variables "$envj" --json-output $F/l.json $BID > /dev/null 2>&1 || echo "launch failed $i"
  pid=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"]["process"]["processIdentifier"])' $F/l.json 2>/dev/null)
  sleep 5
  [[ -n $pid ]] && timeout 20 xcrun devicectl device process terminate --device $DEV --pid $pid > /dev/null 2>&1
  sleep 1
done
xcrun devicectl device copy from --device $DEV --domain-type appDataContainer --domain-identifier $BID \
  --source Documents/bench.jsonl --destination $F/$P.jsonl > /dev/null 2>&1 || echo "copy failed"
