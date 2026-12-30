#!/system/bin/sh
# One status line for pid $1 (M18 boot monitor); $2 = game log. No pipes needed on the adb side.
P=$1
L=${2:-/data/local/tmp/lego/logs/cp7.log}
if [ ! -d /proc/$P ]; then echo "EXITED pid=$P"; exit 0; fi
rss=$(sed -n 's/^VmRSS:[[:space:]]*//p' /proc/$P/status)
swp=$(sed -n 's/^VmSwap:[[:space:]]*//p' /proc/$P/status)
thr=$(sed -n 's/^Threads:[[:space:]]*//p' /proc/$P/status)
pss=$(sed -n 's/^Pss:[[:space:]]*//p' /proc/$P/smaps_rollup)
ma=$(sed -n 's/^MemAvailable:[[:space:]]*\([0-9]*\).*/\1/p' /proc/meminfo)
sf=$(sed -n 's/^SwapFree:[[:space:]]*\([0-9]*\).*/\1/p' /proc/meminfo)
last=$(tail -n 1 $L 2>/dev/null | cut -c1-160)
echo "pid=$P VmRSS=$rss Pss=$pss VmSwap=$swp Threads=$thr MemAvailableKB=$ma SwapFreeKB=$sf | $last"