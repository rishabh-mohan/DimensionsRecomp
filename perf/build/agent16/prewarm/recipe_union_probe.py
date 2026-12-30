"""Read-only probe: parse native-pso-recipes.bin files and report the union by name.

Format (pipeline_recipes.h): u64 magic, char fp[17], u32 shaders, u32 recipes;
shaders: u32 size + bytes; recipes: wchar name[32] (64 B), RecipeState (492 B),
u32 shader_ids[5], u32 input_count, RecipeInput[count] (88 B each).
"""
import hashlib, struct, sys, os

MAGIC = 0x015350474f47454c
STATE = 492
INPUT = 88


def parse(path):
    data = open(path, 'rb').read()
    magic, = struct.unpack_from('<Q', data, 0)
    assert magic == MAGIC, 'magic'
    fp = data[8:25].rstrip(b'\0').decode()
    ns, nr = struct.unpack_from('<II', data, 25)
    off = 33
    shaders = []
    for _ in range(ns):
        size, = struct.unpack_from('<I', data, off); off += 4
        shaders.append(hashlib.sha1(data[off:off + size]).hexdigest()); off += size
    recipes = {}
    for _ in range(nr):
        name = data[off:off + 64].decode('utf-16-le').rstrip('\0'); off += 64
        off += STATE
        ids = struct.unpack_from('<5I', data, off); off += 20
        cnt, = struct.unpack_from('<I', data, off); off += 4 + cnt * INPUT
        recipes[name] = tuple(shaders[i] if i != 0xFFFFFFFF else None for i in ids)
    assert off == len(data), 'trailing %d' % (len(data) - off)
    return fp, ns, recipes


union, shader_union = {}, set()
for p in sys.argv[1:]:
    fp, ns, rec = parse(p)
    new = [n for n in rec if n not in union]
    for n, ids in rec.items():
        union.setdefault(n, ids)
        shader_union.update(i for i in ids if i)
    print('%s fp=%s shaders=%d recipes=%d new_to_union=%d' % (p.split('build\\')[-1], fp, ns, len(rec), len(new)))
print('UNION recipes=%d shaders=%d' % (len(union), len(shader_union)))
