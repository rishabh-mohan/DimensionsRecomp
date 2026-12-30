# CP8 headless Vulkan boot on N30 (Adreno 619): memory report (M18, 2026-11-27)

Each run lasted 240 s, launched by `tools\build_and_run.ps1 -Tag <tag>`. Logs are in `out\logs\<tag>*`.
- There is no presenter; `IssueSwap` submits the frame and drops it (patch 21).
- Input is nop, so the guest stays on its early boot/loading screens. Title and in-level were not reached.

| Run | Config | Pre-launch MemAvail | +5 s (GPU init + first swap done) | Steady / end of run | After exit | VmRSS (end) | PSS (end) | Native Heap | Graphics (dumpsys) | GL mtrack | Pipelines | Swaps |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| CP7 | no GPU (patch 20 only) | 3.98 GB | n/a | ~3.65 GB (-0.33) | n/a | 465 MB | n/a | n/a | n/a | n/a | 0 | 0 (STUCK-LOCK on CS 0x84959edc) |
| CP8a | defaults, `--gpu_plugin=xenos --gpu_backend=vulkan` | 4059 MB | 2971 MB (-1.09 GB) | 2968-2984 MB (-1.08 GB), flat | 4004 MB | 604 MB | 554 MB | 221 MB | 10.7 → 15.3 MB | 0.2 MB | 7 | 17.7k (~73/s) |
| CP8b | android-profile.toml 2B96ECF5 + opt 22-25 | 4000 MB | 2965 MB (-1.04 GB) | min 2797 MB (-1.20), ~2850 MB (-1.15) | 4064 MB | 675 MB | 611 MB | 239 MB | 23.2 → 27.4 MB | 0.2 MB | 17 | 6.9k (~29/s, framerate_limit=30) |
| CP8b+T1 | as CP8b + `readback_resolve='none'`, `vulkan_readback_resolve=false` | 4065 MB | 2925 MB (-1.14 GB) | min 2855 MB, ~2859 MB (-1.21) | 4056 MB | 659 MB | 595 MB | 239 MB | 13.9 → 11.5 MB | 0.2 MB | 17 | 7.2k (~29/s) |

Notes:
- **Milestones:**
  - The GPU plugin loads at t=0, the first log line ("Headless: GPU plugin 'xenos' loaded (backend 'vulkan'), no presenter").
  - The first VdSwap (`Headless swap #1`) comes at +4.7 s (CP8a), +6.6 s (CP8b) and +5.4 s (T1).
- **KGSL:** the 512 MiB shared-memory VkBuffer is committed eagerly at GPU init. It shows in MemAvailable (≈0.75 GB more than CP7) but not in PSS/RSS. GL mtrack stays at 0.2 MB, and `/sys/class/kgsl` is not readable from the shell.
- **CP8b vs CP8a is not like-for-like.** With the profile the guest gets further: 35 `INSTALL0_n.DAT` probes vs 1, and 10 more pipelines at +34 s. The extra ~+60 MB of PSS/Native Heap reflects more content loaded, not a regression. The profile key that unblocks it is not yet identified; likely candidates are `license_mask`, `toypad_emulation` and `updates_check`.
- **T1 vs CP8b:** PSS is 16 MB lower and dumpsys Graphics is 16 MB lower (no readback buffers). The MemAvailable difference is within run-to-run baseline noise (±65 MB). PC measured -173 MiB in-level, where the resolves happen.
- **Errors:** 0 `[error]`/`[critical]` lines. No lmkd kills, lowmemorykiller or DEBUG/tombstone lines in logcat. No leftover process. Phone logs total 3.3 MB.
- **Textures:** the Adreno 619 has no BC/DXT, so DXT textures decompress to RGBA8 (4-8x). The profile's texture_cache limits (160/320 MiB) are the cap for that.
