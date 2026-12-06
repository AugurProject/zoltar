"""Rebuild the focused INV-03 proof closure and check exact axiom sets."""

import argparse
from graphlib import TopologicalSorter
from hashlib import sha256
import os
from pathlib import Path
import re
from shutil import which
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = '6cbd126b8c'
SOLIDCORE = 'formal/solidcore'
MODEL_HASHES = {
    'Inv27Generated': '32ea02e75462d9c70f384baf12963f3baa6730d83c5b8b0d42c739513ca7fbe7',
    'Inv32Generated': '0a1477df4ed513ea75dd46168e43b988174cedfb2ed8a09649e2a483cef0734f',
}
KERNEL = {'propext', 'Classical.choice', 'Quot.sound'}
EXPECTED = {
    'Caps': {
        'Inv03.OperandCaps.credit_le_added': KERNEL,
        'Inv03.OperandCaps.BookHistory.accounting': KERNEL,
        'Inv03.OperandCaps.operand_caps': KERNEL,
    },
    'Dominance': {name: KERNEL for name in
                  ('Inv03.OperandCaps.Snapshot.bounds', 'Inv03.OperandCaps.Total.bound')},
    'StreamBudget': {
        'Inv03.OperandCaps.normalized_cover': {'propext'},
        'Inv03.OperandCaps.materialized_cover': KERNEL,
        'Inv03.OperandCaps.redeemed_cover': {'propext', 'Quot.sound'},
        'Inv03.OperandCaps.Modes.interval': KERNEL,
        'Inv03.OperandCaps.read_cover': KERNEL,
        'Inv03.OperandCaps.Row.sound': KERNEL,
    },
    'Quote': {name: KERNEL | {'Lean.ofReduceBool', 'Lean.trustCompiler'} for name in
              ('Inv03.OperandCaps.quote', 'Inv03.OperandCaps.snapshot_quote')},
}


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def sources(models):
    paths = git('ls-tree', '-r', '--name-only', BASELINE, '--',
                f'{SOLIDCORE}/inv03', f'{SOLIDCORE}/inv32').decode().splitlines()
    modules = {Path(path).stem: path for path in paths if path.endswith('.lean')}

    def read(module):
        if module in ('Caps', 'Dominance', 'StreamBudget', 'Quote'):
            return (HERE / f'{module}.lean').read_bytes()
        if module in MODEL_HASHES:
            path = models / f'{module}.lean'
            data = path.read_bytes()
            if sha256(data).hexdigest() != MODEL_HASHES[module]:
                raise SystemExit(f'Published model digest mismatch: {path}')
            return data
        return PR3.build_bytes(modules[module], git('show', f'{BASELINE}:{modules[module]}'), REPO)

    return read


def audit(module, output):
    expected = EXPECTED[module].copy()
    report = re.compile(r"'([^']+)' depends on axioms: \[(.*?)\]\s*", re.DOTALL)
    offset = 0
    while offset < len(output):
        match = report.match(output, offset)
        if not match:
            raise SystemExit(f'Unexpected Lean output: {output[offset:]}')
        name, axioms = match.groups()
        actual = {axiom.strip() for axiom in axioms.split(',')}
        if expected.pop(name, None) != actual:
            raise SystemExit(f'Unexpected axiom report: {match.group().strip()}')
        print(match.group().strip(), flush=True)
        offset = match.end()
    if expected:
        raise SystemExit(f'Missing axiom reports: {sorted(expected)}')


def replay(models, lean):
    executable = which(lean)
    if executable is None:
        raise SystemExit(f'Lean executable not found: {lean}')
    lean = Path(executable).absolute()
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit(f'Expected Lean 4.36.0, got {version.strip()}')

    read = sources(models)
    graph = TopologicalSorter()
    inputs = {}

    def include(module):
        if module in inputs or module == 'Lean' or module.startswith(('SolidCore.', 'Mathlib.', 'Std.')):
            return
        data = read(module)
        inputs[module] = data
        imports = [dep for line in data.decode().splitlines() if line.startswith('import ')
                   for dep in line.split()[1:]]
        local = [dep for dep in imports if dep != 'Lean'
                 and not dep.startswith(('SolidCore.', 'Mathlib.', 'Std.'))]
        graph.add(module, *local)
        for dep in local:
            include(dep)

    include('Quote')
    with TemporaryDirectory(prefix='inv03-operand-caps-') as tmp:
        env = {**os.environ, 'LEAN_PATH': os.pathsep.join(
            filter(None, [tmp, os.environ.get('LEAN_PATH')]))}
        for module in graph.static_order():
            print(module, flush=True)
            source = Path(tmp) / f'{module}.lean'
            source.write_bytes(inputs[module])
            command = [lean, '-s', '131072', '-o', f'{module}.olean', source.name]
            if module in EXPECTED:
                command.insert(1, '-DwarningAsError=true')
                result = subprocess.run(command, cwd=tmp, env=env, text=True, stdout=subprocess.PIPE)
                if result.returncode:
                    raise SystemExit(result.stdout)
                audit(module, result.stdout)
            else:
                subprocess.run(command, cwd=tmp, env=env, check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('models', type=Path, help='directory containing the two pinned generated Lean inputs')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    replay(args.models, args.lean)
