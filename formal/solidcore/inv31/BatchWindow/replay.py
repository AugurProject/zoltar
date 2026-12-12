"""Price the production feed's ordinary slot, entry and exit paths by exhaustive path search."""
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
spec = spec_from_file_location('paths', HERE / 'paths.py')
paths = module_from_spec(spec)
spec.loader.exec_module(paths)

# Cut points in the production feed runtime (window.DIGEST).
ENTRY_GAS = 16417          # batch-entry gasleft()
LOOP = 16539               # loop header: index < batch.operations.length
STORAGE_LOOP = 16907       # 32-byte storage-word copy of operation.data into the ABI buffer
GUARD_GAS = window.GUARD   # per-operation gasleft()
EVENT = window.LOG         # ReportOperationAttempted
SLOT = EVENT + 1           # index++ after the attempt event
EXIT = 17036               # _executeReportOperations returns after the loop
# Internal calls: (call-site PUSH of the callee, callee entry, continuation after return).
EXECUTE = (13300, 0x4006, 13304)        # _completeReport -> _executeReportOperations
SETTLE = (4047, 0x32af, 4051)           # settleReport -> _completeReport, then RETURN
RECOVER = (11854, 0x32af, 11858)        # recoverReport -> _completeReport
RECOVER_CALLERS = ((4164, 0x2d73, 4168), (5305, 0x2d73, 4168))  # both reach RETURN at 4168
# A 512-byte payload copies 16 storage words, so the copy loop's condition runs at most 17 times.
LOOPS = {STORAGE_LOOP: 17}
# SHA3 inputs are at most two words. MCOPY copies at most 16 words. Count
# all storage reads as cold, including repeated reads and the array-length check.
# SSTORE is conservatively priced as cold zero-to-nonzero, ignoring refunds.
TARIFF = {**window.COST, 0x00: 0, 0x14: 3, 0x1c: 3, 0x1a: 3,
          0x12: 3, 0x20: 42, 0x30: 2, 0x34: 2, 0x35: 3, 0x36: 2,
          0x3b: 2600, 0x3c: 2606, 0xfa: 2600, 0xf3: 0, 0x42: 2, 0x54: 2100, 0x55: 22100,
          0x5a: 2, 0x5e: 3 + 3 * 16, 0xa2: 375 + 2 * 375 + 8 * 160}
GETTER = bytes.fromhex('cccb6870') + (1).to_bytes(32, 'big')  # capitalLedger(uint248)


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
    assert hashlib.sha256(code).hexdigest() == '2ddbb975575f1fbf3335bdfb0703f0b5edc450d230c02693e40f043176da1300'
    branch = pool['irOptimized'].split('case 0xcccb6870', 1)[1].split('case ', 1)[0]
    assert 'sload(keccak256(_2,64))' in ''.join(branch.split()) and 'return(memPos_25, 32)' in branch
    return pool


def code_of(artifact):
    return bytes.fromhex(artifact['evm']['deployedBytecode']['object'])


def check_cuts(artifact, file_id, source):
    """Bind every cut point to the compiled control flow and the Solidity source map."""
    code = code_of(artifact)
    ins = paths.decode(code)
    mapped = {}
    data = source.encode()
    fields = [''] * 5
    pc = 0
    for entry in artifact['evm']['deployedBytecode']['sourceMap'].split(';'):
        for index, field in enumerate(entry.split(':')):
            if field:
                fields[index] = field
        start, length = int(fields[0]), int(fields[1])
        text = data[start:start + length].decode(errors='replace') if int(fields[2]) == file_id else ''
        mapped[pc] = (text, fields[3])
        pc = ins[pc][2]
    assert ins[ENTRY_GAS][0] == ins[GUARD_GAS][0] == 0x5a
    assert mapped[ENTRY_GAS][0] == mapped[GUARD_GAS][0] == 'gasleft()'
    assert ins[EVENT][0] == 0xa4 and mapped[EVENT][0].startswith('ReportOperationAttempted(')
    assert mapped[LOOP][0] == 'index++' and ins[LOOP + 2][0] == 0x54
    assert [pc for pc in ins if ins[pc][0] == 0x5a and mapped.get(pc, ('',))[0] == 'gasleft()'] == [ENTRY_GAS, GUARD_GAS]
    assert [pc for pc in ins if ins[pc][0] == 0xa4 and mapped.get(pc, ('',))[0].startswith('ReportOperationAttempted(')] == [EVENT]
    entries = {0x4006: 'function _executeReportOperations(', 0x32af: 'function _completeReport(',
               0x2d73: 'function recoverReport('}
    for target, name in entries.items():
        assert ins[target][0] == 0x5b and mapped[target][0].startswith(name), name
        callers = [pc for pc in ins if ins[pc][:2] == (0x61, target)]
        expected = [site for site, callee, _ in (EXECUTE, SETTLE, RECOVER, *RECOVER_CALLERS) if callee == target]
        assert callers == expected, (name, callers)
    for site, target, continuation in (EXECUTE, SETTLE, RECOVER, *RECOVER_CALLERS):
        jump = ins[site][2]
        assert ins[jump][0] == 0x56 and mapped[jump][1] == 'i' and ins[continuation][0] == 0x5b
    # Each call pushes its continuation before the callee address.
    assert ins[13282][:2] == (0x61, EXECUTE[2]) and ins[4043][:2] == (0x61, SETTLE[2])
    assert ins[4159][:2] == ins[5299][:2] == (0x61, 4168)
    # The recovery call site's continuation was pushed by recoverReport's body.
    assert any(ins[pc][:2] == (0x61, RECOVER[2]) for pc in ins if 11635 <= pc < RECOVER[0])
    assert ins[EXIT][0] == 0x56 and mapped[EXIT][1] == 'o' and mapped[EXIT][0].startswith('function _executeReportOperations(')
    assert ins[4168][0] == 0x5b and ins[4170][0] == 0xf3 and ins[4054][0] == 0xf3


def price(artifact, start, ends, tariff=TARIFF, **options):
    best, _ = paths.explore(code_of(artifact), start, ends, tariff, loops=LOOPS, **options)
    seen = paths.explore.seen
    for refs in artifact['evm']['deployedBytecode']['immutableReferences'].values():
        for ref in refs:
            assert not any(ref['start'] <= pc < ref['start'] + ref['length'] for pc in seen)
    code = code_of(artifact)
    for pc in seen:
        if code[pc] == 0x39:  # only the constant event topic is copied from code
            assert code[pc - 4:pc - 1] == bytes([0x61]) + window.TOPIC.to_bytes(2, 'big')
    return {key: cost for key, (cost, _) in best.items()}, seen


def prices(artifact, pool, tariff=TARIFF, getter_tariff=TARIFF):
    slot, _ = price(artifact, SLOT, {GUARD_GAS + 1, SLOT}, tariff)
    assert set(slot) == {GUARD_GAS + 1, SLOT, f'ret{EXIT}'}
    exit_, _ = price(artifact, EXECUTE[2], set(), tariff)
    settle, _ = price(artifact, SETTLE[2], set(), tariff)
    recovery, _ = price(artifact, RECOVER[2], set(), tariff)
    caller, _ = price(artifact, 4168, set(), tariff)
    entry, entry_seen = price(artifact, ENTRY_GAS + 1, {LOOP}, tariff)
    getter, _ = price(pool, 0, set(), getter_tariff, calldata=GETTER)
    assert set(exit_) == {'ret13280'} and set(settle) == set(caller) == {'stop'}
    assert set(recovery) == {'ret11945'} and set(entry) == {LOOP} and set(getter) == {'stop'}
    return {
        'slotGas': slot[GUARD_GAS + 1],
        'skipEvent': max(0, slot[SLOT] - slot[GUARD_GAS + 1]),
        'finishGas': slot[f'ret{EXIT}'] + exit_['ret13280'] + settle['stop'],
        'recoveryGas': recovery['ret11945'] + caller['stop'],
        'entryGas': entry[LOOP],
        'getterGas': getter['stop'],
    }, entry_seen


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    artifact, file_id, source = window.compile_feed(args.solc)
    assert window.check(artifact, file_id, source) == (250, 2282, 2478)
    check_cuts(artifact, file_id, source)
    results, _ = prices(artifact, compile_getter(args.solc))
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
