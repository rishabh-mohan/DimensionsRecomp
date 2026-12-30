#!/system/bin/sh
pidof legodimensions
d=/sys/class/kgsl/kgsl-3d0
for f in gpubusy gpu_busy_percentage devfreq/cur_freq clock_mhz gpuclk; do echo "$f: $(cat $d/$f 2>&1)"; done
for i in 1 2 3 4 5; do cat $d/gpubusy 2>/dev/null; sleep 1; done
