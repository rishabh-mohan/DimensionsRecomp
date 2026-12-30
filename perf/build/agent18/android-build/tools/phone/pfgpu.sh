#!/system/bin/sh
cd /data/local/tmp/lego
cat > /data/local/tmp/lego/pf.cfg <<'EOF'
buffers { size_kb: 8192 }
duration_ms: 3000
data_sources { config { name: "gpu.counters" gpu_counter_config { counter_period_ns: 10000000 } } }
data_sources { config { name: "android.gpu.memory" } }
EOF
perfetto --txt -c /data/local/tmp/lego/pf.cfg -o /data/local/tmp/lego/pf.trace 2>&1 | tail -5
ls -l /data/local/tmp/lego/pf.trace 2>&1
perfetto --query 2>&1 | grep -i -e gpu -e counter | head -20
