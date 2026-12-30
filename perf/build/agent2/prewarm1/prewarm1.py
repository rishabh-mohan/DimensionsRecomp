#!/usr/bin/env python3
# prewarm1.py - M2 (build owner), build/agent2/prewarm1: candidate "prewarm1" = native6pack + prewarm-phase2.diff rev 2
# (0973BC76). The rated native6pack.py bin recipe (recompile.py + relink.py UNCHANGED on build/agent2/snap1-on objects,
# CTL first, fingerprint script, gates, stage-variant.py, verify-bins.py, pin re-check, watched-dir listing diff), with
# the source change applied to an OVERLAY copy instead of the repo. Launch through prewarm1.ps1 (Idle + affinity 0x3,
# env\devshell.ps1 -Jobs 1 -Quiet, PYTHONDONTWRITEBYTECODE=1).
#
#   prewarm1.ps1 plan            -> prewarm1\plan-<stamp>.txt   (pin checks, big files size-only; prints every command)
#   prewarm1.ps1 build [--no-ctl] [--jobs 1|2]
#                                -> prewarm1\work-<stamp>\ + build\agent2\prewarm1-bin\ (staged) +
#                                   build\agent2\prewarm1-seed\ (seed, NOT in the bin dir) + prewarm1\BUILT-<stamp>.txt
#
# build:
#  0 guards: HOLD file absent; no legodimensions.exe process; Idle + affinity within 0x3; jobs <= 2; every pin (full
#    sha256, incl. the diff 0973BC76 and the seed CA83F45E); out dirs absent; repo state recorded (HEAD, status
#    --porcelain, sha256 of the 5 files the diff modifies); watched-dir top-level listing recorded.
#  1 overlay work\ov\ (repo layout): a-files copied from snap1 (4 C++ files, = repo HEAD bytes) and the repo
#    (rexlego-installer/package_native.py), pre-image git blob ids checked against the diff's index lines;
#    git apply -v of the WHOLE diff with cwd = the overlay and GIT_CEILING_DIRECTORIES = the work dir (no repo is
#    found, plain-patch mode; the repo is never touched); all 7 post-image blob ids checked against the diff;
#    rexlego/src/main.cpp copied unchanged from snap1 (main.cpp includes "legodimensions_app.h" quoted, so it must sit
#    beside the patched header). Only the 4 C++ files are compiled; package_native.py / pso_seed_merge.py are not.
#  2 TUs (ninja -t deps of snap1-on: every object that includes a changed header or native_gpu_build_info.h):
#    main, device, pipeline_library, shader_archive, depth_resample, native_overlay_gpu. The other native6pack objects
#    (index, runtime_shader_cache, runtime_linked_shader_cache, shaders, runtime linked-bank.obj) are reused from
#    build/agent16/pack/binwork-20261126-085606/on, pinned. No prelink step (runtime cache unchanged).
#    rev b: two recompile.py calls per variant. Group a (device, pipeline_library, shader_archive: native6pack
#    recompiled them with the final2 macro-prefix-map) keeps exactly those flags. Group b (main, depth_resample,
#    native_overlay_gpu: native6pack linked the original snap1-on ninja objects, built with NO prefix map) adds
#    -fno-file-reproducible: any -fmacro-prefix-map implies -ffile-reproducible (target '\' separators in __FILE__ and
#    in the MS anonymous-namespace hash), which made run 20261126-152344's CTL differ in 41 bytes (2 __FILE__
#    literals, 2 ?A0x hashes). Trial compile flagtest-20261126-152959: map + -fno-file-reproducible == no map, and an
#    overlay copy with the ov->snap1 map + -fno-file-reproducible == no map (strings and ?A0x hash).
#  3 CTL (default; --no-ctl skips): fingerprint script (binwork on\fp.cmake, gen dir swapped) must give e5c874ca2b87a59d
#    with header+txt identical to binwork gen; the 6 snap1 TUs recompiled with the native6pack flags (include-first
#    binwork on\gen; group b + -fno-file-reproducible); include-set (-M) of each TU recorded; relink must equal
#    native6pack-bin exe+map except TimeDateStamp.
#  4 ON: fingerprint script with the gen dir and the 3 fingerprint-input headers (legodimensions_app.h,
#    pipeline_library.h, pipeline_recipes.h) swapped to the overlay; cmake == python recompute; fp != e5c874ca /
#    1616ce65 / a349d529. Recompile: main.cpp + pipeline_library.cpp from the overlay, the other 4 from snap1, with
#    --include-first <ov>\rexlego\src and <work>\on\gen, the native6pack final2 macro-prefix-map plus
#    -fmacro-prefix-map=<ov>/rexlego=<snap1>/rexlego (so __FILE__ names snap1 as before). Include-resolution gate (-M
#    runs of the exact ON commands): no snap1 copy of an overlay file is included, every overlay path used is an
#    overlay file, and the ON include set covers the CTL set (overlay -> snap1, gen -> gen); additions logged. Relink.
#  5 gates on the ON exe: new fp present, e5c874ca/1616ce65/a349d529 absent; diff needles present (absent from
#    native6pack); no agent2/prewarm1 or agent2/final2/b path bytes in exe/map; exe != native6pack; pe-check vs
#    native6pack (exports must be equal; an import difference passes only if it is names ADDED to DLLs native6pack
#    already imports from the CRT/STL/kernel32 allow list, nothing removed, no new DLL - listed in the MANIFEST note);
#    mapcheck --mode same vs native6pack map.
#  6 stage-variant.py --base build/agent16/pack/native6pack-bin --out build/agent2/prewarm1-bin (exe + map replaced);
#    verify-bins.py on prewarm1-bin, native6pack-bin, gameplay bin-native, gameplay bin-native4bp.
#  7 seed: build/agent16/prewarm/seed/native-pso-seed.bin -> build/agent2/prewarm1-seed/ (sha-checked) + SEED.txt.
#    The seed fp (e5c874ca2b87a59d) is foreign to the new build fp; PipelineRecipes::Read(allow_foreign_build) accepts
#    it by design (logs "seed <fp> != build fp <fp>"). M3's kit copies it into the run dir per run (D10).
#  8 end: repo HEAD/status/5 file hashes unchanged (nothing is ever written to the repo, so there is nothing to
#    revert; this proves it), watched-dir listing unchanged (except the 3 output names), pins unchanged; record.
#    rev c: the repo-state git calls run with --no-optional-locks / GIT_OPTIONAL_LOCKS=0 (read-only, no index
#    refresh); RB-N1: if the run stops early, the end checks still run (and are logged) in finally, before the
#    VERDICT FAIL line; they can never turn a FAIL into a PASS.
# HARD RULES: every write asserted under build/agent2/prewarm1, build/agent2/prewarm1-bin, build/agent2/prewarm1-seed;
# never writes bin-native / LATEST-* / the repo / snap1 / snap1-on / final2 / binwork / native6pack-bin; TMP/TEMP
# inside the work dir; Idle priority; jobs <= 2; HOLD file refuses a start (recompile/relink also honour it).
import argparse, ctypes, datetime, hashlib, json, os, re, shutil, subprocess, sys, time

W = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..'))
A2 = os.path.join(W, 'build', 'agent2')
PW = os.path.join(A2, 'prewarm1')
OUT_BIN = os.path.join(A2, 'prewarm1-bin')
OUT_SEED = os.path.join(A2, 'prewarm1-seed')
WRITE_ROOTS = [PW, OUT_BIN, OUT_SEED]
HOLD = os.path.join(W, 'perf-notes', 'WINDOW-HOLD.txt')
REPO = os.path.join(W, 'DimensionsRecomp')
SNAP = os.path.join(A2, 'snap1', 'DimensionsRecomp')
SNAPON = os.path.join(A2, 'snap1-on')
F2OV = os.path.join(A2, 'final2', 'b', 'DimensionsRecomp')
BW = os.path.join(W, 'build', 'agent16', 'pack', 'binwork-20261126-085606', 'on')
N6 = os.path.join(W, 'build', 'agent16', 'pack', 'native6pack-bin')
GP = os.path.join(W, 'build', 'agent3', 'gameplay')
CMAKE = r'C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
PY = sys.executable
IDLE = 0x00000040
NOWIN = 0x08000000
FP_N6 = 'e5c874ca2b87a59d'   # native6pack-bin (= bin-native since promote6); the seed's fp
FP_OLD = '1616ce65e973c583'  # nativefinal2
FP_N5 = 'a349d5292f67b127'   # native5pack
REPO_HEAD = 'e9262ea'
BIG = 50 << 20               # plan mode: files above this are size-checked only (no heavy I/O in plan)
P = lambda *a: os.path.join(W, *a)

PINS = [
    ('diff', r'build\agent16\prewarm\prewarm-phase2.diff', '0973BC76E21BD02B8AD57BFE8B5B38F44712FD1AA6D81C39AC2E591136EE918C', 47300),
    ('seed', r'build\agent16\prewarm\seed\native-pso-seed.bin', 'CA83F45E44F37BB60DE16AC9617655A7B7BC5773B81CE6044CC10922D7BA4800', 9839813),
    ('recompile', r'build\agent2\recompile.py', '855BCC79148E2DA87397E035A7E06DEFCB5B2AB6400131DFA34C5FC74B2BE1BB', None),
    ('relink', r'build\agent2\relink.py', 'F3C6EEAF332AB213D8208400A9240F1D173FC5A6417D041E34F0CA046879FB62', None),
    ('stage', r'build\agent2\stage-variant.py', 'D2BD1C6358FC19C1EBF160AA7EADF44F3FAE50EA64F5EC78320F463B77E40EB7', None),
    ('verifybins', r'build\agent2\session3\verify-bins.py', '80FF4C5F581C4B1BC02C8E98039CBA6A62BEB4CE5F0E267885F9DA7F17C9B95E', None),
    ('pecheck', r'build\agent2\final\pe-check.py', 'F4368C32076AAA3EF4BD087E82A3FCA623F8D4FDCA363E2713825A52CD813E27', None),
    ('mapcheck', r'build\agent2\s4b\mapcheck-s4c.py', 'F8CB7B495F74D97848125B57C731953206A1766C5B576958625570F44F8EECDE', None),
    ('mapcmp', r'build\agent9\mapcmp.py', '5BDDAE2104A113E5FD7AB5F5A493C54DDA058A3CEA5ABFEDBA61B1975C964C6D', None),
    ('ccdb', r'build\agent2\snap1-on\compile_commands.json', 'A814629513BF60283CFE8E33B7F967FD595C3603D623300190B0EC71CF0469EF', None),
    ('ninja', r'build\agent2\snap1-on\build.ninja', '5AB81775F2E4827ED1203F5CCE405698FCE17B32D0C3086CE0BE2981A887A812', None),
    ('cmake', CMAKE, 'FC43B67BA03E1EDB63B2937D6311808A094B31B815435B39547AEF01CEFE8FB1', None),
    ('buildinfoin', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\build_info.h.in', '36F069DF6C109A6CE1632D83566B1B979D75D8C70047C6F04270E96137036960', None),
    # binwork (native6pack bin work dir, read-only)
    ('bwfp', r'build\agent16\pack\binwork-20261126-085606\on\fp.cmake', 'EF8CAEA15161468BCF2B82B05F2062F0E3F5EEB05A697137EF644FE79DD34D49', None),
    ('bwgenh', r'build\agent16\pack\binwork-20261126-085606\on\gen\native_gpu_build_info.h', '58A1E80C1A6F007252FEF792BA6CAC52FAFCD1DA8439676FA6F23170BB24CD26', None),
    ('bwgentxt', r'build\agent16\pack\binwork-20261126-085606\on\gen\native-gpu-build.txt', '1A84D307C35314B17DFC2D8A8369DE8A25A61A42536E47ADEB63C1A3B7D993B6', None),
    ('bwcache', r'build\agent16\pack\binwork-20261126-085606\inputs\runtime-cache.cpp', '34D176021FDB6C0BDE743B03878E78D1A66E982ACD5083B4B6D5571E010DAC05', None),
    ('bwindex', r'build\agent16\pack\binwork-20261126-085606\inputs\lego-microcode-index.cpp', '98F84AFB15D87E6BDC3A3AA23F54F2294B883879188874C79B25EDB796E32290', None),
    ('bwrlc', r'build\agent16\pack\binwork-20261126-085606\on\runtime-linked-dxil-cache.cpp', '20E0C31D1473DF5744AC351CED724B556FBF44D54D3A00B956991B674D486A3E', None),
    ('obj_index', r'build\agent16\pack\binwork-20261126-085606\on\exe-obj\lego-microcode-index.cpp.obj', '77476816AC5F3E5728552767C80F9F18F89D19EDE23A05A06594C8F884CBFC00', None),
    ('obj_rsc', r'build\agent16\pack\binwork-20261126-085606\on\exe-obj\runtime_shader_cache.cpp.obj', 'A815F919A098C1989A2E7C7AB69AF18D41E4C31E9D7BBDBE40F13B6AD758E043', None),
    ('obj_rlsc', r'build\agent16\pack\binwork-20261126-085606\on\exe-obj\runtime_linked_shader_cache.cpp.obj', 'B63A86AE2045A9F37F6A422FBFBC85B4284488BBFF1FCECC7117008D331301B2', None),
    ('obj_shaders', r'build\agent16\pack\binwork-20261126-085606\on\exe-obj\shaders.cpp.obj', 'D15DD6295AE02F031F8ED7FA6277F12B81F04D11AA519E0A2B52A73B5F976DE6', None),
    ('obj_bank', r'build\agent16\pack\binwork-20261126-085606\on\runtime-linked-bank\linked-bank.obj', '23CB0DDB4290E1961730283B6C1AFA19346761A3B97B959B1B00E92F75D8162A', None),
    # native6pack-bin (base of the stage, CTL reference)
    ('n6exe', r'build\agent16\pack\native6pack-bin\legodimensions.exe', 'F5816ABE79CAD93673D256615D4CA544F01BD6529A0FF652397D6789513FCA0A', 316893696),
    ('n6map', r'build\agent16\pack\native6pack-bin\legodimensions.map', '21ACBA162501DE3B54241D82A9D48F96C618A87692669ECC6DCBFD7A7CD816BC', 43745602),
    ('n6manifest', r'build\agent16\pack\native6pack-bin\MANIFEST.txt', '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6', None),
    ('gpnative', r'build\agent3\gameplay\bin-native\MANIFEST.txt', '6D841C1E7D03B8A40B595E6ABDBBA02ACA4F478587623F6CC530FFA5E5BFD9A6', None),
    ('gpnative4bp', r'build\agent3\gameplay\bin-native4bp\MANIFEST.txt', 'C518152026695279993085A8497E7B14D318C1DFF54B57F2767670B90A7AA690', None),
    # sources (snap1 = repo HEAD bytes for these files)
    ('s_main', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\main.cpp', 'C4513A7743F07EAB22B06F8B145C13B99C35AAA7E23D5B692A7AAFC2C81D0729', None),
    ('s_app', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\legodimensions_app.h', 'F2E868DE7F51411E27DAB2B9921E0F1165401E094877AEC68B750107B36F6E6F', None),
    ('s_plh', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\pipeline_library.h', '2509DF654DE2F51C28544BC9880A1DA70682693DF7BE33C649A0A627771D02CE', None),
    ('s_prh', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\pipeline_recipes.h', '3CC8D8BB5E8DA73FE3FD6BE6AE078FEDB63B6516744BB6F4244516F554D7DBDC', None),
    ('s_plc', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\pipeline_library.cpp', 'EACB098E313E13ADEE777EEED920EFA9A0522A6B975AE3B7790F1D74F569F661', None),
    ('s_device', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\device.cpp', '3D01E63142DBFB5083147CA8636243ECB98B6C9552AF03533BBAE592DFFB8E0A', None),
    ('s_archive', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\shader_archive.cpp', '1C5B1767B8F6871D7E11DAAE59733E0CE8FA86362E95BECF7E03BC3EB67092EC', None),
    ('s_depth', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\depth_resample.cpp', '7C6E71C72A570A85A262FA340891BCD8EE3BD9B17F245A3683DACB8D5AD21938', None),
    ('s_overlay', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native\native_overlay_gpu.cpp', '52901A3089C4CA0C438BA479142672B2B5729348CA48F57E6BED428825E5B27B', None),
    ('r_pkg', r'DimensionsRecomp\rexlego-installer\package_native.py', 'FE1FB636F29651DCAE6197477F51AA099EE6F29C04426CCE74963BA9A1B2BA46', None),
]
# diff files: (repo-relative path, a-file pin or None for new, pre blob, post blob) - from the diff's index lines
DIFF_FILES = [
    ('rexlego/src/gpu_native/pipeline_recipes.h', 's_prh', '716146b', 'd2a3aa2'),
    ('rexlego/src/gpu_native/pipeline_library.h', 's_plh', '918e702', '9177841'),
    ('rexlego/src/gpu_native/pipeline_library.cpp', 's_plc', '236114d', '2b735a2'),
    ('rexlego/src/legodimensions_app.h', 's_app', '19fecb2', 'fd1a3ea'),
    ('rexlego-installer/package_native.py', 'r_pkg', '4bd7692', 'e5dcaf9'),
    ('tools/gpu-aot/pso_seed_merge.py', None, '0000000', '5ed6b19'),
    ('tools/gpu-aot/test_pso_seed_merge.py', None, '0000000', '089767b'),
]
REPO_FILES = [f for f, a, _, _ in DIFF_FILES if a]  # the 5 files the diff modifies (repo state check)
# overlay files that shadow snap1 in the compile (repo-relative)
OVL = ['rexlego/src/main.cpp', 'rexlego/src/legodimensions_app.h', 'rexlego/src/gpu_native/pipeline_library.h',
       'rexlego/src/gpu_native/pipeline_recipes.h', 'rexlego/src/gpu_native/pipeline_library.cpp']
FP_SWAP = ['rexlego/src/legodimensions_app.h', 'rexlego/src/gpu_native/pipeline_library.h',
           'rexlego/src/gpu_native/pipeline_recipes.h']
# (TU basename, snap1 source rel to SNAP, ON source from overlay?, relink replace key, group b = -fno-file-reproducible?)
TUS = [
    ('main.cpp', 'rexlego/src/main.cpp', True, 'CMakeFiles/legodimensions.dir/src/main.cpp.obj', True),
    ('device.cpp', 'rexlego/src/gpu_native/device.cpp', False, 'CMakeFiles/legodimensions.dir/src/gpu_native/device.cpp.obj',
     False),
    ('pipeline_library.cpp', 'rexlego/src/gpu_native/pipeline_library.cpp', True,
     'CMakeFiles/legodimensions.dir/src/gpu_native/pipeline_library.cpp.obj', False),
    ('shader_archive.cpp', 'rexlego/src/gpu_native/shader_archive.cpp', False,
     'CMakeFiles/legodimensions.dir/src/gpu_native/shader_archive.cpp.obj', False),
    ('depth_resample.cpp', 'rexlego/src/gpu_native/depth_resample.cpp', False,
     'CMakeFiles/legodimensions.dir/src/gpu_native/depth_resample.cpp.obj', True),
    ('native_overlay_gpu.cpp', 'rexlego/src/gpu_native/native_overlay_gpu.cpp', False,
     'CMakeFiles/legodimensions.dir/src/gpu_native/native_overlay_gpu.cpp.obj', True),
]
NFR = '-fno-file-reproducible'
GROUPS = [('a', [t for t in TUS if not t[4]], []), ('b', [t for t in TUS if t[4]], ['--flag=' + NFR])]
TUO = [t for _, g, _ in GROUPS for t in g]  # command order: group a, then group b
REUSED = [  # (pin, relink replace key)
    ('obj_index', 'CMakeFiles/legodimensions.dir/out/native-gpu/lego-microcode-index.cpp.obj'),
    ('obj_rsc', 'CMakeFiles/legodimensions.dir/src/gpu_native/runtime_shader_cache.cpp.obj'),
    ('obj_rlsc', 'CMakeFiles/legodimensions.dir/src/gpu_native/runtime_linked_shader_cache.cpp.obj'),
    ('obj_shaders', 'CMakeFiles/legodimensions.dir/src/gpu_native/shaders.cpp.obj'),
    ('obj_bank', 'generated/gpu_native/runtime-linked-bank/linked-bank.obj'),
]
NEEDLES = [b'LEGO_NATIVE_PSO_SEED_THREADS', b'pipeline cache flush skipped', b'seed pipelines compiled=']
IMPORT_ALLOW = re.compile(r'(?i)^(msvcp140[_0-9a-z]*|vcruntime140[_0-9a-z]*|ucrtbase|api-ms-win-crt-[a-z0-9-]+|'
                          r'kernel32|api-ms-win-core-[a-z0-9-]+)\.dll$')
WATCH = [
    r'DimensionsRecomp', r'DimensionsRecomp\rexlego\src', r'DimensionsRecomp\rexlego\src\gpu_native',
    r'DimensionsRecomp\rexlego-installer', r'DimensionsRecomp\tools\gpu-aot',
    r'build\agent2\snap1\DimensionsRecomp\rexlego\src', r'build\agent2\snap1\DimensionsRecomp\rexlego\src\gpu_native',
    r'build\agent2\snap1-on', r'build\agent2\snap1-on\CMakeFiles\legodimensions.dir\src',
    r'build\agent2\snap1-on\CMakeFiles\legodimensions.dir\src\gpu_native', r'build\agent2\final2\b\nat',
    r'build\agent16\pack\binwork-20261126-085606\on', r'build\agent16\pack\binwork-20261126-085606\on\gen',
    r'build\agent16\pack\binwork-20261126-085606\on\exe-obj', r'build\agent16\pack\native6pack-bin',
    r'build\agent16\prewarm\seed',
    r'build\agent3\gameplay\bin-native', r'build\agent3\gameplay\bin-native4bp', r'build\agent2',
]  # dirs other agents write into (build\agent3\gameplay, build\agent16\prewarm, its stage) are left out on purpose
WATCH_IGNORE = [r'build\agent2\prewarm1|', r'build\agent2\prewarm1-bin|', r'build\agent2\prewarm1-seed|']


def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest().upper()


def blob(p):
    d = open(p, 'rb').read()
    return hashlib.sha1(b'blob %d\0' % len(d) + d).hexdigest()


def fwd(p):
    return os.path.abspath(p).replace('\\', '/')


def rel(p):
    try:
        return os.path.relpath(os.path.abspath(p), W)
    except ValueError:
        return p


def wr(p):
    full = os.path.abspath(p)
    nc = os.path.normcase(full)
    if not any(nc == os.path.normcase(r) or nc.startswith(os.path.normcase(r) + os.sep) for r in WRITE_ROOTS):
        raise SystemExit('refusing to write outside build\\agent2\\prewarm1{,-bin,-seed}: %s' % full)
    return full


def pin(k):
    for kk, r, _, _ in PINS:
        if kk == k:
            return r if os.path.isabs(r) else P(r)
    raise KeyError(k)


class Log:
    def __init__(self):
        self.path, self.buf = None, []

    def __call__(self, s=''):
        line = '[%s] %s' % (time.strftime('%H:%M:%S'), s)
        print(line, flush=True)
        if self.path:
            with open(self.path, 'a', encoding='utf-8') as f:
                f.write(line + '\n')
        else:
            self.buf.append(line)

    def open(self, path):
        self.path = wr(path)
        with open(self.path, 'a', encoding='utf-8') as f:
            f.write(''.join(x + '\n' for x in self.buf))
        self.buf = []


log = Log()


def self_limit():
    from ctypes import wintypes
    k = ctypes.windll.kernel32
    k.GetCurrentProcess.restype = wintypes.HANDLE
    k.SetPriorityClass.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k.GetPriorityClass.argtypes = [wintypes.HANDLE]
    k.GetPriorityClass.restype = wintypes.DWORD
    k.SetProcessAffinityMask.argtypes = [wintypes.HANDLE, ctypes.c_size_t]
    k.GetProcessAffinityMask.argtypes = [wintypes.HANDLE, ctypes.POINTER(ctypes.c_size_t),
                                         ctypes.POINTER(ctypes.c_size_t)]
    h = k.GetCurrentProcess()
    k.SetPriorityClass(h, IDLE)
    k.SetProcessAffinityMask(h, ctypes.c_size_t(0x3))
    pm, sm = ctypes.c_size_t(), ctypes.c_size_t()
    k.GetProcessAffinityMask(h, ctypes.byref(pm), ctypes.byref(sm))
    return k.GetPriorityClass(h), pm.value


def check_pins(full=True):
    bad = 0
    for k, r, want, size in PINS:
        p = pin(k)
        if not os.path.isfile(p):
            log('PIN  %-12s MISSING %s' % (k, r))
            bad += 1
            continue
        sz = os.path.getsize(p)
        if size is not None and sz != size:
            log('PIN  %-12s FAIL size %d != %d %s' % (k, sz, size, r))
            bad += 1
            continue
        if not full and sz > BIG:
            log('PIN  %-12s size %d (sha256 deferred to build) %s' % (k, sz, r))
            continue
        got = sha(p)
        ok = got == want
        bad += not ok
        log('PIN  %-12s %s %s %s' % (k, 'ok  ' if ok else 'FAIL', got, r))
    return bad


def listing(dirs):
    out = []
    for d in dirs:
        p = P(d)
        if not os.path.isdir(p):
            out.append('%s|MISSING' % d)
            continue
        for fn in sorted(os.listdir(p)):
            fp = os.path.join(p, fn)
            st = os.stat(fp)
            out.append('%s\\%s|%s|%d' % (d, fn, '<dir>' if os.path.isdir(fp) else st.st_size, st.st_mtime_ns))
    return [x for x in out if not any(x.startswith(i) for i in WATCH_IGNORE)]


def game_running():
    r = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq legodimensions.exe', '/NH', '/FO', 'CSV'],
                       capture_output=True, text=True, creationflags=NOWIN)
    return 'legodimensions.exe' in r.stdout.lower()


def git(*args):
    # rev c: read-only git; --no-optional-locks + GIT_OPTIONAL_LOCKS=0 stop `git status` refreshing the index
    # (index.lock create/rename bumped the DimensionsRecomp\.git mtime: run 20261126-153753's side-effects FAIL)
    r = subprocess.run(['git', '--no-optional-locks', '-c', 'core.autocrlf=false', '-C', REPO] + list(args),
                       capture_output=True, text=True, creationflags=NOWIN,
                       env=dict(os.environ, GIT_OPTIONAL_LOCKS='0'))
    return r.returncode, r.stdout.strip()


def repo_state():
    rc1, head = git('rev-parse', 'HEAD')
    rc2, st = git('status', '--porcelain')
    files = {f: sha(os.path.join(REPO, f.replace('/', os.sep))) for f in REPO_FILES}
    return {'head': head if rc1 == 0 else 'ERR', 'status': st if rc2 == 0 else 'ERR', 'files': files}


def run(name, cmd, cwd, logdir, env=None, timeout=1800, dry=False):
    shown = ' '.join('"%s"' % c if ' ' in c else c for c in cmd)
    log('RUN  %s : %s   (cwd %s)' % (name, shown, rel(cwd)))
    if dry:
        return 0, ''
    t0 = time.time()
    e = dict(os.environ)
    e['PYTHONDONTWRITEBYTECODE'] = '1'
    if env:
        e.update(env)
    so = wr(os.path.join(logdir, name + '.stdout.txt'))
    with open(so, 'wb') as f:
        p = subprocess.Popen(cmd, cwd=cwd, stdout=f, stderr=subprocess.STDOUT, env=e, creationflags=IDLE | NOWIN)
        try:
            p.wait(timeout)
        except subprocess.TimeoutExpired:
            subprocess.run('taskkill /T /F /PID %d' % p.pid, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            p.wait()
            log('FAIL %s timed out after %d s (process tree killed)' % (name, timeout))
    txt = open(so, 'r', encoding='utf-8', errors='replace').read()
    log('DONE %s exit=%d wall_s=%.1f' % (name, p.returncode, time.time() - t0))
    return p.returncode, txt


# ------------------------------------------------------------------------------------------------- pieces
def derive_ccdb(out_path):
    db = json.load(open(pin('ccdb'), encoding='utf-8'))
    keep = []
    for tu, src, _, _, _ in TUS:
        full = os.path.join(SNAP, src.replace('/', os.sep)).lower()
        hits = [e for e in db if 'legodimensions.dir' in e['output'] and e['file'].lower() == full]
        if len(hits) != 1:
            raise RuntimeError('ccdb: %s has %d legodimensions entries' % (tu, len(hits)))
        keep.append(hits[0])
    with open(wr(out_path), 'w', encoding='utf-8', newline='\n') as f:
        json.dump(keep, f, indent=1)


def fp_script(dst, gen_dir, swaps):
    t = open(pin('bwfp'), encoding='utf-8').read()
    old_gen = fwd(os.path.join(BW, 'gen'))
    if t.count(old_gen) != 2:
        raise RuntimeError('binwork fp.cmake: gen path occurs %d times (need 2)' % t.count(old_gen))
    t = t.replace(old_gen, fwd(gen_dir))
    for old, new in swaps:
        k = t.count(old + ';') + t.count(old + '"')
        if k != 1:
            raise RuntimeError('fp.cmake: %s occurs %d times as a list item' % (old, k))
        t = t.replace(old + ';', new + ';').replace(old + '"', new + '"')
    with open(wr(dst), 'w', encoding='utf-8', newline='') as f:
        f.write(t)


def fp_python(script):
    items = re.match(r'set\(LEGO_NATIVE_GPU_FINGERPRINT_INPUTS "([^"]*)"\)', open(script, encoding='utf-8').read())
    lst = items.group(1).split(';')
    mat = ''.join(sha(p).lower() for p in lst)
    return hashlib.sha256(mat.encode()).hexdigest()[:16], len(lst)


def parse_cmds(path):
    out = []
    for blk in open(path, encoding='utf-8').read().split('\n\n'):
        m1, m2 = re.search(r'^cwd: (.*)$', blk, re.M), re.search(r'^cmd: (.*)$', blk, re.M)
        if m1 and m2:
            out.append((m1.group(1), m2.group(1)))
    return out


def all_cmds(x):
    """rev b: the recompile commands of group a then group b (same order as TUO)."""
    return sum([parse_cmds(os.path.join(x['logs_' + g], 'recompile-commands.txt')) for g, _, _ in GROUPS], [])


def deps_cmd(cmd, dfile):
    t = cmd.split(' ')
    io, ic = t.index('-o'), t.index('-c')
    if t.count('-o') != 1 or t.count('-c') != 1:
        raise RuntimeError('deps: need one -o and one -c')
    t = [x for k, x in enumerate(t) if k not in (io, io + 1, ic)]
    return t + ['-M', '-MF', dfile]


def parse_deps(dfile):
    s = open(dfile, encoding='utf-8', errors='replace').read().replace('\\\r\n', ' ').replace('\\\n', ' ')
    toks = [x.replace('\\ ', ' ') for x in re.split(r'(?<!\\)\s+', s) if x]
    k = next(i for i, x in enumerate(toks) if x.endswith(':') and not re.match(r'^[A-Za-z]:$', x))
    return {os.path.normcase(os.path.normpath(x)) for x in toks[k + 1:]}


def norm_dep(p, ov_root, gen_dirs):
    """Maps an include path to a comparable key: overlay -> snap1, any gen dir -> <GEN>."""
    for g in gen_dirs:
        gn = os.path.normcase(os.path.normpath(g))
        if p.startswith(gn + os.sep):
            return '<GEN>' + p[len(gn):]
    on = os.path.normcase(os.path.normpath(ov_root))
    if p.startswith(on + os.sep):
        return os.path.normcase(os.path.normpath(SNAP)) + p[len(on):]
    return p


def pe_imports(path):
    import importlib.util
    spec = importlib.util.spec_from_file_location('pecheck_mod', pin('pecheck'))
    m = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(m)
    pe = m.PE(path)
    return pe


def git_apply_cmd():
    return ['git', '-c', 'core.autocrlf=false', 'apply', '-v', '--whitespace=nowarn', pin('diff')]


def build_overlay(ov, wk, gate):
    """a-files (pre-image blob checked) -> git apply of the whole diff (no repo: GIT_CEILING_DIRECTORIES = wk) ->
    post-image blob ids -> unchanged main.cpp beside the patched legodimensions_app.h."""
    for f, a_pin, pre, _ in DIFF_FILES:
        if a_pin:
            dst = wr(os.path.join(ov, f.replace('/', os.sep)))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copyfile(pin(a_pin), dst)
            if blob(dst)[:7] != pre:
                raise RuntimeError('overlay a-file %s blob mismatch' % f)
    rc, txt = run('git-apply', git_apply_cmd(), ov, wk, env={'GIT_CEILING_DIRECTORIES': wk}, timeout=300)
    for l in txt.splitlines():
        log('     ' + l)
    if rc:
        raise RuntimeError('git apply failed (exit %d)' % rc)
    post = []
    for f, _, _, pb in DIFF_FILES:
        p = os.path.join(ov, f.replace('/', os.sep))
        post.append((f, os.path.isfile(p) and blob(p)[:7] == pb, sha(p) if os.path.isfile(p) else '-'))
    for f, ok, h in post:
        log('     post %s %s sha256 %s' % ('ok  ' if ok else 'FAIL', f, h))
    if not gate('overlay: all %d post-image blob ids = diff index lines' % len(post), all(ok for _, ok, _ in post)):
        raise RuntimeError('overlay post-image mismatch')
    ovsrc = os.path.join(ov, 'rexlego', 'src')
    dst = wr(os.path.join(ovsrc, 'main.cpp'))
    shutil.copyfile(pin('s_main'), dst)
    if not gate('overlay main.cpp = snap1 main.cpp (unchanged copy)', sha(dst) == sha(pin('s_main'))):
        raise RuntimeError('overlay main.cpp differs')
    have = sorted(os.path.relpath(os.path.join(dp, fn), ov).replace('\\', '/')
                  for dp, _, fns in os.walk(ovsrc) for fn in fns)
    if not gate('overlay rexlego/src holds exactly the 5 overlay files', have == sorted(OVL)):
        raise RuntimeError('overlay rexlego/src: %s' % have)


def write_inputs(x, ov, ctl):
    """fp.cmake (gen swapped; ON also the 3 fp-input headers -> overlay), recompile list, relink replace file."""
    swaps = [] if ctl else [(fwd(os.path.join(SNAP, f.replace('/', os.sep))),
                             fwd(os.path.join(ov, f.replace('/', os.sep)))) for f in FP_SWAP]
    fp_script(x['fp'], x['gen'], swaps)
    for g, tus, _ in GROUPS:
        with open(wr(x['lst_' + g]), 'w', encoding='utf-8', newline='\n') as f:
            for tu, src, from_ov, _, _ in tus:
                s = os.path.join(SNAP, src.replace('/', os.sep))
                n = os.path.join(ov, src.replace('/', os.sep)) if (from_ov and not ctl) else s
                f.write('%s\t%s\t%s\n' % (s, n, os.path.join(x['obj'], tu + '.obj')))
    with open(wr(x['rep']), 'w', encoding='utf-8', newline='\n') as f:
        for tu, _, _, key, _ in TUS:
            f.write('%s=%s\n' % (key, os.path.join(x['obj'], tu + '.obj')))
        for k_, key in REUSED:
            f.write('%s=%s\n' % (key, pin(k_)))


# ------------------------------------------------------------------------------------------------- build
def do_build(a, stamp, plan_only):
    t_all = time.time()
    wk = os.path.join(PW, 'work-' + stamp)
    ov = os.path.join(wk, 'ov')
    ovsrc = os.path.join(ov, 'rexlego', 'src')
    gates = []

    def gate(name, ok):
        gates.append((name, bool(ok)))
        log('%s %s' % ('PASS' if ok else 'FAIL', name))
        return ok

    fails = []
    if game_running():
        fails.append('a legodimensions.exe process is running')
    for d in (OUT_BIN, OUT_SEED):
        if os.path.exists(d):
            fails.append('%s exists' % rel(d))
    if plan_only:
        bad = check_pins(full=False)
    else:
        os.makedirs(wr(wk))
        log.open(os.path.join(wk, 'build-log.txt'))
        bad = check_pins(full=True)
    if bad:
        fails.append('%d pin(s) bad' % bad)
    rs0 = repo_state()
    log('repo: HEAD %s; status %s; %s' % (rs0['head'], rs0['status'].replace('\n', ' | ') or 'clean',
                                          '; '.join('%s %s' % (f, h[:8]) for f, h in rs0['files'].items())))
    if not rs0['head'].startswith(REPO_HEAD):
        fails.append('repo HEAD %s is not %s' % (rs0['head'], REPO_HEAD))
    for f, a_pin, pre, _ in DIFF_FILES:
        if a_pin and blob(pin(a_pin))[:7] != pre:
            fails.append('a-file %s blob %s != diff pre-image %s' % (f, blob(pin(a_pin))[:7], pre))
        if a_pin and f in REPO_FILES and blob(os.path.join(REPO, f.replace('/', os.sep)))[:7] != pre:
            fails.append('repo %s blob differs from the diff pre-image %s' % (f, pre))
    clang = shutil.which('clang++')
    log('clang++ on PATH: %s; git: %s' % (clang, shutil.which('git')))
    if not clang:
        log('INFO clang++ not on PATH (the ccdb commands use the absolute toolchain path; launch via prewarm1.ps1)')
    if fails:
        for f in fails:
            log('FAIL %s' % f)
        if not plan_only:
            log('VERDICT FAIL (guards)')
            return 1
    before = listing(WATCH)
    log('watched dirs: %d top-level entries recorded over %d dirs' % (len(before), len(WATCH)))
    ended = []

    def end_checks():  # 8. end checks; run once (success path, or in finally after an early stop: RB-N1)
        ended.append(1)
        rs1 = repo_state()
        gate('repo unchanged (HEAD, status --porcelain, 5 diff-target files)', rs1 == rs0)
        after = listing(WATCH)
        diff = sorted(set(before) ^ set(after))
        with open(wr(os.path.join(wk, 'side-effects.txt')), 'w', encoding='utf-8') as f:
            f.write('\n'.join(('< ' if y in before else '> ') + y for y in diff) + '\n' if diff else
                    'none: the top level of all %d watched dirs is unchanged\n' % len(WATCH))
        gate('side effects: top level of all %d watched dirs unchanged (prewarm1, -bin, -seed ignored)' % len(WATCH),
             not diff)
        bad_after = check_pins(full=True)
        gate('pins unchanged at the end (%d bad)' % bad_after, not bad_after)

    failed = []
    steps = {}
    for v in (['ctl', 'on'] if a.ctl else ['on']):
        o = os.path.join(wk, v)
        steps[v] = dict(o=o, gen=os.path.join(o, 'gen'), fp=os.path.join(o, 'fp.cmake'), obj=os.path.join(o, 'obj'),
                        lst_a=os.path.join(o, 'list-a.tsv'), lst_b=os.path.join(o, 'list-b.tsv'),
                        rep=os.path.join(o, 'replace.txt'), link=os.path.join(o, 'link'), logs=os.path.join(o, 'logs'),
                        logs_a=os.path.join(o, 'logs', 'a'), logs_b=os.path.join(o, 'logs', 'b'),
                        deps=os.path.join(o, 'deps'), tmp=os.path.join(o, 'tmp'))
    ccdb = os.path.join(wk, 'ccdb.json')
    f2map = '--flag=-fmacro-prefix-map=%s=%s' % (fwd(os.path.join(F2OV, 'rexlego')), fwd(os.path.join(SNAP, 'rexlego')))
    ovmap = '--flag=-fmacro-prefix-map=%s=%s' % (fwd(os.path.join(ov, 'rexlego')), fwd(os.path.join(SNAP, 'rexlego')))
    otmp = (os.environ.get('TMP'), os.environ.get('TEMP'))
    deps_sets = {}
    try:
        # 1. overlay
        log('=== overlay %s' % rel(ov))
        if plan_only:
            run('git-apply', git_apply_cmd(), wk, None, dry=True)
        else:
            build_overlay(ov, wk, gate)
        # 2. ccdb
        if not plan_only:
            derive_ccdb(ccdb)
            log('ccdb: %d entries -> %s' % (len(TUS), rel(ccdb)))
        for v, x in steps.items():
            ctl = v == 'ctl'
            log('=== %s' % v.upper())
            if not plan_only:
                for k in ('o', 'gen', 'obj', 'link', 'logs', 'logs_a', 'logs_b', 'deps', 'tmp'):
                    os.makedirs(wr(x[k]), exist_ok=True)
                os.environ['TMP'] = os.environ['TEMP'] = x['tmp']
                write_inputs(x, ov, ctl)
            inc = [os.path.join(BW, 'gen')] if ctl else [ovsrc, x['gen']]
            cmds = [('fingerprint', [CMAKE, '-P', x['fp']], x['o'])]
            for g, _, gflags in GROUPS:  # rev b: group a = native6pack flags, group b = + -fno-file-reproducible
                cmds.append(('recompile-' + g, [PY, pin('recompile'), '--ccdb', ccdb, '--list', x['lst_' + g], '--jobs',
                                                str(a.jobs), '--priority', 'idle', '--fwd-src', f2map]
                             + ([] if ctl else [ovmap]) + gflags + sum([['--include-first', d] for d in inc], [])
                             + ['--log-dir', x['logs_' + g]], SNAPON))
            cmds += [
                ('deps', None, SNAPON),
                ('relink', [PY, pin('relink'), '--ninja', pin('ninja'), '--target', 'legodimensions.exe', '--out-dir',
                            x['link'], '--priority', 'idle', '--link-flag', '-Xlinker /threads:2', '--replace-file',
                            x['rep']] + (['--compare', pin('n6exe'), '--compare-map', pin('n6map')] if ctl else []),
                 SNAPON),
            ]
            for name, cmd, cwd in cmds:
                if name == 'deps':
                    log('RUN  %s-deps : the %d recompile commands with -c/-o replaced by -M -MF %s\\<tu>.d' % (
                        v, len(TUS), rel(x['deps'])))
                    if plan_only:
                        continue
                    sets = {}
                    for (cwd_, c), (tu, _, _, _, _) in zip(all_cmds(x), TUO):
                        if not re.search(r'[/\\]%s\.obj$' % re.escape(tu), c.split(' -o ')[1].split(' ')[0]):
                            raise RuntimeError('deps: command order differs from the TU list at %s' % tu)
                        dfile = os.path.join(x['deps'], tu + '.d')
                        rc, _ = run('%s-deps-%s' % (v, tu), deps_cmd(c, wr(dfile)), cwd_, x['logs'], timeout=900)
                        if rc or not os.path.isfile(dfile):
                            raise RuntimeError('%s deps %s failed (exit %d)' % (v, tu, rc))
                        sets[tu] = parse_deps(dfile)
                    deps_sets[v] = sets
                    if not ctl:
                        deps_gates(gate, deps_sets, ov, x['gen'])
                    continue
                if plan_only:
                    run(v + '-' + name, cmd, cwd, None, dry=True)
                    continue
                rc, txt = run(v + '-' + name, cmd, cwd, x['logs'], timeout=3600)
                tail = [l for l in txt.splitlines() if re.match(r'(PASS|FAIL|DIFF|wall|link exit|replace input)', l)]
                for l in tail[-16:]:
                    log('     ' + l)
                if rc:
                    raise RuntimeError('%s %s failed (exit %d)' % (v, name, rc))
                if name == 'fingerprint':
                    fp_txt = open(os.path.join(x['gen'], 'native-gpu-build.txt'), encoding='utf-8').read().split()[-1]
                    fpp, nin = fp_python(x['fp'])
                    log('fingerprint %s %s (python cross-check %s over %d inputs)' % (v, fp_txt, fpp, nin))
                    gate('%s fingerprint cmake == python recompute' % v, fp_txt == fpp)
                    if ctl:
                        ok = (fp_txt == FP_N6 and sha(os.path.join(x['gen'], 'native_gpu_build_info.h')) ==
                              sha(pin('bwgenh')) and sha(os.path.join(x['gen'], 'native-gpu-build.txt')) ==
                              sha(pin('bwgentxt')))
                        if not gate('CTL fingerprint = %s, header+txt identical to binwork gen' % FP_N6, ok):
                            raise RuntimeError('CTL fingerprint differs')
                    else:
                        x['fp_new'] = fp_txt
                        for o_, n_ in ((FP_N6, 'native6pack'), (FP_OLD, 'nativefinal2'), (FP_N5, 'native5pack')):
                            gate('ON fingerprint %s != %s %s' % (fp_txt, n_, o_), fp_txt != o_)
                if name == 'recompile-' + GROUPS[-1][0]:  # gates over both groups' commands
                    cl = all_cmds(x)
                    want = ['-I' + fwd(d) for d in inc]
                    okinc = len(cl) == len(TUS) and all(c.split(' ')[1:1 + len(want)] == want for _, c in cl)
                    gate('%s include-first %s right after the compiler in all %d commands' % (
                        v, ' '.join(rel(d) for d in inc), len(cl)), okinc)
                    okmap = all(f2map[7:] in c and (ctl or ovmap[7:] in c) for _, c in cl)
                    gate('%s macro-prefix-map flag(s) in all commands' % v, okmap)
                    oknfr = len(cl) == len(TUO) and all((c.split(' ').count(NFR) == 1) == t[4] and
                                                        (NFR in c.split(' ')) == t[4] for (_, c), t in zip(cl, TUO))
                    gate('%s %s exactly in the group b commands (%s), absent from group a (%s)' % (
                        v, NFR, ', '.join(t[0] for t in GROUPS[1][1]), ', '.join(t[0] for t in GROUPS[0][1])), oknfr)
                    if not ctl:
                        srcs = {tu: c.split(' -c ')[1].split(' ')[0] for (_, c), (tu, _, _, _, _) in zip(cl, TUO)}
                        okov = all((fwd(os.path.join(ov, s_)) == srcs[tu]) == fo for tu, s_, fo, _, _ in TUS)
                        gate('ON compiles main.cpp + pipeline_library.cpp from the overlay, the other 4 from snap1',
                             okov)
                    bads = [os.path.join(d_, f) for d_ in (x['logs_a'], x['logs_b']) for f in os.listdir(d_)
                            if f.endswith('.obj.log') and
                            re.search(r'(?i)error|pch', open(os.path.join(d_, f), errors='replace').read())]
                    nlogs = sum(1 for d_ in (x['logs_a'], x['logs_b']) for f in os.listdir(d_) if f.endswith('.obj.log'))
                    gate('%s no error/pch text in compile logs (%d logs)' % (v, nlogs), not bads and nlogs == len(TUS))
                    if not all(ok for _, ok in gates):
                        raise RuntimeError('gate(s) failed after %s recompile' % v)
                if name == 'relink' and ctl:
                    if not gate('CTL relink exe+map = native6pack-bin except TimeDateStamp',
                                re.search(r'^PASS compare', txt, re.M) and re.search(r'^PASS map', txt, re.M)):
                        raise RuntimeError('CTL relink differs from native6pack')
        if plan_only:
            log('then: ON exe gates (fp/needles/path bytes/pe-check/mapcheck --mode same vs native6pack), '
                'stage-variant.py --base %s --out %s, verify-bins.py (4 bins), seed -> %s, end checks (repo state, '
                'watched-dir listing, pins), BUILT record' % (rel(N6), rel(OUT_BIN), rel(OUT_SEED)))
            log('fp inputs swapped to the overlay: %s' % ', '.join(FP_SWAP))
            return 1 if fails else 0
        # 5. ON exe gates
        x = steps['on']
        exe, mp = os.path.join(x['link'], 'legodimensions.exe'), os.path.join(x['link'], 'legodimensions.map')
        b, bm, b6 = open(exe, 'rb').read(), open(mp, 'rb').read(), open(pin('n6exe'), 'rb').read()
        gate('ON exe contains the new fingerprint %s' % x['fp_new'], x['fp_new'].encode() in b)
        for o_, n_ in ((FP_N6, 'native6pack'), (FP_OLD, 'nativefinal2'), (FP_N5, 'native5pack')):
            gate('ON exe lacks the %s fingerprint %s' % (n_, o_), o_.encode() not in b)
        for nd in NEEDLES:
            gate('needle %r in ON exe, not in native6pack' % nd.decode(), nd in b and nd not in b6)
        del b6
        for pat, what in ((rb'agent2[/\\]+prewarm1', 'agent2/prewarm1'), (rb'agent2[/\\]+final2[/\\]+b[/\\]',
                                                                          'agent2/final2/b/')):
            r_ = re.compile(pat, re.I)
            gate('no %s path bytes in exe/map' % what, not r_.search(b) and not r_.search(bm))
        del b, bm
        gate('ON exe differs from native6pack', sha(exe) != sha(pin('n6exe')))
        rc, txt = run('on-pe-check', [PY, pin('pecheck'), '--new', exe, '--ref', pin('n6exe')], x['o'], x['logs'])
        imp_note = 'pe-check vs native6pack: exports + imports equal'
        if rc == 0:
            gate('pe-check ON exe vs native6pack (exports/imports equal)', True)
        else:
            pn, pr = pe_imports(exe), pe_imports(pin('n6exe'))
            en, er = pn.exports(), pr.exports()
            inew, iref = pn.imports(), pr.imports()
            added = {d: sorted(set(v_) - set(iref.get(d, []))) for d, v_ in inew.items()}
            removed = {d: sorted(set(v_) - set(inew.get(d, []))) for d, v_ in iref.items()}
            added = {d: v_ for d, v_ in added.items() if v_}
            removed = {d: v_ for d, v_ in removed.items() if v_}
            newdll = sorted(set(inew) - set(iref))
            log('imports added: %s' % (json.dumps(added) if added else 'none'))
            log('imports removed: %s; new DLLs: %s' % (json.dumps(removed) if removed else 'none', newdll or 'none'))
            gate('ON exe exports == native6pack exports', en == er)
            ok = (not removed and not newdll and added and all(IMPORT_ALLOW.match(d) for d in added))
            imp_note = 'pe-check vs native6pack: exports equal; imports ADDED (allow list, no removal, no new DLL): %s' % (
                '; '.join('%s: %s' % (d, ', '.join(v_)) for d, v_ in sorted(added.items())))
            gate('import delta vs native6pack is additions to already-imported CRT/STL/kernel32 DLLs only', ok)
        rc, txt = run('on-mapcheck', [PY, pin('mapcheck'), '--map', mp, '--ref', pin('n6map'), '--mode', 'same',
                                      '--out', wr(os.path.join(x['o'], 'mapcheck.txt'))], x['o'], x['logs'])
        gate('mapcheck --mode same vs native6pack map', rc == 0)
        if not all(ok for _, ok in gates):
            raise RuntimeError('gate(s) failed: %s' % ', '.join(n for n, ok in gates if not ok))
        # 6. stage + verify
        notes = [
            'native GPU fingerprint %s (native6pack: %s): native-pso-recipes.bin is keyed by it, first boot is cold; '
            'the prewarm seed (fp %s) is foreign by design (Read allow_foreign_build)' % (x['fp_new'], FP_N6, FP_N6),
            'source: native6pack + build/agent16/prewarm/prewarm-phase2.diff rev 2 (sha256 %s) applied to an overlay; '
            'recompiled %s (rev b: %s on %s); reused binwork-20261126-085606 objects (index, runtime_shader_cache, '
            'runtime_linked_shader_cache, shaders, linked-bank.obj)' % (sha(pin('diff')), ', '.join(t[0] for t in TUS),
                                                                         NFR, ', '.join(t[0] for t in GROUPS[1][1])),
            'seed NOT in this dir: build/agent2/prewarm1-seed/native-pso-seed.bin (%s); kits copy it per run (D10)' % (
                sha(pin('seed'))),
            imp_note,
            'built by build/agent2/prewarm1/prewarm1.py build (sha256 %s); work dir %s; repo untouched (HEAD %s)' % (
                sha(os.path.abspath(__file__)), rel(wk), rs0['head'][:12]),
            'gates: %s' % '; '.join('%s %s' % ('PASS' if ok else 'FAIL', n) for n, ok in gates),
        ]
        cmd = [PY, pin('stage'), '--base', N6, '--out', wr(OUT_BIN), '--replace', 'legodimensions.exe=' + exe,
               '--replace', 'legodimensions.map=' + mp, '--title',
               'prewarm1: native6pack + prewarm-phase2 rev 2 (0973BC76), native GPU fingerprint %s' % x['fp_new']]
        for n_ in notes:
            cmd += ['--note', n_]
        rc, txt = run('stage', cmd, wk, wk, timeout=900)
        if rc:
            raise RuntimeError('stage-variant failed (exit %d)' % rc)
        vb = [OUT_BIN, N6, os.path.join(GP, 'bin-native'), os.path.join(GP, 'bin-native4bp')]
        rc, txt = run('verify-bins', [PY, pin('verifybins')] + vb + ['--out', wr(os.path.join(wk, 'verify-bins.txt'))],
                      wk, wk)
        for l in txt.splitlines()[-8:]:
            log('     ' + l)
        if not gate('verify-bins: %s' % ', '.join(rel(d) for d in vb), rc == 0):
            raise RuntimeError('verify-bins failed')
        # 7. seed
        os.makedirs(wr(OUT_SEED))
        sd = wr(os.path.join(OUT_SEED, 'native-pso-seed.bin'))
        shutil.copyfile(pin('seed'), sd)
        hdr = open(sd, 'rb').read(64)
        seed_fp = hdr[8:25].split(b'\0')[0].decode('ascii', 'replace')
        if not gate('seed copy sha256 = %s' % sha(pin('seed'))[:8], sha(sd) == sha(pin('seed'))):
            raise RuntimeError('seed copy differs')
        gate('seed header fp %s = native6pack fp %s (foreign to the new build fp %s, accepted by design)' % (
            seed_fp, FP_N6, x['fp_new']), seed_fp == FP_N6)
        with open(wr(os.path.join(OUT_SEED, 'SEED.txt')), 'w', encoding='utf-8', newline='\n') as f:
            f.write('native-pso-seed.bin\t%d\t%s\n' % (os.path.getsize(sd), sha(sd)))
            f.write('# source build/agent16/prewarm/seed/native-pso-seed.bin; seed fp %s; build fp of prewarm1-bin %s\n'
                    '# NOT part of prewarm1-bin: M3\'s kit copies it into the run dir per run (D10)\n' % (seed_fp,
                                                                                                     x['fp_new']))
        # 8. end checks
        end_checks()
        if not all(ok for _, ok in gates):
            raise RuntimeError('end check(s) failed: %s' % ', '.join(n for n, ok in gates if not ok))
        mf = os.path.join(OUT_BIN, 'MANIFEST.txt')
        rec = [
            'prewarm1 BUILT %s' % stamp,
            'bin %s MANIFEST %s' % (rel(OUT_BIN), sha(mf)),
            'exe %s' % sha(os.path.join(OUT_BIN, 'legodimensions.exe')),
            'map %s' % sha(os.path.join(OUT_BIN, 'legodimensions.map')),
            'fingerprint %s' % x['fp_new'],
            'seed %s %s (fp %s)' % (rel(sd), sha(sd), seed_fp),
            'diff %s; script %s; log %s' % (sha(pin('diff')), sha(os.path.abspath(__file__)),
                                            rel(os.path.join(wk, 'build-log.txt'))),
            imp_note,
        ]
        with open(wr(os.path.join(PW, 'BUILT-%s.txt' % stamp)), 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(rec) + '\n')
        for l in rec:
            log(l)
        log('VERDICT PASS (wall %.1f s)' % (time.time() - t_all))
        return 0
    except Exception as ex:  # noqa: BLE001
        log('FAIL %s' % ex)
        failed.append(1)
        return 1
    finally:
        os.environ['TMP'], os.environ['TEMP'] = otmp[0] or '', otmp[1] or ''
        if not plan_only and not ended:
            log('=== end checks (finally: the run stopped early; RB-N1)')
            try:
                end_checks()
            except Exception as ex2:  # noqa: BLE001
                log('FAIL end checks raised: %s' % ex2)
        if failed:
            log('VERDICT FAIL (wall %.1f s)' % (time.time() - t_all))


def deps_gates(gate, deps_sets, ov, gen_on):
    ovn = os.path.normcase(os.path.normpath(ov))
    snap_ovl = {os.path.normcase(os.path.normpath(os.path.join(SNAP, f.replace('/', os.sep)))) for f in OVL}
    ov_ovl = {os.path.normcase(os.path.normpath(os.path.join(ov, f.replace('/', os.sep)))) for f in OVL}
    gens = [os.path.join(BW, 'gen'), gen_on]
    on = deps_sets['on']
    ctl = deps_sets.get('ctl')
    ok1 = all(not (s & snap_ovl) for s in on.values())
    gate('ON include sets: no snap1 copy of an overlay file in any TU', ok1)
    ok2 = all(all(p in ov_ovl for p in s if p.startswith(ovn + os.sep)) for s in on.values())
    gate('ON include sets: every overlay path used is one of the 5 overlay files', ok2)
    used = sorted({os.path.relpath(p, ovn) for s in on.values() for p in s if p in ov_ovl})
    log('overlay files used: %s' % ', '.join(used))
    if ctl is None:
        log('INFO no CTL include sets (--no-ctl): coverage gate skipped')
        return
    ok3 = True
    for tu in on:
        cn = {norm_dep(p, ov, gens) for p in ctl[tu]}
        onn = {norm_dep(p, ov, gens) for p in on[tu]}
        lost, added = sorted(cn - onn), sorted(onn - cn)
        ok3 &= not lost
        log('deps %s: ctl %d, on %d, lost %d, added %d%s' % (tu, len(cn), len(onn), len(lost), len(added),
                                                            (' (lost: %s)' % ', '.join(lost[:8])) if lost else ''))
        for p in added[:40]:
            log('     + %s' % p)
    gate('ON include set of every TU covers its CTL set (overlay->snap1, gen->gen)', ok3)


# ------------------------------------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('mode', choices=('plan', 'build'))
    ap.add_argument('--no-ctl', dest='ctl', action='store_false')
    ap.add_argument('--jobs', type=int, default=2)
    a = ap.parse_args()
    if a.jobs > 2 or a.jobs < 1:
        print('FAIL: --jobs must be 1 or 2 (2-CPU limit)')
        return 2
    if os.path.exists(HOLD):
        print('HOLD file exists: not starting')
        return 9
    stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    pc, aff = self_limit()
    if a.mode == 'plan':
        log.open(os.path.join(PW, 'plan-%s.txt' % stamp))
    log('prewarm1.py %s pid=%d priority=0x%X affinity=0x%X python=%s sha256=%s ctl=%s jobs=%d' % (
        a.mode, os.getpid(), pc, aff, sys.version.split()[0], sha(os.path.abspath(__file__)), a.ctl, a.jobs))
    if pc != IDLE or aff & ~0x3 or not aff:
        log('FAIL: not at Idle priority / affinity within 0x3')
        return 2
    rc = do_build(a, stamp, a.mode == 'plan')
    if a.mode == 'plan':
        log('PLAN %s' % ('OK' if rc == 0 else 'NOT OK'))
    return rc


if __name__ == '__main__':
    sys.exit(main())
