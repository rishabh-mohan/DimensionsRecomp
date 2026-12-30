# M18 phone gameplay report: r1opt4 to r1opt7 (N30, Adreno 619), 2026-11-27

All runs were cold and used the CP8b config (`cp8\android-profile.toml`) unless noted. Times are PC local; the phone clock is +1 h.

## Runs

| run | config | title | story gate (LEDs) | furthest point | GPU-hung DbgPrint | STUCK-LOCK |
|---|---|---|---|---|---|---|
| r1opt4 | CP8b | +325 s | no | intro loop | - | - |
| r1opt5 | CP8b | +290 s | no (endless story-load screen) | story load | - | 4 |
| r1opt6 | CP8b + patch 28 | +281 s | +653 s | gandalf prompt (+724 s), then the fire cutscene is FROZEN from about +816 s | 4 (2 intro, 2 story) | 7 |
| r1opt7 | r1opt6 + readback_memexport_fast + vk_gpu_timing_log_s=5 | +279 s | +555 s | gandalf prompt (+625 s), then the fire cutscene is FROZEN from about +705 s, on the SAME frame | 2 (intro only) | 7 |

## Memory

| metric | r1opt6 | r1opt7 |
|---|---|---|
| peak VmRSS | 1,442 MB | 1,513 MB |
| peak PSS | 1,211 MB | 1,278 MB |
| min MemAvail | 1,928 MB | 1,918 MB |
| frozen-cutscene VmRSS | 1,340–1,348 MB | 1,109–1,415 MB |
| frozen-cutscene PSS | 1,089–1,111 MB | 914–1,176 MB |
| frozen-cutscene MemAvail | 2,064–2,289 MB | 2,097–2,320 MB |
| Native Heap | 402 MB | 405 MB |
| meminfo Graphics | 149 MB | 146 MB |
| GL mtrack | 0.2 MB | 0.2 MB |
| KGSL gpumem, frozen cutscene | 1,339–1,467 MiB | 1,469–1,530 MiB |
| KGSL gpumem, peak | 1,650 MiB | 1,845 MiB |

## GPU busy vs latency

From patch 29 (per-submission timestamps):

| phase | gpu_busy | fence_wait | per submission |
|---|---|---|---|
| intro | 97–98% | 81–92% | avg 38–76 ms, max 415–585 ms |
| story load | 87% | 84–88% | about 40 ms; 106–126 submissions per 5 s |
| frozen cutscene | 99–100% | 75–83% | 127 ms; 40 submissions per 5 s, about 8 swaps/s |

So the GPU is the bottleneck: the queue stays busy and the CP waits on it.

The off-CPU profile of the GPU Commands thread shows 91–99% in IssueDraw_MemexportReadback*Path → CheckSubmissionFenceAndDeviceLoss → vkWaitForFences, which is a per-memexport-draw queue drain.

`readback_memexport_fast=true` does NOT avoid the drain. FastPath falls back to FullPath 99.7% of the time (vulkan `command_processor.cpp` ~L4706–4716). The previous slot is only "ready" if its submission has completed. With two or more memexport draws of the same key in one submission, that is never true. So the r1opt7 A/B was effectively a no-op for memexport.

## Frozen frame verdict

The freeze is a real stall, not the dark-lighting bug on a static shot.
- The frame is byte-identical (md5 b02c0195) for more than 7 min in both r1opt6 and r1opt7. It is the same frame in both runs, so the stall is deterministic.
- The image is dark but not empty (faint scene detail on the right), so dark lighting affects how it looks. But nothing changes at all while:
  - the GPU executes 127 ms of work per frame;
  - VdSwap continues at 7–8/s;
  - the guest reads files at about 850 KB/s (rchar +8.5 MB in 10 s, page cache);
  - the keep-watch and Toypad LED refresh stay live.
- START at 16:19 and 16:20 did not change the image.
- The GPU-hung flag hypothesis is weakened: r1opt7 had no story-phase hang reports and still froze on the identical frame.
- Top remaining suspects:
  - (a) a cutscene clock that depends on something Android lacks. The audio is a NullAudioDriver here; the PC route used real SDL audio.
  - (b) the presented swap source is stale: the GPU renders but the result never reaches the front buffer.
  - Cheap discriminator: run the PC route with nop audio.

## Spinner

- XThread5CE97B70 runs at 96% of a core (r1opt6: 93%): sub_83FAF180 25% and sub_83FBF7D0 13% of cycles.
- Patch 28 lets the spin time out (the DbgPrint path), but it re-enters.
- The Audio Worker uses 53% of a core spinning in WaitMultiple / trylock / cas.

## lmkd and tombstones

- One lmkd pressure burst at 16:06:33–34 (intro, about +200 s, 244 lines): "device has enough memory … disable killing". MemFree dipped to 194 MB; MemAvail stayed at least 1.69 GB. No kills.
- No Fatal signal or tombstone lines. `/data/tombstones` itself is not readable.
