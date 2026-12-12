"""Recompile the production feed and price the passing guard and attempt-event paths."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
FEED = 'contracts/statoblast/SharedPoolPriceFeed.sol'
LEDGER = 'contracts/statoblast/SecurityPoolCapitalLedger.sol'
DIGEST = 'e3287098c0467069f7daa7934e7260d6c080e2bcf61e6b0f3f2de702f2c51ac8'
GUARD, CALL, LOG = 16746, 16814, 16626
# Inclusive instruction addresses. Taken helper calls include their return JUMP.
PRE = [(16747, 16771), (10581, 10593), (16772, 16776), (10565, 10580), (16777, 16813)]
RETURN = [(16815, 16821), (12738, 12744)]
EMPTY = [(12795, 12799)]
DATA = [(12745, 12783), (10726, 10760), (12784, 12794)]
EVENT = [(16822, 16833), (16594, 16626)]
# The event topic is a code constant: CODECOPY of one word into scratch memory at the
# runtime's last 32 bytes.
TOPIC = 22256
# Fixed gas only. Return-data COPY words, memory expansion and CALL access are charged
# separately. The constant-size CODECOPY includes its one copy word.
COST = {0x01: 3, 0x02: 5, 0x03: 3, 0x04: 5, 0x10: 3, 0x11: 3, 0x15: 3,
        0x16: 3, 0x17: 3, 0x19: 3, 0x1b: 3, 0x39: 3 + 3, 0x3d: 2, 0x3e: 3, 0x50: 2,
        0x51: 3, 0x52: 3, 0x56: 8, 0x57: 10, 0x5b: 1, 0x5f: 2,
        0xa4: 375 + 4 * 375 + 32 * 8, **dict.fromkeys(range(0x60, 0xa0), 3)}


def compile_feed(solc):
    assert '0.8.39+commit.ce47f2c8' in subprocess.check_output([solc, '--version'], text=True)
    js = """import {loadContractSources, createMainCompilerSources, mainCompilerSettings}
    from './solidity/ts/compile.ts'
    console.log(JSON.stringify({sources:Object.fromEntries(createMainCompilerSources(
      await loadContractSources())),settings:mainCompilerSettings}))"""
    config = json.loads(subprocess.check_output(['bun', '-e', js], cwd=ROOT))
    settings = config['settings']
    assert settings['viaIR'] and settings['evmVersion'] == 'osaka'
    assert settings['optimizer'] == {'enabled': True, 'runs': 0}
    assert settings['metadata'] == {'appendCBOR': False, 'bytecodeHash': 'none'}
    settings['outputSelection'] = {FEED: {'SharedPoolPriceFeed': [
        'irOptimized', 'evm.deployedBytecode.object', 'evm.deployedBytecode.immutableReferences',
        'evm.deployedBytecode.sourceMap']}, LEDGER: {'SecurityPoolCapitalLedger': ['irOptimized']}}
    request = {'language': 'Solidity', 'settings': settings,
               'sources': {k: {'content': v} for k, v in config['sources'].items()}}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request).encode()))
    ledger = result['contracts'][LEDGER]['SecurityPoolCapitalLedger']['irOptimized']
    normalized = re.sub(r'/\*.*?\*/|///[^\n]*', '', ledger, flags=re.S)
    branch = normalized.split('case 0xb79d4b8d', 1)[1].split('case ', 1)[0]
    branch = re.sub(r'\s+', '', branch)
    assert 'let_2:=0' in re.sub(r'\s+', '', normalized.split('case 0xb79d4b8d')[0])
    assert branch.count('return(') == 1 and branch.endswith('return(_2,_2)}')
    assert 'ifiszero(expr_component_10){revert(add(expr_component_mpos,32),mload(expr_component_mpos))}' in branch
    # The wrapper admits only listed selectors before its self-call.
    assert 'mstore(add(memPtr_13,68),"Notareportoperation")' in branch
    sources = config['sources']
    def source(name):
        return sources['contracts/statoblast/' + name + '.sol']
    assert ('capital = SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(capitalImplementation, '
            'abi.encode(universeId, rep, address(this), zoltar, statoblastSecurityMultiplierBps, '
            'minimumCommitmentAttoEth, capitalLifecycleDelegate, capitalRepairAuctionDelegate)))') in source('SecurityPool')
    assert 'capitalLedger[universeId] = capital' in source('SecurityPool')
    assert 'address ledger = address(securityPool().capitalLedger(universeId()));' in source('SharedPoolPriceFeed')
    assert "hex'363d3d373d3d3d363d73', implementation, hex'5af43d82803e903d91602b57fd5bf3'" in source('SecurityPoolBoundClones')
    artifact = result['contracts'][FEED]['SharedPoolPriceFeed']
    return artifact, result['sources'][FEED]['id'], config['sources'][FEED]


def check(artifact, source_id, source):
    deployed = artifact['evm']['deployedBytecode']
    code = bytes.fromhex(deployed['object'])
    assert hashlib.sha256(code).hexdigest() == DIGEST
    assert code[GUARD] == 0x5a and code[CALL] == 0xf1 and code[LOG] == 0xa4
    # Both CODECOPY instructions on the path read the event topic constant at TOPIC.
    assert len(code) == TOPIC + 32
    for pc in (16793, 16607):
        assert code[pc] == 0x39 and code[pc - 4:pc - 1] == bytes([0x61]) + TOPIC.to_bytes(2, 'big')
    regions = PRE + RETURN + EMPTY + DATA + EVENT + [(GUARD, GUARD), (CALL, CALL)]
    for references in deployed['immutableReferences'].values():
        for ref in references:
            assert all(ref['start'] + ref['length'] <= lo or ref['start'] > hi for lo, hi in regions)
    gas_offset = source.encode().index(b'gasleft() > operationGas')
    pc, fields = 0, [''] * 5
    starts = set()
    for entry in deployed['sourceMap'].split(';'):
        for index, field in enumerate(entry.split(':')):
            if field:
                fields[index] = field
        starts.add(pc)
        if pc == GUARD:
            assert fields[:3] == [str(gas_offset), '9', str(source_id)]
        pc += 1 + (code[pc] - 0x5f if 0x60 <= code[pc] <= 0x7f else 0)
    assert all(lo in starts and hi in starts for lo, hi in regions)
    yul = re.sub(r'/\*.*?\*/|///[^\n]*', '', artifact['irOptimized'], flags=re.S)
    yul = re.sub(r'\s+', '', yul)
    for fragment in ('mstore(_14,shl(224,0xb79d4b8d))',
                     'mstore(add(expr_mpos,100),length)',
                     'case0{mstore(add(expr_mpos,132),and(slotValue,not(255)))'
                     'ret:=add(add(expr_mpos,shl(5,iszero(iszero(length)))),132)}',
                     'for{}lt(i,length){i:=add(i,0x20)}{mstore(add(add(expr_mpos,i),132),sload(dataPos))'
                     'dataPos:=add(dataPos,0x01)}ret:=add(add(expr_mpos,i),132)}',
                     'let_15:=sub(ret,expr_mpos)mstore(expr_mpos,add(_15,not(31)))finalize_allocation(expr_mpos,_15)',
                     'call(cleaned,_6,0,_14,mload(expr_mpos),0,0)',
                     'switchreturndatasize()case0{data:=96}',
                     'returndatacopy(add(memPtr,0x20),0,returndatasize())',
                     'let_17:=mload(0x40)mstore(_17,iszero(iszero(var_success)))log4(_17,0x20,'):
        assert fragment in yul, fragment
    finalize = re.search(r'functionfinalize_allocation\(memPtr,size\)\{(.*?)\}', yul)[1]
    assert finalize.startswith('letnewFreePtr:=add(memPtr,and(add(size,31),not(31)))'), finalize

    def price(spans):
        return sum(COST[code[pc]] for lo, hi in spans for pc in starts if lo <= pc <= hi)

    return price(PRE), price(RETURN + EMPTY + EVENT), price(RETURN + DATA + EVENT)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    prices = check(*compile_feed(args.solc))
    print('Guard prefix, empty-return suffix and nonempty-return suffix fixed gas:', prices, flush=True)
    proof = (HERE / 'Window.lean').read_text()
    for label, amount in zip(('prefixCost', 'emptySuffix', 'dataSuffix'), prices, strict=True):
        assert f'def {label} : Nat := {amount}\n' in proof
    lean = subprocess.run([args.lean, str(HERE / 'Window.lean')], text=True, capture_output=True)
    print(lean.stdout + lean.stderr, end='')
    lean.check_returncode()
    for name in ('encodedRegion', 'callWindow', 'eventWindow', 'successWindow'):
        assert f"'ProductionWindow.{name}' depends on axioms: [propext, Classical.choice, Quot.sound]" in lean.stdout
