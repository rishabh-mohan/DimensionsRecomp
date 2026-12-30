#!/system/bin/sh
# run_vkmode.sh <mode> [args]: one vkmemprobe mode, filtered output. M18.
cd /data/local/tmp/lego/test || exit 1
head -3 /proc/meminfo
timeout 180 ./vkmemprobe "$@" > /data/local/tmp/lego/logs/vkm.txt 2>&1; echo rc=$?
grep -v AdrenoVK /data/local/tmp/lego/logs/vkm.txt | sed -n '/^== [345]/,$p'
rm -f /data/local/tmp/lego/logs/vkm.txt
echo leftover=$(pidof vkmemprobe)
head -3 /proc/meminfo
