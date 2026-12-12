"""Replay the source-bound INV-11 child slot projection and audit its axioms."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import runpy
import shutil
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
BASELINE = '62fe9e7f1b0c558404bf40e590773a0c80cd72fc'
THEOREMS = {
    'prepare_counters', 'provenance', 'prepared_owner', 'prepare_keeps_owner',
    'foreign_step_frame', 'projection', 'fresh_slot_zero', 'clean_before_choices',
    'native_gross_share', 'example_separation', 'interleaved_example', 'native_key_example',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def resolve(command):
    return str(Path(shutil.which(command) or command).absolute())


def verify_key_modules(search_paths):
    pins = {
        'SolidCore/Solidity/Interpreter.olean': '29d8b888a1764fd2793da6a748d25111f5014a8c37fb5cbe0fdbad3c15b012d2',
        'SolidCore/Solidity/Keccak.olean': 'e8830a7d66557b580efcbd7406cbcdb58d340ff76df94d226320d2ae9487eb21',
        'SolidCore/Solidity/Shared/Account.olean': '8539323bd66287eaee1a183d850c7d6ac1bbf45134a9c7fc0e83983163991eba',
        'SolidCore/Solidity/Shared/Word.olean': '275b55b7740bb96244c8dab3abe1cc12f35c607839ae574b619a2df7a6c6f8d3',
        'EvmYul/UInt256.olean': '4b0bc0cf52ce29e0193912b695ecfe97505533d0e9dfbb9d9800f0a99edaa038',
        'EvmYul/SpongeHash/Keccak256.olean': '87aec3336fd668bfc8e4195b10f5a5eb5b03004caa6a04a36b45c5c772bfbc5c',
    }
    for module, digest in pins.items():
        resolved = next((root / module for root in search_paths if (root / module).is_file()), None)
        require(resolved is not None and sha256(resolved.read_bytes()).hexdigest() == digest,
                f'Native child-key module differs from pinned build: {module}')


def replay(solc, lean, solidcore, work):
    published = HERE.parent / 'GrossShare'
    for name in ('GrossShare.lean', 'replay.py', 'imports.sha256'):
        path = published / name
        pinned = subprocess.check_output(
            ['git', 'show', f'{BASELINE}:{path.relative_to(REPO).as_posix()}'], cwd=REPO)
        require(PR3.matches(path, pinned, path.read_bytes(), REPO),
                f'Published GrossShare input differs from baseline: {name}')

    gross = runpy.run_path(str(published / 'replay.py'))
    # The published replay checks the complete Solidity input set by Git blob
    # identity. Use this package's baseline, including its non-choose writers.
    gross['replay'].__globals__['BASELINE'] = BASELINE
    gross['replay'](solc, lean, work)

    build = solidcore / '.lake/build/lib/lean'
    packages = sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))
    search_paths = [work, build, *packages]
    verify_key_modules(search_paths)
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, search_paths)))
    env.pop('LEAN_SRC_PATH', None)
    shutil.copyfile(HERE / 'ChildSlots.lean', work / 'ChildSlots.lean')
    command = [lean, '-DwarningAsError=true']
    subprocess.run([*command, '-o', 'GrossShare.olean', 'GrossShare.lean'],
                   cwd=work, env=env, check=True, stdout=subprocess.DEVNULL)
    proof = subprocess.run([*command, 'ChildSlots.lean'], cwd=work, env=env,
                           stdout=subprocess.PIPE, text=True)
    print(proof.stdout, end='')
    require(proof.returncode == 0, 'ChildSlots Lean check failed')

    pending = set(THEOREMS)
    for line in proof.stdout.splitlines():
        report = re.fullmatch(
            r"'Inv11\.ChildSlots\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        require(report is not None, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= gross['FOUNDATIONS']),
                f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solidcore', type=Path, required=True, help='Built SolidCore Lake checkout')
    args = parser.parse_args()
    # Resolve Elan in the repository before changing to the replay directory.
    prefix = subprocess.check_output([resolve(args.lean), '--print-prefix'], cwd=REPO, text=True)
    lean = str(Path(prefix.strip()) / 'bin/lean')
    with TemporaryDirectory(prefix='inv11-child-slots-') as tmp:
        replay(resolve(args.solc), lean, args.solidcore.resolve(), Path(tmp))
    print('INV-11 child slot source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
