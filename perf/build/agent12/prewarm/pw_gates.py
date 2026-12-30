#!/usr/bin/env python3
"""pw_gates.py (M12): run gates and PASS checks for the PSO pre-warm A/B. Design: M16 build\\agent16\\prewarm\\
prewarm-design.md (f); review: M10 build\\agent10\\s5\\prewarm-design-review.md D10-D12. Read-only post of
harness\\run-game.ps1 gameplay run dirs (run.json, summary.json, input.csv, frames.csv, game.log).

usage:
  pw_gates.py --run C0=DIR --run C1=DIR --run W1=DIR [...] [--expect-fp HEX] [--min-pairs N] [--out FILE] [--json FILE]
  pw_gates.py --selftest [--smoke RUN_DIR]

Roles: C0 cold, no seed; C1 cold + seed (native-pso-seed.bin next to the run's exe, run.json seed_pso); W1 second boot
of a C1 run dir (warm + seed); W0 warm, no seed (optional, info only). ROLE:PAIR=DIR sets the pair id; otherwise the
k-th run of each role is pair k. Cold is compared only with cold (C1 vs C0) and warm only with warm (W1 vs W0, info).

Time axis: seconds since process start. Frame k ends at summary first_frame_s + cumsum(frames.csv interval_ms)/1000;
marks are input.csv `mark` rows (t_s); log events are game.log timestamps - run.json started.
Bands, by frame end time: startup [0, title), title [title, title_end), t2g [title, gameplay), gameplay
[gameplay, end), tail [end, ...), plus --band NAME=MARKA:MARKB.

Per-run gates (PASS / NODATA / FLAG / VOID; VOID runs and every pair with a VOID member are dropped):
  clean     exit_code 0, no WER, crash events or dumps, not exited early
  route     input_script steps_done == steps_total and no error
  fp        log fp (Native GPU [fp]) == --expect-fp (VOID); without --expect-fp: NODATA if absent
  marks     title, title_end, gameplay and end marks present and in order; frames.csv has interval_ms + pipeline_creations
  class     cache cold (opened 0 bytes, or rejected) / warm (opened > 0 bytes). Seeded = run.json seed_pso, a seed
            file or dir (s5_gates.pso_seed_state), or the log seed line. C0 = cold unseeded; C1 = cold seeded with a
            seed_pso record AND the log seed line; W1 = warm seeded with the log seed line; W0 = warm unseeded; any
            other combination -> VOID. seed_pso problems -> FLAG. seed_xenos / seed_cache set -> VOID (C0/C1), FLAG (W).
  flush     "pipeline cache flushed on close library=done" -> PASS; library=skipped, "pipeline cache flush skipped; ..."
            (no time left / a save still running) or no line -> FLAG
  seedfail  seeded runs: failed/of > 1 % from the drain line "seed pipelines compiled= failed= ... of=", else the
            startup line failed / seed recipes (synchronous seed, LEGO_NATIVE_PSO_SEED_THREADS=0) -> FLAG (D11d)
  seedwork  "N seed pipeline workers still compiling after N ms", "device removed; seed pipeline workers stopped",
            "seed pipeline worker failed to start", "no seed pipeline worker started; ..." or drain stopped=true
            -> FLAG (these WARN lines are kept out of S4)
  warm      W1/W0: startup compiled > 0, seed pipelines queued ("compiling N seed pipelines") or drain compiled > 0
            -> FLAG
  warn      hard Native GPU lines (failed draw, cache unavailable / write / replace, gave up, E_INVALIDARG,
            ignoring invalid recipes) -> FLAG
PASS checks (C1 vs C0; medians over the non-VOID runs of each arm; "every pair" = every complete C0/C1 pair):
  P1 gameplay-band PSO compiles: median C1 <= 5 % of median C0, and in every pair (C0 must be > 0). Source: PSO stats
     intervals (LEGO_NATIVE_PSO_STATS, apportioned to the band pro rata, ~10 s resolution) when every C0/C1 run has
     them, else frames.csv pipeline_creations (--compile-src)
  P2 gameplay >=100 ms hitches: median C1 < median C0, and in every pair (<= when C0 is 0)
  P3 startup->title >=100 ms hitches: median C1 <= median C0, and in every pair (D12)
  P4 time to "D3D12 ready": median C1 <= median C0 + 0.5 s
  P5 every C1 run's seed is done before its gameplay mark: the drain line "seed pipelines compiled=..." (or, with no
     seed workers, the startup pipelines line)
  P6 the close-flush line (flushed, or a skipped variant; skipped stays a soft FLAG) in every run of every arm, per
     close_method (D12)
  P7 title-band median fps: median C1 >= 0.98 x median C0 (D12)
  P8 peak_ws_mb: median C1 <= median C0 + 150 MB (D12)
  P9 complete C0/C1 pairs >= --min-pairs, and one log fp across all runs
  P10 PSO saves summary "mutex held ... worst Y ms" <= 5 ms in every C0/C1 run (M10 G2 / code review C3); a run
     without the summary line (LEGO_NATIVE_PSO_STATS off) -> NODATA, a soft CHECK
  W  every W1 run: startup compiled = 0, no seed pipelines queued, drain compiled = 0 (or absent). A fully warm W1
     loads every seed recipe from the library, so it has no compiling/drain lines. M10 G1: a W1 that requeues only
     its C1's failed seed recipes (startup compiled 0, queued <= paired C1 drain failed, drain compiled <= queued) is
     a soft CHECK; startup compiled > 0 or queued > C1 failed is a FAIL. The detail names the paired C1's close flush
     (library=skipped / skipped / missing) as the likely cause (G-N4).
  P2 is strict per pair (every pair C1 < C0, equal only at 0), as D12 says; that is stricter than a CI test (G-N3).
  P6 does not require the Quit Game close path (D11c / code review C4, G-N1); flush elapsed_ms is in the flush gate.
Soft checks (PASS-WITH-CHECKS): FLAG runs; S2 W1 startup loaded vs the paired C1's last "saved N startup pipeline
  recipes" (N .. N + seed recipes; INFO if not checkable); S3 W1 comes from the paired C1 run dir (seed_pso.warm_from
  for kit psowarm runs, else the W1 exe dir); Native GPU warning kinds in C1/W1 that no C0 run has; more than one seed
  sha256; skipped flushes; S6 C1 "pipeline cache saved" lines with a >=50 ms frame within +-1 frame, beyond the most
  any C0 run shows (only when save lines are logged).
Info: I1 seed_pso fp vs fp_expected (K1), I2 "removed N stale pipeline cache temporaries" (G-N2), >=50 ms hitches per
  band, the t2g band, compile_ms / blocking_ms, drain
  margin, W1 vs W0. run.json is read with the kit's seed_pso.json fallback (-> class FLAG); bin = seed_pso.stage_from
  when present (M10 K-S1). A psowarm record without a seed (W0) is not seeded.
Last line: "RESULT: PASS|PASS-WITH-CHECKS: <soft>|FAIL: <reasons>". Exit 0 = PASS or PASS-WITH-CHECKS, 1 = FAIL,
2 = usage. Seed / drain / seed fp / flush / skip / worker / stale formats: M16 build\\agent16\\prewarm\\
prewarm-phase2.diff (3AB5DC70; rev 2 0973BC76); their k=v fields are parsed tolerantly. Other formats (stats, saved
recipes, "pipeline cache saved", "PSO saves:"): pso_post.py RX (copied; pre-existing, not in the prewarm diff).
"""
import argparse, bisect, collections, csv, datetime, hashlib, json, os, re, shutil, statistics, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from s5_gates import fnum, rjson, gate, pso_seed_state, load_run, bin_of, pso_warm_from  # noqa: E402  (build\agent12\prewarm\s5_gates.py)

ROLES = ('C0', 'C1', 'W1', 'W0')
WANT = {'C0': ('cold', False), 'C1': ('cold', True), 'W1': ('warm', True), 'W0': ('warm', False)}
RANK = {'PASS': 0, 'NODATA': 1, 'FLAG': 2, 'VOID': 3}
F = r'([\d.]+)'
LINE = re.compile(r'^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?)\] \[(\w+)\] \[(\w+)\] \[t\d+\] (.*)$')
RX = {
    'fp': re.compile(r'Native GPU \[([0-9a-f]{16})\]'),
    'd3d12': re.compile(r'Native GPU.*D3D12 ready'),
    'cache_opened': re.compile(r'Native GPU: pipeline cache (.+) opened \((\d+) bytes\)'),
    'cache_rejected': re.compile(r'Native GPU: pipeline cache (.+) rejected by the driver'),
    'seed': re.compile(r'Native GPU: using startup pipeline seed (.+) with (\d+) recipes'),
    'startup': re.compile(r'Native GPU: startup pipelines loaded=(\d+) compiled=(\d+) failed=(\d+) resident=(\d+) '
                          r'elapsed_ms=' + F),
    'stats_interval': re.compile(r'Native GPU PSO stats, last ' + F + r' s: (\d+) frames, ' + F + r' fps, worst ' + F +
                                 r' ms, (\d+) hitches, (\d+) compile frames; (\d+) compiles, ' + F + r' ms \(' + F +
                                 r' ms blocking\), (\d+) misses, (\d+) hits, (\d+) skipped draws'),
    'stop_stats': re.compile(r'Native GPU: pipeline cache hits=(\d+) misses=(\d+) stored=(\d+) saves=(\d+)'),
    'recipes_saved': re.compile(r'Native GPU: saved (\d+) startup pipeline recipes'),
    # M16 prewarm-phase2.diff 3AB5DC70 (pipeline_library.cpp)
    'seed_start': re.compile(r'Native GPU: compiling (\d+) seed pipelines on (\d+) background threads'),
    'seed_done': re.compile(r'Native GPU: seed pipelines (compiled=.*)$'),
    'seed_fp': re.compile(r'Native GPU: startup pipeline seed (.+) fp ([0-9a-fA-F]+) != build fp ([0-9a-fA-F]+); all (\d+) '
                          r'recipes passed the name check'),
    'flush_skip': re.compile(r'Native GPU: pipeline cache flush skipped; (.*)$'),
    'flush': re.compile(r'Native GPU: pipeline cache flushed on close (library=.*)$'),
    'seed_workers': re.compile(r'Native GPU: (\d+) seed pipeline workers still compiling after (\d+) ms'),
    'seed_removed': re.compile(r'Native GPU: device removed; seed pipeline workers stopped'),
    'seed_nostart': re.compile(r'Native GPU: (seed pipeline worker failed to start: .*|no seed pipeline worker started; .*)$'),
    'stale_tmp': re.compile(r'Native GPU: removed (\d+) stale pipeline cache temporaries'),   # rev 2 (0973BC76) L151
    # pre-existing (not in the prewarm diff); pso_post.py RX, real line e.g. psorows 20261126-004339-s0-ref-cold L3027
    'cache_saved': re.compile(r'Native GPU: pipeline cache saved, (\d+) new pipelines, (\d+) bytes'),
    'sum_saves': re.compile(r'PSO saves: (\d+) written \((\d+) bytes\), (\d+) failed, (\d+) postponed; mutex held ' + F +
                            r' ms in total, worst ' + F + r' ms; copy ' + F + r' ms, allocation outside the mutex ' + F +
                            r' ms, write ' + F + r' ms; (\d+) retries, (\d+) allocations under the mutex'),
}
SAVES_FIELDS = ['written', 'bytes', 'failed', 'postponed', 'held_ms', 'held_worst_ms', 'copy_ms', 'alloc_ms', 'write_ms',
                'retries', 'under_lock']
SAVE_WORST_MS = 5.0   # M10 G2 / code review C3
IV_FIELDS = ['seconds', 'frames', 'fps', 'worst_ms', 'hitches', 'compile_frames', 'compiles', 'compile_ms',
             'blocking_ms', 'misses', 'hits', 'skipped']
HARD_WARN = ('invalidated by failed draw', 'pipeline cache unavailable', 'could not write pipeline cache',
             'could not replace pipeline cache', 'gave up after', 'E_INVALIDARG', '0x80070057',
             'ignoring invalid or incompatible pipeline recipes')
KNOWN_WARN = ('shader not present in AOT cache',)
HANDLED_WARN = ('pipeline cache flush skipped', 'seed pipeline worker')   # own gates (flush, seedwork); not in S4
CAVEATS = [
    'D12: a C1 seed built from C0 runs of the same route is best-case coverage (every gameplay PSO is in the seed).',
    'D12 / design limits: the NVIDIA DXCache warmed by earlier arms affects every arm (absolute compile ms are '
    'optimistic, ~2x per PSO on a real first install); interleave C0/C1 and keep "route-only" wording for untimed runs.',
    'Compile counts from PSO stats intervals are apportioned to bands pro rata (~10 s resolution); frames.csv '
    'pipeline_creations is per frame.',
]


def kv(s):
    """k=v pairs; numbers as float, true/false as bool, other words as str."""
    out = {}
    for k, v in re.findall(r'(\w+)=([\w.\-]+)', s or ''):
        n = fnum(v)
        out[k] = n if n is not None else ({'true': True, 'false': False}.get(v.lower(), v))
    return out


def worst(sts):
    return max(sts, key=lambda s: RANK[s]) if sts else 'PASS'


def med(xs):
    xs = [x for x in xs if x is not None]
    return statistics.median(xs) if xs else None


def t0_of(run):
    m = re.match(r'(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.(\d+))?', str(run.get('started') or ''))
    if m:
        return datetime.datetime.strptime(m.group(1) + '.' + (m.group(2) or '0')[:6].ljust(6, '0'), '%Y-%m-%dT%H:%M:%S.%f')
    e = fnum(run.get('started_epoch_s'))
    return datetime.datetime.fromtimestamp(e) if e else None


def norm_warn(msg):
    s = re.sub(r'0x[0-9A-Fa-f]+', '0x#', msg)
    s = re.sub(r'\b[0-9A-Fa-f]{8,}\b', '#', s)
    s = re.sub(r'\d+', '#', s)
    return s[:140]


def parse_log(path, t0):
    r = {'fp': None, 'fps': [], 't_d3d12': None, 'cache_path': None, 'cache_bytes': None, 'rejected': False,
         'seeds': [], 'startup': None, 'seed_done': None, 't_seed_done': None, 'seed_fp': None, 'flush': None,
         't_flush': None, 'flush_skip': None, 'stop_stats': None, 'iv': [], 'hard': [], 'warn_kinds': collections.Counter(),
         'known_warn': 0, 't_hard_exit': None, 'lines': 0, 'missing': not os.path.isfile(path),
         'seed_start': None, 'recipes_saved': None, 'seed_work': [], 't_startup': None, 't_saves': [],
         'sum_saves': None, 'stale_tmp': None}
    if r['missing']:
        return r
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            r['lines'] += 1
            if 'PSO saves:' in line:   # summary block line (pso_post searches the raw line); keep the last block's
                mm = RX['sum_saves'].search(line)
                if mm:
                    r['sum_saves'] = dict(zip(SAVES_FIELDS, [fnum(x) for x in mm.groups()]))
            m = LINE.match(line.rstrip('\r\n'))
            if not m:
                continue
            ts, lvl, _ch, msg = m.groups()
            gpu = 'Native GPU' in msg
            if not (gpu or 'pipeline' in msg or 'seed' in msg or 'hard-exiting' in msg or 'E_INVALIDARG' in msg
                    or '0x80070057' in msg):
                continue
            t = None
            if t0 is not None:
                fmt = '%Y-%m-%d %H:%M:%S.%f' if '.' in ts else '%Y-%m-%d %H:%M:%S'
                t = round((datetime.datetime.strptime(ts, fmt) - t0).total_seconds(), 3)
            if gpu and lvl in ('warning', 'warn', 'error', 'critical'):
                if any(k in msg for k in KNOWN_WARN):
                    r['known_warn'] += 1
                elif not any(k in msg for k in HANDLED_WARN):
                    r['warn_kinds'][norm_warn(msg)] += 1
            if any(k in msg for k in HARD_WARN):
                r['hard'].append(msg[:160])
            mm = RX['fp'].search(msg)
            if mm:
                if r['fp'] is None:
                    r['fp'] = mm.group(1)
                if mm.group(1) not in r['fps']:
                    r['fps'].append(mm.group(1))
            if r['t_d3d12'] is None and RX['d3d12'].search(msg):
                r['t_d3d12'] = t
            mm = RX['cache_opened'].search(msg)
            if mm and r['cache_bytes'] is None:
                r['cache_path'], r['cache_bytes'] = mm.group(1), int(mm.group(2))
            if RX['cache_rejected'].search(msg):
                r['rejected'] = True
            mm = RX['seed'].search(msg)
            if mm:
                r['seeds'].append((mm.group(1), int(mm.group(2))))
            mm = RX['startup'].search(msg)
            if mm and r['startup'] is None:
                r['startup'] = dict(zip(('loaded', 'compiled', 'failed', 'resident', 'elapsed_ms'),
                                        [fnum(x) for x in mm.groups()]))
                r['t_startup'] = t
            mm = RX['stats_interval'].search(msg)
            if mm:
                d = dict(zip(IV_FIELDS, [fnum(x) for x in mm.groups()]))
                d['t'] = t
                r['iv'].append(d)
            mm = RX['stop_stats'].search(msg)
            if mm:
                r['stop_stats'] = dict(zip(('hits', 'misses', 'stored', 'saves'), [fnum(x) for x in mm.groups()]))
            mm = RX['seed_done'].search(msg)
            if mm and r['seed_done'] is None:
                r['seed_done'], r['t_seed_done'] = kv(mm.group(1)), t
            mm = RX['seed_start'].search(msg)
            if mm and r['seed_start'] is None:
                r['seed_start'] = {'jobs': int(mm.group(1)), 'threads': int(mm.group(2)), 't': t}
            mm = RX['recipes_saved'].search(msg)
            if mm:
                r['recipes_saved'] = int(mm.group(1))
            if RX['cache_saved'].search(msg):
                r['t_saves'].append(t)
            mm = RX['stale_tmp'].search(msg)
            if mm:
                r['stale_tmp'] = (r['stale_tmp'] or 0) + int(mm.group(1))
            mm = RX['seed_fp'].search(msg)
            if mm:
                r['seed_fp'] = (mm.group(2), mm.group(3), int(mm.group(4)))
            mm = RX['seed_workers'].search(msg)
            if mm:
                r['seed_work'].append('%s seed workers still compiling after %s ms' % mm.groups())
            if RX['seed_removed'].search(msg):
                r['seed_work'].append('device removed; seed workers stopped')
            mm = RX['seed_nostart'].search(msg)
            if mm:
                r['seed_work'].append(mm.group(1)[:120])
            mm = RX['flush_skip'].search(msg)
            if mm:
                r['flush_skip'] = mm.group(1)[:120]
            else:
                mm = RX['flush'].search(msg)
                if mm:
                    r['flush'], r['t_flush'] = kv(mm.group(1)), t
            if 'Title terminated; hard-exiting process' in msg:
                r['t_hard_exit'] = t
    return r


def read_marks(path):
    marks = {}
    if not os.path.isfile(path):
        return marks
    with open(path, encoding='utf-8-sig', errors='replace') as f:
        ntail = max(0, len(f.readline().rstrip('\r\n').split(',')) - 5)   # gameplay_post.read_input layout
        for line in f:
            p = line.rstrip('\r\n').split(',')
            if len(p) < 5 + ntail or p[2] != 'mark':
                continue
            mid = p[3:len(p) - ntail]
            name = (mid[0] if mid else '').strip()
            name = name.split()[0] if name else ''
            t = fnum(p[0])
            if name and t is not None and name not in marks:
                marks[name] = t
    return marks


def read_frames(path, ff):
    if not os.path.isfile(path):
        return None
    with open(path, newline='', encoding='utf-8-sig', errors='replace') as f:
        rd = csv.reader(f)
        idx = {k: i for i, k in enumerate(next(rd, None) or [])}
        if 'interval_ms' not in idx or 'pipeline_creations' not in idx:
            return None
        ii, ip, im = idx['interval_ms'], idx['pipeline_creations'], idx.get('pipeline_creation_ms')
        fr = {'t': [], 'iv': [], 'pc': [], 'pm': []}
        t = ff
        for row in rd:
            if len(row) <= max(ii, ip):
                continue
            v = fnum(row[ii], 0.0)
            t += v / 1000.0
            fr['t'].append(t)
            fr['iv'].append(v)
            fr['pc'].append(fnum(row[ip], 0.0))
            fr['pm'].append(fnum(row[im], 0.0) if im is not None and im < len(row) else 0.0)
    return fr


def band_stats(fr, ivs, a, b):
    sel = [i for i, t in enumerate(fr['t']) if a <= t < b]
    iv = [fr['iv'][i] for i in sel]
    n, secs = len(iv), sum(iv) / 1000.0
    md = statistics.median(iv) if iv else 0
    out = {'a': round(a, 2), 'b': round(b, 2) if b < 1e8 else None, 'frames': n, 'secs': round(secs, 2),
           'fps_mean': round(n / secs, 2) if secs else None, 'fps_median': round(1000.0 / md, 2) if md > 0 else None,
           'ge100': sum(1 for v in iv if v >= 100), 'ge50': sum(1 for v in iv if v >= 50),
           'worst_ms': round(max(iv), 1) if iv else None,
           'compiles_frames': int(sum(fr['pc'][i] for i in sel)),
           'compile_ms_frames': round(sum(fr['pm'][i] for i in sel), 1)}
    c = cms = bl = cover = 0.0
    for x in ivs:
        if x['t'] is None or not x['seconds']:
            continue
        ov = min(b, x['t']) - max(a, x['t'] - x['seconds'])
        if ov > 0:
            w = ov / x['seconds']
            c += w * x['compiles']
            cms += w * x['compile_ms']
            bl += w * x['blocking_ms']
            cover += ov
    have = bool(ivs) and cover > 0
    out.update({'compiles_stats': round(c, 1) if have else None, 'compile_ms_stats': round(cms, 1) if have else None,
                'blocking_ms_stats': round(bl, 1) if have else None, 'stats_cover_s': round(cover, 1)})
    return out


def save_hitches(fr, ts):
    """Number of save times whose frame (the first frame ending at or after t) or a neighbour is >= 50 ms."""
    n = 0
    for t in ts:
        if t is None:
            continue
        i = bisect.bisect_left(fr['t'], t)
        if any(fr['iv'][j] >= 50 for j in range(max(0, i - 1), min(len(fr['iv']), i + 2))):
            n += 1
    return n


def analyse(rd, role, pair, a):
    run = load_run(rd)
    summ = rjson(os.path.join(rd, 'summary.json'))
    r = {'dir': rd, 'role': role, 'pair': pair, 'gates': {}, 'm': {}}
    g, m = r['gates'], r['m']
    # clean
    why = []
    if not run:
        why.append('no run.json')
    else:
        if fnum(run.get('exit_code')) != 0:
            why.append('exit_code %r' % run.get('exit_code'))
        for k in ('wer_seen', 'crash_events', 'dumps', 'exited_early'):
            if run.get(k):
                why.append(k)
    g['clean'] = gate('VOID' if why else 'PASS', '; '.join(why) or 'exit 0, close %s' % run.get('close_method'))
    # route
    isc = run.get('input_script') or {}
    sd, stt = isc.get('steps_done'), isc.get('steps_total')
    if not isc:
        g['route'] = gate('VOID', 'no input_script')
    elif isc.get('error') or sd is None or sd != stt:
        g['route'] = gate('VOID', 'steps %s/%s error %r' % (sd, stt, isc.get('error')))
    else:
        g['route'] = gate('PASS', '%s/%s steps (timeouts %s)' % (sd, stt, isc.get('timeouts')))
    log = parse_log(os.path.join(rd, 'game.log'), t0_of(run))
    # fp
    if a.expect_fp:
        g['fp'] = gate('PASS' if log['fp'] == a.expect_fp.lower() else 'VOID',
                       'log fp %s, expected %s' % (log['fp'], a.expect_fp.lower()))
    else:
        g['fp'] = gate('PASS' if log['fp'] else 'NODATA', 'log fp %s (no --expect-fp)' % log['fp'])
    if len(log['fps']) > 1:
        g['fp'] = gate('VOID', 'several fps in one log: %s' % ','.join(log['fps']))
    # marks + frames
    marks = read_marks(os.path.join(rd, 'input.csv'))
    need = [a.mark_title, a.mark_title_end, a.mark_gameplay, a.mark_end]
    miss = [n for n in need if n not in marks]
    ff = fnum(summ.get('first_frame_s'))
    if ff is None:
        ff = marks.get('first-frame', 0.0)
    fr = read_frames(os.path.join(rd, 'frames.csv'), ff)
    if miss:
        g['marks'] = gate('VOID', 'missing marks: %s' % ','.join(miss))
    elif not (marks[a.mark_title] < marks[a.mark_title_end] and marks[a.mark_title] < marks[a.mark_gameplay]
              < marks[a.mark_end]):
        g['marks'] = gate('VOID', 'marks out of order: %s' % {n: marks[n] for n in need})
    elif fr is None:
        g['marks'] = gate('VOID', 'frames.csv missing or without interval_ms / pipeline_creations')
    else:
        g['marks'] = gate('PASS', ' '.join('%s=%.2f' % (n, marks[n]) for n in need))
    # class
    ps = pso_seed_state(rd, run)
    seed_log = bool(log['seeds'])
    seeded = bool(ps['seeded']) or seed_log
    cache = 'cold' if log['rejected'] or log['cache_bytes'] == 0 else ('warm' if log['cache_bytes'] else None)
    want_cache, want_seed = WANT[role]
    items = []
    if cache is None:
        items.append(('VOID', 'no "pipeline cache ... opened" line'))
    elif cache != want_cache:
        items.append(('VOID', '%s cache in a %s arm' % (cache, want_cache)))
    if want_seed:
        if role == 'C1' and not isinstance(ps['record'], dict):
            items.append(('VOID', 'no seed_pso record'))
        if not seed_log:
            items.append(('VOID', 'no seed line in game.log (seed not loaded)'))
    elif seeded:
        items.append(('VOID', 'seeded (%s) in an unseeded arm' % ', '.join(
            x for x, y in (('seed_pso', ps['record']), ('seed file', ps['found']), ('log seed line', seed_log)) if y)))
    if ps['problems'] and (want_seed or not seeded):
        items.append(('FLAG', '; '.join(ps['problems'])))
    if run.get('seed_xenos') or run.get('seed_cache'):
        items.append(('VOID' if role.startswith('C') else 'FLAG', 'seed_xenos/seed_cache set'))
    r['cache_class'] = (cache or '?') + ('+seed' if seeded else '')
    g['class'] = gate(worst([s for s, _ in items]), '; '.join(w for _, w in items) or r['cache_class'],
                      cache_class=r['cache_class'])
    # flush
    if log['flush'] is not None:
        lib = log['flush'].get('library')
        g['flush'] = gate('PASS' if lib == 'done' else 'FLAG', 'flushed on close %s%s' % (
            log['flush'], '' if lib == 'done' else ' (library save %s)' % lib))
    elif log['flush_skip']:
        g['flush'] = gate('FLAG', 'flush skipped: %s' % log['flush_skip'])
    else:
        g['flush'] = gate('FLAG', 'no close-flush line')
    # seed drain: async workers log "seed pipelines compiled=.. of=.."; with no workers (LEGO_NATIVE_PSO_SEED_THREADS=0,
    # or nothing queued) the seed is done when the startup line is logged
    sdone, t_sdone, sdone_src = log['seed_done'], log['t_seed_done'], 'drain line'
    if sdone is None and seeded and log['seed_start'] is None and log['startup'] is not None:
        t_sdone, sdone_src = log['t_startup'], 'startup line (no seed workers)'
    elif sdone is None:
        sdone_src = 'none' if log['seed_start'] is None else 'workers started, no drain line'
    # seedfail
    rec = ps['record'] if isinstance(ps['record'], dict) else {}
    n_seed = sum(n for _, n in log['seeds']) or fnum(rec.get('recipes'))
    if seeded:
        if sdone is not None:
            failed, of, src = sdone.get('failed'), sdone.get('of') or n_seed, 'drain line failed/of'
        else:
            failed, of, src = (log['startup'] or {}).get('failed'), n_seed, 'startup line failed / seed recipes'
        if failed is None or not of:
            g['seedfail'] = gate('NODATA', 'failed %s of %s (%s)' % (failed, of, src))
        else:
            g['seedfail'] = gate('FLAG' if failed > 0.01 * of else 'PASS',
                                 'failed %d of %d (%s, bound 1 %%)' % (failed, of, src))
    # seed workers
    sw = list(log['seed_work'])
    if sdone is not None and sdone.get('stopped') is True:
        sw.append('drain stopped=true')
    if seeded or sw:
        g['seedwork'] = gate('FLAG' if sw else 'PASS', '; '.join(sw) or 'seed %s (%s)' % (sdone or '-', sdone_src))
    # warm
    if role.startswith('W'):
        comp = [(k, v) for k, v in (('startup compiled', (log['startup'] or {}).get('compiled')),
                                    ('seed queued', (log['seed_start'] or {}).get('jobs')),
                                    ('seed compiled', (sdone or {}).get('compiled'))) if v]
        g['warm'] = gate('FLAG' if comp else 'PASS', ', '.join('%s=%d' % x for x in comp) or 'nothing compiled at boot')
    g['warn'] = gate('FLAG' if log['hard'] else 'PASS', '; '.join(log['hard'][:3]) or 'no hard Native GPU lines',
                     n=len(log['hard']))
    r['status'] = worst([x['status'] for x in g.values()])
    # metrics
    m.update({'fp': log['fp'], 'close_method': run.get('close_method'),
              'peak_ws_mb': fnum((run.get('process') or {}).get('peak_ws_mb')), 't_first_frame': ff,
              't_d3d12': log['t_d3d12'], 't_seed_done': t_sdone, 'seed_done': sdone, 'seed_done_src': sdone_src,
              'seed_start': log['seed_start'], 'recipes_saved': log['recipes_saved'],
              'seed_fp_mismatch': log['seed_fp'], 'seed_recipes': n_seed, 'seed_sha': rec.get('sha256'),
              'seed_lines': log['seeds'], 'cache_bytes': log['cache_bytes'], 'startup': log['startup'],
              'flush': log['flush'], 'flush_skip': log['flush_skip'], 'stop_stats': log['stop_stats'],
              'n_stats_iv': len(log['iv']), 'known_warn': log['known_warn'], 'warn_kinds': dict(log['warn_kinds']),
              'exe_dir': os.path.dirname(str(run.get('exe') or '')), 'marks': {n: marks.get(n) for n in need},
              'warm_from': pso_warm_from(run), 'bin': bin_of(run), 'seed_pso_fp': rec.get('fp'),
              'fp_expected': rec.get('fp_expected'), 'sum_saves': log['sum_saves'],
              'save_worst_ms': (log['sum_saves'] or {}).get('held_worst_ms'), 'stale_tmp': log['stale_tmp'],
              'n_saves': len(log['t_saves']), 'save_hitch': None,
              't_gameplay': marks.get(a.mark_gameplay), 'bands': {}})
    if m['t_seed_done'] is not None and m['t_gameplay'] is not None:
        m['drain_margin_s'] = round(m['t_gameplay'] - m['t_seed_done'], 2)
    if fr is not None:   # "pipeline cache saved" lines with a >=50 ms frame within +-1 frame (M10 G2, optional)
        m['save_hitch'] = save_hitches(fr, log['t_saves'])
    if fr is not None and not miss:
        tt, te, tg, tz = (marks[n] for n in need)
        bands = [('startup', 0.0, tt), ('title', tt, te), ('t2g', tt, tg), ('gameplay', tg, tz), ('tail', tz, 1e9)]
        for spec in a.band:
            name, ab = spec.split('=', 1)
            ma, mb = ab.split(':', 1)
            if ma in marks and mb in marks:
                bands.append((name, marks[ma], marks[mb]))
        for name, x, y in bands:
            m['bands'][name] = band_stats(fr, log['iv'], x, y)
        m['frames_compiles_total'] = int(sum(fr['pc']))
        m['frames_total'] = len(fr['t'])
    return r


def compile_src(a, runs):
    if a.compile_src != 'auto':
        return a.compile_src
    cc = [r for r in runs if r['role'] in ('C0', 'C1')]
    ok = cc and all((r['m']['bands'].get('gameplay') or {}).get('compiles_stats') is not None for r in cc)
    return 'stats' if ok else 'frames'


def bval(r, band, key):
    return (r['m']['bands'].get(band) or {}).get(key)


def checks(runs, a):
    live = [r for r in runs if r['status'] != 'VOID']
    by = collections.defaultdict(list)
    for r in live:
        by[r['role']].append(r)
    pairs = collections.OrderedDict()
    for r in runs:
        pairs.setdefault(r['pair'], {})[r['role']] = r
    full = [(k, p) for k, p in pairs.items()
            if all(x in p and p[x]['status'] != 'VOID' for x in ('C0', 'C1'))]
    src = compile_src(a, live)
    ck = []

    def add(name, ok, detail, soft=False, info=False):
        ck.append({'check': name, 'status': 'INFO' if info else ('PASS' if ok else ('CHECK' if soft else 'FAIL')),
                   'detail': detail})

    def arm(role, f):
        return [f(r) for r in by.get(role, [])]

    def fmt(x):
        return '-' if x is None else ('%g' % x if isinstance(x, (int, float)) else str(x))

    c0, c1 = by.get('C0', []), by.get('C1', [])
    have = bool(c0) and bool(c1)
    # P1 compiles
    key = 'compiles_%s' % src
    v0, v1 = arm('C0', lambda r: bval(r, 'gameplay', key)), arm('C1', lambda r: bval(r, 'gameplay', key))
    m0, m1 = med(v0), med(v1)
    pp = [(k, bval(p['C0'], 'gameplay', key), bval(p['C1'], 'gameplay', key)) for k, p in full]
    okp = all(x0 and x1 is not None and x1 <= 0.05 * x0 for _, x0, x1 in pp)
    add('P1 gameplay compiles C1 <= 5%% C0 (%s)' % src, have and bool(m0) and m1 is not None and m1 <= 0.05 * m0 and okp,
        'median C0 %s C1 %s; pairs %s' % (fmt(m0), fmt(m1), ' '.join('%s:%s/%s' % (k, fmt(x0), fmt(x1)) for k, x0, x1 in pp)))
    # P2 / P3 hitches
    for name, band, strict in (('P2 gameplay >=100 ms hitches C1 < C0 (<= when C0 is 0)', 'gameplay', True),
                               ('P3 startup->title >=100 ms hitches C1 <= C0', 'startup', False)):
        cmp_ = (lambda x, y: x < y or x == y == 0) if strict else (lambda x, y: x <= y)
        m0, m1 = med(arm('C0', lambda r: bval(r, band, 'ge100'))), med(arm('C1', lambda r: bval(r, band, 'ge100')))
        pp = [(k, bval(p['C0'], band, 'ge100'), bval(p['C1'], band, 'ge100')) for k, p in full]
        ok = have and None not in (m0, m1) and cmp_(m1, m0) and all(None not in (x0, x1) and cmp_(x1, x0) for _, x0, x1 in pp)
        add(name, ok, 'median C0 %s C1 %s; pairs %s%s' % (fmt(m0), fmt(m1), ' '.join(
            '%s:%s/%s' % (k, fmt(x0), fmt(x1)) for k, x0, x1 in pp),
            '; per pair strict: every pair C1 < C0, equal only at 0 (D12; stricter than a CI test)' if strict else ''))
    # P4 D3D12 ready
    v0, v1 = arm('C0', lambda r: r['m']['t_d3d12']), arm('C1', lambda r: r['m']['t_d3d12'])
    m0, m1 = med(v0), med(v1)
    add('P4 D3D12 ready C1 <= C0 + 0.5 s', have and None not in v0 + v1 and m1 <= m0 + 0.5,
        'median C0 %s s C1 %s s (missing %d)' % (fmt(m0), fmt(m1), (v0 + v1).count(None)))
    # P5 seed drain
    bad = ['%s:%s' % (r['pair'], fmt(r['m']['t_seed_done'])) for r in c1
           if r['m']['t_seed_done'] is None or r['m']['t_gameplay'] is None or r['m']['t_seed_done'] >= r['m']['t_gameplay']]
    add('P5 seed done (drain line, or startup line without workers) before gameplay (every C1)', bool(c1) and not bad,
        'done at %s (%s); gameplay at %s%s' % (' '.join(fmt(r['m']['t_seed_done']) for r in c1),
                                              ', '.join(sorted(set(r['m']['seed_done_src'] for r in c1))),
                                              ' '.join(fmt(r['m']['t_gameplay']) for r in c1),
                                              '; bad %s' % ' '.join(bad) if bad else ''))
    # P6 flush per arm
    det, ok6 = [], bool(live)
    for role in ROLES:
        rs = by.get(role, [])
        if not rs:
            continue
        n = sum(1 for r in rs if r['m']['flush'] is not None or r['m']['flush_skip'])
        cm = collections.Counter(str(r['m']['close_method']) for r in rs)
        det.append('%s %d/%d (%s)' % (role, n, len(rs), ', '.join('%s %d' % x for x in sorted(cm.items()))))
        ok6 = ok6 and n == len(rs)
    add('P6 close-flush line in every run', ok6, '; '.join(det) + '; the Quit Game close path is not required (D11c / '
        'code review C4); flush elapsed_ms is in each run\'s flush gate')
    # P7 title fps
    m0, m1 = med(arm('C0', lambda r: bval(r, 'title', 'fps_median'))), med(arm('C1', lambda r: bval(r, 'title', 'fps_median')))
    add('P7 title median fps C1 >= 0.98 x C0', have and None not in (m0, m1) and m1 >= 0.98 * m0,
        'median C0 %s C1 %s (%s)' % (fmt(m0), fmt(m1), '%+.1f %%' % (100.0 * (m1 / m0 - 1)) if m0 and m1 else '-'))
    # P8 peak_ws
    m0, m1 = med(arm('C0', lambda r: r['m']['peak_ws_mb'])), med(arm('C1', lambda r: r['m']['peak_ws_mb']))
    add('P8 peak_ws C1 <= C0 + 150 MB', have and None not in (m0, m1) and m1 <= m0 + 150,
        'median C0 %s MB C1 %s MB' % (fmt(m0), fmt(m1)))
    # P9 pairs + fp
    fps = sorted(set(r['m']['fp'] for r in live if r['m']['fp']))
    add('P9 complete C0/C1 pairs >= %d, one fp' % a.min_pairs, len(full) >= a.min_pairs and len(fps) <= 1,
        '%d complete pairs (%s) of %d; fp %s' % (len(full), ','.join(k for k, _ in full), len(pairs), ','.join(fps) or '-'))
    # W (M10 G1/G-N4): a W1 that requeues only the seed recipes its C1 failed (startup compiled 0, queued <= C1 drain
    # failed, drain compiled <= queued) is a soft CHECK; startup compiled > 0 or queued > C1 failed is a FAIL
    w1 = by.get('W1', [])
    if w1 or any('W1' in p for p in pairs.values()):
        bad, req = [], []
        for r in w1:
            su, sdn, sst = r['m']['startup'], r['m']['seed_done'], r['m']['seed_start']
            c = pairs.get(r['pair'], {}).get('C1')
            c1f, note = None, ''
            if c is not None:
                if c['status'] != 'VOID':
                    c1f = (c['m']['seed_done'] or {}).get('failed')
                    if c1f is None and str(c['m']['seed_done_src']).startswith('startup'):
                        c1f = (c['m']['startup'] or {}).get('failed')
                cfl = c['m']['flush'] or {}
                if cfl.get('library') == 'skipped' or c['m']['flush_skip'] or not cfl:
                    note = '; likely cause: C1:%s close flush %s' % (c['pair'], 'library=skipped' if cfl.get(
                        'library') == 'skipped' else ('skipped (%s)' % c['m']['flush_skip'] if c['m']['flush_skip']
                                                      else 'line missing'))
            sc, q, dc = ((su or {}).get('compiled') or 0, (sst or {}).get('jobs') or 0, (sdn or {}).get('compiled') or 0)
            why = '%s: startup compiled %s, seed queued %s, seed compiled %s, C1 drain failed %s%s' % (
                r['pair'], (su or {}).get('compiled'), (sst or {}).get('jobs'), (sdn or {}).get('compiled'), fmt(c1f), note)
            if su is None and sdn is None:
                bad.append('%s: no startup/seed line%s' % (r['pair'], note))
            elif sc:
                bad.append(why)
            elif q or dc:
                if c1f is not None and q <= c1f and dc <= q:
                    req.append(why + ' (requeued C1-failed recipes)')
                else:
                    bad.append(why)
        name = 'W  W1 compiles nothing at boot (requeued C1-failed seed recipes: CHECK)'
        det = '%d W1 runs%s' % (len(w1), ''.join('; ' + x for x in bad + req))
        if bad or not w1:
            add(name, False, det)
        else:
            add(name, not req, det, soft=True)
    # C3 (M10 G2): PSO saves summary "mutex held ... worst Y ms" <= 5 ms in every C0/C1 run (summary needs
    # LEGO_NATIVE_PSO_STATS; missing -> NODATA, a soft CHECK so the timed phase cannot close silently without C3)
    cc = [r for r in live if r['role'] in ('C0', 'C1')]
    if cc:
        vals = ['%s:%s %s' % (r['role'], r['pair'], fmt(r['m']['save_worst_ms'])) for r in cc]
        over = [r for r in cc if r['m']['save_worst_ms'] is not None and r['m']['save_worst_ms'] > SAVE_WORST_MS]
        nod = [r for r in cc if r['m']['save_worst_ms'] is None]
        name = 'P10 PSO saves mutex worst <= %g ms (C0/C1)' % SAVE_WORST_MS
        if over:
            add(name, False, 'worst ms %s' % ' '.join(vals))
        elif nod:
            add(name, False, 'NODATA (no "PSO saves:" summary line; LEGO_NATIVE_PSO_STATS off?) in %s; worst ms %s' % (
                ' '.join('%s:%s' % (r['role'], r['pair']) for r in nod), ' '.join(vals)), soft=True)
        else:
            add(name, True, 'worst ms %s' % ' '.join(vals))
    # save-time hitches (M10 G2 optional): C1 runs vs the most any C0 run shows
    sh = [r for r in live if r['m']['save_hitch'] is not None and r['m']['n_saves']]
    if sh:
        mx0 = max([r['m']['save_hitch'] for r in c0 if r['m']['save_hitch'] is not None] or [0])
        hi = [r for r in sh if r['role'] == 'C1' and r['m']['save_hitch'] > mx0]
        add('S6 C1 saves with a >=50 ms frame within +-1 frame <= max C0', not hi, 'max C0 %d; %s' % (mx0, ' '.join(
            '%s:%s %d/%d' % (r['role'], r['pair'], r['m']['save_hitch'], r['m']['n_saves']) for r in sh)), soft=True)
    st = ['%s:%s %d' % (r['role'], r['pair'], r['m']['stale_tmp']) for r in runs if r['m']['stale_tmp']]
    if st:
        add('I2 stale pipeline cache temporaries removed (cut-save orphans, 60 s age rule)', True, ' '.join(st), info=True)
    # soft checks
    fl = ['%s:%s %s' % (r['role'], r['pair'], ','.join(k for k, x in r['gates'].items() if x['status'] == 'FLAG'))
          for r in live if r['status'] == 'FLAG']
    add('S1 no FLAG runs', not fl, '; '.join(fl) or 'none', soft=True)
    for k, p in pairs.items():
        w, c = p.get('W1'), p.get('C1')
        if not w or not c or w['status'] == 'VOID' or c['status'] == 'VOID':
            continue
        lo = (w['m']['startup'] or {}).get('loaded')
        rc = c['m']['recipes_saved']
        sr = w['m']['seed_recipes'] or 0
        det = 'loaded %s, C1 last "saved N startup pipeline recipes" %s, seed %s' % (fmt(lo), fmt(rc), fmt(sr))
        if None in (lo, rc):
            add('S2 W1:%s loaded vs C1 saved recipes' % k, True, det + ' (not checkable)', info=True)
        else:
            add('S2 W1:%s loaded vs C1 saved recipes' % k, rc <= lo <= rc + sr, det + ' (want %s..%s)' % (
                fmt(rc), fmt(rc + sr)), soft=True)
        nc = lambda p: os.path.normcase(os.path.abspath(str(p or '.')).rstrip('\\/'))   # noqa: E731
        wf = w['m']['warm_from']
        if wf:   # prewarm kit psowarm: W1 is its own run dir, staged from seed_pso.warm_from
            same, det = nc(wf) == nc(c['dir']), 'W1 seed_pso.warm_from %s; C1 dir %s' % (wf, c['dir'])
        else:    # W1 boots the C1 run dir itself
            same = nc(w['m']['exe_dir']) == nc(c['dir']) or nc(w['dir']) == nc(c['dir'])
            det = 'W1 exe dir %s; C1 dir %s' % (w['m']['exe_dir'], c['dir'])
        add('S3 W1:%s comes from the C1 run dir' % k, same, det, soft=True)
    k0 = set(x for r in c0 for x in r['m']['warn_kinds'])
    new = sorted(set(x for r in live if r['role'] in ('C1', 'W1') for x in r['m']['warn_kinds']) - k0)
    add('S4 no new Native GPU warning kinds in C1/W1 vs C0', not new, '; '.join(new[:5]) or 'none', soft=True)
    shas = sorted(set(str(r['m']['seed_sha']).upper() for r in live if r['m']['seed_sha']))
    add('S5 one seed sha256', len(shas) <= 1, ','.join(s[:8] for s in shas) or '-', soft=True)
    # K1 (M10 prewarm-kit-review): the record keeps the seed header fp and the build fp; a foreign seed is expected
    # after the re-pin (design C5) and is info only
    fpi = ['%s:%s seed %s build %s%s' % (r['role'], r['pair'], r['m']['seed_pso_fp'], r['m']['fp_expected'],
                                         ' (log mismatch line)' if r['m']['seed_fp_mismatch'] else '')
           for r in live if r['m']['seed_pso_fp'] or r['m']['seed_fp_mismatch']]
    if fpi:
        add('I1 seed fp vs build fp', True, '; '.join(fpi), info=True)
    hard = [c['check'] for c in ck if c['status'] == 'FAIL']
    soft = [c['check'] for c in ck if c['status'] == 'CHECK']
    res = ('FAIL: ' + '; '.join(hard)) if hard else (('PASS-WITH-CHECKS: ' + '; '.join(soft)) if soft else 'PASS')
    return ck, res, src, full


def report(runs, ck, res, src, a):
    L = ['pw_gates.py: %d runs; compile source %s; marks title=%s title_end=%s gameplay=%s end=%s' % (
        len(runs), src, a.mark_title, a.mark_title_end, a.mark_gameplay, a.mark_end)]
    for r in runs:
        m = r['m']
        L.append('')
        L.append('RUN %s:%s %s %s  %s' % (r['role'], r['pair'], r['status'], r['cache_class'], r['dir']))
        for k, x in r['gates'].items():
            L.append('  %-8s %-6s %s' % (k, x['status'], x['why']))
        L.append('  t: d3d12 %s, first frame %s, seed start %s, seed done %s (%s) %s, gameplay %s, drain margin %s s; '
                 'peak_ws %s MB; seed fp mismatch %s; recipes saved %s' % (
                     m['t_d3d12'], m['t_first_frame'], m['seed_start'], m['t_seed_done'], m['seed_done_src'],
                     m['seed_done'] or '', m['t_gameplay'], m.get('drain_margin_s'), m['peak_ws_mb'],
                     m['seed_fp_mismatch'], m['recipes_saved']))
        L.append('  startup line %s; stop %s; stats intervals %d; known warnings %d; other Native GPU warning kinds %d' % (
            m['startup'], m['stop_stats'], m['n_stats_iv'], m['known_warn'], len(m['warn_kinds'])))
        L.append('  bin %s; warm_from %s; seed_pso fp %s, fp_expected %s' % (m['bin'], m['warm_from'], m['seed_pso_fp'],
                                                                          m['fp_expected']))
        L.append('  PSO saves summary %s; save mutex worst %s ms; cache saves %d (with a >=50 ms frame within +-1 frame '
                 '%s); stale temporaries removed %s' % (m['sum_saves'], m['save_worst_ms'], m['n_saves'], m['save_hitch'],
                                                        m['stale_tmp']))
        if m['bands']:
            L.append('  %-10s %7s %7s %8s %7s %5s %5s %8s %9s %9s %9s %9s' % (
                'band', 'from_s', 'to_s', 'frames', 'fps_mn', 'fpsmd', '>=100', '>=50', 'comp_fr', 'cms_fr',
                'comp_st', 'block_st'))
            for name, b in m['bands'].items():
                L.append('  %-10s %7s %7s %8d %7s %5s %5d %8d %9d %9s %9s %9s' % (
                    name, b['a'], b['b'] if b['b'] is not None else '-', b['frames'], b['fps_mean'], b['fps_median'],
                    b['ge100'], b['ge50'], b['compiles_frames'], b['compile_ms_frames'], b['compiles_stats'],
                    b['blocking_ms_stats']))
            L.append('  frames compiles total %d over %d frames' % (m['frames_compiles_total'], m['frames_total']))
    L.append('')
    L.append('ARMS (medians over non-VOID runs)')
    L.append('  %-4s %3s %10s %8s %8s %8s %8s %8s %9s' % ('arm', 'n', 'gp_comp', 'gp>=100', 'st>=100', 'titlefps',
                                                          'd3d12_s', 'seed_s', 'peak_mb'))
    key = 'compiles_%s' % src
    for role in ROLES:
        rs = [r for r in runs if r['role'] == role and r['status'] != 'VOID']
        if not any(r['role'] == role for r in runs):
            continue
        L.append('  %-4s %3d %10s %8s %8s %8s %8s %8s %9s' % (
            role, len(rs), med([bval(r, 'gameplay', key) for r in rs]), med([bval(r, 'gameplay', 'ge100') for r in rs]),
            med([bval(r, 'startup', 'ge100') for r in rs]), med([bval(r, 'title', 'fps_median') for r in rs]),
            med([r['m']['t_d3d12'] for r in rs]), med([r['m']['t_seed_done'] for r in rs]),
            med([r['m']['peak_ws_mb'] for r in rs])))
    w0 = [r for r in runs if r['role'] == 'W0' and r['status'] != 'VOID']
    w1 = [r for r in runs if r['role'] == 'W1' and r['status'] != 'VOID']
    if w0 and w1:
        L.append('  INFO warm vs warm: gameplay >=100 W1 %s vs W0 %s; compiles W1 %s vs W0 %s' % (
            med([bval(r, 'gameplay', 'ge100') for r in w1]), med([bval(r, 'gameplay', 'ge100') for r in w0]),
            med([bval(r, 'gameplay', key) for r in w1]), med([bval(r, 'gameplay', key) for r in w0])))
    L.append('')
    L.append('CHECKS')
    for c in ck:
        L.append('  %-5s %s: %s' % (c['status'], c['check'], c['detail']))
    L.append('')
    L.append('CAVEATS')
    for c in CAVEATS:
        L.append('  - ' + c)
    L.append('RESULT: ' + res)
    return '\n'.join(L) + '\n'


def parse_runs(specs):
    runs, cnt = [], collections.Counter()
    for s in specs:
        if '=' not in s:
            raise ValueError('--run needs ROLE[:PAIR]=DIR: %s' % s)
        left, d = s.split('=', 1)
        role, _, pair = left.partition(':')
        role = role.upper()
        if role not in ROLES:
            raise ValueError('unknown role %s (use %s)' % (role, '/'.join(ROLES)))
        cnt[role] += 1
        runs.append((role, pair or str(cnt[role]), os.path.abspath(d)))
    return runs


def parser():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--run', action='append', default=[], help='ROLE[:PAIR]=RUN_DIR, role C0/C1/W1/W0 (repeat)')
    p.add_argument('--expect-fp', default='')
    p.add_argument('--min-pairs', type=int, default=3)
    p.add_argument('--mark-title', default='title')
    p.add_argument('--mark-title-end', default='press-start')
    p.add_argument('--mark-gameplay', default='in-level')
    p.add_argument('--mark-end', default='end')
    p.add_argument('--band', action='append', default=[], help='extra band NAME=MARKA:MARKB (repeat)')
    p.add_argument('--compile-src', choices=('auto', 'stats', 'frames'), default='auto')
    p.add_argument('--out', default='')
    p.add_argument('--json', default='')
    p.add_argument('--selftest', action='store_true')
    p.add_argument('--smoke', default='', help='with --selftest: a real run dir analysed as C0')
    return p


def evaluate(specs, a):
    runs = [analyse(d, role, pair, a) for role, pair, d in specs]
    ck, res, src, _ = checks(runs, a)
    return runs, ck, res, src


# ---------------------------------------------------------------- selftest
T_TITLE, T_TEND, T_GP, T_END = 60.0, 80.0, 120.0, 180.0
START = datetime.datetime(2026, 11, 26, 10, 0, 0)
FP = 'e5c874ca2b87a59d'


def _mk(d, role, exit_code=0, cache_bytes=None, seeded=None, seed_log=None, rec=True, seed_n=1132, d3d12=1.8,
        seed_done=30.0, seed_failed=0, flush='ok', stats=True, peak=3000, title_ms=20.0, gp_comp=None, gp_hitch=None,
        st_hitch=3, fp=FP, steps=(10, 10), loaded=None, startup_compiled=0, saved_recipes=60, warn=(), exe_dir=None,
        marks=None, stopped=False, sync=False, workers_warn=False, dev_removed=False, seedfp=False, seed_queued=None,
        sp_extra=None, rec_file=False, save_worst=0.3, saves=(170.0,), stale=None):
    """Synthetic run dir. Log lines follow M16 prewarm-phase2.diff 3AB5DC70: C1 (threads) logs the startup line
    (loaded=0), "compiling N seed pipelines on 3 background threads" and the drain line at seed_done; sync=True
    (LEGO_NATIVE_PSO_SEED_THREADS=0) logs only the startup line, at seed_done; a warm W1 loads every recipe
    (loaded = saved_recipes + seed_n) and logs no worker lines unless seed_queued is set."""
    os.makedirs(d, exist_ok=True)
    warm = role.startswith('W')
    seeded = role in ('C1', 'W1') if seeded is None else seeded
    seed_log = seeded if seed_log is None else seed_log
    cache_bytes = (9000000 if warm else 0) if cache_bytes is None else cache_bytes
    gp_comp = {'C0': 100, 'C1': 2, 'W1': 0, 'W0': 0}[role] if gp_comp is None else gp_comp
    gp_hitch = {'C0': 6, 'C1': 1, 'W1': 0, 'W0': 0}[role] if gp_hitch is None else gp_hitch
    exe_dir = exe_dir or d
    sp = None
    if seeded:
        sf = os.path.join(exe_dir, 'native-pso-seed.bin')
        if not os.path.isfile(sf):
            with open(sf, 'wb') as f:
                f.write(b'SEED' * 256)
        if rec:
            sp = {'path': sf, 'sha256': hashlib.sha256(b'SEED' * 256).hexdigest().upper(), 'bytes': 1024,
                  'recipes': seed_n, 'fp': fp}
            sp.update(sp_extra or {})
    elif sp_extra:   # e.g. a psowarm record without a seed (W0)
        sp = dict(sp_extra)
    run = {'exit_code': exit_code, 'close_method': 'wm_close', 'wer_seen': False, 'crash_events': [], 'dumps': [],
           'exited_early': False, 'started': START.strftime('%Y-%m-%dT%H:%M:%S.0000000-06:00'),
           'process': {'peak_ws_mb': peak}, 'input_script': {'steps_done': steps[0], 'steps_total': steps[1], 'error': ''},
           'seed_xenos': '', 'exe': os.path.join(exe_dir, 'legodimensions.exe'), 'seed_pso': sp}
    if rec_file:   # kit fallback: record in seed_pso.json, no seed_pso key in run.json
        del run['seed_pso']
        with open(os.path.join(d, 'seed_pso.json'), 'w', encoding='utf-8') as f:
            json.dump(sp, f)
    with open(os.path.join(d, 'run.json'), 'w', encoding='utf-8') as f:
        json.dump(run, f)
    with open(os.path.join(d, 'summary.json'), 'w', encoding='utf-8') as f:
        json.dump({'first_frame_s': 4.0}, f)
    mk = marks if marks is not None else [('first-frame', 4.48), ('title', T_TITLE), ('press-start', T_TEND),
                                          ('in-level', T_GP), ('end', T_END)]
    with open(os.path.join(d, 'input.csv'), 'w', encoding='utf-8', newline='') as f:
        f.write('t_s,line,cmd,args,result,pad_reads,pad_active_reads,key_calls,key_events,perf_rows,perf_bytes,'
                'scene_draws,scene_vertices,log_lines,log_bytes\n')
        f.write('1.00,1,wait_first_frame,30,ok,0,0,0,0,0,0,-1,-1,0,0\n')
        for i, (n, t) in enumerate(mk):
            f.write('%.2f,%d,mark,%s,mark,0,0,0,0,0,0,-1,-1,0,0\n' % (t, i + 2, n))
    spec = [(10.0 + 3 * i, 150.0, 5) for i in range(st_hitch)]
    k = min(10, gp_comp)
    for i in range(k):
        spec.append((125.0 + 2 * i, 30.0, gp_comp // k + (1 if i < gp_comp % k else 0)))
    spec += [(130.0 + 4 * i, 120.0, 0) for i in range(gp_hitch)]
    spec.sort()
    frames, t, j = [], 4.0, 0
    while t < T_END + 1.0:
        if j < len(spec) and spec[j][0] <= t:
            ms, pc = spec[j][1], spec[j][2]
            j += 1
        else:
            ms, pc = (title_ms if T_TITLE <= t < T_TEND else 20.0), 0
        t += ms / 1000.0
        frames.append((t, ms, pc))
    with open(os.path.join(d, 'frames.csv'), 'w', encoding='utf-8', newline='') as f:
        f.write('frame,interval_ms,pipeline_creations,pipeline_creation_ms\n')
        for i, (_, ms, pc) in enumerate(frames):
            f.write('%d,%.4f,%d,%.3f\n' % (i + 2, ms, pc, 3.0 * pc))
    ev = [(d3d12, 'info', 'Native GPU [%s]: D3D12 ready on Test GPU' % fp),
          (d3d12 + 0.01, 'info', 'Native GPU: pipeline cache %s opened (%d bytes)' % (os.path.join(d, 'cache', 'native-pso.bin'),
                                                                                    cache_bytes)),
          (2.0, 'warning', 'Native GPU: shader not present in AOT cache, hash=0xA58EBA123EFB541C'),
          (2.0, 'warning', 'Native GPU: shader not present in AOT cache, hash=0x93B9F93B535E7CCA'),
          (3.0, 'warning', 'Stub XFileFsDeviceInformation!')]
    if seed_log:
        ev.append((d3d12 + 0.02, 'info', 'Native GPU: using startup pipeline seed %s with %d recipes' % (
            os.path.join(exe_dir, 'native-pso-seed.bin'), seed_n)))
    if seed_log and seedfp:
        ev.append((d3d12 + 0.03, 'info', 'Native GPU: startup pipeline seed %s fp 0123456789abcdef != build fp %s; '
                   'all %d recipes passed the name check' % (os.path.join(exe_dir, 'native-pso-seed.bin'), fp, seed_n)))
    jobs = seed_n if (seed_log and not warm and not sync) else (seed_queued or 0)
    if loaded is not None:
        lo = loaded
    else:
        lo = (saved_recipes or 0) + (seed_n if seed_log else 0) if warm else 0
    if seed_log and sync and not warm:
        if seed_done is not None:
            ev.append((seed_done, 'info', 'Native GPU: startup pipelines loaded=%d compiled=%d failed=%d resident=%d '
                       'elapsed_ms=%.1f' % (lo, seed_n - seed_failed, seed_failed, lo + seed_n - seed_failed,
                                            (seed_done - d3d12) * 1000)))
    elif lo or jobs or startup_compiled:
        ev.append((d3d12 + 0.1, 'info', 'Native GPU: startup pipelines loaded=%d compiled=%d failed=0 resident=%d '
                   'elapsed_ms=77.0' % (lo, startup_compiled, lo + startup_compiled)))
    if jobs:
        ev.append((d3d12 + 0.15, 'info', 'Native GPU: compiling %d seed pipelines on 3 background threads '
                   '(LEGO_NATIVE_PSO_SEED_THREADS)' % jobs))
        t_dr = seed_done if not warm else d3d12 + 1.0
        if t_dr is not None:
            fl = 0 if warm else seed_failed
            ev.append((t_dr, 'info', 'Native GPU: seed pipelines compiled=%d failed=%d skipped_stored=0 of=%d stopped=%s '
                       'elapsed_ms=%.1f compile_ms=%.1f' % (jobs - fl, fl, jobs, 'true' if stopped else 'false',
                                                            (t_dr - d3d12) * 1000, 3.0 * jobs)))
    if workers_warn:
        ev.append((T_END + 0.4, 'warning', 'Native GPU: 3 seed pipeline workers still compiling after 500 ms'))
    if dev_removed:
        ev.append((50.0, 'warning', 'Native GPU: device removed; seed pipeline workers stopped'))
    if saved_recipes is not None and not warm:
        ev.append((150.0, 'info', 'Native GPU: saved %d startup pipeline recipes' % saved_recipes))
    for t_w in warn:
        ev.append((50.0, 'warning', t_w))
    for t_s in saves or ():
        ev.append((t_s, 'info', 'Native GPU: pipeline cache saved, 3 new pipelines, 21000000 bytes'))
    if stale:
        ev.append((d3d12 + 0.005, 'info', 'Native GPU: removed %d stale pipeline cache temporaries' % stale))
    if stats and save_worst is not None:   # summary block line (real format: psorows s0-ref-cold L3027)
        ev.append((T_END + 0.55, 'info', 'PSO saves: 14 written (6448424 bytes), 0 failed, 0 postponed; mutex held 1.9 ms '
                   'in total, worst %.1f ms; copy 1.7 ms, allocation outside the mutex 2.0 ms, write 54.3 ms; 0 retries, '
                   '0 allocations under the mutex' % save_worst))
    if stats:
        cf = [(te, pc) for (te, _, pc) in frames if pc]
        for T in range(10, int(T_END) + 1, 10):
            c = sum(pc for (te, pc) in cf if T - 10 < te <= T)
            ev.append((float(T), 'info', 'Native GPU PSO stats, last 10.0 s: 500 frames, 50.0 fps, worst 20.0 ms, 0 hitches, '
                       '%d compile frames; %d compiles, %.1f ms (%.1f ms blocking), %d misses, 0 hits, 0 skipped draws'
                       % (min(c, 1), c, 3.0 * c, 2.0 * c, c)))
    if flush in ('ok', 'libskip'):
        ev.append((T_END + 0.5, 'info', 'Native GPU: pipeline cache flushed on close library=%s hits=900 misses=40 '
                   'stored=40 saves=3 elapsed_ms=12' % ('done' if flush == 'ok' else 'skipped')))
    elif flush == 'skip':
        ev.append((T_END + 0.5, 'warning', 'Native GPU: pipeline cache flush skipped; a save is still running after 150 ms'))
    elif flush == 'skip0':
        ev.append((T_END + 0.5, 'warning', 'Native GPU: pipeline cache flush skipped; no time left before exit'))
    ev.append((T_END + 0.6, 'info', 'Title terminated; hard-exiting process.'))
    ev.sort(key=lambda x: x[0])
    with open(os.path.join(d, 'game.log'), 'w', encoding='utf-8', newline='\n') as f:
        for t_e, lvl, msg in ev:
            ts = START + datetime.timedelta(seconds=t_e)
            f.write('[%s.%03d] [%s] [core] [t1234] %s\n' % (ts.strftime('%Y-%m-%d %H:%M:%S'), ts.microsecond // 1000,
                                                          lvl, msg))


def _tree(base, n=3, mods=None, roles=('C0', 'C1', 'W1')):
    """n pairs; mods {(role, pair_int): kwargs}. W1 boots its C1 run dir (exe dir = C1 dir)."""
    mods = mods or {}
    specs = []
    for k in range(1, n + 1):
        for role in roles:
            d = os.path.join(base, '%s-%d' % (role, k))
            kw = dict(mods.get((role, k), {}))
            if role == 'W1':
                kw.setdefault('exe_dir', os.path.join(base, 'C1-%d' % k))
            sx = kw.get('sp_extra')
            if sx and sx.get('warm_from') == '__c1__':
                kw['sp_extra'] = dict(sx, warm_from=os.path.join(base, 'C1-%d' % k))
            _mk(d, role, **kw)
            specs.append((role, str(k), d))
    return specs


def selftest(smoke=''):
    a = parser().parse_args([])
    out, fails = [], []
    sd = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'scratch')
    base = tempfile.mkdtemp(prefix='pw_gates_st_', dir=sd if os.path.isdir(sd) else None)
    S = lambda runs, role, k: next(r for r in runs if r['role'] == role and r['pair'] == str(k))   # noqa: E731
    C = lambda ck, pre: next((c['status'] for c in ck if c['check'].startswith(pre)), None)        # noqa: E731
    D = lambda ck, pre: next((c['detail'] for c in ck if c['check'].startswith(pre)), '')          # noqa: E731
    cases = [
        ('good', {}, {}, lambda R, K, res: res == 'PASS' and all(r['status'] == 'PASS' for r in R)),
        ('P1pair', {('C1', 2): {'gp_comp': 10}}, {}, lambda R, K, res: C(K, 'P1') == 'FAIL' and res.startswith('FAIL')),
        ('P1median', {('C1', k): {'gp_comp': 8} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P1') == 'FAIL'),
        ('P2', {('C1', k): {'gp_hitch': 6} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P2') == 'FAIL'),
        ('P2pair', {('C1', 3): {'gp_hitch': 7}}, {}, lambda R, K, res: C(K, 'P2') == 'FAIL'),
        ('P3', {('C1', 1): {'st_hitch': 5}}, {}, lambda R, K, res: C(K, 'P3') == 'FAIL'),
        ('P4', {('C1', k): {'d3d12': 2.5} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P4') == 'FAIL'),
        ('P4ok', {('C1', k): {'d3d12': 2.2} for k in (1, 2, 3)}, {}, lambda R, K, res: res == 'PASS'),
        ('P5late', {('C1', 1): {'seed_done': 130.0}}, {}, lambda R, K, res: C(K, 'P5') == 'FAIL'),
        ('P5none', {('C1', 2): {'seed_done': None}}, {}, lambda R, K, res: C(K, 'P5') == 'FAIL'),
        ('P6', {('C0', 3): {'flush': None}}, {},
         lambda R, K, res: C(K, 'P6') == 'FAIL' and S(R, 'C0', 3)['gates']['flush']['status'] == 'FLAG'),
        ('P6skip', {('W1', 1): {'flush': 'skip'}}, {},
         lambda R, K, res: C(K, 'P6') == 'PASS' and res.startswith('PASS-WITH-CHECKS') and S(R, 'W1', 1)['status'] == 'FLAG'),
        ('P7', {('C1', k): {'title_ms': 21.0} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P7') == 'FAIL'),
        ('P7ok', {('C1', k): {'title_ms': 20.3} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P7') == 'PASS'),
        ('P8', {('C1', k): {'peak': 3200} for k in (1, 2, 3)}, {}, lambda R, K, res: C(K, 'P8') == 'FAIL'),
        ('P9n', 2, {}, lambda R, K, res: C(K, 'P9') == 'FAIL'),
        ('P9min1', 1, {'min_pairs': 1}, lambda R, K, res: res == 'PASS'),
        ('P9fp', {('C0', 2): {'fp': '0123456789abcdef'}}, {}, lambda R, K, res: C(K, 'P9') == 'FAIL'),
        ('Wcomp', {('W1', 2): {'startup_compiled': 5}}, {},
         lambda R, K, res: C(K, 'W ') == 'FAIL' and S(R, 'W1', 2)['gates']['warm']['status'] == 'FLAG'),
        ('C1noseed', {('C1', 1): {'seeded': False}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['class']['status'] == 'VOID' and C(K, 'P9') == 'FAIL'),
        ('C1nolog', {('C1', 1): {'seed_log': False}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['class']['status'] == 'VOID'),
        ('C1norec', {('C1', 1): {'rec': False}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['class']['status'] == 'VOID'),
        ('C0seeded', {('C0', 2): {'seeded': True}}, {},
         lambda R, K, res: S(R, 'C0', 2)['gates']['class']['status'] == 'VOID' and S(R, 'C0', 2)['cache_class'] == 'cold+seed'),
        ('C0seedlog', {('C0', 2): {'seed_log': True}}, {},
         lambda R, K, res: S(R, 'C0', 2)['gates']['class']['status'] == 'VOID'),
        ('W1cold', {('W1', 1): {'cache_bytes': 0}}, {},
         lambda R, K, res: S(R, 'W1', 1)['gates']['class']['status'] == 'VOID' and C(K, 'W ') == 'PASS'),
        ('C1warm', {('C1', 1): {'cache_bytes': 5000}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['class']['status'] == 'VOID'),
        ('nostats', {(r, k): {'stats': False} for r in ('C0', 'C1', 'W1') for k in (1, 2, 3)}, {},
         lambda R, K, res: res.startswith('PASS-WITH-CHECKS') and C(K, 'P10') == 'CHECK'
         and any('(frames)' in c['check'] for c in K)),
        ('stats', {}, {}, lambda R, K, res: any('(stats)' in c['check'] for c in K)),
        ('exit1', {('C0', 1): {'exit_code': 1}}, {},
         lambda R, K, res: S(R, 'C0', 1)['status'] == 'VOID' and C(K, 'P9') == 'FAIL'),
        ('route', {('C0', 1): {'steps': (7, 10)}}, {}, lambda R, K, res: S(R, 'C0', 1)['gates']['route']['status'] == 'VOID'),
        ('fpexp', {('C1', 2): {'fp': '0123456789abcdef'}}, {'expect_fp': FP},
         lambda R, K, res: S(R, 'C1', 2)['gates']['fp']['status'] == 'VOID' and S(R, 'C0', 2)['gates']['fp']['status'] == 'PASS'),
        ('nomark', {('C0', 1): {'marks': [('title', T_TITLE), ('press-start', T_TEND), ('end', T_END)]}}, {},
         lambda R, K, res: S(R, 'C0', 1)['gates']['marks']['status'] == 'VOID'),
        ('seedfail', {('C1', 1): {'seed_failed': 20}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['seedfail']['status'] == 'FLAG' and res.startswith('PASS-WITH-CHECKS')),
        ('seedfail1pct', {('C1', 1): {'seed_failed': 11}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['seedfail']['status'] == 'PASS' and res == 'PASS'),
        ('W1loaded', {('W1', 1): {'loaded': 2000}}, {},
         lambda R, K, res: C(K, 'S2 W1:1') == 'CHECK' and res.startswith('PASS-WITH-CHECKS')),
        ('W1loadedlow', {('W1', 1): {'loaded': 40}}, {}, lambda R, K, res: C(K, 'S2 W1:1') == 'CHECK'),
        ('W1loadedseed', {}, {}, lambda R, K, res: res == 'PASS' and C(K, 'S2 W1:1') == 'PASS'
         and S(R, 'W1', 1)['m']['startup']['loaded'] == 60 + 1132 and S(R, 'W1', 1)['m']['seed_start'] is None),
        ('W1loadednoseed', {('W1', k): {'loaded': 60} for k in (1, 2, 3)}, {}, lambda R, K, res: res == 'PASS'),
        ('S2info', {('C1', 1): {'saved_recipes': None}}, {},
         lambda R, K, res: C(K, 'S2 W1:1') == 'INFO' and res == 'PASS'),
        ('W1queued', {('W1', 2): {'seed_queued': 5}, ('C1', 2): {'seed_failed': 5}}, {},
         lambda R, K, res: C(K, 'W ') == 'CHECK' and S(R, 'W1', 2)['gates']['warm']['status'] == 'FLAG'
         and res.startswith('PASS-WITH-CHECKS') and 'requeued' in D(K, 'W ')),
        ('W1queuedhi', {('W1', 2): {'seed_queued': 5}, ('C1', 2): {'seed_failed': 2}}, {},
         lambda R, K, res: C(K, 'W ') == 'FAIL' and 'C1 drain failed 2' in D(K, 'W ') and res.startswith('FAIL')),
        ('W1queuedC0', {('W1', 2): {'seed_queued': 5}}, {}, lambda R, K, res: C(K, 'W ') == 'FAIL'),
        ('W1libskip', {('C1', 1): {'flush': 'libskip'}, ('W1', 1): {'startup_compiled': 5}}, {},
         lambda R, K, res: C(K, 'W ') == 'FAIL' and 'likely cause: C1:1 close flush library=skipped' in D(K, 'W ')),
        ('P10', {('C1', 2): {'save_worst': 6.0}}, {}, lambda R, K, res: C(K, 'P10') == 'FAIL' and res.startswith('FAIL')),
        ('P10nodata', {('C0', 1): {'save_worst': None}}, {},
         lambda R, K, res: C(K, 'P10') == 'CHECK' and 'NODATA' in D(K, 'P10') and res.startswith('PASS-WITH-CHECKS')),
        ('S6savehitch', {('C1', 1): {'saves': (130.05,)}}, {},
         lambda R, K, res: C(K, 'S6') == 'CHECK' and S(R, 'C1', 1)['m']['save_hitch'] == 1 and res.startswith('PASS-WITH-CHECKS')),
        ('S6none', {(r, k): {'saves': ()} for r in ('C0', 'C1', 'W1') for k in (1, 2, 3)}, {},
         lambda R, K, res: C(K, 'S6') is None and res == 'PASS'),
        ('stale', {('C1', 1): {'stale': 2}}, {},
         lambda R, K, res: C(K, 'I2') == 'INFO' and S(R, 'C1', 1)['m']['stale_tmp'] == 2 and res == 'PASS'),
        ('P2zero', {(r, k): {'gp_hitch': 0} for r in ('C0', 'C1') for k in (1, 2, 3)}, {},
         lambda R, K, res: C(K, 'P2') == 'PASS' and res == 'PASS'),
        ('P2zeroC1', {('C0', 1): {'gp_hitch': 0}, ('C1', 1): {'gp_hitch': 1}}, {}, lambda R, K, res: C(K, 'P2') == 'FAIL'),
        ('P2zeroeq', {('C0', 1): {'gp_hitch': 0}, ('C1', 1): {'gp_hitch': 0}}, {}, lambda R, K, res: C(K, 'P2') == 'PASS'),
        ('skip0', {('C1', 1): {'flush': 'skip0'}}, {},
         lambda R, K, res: C(K, 'P6') == 'PASS' and S(R, 'C1', 1)['gates']['flush']['status'] == 'FLAG'
         and C(K, 'S4') == 'PASS' and res.startswith('PASS-WITH-CHECKS')),
        ('libskip', {('C0', 1): {'flush': 'libskip'}}, {},
         lambda R, K, res: C(K, 'P6') == 'PASS' and S(R, 'C0', 1)['gates']['flush']['status'] == 'FLAG'
         and res.startswith('PASS-WITH-CHECKS')),
        ('stopped', {('C1', 1): {'stopped': True}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['seedwork']['status'] == 'FLAG' and res.startswith('PASS-WITH-CHECKS')),
        ('workerswarn', {('C1', 2): {'workers_warn': True}}, {},
         lambda R, K, res: S(R, 'C1', 2)['gates']['seedwork']['status'] == 'FLAG' and C(K, 'S4') == 'PASS'),
        ('devremoved', {('C1', 3): {'dev_removed': True}}, {},
         lambda R, K, res: S(R, 'C1', 3)['gates']['seedwork']['status'] == 'FLAG'),
        ('sync', {('C1', k): {'sync': True} for k in (1, 2, 3)}, {},
         lambda R, K, res: res == 'PASS' and C(K, 'P5') == 'PASS' and S(R, 'C1', 1)['m']['t_seed_done'] == 30.0
         and 'startup line' in S(R, 'C1', 1)['gates']['seedfail']['why'] and S(R, 'C1', 1)['m']['seed_start'] is None),
        ('syncfail', {('C1', 1): {'sync': True, 'seed_failed': 20}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['seedfail']['status'] == 'FLAG'),
        ('synclate', {('C1', 2): {'sync': True, 'seed_done': 125.0}}, {}, lambda R, K, res: C(K, 'P5') == 'FAIL'),
        ('seedfp', {('C1', 1): {'seedfp': True}}, {},
         lambda R, K, res: S(R, 'C1', 1)['m']['seed_fp_mismatch'] == ('0123456789abcdef', FP, 1132) and res == 'PASS'),
        ('drainfail', {('C1', 1): {'seed_failed': 20}}, {},
         lambda R, K, res: 'drain line' in S(R, 'C1', 1)['gates']['seedfail']['why']),
        # prewarm kit (gameplay-run.ps1): psowarm W1 = own run dir staged from seed_pso.warm_from; K-S1 stage_from
        ('psowarm', {('W1', k): {'exe_dir': '__own__', 'sp_extra': {'mode': 'warm', 'warm_from': '__c1__',
                                                                    'stage_from': 'x\\bin-native'}} for k in (1, 2, 3)},
         {}, lambda R, K, res: res == 'PASS' and C(K, 'S3 W1:1') == 'PASS' and S(R, 'W1', 1)['m']['bin'] == 'x\\bin-native'),
        ('psowarmelse', {('W1', 1): {'exe_dir': '__own__', 'sp_extra': {'mode': 'warm', 'warm_from': 'x\\runs\\other'}}},
         {}, lambda R, K, res: C(K, 'S3 W1:1') == 'CHECK'),
        ('recfile', {('C1', 1): {'rec_file': True}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['class']['status'] == 'FLAG' and res.startswith('PASS-WITH-CHECKS')),
        ('W0psowarm', {('W0', k): {'sp_extra': {'mode': 'warm', 'sha256': None, 'bytes': None, 'warm_from': 'x\\r\\c0',
                                                'files': [{'name': 'cache\\native-pso.bin'}]}} for k in (1, 2, 3)},
         {'roles': ('C0', 'C1', 'W1', 'W0')},
         lambda R, K, res: res == 'PASS' and S(R, 'W0', 1)['status'] == 'PASS' and S(R, 'W0', 1)['cache_class'] == 'warm'),
        ('fpinfo', {}, {}, lambda R, K, res: C(K, 'I1') == 'INFO' and res == 'PASS'),
        ('W1elsewhere', {('W1', 1): {'exe_dir': '__own__'}}, {}, lambda R, K, res: C(K, 'S3 W1:1') == 'CHECK'),
        ('newwarn', {('C1', 1): {'warn': ('Native GPU: pipeline 0x12 compile slow',)}}, {},
         lambda R, K, res: C(K, 'S4') == 'CHECK' and res.startswith('PASS-WITH-CHECKS')),
        ('hardwarn', {('C1', 1): {'warn': ('Native GPU: could not write pipeline cache x (0x80070005)',)}}, {},
         lambda R, K, res: S(R, 'C1', 1)['gates']['warn']['status'] == 'FLAG'),
        ('W0info', {}, {'roles': ('C0', 'C1', 'W1', 'W0')},
         lambda R, K, res: res == 'PASS' and S(R, 'W0', 1)['status'] == 'PASS'),
    ]
    try:
        for i, (name, mods, opt, want) in enumerate(cases):
            d = os.path.join(base, '%02d-%s' % (i, name))
            n = mods if isinstance(mods, int) else 3
            mods = {} if isinstance(mods, int) else mods
            for (role, k), kw in mods.items():
                if kw.get('exe_dir') == '__own__':
                    kw = dict(kw)
                    kw['exe_dir'] = os.path.join(d, '%s-%d' % (role, k))
                    mods[(role, k)] = kw
            specs = _tree(d, n, mods, opt.get('roles', ('C0', 'C1', 'W1')))
            ca = parser().parse_args([])
            ca.expect_fp = opt.get('expect_fp', '')
            ca.min_pairs = opt.get('min_pairs', 3)
            runs, ck, res, src = evaluate(specs, ca)
            ok = bool(want(runs, ck, res))
            out.append('%-4s %-14s %s | %s' % ('ok' if ok else 'BAD', name, res[:110],
                                              ' '.join('%s:%s=%s' % (r['role'], r['pair'], r['status'][0]) for r in runs)))
            if not ok:
                fails.append(name)
                out.append(report(runs, ck, res, src, ca))
            shutil.rmtree(d, ignore_errors=True)
        # band / axis sanity on the good tree
        runs, ck, res, src = evaluate(_tree(os.path.join(base, 'axis'), 1), a)
        c0 = S(runs, 'C0', 1)
        b = c0['m']['bands']
        tot = sum(b[x]['compiles_frames'] for x in ('startup', 't2g', 'gameplay', 'tail'))
        ax = [('gp compiles frames 100', b['gameplay']['compiles_frames'] == 100),
              ('gp compiles stats 100', abs((b['gameplay']['compiles_stats'] or 0) - 100) < 0.6),
              ('gp >=100 = 6', b['gameplay']['ge100'] == 6), ('startup >=100 = 3', b['startup']['ge100'] == 3),
              ('startup >=50 = 3', b['startup']['ge50'] == 3), ('title fps_median 50', b['title']['fps_median'] == 50.0),
              ('compile sum %d = total %d' % (tot, c0['m']['frames_compiles_total']), tot == c0['m']['frames_compiles_total']),
              ('t_d3d12 1.8', c0['m']['t_d3d12'] == 1.8),
              ('C1 seed done 30.0, margin 90', S(runs, 'C1', 1)['m']['t_seed_done'] == 30.0
               and S(runs, 'C1', 1)['m'].get('drain_margin_s') == 90.0)]
        real = RX['sum_saves'].search(   # psorows 20261126-004339-s0-ref-cold game.log L3027 (copied)
            '[2026-11-26 00:48:21.605] [info] [core] [t23008] PSO saves: 14 written (6448424 bytes), 0 failed, 0 postponed; '
            'mutex held 1.9 ms in total, worst 0.2 ms; copy 1.7 ms, allocation outside the mutex 2.0 ms, write 54.3 ms; '
            '0 retries, 0 allocations under the mutex')
        ax.append(('real PSO saves line: worst 0.2 ms', bool(real) and fnum(real.group(6)) == 0.2))
        for nm, ok in ax:
            out.append('%-4s axis: %s' % ('ok' if ok else 'BAD', nm))
            if not ok:
                fails.append('axis ' + nm)
    finally:
        shutil.rmtree(base, ignore_errors=True)
    if smoke:
        r = analyse(os.path.abspath(smoke), 'C0', '1', a)
        summ = rjson(os.path.join(smoke, 'summary.json'))
        b = r['m']['bands']
        out.append('')
        out.append('SMOKE (as C0): ' + smoke)
        out.append(report([r], [], 'n/a (smoke, single run)', compile_src(a, [r]), a).rstrip('\n'))
        tot = sum((b.get(x) or {}).get('compiles_frames', 0) for x in ('startup', 't2g', 'gameplay', 'tail'))
        sm = [('class PASS cold', r['gates']['class']['status'] == 'PASS' and r['cache_class'] == 'cold'),
              ('route PASS', r['gates']['route']['status'] == 'PASS'),
              ('marks PASS', r['gates']['marks']['status'] == 'PASS'),
              ('flush FLAG (old bin, no flush line)', r['gates']['flush']['status'] == 'FLAG'),
              ('gameplay >=100 = %s (oracle gameplay_post 71 +-5)' % (b.get('gameplay') or {}).get('ge100'),
               abs(((b.get('gameplay') or {}).get('ge100') or -99) - 71) <= 5),
              ('band compiles sum %d = summary pipeline_creations %s' % (tot, (summ.get('frames') or {}).get('pipeline_creations')),
               tot == (summ.get('frames') or {}).get('pipeline_creations')),
              ('t_d3d12 %s < first frame %s' % (r['m']['t_d3d12'], r['m']['t_first_frame']),
               r['m']['t_d3d12'] is not None and r['m']['t_d3d12'] < r['m']['t_first_frame'])]
        for nm, ok in sm:
            out.append('%-4s smoke: %s' % ('ok' if ok else 'BAD', nm))
            if not ok:
                fails.append('smoke ' + nm)
    out.append('SELFTEST %s (%d cases + axis%s)%s' % ('FAIL' if fails else 'PASS', len(cases), ' + smoke' if smoke else '',
                                                     ': ' + ', '.join(fails) if fails else ''))
    sys.stdout.write('\n'.join(out) + '\n')
    return 1 if fails else 0


def main():
    a = parser().parse_args()
    if a.selftest:
        return selftest(a.smoke)
    try:
        specs = parse_runs(a.run)
        for s in a.band:
            if '=' not in s or ':' not in s.split('=', 1)[1]:
                raise ValueError('--band needs NAME=MARKA:MARKB: %s' % s)
    except ValueError as e:
        sys.stderr.write('%s\n' % e)
        return 2
    if not specs:
        parser().print_help()
        return 2
    runs, ck, res, src = evaluate(specs, a)
    txt = report(runs, ck, res, src, a)
    if a.out:
        with open(a.out, 'w', encoding='utf-8', newline='\n') as f:
            f.write(txt)
    sys.stdout.write(txt)
    if a.json:
        with open(a.json, 'w', encoding='utf-8', newline='\n') as f:
            json.dump({'args': vars(a), 'runs': runs, 'checks': ck, 'result': res, 'compile_src': src}, f, indent=1,
                      default=str)
            f.write('\n')
    return 1 if res.startswith('FAIL') else 0


if __name__ == '__main__':
    sys.exit(main())
