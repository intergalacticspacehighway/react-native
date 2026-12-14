#!/bin/zsh
# usage: abblock.sh <out-dir> <n> <label=envjson> ... : app already installed (dev.launchbench.rn); runs each config n+1 times interleaved (launch i of each config in turn)
F=$1; N=$2; shift 2
DEV=${DEV:-00008130-001A034C1110001C}; BID=dev.launchbench.rn; mkdir -p $F
for i in $(seq 0 $N); do
  for cfg in "$@"; do
    P=${cfg%%=*}; EXTRA=${cfg#*=}
    envj="{\"BENCH_LABEL\":\"$P-$i\"${EXTRA:+,$EXTRA}}"
    timeout 40 xcrun devicectl device process launch --device $DEV --terminate-existing --environment-variables "$envj" --json-output $F/l.json $BID > $F/err.txt 2>&1 || { echo "launch failed $P $i"; grep -m1 -i "locked\|error\|reason" $F/err.txt; }
    pid=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["result"]["process"]["processIdentifier"])' $F/l.json 2>/dev/null)
    sleep 5
    [[ -n $pid ]] && timeout 20 xcrun devicectl device process terminate --device $DEV --pid $pid > /dev/null 2>&1
    sleep 1
  done
done
xcrun devicectl device copy from --device $DEV --domain-type appDataContainer --domain-identifier $BID --source Documents/bench.jsonl --destination $F/all.jsonl > /dev/null 2>&1 || echo "copy failed"
