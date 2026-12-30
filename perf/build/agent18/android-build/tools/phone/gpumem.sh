#!/system/bin/sh
# M18: per-process GPU memory of the game (dumpsys gpu --gpumem), one line
p=$(pidof legodimensions)
[ -z "$p" ] && { echo none; exit 0; }
dumpsys gpu --gpumem | grep -E "Global total|Proc $p total" | tr '\n' ' '
echo pid=$p
