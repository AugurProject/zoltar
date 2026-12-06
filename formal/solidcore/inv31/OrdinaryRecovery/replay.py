"""Audit canonical error encodings, the recovery forwarder and the transaction envelope."""
import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV31 = HERE.parent
ROOT = INV31.parents[2]
BASE = '2aad6c3595b06c62f1012c879523719b96da9b81'
sys.dont_write_bytecode = True


def walk(v):
    if isinstance(v, dict):
        yield v
        for child in v.values():
            yield from walk(child)
    elif isinstance(v, list):
        for child in v:
            yield from walk(child)


def inspect(sources, compiled):
    literals, dynamic, calls, asm = [], [], [], set()
    for path, obj in compiled.items():
        if not path.startswith('contracts/') or '/openOracle/' in path or '/test/' in path:
            continue
        for func in (x for x in walk(obj['ast']) if x.get('nodeType') in ('FunctionDefinition', 'ModifierDefinition')):
            for n in walk(func.get('body')):
                kind = n.get('nodeType')
                if kind == 'YulFunctionCall' and n['functionName']['name'] == 'revert':
                    asm.add((path.rsplit('/', 1)[-1], func['name']))
                assert kind != 'RevertStatement', (path, func['name'])
                if kind != 'FunctionCall':
                    continue
                op, args = n['expression'].get('name'), n['arguments']
                if op == '_spendSecurityPoolRecoveryRights':
                    assert args[-1]['kind'] == 'string'
                    calls.append(args[-1]['value'])
                if op not in ('require', 'revert') or len(args) != (2 if op == 'require' else 1):
                    continue
                reason = args[-1]
                if reason.get('kind') == 'string':
                    literals.append(len(bytes.fromhex(reason['hexValue'])))
                else:
                    dynamic.append((path, func['name'], reason.get('name')))
    assert dynamic == [('contracts/statoblast/tokens/ShareToken.sol', '_spendSecurityPoolRecoveryRights',
                        'insufficientReason')]
    assert sorted(calls) == ['Insufficient recovery rights', 'Recovery requires unclaimed complete sets']
    assert len(literals) == 761 and max(literals + list(map(len, calls))) == 91
    assert asm == {('EscalationGame.sol', ''), ('DelegateCall.sol', 'bubbleRevert'),
                   ('CreationCodeStorage.sol', '_requireDeployed'), ('Multicall3.sol', 'aggregate3'),
                   ('Multicall3.sol', 'aggregate3Value')}
    std = 'contracts/statoblast/openOracle/openzeppelin/contracts/utils/'
    errors = [d for d in walk(compiled[std + 'math/SafeCast.sol']['ast']) if d.get('nodeType') == 'ErrorDefinition']
    assert len(errors) == 4
    for err in errors:
        fields = err['parameters']['parameters']
        assert len(fields) <= 2 and all(f['typeDescriptions']['typeString'] in
                                        ('uint8', 'uint256', 'int256') for f in fields)
    assert 'revert(0x1c, 0x24)' in sources[std + 'Panic.sol']
    clone = sources['contracts/statoblast/SecurityPoolBoundClones.sol']
    assert "hex'363d3d373d3d3d363d73', implementation, hex'5af43d82803e903d91602b57fd5bf3'" in clone
    # Zero-value direct recovery, 36 calldata bytes, no initial returndata.
    # CALLDATACOPY touches two words; the cold delegate access is 2,600.
    pre = bytes.fromhex('363d3d373d3d3d363d735af4')
    costs = {0x36: 2, 0x3d: 2, 0x37: 3 + 2 * 3 + 2 * 3, 0x73: 3, 0x5a: 2, 0xf4: 2600}
    assert sum(costs[x] for x in pre) == 2636
    # Successful zero-output path of 3d82803e903d91602b57fd5bf3.
    post = [2, 3, 3, 3, 3, 2, 3, 3, 10, 1, 0]
    assert sum(post) == 33
    factory = sources['contracts/statoblast/factories/SharedPoolPriceFeedFactory.sol']
    assert 'SecurityPoolBoundClones.initCode(address(implementation), abi.encodePacked(universeId, address(reputationToken)))' in factory
    feed = sources['contracts/statoblast/SharedPoolPriceFeed.sol']
    assert 'function recoverReport(uint256 reportId) public' in feed
    feed_ast = compiled['contracts/statoblast/SharedPoolPriceFeed.sol']['ast']
    mapping, = [n for n in walk(feed_ast) if n.get('nodeType') == 'VariableDeclaration'
                and n.get('name') == 'operationBatches' and n.get('stateVariable')]
    assert mapping['visibility'] == 'private'
    uses = []
    for func in (x for x in walk(feed_ast) if x.get('nodeType') == 'FunctionDefinition'):
        uses.extend(func['name'] for n in walk(func.get('body')) if n.get('referencedDeclaration') == mapping['id'])
    assert sorted(uses) == sorted(['requestSecurityPoolPriceWithOperations', '_completeReport', '_executeReportOperations'])
    assert '!accepted &&' in feed and 'operationBatches[reportId].operations.length != 0' in feed
    root = feed[feed.index('function _executeReportOperations('):]
    assert root.index('if (batch.operations.length == 0) return;') < root.index('require(gasleft()')
    entry = root[:root.index('require(gasleft()')]
    assert entry.count('batch.') == 1
    ledger = sources['contracts/statoblast/SecurityPoolCapitalLedger.sol']
    assert '(bool success, bytes memory result) = address(this).call(data)' in ledger
    assert 'if (!success) DelegateCall.bubbleRevert(result)' in ledger
    assert 'revert(add(revertData, 0x20), mload(revertData))' in sources['contracts/statoblast/DelegateCall.sol']
    token = sources['contracts/SafeERC20Ops.sol']
    assert "require(success, 'SafeERC20Ops token call reverted')" in token
    print('761 literal checks and one private reason with two literal inputs, max 91 UTF-8 bytes', flush=True)
    print('canonical reason ≤164 ABI bytes; clone, delegate and ledger preserve the error length', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location('source', ROOT / 'formal/solidcore/inv64/bind-source.py')
    binder = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(binder)
    binder.BASELINE = BASE
    for dependency in ('ProductionWindow/Window.lean', 'ProductionWindow/replay.py', 'BatchWindow/Batch.lean',
                       'BatchWindow/replay.py'):
        path = INV31 / dependency
        if not PR3.matches(path, subprocess.check_output(['git', 'show', f'{BASE}:{path.relative_to(ROOT)}'],
                                                         cwd=ROOT), path.read_bytes(), ROOT):
            raise SystemExit(f'Proof dependency differs from {BASE}: {dependency}')
    inspect(*binder.compile_sources(ROOT, args.solc))
    with tempfile.TemporaryDirectory() as name:
        env = dict(os.environ, LEAN_PATH=name)
        for folder, mod in [('ProductionWindow', 'Window'), ('BatchWindow', 'Batch'), ('OrdinaryRecovery', 'Recovery')]:
            out = subprocess.run([args.lean, '-DwarningAsError=true', '-o', str(Path(name) / (mod + '.olean')),
                                  mod + '.lean'], cwd=INV31 / folder, env=env, text=True, capture_output=True)
            print(out.stdout + out.stderr, end='')
            out.check_returncode()
        assert 'sorryAx' not in out.stdout
        expected = {'later': True, 'referenceFamily': True, 'ordinaryEvent': True, 'errorLength': False,
                    'returnFits': False, 'cappedStart': False, 'cloneExit': False, 'sufficient': True, 'recovery': True}
        assert out.stdout.splitlines() == [
            f"'OrdinaryRecovery.{name}' depends on axioms: [" +
            ('propext, Classical.choice, Quot.sound]' if classical else 'propext, Quot.sound]')
            for name, classical in expected.items()]


if __name__ == '__main__':
    main()
