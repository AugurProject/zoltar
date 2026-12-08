"""Rebind the public deposit projection and replay from fresh proof dependencies."""
import argparse
from contextlib import redirect_stdout
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from importlib.util import module_from_spec, spec_from_file_location
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV64 = HERE.parent
FORMAL = INV64.parent
REPO = FORMAL.parents[1]
FORMAL_PR3 = REPO / 'formal/solidcore/inv-pr3'
BASE = 'a85ae3acd42f6a9ca40bd4bd1c3f5f0cee7e96ea'
sys.dont_write_bytecode = True


def load(name, path):
    spec = spec_from_file_location(name, path)
    result = module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def entries(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from entries(child)
    elif isinstance(value, list):
        for child in value:
            yield from entries(child)


def source_frame(source):
    index, tree = 'SecurityPoolCommitmentIndex', 'SecurityPoolCommitmentTree'
    pos = source.member(tree, 'positions')['id']
    node, = [field['id'] for field in source.member(tree, 'Position')['members'] if field['name'] == 'node']
    counters = {source.member(tree, 'lastNode')['id']: 'lastNode',
                source.member(index, 'lastPositionId')['id']: 'lastPositionId'}
    increments = []
    writes = []
    for contract in (tree, index):
        for func in source.contracts[contract]['nodes']:
            if func['nodeType'] != 'FunctionDefinition':
                continue
            for n in entries(func['body']):
                if n.get('nodeType') == 'Assignment':
                    lhs = n['leftHandSide']
                elif n.get('nodeType') == 'UnaryOperation' and n['operator'] in ('delete', '++', '--'):
                    lhs = n['subExpression']
                else:
                    continue
                if lhs.get('referencedDeclaration') in counters:
                    increments.append((func['name'], source.text(n)))
                assert lhs.get('referencedDeclaration') != node
                if lhs.get('typeDescriptions', {}).get('typeString', '').startswith('struct SecurityPoolCommitmentTree.Position storage'):
                    assert lhs['nodeType'] == 'IndexAccess' and lhs['baseExpression']['referencedDeclaration'] == pos
                    writes.append((func['name'], source.text(lhs), source.text(n)))
    assert sorted(increments) == sorted([('_create', '++lastPositionId'), ('_create', '++lastNode'),
                                          ('_insert', '++lastNode')])
    assert len(writes) == 1 and writes[0][:2] == ('_create', 'positions[id]')
    assert 'node: node' in writes[0][2]
    create = source.text(source.member(index, '_create')['body'])
    assert create.index('id = ++lastPositionId;') < create.index(writes[0][2])
    price_fields = {source.member('SecurityPoolCapitalState', key)['id']: key
                    for key in ('acceptedPrice', 'liquidationPrice', 'conservativePrice')}
    price_writes = []
    for contract in source.contracts.values():
        for func in contract['nodes']:
            if func['nodeType'] != 'FunctionDefinition' or not func.get('body'):
                continue
            for n in entries(func['body']):
                lhs = n.get('leftHandSide') if n.get('nodeType') == 'Assignment' else None
                if n.get('nodeType') == 'UnaryOperation' and n['operator'] in ('delete', '++', '--'):
                    lhs = n['subExpression']
                if lhs and lhs.get('referencedDeclaration') in price_fields:
                    price_writes.append((contract['name'], func['name'], source.text(n)))
    assert price_writes == [('SecurityPoolCapitalLifecycleDelegate', 'acceptPrice', expr) for expr in
                            ('acceptedPrice = price',
                             'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty)',
                             'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty)')]
    preview = source.text(source.member(tree, '_preview')['body'])
    assert 'retired = nodes[leafId].retired;' in preview
    source.body('SecurityPoolCapitalLedger', 'synchronizeDemand', [
        "require(demand <= demandAttoEth, 'Sync cannot add demand')", 'demandAttoEth = demand'],
        ('onlyDemandAccounting',))
    target = source.member('SecurityPoolCapitalLifecycleDelegate', 'setHealthTarget')['body']
    assignments = [source.text(n['leftHandSide']) for n in entries(target) if n.get('nodeType') == 'Assignment']
    assert assignments == ['owner.targetHealthFactorBps']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--records', type=Path)
    args = parser.parse_args()
    live = load('live_source', INV64 / 'LiveRescue/replay.py')
    binder = load('rescue_source', INV64 / 'bind-source.py')
    binder.BASELINE = BASE
    sources, compiled = binder.compile_sources(REPO, args.solc)
    dispatch = load('dispatch', INV64 / 'CanonicalRescue/bind.py')
    dispatch.check_dispatch(sources, compiled)
    load('deposit', INV64 / 'DepositRead/check_sources.py').check(sources, compiled)
    load('clock', INV64 / 'ObservedPrice/replay.py').bind_price_writes(sources, compiled)
    sys.path.insert(0, str(FORMAL / 'inv59'))
    claim = load('claim', FORMAL / 'inv59/ClaimSettlement/replay.py')
    from replay import Source
    src = Source(sources, {'sources': compiled, 'contracts': {}})
    claim.check_checkpoint(src)
    claim.check_tree(src)
    claim.check_settlement(src)
    source_frame(src)
    generated = io.StringIO()
    with redirect_stdout(generated):
        binder.bind(sources, compiled)
    print('PASS: source entry, accounting, index, retirement, node allocation, prices, target and REP frames', flush=True)
    with tempfile.TemporaryDirectory(prefix='inv64-public-opening-') as name:
        work = Path(name)
        old = work / 'published'
        old.mkdir()
        archive = subprocess.check_output(['git', 'archive', live.FUNDING_BASE, '--', 'solidity/contracts',
            'docs/reference/invariants.html', 'docs/mainnet-deployment-addresses.json',
            'docs/mainnet-no-deployment-addresses.json', 'formal/solidcore/inv39', 'formal/solidcore/inv49',
            'formal/solidcore/inv64'], cwd=REPO)
        subprocess.run(['tar', '-x', '-C', str(old)], input=archive, check=True)
        # Archived proofs compile with their reviewed PR3 migration where the archived bytes
        # are the registered pre-migration snapshot; other archived bytes stay historical.
        shutil.copytree(FORMAL_PR3, old / 'formal/solidcore/inv-pr3',
                        ignore=shutil.ignore_patterns('__pycache__', 'test_*', 'register.py', 'README.md'))
        PR3.overlay(old, REPO)
        gitdir = subprocess.check_output(['git', 'rev-parse', '--absolute-git-dir'], cwd=REPO, text=True).strip()
        env = dict(os.environ, GIT_DIR=gitdir, GIT_WORK_TREE=str(old), LEAN=args.lean, SOLC_035=args.solc)
        genesis = old / 'formal/solidcore/inv49/GenesisFunding'
        identity = load('identity', INV64 / 'check-genesis-rep.py')
        factories = {'yes': '0x6E551CdfD7911F2391402117e935F8a22AEB06B7',
                     'no': '0xfA8F85Fe7015A3263feb6B5E3a3bFC18ce1d0217'}
        for profile, manifest, zoltar, _, token, _ in identity.PROFILES:
            path = REPO / 'docs' / (manifest + '-deployment-addresses.json')
            identity.check_configuration(json.loads(path.read_bytes()), path, profile, zoltar, factories[profile], token)
        records = ['--records', str(args.records.resolve())] if args.records else []
        subprocess.run([sys.executable, '-IB', str(genesis / 'check-external.py'), *records], check=True, env=env)
        subprocess.run(['bash', str(genesis / 'build.sh'), name], check=True, env=env)
        assert (work / 'Inv64Source.lean').read_text().splitlines()[1:] == generated.getvalue().splitlines()[1:]
        for path in (INV64 / 'Inv64.lean', INV64 / 'CanonicalRescue/CanonicalRescue.lean'):
            assert (work / path.name).read_bytes() == path.read_bytes()
        files = {
            'Inv58': FORMAL / 'inv58/Inv58.lean',
            'Accounting': FORMAL / 'inv58/Withdrawal/Accounting.lean',
            'Canonical': FORMAL / 'inv58/CanonicalWithdrawal/Canonical.lean',
            'BalanceCensus': FORMAL / 'shared/BalanceCensus.lean',
            'SupplyHistory': INV64 / 'SupplyHistory/SupplyHistory.lean',
            'DepositRead': INV64 / 'DepositRead/DepositRead.lean',
            'ObservedPrice': INV64 / 'ObservedPrice/ObservedPrice.lean',
            'Guard': None,
            'LiveRescue': INV64 / 'LiveRescue/LiveRescue.lean',
            'PublicOpening': HERE / 'PublicOpening.lean',
        }
        for module, path in files.items():
            dest = work / (module + '.lean')
            dest.write_text(path.read_text() if path else live.guards(compiled))
            out = subprocess.run([args.lean, '-DwarningAsError=true', '-o', module + '.olean', dest.name],
                                 cwd=work, env=dict(os.environ, LEAN_PATH=name), text=True, capture_output=True)
            print(out.stdout + out.stderr, end='')
            out.check_returncode()
        assert 'sorryAx' not in out.stdout
        expected = {
            'catalogue': 'propext, Classical.choice, Quot.sound',
            'cached': '',
            'allocation': 'propext, Classical.choice, Quot.sound',
            'addressedWrite': 'propext, Classical.choice, Quot.sound',
            'sender': 'propext', 'liveFields': 'propext', 'settledLive': 'propext',
            'distinctId': '', 'opening': 'propext, Classical.choice, Quot.sound',
            'refusal': 'propext, Classical.choice, Quot.sound',
        }
        assert out.stdout.splitlines() == [
            f"'Inv64.PublicOpening.{name}' " + (f'depends on axioms: [{axioms}]' if axioms
                                                 else 'does not depend on any axioms')
            for name, axioms in expected.items()]
        print('PASS: public opening, same-position commitment and atomic refusal')


if __name__ == '__main__':
    main()
