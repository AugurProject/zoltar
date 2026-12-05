"""Price a finite covering of the production feed's ordinary slot paths."""
import argparse
import hashlib
import json
import os
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
spec = spec_from_file_location('window', HERE.parent / 'ProductionWindow' / 'replay.py')
window = module_from_spec(spec)
spec.loader.exec_module(window)

# Each basic block in these ranges is entered at most once per slot, except
# the allocation helper (twice) and the storage-bytes loop (16 body iterations).
# Charging both sides of mutually exclusive normal branches gives an upper bound.
SLOT = [
    (15997, 16001, 1), (15884, 15936, 1), (10680, 10704, 1),
    (16750, 16781, 1), (16002, 16095, 1), (10705, 10730, 1), (10751, 10760, 1),
    (16653, 16666, 1), (16667, 16674, 17), (16675, 16690, 1),
    (16691, 16718, 16), (16719, 16749, 1), (16305, 16652, 1),
    (16096, 16179, 1), (12317, 12352, 1), (10137, 10171, 2),
]
ENTRY = [(15739, 15883, 1), (9976, 9991, 1), (11740, 11775, 1),
         (16792, 16849, 1), (10137, 10171, 1)]
GETTER = [(0, 14, 1), (18, 566, 1), (3512, 3576, 1), (11385, 11406, 1)]
SKIP_EVENT = [(15937, 15996, 1)]
EXIT = [(15997, 16001, 1), (15884, 15893, 1), (16782, 16791, 1),
        (12689, 12695, 1), (12649, 12665, 1), (4053, 4054, 1)]
RECOVERY = [(11134, 11221, 1), (10761, 10780, 1)]
# SHA3 inputs are at most two words. MCOPY copies at most 16 words. Count
# all storage reads as cold, including repeated reads and the array-length check.
# SSTORE is conservatively priced as cold zero-to-nonzero, ignoring refunds.
TARIFF = {**window.COST, 0x00: 0, 0x14: 3, 0x1c: 3, 0x1a: 3,
          0x12: 3, 0x20: 42, 0x30: 2, 0x34: 2, 0x35: 3, 0x36: 2,
          0x3b: 2600, 0x3c: 2606, 0xfa: 2600, 0xf3: 0, 0x42: 2, 0x54: 2100, 0x55: 22100,
          0x5a: 2, 0x5e: 3 + 3 * 16, 0xa2: 375 + 2 * 375 + 8 * 160}


def compile_getter(solc):
    source = 'contracts/statoblast/SecurityPool.sol'
    js = """import {loadContractSources, createMainCompilerSources, mainCompilerSettings}
    from './solidity/ts/compile.ts'
    console.log(JSON.stringify({sources:Object.fromEntries(createMainCompilerSources(
      await loadContractSources())),settings:mainCompilerSettings}))"""
    config = json.loads(subprocess.check_output(['bun', '-e', js], cwd=window.ROOT))
    config['settings']['outputSelection'] = {source: {'SecurityPool': [
        'irOptimized', 'evm.deployedBytecode.object', 'evm.deployedBytecode.immutableReferences']}}
    request = {'language': 'Solidity', 'settings': config['settings'],
               'sources': {k: {'content': v} for k, v in config['sources'].items()}}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request).encode()))
    pool = result['contracts'][source]['SecurityPool']
    code = bytes.fromhex(pool['evm']['deployedBytecode']['object'])
    assert hashlib.sha256(code).hexdigest() == '666fbdfbc6d90440a08b6f75c6174a683d0156a26f5f6d1b22d665d91b6c8cc1'
    branch = pool['irOptimized'].split('case 0xcccb6870', 1)[1].split('case ', 1)[0]
    assert 'sload(' in branch and 'keccak256(' in branch and 'return(' in branch
    return pool


def cover(artifact, ranges, permitted_patches=()):
    deployed = artifact['evm']['deployedBytecode']
    code = bytes.fromhex(deployed['object'])
    starts = set()
    pc = 0
    while pc < len(code):
        starts.add(pc)
        op = code[pc]
        pc += 1 + (op - 0x5f if 0x60 <= op <= 0x7f else 0)
    total = 0
    for lo, hi, count in ranges:
        assert lo in starts and hi in starts
        for refs in deployed['immutableReferences'].values():
            for ref in refs:
                if not (ref['start'] + ref['length'] <= lo or ref['start'] > hi):
                    assert (ref['start'], ref['length']) in permitted_patches
                    assert code[ref['start'] - 1] == 0x7f and ref['length'] == 32
        total += count * sum(TARIFF[code[p]] for p in starts if lo <= p <= hi)
    return total


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    artifact, file_id, source = window.compile_feed(args.solc)
    assert window.check(artifact, file_id, source) == (209, 2276, 2472)
    item, skip, finish, recovery = [cover(artifact, x) for x in (SLOT, SKIP_EVENT, EXIT, RECOVERY)]
    results = {'slotGas': item, 'skipEvent': skip, 'finishGas': finish, 'recoveryGas': recovery}
    results['entryGas'] = cover(artifact, ENTRY, ((15806, 32),))
    results['getterGas'] = cover(compile_getter(args.solc), GETTER)
    print(results, flush=True)
    proof = (HERE / 'Batch.lean').read_text()
    for name, value in results.items():
        assert f'def {name} : Nat := {value}\n' in proof
    with tempfile.TemporaryDirectory() as work:
        subprocess.run([args.lean, '-o', str(Path(work) / 'Window.olean'), 'Window.lean'],
                       cwd=HERE.parent / 'ProductionWindow', check=True)
        lean = subprocess.run([args.lean, '-o', str(Path(work) / 'Batch.olean'), 'Batch.lean'], cwd=HERE, text=True, capture_output=True,
                              env={**os.environ, 'LEAN_PATH': work})
        print(lean.stdout + lean.stderr, end='')
        lean.check_returncode()
        assert 'sorryAx' not in lean.stdout and 'warning:' not in lean.stdout
        for theorem in ('admittedEntry', 'longSchedule', 'smallSchedule', 'laterGuard',
                        'dispatchFromEntry', 'getterForwarding', 'entryExpansion', 'wholeLoop',
                        'finish', 'slotExpansion', 'slotWords'):
            assert f"'BatchWindow.{theorem}'" in lean.stdout

        reserve = subprocess.run([args.lean, '-DwarningAsError=true', 'Reserve.lean'], cwd=HERE,
                                 env={**os.environ, 'LEAN_PATH': work}, text=True,
                                 capture_output=True, check=True)
        print(reserve.stdout, end='')
        expected = [f"'BatchWindow.{name}' depends on axioms: [propext, Quot.sound]"
                    for name in ('finalSlotCheck', 'reserveLoop', 'registeredReserve', 'afterPrefix')]
        expected.append("'BatchWindow.prefixProgress' depends on axioms: [propext, Classical.choice, Quot.sound]")
        assert reserve.stdout.splitlines() == expected
