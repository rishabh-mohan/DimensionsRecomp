#!/system/bin/sh
# run_vkmemprobe.sh (pass 2): export fix, AHB size bisect, AHB chunked guest-style backing. M18.
cd /data/local/tmp/lego/test || exit 1
floor_ok() { a=$(awk '/MemAvailable/{print $2}' /proc/meminfo); [ "$a" -gt 2621440 ]; }
run() { echo; echo "### ./vkmemprobe $*"; if ! floor_ok; then echo "skip: MemAvailable low"; return; fi
  L=/data/local/tmp/lego/logs/vk.tmp; timeout 120 ./vkmemprobe "$@" > $L 2>&1; rc=$?; grep -v -E '^[[:space:]]*$|AdrenoVK' $L | sed -n '/^== [23]/,$p'; rm -f $L; echo "### rc=$rc leftover=$(pidof vkmemprobe)"; }
run export
run ahb 160 0 0
run ahb 192 0 0
run ahb 224 0 0
run ahb 255 0 0
run chunks 4 128
echo; head -3 /proc/meminfo