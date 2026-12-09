#!/usr/bin/env python3
"""Bind the handwritten mutation projection to current typed Solidity bodies."""

import argparse
from hashlib import sha256
import importlib.util
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
FUNCTIONS = {
    'CommitmentTree': (
        '_before', '_refresh', '_branch', '_insert', '_attach', '_detach',
        '_repair', '_balance', '_rotateLeft', '_rotateRight', '_push',
        '_addFees', '_touch',
    ),
    'CommitmentIndex': (
        'requestRetirement', '_assignRetirementOrder', '_syncReservation', '_currentRoot',
    ),
}


def existing_checker():
    spec = importlib.util.spec_from_file_location('inv09_check', HERE.parent / 'check.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.BASELINE = BASELINE
    return module


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    parser.add_argument('--imports', type=Path,
                        help='Directory with previously checked INV-09 import objects')
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    base = existing_checker()
    if b'Version: 0.8.39+' not in base.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in base.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')

    projection = base.Projection(*base.production(solc))
    actual = []
    for contract, names in FUNCTIONS.items():
        for name in names:
            body = projection.source(projection.body(contract, name))
            actual.append(f'{sha256(body.encode()).hexdigest()}  {contract}.{name}')
    expected = (HERE / 'source-bodies.sha256').read_text().splitlines()
    if actual != expected:
        raise SystemExit('Mutation source body drift:\n' + '\n'.join(
            row for row in actual if row not in expected))
    print(f'Checked {len(actual)} mutation bodies against the source binding')
    source = projection.generate()

    with TemporaryDirectory(prefix='inv09-mutation-') as tmp:
        build = Path(tmp)
        imports = args.imports.resolve() if args.imports else build
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (build, imports))))

        def check(module, output=None):
            command = [lean, '-DwarningAsError=true', '--root=' + str(module.parent)]
            if output is not None:
                command.extend(['-o', output])
            subprocess.run([*command, module], env=env, check=True)

        if args.imports is None:
            generated = build / 'CurrentSource.lean'
            generated.write_text(source)
            for name in ('Word', 'CurrentSource', 'Path', 'Eligibility', 'Cursor', 'Completion'):
                module = generated if name == 'CurrentSource' else HERE.parent / f'{name}.lean'
                check(module, build / f'{name}.olean')
        check(HERE / 'Frame.lean', build / 'Frame.olean')
        check(HERE / 'Audit.lean')


if __name__ == '__main__':
    main()
