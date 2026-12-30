#!/system/bin/sh
# CP7 triage run (M18): same as run_boot.sh but log file = $1, extra args after it. Bounded by `timeout`.
R=/data/local/tmp/lego
cd $R/bin || exit 1
export LD_LIBRARY_PATH=$R/bin
export LEGO_NATIVE_LOCK_ELIDE=0 LEGO_NATIVE_MEMOPS=0 LEGO_NATIVE_LIGHT_MARKERS=0
LOG=$1; shift
exec ./legodimensions \
  --game_data_root=$R/game/disc \
  --update_data_root=$R/game/tu23 \
  --user_data_root=$R/user \
  --headless=true \
  --updates_check=false \
  --discord_rpc=false \
  --toypad_app_autostart=false \
  --invalid_function_nonfatal=true \
  --log_file=$LOG \
  --log_flush_interval=1 \
  "$@"
