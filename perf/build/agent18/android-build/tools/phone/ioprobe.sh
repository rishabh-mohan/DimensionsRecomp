#!/system/bin/sh
p=$(pidof legodimensions)
grep -e rchar -e read_bytes /proc/$p/io
sleep 10
grep -e rchar -e read_bytes /proc/$p/io
top -H -b -n 1 -p $p | head -22
