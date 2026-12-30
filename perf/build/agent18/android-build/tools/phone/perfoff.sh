#!/system/bin/sh
cd /data/local/tmp/lego
p=$(pidof legodimensions)
simpleperf record -p $p -g --trace-offcpu -e cpu-clock --duration 6 -f 500 -o /data/local/tmp/lego/perf2.data >/dev/null 2>/data/local/tmp/lego/perf2.err
simpleperf report -i /data/local/tmp/lego/perf2.data --sort comm --percent-limit 1 2>/dev/null | head -40
for c in "Main XThread (F" XThread84CBBB70 XThread8ECD9B70 XThread96CF1B70 legodimensions; do
  echo "=== $c"
  simpleperf report -i /data/local/tmp/lego/perf2.data --comms "$c" -g caller --percent-limit 10 --max-stack 14 2>/dev/null | sed -n '8,60p'
done
