#!/usr/bin/env python3
"""CP1b: insert a seq_cst fence after every guest sync/lwsync/eieio comment in the
ISOLATED copy of GEN.  Aborts (no writes) unless exactly EXPECT sites are found.

usage: fence_pass.py <gen_dir> [--dry-run]
"""
import re, sys, pathlib, hashlib

EXPECT = 77
PAT = re.compile(r'^\t// (sync|lwsync|eieio)\s*$')
FENCE = '\tstd::atomic_thread_fence(std::memory_order_seq_cst);'

def main():
    gen = pathlib.Path(sys.argv[1])
    dry = '--dry-run' in sys.argv
    if 'baseline' in str(gen).lower():
        sys.exit('refusing to touch baseline GEN')
    plan = {}
    counts = {}
    for f in sorted(gen.glob('*.cpp')):
        lines = f.read_bytes().decode('utf-8').split('\n')
        hits = []
        for i, l in enumerate(lines):
            m = PAT.match(l.rstrip('\r'))
            if m:
                nxt = lines[i + 1].rstrip('\r') if i + 1 < len(lines) else ''
                if nxt.strip() == FENCE.strip():
                    sys.exit(f'already patched: {f.name}:{i+1}')
                hits.append(i)
                counts[m.group(1)] = counts.get(m.group(1), 0) + 1
        if hits:
            plan[f] = (lines, hits)
    total = sum(len(h) for _, h in plan.values())
    print(f'sites={total} files={len(plan)} by_kind={counts}')
    if total != EXPECT:
        sys.exit(f'ABORT: expected {EXPECT} sites, found {total}')
    if dry:
        return
    out = []
    for f, (lines, hits) in plan.items():
        before = hashlib.sha256(f.read_bytes()).hexdigest()[:12]
        eol = '\r' if lines[hits[0]].endswith('\r') else ''
        for i in reversed(hits):
            lines.insert(i + 1, FENCE + eol)
        f.write_bytes('\n'.join(lines).encode('utf-8'))
        after = hashlib.sha256(f.read_bytes()).hexdigest()[:12]
        out.append(f'{f.name}\t{len(hits)}\t{before}\t{after}\t' +
                   ','.join(str(i + 1) for i in hits))
    log = pathlib.Path(__file__).with_name('fence_pass_changed.tsv')
    log.write_text('file\tsites\tsha_before\tsha_after\torig_lines\n' + '\n'.join(out) + '\n')
    print(f'patched {len(plan)} files; log {log}')

if __name__ == '__main__':
    main()
