#!/system/bin/sh
p=$(pidof legodimensions)
ls -l /proc/$p/fd 2>/dev/null | grep -v -e socket -e pipe -e anon_inode -e /dev/ | head -40
cat /proc/$p/task/*/stat 2>/dev/null | awk '{print $2, $3, $14+$15}' | sort -k3 -n -r | head -8
