"""Rebuild pinned QuoteRead and PrefixExecution dependencies and audit QuoteWrapper."""

import os
import re
from pathlib import Path
import runpy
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
ROOT = HERE.parents[3]
BASELINE = 'd95e6068358499b10bf2710a4b89149ac7678b1f'
PREFIX_MODULES = (
    'PrefixLoop', 'PrefixOperands', 'PrefixStorage', 'PrefixCode', 'PrefixReturn',
    'PrefixBefore', 'PrefixBridge', 'PrefixIteration', 'PrefixShapes', 'PrefixBinding',
)
WORD_AXIOMS = {'propext', 'Quot.sound'}
BASE_AXIOMS = WORD_AXIOMS | {'Classical.choice'}
# Lean 4.36 replaces Lean.ofReduceBool/Lean.trustCompiler with per-proof certificate axioms named
# `<owner>._native.native_decide.ax_<n>_<m>`. Each native root must use exactly its expected owners.
# A private owner from another module prints with a trailing `✝`. Owners are checked exactly per root.
CERTIFICATE = re.compile(r'(Inv54\.[\w.]+?)\._native\.native_decide\.ax_\d+_\d+✝?')
BINDING = {'Inv54.PrefixExecution.checked_binding', 'Inv54.PrefixExecution.checked_present'}
WRAPPER = BINDING | {'Inv54.QuoteWrapper.checked_wrapper_binding'}
MIN = {'Inv54.PrefixExecution.checked_present', 'Inv54.QuoteWrapper.checked_min_binding'}
NATIVE_OWNERS = {
    'Inv54.PrefixExecution.checked_binding': BINDING,
    'Inv54.PrefixExecution.prefixBridge_of_represents': BINDING,
    'Inv54.QuoteWrapper.checked_wrapper_binding': WRAPPER,
    'Inv54.QuoteWrapper.checked_min_binding': MIN,
    'Inv54.QuoteWrapper.abi_return_of_represents': WRAPPER | MIN,
    'Inv54.QuoteWrapper.abi_return_at_cut': WRAPPER | MIN,
}
NATIVE_AXIOMS = BASE_AXIOMS
EXACT_AXIOMS = {
    'Inv54.PrefixExecution.checked_binding': NATIVE_AXIOMS,
    'Inv54.PrefixExecution.prefixBridge_of_represents': NATIVE_AXIOMS,
    'Inv54.QuoteWrapper.checked_wrapper_binding': NATIVE_AXIOMS,
    'Inv54.QuoteWrapper.checked_min_binding': NATIVE_AXIOMS,
    'Inv54.QuoteWrapper.reached_prefix_block': BASE_AXIOMS,
    'Inv54.QuoteWrapper.observed_of_stages': BASE_AXIOMS,
    'Inv54.QuoteWrapper.abi_return_of_represents': NATIVE_AXIOMS,
    'Inv54.QuoteWrapper.abi_return_at_cut': NATIVE_AXIOMS,
}


def archive(revision, stage, *paths):
    stage.mkdir()
    with tempfile.TemporaryFile() as tar:
        subprocess.run(['git', 'archive', revision, *paths], cwd=ROOT, stdout=tar, check=True)
        tar.seek(0)
        subprocess.run(['tar', '-xf', '-', '-C', stage], stdin=tar, check=True)
    PR3.overlay(stage, ROOT)


def main():
    with tempfile.TemporaryDirectory(prefix='inv54-quote-wrapper-') as tmp:
        work = Path(tmp)
        published = work / 'published'
        quote_read = Path('formal/solidcore/inv54/QuoteRead')
        prefix = quote_read.with_name('PrefixExecution')
        archive(BASELINE, published, quote_read, prefix)
        # The verifier and adapter import paths follow the compiler pin. Lean
        # proof inputs and their expected outputs come from the published sources.
        driver = runpy.run_path(str(ROOT / quote_read / 'replay.py'))
        lower = driver['LOWER']
        require = driver['require']
        lean, solc, forge = (driver['tool'](name, name.lower()) for name in ('LEAN', 'SOLC', 'FORGE'))
        require('SOLIDCORE' in os.environ, 'Set SOLIDCORE to the pinned checkout prepared in README.md')
        solidcore = Path(os.environ['SOLIDCORE']).resolve()
        require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
                'Expected Lean 4.36.0')
        require(subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=solidcore, text=True).strip()
                == driver['SOLIDCORE_REV'], 'SolidCore revision drift')
        snapshot = work / 'solidcore'
        driver['verify_sources'](solidcore, snapshot)
        for line in (ROOT / quote_read / 'lowering-inputs.sha256').read_text().splitlines():
            digest, path = line.split()
            require(driver['sha']((snapshot / path).read_bytes()) == digest, f'SolidCore input drift: {path}')
        env = dict(os.environ, PATH=f'{lean.parent}{os.pathsep}{os.environ["PATH"]}')
        lake = lean.with_name('lake')
        subprocess.run([lake, 'build', 'SolidCore.Solidity.Checked'], cwd=solidcore, env=env, check=True)
        lean_path = subprocess.check_output([lake, 'env', 'printenv', 'LEAN_PATH'],
                                            cwd=solidcore, env=env, text=True).strip()
        stage = work / 'quote-cut-source'
        archive(driver['REV'], stage, 'formal/solidcore', 'solidity/contracts', 'docs/reference/invariants.html')
        core = stage / 'formal/solidcore'
        public = runpy.run_path(str(core / 'inv18/check.py'))
        close = runpy.run_path(str(core / 'inv20/ClosingRead/replay.py'))
        bind = runpy.run_path(str(core / 'inv20/bind_source.py'))
        sources = {}
        for line in (core / 'inv20/ClosingRead/inputs.sha256').read_text().splitlines():
            _, path = line.split()
            if path.endswith('.sol'):
                sources[path.removeprefix('solidity/')] = {'content': (stage / path).read_text()}
        source, constants = close['definitions'](sources, bind)
        build = work / 'build'
        build.mkdir()
        env['LEAN_PATH'] = f'{build}{os.pathsep}{lean_path}'

        audited = set()

        def check(name, source_text, *, compile_module=True):
            staged = build / f'{name}.lean'
            staged.write_text(source_text)
            args = [lean, '-s', '131072', '-DwarningAsError=true']
            if compile_module:
                args.extend(['-o', f'{name}.olean'])
            result = subprocess.run([*args, staged.name], cwd=build, env=env, text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
            require(result.returncode == 0, f'{name}:\n{result.stdout}')
            roots = [line.split()[2] for line in source_text.splitlines() if line.startswith('#print axioms ')]
            reports = public['AUDIT'].findall(result.stdout)
            require(len(roots) == len(reports), f'{name}: axiom report coverage mismatch')
            for root, (actual, axioms) in zip(roots, reports):
                require(actual == root or actual.endswith('.' + root), f'{name}: unexpected report {actual}')
                used = {axiom.strip() for axiom in axioms.split(',')} if axioms else set()
                certificates = {axiom for axiom in used if actual in NATIVE_OWNERS and CERTIFICATE.fullmatch(axiom)}
                owners = {CERTIFICATE.fullmatch(axiom).group(1) for axiom in certificates}
                used -= certificates
                require(owners == NATIVE_OWNERS.get(actual, set()),
                        f'{actual}: certificate owners drift: {sorted(owners)}')
                if actual in EXACT_AXIOMS:
                    require(used == EXACT_AXIOMS[actual], f'{actual}: axiom set drift: {used}')
                else:
                    require(used <= BASE_AXIOMS, f'{actual}: unexpected axioms {used}')
                audited.add(actual)
            return result.stdout

        check('Inv20Source', source)
        check('CloseConstants', constants)
        groups = (*public['PREREQUISITES'], (core / 'inv18', public['MODULES']),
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
        lower['generate'](snapshot, solc, forge, generated, core)
        require(driver['sha'](generated.read_bytes()) == driver['LOWERED'], 'Generated quote slice drift')
        check(generated.stem, generated.read_text())
        for name in ('QuoteReadModel', 'QuoteReadBinding', 'QuoteRead'):
            binding = check(name, (published / quote_read / f'{name}.lean').read_text(),
                            compile_module=name != 'QuoteReadBinding')
            if name == 'QuoteReadBinding':
                require(driver['sha'](binding.encode()) == driver['CHECKED'], 'Typed quote slice drift')
        for name in PREFIX_MODULES:
            print(check(name, (published / prefix / f'{name}.lean').read_text()), end='')
        # PR3 decodes calldata through private SolidCore helpers; INV-48 names them and proves the plain case.
        check('Inv48AbiPointers', (ROOT / 'formal/solidcore/inv48/Inv48AbiPointers.lean').read_text())
        for name in ('QuoteWrapperABI', 'QuoteWrapperEntry', 'QuoteWrapperStorage', 'QuoteWrapperControl',
                     'QuoteWrapperBody', 'QuoteWrapperArithmetic', 'QuoteWrapperPrefix', 'QuoteWrapperMath',
                     'QuoteWrapperMin', 'QuoteWrapperBridge', 'QuoteWrapperBinding',
                     'QuoteWrapperReached', 'QuoteWrapperPublic', 'QuoteWrapperCut'):
            print(check(name, (HERE / f'{name}.lean').read_text()), end='')
        require(EXACT_AXIOMS.keys() <= audited, f'Missing axiom reports: {EXACT_AXIOMS.keys() - audited}')
        print('PASS: pinned QuoteRead, PrefixExecution and QuoteWrapper replay and axiom checks')


if __name__ == '__main__':
    main()
