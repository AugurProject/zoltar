"""Rebuild the pinned QuoteCut dependency closure and run the quote-read checks."""

import filecmp
import hashlib
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
LOWER = runpy.run_path(str(HERE / 'lower.py'))
REV, ROOT = LOWER['REV'], LOWER['ROOT']

SOLIDCORE_REV = 'e35dfa436c3855f16a9ed15d251ec5c640dd4399'
LOWERED = '51d7a27e11f5671cb239971301749245f2b8ab76d1f896ea8a09ac7b646c47ce'
CHECKED = 'a6910fb0a779ff31bda94db55c164613a4149935cfa42a67a673692f4daa7406'
WORD_AXIOMS = {'propext', 'Quot.sound'}
BASE_AXIOMS = WORD_AXIOMS | {'Classical.choice'}
EXACT_AXIOMS = {
    'boolOr_short_circuit': BASE_AXIOMS,
    'Examples.reachable_book': {'propext'},
    'mapping_key_exact': WORD_AXIOMS,
    'packed_field_exact': BASE_AXIOMS,
    'mathMin_exact': WORD_AXIOMS,
    'packedPrefix_rank': BASE_AXIOMS,
    'eval_final_product': BASE_AXIOMS,
    'blocked_returns_zero': BASE_AXIOMS,
    'execute_quoteAt': BASE_AXIOMS,
    'successful_blocked': BASE_AXIOMS,
    'successful_quote': BASE_AXIOMS,
    'successful_cut': BASE_AXIOMS,
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def tool(variable, default):
    path = shutil.which(os.environ.get(variable, default))
    require(path, f'Set {variable} or put {default} on PATH')
    return Path(path).absolute()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def verify_sources(solidcore, expected):
    expected.mkdir()
    with tempfile.TemporaryFile() as archive:
        subprocess.run(['git', 'archive', SOLIDCORE_REV], cwd=solidcore, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(['tar', '-xf', '-'], cwd=expected, stdin=archive, check=True)
    for source in expected.rglob('*'):
        if source.is_file():
            relative = source.relative_to(expected)
            actual = solidcore / relative
            require(actual.is_file() and not actual.is_symlink()
                    and (source.stat().st_mode & 0o100) == (actual.stat().st_mode & 0o100)
                    and filecmp.cmp(source, actual, shallow=False),
                    f'SolidCore source drift: {relative}')
    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=solidcore)
    for name in os.fsdecode(tracked).split('\0'):
        if name:
            require((expected / name).is_file(), f'Unexpected tracked SolidCore file: {name}')


def main():
    lean, solc = tool('LEAN', 'lean'), tool('SOLC', 'solc')
    forge = tool('FORGE', 'forge')
    require(os.environ.get('SOLIDCORE'), 'Set SOLIDCORE to the pinned checkout prepared in README.md')
    solidcore = Path(os.environ['SOLIDCORE']).resolve()
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    require(subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=solidcore, text=True).strip()
            == SOLIDCORE_REV, 'SolidCore revision drift')
    with tempfile.TemporaryDirectory(prefix='inv54-quote-read-') as tmp:
        work = Path(tmp)
        snapshot = work / 'solidcore'
        verify_sources(solidcore, snapshot)
        for line in (HERE / 'lowering-inputs.sha256').read_text().splitlines():
            digest, path = line.split()
            require(sha((snapshot / path).read_bytes()) == digest, f'SolidCore lowering input drift: {path}')
        env = dict(os.environ, PATH=f'{lean.parent}{os.pathsep}{os.environ["PATH"]}')
        lake = lean.with_name('lake')
        subprocess.run([lake, 'build', 'SolidCore.Solidity.Checked'], cwd=solidcore, env=env, check=True)
        lean_path = subprocess.check_output([lake, 'env', 'printenv', 'LEAN_PATH'],
                                            cwd=solidcore, env=env, text=True).strip()

        stage = work / 'pinned'
        stage.mkdir()
        with (work / 'pinned.tar').open('wb') as archive:
            subprocess.run(['git', 'archive', REV, 'formal/solidcore', 'solidity/contracts',
                            'docs/reference/invariants.html'], cwd=ROOT, stdout=archive, check=True)
        subprocess.run(['tar', '-xf', work / 'pinned.tar', '-C', stage], check=True)
        PR3.overlay(stage, ROOT)
        core = stage / 'formal/solidcore'
        previous = runpy.run_path(str(core / 'inv18/check.py'))
        close = runpy.run_path(str(core / 'inv20/ClosingRead/replay.py'))
        published = runpy.run_path(str(core / 'inv20/bind_source.py'))
        # The source inputs here are already authenticated by the pinned Git object.
        # QuoteCut's older driver additionally checks the full INV-20 catalogue.
        sources = {}
        for line in (core / 'inv20/ClosingRead/inputs.sha256').read_text().splitlines():
            _, path = line.split()
            if path.endswith('.sol'):
                sources[path.removeprefix('solidity/')] = {'content': (stage / path).read_text()}
        source, constants = close['definitions'](sources, published)

        build = work / 'build'
        build.mkdir()
        env['LEAN_PATH'] = f'{build}{os.pathsep}{lean_path}'
        reported = {}

        def check(name, source_text, compile_module=True):
            staged = build / f'{name}.lean'
            staged.write_text(source_text)
            args = [lean, '-DwarningAsError=true']
            if compile_module:
                args.extend(['-o', f'{name}.olean'])
            result = subprocess.run([*args, staged.name], cwd=build, env=env, text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
            require(result.returncode == 0, f'{name}:\n{result.stdout}')
            roots = [line.split()[2] for line in source_text.splitlines()
                     if line.startswith('#print axioms ')]
            reports = previous['AUDIT'].findall(result.stdout)
            require(len(roots) == len(reports) and all(
                actual == expected or actual.endswith('.' + expected)
                for expected, (actual, _) in zip(roots, reports)),
                f'{name}: axiom report coverage mismatch')
            for root, axioms in reports:
                actual = set(axioms.split(', ')) if axioms else set()
                require(actual <= BASE_AXIOMS, f'{root}: unexpected axioms {actual}')
                if root.startswith('Inv54.QuoteRead.'):
                    reported[root.removeprefix('Inv54.QuoteRead.')] = actual
            return result.stdout

        check('Inv20Source', source)
        check('CloseConstants', constants)
        groups = (*previous['PREREQUISITES'], (core / 'inv18', previous['MODULES']),
                  (core / 'inv18', ('PublicHistory/PublicHistory',)),
                  (core / 'inv54', ('ClosingRead/Inv54ClosingRead', 'Finalization/Inv54Finalization')),
                  (core, ('inv20/Inv20', 'inv28/Inv28', 'inv20/ClosingRead/Proof',
                          'inv18/CommittedClose/Inv18CommittedClose',
                          'inv54/CommittedHistory/Inv54CommittedHistory',
                          'inv54/QuoteCut/Inv54QuoteCut')))
        for directory, modules in groups:
            for module in modules:
                path = directory / f'{module}.lean'
                check(path.stem, path.read_text())

        generated = work / 'QuoteReadGenerated.lean'
        LOWER['generate'](snapshot, solc, forge, generated, core)
        require(sha(generated.read_bytes()) == LOWERED, 'Generated quote slice drift')
        check(generated.stem, generated.read_text())
        check('QuoteReadModel', (HERE / 'QuoteReadModel.lean').read_text())
        binding = check('QuoteReadBinding', (HERE / 'QuoteReadBinding.lean').read_text(), False)
        require(sha(binding.encode()) == CHECKED, 'Typed quote body, internal table or storage metadata drift')
        check('QuoteRead', (HERE / 'QuoteRead.lean').read_text())
        print(check('QuoteReadExamples', (HERE / 'QuoteReadExamples.lean').read_text(), False), end='')
        require(reported == EXACT_AXIOMS, f'QuoteRead axiom mismatch: {reported}')
        print(f'PASS: pinned lowering, typed body, focused execution and {len(reported)} exact axiom checks')


if __name__ == '__main__':
    main()
