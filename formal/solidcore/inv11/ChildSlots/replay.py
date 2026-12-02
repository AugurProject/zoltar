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
        'SolidCore/Solidity/Interpreter.olean': '3cd86dfccb32f3ecad566db722636bceeae66a0287476b6ec65655d35e689a95',
        'SolidCore/Solidity/Keccak.olean': '103deb5c2716ba532590098f81acef1217e5ae3994455c52f5add62997e6fb14',
        'SolidCore/Solidity/Shared/Account.olean': '038a07f16713d4c54257f3f7c28afa5e02d1fa23e557c3762db185a682f1389b',
        'SolidCore/Solidity/Shared/Word.olean': 'b8362b426c5d20d4e7ae59023f548942b87692e5eace1310044991675ee6c6a0',
        'EvmYul/UInt256.olean': 'b54d36b5924bf525b7e2967f8f87d98f9ef354c315c545d0c1c18297f06e83e6',
        'EvmYul/SpongeHash/Keccak256.olean': '76d83a66c066b99246afb586e59ab4f9a48263be0fd44e27bfe241a6bd09eeb2',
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
        require(path.read_bytes() == pinned, f'Published GrossShare input differs from baseline: {name}')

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
