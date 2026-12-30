#!/usr/bin/env python3
"""pw_quick.py (M12): fast read-out of the untimed PSO pre-warm pair (C1 cold + seed, C0 cold no seed), plus an
optional reference C0 from another build (e.g. V3 native6pack, different fp: indicative only). Read-only.

usage: pw_quick.py [--c1 DIR] [--c0 DIR] [--ref DIR] [--expect-fp HEX] [--out-dir DIR] [--mark-* NAME]

Prints per run: gates (pw_gates.analyse), fp, D3D12 ready, seed start / drain line (compiled/failed/of/elapsed_ms) vs
the in-level mark, the close-flush line, PSO saves mutex worst, cache saves, title/gameplay median fps, peak_ws; per
band (startup / title / t2g / gameplay / tail): frames, median fps, >=100 / >=50 ms frames, PSO compiles (frames.csv
and PSO stats), compile ms; then C1 vs C0 (and vs ref) per band. Writes pw-quick.txt and pw-quick.png (frame time over
time per run with band shading and marks, plus bars of >=100 ms hitches / compiles per band) to --out-dir.
Bands use the pw_gates time axis: seconds since process start (frames.csv cumsum from summary first_frame_s).
Untimed runs: route-only wording; one run per arm, no CI.
"""
import argparse, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pw_gates as pg  # noqa: E402  (build\agent12\prewarm\pw_gates.py, which imports s5_gates.py)

BANDS = ('startup', 'title', 't2g', 'gameplay', 'tail')
COL = {'C1': (31, 119, 180), 'C0': (214, 39, 40), 'REF': (120, 120, 120)}
BAND_FILL = {'startup': (235, 235, 245), 'title': (230, 245, 230), 't2g': (250, 240, 220), 'gameplay': (245, 228, 228)}


def load(role, d, a):
    r = pg.analyse(os.path.abspath(d), 'C0' if role == 'REF' else role, '1', a)
    run = pg.load_run(d)
    summ = pg.rjson(os.path.join(d, 'summary.json'))
    ff = pg.fnum(summ.get('first_frame_s'))
    marks = pg.read_marks(os.path.join(d, 'input.csv'))
    if ff is None:
        ff = marks.get('first-frame', 0.0)
    r['fr'] = pg.read_frames(os.path.join(d, 'frames.csv'), ff)
    r['allmarks'] = marks
    r['label'] = role
    r['run'] = run
    return r


def f(x, nd=2):
    if x is None:
        return '-'
    if isinstance(x, float):
        return ('%.' + str(nd) + 'f') % x
    return str(x)


def text(runs, a):
    L = ['pw_quick.py: untimed read-out (route-only; one run per arm, no CI). Marks title=%s title_end=%s gameplay=%s '
         'end=%s; expect fp %s. Bands: startup [0, title), title [title, title_end), t2g [title, in-level) (includes '
         'title), gameplay [in-level, end), tail [end, exit)' % (a.mark_title, a.mark_title_end, a.mark_gameplay, a.mark_end, a.expect_fp or '-')]
    for r in runs:
        m = r['m']
        sd = m['seed_done'] or {}
        L += ['', '== %s  %s' % (r['label'], r['dir']),
              '  status %s; class %s; gates %s' % (r['status'], r['cache_class'], ', '.join(
                  '%s=%s' % (k, x['status']) for k, x in r['gates'].items())),
              '  fp %s%s; bin %s' % (m['fp'], '' if not a.expect_fp else (' (matches)' if m['fp'] == a.expect_fp.lower()
                                                                          else ' (EXPECTED %s)' % a.expect_fp), m['bin']),
              '  D3D12 ready %s s; first frame %s s; title %s s; in-level %s s; end %s s' % (
                  f(m['t_d3d12'], 3), f(m['t_first_frame'], 3), f(m['marks'].get(a.mark_title)), f(m['t_gameplay']),
                  f(m['marks'].get(a.mark_end))),
              '  seed: lines %s; start %s; drain %s at %s s (%s); in-level %s s; margin %s s' % (
                  m['seed_lines'] or '-', m['seed_start'] or '-',
                  'compiled=%s failed=%s of=%s elapsed_ms=%s stopped=%s' % (
                      f(sd.get('compiled')), f(sd.get('failed')), f(sd.get('of')), f(sd.get('elapsed_ms'), 1),
                      sd.get('stopped')) if sd else '-',
                  f(m['t_seed_done']), m['seed_done_src'], f(m['t_gameplay']), f(m.get('drain_margin_s'))),
              '  startup line %s' % (m['startup'] or '-'),
              '  close flush: %s' % ('flushed on close %s' % m['flush'] if m['flush'] is not None else
                                     ('SKIPPED: %s' % m['flush_skip'] if m['flush_skip'] else 'NO LINE')),
              '  PSO saves mutex worst %s ms (%s); cache saves %d, with a >=50 ms frame within +-1 frame %s' % (
                  f(m['save_worst_ms']), 'summary %s' % m['sum_saves'] if m['sum_saves'] else 'no PSO saves summary',
                  m['n_saves'], f(m['save_hitch'])),
              '  peak_ws %s MB; close %s; recipes saved %s; stale temporaries removed %s' % (
                  f(m['peak_ws_mb'], 0), m['close_method'], f(m['recipes_saved']), f(m['stale_tmp']))]
        b = m['bands']
        if not b:
            L.append('  NO BANDS (marks or frames.csv missing): %s' % r['gates'].get('marks', {}).get('why'))
            continue
        L.append('  %-9s %8s %8s %8s %7s %6s %10s %10s %10s %10s' % ('band', 'from_s', 'to_s', 'frames', 'fps_md', '>=100',
                                                              '>=50', 'comp_frm', 'comp_stat', 'comp_ms'))
        for n in BANDS:
            x = b.get(n)
            if x:
                L.append('  %-9s %8s %8s %8d %7s %6d %10d %10d %10s %10s' % (
                    n, f(x['a']), f(x['b']), x['frames'], f(x['fps_median']), x['ge100'], x['ge50'], x['compiles_frames'],
                    f(x['compiles_stats'], 0), f(x['compile_ms_frames'], 0)))
        L.append('  frames.csv compiles total %s over %s frames' % (m.get('frames_compiles_total'), m.get('frames_total')))
    by = {r['label']: r for r in runs}
    for x, y in (('C1', 'C0'), ('C1', 'REF'), ('C0', 'REF')):
        if x in by and y in by and by[x]['m']['bands'] and by[y]['m']['bands']:
            L += ['', '== %s vs %s (single runs, untimed: indicative)%s' % (x, y, '; REF is another build / fp: '
                  'cross-build, indicative only' if y == 'REF' else '')]
            L.append('  %-9s %13s %13s %15s %13s' % ('band', '>=100', '>=50', 'compiles(frm)', 'fps_md'))
            for n in BANDS:
                p, q = by[x]['m']['bands'].get(n), by[y]['m']['bands'].get(n)
                if p and q:
                    L.append('  %-9s %13s %13s %15s %13s' % (
                        n, '%d vs %d' % (p['ge100'], q['ge100']), '%d vs %d' % (p['ge50'], q['ge50']),
                        '%d vs %d' % (p['compiles_frames'], q['compiles_frames']),
                        '%s vs %s' % (f(p['fps_median'], 1), f(q['fps_median'], 1))))
            mx, my = by[x]['m'], by[y]['m']
            L.append('  D3D12 ready %s vs %s s; in-level %s vs %s s; peak_ws %s vs %s MB; save worst %s vs %s ms' % (
                f(mx['t_d3d12'], 3), f(my['t_d3d12'], 3), f(mx['t_gameplay']), f(my['t_gameplay']),
                f(mx['peak_ws_mb'], 0), f(my['peak_ws_mb'], 0), f(mx['save_worst_ms']), f(my['save_worst_ms'])))
    L += ['', 'CAVEATS: untimed single runs (no CI; route-only wording); compiles from PSO stats are apportioned to bands '
          '(~10 s); the NVIDIA DXCache warmed by earlier runs affects every arm; a seed built from the same route is '
          'best-case coverage (D12).']
    if 'REF' in by:
        L.append('CAVEAT REF: %s is a different build (fp %s, bin %s); compare only shapes, not deltas.' % (
            by['REF']['dir'], by['REF']['m']['fp'], by['REF']['m']['bin']))
    return '\n'.join(L) + '\n'


def chart(runs, a, path):
    from PIL import Image, ImageDraw, ImageFont
    font = ImageFont.load_default()
    W, PH, BH, LM, RM, TOP = 1600, 250, 330, 70, 20, 30
    runs = [r for r in runs if r['fr'] and r['fr']['t']]
    H = TOP + PH * len(runs) + BH + 30
    im = Image.new('RGB', (W, H), 'white')
    dr = ImageDraw.Draw(im)
    dr.text((LM, 8), 'PSO pre-warm read-out: frame time (ms, clipped at 200) vs seconds since process start; '
            'max per pixel column; ticks at the bottom = frames with PSO compiles', fill='black', font=font)
    tmax = max(r['fr']['t'][-1] for r in runs) if runs else 1.0
    YMAX = 200.0
    X = lambda t: LM + (W - LM - RM) * min(max(t, 0.0), tmax) / tmax   # noqa: E731
    for i, r in enumerate(runs):
        y0, y1 = TOP + PH * i + 15, TOP + PH * (i + 1) - 10
        Y = lambda v, y0=y0, y1=y1: y1 - (y1 - y0) * min(v, YMAX) / YMAX   # noqa: E731
        mk = r['m']['marks']
        names = [a.mark_title, a.mark_title_end, a.mark_gameplay, a.mark_end]
        tt, te, tg, tz = (mk.get(n) for n in names)
        for bn, p, q in (('startup', 0.0, tt), ('title', tt, te), ('t2g', te, tg), ('gameplay', tg, tz)):
            if p is not None and q is not None:
                dr.rectangle([X(p), y0, X(q), y1], fill=BAND_FILL[bn])
                dr.text((X(p) + 3, y0 + 2), 'to level' if bn == 't2g' else bn, fill=(90, 90, 90), font=font)
        for v in (16.7, 33.3, 50.0, 100.0):
            dr.line([LM, Y(v), W - RM, Y(v)], fill=(200, 200, 200))
            dr.text((LM - 40, Y(v) - 6), '%g' % v, fill=(110, 110, 110), font=font)
        cols = {}
        fr = r['fr']
        for t, v, pc in zip(fr['t'], fr['iv'], fr['pc']):
            c = int(X(t))
            lo, hi, n = cols.get(c, (v, v, 0))
            cols[c] = (min(lo, v), max(hi, v), n + pc)
        col = COL.get(r['label'], (0, 0, 0))
        for c, (lo, hi, n) in cols.items():
            dr.line([c, Y(lo), c, Y(hi)], fill=col)
            if n:
                dr.line([c, y1 + 1, c, y1 + 6], fill=(0, 0, 0))
        for n in names:
            if mk.get(n) is not None:
                dr.line([X(mk[n]), y0, X(mk[n]), y1], fill=(60, 60, 60))
        m = r['m']
        for t, lab, c in ((m['t_d3d12'], 'D3D12', (0, 128, 0)), (m['t_seed_done'], 'seed done', (128, 0, 128))):
            if t is not None:
                dr.line([X(t), y0, X(t), y1], fill=c, width=2)
                dr.text((X(t) + 3, y0 + 14), lab, fill=c, font=font)
        gp = m['bands'].get('gameplay') or {}
        dr.text((LM, y0 - 13), '%s  %s  fp %s  gameplay: >=100 %s, >=50 %s, compiles %s, median fps %s' % (
            r['label'], os.path.basename(r['dir']), m['fp'], gp.get('ge100'), gp.get('ge50'), gp.get('compiles_frames'),
            gp.get('fps_median')), fill=col, font=font)
        dr.rectangle([LM, y0, W - RM, y1], outline=(0, 0, 0))
    for s in range(0, int(tmax) + 1, 10 if tmax < 300 else 30):
        dr.text((X(s) - 6, TOP + PH * len(runs) - 8), str(s), fill='black', font=font)
    # bars: >=100 ms frames and compiles per band
    by0 = TOP + PH * len(runs) + 25
    bands = ('startup', 'title', 't2g', 'gameplay')
    half = (W - LM - RM) // 2
    for k, (key, title) in enumerate((('ge100', '>=100 ms frames per band'), ('compiles_frames', 'PSO compiles per band '
                                                                                                 '(frames.csv)'))):
        x0 = LM + k * half
        vals = [[(r['m']['bands'].get(b) or {}).get(key) or 0 for b in bands] for r in runs]
        vmax = max([v for row in vals for v in row] + [1])
        dr.text((x0, by0), title, fill='black', font=font)
        gy0, gy1 = by0 + 18, by0 + BH - 40
        gw = (half - 40) / len(bands)
        bw = max(4, gw / (len(runs) + 1))
        for j, b in enumerate(bands):
            for i, r in enumerate(runs):
                v = vals[i][j]
                bx = x0 + j * gw + i * bw
                top = gy1 - (gy1 - gy0) * v / vmax
                dr.rectangle([bx, top, bx + bw - 2, gy1], fill=COL.get(r['label'], (0, 0, 0)))
                dr.text((bx, top - 12), str(int(v)), fill='black', font=font)
            dr.text((x0 + j * gw, gy1 + 4), b, fill='black', font=font)
        dr.line([x0, gy1, x0 + half - 40, gy1], fill='black')
    lx = W - RM - 250
    for i, r in enumerate(runs):
        dr.rectangle([lx, by0 + 14 * i, lx + 10, by0 + 14 * i + 10], fill=COL.get(r['label'], (0, 0, 0)))
        dr.text((lx + 14, by0 + 14 * i), '%s %s' % (r['label'], os.path.basename(r['dir'])), fill='black', font=font)
    im.save(path)


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--c1', default='')
    p.add_argument('--c0', default='')
    p.add_argument('--ref', default='', help='reference C0 from another build (cross-build caveat)')
    p.add_argument('--expect-fp', default='')
    p.add_argument('--out-dir', default='')
    p.add_argument('--mark-title', default='title')
    p.add_argument('--mark-title-end', default='press-start')
    p.add_argument('--mark-gameplay', default='in-level')
    p.add_argument('--mark-end', default='end')
    o = p.parse_args()
    a = pg.parser().parse_args([])
    for k in ('expect_fp', 'mark_title', 'mark_title_end', 'mark_gameplay', 'mark_end'):
        setattr(a, k, getattr(o, k))
    specs = [(lab, d) for lab, d in (('C1', o.c1), ('C0', o.c0), ('REF', o.ref)) if d]
    if not specs:
        p.print_help()
        return 2
    for lab, d in specs:
        if not os.path.isdir(d):
            sys.stderr.write('%s: not a directory: %s\n' % (lab, d))
            return 2
    runs = [load(lab, d, a) for lab, d in specs]
    txt = text(runs, a)
    sys.stdout.write(txt)
    if o.out_dir:
        os.makedirs(o.out_dir, exist_ok=True)
        tp, pp = os.path.join(o.out_dir, 'pw-quick.txt'), os.path.join(o.out_dir, 'pw-quick.png')
        with open(tp, 'w', encoding='utf-8', newline='\n') as fh:
            fh.write(txt)
        try:
            chart(runs, a, pp)
            sys.stdout.write('wrote %s\nwrote %s\n' % (tp, pp))
        except Exception as e:   # the text read-out must not depend on the chart
            sys.stdout.write('wrote %s\nCHART FAILED: %r\n' % (tp, e))
    return 0


if __name__ == '__main__':
    sys.exit(main())
