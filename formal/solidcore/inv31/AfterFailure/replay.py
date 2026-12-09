"""Price the normal failed-call continuation in the canonical production build."""
import argparse
from collections import Counter
import importlib.util
import os
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('batch_window', HERE.parent / 'BatchWindow/replay.py')
batch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(batch)


def body_at(source, pos):
    start = source.index('{', pos)
    depth = 1
    end = start + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start + 1:end - 1]


def allocator_census(artifact):
    yul = artifact['irOptimized'].split('object "SharedPoolPriceFeed_49102_deployed"')[1]
    yul = yul.split('object "SharedPoolReportEscrow_49458"')[0]
    yul = ' '.join(re.sub(r'/\*.*?\*/|///[^\n]*', '', yul, flags=re.S).split())
    assert 'mstore(64, memoryguard(0x80))' in yul
    funcs = {m[1]: body_at(yul, m.end()) for m in re.finditer(r'function (\w+)\(', yul)}
    assert 'add(memPtr, and(add(size, 31), not(31)))' in funcs['finalize_allocation']
    # Fixed-size allocators: each advances the free pointer by at most 640 bytes.
    fixed = {}
    for name, body in funcs.items():
        if name.startswith('finalize_allocation_'):
            size = int(re.match(r'\s*let newFreePtr := add\(memPtr, (\d+)\)', body)[1])
            assert size <= 640, (name, size)
            fixed[name] = size

    def calls(body):
        return [s for s in re.findall(r'\b(\w+)\(', body) if s in funcs]

    def count(body, ancestors):
        assert not re.search(r'\bfor\s*\{', body)
        assert not re.search(r'mstore\(\s*(64|0x40),', body)
        total = 0
        for name, multiplicity in Counter(calls(body)).items():
            if name == 'fun_executeReportOperations':
                continue
            if name.startswith('finalize_allocation'):
                total += multiplicity
                continue
            assert name not in ancestors
            total += multiplicity * count(funcs[name], ancestors | {name})
        for alloc, args in re.findall(r'\b(finalize_allocation\w*)\(([^()]*)\)', body):
            base, *size = (arg.strip() for arg in args.split(','))
            assert re.search(r'let ' + base + r' := mload\(\s*(?:0x40|64)\)', body)
            if alloc in fixed:
                assert not size
                continue
            arg, = size
            if re.fullmatch(r'0x[0-9a-f]+|\d+', arg):
                assert int(arg, 0) <= 640
            else:
                clipped = (r'let ' + arg + r' := (0x[0-9a-f]+|\d+) if gt\(\s*(0x[0-9a-f]+|\d+|' + arg +
                           r'), returndatasize\(\)\) \{ ' + arg + r' := returndatasize\(\) \} ' +
                           r'finalize_allocation\(' + base + ', ' + arg + r'\)')
                match = re.search(clipped, body)
                assert match and int(match[1], 0) <= 640 and match[2] in (match[1], arg)
        return total

    dispatch = re.sub(r'\s+', '', funcs['fun_executeReportOperations'])
    for step in ('let_1:=add(dataSlot,4)ifiszero(sload(_1)){leave}',
                 'ifiszero(lt(var_index,sload(_1))){break}',
                 'storage_array_index_access_struct_Operation_storage_dyn__ptr(_1,var_index)',
                 'let_7:=add(dataSlot,0x03)', 'and(sload(_7),0xffffffffffff)',
                 'let_11:=sload(0x08)expr_1:=iszero(lt(_11,sload(add(dataSlot,0x01))))',
                 'let_12:=sload(0x08)expr_2:=iszero(gt(_12,sload(add(dataSlot,2))))',
                 'let_5:=0x20ifgt(0x20,returndatasize()){_5:=returndatasize()}finalize_allocation(_3,_5)',
                 'finalize_allocation(expr_mpos,_15)', 'pop(extract_returndata())',
                 'let_17:=mload(0x40)mstore(_17,iszero(iszero(var_success)))log4'):
        assert step in dispatch, step
    assert 'sload(' in funcs['storage_array_index_access_struct_Operation_storage_dyn__ptr']

    roots = {}
    for branch in re.finditer(r'case (0x\w+) \{', yul):
        body = body_at(yul, branch.start())
        if set(calls(body)) & {'fun_recoverReport', 'fun_completeReport'}:
            roots[branch[1]] = count(body, set())
    assert roots == {'0x75364c7f': 11, '0xa12a1cd4': 11, '0xa9582dc4': 10}
    print('Prefix allocator counts', roots, flush=True)


# Storage reads warmed before the first slot: the operation array length (read by the
# batch-entry check, then by the loop condition and the bounds check) and lastPrice (read
# or written by every completion that reaches dispatch).
COMMON = (11369, 16541, 16999, 17015)
# Batch deadline and price bounds, read in the feed frame by an eligible slot before its CALL.
CONDITION = (16573, 17004, 17020)


def warm_pricing(artifact, pool, source):
    code = bytes.fromhex(artifact['evm']['deployedBytecode']['object'])
    for pc in COMMON + CONDITION:
        assert code[pc] == 0x54
    assert code[16997:17000] == code[17013:17016] == bytes.fromhex('600854')
    results = batch.prices(artifact, pool)[0]
    slot = results['slotGas']
    warm = {**batch.TARIFF, **{(pc, 0x54): 100 for pc in COMMON}}
    first, _ = batch.price(artifact, batch.SLOT, {batch.GUARD_GAS + 1, batch.SLOT}, warm)
    hot = {**warm, **{(pc, 0x54): 100 for pc in CONDITION}}
    later, _ = batch.price(artifact, batch.SLOT, {batch.GUARD_GAS + 1, batch.SLOT}, hot)
    assert first[batch.GUARD_GAS + 1] <= slot - 4 * 2000 and first[batch.SLOT] <= slot - 4 * 2000
    assert later[batch.GUARD_GAS + 1] <= slot - 7 * 2000
    # In the prelude the clone's own code (both binding-word reads) and the security pool are
    # warm, and the getter's capitalLedger mapping slot was read by the pool's exposure getter.
    _, seen = batch.price(artifact, batch.ENTRY_GAS + 1, {batch.LOOP})
    accesses = sorted(pc for pc in seen if code[pc] in (0x3b, 0x3c, 0xf1, 0xfa, 0x31, 0x3f))
    assert accesses == [12185, 12197, 12958, 12970, 16501], accesses
    # Each EXTCODESIZE and EXTCODECOPY takes ADDRESS, the executing clone itself.
    for pc in (12185, 12958, 12197, 12970):
        assert code[pc - 1] == 0x30
    pricing = {(12185, 0x3b): 100, (12958, 0x3b): 100, (12197, 0x3c): 106, (12970, 0x3c): 106,
               (16501, 0xfa): 100}
    entry, _ = batch.price(artifact, batch.ENTRY_GAS + 1, {batch.LOOP}, {**batch.TARIFF, **pricing})
    pool_code = bytes.fromhex(pool['evm']['deployedBytecode']['object'])
    _, pool_seen = batch.price(pool, 0, set(), calldata=batch.GETTER)
    reads = [pc for pc in pool_seen if pool_code[pc] == 0x54]
    assert reads == [2342], reads
    getter, _ = batch.price(pool, 0, set(), {**batch.TARIFF, (2342, 0x54): 100}, calldata=batch.GETTER)
    for expression in ['if (batch.operations.length == 0) return;',
                       'block.timestamp <= batch.deadline && lastPrice >= batch.minimumPrice && lastPrice <= batch.maximumPrice',
                       'if (!_isProfitableForExposure(amount1, aggregateExposureAttoEth()))',
                       'return securityPool().oracleExposure(universeId());',
                       'address ledger = address(securityPool().capitalLedger(universeId()));',
                       'emit PriceReported(reportId, lastPrice', 'emit PriceReportRejected(reportId, reason']:
        assert expression in source
    pool_source = (batch.window.ROOT / 'solidity/contracts/statoblast/SecurityPool.sol').read_text()
    exposure = pool_source.split('function oracleExposure(', 1)[1].split('function ', 1)[0]
    assert 'capitalLedger[universeId].totals()' in exposure
    assert (results['entryGas'], results['getterGas']) == (15809, 3100)
    assert entry[batch.LOOP] == 15809 - 5 * 2500 and getter['stop'] == 3100 - 2000
    setup = entry[batch.LOOP] + getter['stop'] + 15 + 800
    assert setup == 15809 + 3100 + 15 + 800 - 5 * 2500 - 2000 == 5224
    print('Warm slot envelopes', first, later, 'warm prelude', setup, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    artifact, file_id, source = batch.window.compile_feed(args.solc)
    assert batch.window.check(artifact, file_id, source) == (250, 2282, 2478)
    batch.check_cuts(artifact, file_id, source)
    allocator_census(artifact)
    warm_pricing(artifact, batch.compile_getter(args.solc), source)
    with tempfile.TemporaryDirectory() as work:
        env = {**os.environ, 'LEAN_PATH': work}
        for path, module in [(HERE.parent / 'ProductionWindow', 'Window'),
                             (HERE.parent / 'BatchWindow', 'Batch'), (HERE, 'AfterFailure')]:
            out = subprocess.run([args.lean, '-s', '65536', '-DwarningAsError=true', '-o',
                                  str(Path(work) / (module + '.olean')), module + '.lean'],
                                 cwd=path, env=env, text=True, capture_output=True)
            print(out.stdout + out.stderr, end='', flush=True)
            out.check_returncode()
            assert 'sorryAx' not in out.stdout
            if module == 'AfterFailure':
                assert "'AfterFailure.afterOrdinaryReturn' depends on axioms: [propext, Quot.sound]" in out.stdout
