#!/system/bin/sh
p=$(pidof legodimensions)
for t in /proc/$p/task/*; do echo "$(cat $t/comm) $(awk '{print $14+$15}' $t/stat)"; done > /data/local/tmp/lego/cpu_a.txt
sleep 10
for t in /proc/$p/task/*; do echo "$(cat $t/comm) $(awk '{print $14+$15}' $t/stat)"; done > /data/local/tmp/lego/cpu_b.txt
paste /data/local/tmp/lego/cpu_a.txt /data/local/tmp/lego/cpu_b.txt | awk '{d=$NF-$(NF/2); if (d>5) print d, $0}' | sort -n -r
