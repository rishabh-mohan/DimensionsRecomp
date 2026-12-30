"""Merge native pipeline recipe files into one startup seed.

The seed (native-pso-seed.bin beside legodimensions.exe) holds recipes only,
never a driver library blob, which is specific to one driver and adapter.
pipeline_library.cpp compiles the seed recipes its driver library lacks on
background threads (LEGO_NATIVE_PSO_SEED_THREADS) during a first boot.

Inputs are native-pso-recipes.bin files the game wrote (exe dir\\cache).
The format is in rexlego/src/gpu_native/pipeline_recipes.h. Recipes are
deduplicated by name (first input wins), shaders by their bytes, and the
shader ids renumbered in first-use order. The game rehashes every record
against its name and rejects the whole file on any mismatch; this tool has
no XXH3, so it checks the structure and limits only.

    python pso_seed_merge.py --fp e5c874ca2b87a59d -o native-pso-seed.bin A.bin B.bin
"""

import argparse
import hashlib
import os
from pathlib import Path
import re
import struct
import sys

MAGIC = 0x015350474F47454C
FINGERPRINT_BYTES = 17  # char kNativeGpuBuildFingerprint[17], NUL-terminated
HEADER_BYTES = 8 + FINGERPRINT_BYTES + 4 + 4
NAME_BYTES = 64  # wchar_t[32], 32 lowercase hex digits, no NUL
STATE_BYTES = 492  # sizeof(RecipeState)
RENDER_TARGET_COUNT_OFFSET = 436  # RecipeState::render_target_count
INPUT_BYTES = 88  # sizeof(RecipeInput); char name[64] first
STAGES = 5
NO_SHADER = 0xFFFFFFFF
MAX_RECIPES = 8192
MAX_SHADER_BYTES = 2 << 20
MAX_FILE_BYTES = 128 << 20
MAX_INPUTS = 32  # D3D12_IA_VERTEX_INPUT_STRUCTURE_ELEMENT_COUNT
MAX_RENDER_TARGETS = 8
NAME_PATTERN = re.compile(r'[0-9a-f]{32}')


class RecipeError(ValueError):
    pass


class Recipe:
    def __init__(self, name, state, shaders, inputs):
        self.name = name  # str
        self.state = state  # bytes, STATE_BYTES
        self.shaders = shaders  # tuple of shader bytes or None, one per stage
        self.inputs = inputs  # list of bytes, INPUT_BYTES each


class RecipeFile:
    def __init__(self, fingerprint, shader_count, recipes):
        self.fingerprint = fingerprint
        self.shader_count = shader_count
        self.recipes = recipes


def parse(data, label='<bytes>'):
    """Parses one recipe file with the checks PipelineRecipes::Read makes."""
    def fail(message):
        raise RecipeError(f'{label}: {message}')

    if len(data) < HEADER_BYTES or len(data) > MAX_FILE_BYTES:
        fail(f'size {len(data)} outside {HEADER_BYTES}..{MAX_FILE_BYTES}')
    magic, = struct.unpack_from('<Q', data, 0)
    if magic != MAGIC:
        fail(f'magic {magic:#018x} != {MAGIC:#018x}')
    raw_fingerprint = data[8:8 + FINGERPRINT_BYTES]
    if b'\0' not in raw_fingerprint:
        fail('fingerprint is not NUL-terminated')
    fingerprint = raw_fingerprint.split(b'\0')[0].decode('ascii', 'replace')
    shader_count, recipe_count = struct.unpack_from('<II', data, 8 + FINGERPRINT_BYTES)
    if recipe_count > MAX_RECIPES or shader_count > recipe_count * STAGES:
        fail(f'counts shaders={shader_count} recipes={recipe_count} out of range')
    offset = HEADER_BYTES

    def take(size):
        nonlocal offset
        if offset + size > len(data):
            fail(f'truncated at byte {offset} (needs {size} more)')
        chunk = data[offset:offset + size]
        offset += size
        return chunk

    shaders = []
    for _ in range(shader_count):
        size, = struct.unpack('<I', take(4))
        if not size or size > MAX_SHADER_BYTES:
            fail(f'shader {len(shaders)} size {size} out of range')
        shaders.append(take(size))
    recipes, names = [], set()
    for _ in range(recipe_count):
        name = take(NAME_BYTES).decode('utf-16-le', 'replace')
        if not NAME_PATTERN.fullmatch(name):
            fail(f'recipe {len(recipes)} name {name!r} is not 32 hex digits')
        if name in names:
            fail(f'duplicate recipe name {name}')
        names.add(name)
        state = take(STATE_BYTES)
        render_targets, = struct.unpack_from('<I', state, RENDER_TARGET_COUNT_OFFSET)
        if render_targets > MAX_RENDER_TARGETS:
            fail(f'recipe {name} render target count {render_targets}')
        ids = struct.unpack(f'<{STAGES}I', take(4 * STAGES))
        for shader_id in ids:
            if shader_id != NO_SHADER and shader_id >= shader_count:
                fail(f'recipe {name} shader id {shader_id} >= {shader_count}')
        count, = struct.unpack('<I', take(4))
        if count > MAX_INPUTS:
            fail(f'recipe {name} input count {count}')
        inputs = [take(INPUT_BYTES) for _ in range(count)]
        if any(b'\0' not in item[:64] for item in inputs):
            fail(f'recipe {name} input semantic name is not NUL-terminated')
        recipes.append(Recipe(name, state, tuple(None if i == NO_SHADER else shaders[i] for i in ids),
                              inputs))
    if offset != len(data):
        fail(f'{len(data) - offset} trailing bytes')
    return RecipeFile(fingerprint, shader_count, recipes)


def merge(sources, fingerprint=None, allow_fingerprint_mismatch=False):
    """Returns (file bytes, stats) for the union of the parsed sources."""
    if not sources:
        raise RecipeError('no inputs')
    fingerprint = fingerprint or sources[0].fingerprint
    encoded = fingerprint.encode('ascii')
    if len(encoded) >= FINGERPRINT_BYTES:
        raise RecipeError(f'fingerprint {fingerprint!r} longer than {FINGERPRINT_BYTES - 1} characters')
    for source in sources:
        if source.fingerprint != fingerprint and not allow_fingerprint_mismatch:
            raise RecipeError(f'input fp {source.fingerprint} != {fingerprint} '
                              '(--allow-fp-mismatch to merge anyway)')
    shader_ids, shaders, recipes, names = {}, [], [], set()
    duplicates = 0
    for source in sources:
        for recipe in source.recipes:
            if recipe.name in names:
                duplicates += 1
                continue
            names.add(recipe.name)
            ids = []
            for shader in recipe.shaders:
                if shader is None:
                    ids.append(NO_SHADER)
                    continue
                if shader not in shader_ids:
                    shader_ids[shader] = len(shaders)
                    shaders.append(shader)
                ids.append(shader_ids[shader])
            recipes.append((recipe, ids))
    if len(recipes) > MAX_RECIPES:
        raise RecipeError(f'{len(recipes)} recipes exceed the game limit {MAX_RECIPES}')
    out = [struct.pack('<Q', MAGIC), encoded.ljust(FINGERPRINT_BYTES, b'\0'),
           struct.pack('<II', len(shaders), len(recipes))]
    for shader in shaders:
        out += [struct.pack('<I', len(shader)), shader]
    for recipe, ids in recipes:
        out += [recipe.name.encode('utf-16-le'), recipe.state, struct.pack(f'<{STAGES}I', *ids),
                struct.pack('<I', len(recipe.inputs))] + recipe.inputs
    data = b''.join(out)
    if len(data) > MAX_FILE_BYTES:
        raise RecipeError(f'{len(data)} bytes exceed the game limit {MAX_FILE_BYTES}')
    return data, {'recipes': len(recipes), 'shaders': len(shaders), 'duplicates': duplicates,
                  'bytes': len(data), 'fp': fingerprint}


def write_atomic(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f'{path.name}.{os.getpid()}.tmp')
    try:
        with open(temporary, 'wb') as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if temporary.exists():
            temporary.unlink()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('inputs', nargs='+', type=Path, help='native-pso-recipes.bin files, best first')
    parser.add_argument('-o', '--output', type=Path, help='seed to write; omitted: report only')
    parser.add_argument('--fp', help='build fingerprint for the header (default: the first input\'s)')
    parser.add_argument('--allow-fp-mismatch', action='store_true',
                        help='merge inputs recorded by other builds (the game rehashes every record)')
    args = parser.parse_args(argv)
    sources, seen = [], set()
    for path in args.inputs:
        try:
            source = parse(path.read_bytes(), str(path))
        except (OSError, RecipeError) as error:
            print(f'ERROR {error}', file=sys.stderr)
            return 1
        added = sum(recipe.name not in seen for recipe in source.recipes)
        seen.update(recipe.name for recipe in source.recipes)
        print(f'input {path} fp={source.fingerprint} shaders={source.shader_count} '
              f'recipes={len(source.recipes)} new={added}')
        sources.append(source)
    try:
        data, stats = merge(sources, args.fp, args.allow_fp_mismatch)
        parse(data, 'merged output')
    except RecipeError as error:
        print(f'ERROR {error}', file=sys.stderr)
        return 1
    print('merged fp={fp} recipes={recipes} shaders={shaders} duplicates={duplicates} bytes={bytes}'
          .format(**stats))
    if args.output:
        write_atomic(args.output, data)
        print(f'wrote {args.output} SHA256 {hashlib.sha256(data).hexdigest()}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
