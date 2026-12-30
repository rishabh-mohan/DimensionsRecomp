#!/usr/bin/env python3
# test_prewarm1.py - M2: exercises prewarm1.py without compiling or linking. Writes only under
# build\agent2\prewarm1\test\t-<stamp>\. Steps: overlay (git apply of the pinned diff, blob checks), ccdb, CTL/ON
# fp scripts + python recompute (CTL must give e5c874ca2b87a59d), recompile.py --dry-run for CTL and ON, rev b: two
# calls per variant, group b with -fno-file-reproducible (writes the
# exact commands, compiles nothing) + the include/macro/source gates on them + deps_cmd, relink.py --dry-run with the
# replace files (the keys must match the ninja edge), parse_deps / norm_dep / deps_gates on synthetic data, wr() guard.
import datetime, importlib.util, os, re, subprocess, sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('prewarm1', os.path.join(HERE, '..', 'prewarm1.py'))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
T = os.path.join(m.PW, 'test', 't-' + stamp)
os.makedirs(m.wr(T))
m.log.open(os.path.join(T, 'test-log.txt'))
res = []


def check(name, ok):
    res.append((name, bool(ok)))
    m.log('%s %s' % ('PASS' if ok else 'FAIL', name))


gates = []
gate = lambda n, ok: (gates.append((n, bool(ok))), m.log('%s %s' % ('PASS' if ok else 'FAIL', n)), bool(ok))[2]

# 1. overlay
ov = os.path.join(T, 'ov')
m.build_overlay(ov, T, gate)
check('overlay gates all PASS (%d)' % len(gates), gates and all(ok for _, ok in gates))
stb = os.path.join(m.W, 'build', 'agent16', 'prewarm', 'stage', 'b')
for f, _, _, _ in m.DIFF_FILES:
    p, q = os.path.join(ov, f.replace('/', os.sep)), os.path.join(stb, f.replace('/', os.sep))
    m.log('INFO post %s = stage\\b copy: %s' % (f, os.path.isfile(q) and m.sha(p) == m.sha(q)))
# 2. ccdb
ccdb = os.path.join(T, 'ccdb.json')
m.derive_ccdb(ccdb)
check('derive_ccdb wrote %d entries' % len(m.TUS), len(__import__('json').load(open(ccdb))) == len(m.TUS))
# rev b: group a = the TUs native6pack recompiled (binwork on\replace.txt), group b = the ones it linked from snap1-on
bw_keys = {l.split('=', 1)[0] for l in open(os.path.join(m.BW, 'replace.txt'), encoding='utf-8').read().splitlines() if '=' in l}
check('group a = TUs in binwork replace.txt (device/pipeline_library/shader_archive), group b = the rest',
      all((t[3] in bw_keys) == (not t[4]) for t in m.TUS) and [g for g, _, _ in m.GROUPS] == ['a', 'b']
      and m.GROUPS[0][2] == [] and m.GROUPS[1][2] == ['--flag=' + m.NFR])
ovsrc = os.path.join(ov, 'rexlego', 'src')
f2map = '--flag=-fmacro-prefix-map=%s=%s' % (m.fwd(os.path.join(m.F2OV, 'rexlego')), m.fwd(os.path.join(m.SNAP, 'rexlego')))
ovmap = '--flag=-fmacro-prefix-map=%s=%s' % (m.fwd(os.path.join(ov, 'rexlego')), m.fwd(os.path.join(m.SNAP, 'rexlego')))
fps = {}
for v in ('ctl', 'on'):
    ctl = v == 'ctl'
    o = os.path.join(T, v)
    x = dict(o=o, gen=os.path.join(o, 'gen'), fp=os.path.join(o, 'fp.cmake'), obj=os.path.join(o, 'obj'),
             lst_a=os.path.join(o, 'list-a.tsv'), lst_b=os.path.join(o, 'list-b.tsv'), rep=os.path.join(o, 'replace.txt'),
             link=os.path.join(o, 'link'), logs=os.path.join(o, 'logs'), logs_a=os.path.join(o, 'logs', 'a'),
             logs_b=os.path.join(o, 'logs', 'b'))
    for k in ('o', 'gen', 'obj', 'link', 'logs', 'logs_a', 'logs_b'):
        os.makedirs(m.wr(x[k]), exist_ok=True)
    m.write_inputs(x, ov, ctl)
    fpp, nin = m.fp_python(x['fp'])
    fps[v] = fpp
    m.log('%s python fingerprint %s over %d inputs' % (v, fpp, nin))
    txt = open(x['fp'], encoding='utf-8').read()
    check('%s fp.cmake: no binwork gen path left, own gen path x2' % v,
          m.fwd(os.path.join(m.BW, 'gen')) not in txt and txt.count(m.fwd(x['gen'])) == 2)
    if ctl:
        check('CTL python fingerprint == native6pack %s' % m.FP_N6, fpp == m.FP_N6)
    else:
        check('ON fp %s differs from e5c874ca/1616ce65/a349d529' % fpp, fpp not in (m.FP_N6, m.FP_OLD, m.FP_N5))
        check('ON fp.cmake names the 3 overlay headers and no snap1 copy of them',
              all(m.fwd(os.path.join(ov, f)) in txt and m.fwd(os.path.join(m.SNAP, f)) + ';' not in txt
                  and m.fwd(os.path.join(m.SNAP, f)) + '"' not in txt for f in m.FP_SWAP))
    inc = [os.path.join(m.BW, 'gen')] if ctl else [ovsrc, x['gen']]
    rcs = []
    for g, tus, gflags in m.GROUPS:  # rev b: the same two recompile.py calls as prewarm1.py
        cmd = [m.PY, m.pin('recompile'), '--ccdb', ccdb, '--list', x['lst_' + g], '--jobs', '2', '--priority', 'idle',
               '--fwd-src', f2map] + ([] if ctl else [ovmap]) + gflags + sum([['--include-first', d] for d in inc], []) + [
            '--log-dir', x['logs_' + g], '--dry-run']
        r = subprocess.run(cmd, cwd=m.SNAPON, capture_output=True, text=True)
        m.log('recompile --dry-run %s group %s exit %d: %s' % (v, g, r.returncode, r.stdout.strip().splitlines()[-1:]))
        rcs.append(r.returncode)
    check('%s recompile.py --dry-run exit 0 (groups a + b)' % v, rcs == [0, 0])
    cl = m.all_cmds(x)
    want = ['-I' + m.fwd(d) for d in inc]
    check('%s include-first right after the compiler in all %d commands' % (v, len(cl)),
          len(cl) == len(m.TUS) and all(c.split(' ')[1:1 + len(want)] == want for _, c in cl))
    check('%s macro-prefix-map flag(s) in all commands' % v,
          all(f2map[7:] in c and (ctl or ovmap[7:] in c) for _, c in cl))
    check('%s %s once in main/depth_resample/native_overlay_gpu, absent from device/pipeline_library/shader_archive'
          % (v, m.NFR), len(cl) == 6 and all(c.split(' ').count(m.NFR) == (1 if t[4] else 0) for (_, c), t in zip(cl, m.TUO))
          and sorted(t[0] for t in m.TUO if t[4]) == ['depth_resample.cpp', 'main.cpp', 'native_overlay_gpu.cpp'])
    srcs = {tu: c.split(' -c ')[1].split(' ')[0] for (_, c), (tu, _, _, _, _) in zip(cl, m.TUO)}
    if ctl:
        check('CTL compiles all 6 from snap1', all(srcs[tu] == m.fwd(os.path.join(m.SNAP, s)) for tu, s, _, _, _ in m.TUS))
    else:
        check('ON compiles main.cpp + pipeline_library.cpp from the overlay, the other 4 from snap1',
              all((m.fwd(os.path.join(ov, s_)) == srcs[tu]) == fo for tu, s_, fo, _, _ in m.TUS))
    for (cwd_, c), (tu, _, _, _, _) in zip(cl, m.TUO):
        d = m.deps_cmd(c, os.path.join(o, tu + '.d'))
        ok = d[-3:] == ['-M', '-MF', os.path.join(o, tu + '.d')] and '-o' not in d and '-c' not in d and \
            re.search(r'[/\\]%s\.obj$' % re.escape(tu), c.split(' -o ')[1].split(' ')[0])
        check('%s deps_cmd %s: -M -MF, no -o/-c, order ok' % (v, tu), ok)
    for tu, _, _, _, _ in m.TUS:  # relink.py checks that replacements exist: empty placeholders (dry run only)
        open(m.wr(os.path.join(x['obj'], tu + '.obj')), 'wb').close()
    r = subprocess.run([m.PY, m.pin('relink'), '--ninja', m.pin('ninja'), '--target', 'legodimensions.exe', '--out-dir',
                        x['link'], '--priority', 'idle', '--link-flag', '-Xlinker /threads:2', '--replace-file',
                        x['rep'], '--dry-run'], cwd=m.SNAPON, capture_output=True, text=True)
    open(m.wr(os.path.join(o, 'relink-dry.txt')), 'w', encoding='utf-8').write(r.stdout + r.stderr)
    nrep = len(re.findall(r'(?im)^\s*replace', r.stdout))
    m.log('relink --dry-run %s exit %d; "replace" lines %d; tail %s' % (v, r.returncode, nrep,
                                                                      r.stdout.strip().splitlines()[-2:]))
    check('%s relink.py --dry-run with the 11 replacements exit 0' % v, r.returncode == 0)

# 3. deps parsing + gates (synthetic)
dfile = os.path.join(T, 'syn.d')
S = m.SNAP
open(m.wr(dfile), 'w').write('main.o: %s \\\n  %s\\rexlego\\src\\a\\ b.h \\\n  C:\\x\\y.h\n' % (
    os.path.join(ov, 'rexlego', 'src', 'main.cpp'), S))
ps = m.parse_deps(dfile)
check('parse_deps: 3 deps, escaped space kept', len(ps) == 3 and any(p.endswith('a b.h') for p in ps))
n = lambda p: os.path.normcase(os.path.normpath(p))
gen_on = os.path.join(T, 'on', 'gen')
ctl_sets = {'main.cpp': {n(os.path.join(S, 'rexlego', 'src', 'main.cpp')), n(os.path.join(S, 'rexlego', 'src', 'legodimensions_app.h')),
                         n(os.path.join(m.BW, 'gen', 'native_gpu_build_info.h')), n(r'C:\sys\vector')}}
good = {'main.cpp': {n(os.path.join(ov, 'rexlego', 'src', 'main.cpp')), n(os.path.join(ov, 'rexlego', 'src', 'legodimensions_app.h')),
                     n(os.path.join(gen_on, 'native_gpu_build_info.h')), n(r'C:\sys\vector'),
                     n(os.path.join(ov, 'rexlego', 'src', 'gpu_native', 'pipeline_library.h'))}}
for label, on_sets, expect in (
        ('good', good, True),
        ('snap1 copy used', {'main.cpp': good['main.cpp'] | {n(os.path.join(S, 'rexlego', 'src', 'legodimensions_app.h'))}}, False),
        ('lost a CTL header', {'main.cpp': good['main.cpp'] - {n(r'C:\sys\vector')}}, False),
        ('foreign overlay file', {'main.cpp': good['main.cpp'] | {n(os.path.join(ov, 'rexlego', 'src', 'other.h'))}}, False)):
    g2 = []
    m.deps_gates(lambda nm, ok: (g2.append(ok), ok)[1], {'ctl': ctl_sets, 'on': on_sets}, ov, gen_on)
    check('deps_gates synthetic "%s" -> %s' % (label, 'PASS' if expect else 'FAIL'), all(g2) == expect)
# 4. write guard
try:
    m.wr(os.path.join(m.A2, 'snap1', 'x'))
    check('wr() refuses build\\agent2\\snap1', False)
except SystemExit:
    check('wr() refuses build\\agent2\\snap1', True)
try:
    m.wr(os.path.join(m.A2, 'prewarm1-binX', 'x'))
    check('wr() refuses build\\agent2\\prewarm1-binX (prefix trick)', False)
except SystemExit:
    check('wr() refuses build\\agent2\\prewarm1-binX (prefix trick)', True)
check('listing() ignores the 3 output names', not any(x.startswith(i) for x in m.listing([r'build\agent2'])
                                                      for i in m.WATCH_IGNORE))
nf = sum(not ok for _, ok in res)
m.log('expected ON fingerprint %s' % fps.get('on'))
m.log('RESULT %d/%d PASS' % (len(res) - nf, len(res)))
sys.exit(1 if nf else 0)
