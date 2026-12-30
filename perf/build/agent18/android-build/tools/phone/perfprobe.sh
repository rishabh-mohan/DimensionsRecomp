#!/system/bin/sh
cd /data/local/tmp/lego
p=$(pidof legodimensions)
simpleperf record -p $p -g --duration 8 -f 1000 -o /data/local/tmp/lego/perf.data >/dev/null 2>/data/local/tmp/lego/perf.err
simpleperf report -i /data/local/tmp/lego/perf.data --sort comm,symbol --percent-limit 1.5 2>/dev/null | head -60
