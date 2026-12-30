# Timing matrix: AB6 timed A/B: native6pack (n6) vs native4bp (nat), perf-bilinear, attract-long route, 3D-only score; warm per-bin PSO cache; cap60 x3 rotating + uncapped x1 each

- matrix: <workspace>\build\agent8\s5\matrix-ab6.json (copy in matrix.json); out: <workspace>\build\agent8\s5\matrix\ab6-20261126-1243
- started 2026-11-26 12:43, ended 13:34; 10 runs (10 OK), 8 scored; desktop WinSta0\Default
- numbers: per arm the median of the run medians (min..max); deltas against the ref arm of the group; noise band = the ref arm's run-to-run spread (max-min)/median of its run medians
- flagged: 0 of 8 scored runs carry an excluding flag (light_phase, window_before_floor, or a sys flag on the interactive desktop) and are left out of the numbers below; see Flagged runs

## Group ab: ref nat (ref arm of the group), noise band +-0.1 %

| arm | OK/runs | valid | flagged | median ms (min..max) | spread % | p99 ms | p99.9 ms | >33/min | >100/min | fps | cpu cores | d median % | d p99 % | d >33/min % | verdict |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| nat | 3/3 | 3 | 0 | 16.8 (16.79..16.81) | 0.1 | 72.37 | 124.48 | 292.8 | 8.78 | 46.17 | 1.15 |  |  |  | ref |
| n6 | 3/3 | 3 | 0 | 16.8 (16.79..16.8) | 0.1 | 75.92 | 136.24 | 285.2 | 9.56 | 46.35 | 1.17 | 0 | 4.9 | -2.6 | within noise |
| n6U | 1/1 | 1 | 0 | 8.95 (8.95..8.95) | 0 | 61.58 | 104.99 | 235.8 | 6 | 87.96 | 1.57 | -46.7 | -14.9 | -19.4 | FASTER (outside noise) |
| natU | 1/1 | 1 | 0 | 8.97 (8.97..8.97) | 0 | 59.38 | 104.34 | 237.1 | 6 | 88.52 | 1.57 | -46.6 | -17.9 | -19 | FASTER (outside noise) |

## Runs

| # | round | arm | rep | status | valid | excl | boot s | ff->win s | frames | median ms | p99 ms | >33 | >100 | cpu | light | close | flags | run dir | notes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | cold | n6 | 0 | OK | True |  | 4.01 | 60 | 9157 | 16.7255 | 55.0594 | 663 | 8 | 1.127 | 0.000327618215573 | wm_close 0.8 s |  | 1243-cold-n6 |  |
| 2 | cold | nat | 0 | OK | True |  | 5.01 | 60 | 9006 | 16.7265 | 63.5125 | 656 | 11 | 1.163 | 0 | wm_close 0.7 s |  | 1247-cold-nat |  |
| 3 | 1 | n6 | 1 | OK | True |  | 5.01 | 90 | 8343 | 16.7907 | 70.7251 | 832 | 33 | 1.159 | 0 | wm_close 0.7 s |  | 1252-n6-r1 |  |
| 4 | 1 | nat | 1 | OK | True |  | 5 | 90 | 8481 | 16.7902 | 70.0292 | 845 | 19 | 1.153 | 0 | wm_close 0.7 s |  | 1257-nat-r1 |  |
| 5 | 2 | nat | 2 | OK | True |  | 5.01 | 90 | 8186 | 16.8129 | 76.6306 | 962 | 31 | 1.159 | 0 | wm_close 0.8 s |  | 1302-nat-r2 |  |
| 6 | 2 | n6 | 2 | OK | True |  | 5.01 | 90 | 8148 | 16.7988 | 76.4331 | 883 | 25 | 1.198 | 0 | wm_close 0.8 s | nongame_load | 1307-n6-r2 |  |
| 7 | 3 | n6 | 3 | OK | True |  | 6.01 | 90 | 8390 | 16.8022 | 75.9176 | 852 | 28 | 1.154 | 0 | wm_close 0.6 s |  | 1312-n6-r3 |  |
| 8 | 3 | nat | 3 | OK | True |  | 5 | 90 | 8311 | 16.795 | 72.3673 | 828 | 29 | 1.127 | 0 | wm_close 0.7 s |  | 1317-nat-r3 |  |
| 9 | 4 | n6U | 1 | OK | True |  | 4 | 90 | 20230 | 8.9476 | 61.5816 | 904 | 23 | 1.569 | 0.226297577854671 | wm_close 1.2 s |  | 1322-n6U-r1 |  |
| 10 | 4 | natU | 1 | OK | True |  | 5.02 | 90 | 20360 | 8.9731 | 59.3829 | 909 | 23 | 1.57 | 0.222200392927308 | wm_close 0.8 s |  | 1328-natU-r1 |  |

## Flagged runs

Excluding flags take the run out of the numbers above (it stays in results.csv; matrix_recheck.py --keep-flagged puts it back). Info flags are notes only.

| # | arm | rep | excluding flags | info flags | run dir |
|---|---|---|---|---|---|
| 6 | n6 | 2 |  | nongame_load | 1307-n6-r2 |
