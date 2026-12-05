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
DIGEST = 'c8aa28da4372e6eeeb150a5e5c5554a54272745b3a9eb135354ea55eaede6049'
# Inclusive instruction addresses. Taken helper calls include their return JUMP.
PRE = [(16180, 16204), (9992, 10004), (16205, 16209), (9976, 9991), (16210, 16228)]
RETURN = [(16230, 16236), (11941, 11947)]
EMPTY = [(11998, 12002)]
DATA = [(11948, 11986), (10137, 10171), (11987, 11997)]
EVENT = [(16237, 16243), (16090, 16095), (15937, 15996)]
# Fixed gas only. COPY words, memory expansion and CALL access are charged separately.
COST = {0x01: 3, 0x02: 5, 0x03: 3, 0x04: 5, 0x10: 3, 0x11: 3, 0x15: 3,
        0x16: 3, 0x17: 3, 0x19: 3, 0x1b: 3, 0x3d: 2, 0x3e: 3, 0x50: 2,
        0x51: 3, 0x52: 3, 0x56: 8, 0x57: 10, 0x5b: 1, 0x5f: 2,
        0xa4: 375 + 4 * 375 + 32 * 8, **dict.fromkeys(range(0x60, 0xa0), 3)}


def compile_feed(solc):
    assert '0.8.35+commit.47b9dedd' in subprocess.check_output([solc, '--version'], text=True)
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
    assert 'ifiszero(expr_component_18){revert(add(expr_component_mpos,32),mload(expr_component_mpos))}' in branch
    sources = config['sources']
    def source(name):
        return sources['contracts/statoblast/' + name + '.sol']
    assert 'capital = deployers.capital.create(capitalImplementation, universeId)' in source('SecurityPool')
    assert 'capitalLedger[universeId] = capital' in source('SecurityPool')
    assert 'SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(universeId, rep))' in source('SecurityPoolModuleDeployers')
    assert "hex'363d3d373d3d3d363d73', implementation, hex'5af43d82803e903d91602b57fd5bf3'" in source('SecurityPoolBoundClones')
    artifact = result['contracts'][FEED]['SharedPoolPriceFeed']
    return artifact, result['sources'][FEED]['id'], config['sources'][FEED]


def check(artifact, source_id, source):
    deployed = artifact['evm']['deployedBytecode']
    code = bytes.fromhex(deployed['object'])
    assert hashlib.sha256(code).hexdigest() == DIGEST
    assert code[16179] == 0x5a and code[16229] == 0xf1 and code[15996] == 0xa4
    regions = PRE + RETURN + EMPTY + DATA + EVENT + [(16179, 16179), (16229, 16229)]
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
        if pc == 16179:
            assert fields[:3] == [str(gas_offset), '9', str(source_id)]
        pc += 1 + (code[pc] - 0x5f if 0x60 <= code[pc] <= 0x7f else 0)
    assert all(lo in starts and hi in starts for lo, hi in regions)
    yul = re.sub(r'/\*.*?\*/|///[^\n]*', '', artifact['irOptimized'], flags=re.S)
    yul = re.sub(r'\s+', '', yul)
    for fragment in ('abi_encode_string(memPtr_1,add(expr_mpos,100))',
                     'mstore(add(add(pos,length),0x20),0)',
                     'end:=add(add(pos,and(add(length,31),not(31))),0x20)',
                     'mstore(expr_mpos,add(_16,not(31)))',
                     'let_15:=add(expr_mpos,0x20)',
                     'call(cleaned,_5,0,_15,mload(expr_mpos),0,0)',
                     'switchreturndatasize()case0{data:=96}',
                     'returndatacopy(add(memPtr,0x20),0,returndatasize())',
                     'log4(_18,0x20,'):
        assert fragment in yul, fragment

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
