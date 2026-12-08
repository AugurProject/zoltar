"""Tests of the shared Lean compile cache against a fake compiler."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
CACHE = HERE / 'lean_cache.py'

# Writes an "olean" that depends on the source, the -D options and the bytes
# of every import it loads from LEAN_PATH and then the toolchain library, so a
# genuinely different input gives a different output. Sources containing BREAK_COMPILE
# leave a partial olean and exit 1; PRINTDIR prints the scratch directory.
FAKE = textwrap.dedent('''\
    #!/usr/bin/env python3
    import hashlib, os, sys
    from pathlib import Path
    args = sys.argv[1:]
    with open(os.environ['FAKE_LOG'], 'a') as log:
        log.write(' '.join(args) + '\\n')
    out, ilean, source, options, root, as_json = None, None, None, [], None, False
    index = 0
    while index < len(args):
        arg = args[index]
        if arg in ('-o', '-i', '-s', '-D', '-j', '-R'):
            value = args[index + 1]
            index += 1
            if arg == '-o': out = value
            elif arg == '-i': ilean = value
            elif arg == '-D': options.append(value)
            elif arg == '-R': root = value
        elif arg.startswith('-D'): options.append(arg[2:])
        elif arg.startswith('--root='): root = arg[7:]
        elif arg == '--json': as_json = True
        elif arg.endswith('.lean'): source = arg
        index += 1
    data = Path(source).read_bytes()
    text = data.decode()
    digest = hashlib.sha256(data + repr(options).encode())
    imports = ['Init'] + [l.split()[1] for l in text.splitlines() if l.startswith('import ')]
    roots = [r for r in os.environ.get('LEAN_PATH', '').split(':') if r]
    roots.append(os.path.join(os.environ['FAKE_TOOLCHAIN'], 'lib/lean'))
    for name in imports:
        rel = name.replace('.', '/') + '.olean'
        found = next((os.path.join(r, rel) for r in roots if os.path.isfile(os.path.join(r, rel))), None)
        if found is None:
            print(f'{source}:1:0: error: unknown module {name}')
            sys.exit(1)
        digest.update(Path(found).read_bytes())
    if 'BREAK_COMPILE' in text:
        if out: Path(out).write_bytes(b'partial')
        print(f'{source}:2:4: error: boom')
        sys.exit(1)
    if out: Path(out).write_bytes(b'OLEAN ' + digest.hexdigest().encode())
    if ilean: Path(ilean).write_bytes(b'ILEAN ' + digest.hexdigest().encode())
    if as_json:
        print('{"severity":"information","fileName":"%s","data":"ok"}' % source)
    else:
        print(f'{source}:3:0: info: compiled {digest.hexdigest()[:8]}')
    if 'PRINTDIR' in text:
        print('scratch is ' + os.path.dirname(os.path.abspath(source)))
    sys.stderr.write('warning-free\\n')
''')


class LeanCacheTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='lean-cache-test-'))
        self.addCleanup(shutil.rmtree, self.tmp)
        self.toolchain = self.tmp / 'toolchain'
        (self.toolchain / 'bin').mkdir(parents=True)
        (self.toolchain / 'lib/lean').mkdir(parents=True)
        (self.toolchain / 'bin/lean').write_bytes(b'real lean')
        (self.toolchain / 'bin/cadical').write_bytes(b'cadical')
        (self.toolchain / 'lib/lean/Init.olean').write_bytes(b'init')
        (self.toolchain / 'lib/libleanshared.so').write_bytes(b'shared')
        self.fake = self.tmp / 'fake-lean'
        self.fake.write_text(FAKE)
        self.fake.chmod(0o755)
        self.store = self.tmp / 'store'
        self.log = self.tmp / 'fake.log'
        self.log.touch()
        self.scratches = 0

    def scratch(self, files=None):
        self.scratches += 1
        path = self.tmp / f'scratch{self.scratches}'
        path.mkdir()
        for name, text in (files or {}).items():
            (path / f'{name}.lean').write_text(text)
        return path

    def env(self, lean_path, **extra):
        env = {k: v for k, v in os.environ.items() if not k.startswith('LEAN')}
        env.update(LEAN_CACHE_NEXT=str(self.fake), LEAN_CACHE_STORE=str(self.store),
                   LEAN_CACHE_TOOLCHAIN=str(self.toolchain), FAKE_LOG=str(self.log),
                   FAKE_TOOLCHAIN=str(self.toolchain), LEAN_PATH=':'.join(map(str, lean_path)))
        env.update(extra)
        return env

    def lean(self, scratch, name, *flags, lean_path=None, cwd=None, **extra):
        source = scratch / f'{name}.lean'
        args = [f'--root={scratch}', '-s', '131072', *flags, '-o', str(source.with_suffix('.olean')), str(source)]
        env = self.env([scratch] if lean_path is None else lean_path, **extra)
        return subprocess.run([sys.executable, '-IB', str(CACHE), 'exec', '--', *args],
                              capture_output=True, env=env, cwd=cwd or scratch)

    def compiles(self):
        return len(self.log.read_text().splitlines())

    def decisions(self, result):
        return [line.split()[1] for line in result.stderr.decode().splitlines() if line.startswith('CACHE ')]

    def entries(self):
        return sorted(p.name for p in self.store.glob('v1/entries/*/*'))

    # ------------------------------------------------------------ reuse

    def test_identical_inputs_hit_across_scratch_directories(self):
        sources = {'B': 'def b := 1\n', 'A': 'import B\ntheorem a : True := trivial\n'}
        first = self.scratch(sources)
        for name in ('B', 'A'):
            self.assertEqual(self.decisions(self.lean(first, name)), ['miss', 'store'])
        self.assertEqual(self.compiles(), 2)
        second = self.scratch(sources)
        results = [self.lean(second, name) for name in ('B', 'A')]
        self.assertEqual([self.decisions(r) for r in results], [['hit'], ['hit']])
        self.assertEqual(self.compiles(), 2)
        for name in ('B', 'A'):
            self.assertEqual((first / f'{name}.olean').read_bytes(), (second / f'{name}.olean').read_bytes())
        # Recorded diagnostics are replayed with this scratch directory's path.
        self.assertTrue(results[1].stdout.decode().startswith(f'{second}/A.lean:3:0: info: compiled'))
        self.assertNotIn(str(first), results[1].stdout.decode())
        self.assertIn(b'warning-free', results[1].stderr)

    def test_log_file_leaves_compiler_output_exact(self):
        # Runners compare Lean's output exactly; decisions must not reach it when a log file is set.
        sources = {'A': 'theorem a : True := trivial\n'}
        decisions = self.tmp / 'decisions.log'
        direct = self.scratch(sources)
        real = subprocess.run([str(self.fake), f'--root={direct}', '-s', '131072', '-o', str(direct / 'A.olean'),
                               str(direct / 'A.lean')], capture_output=True, cwd=direct,
                              env=self.env([direct]))
        outputs = []
        for _ in range(2):
            scratch = self.scratch(sources)
            result = self.lean(scratch, 'A', LEAN_CACHE_LOG=str(decisions))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn(b'CACHE ', result.stdout + result.stderr)
            outputs.append((result.stdout.replace(str(scratch).encode(), b'<dir>'),
                            result.stderr.replace(str(scratch).encode(), b'<dir>')))
        expected = (real.stdout.replace(str(direct).encode(), b'<dir>'), real.stderr.replace(str(direct).encode(), b'<dir>'))
        self.assertEqual(outputs, [expected, expected])
        self.assertEqual([line.split()[2] for line in decisions.read_text().splitlines()], ['miss', 'store', 'hit'])

    def test_json_diagnostics_are_replayed_with_the_new_path(self):
        first = self.scratch({'A': 'def a := 1\n'})
        self.lean(first, 'A', '--json')
        second = self.scratch({'A': 'def a := 1\n'})
        result = self.lean(second, 'A', '--json')
        self.assertEqual(self.decisions(result), ['hit'])
        self.assertEqual(json.loads(result.stdout)['fileName'], str(second / 'A.lean'))

    def test_check_without_outputs_is_cached(self):
        first = self.scratch({'A': 'def a := 1\n'})
        args = ['-DwarningAsError=true', str(first / 'A.lean')]
        env = self.env([first])
        run = lambda: subprocess.run([sys.executable, '-IB', str(CACHE), 'exec', '--', *args],
                                     capture_output=True, env=env, cwd=first)
        self.assertEqual(self.decisions(run()), ['miss', 'store'])
        again = run()
        self.assertEqual(self.decisions(again), ['hit'])
        self.assertIn(b'info: compiled', again.stdout)
        self.assertEqual(self.compiles(), 1)

    def test_success_is_kept_when_a_later_module_fails(self):
        first = self.scratch({'A': 'def a := 1\n', 'B': 'import A\nBREAK_COMPILE\n'})
        self.assertEqual(self.lean(first, 'A').returncode, 0)
        failed = self.lean(first, 'B')
        self.assertEqual(failed.returncode, 1)
        self.assertEqual(self.decisions(failed), ['miss', 'nostore'])
        self.assertIn(b'B.lean:2:4: error: boom', failed.stdout)
        self.assertEqual(len(self.entries()), 1)
        self.assertEqual(self.compiles(), 2)
        # The next replay reuses A and must rebuild B; the partial olean was not indexed.
        second = self.scratch({'A': 'def a := 1\n', 'B': 'import A\nBREAK_COMPILE\n'})
        self.assertEqual(self.decisions(self.lean(second, 'A')), ['hit'])
        self.assertEqual(self.lean(second, 'B').returncode, 1)
        self.assertEqual(self.compiles(), 3)
        indexed = [json.loads(p.read_text())['module'] for p in self.store.glob('v1/index/*/*.json')]
        self.assertEqual(indexed, ['A'])

    # ----------------------------------------------------- invalidation

    def assert_miss_after(self, change, sources=None):
        sources = sources or {'B': 'def b := 1\n', 'A': 'import B\ndef a := 2\n'}
        first = self.scratch(sources)
        self.lean(first, 'B')
        self.lean(first, 'A')
        second = self.scratch(sources)
        self.lean(second, 'B')
        flags, extra = change(second)
        before = self.compiles()
        result = self.lean(second, 'A', *flags, **extra)
        self.assertEqual(result.returncode, 0)
        self.assertIn('miss', self.decisions(result))
        self.assertEqual(self.compiles(), before + 1)

    def test_changed_source_misses(self):
        self.assert_miss_after(lambda s: ((s / 'A.lean').write_text('import B\ndef a := 3\n'), ([], {}))[1])

    def test_changed_flag_misses(self):
        self.assert_miss_after(lambda s: (['-DmaxRecDepth=32768'], {}))

    def test_changed_attached_value_flag_misses(self):
        self.assert_miss_after(lambda s: (['-j1', '-M', '3072'], {}))

    def test_changed_lean_environment_misses(self):
        self.assert_miss_after(lambda s: ([], {'LEAN_NUM_THREADS': '1'}))

    def test_changed_import_olean_misses(self):
        def change(scratch):
            (scratch / 'B.lean').write_text('def b := 7\n')
            self.assertEqual(self.decisions(self.lean(scratch, 'B')), ['miss', 'store'])
            return [], {}
        self.assert_miss_after(change)

    def test_changed_transitive_import_misses(self):
        sources = {'C': 'def c := 1\n', 'B': 'import C\ndef b := 1\n', 'A': 'import B\ndef a := 1\n'}
        first = self.scratch(sources)
        for name in ('C', 'B', 'A'):
            self.lean(first, name)
        # Same B olean bytes, but C, which A loads through B, now differs.
        second = self.scratch(dict(sources, C='def c := 2\n'))
        self.lean(second, 'C')
        shutil.copyfile(first / 'B.olean', second / 'B.olean')
        before = self.compiles()
        self.assertEqual(self.decisions(self.lean(second, 'A')), ['miss', 'store'])
        self.assertEqual(self.compiles(), before + 1)

    def test_changed_toolchain_misses(self):
        def change(scratch):
            (self.toolchain / 'lib/libleanshared.so').write_bytes(b'patched')
            return [], {}
        sources = {'B': 'def b := 1\n', 'A': 'import B\ndef a := 2\n'}
        first = self.scratch(sources)
        self.lean(first, 'B')
        self.lean(first, 'A')
        change(first)
        second = self.scratch(sources)
        self.assertEqual(self.decisions(self.lean(second, 'B')), ['miss', 'store'])

    def test_changed_module_name_misses(self):
        first = self.scratch({'A': 'def a := 1\n'})
        self.lean(first, 'A')
        second = self.scratch()
        (second / 'Sub').mkdir()
        (second / 'Sub/A.lean').write_text('def a := 1\n')
        self.assertEqual(self.decisions(self.lean(second, 'Sub/A')), ['miss', 'store'])

    # ----------------------------------------------------------- damage

    def test_damaged_entry_is_a_miss_and_is_replaced(self):
        first = self.scratch({'A': 'def a := 1\n'})
        self.lean(first, 'A')
        blob = next(self.store.glob('v1/entries/*/*/blobs/*'))
        blob.write_bytes(b'corrupt')
        second = self.scratch({'A': 'def a := 1\n'})
        self.assertEqual(self.decisions(self.lean(second, 'A')), ['miss', 'store'])
        self.assertEqual(self.compiles(), 2)
        third = self.scratch({'A': 'def a := 1\n'})
        self.assertEqual(self.decisions(self.lean(third, 'A')), ['hit'])
        self.assertEqual(subprocess.run([sys.executable, '-IB', str(CACHE), 'verify', str(self.store)]).returncode, 0)

    def test_output_naming_scratch_paths_is_not_stored(self):
        first = self.scratch({'A': '-- PRINTDIR\ndef a := 1\n'})
        result = self.lean(first, 'A')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.decisions(result), ['miss', 'nostore'])
        self.assertEqual(self.entries(), [])

    # --------------------------------------------------------- bypasses

    def assert_bypass(self, result):
        self.assertEqual(self.decisions(result)[:1], ['bypass'])
        self.assertEqual(self.entries(), [])

    def test_side_effecting_source_bypasses(self):
        for index, text in enumerate(['#eval 1\n', 'def x := include_str "y"\n', 'open IO\n']):
            with self.subTest(text=text):
                scratch = self.scratch({'A': text})
                self.assert_bypass(self.lean(scratch, 'A'))
                self.assertEqual(self.compiles(), index + 1)

    def test_unsupported_flags_bypass(self):
        scratch = self.scratch({'A': 'def a := 1\n'})
        for flag in ('--plugin=lib.so', '--setup=setup.json', '--load-dynlib=x.so', '--profile', '--run'):
            with self.subTest(flag=flag):
                self.assert_bypass(self.lean(scratch, 'A', flag))

    def test_import_of_unknown_provenance_bypasses(self):
        scratch = self.scratch({'A': 'import B\ndef a := 1\n'})
        (scratch / 'B.olean').write_bytes(b'unauthenticated')
        self.assert_bypass(self.lean(scratch, 'A'))

    def test_toolchain_shadowing_bypasses(self):
        scratch = self.scratch({'A': 'def a := 1\n'})
        (scratch / 'Init.olean').write_bytes(b'shadow')
        self.assert_bypass(self.lean(scratch, 'A'))

    def test_module_system_source_bypasses(self):
        scratch = self.scratch({'A': 'module\ndef a := 1\n'})
        self.assert_bypass(self.lean(scratch, 'A'))

    def test_no_store_is_pure_pass_through(self):
        scratch = self.scratch({'A': 'def a := 1\n'})
        result = self.lean(scratch, 'A', LEAN_CACHE_STORE='')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.decisions(result), [])
        self.assertFalse(self.store.exists())

    def test_non_compile_calls_pass_through(self):
        env = self.env([])
        result = subprocess.run([sys.executable, '-IB', str(CACHE), 'exec', '--', '--version'],
                                capture_output=True, env=env)
        self.assertEqual(self.decisions(result), [])
        self.assertEqual(self.log.read_text().split(), ['--version'])

    # ----------------------------------------------------- source roots

    def library(self, text):
        library = self.tmp / 'library'
        (library / 'src/Lib').mkdir(parents=True)
        (library / 'olean/Lib').mkdir(parents=True)
        (library / 'src/Lib/Core.lean').write_text(text)
        (library / 'olean/Lib/Core.olean').write_bytes(b'lib core')
        return library

    def test_declared_source_root_hits_across_scratches(self):
        library = self.library('def core := 1\n')
        sources = os.pathsep.join([f'{library / "olean"}={library / "src"}'])
        for expected in (['miss', 'store'], ['hit']):
            scratch = self.scratch({'A': 'import Lib.Core\ndef a := 1\n'})
            result = self.lean(scratch, 'A', lean_path=[scratch, library / 'olean'], LEAN_CACHE_SOURCES=sources)
            self.assertEqual(self.decisions(result), expected)
        (library / 'olean/Lib/Core.olean').write_bytes(b'lib core rebuilt')
        scratch = self.scratch({'A': 'import Lib.Core\ndef a := 1\n'})
        result = self.lean(scratch, 'A', lean_path=[scratch, library / 'olean'], LEAN_CACHE_SOURCES=sources)
        self.assertEqual(self.decisions(result), ['miss', 'store'])

    def test_library_without_declared_sources_bypasses(self):
        library = self.library('def core := 1\n')
        scratch = self.scratch({'A': 'import Lib.Core\ndef a := 1\n'})
        self.assert_bypass(self.lean(scratch, 'A', lean_path=[scratch, library / 'olean']))

    def test_tainted_library_module_bypasses(self):
        library = self.library('#eval IO.println 1\n')
        scratch = self.scratch({'A': 'import Lib.Core\ndef a := 1\n'})
        self.assert_bypass(self.lean(scratch, 'A', lean_path=[scratch, library / 'olean'],
                                     LEAN_CACHE_SOURCES=f'{library / "olean"}={library / "src"}'))

    # -------------------------------------------- authenticated libraries

    def prebuilt(self):
        """Two Lake-style package roots whose sources use the module system and I/O.

        SolidCore.Checked imports Mathlib.Tactic.Ring across roots; Mathlib.Unrelated
        is outside that closure.
        """
        modules = {
            'mathlib': {'Mathlib/Tactic/Ring': 'module\n\npublic import Init\nmeta import all Init\n',
                        'Mathlib/Unrelated': 'module\npublic import Init\n'},
            'solidcore': {'SolidCore/Checked': 'module\nprelude\npublic import Mathlib.Tactic.Ring\n'},
        }
        packages = []
        for package, sources in modules.items():
            base = self.tmp / package
            root = base / '.lake/build/lib/lean'
            for module, header in sources.items():
                (root / module).parent.mkdir(parents=True, exist_ok=True)
                for suffix in ('.olean', '.olean.server', '.olean.private', '.ilean', '.ir', '.olean.hash',
                               '.trace'):
                    (root / f'{module}{suffix}').write_bytes(f'{package} {module} {suffix}'.encode())
                (base / module).parent.mkdir(parents=True, exist_ok=True)
                (base / f'{module}.lean').write_text(header + '#eval IO.println 1\nunsafe def x := 1\n')
            packages.append((package, root))
        (packages[1][1].parent / 'libspecHuntNative.so').write_bytes(b'native')
        return packages

    def seal(self, packages, name='sealed-manifest.json', with_sources=True, **override):
        import fnmatch, hashlib
        roots = {}
        for package, root in packages:
            rows = sorted((str(p.relative_to(root)), hashlib.sha256(p.read_bytes()).hexdigest())
                          for p in root.rglob('*') if p.is_file()
                          and (fnmatch.fnmatch(p.name, '*.olean*') or p.name.endswith(('.ilean', '.ir'))))
            roots[str(root)] = {'package': package, 'files': len(rows), 'dirty': False,
                                'source': str(root.parents[3]) if with_sources else None,
                                'tree': hashlib.sha256(json.dumps(rows).encode()).hexdigest()}
        sealed = dict({'authenticated': True, 'roots': roots}, **override)
        path = self.tmp / name
        path.write_text(json.dumps(sealed))
        return path

    def manifest(self, packages, sealed=None, out='library.json'):
        args = [sys.executable, '-IB', str(CACHE), 'manifest', str(self.tmp / out),
                '--authenticated-by', str(sealed or self.seal(packages))]
        for _, root in packages:
            args += ['--root', str(root)]
        return subprocess.run(args, capture_output=True, text=True), self.tmp / out

    def library_lean(self, packages, manifest, order=None, extra_roots=()):
        scratch = self.scratch({'A': 'import Mathlib.Tactic.Ring\nimport SolidCore.Checked\ndef a := 1\n'})
        roots = [root for _, root in (order or packages)]
        return scratch, self.lean(scratch, 'A', lean_path=[scratch, *extra_roots, *roots],
                                  LEAN_CACHE_LIBRARIES=str(manifest))

    def test_authenticated_library_hits_across_scratches(self):
        packages = self.prebuilt()
        result, manifest = self.manifest(packages)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['miss', 'store'])
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['hit'])
        self.assertEqual(self.compiles(), 1)

    def test_changed_library_part_or_native_library_bypasses_until_resealed(self):
        for changed in ('Mathlib/Tactic/Ring.olean.private', '../libspecHuntNative.so'):
            with self.subTest(changed=changed):
                self.tmp = Path(tempfile.mkdtemp(prefix='lean-cache-test-', dir=self.tmp))
                self.store = self.tmp / 'store'
                packages = self.prebuilt()
                _, manifest = self.manifest(packages)
                self.library_lean(packages, manifest)
                root = packages[0][1] if changed.startswith('Mathlib') else packages[1][1]
                (root / changed).write_bytes(b'rebuilt')
                result = self.library_lean(packages, manifest)[1]
                self.assertEqual(self.decisions(result)[:1], ['bypass'])
                self.assertIn('library changed since its manifest', result.stderr.decode())
                _, manifest = self.manifest(packages, out='resealed.json')
                self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['miss', 'store'])

    def test_touched_library_is_rehashed_and_still_hits(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        self.library_lean(packages, manifest)
        target = packages[0][1] / 'Mathlib/Tactic/Ring.olean'
        target.write_bytes(target.read_bytes())
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['hit'])

    def test_library_check_follows_only_the_import_closure(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        self.library_lean(packages, manifest)
        mathlib = packages[0][1]
        # A module this compile cannot load may change without a bypass.
        (mathlib / 'Mathlib/Unrelated.olean').write_bytes(b'rebuilt')
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['hit'])
        # Ring is reached through SolidCore.Checked: any change to its parts bypasses.
        for change in ('modify', 'add part', 'remove part'):
            with self.subTest(change=change):
                ring = mathlib / 'Mathlib/Tactic/Ring'
                saved = {p: p.read_bytes() for p in ring.parent.glob('Ring.*')}
                if change == 'modify':
                    Path(f'{ring}.ir').write_bytes(b'changed')
                elif change == 'add part':
                    Path(f'{ring}.ir.sig').write_bytes(b'new part')
                else:
                    Path(f'{ring}.olean.server').unlink()
                result = self.library_lean(packages, manifest)[1]
                self.assertEqual(self.decisions(result)[:1], ['bypass'])
                for p in ring.parent.glob('Ring.*'):
                    p.unlink()
                for p, data in saved.items():
                    p.write_bytes(data)
                    os.utime(p, ns=(0, 0))

    def test_library_module_copied_into_an_earlier_root_bypasses(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        copy = packages[0][1] / 'SolidCore/Checked.olean'
        copy.parent.mkdir()
        copy.write_bytes(b'copy')
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])

    def test_unresolvable_library_import_checks_every_file(self):
        packages = self.prebuilt()
        source = packages[1][1].parents[3] / 'SolidCore/Checked.lean'
        source.write_text(source.read_text().replace('prelude\n', 'prelude\nimport Ghost.Module\n'))
        _, manifest = self.manifest(packages)
        self.library_lean(packages, manifest)
        (packages[0][1] / 'Mathlib/Unrelated.olean').write_bytes(b'rebuilt')
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])

    def test_library_without_sources_checks_every_file(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages, sealed=self.seal(packages, 'no-sources.json', with_sources=False))
        self.library_lean(packages, manifest)
        (packages[0][1] / 'Mathlib/Unrelated.olean').write_bytes(b'rebuilt')
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])

    # ------------------------------------------------------- source scanning

    def test_literals_and_comments_do_not_taint(self):
        source = ('/- uses IO\n  /- nested #eval -/ -/\n-- run_cmd here\n'
                  'def name := some "initialize"\ndef q := "a \\" IO"\ndef c := \'"\'\n'
                  'def r := r#"run_cmd "IO" initialize"#\ndef n := some "r"\n')
        for expected in (['miss', 'store'], ['hit']):
            scratch = self.scratch({'A': source})
            self.assertEqual(self.decisions(self.lean(scratch, 'A')), expected)

    def test_code_after_a_quote_char_is_still_scanned(self):
        for source in ('def c := \'"\'\ndef x := IO.getEnv "y"\n', 'def s := s!"{IO.getEnv \"x\"}"\n',
                       'def r := r#"a"b"#\ndef y := IO.getEnv "x"\n', 'def r := r"IO\ndef u := 1\n',
                       'def u := "unterminated\n#eval 1\n'):
            with self.subTest(source=source):
                scratch = self.scratch({'A': source})
                self.assert_bypass(self.lean(scratch, 'A'))

    SELF_CHECK = ('#eval match SolidCore.Solidity.TypeCheck.CheckedInput.contract '
                  'SolidCore.Solidity.Inv39Generated.importedSourceUnit "ReputationToken" with\n'
                  '      | .ok contract => if (contract.program.constructorFunctionFor? contract.decl).isSome '
                  'then "PASS" else "FAIL constructor translation"\n'
                  '      | .error e => "FAIL " ++ reprStr e\n')

    def test_generated_model_self_check_is_cacheable(self):
        source = 'def model := { name := some "initialize" }\n' + self.SELF_CHECK
        for expected in (['miss', 'store'], ['hit']):
            scratch = self.scratch({'A': source})
            self.assertEqual(self.decisions(self.lean(scratch, 'A')), expected)

    def test_other_evals_still_bypass(self):
        variants = [
            self.SELF_CHECK.replace('reprStr e', 'reprStr e\n#eval IO.println 1'),
            self.SELF_CHECK.replace('"PASS"', '(← IO.getEnv "X").get!'),
            self.SELF_CHECK + 'def after := 1\n',
            self.SELF_CHECK.replace('#eval match', '#eval (pure () : IO Unit)\n#eval match'),
        ]
        for source in variants:
            with self.subTest(source=source):
                scratch = self.scratch({'A': 'def model := 1\n' + source})
                self.assert_bypass(self.lean(scratch, 'A'))

    def test_script_variable_lean_is_not_keyed(self):
        first = self.scratch({'A': 'def a := 1\n'})
        self.lean(first, 'A', LEAN='/one/lean')
        second = self.scratch({'A': 'def a := 1\n'})
        self.assertEqual(self.decisions(self.lean(second, 'A', LEAN='/other/lean')), ['hit'])

    def test_absent_library_root_must_stay_absent(self):
        packages = self.prebuilt()
        missing = self.tmp / 'Cli/.lake/build/lib/lean'
        sealed = json.loads(self.seal(packages).read_text())
        sealed['roots'][str(missing)] = {'package': 'Cli', 'files': 0, 'dirty': False,
                                         'tree': hashlib.sha256(b'[]').hexdigest()}
        path = self.tmp / 'with-absent.json'
        path.write_text(json.dumps(sealed))
        result, manifest = self.manifest([('Cli', missing), *packages], sealed=path)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['miss', 'store'])
        (missing / 'Cli').mkdir(parents=True)
        (missing / 'Cli/Basic.olean').write_bytes(b'new package')
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])
        self.assertIn('absent library root now exists', result.stderr.decode())

    def test_library_search_order_must_match(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        for order in (packages[::-1], packages[:1]):
            with self.subTest(order=[p for p, _ in order]):
                result = self.library_lean(packages, manifest, order=order)[1]
                self.assertEqual(self.decisions(result)[:1], ['bypass'])

    def test_shadowing_a_library_module_bypasses(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        shadow = self.tmp / 'shadow'
        (shadow / 'SolidCore').mkdir(parents=True)
        (shadow / 'SolidCore/Checked.olean').write_bytes(b'other')
        result = self.library_lean(packages, manifest, extra_roots=[shadow])[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])
        self.assertIn('shadows library module SolidCore.Checked', result.stderr.decode())

    def test_manifest_requires_matching_authentication(self):
        packages = self.prebuilt()
        cases = {'unauthenticated': self.seal(packages, 'unauthenticated.json', authenticated=False)}
        sealed = json.loads(self.seal(packages).read_text())
        next(iter(sealed['roots'].values()))['tree'] = '0' * 64
        cases['tree'] = self.tmp / 'bad-tree.json'
        cases['tree'].write_text(json.dumps(sealed))
        sealed = json.loads(self.seal(packages).read_text())
        sealed['roots'].pop(str(packages[1][1]))
        cases['roots'] = self.tmp / 'bad-roots.json'
        cases['roots'].write_text(json.dumps(sealed))
        for name, path in cases.items():
            with self.subTest(case=name):
                result, out = self.manifest(packages, sealed=path, out=f'library-{name}.json')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(out.exists())

    def test_edited_library_manifest_bypasses(self):
        packages = self.prebuilt()
        _, manifest = self.manifest(packages)
        self.assertEqual(self.decisions(self.library_lean(packages, manifest)[1]), ['miss', 'store'])
        data = json.loads(manifest.read_text())
        data['modules']['SolidCore.Checked'][1] = ['Init']
        manifest.write_text(json.dumps(data, sort_keys=True, separators=(',', ':')))
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])
        self.assertIn('library manifest damaged', result.stderr.decode())

    def test_changed_sealed_manifest_bypasses(self):
        packages = self.prebuilt()
        sealed = self.seal(packages)
        _, manifest = self.manifest(packages, sealed=sealed)
        sealed.write_text(sealed.read_text() + ' ')
        result = self.library_lean(packages, manifest)[1]
        self.assertEqual(self.decisions(result)[:1], ['bypass'])

    # ------------------------------------------------ store maintenance

    def test_promote_copies_verified_entries_only(self):
        first = self.scratch({'A': 'def a := 1\n', 'B': 'def b := 1\n'})
        self.lean(first, 'A')
        self.lean(first, 'B')
        damaged = next(self.store.glob('v1/entries/*/*'))
        (damaged / 'record.json').write_text('{}')
        target = self.tmp / 'target'
        result = subprocess.run([sys.executable, '-IB', str(CACHE), 'promote', str(self.store), str(target)],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn('promoted 1 entries, skipped 1', result.stdout)
        self.assertEqual(len(list(target.glob('v1/entries/*/*'))), 1)

    def test_verify_mode_compiles_and_compares(self):
        first = self.scratch({'A': 'def a := 1\n'})
        self.lean(first, 'A')
        second = self.scratch({'A': 'def a := 1\n'})
        result = self.lean(second, 'A', LEAN_CACHE_VERIFY='1')
        self.assertEqual(self.decisions(result), ['miss', 'verify-ok'])
        self.assertEqual(self.compiles(), 2)


if __name__ == '__main__':
    unittest.main()
