#!/system/bin/sh
# CP7 headless guest boot (M18). Started from tools/build_and_run.ps1 with nohup; logs to ../logs.
R=/data/local/tmp/lego
cd $R/bin || exit 1
mkdir -p $R/user $R/logs
export LD_LIBRARY_PATH=$R/bin
# First bring-up: native fast paths that assume x86 TSO off (memory-ordering safety).
export LEGO_NATIVE_LOCK_ELIDE=0 LEGO_NATIVE_MEMOPS=0 LEGO_NATIVE_LIGHT_MARKERS=0
exec ./legodimensions \
  --game_data_root=$R/game/disc \
  --update_data_root=$R/game/tu23 \
  --user_data_root=$R/user \
  --headless=true \
  --updates_check=false \
  --discord_rpc=false \
  --toypad_app_autostart=false \
  --invalid_function_nonfatal=true \
  --log_file=${LOG:-$R/logs/cp7.log} \
  --log_flush_interval=1 \
  --log_max_file_size_mb=5 \
  --log_max_files=4 \
  "$@"