#!/bin/zsh
# usage: simblock.sh <udid> <out.jsonl> <app> <prefix> <n> [KEY=VAL ...]  (env passed via SIMCTL_CHILD_)
U=$1; OUT=$2; APP=$3; P=$4; N=$5; shift 5
BID=$(plutil -extract CFBundleIdentifier raw $APP/Info.plist)
xcrun simctl install $U $APP
for kv in "$@"; do export SIMCTL_CHILD_${kv%%=*}=${kv#*=}; done
for i in $(seq 0 $N); do
  xcrun simctl terminate $U $BID >/dev/null 2>&1
  SIMCTL_CHILD_BENCH_LABEL=$P-$i xcrun simctl launch $U $BID >/dev/null
  sleep 5
done
xcrun simctl terminate $U $BID >/dev/null 2>&1
cp "$(xcrun simctl get_app_container $U $BID data)/Documents/bench.jsonl" $OUT
