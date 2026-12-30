import contextlib
import io
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    'pso_seed_merge', Path(__file__).with_name('pso_seed_merge.py'))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

FP = 'e5c874ca2b87a59d'


def state(render_targets=1, tag=0):
    data = bytearray(module.STATE_BYTES)
    struct.pack_into('<I', data, module.RENDER_TARGET_COUNT_OFFSET, render_targets)
    data[0] = tag
    return bytes(data)


def element(name=b'POSITION'):
    return name.ljust(64, b'\0') + bytes(module.INPUT_BYTES - 64)


def name(number):
    return f'{number:032x}'


def recipe_file(shaders, recipes, fingerprint=FP):
    """recipes: (name, state, ids, inputs); the writer the game uses, in Python."""
    out = [struct.pack('<Q', module.MAGIC), fingerprint.encode().ljust(17, b'\0'),
           struct.pack('<II', len(shaders), len(recipes))]
    for shader in shaders:
        out += [struct.pack('<I', len(shader)), shader]
    for recipe_name, recipe_state, ids, inputs in recipes:
        ids = list(ids) + [module.NO_SHADER] * (5 - len(ids))
        out += [recipe_name.encode('utf-16-le'), recipe_state, struct.pack('<5I', *ids),
                struct.pack('<I', len(inputs))] + list(inputs)
    return b''.join(out)


A = recipe_file([b'vs-1', b'ps-1', b'ps-2'],
                [(name(1), state(), [0, 1], [element()]),
                 (name(2), state(2), [0, 2], [element(), element(b'TEXCOORD')])])
# Shares recipe 2 and the vs-1/ps-2 bytes with A, under other ids.
B = recipe_file([b'ps-2', b'vs-1', b'vs-3'],
                [(name(2), state(2), [1, 0], [element(), element(b'TEXCOORD')]),
                 (name(3), state(tag=7), [2, 0], [])])


def stages(parsed):
    return {recipe.name: recipe.shaders for recipe in parsed.recipes}


class ParseTests(unittest.TestCase):
    def test_round_trip_is_byte_identical(self):
        data, stats = module.merge([module.parse(A)])
        self.assertEqual(data, A)
        self.assertEqual((stats['recipes'], stats['shaders'], stats['duplicates']), (2, 3, 0))

    def test_rejects_what_the_game_rejects(self):
        def bad(data, message):
            with self.assertRaisesRegex(module.RecipeError, message):
                module.parse(data)
        bad(A[:-1], 'truncated')
        bad(A + b'\0', 'trailing')
        bad(A[:module.HEADER_BYTES - 1], 'size')
        bad(struct.pack('<Q', module.MAGIC + 1) + A[8:], 'magic')
        bad(recipe_file([b'vs'], [(name(1), state(), [1], [])]), 'shader id')
        bad(recipe_file([b'vs'], [(name(1), state(9), [0], [])]), 'render target')
        bad(recipe_file([b'vs'], [(name(1), state(), [0], [b'X' * 88])]), 'NUL')
        bad(recipe_file([b'vs'], [(name(1), state(), [0], [element()] * 33)]), 'input count')
        bad(recipe_file([b'vs'], [(name(1), state(), [0], []), (name(1), state(), [0], [])]), 'duplicate')
        bad(recipe_file([b'vs'], [('Z' * 32, state(), [0], [])]), 'hex')
        bad(recipe_file([b''], [(name(1), state(), [0], [])]), 'shader 0 size')


class MergeTests(unittest.TestCase):
    def test_union_dedups_names_and_shader_bytes(self):
        data, stats = module.merge([module.parse(A), module.parse(B)])
        merged = module.parse(data)
        self.assertEqual([recipe.name for recipe in merged.recipes], [name(1), name(2), name(3)])
        self.assertEqual((stats['recipes'], stats['shaders'], stats['duplicates']), (3, 4, 1))
        expected = {**stages(module.parse(B)), **stages(module.parse(A))}
        self.assertEqual(stages(merged), expected)
        self.assertEqual(merged.recipes[2].state, state(tag=7))
        self.assertEqual(merged.fingerprint, FP)

    def test_first_input_wins_a_shared_name(self):
        other = recipe_file([b'vs-9'], [(name(1), state(tag=5), [0], [])])
        merged = module.parse(module.merge([module.parse(A), module.parse(other)])[0])
        self.assertEqual(merged.recipes[0].state, state())

    def test_fingerprint_mismatch_needs_the_flag(self):
        foreign = module.parse(recipe_file([b'vs-3'], [(name(4), state(), [0], [])], 'a349d5292f67b127'))
        with self.assertRaisesRegex(module.RecipeError, 'fp a349d5292f67b127 != ' + FP):
            module.merge([module.parse(A), foreign])
        data, _ = module.merge([foreign, module.parse(A)], FP, allow_fingerprint_mismatch=True)
        self.assertEqual(module.parse(data).fingerprint, FP)

    def test_limits(self):
        saved = module.MAX_RECIPES
        module.MAX_RECIPES = 2
        try:
            with self.assertRaisesRegex(module.RecipeError, 'exceed'):
                module.merge([module.parse(A), module.parse(B)])
        finally:
            module.MAX_RECIPES = saved
        with self.assertRaisesRegex(module.RecipeError, 'longer'):
            module.merge([module.parse(A)], 'x' * 17)


class CommandLineTests(unittest.TestCase):
    def run_main(self, *argv):
        output, errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(errors):
            code = module.main([str(arg) for arg in argv])
        return code, output.getvalue(), errors.getvalue()

    def test_writes_seed_atomically(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'a.bin').write_bytes(A)
            (root / 'b.bin').write_bytes(B)
            seed = root / 'out' / 'native-pso-seed.bin'
            code, output, _ = self.run_main(root / 'a.bin', root / 'b.bin', '--fp', FP, '-o', seed)
            self.assertEqual(code, 0)
            self.assertIn('merged fp=' + FP + ' recipes=3 shaders=4 duplicates=1', output)
            self.assertIn('new=1', output)
            self.assertEqual(len(module.parse(seed.read_bytes()).recipes), 3)
            self.assertEqual(sorted(p.name for p in seed.parent.iterdir()), ['native-pso-seed.bin'])

    def test_bad_input_writes_nothing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'a.bin').write_bytes(A[:-3])
            code, _, errors = self.run_main(root / 'a.bin', '-o', root / 'seed.bin')
            self.assertEqual(code, 1)
            self.assertIn('truncated', errors)
            self.assertFalse((root / 'seed.bin').exists())


if __name__ == '__main__':
    unittest.main()
