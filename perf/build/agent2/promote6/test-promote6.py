# test-promote6.py - M2: sandbox test of APPLY-PROMOTE6.ps1 on fake bins (no real bin, LATEST or kit dir touched).
# Builds a fake WS under SCR\p6test\ws-<n>, copies the script with its hash pins replaced by the fakes' hashes,
# and runs: check, Go, Go again (refused), rollback check, rollback Go, HOLD refusal, kit-lock refusal,
# write-verify failure -> auto-revert, -NoLatest apply.
import hashlib, os, re, shutil, subprocess, sys, time

REAL = r'<workspace>'
SCRIPT = os.path.join(REAL, r'build\agent2\promote6\APPLY-PROMOTE6.ps1')
VB = os.path.join(REAL, r'build\agent2\session3\verify-bins.py')
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'p6test')
res = []


def sha(p):
    return hashlib.sha256(open(p, 'rb').read()).hexdigest().upper()


def shas(s):
    return hashlib.sha256(s.encode()).hexdigest().upper()


def mkbin(d, tag, fp):
    os.makedirs(d)
    rows = []
    for n, body in (('legodimensions.exe', 'EXE-' + tag), ('rexruntime.dll', 'RT-shared'), ('legodimensions.map', 'MAP-' + tag)):
        p = os.path.join(d, n)
        open(p, 'wb').write((body * 1000).encode())
        rows.append('%s\t%d\t2026-11-26 08:57:09\t%s\tsrc\\%s' % (n, os.path.getsize(p), sha(p), n))
    open(os.path.join(d, 'MANIFEST.txt'), 'w', newline='\r\n').write(
        '# fake %s, native GPU fingerprint %s\n# files: name, size, mtime, sha256, source\n%s\n' % (tag, fp, '\n'.join(rows)))


def build(n, bad_new=False):
    ws = os.path.join(ROOT, 'ws-%d' % n)
    if os.path.exists(ws):
        shutil.rmtree(ws)
    pack = os.path.join(ws, r'build\agent16\pack')
    mkbin(os.path.join(pack, 'native6pack-bin'), 'n6', 'e5c874ca2b87a59d')
    mkbin(os.path.join(pack, 'native4bp-bin'), 'n4bp', '39129c4c059be5f0')
    os.makedirs(os.path.join(pack, 'run-20261126-085430'))
    open(os.path.join(pack, 'LATEST-bin.txt'), 'w', newline='\n').write('native4bp-bin PASS old\n')
    open(os.path.join(pack, 'LATEST-pack.txt'), 'w', newline='\n').write('run-20261125-173813 PASS old\n')
    gp = os.path.join(ws, r'build\agent3\gameplay')
    shutil.copytree(os.path.join(pack, 'native4bp-bin'), os.path.join(gp, 'bin-native'))
    os.makedirs(os.path.join(gp, 'logs'))
    open(os.path.join(gp, r'logs\gameplay.lock'), 'w').close()
    os.makedirs(os.path.join(ws, r'build\agent2\session3'))
    shutil.copy2(VB, os.path.join(ws, r'build\agent2\session3\verify-bins.py'))
    os.makedirs(os.path.join(ws, 'perf-notes'))
    src = open(SCRIPT, encoding='utf-8').read()
    lbin_txt = re.search(r'\$LBIN_TXT\s*=\s*"(.*?)`n"', src).group(1)
    lbin_txt = lbin_txt.replace('$SRC_MF', sha(os.path.join(pack, r'native6pack-bin\MANIFEST.txt'))).replace('$SRC_FP', 'e5c874ca2b87a59d') + '\n'
    lpack_txt = re.search(r'\$LPACK_TXT\s*=\s*"(.*?)`n"', src).group(1) + '\n'
    pins = {
        'SRC_MF': sha(os.path.join(pack, r'native6pack-bin\MANIFEST.txt')),
        'SRC_EXE': sha(os.path.join(pack, r'native6pack-bin\legodimensions.exe')),
        'OLD_MF': sha(os.path.join(pack, r'native4bp-bin\MANIFEST.txt')),
        'OLD_EXE': sha(os.path.join(pack, r'native4bp-bin\legodimensions.exe')),
        'LBIN_OLD': sha(os.path.join(pack, 'LATEST-bin.txt')),
        'LPACK_OLD': sha(os.path.join(pack, 'LATEST-pack.txt')),
        'LBIN_NEW': shas(lbin_txt) if not bad_new else '0' * 64,
        'LPACK_NEW': shas(lpack_txt),
    }
    for k, v in pins.items():
        src, c = re.subn(r"(?m)^(\$%s\s*=\s*)'[0-9A-F]{64}'" % k, lambda m: m.group(1) + "'" + v + "'", src)
        assert c == 1, k
    d = os.path.join(ws, r'build\agent2\promote6')
    os.makedirs(d)
    open(os.path.join(d, 'APPLY-PROMOTE6.ps1'), 'w', encoding='utf-8', newline='\n').write(src)
    return ws, pins


def run(ws, *a):
    p = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                        os.path.join(ws, r'build\agent2\promote6\APPLY-PROMOTE6.ps1')] + list(a),
                       capture_output=True, text=True, errors='replace')
    return p.returncode, p.stdout + p.stderr


def check(name, cond, out=''):
    res.append((name, bool(cond)))
    print('%s %s' % ('PASS' if cond else 'FAIL', name))
    if not cond:
        print(out[-3000:])


def mf(ws, rel):
    return sha(os.path.join(ws, rel, 'MANIFEST.txt'))


GP = r'build\agent3\gameplay'
ws, P = build(1)
rc, o = run(ws); check('check mode exit 0', rc == 0 and 'RESULT: CHECK OK' in o, o)
check('check mode wrote nothing', not os.path.exists(os.path.join(ws, GP, 'bin-native4bp')) and mf(ws, GP + r'\bin-native') == P['OLD_MF'])
rc, o = run(ws, '-Go'); check('apply exit 0', rc == 0 and 'RESULT: APPLY OK' in o, o)
check('apply: bin-native = native6pack', mf(ws, GP + r'\bin-native') == P['SRC_MF'])
check('apply: bin-native4bp = native4bp', mf(ws, GP + r'\bin-native4bp') == P['OLD_MF'])
check('apply: LATEST written', sha(os.path.join(ws, r'build\agent16\pack\LATEST-bin.txt')) == P['LBIN_NEW']
      and sha(os.path.join(ws, r'build\agent16\pack\LATEST-pack.txt')) == P['LPACK_NEW'])
check('apply: pinned untouched', mf(ws, r'build\agent16\pack\native6pack-bin') == P['SRC_MF'] and mf(ws, r'build\agent16\pack\native4bp-bin') == P['OLD_MF'])
check('apply: record written', any(f.startswith('PROMOTED-') for f in os.listdir(os.path.join(ws, r'build\agent2\promote6'))))
time.sleep(1.1)
rc, o = run(ws, '-Go'); check('apply twice -> exit 2 (backup exists)', rc == 2 and 'already exists' in o, o)
rc, o = run(ws, '-Rollback'); check('rollback check exit 0', rc == 0 and 'RESULT: CHECK OK' in o, o)
rc, o = run(ws, '-Rollback', '-Go'); check('rollback exit 0', rc == 0 and 'RESULT: ROLLBACK OK' in o, o)
check('rollback: bin-native = native4bp', mf(ws, GP + r'\bin-native') == P['OLD_MF'] and not os.path.exists(os.path.join(ws, GP, 'bin-native4bp')))
parked = [d for d in os.listdir(os.path.join(ws, GP)) if d.startswith('bin-native6-parked-')]
check('rollback: native6 copy parked, not deleted', len(parked) == 1 and mf(ws, GP + '\\' + parked[0]) == P['SRC_MF'])
check('rollback: LATEST restored', sha(os.path.join(ws, r'build\agent16\pack\LATEST-bin.txt')) == P['LBIN_OLD']
      and sha(os.path.join(ws, r'build\agent16\pack\LATEST-pack.txt')) == P['LPACK_OLD'])
time.sleep(1.1)
rc, o = run(ws, '-Go'); check('re-apply after rollback exit 0', rc == 0 and 'RESULT: APPLY OK' in o, o)

ws, P = build(2)
open(os.path.join(ws, r'perf-notes\WINDOW-HOLD.txt'), 'w').write('hold\n')
rc, o = run(ws, '-Go'); check('WINDOW-HOLD -> exit 3, nothing written', rc == 3 and mf(ws, GP + r'\bin-native') == P['OLD_MF'], o)
os.remove(os.path.join(ws, r'perf-notes\WINDOW-HOLD.txt'))
lk = open(os.path.join(ws, GP, r'logs\gameplay.lock'), 'r+b')
import msvcrt
msvcrt.locking(lk.fileno(), msvcrt.LK_NBLCK, 1)
rc, o = run(ws, '-Go'); check('kit lock held -> exit 3', rc == 3 and 'lock held' in o, o)
msvcrt.locking(lk.fileno(), msvcrt.LK_UNLCK, 1); lk.close()
# corrupt the live copy -> pre-check fails, exit 2
open(os.path.join(ws, GP, r'bin-native\rexruntime.dll'), 'ab').write(b'x')
rc, o = run(ws, '-Go'); check('corrupt live bin-native -> exit 2', rc == 2 and 'PRE-CHECK FAIL' in o, o)

ws, P = build(3, bad_new=True)
rc, o = run(ws, '-Go'); check('LATEST write-verify fail -> exit 4', rc == 4 and 'auto-revert' in o, o)
check('auto-revert: bin-native = native4bp, no backup dir', mf(ws, GP + r'\bin-native') == P['OLD_MF'] and not os.path.exists(os.path.join(ws, GP, 'bin-native4bp')))
check('auto-revert: LATEST restored', sha(os.path.join(ws, r'build\agent16\pack\LATEST-bin.txt')) == P['LBIN_OLD'])
check('auto-revert: partial copy parked', any(d.startswith('bin-native-failed-') for d in os.listdir(os.path.join(ws, GP))))

ws, P = build(4)
rc, o = run(ws, '-Go', '-NoLatest'); check('-NoLatest apply exit 0', rc == 0, o)
check('-NoLatest: LATEST untouched', sha(os.path.join(ws, r'build\agent16\pack\LATEST-bin.txt')) == P['LBIN_OLD'])
time.sleep(1.1)
rc, o = run(ws, '-Rollback', '-Go', '-NoLatest'); check('-NoLatest rollback exit 0', rc == 0 and mf(ws, GP + r'\bin-native') == P['OLD_MF'], o)

nf = sum(1 for _, ok in res if not ok)
print('RESULT: %d/%d PASS' % (len(res) - nf, len(res)))
sys.exit(1 if nf else 0)
