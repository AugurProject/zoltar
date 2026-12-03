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
    yul = artifact['irOptimized'].split('object "SharedPoolPriceFeed_53508_deployed"')[1]
    yul = yul.split('object "SharedPoolReportEscrow_53864"')[0]
    yul = ' '.join(re.sub(r'/\*.*?\*/|///[^\n]*', '', yul, flags=re.S).split())
    assert 'mstore(64, memoryguard(0x80))' in yul
    funcs = {m[1]: body_at(yul, m.end()) for m in re.finditer(r'function (\w+)\(', yul)}
    assert 'add(memPtr, 128)' in funcs['finalize_allocation_25592']
    assert 'add(memPtr, and(add(size, 31), not(31)))' in funcs['finalize_allocation']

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
            if alloc == 'finalize_allocation_25592':
                assert not size
                continue
            arg, = size
            if arg.isdecimal():
                assert int(arg) <= 640
            elif arg == 'var_reason_mpos':
                assert body[:body.index('finalize_allocation(memPtr, var_reason_mpos)')].count(arg + ' :=') == 1
                assert arg + ' := 96' in body
            else:
                clipped = (r'let ' + arg + r' := (\d+) if gt\(\s*(\d+|' + arg +
                           r'), returndatasize\(\)\) \{ ' + arg + r' := returndatasize\(\) \} ' +
                           r'finalize_allocation\(' + base + ', ' + arg + r'\)')
                match = re.search(clipped, body)
                assert match and int(match[1]) <= 640 and match[2] in (match[1], arg)
        return total

    dispatch = re.sub(r'\s+', '', funcs['fun_executeReportOperations'])
    for step in ('let_1:=add(dataSlot,4)ifiszero(sload(_1)){leave}',
                 'ifiszero(lt(var_index,sload(_1))){break}',
                 'storage_array_index_access_struct_Operation_storage_dyn__ptr(_1,var_index)',
                 'let_6:=add(dataSlot,3)', 'and(sload(_6),0xffffffffffff)',
                 'let_9:=sload(0x08)expr_1:=iszero(lt(_9,sload(add(dataSlot,1))))',
                 'let_10:=sload(0x08)expr_2:=iszero(gt(_10,sload(add(dataSlot,2))))',
                 'let_4:=0x20ifgt(0x20,returndatasize()){_4:=returndatasize()}finalize_allocation(_2,_4)',
                 'mstore(memPtr_1,length)', 'finalize_allocation(memPtr_1,sub(ret,memPtr_1))',
                 'finalize_allocation(expr_mpos,_16)', 'pop(extract_returndata())',
                 'let_18:=mload(0x40)mstore(_18,iszero(iszero(var_success)))log4'):
        assert step in dispatch, step
    assert 'sload(' in funcs['storage_array_index_access_struct_Operation_storage_dyn__ptr']

    roots = {}
    for branch in re.finditer(r'case (0x\w+) \{', yul):
        body = body_at(yul, branch.start())
        if set(calls(body)) & {'fun_recoverReport', 'fun_completeReport'}:
            roots[branch[1]] = count(body, set())
    assert roots == {'0x75364c7f': 17, '0xa12a1cd4': 17, '0xa9582dc4': 16}
    print('Prefix allocator counts', roots, flush=True)


def warm_pricing(artifact, pool, source):
    deployed = bytes.fromhex(artifact['evm']['deployedBytecode']['object'])
    getter = bytes.fromhex(pool['evm']['deployedBytecode']['object'])
    # Operations.length is warmed before entry GAS. Last price is read or written
    # by the completion path. An eligible caller reads all three batch conditions
    # before its external CALL. The parent accesses survive a child revert.
    common = [15886, 10682, 16754, 16770]
    condition = [15916, 16775, 16759]
    for pc in [15732] + common + condition:
        assert deployed[pc] == 0x54
    assert deployed[16752:16755] == deployed[16768:16771] == bytes.fromhex('600854')
    for pc in common + condition:
        assert sum(count for lo, hi, count in batch.SLOT if lo <= pc <= hi) == 1
    for pc, op in [(11744, 0x3b), (11760, 0x3c), (15848, 0xfa)]:
        assert deployed[pc] == op
        assert sum(count for lo, hi, count in batch.ENTRY if lo <= pc <= hi) == 1
    assert deployed[11743] == deployed[11759] == 0x30
    assert getter[3568] == 0x54
    assert sum(count for lo, hi, count in batch.GETTER if lo <= 3568 <= hi) == 1
    for expression in ['if (batch.operations.length == 0) return;',
                       'block.timestamp <= batch.deadline && lastPrice >= batch.minimumPrice && lastPrice <= batch.maximumPrice',
                       'if (!_isProfitableForExposure(amount1, aggregateExposureAttoEth()))',
                       'oracleExposure(universeId())', 'capitalLedger(universeId())',
                       'emit PriceReported(reportId, lastPrice', 'emit PriceReportRejected(reportId, reason']:
        assert expression in source
    pool_source = (batch.window.ROOT / 'solidity/contracts/statoblast/SecurityPool.sol').read_text()
    exposure = pool_source.split('function oracleExposure(', 1)[1].split('function ', 1)[0]
    assert 'capitalLedger[universeId].totals()' in exposure
    assert batch.cover(artifact, batch.SLOT) == 56096
    assert batch.cover(artifact, batch.ENTRY, ((15806, 32),)) == 10507
    assert batch.cover(pool, batch.GETTER) == 3477
    assert (56096 - 2000 * len(common), 56096 - 2000 * (len(common) + len(condition))) == (48096, 42096)
    assert 10507 + 3477 + 15 + 800 - 3 * 2500 - 2000 == 5299


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    artifact, file_id, source = batch.window.compile_feed(args.solc)
    assert batch.window.check(artifact, file_id, source) == (209, 2276, 2472)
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
