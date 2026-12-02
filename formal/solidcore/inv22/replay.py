"""Bind the INV-22 projections to production and check the new composition."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '7c5ca6df326927b85d51dfdb025da728bef215b7'
CONTRACTS = 'solidity/contracts'
CATALOG = 'docs/reference/invariants.html'


def run(*args, **kwargs):
    try:
        return subprocess.check_output(args, **kwargs)
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output if isinstance(error.output, str) else error.output.decode())
        raise


def bind(work, solc):
    paths = (CONTRACTS, CATALOG)
    if run('git', 'diff', '--name-only', BASELINE, '--', *paths, cwd=REPO):
        raise SystemExit('Audited production source or invariant catalog has drifted')
    if run('git', 'ls-files', '--others', '--exclude-standard', '--', *paths, cwd=REPO):
        raise SystemExit('Unexpected untracked production input')

    spec = importlib.util.spec_from_file_location('inv62_projection', HERE.parent / 'inv62/replay.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    roots = (*module.ROOTS, 'UniformPriceRepairAuction', 'CapitalLifecycleDelegate')
    entries = [f'{module.BASE}SecurityPool{name}.sol' for name in roots]
    request = {
        'language': 'Solidity',
        'sources': {path: {'urls': [path]} for path in entries},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(run(solc, '--base-path', '.', '--standard-json',
                            cwd=REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    sources = output['sources']
    contents = {path: (REPO / 'solidity' / path).read_bytes() for path in sources}
    for path, content in contents.items():
        if content != run('git', 'cat-file', 'blob', f'{BASELINE}:solidity/{path}', cwd=REPO):
            raise SystemExit(f'Unpinned compiler input: {path}')

    (work / 'Inv62Source.lean').write_text(module.Projection(sources, contents).generate())
    p = module.Projection(sources, contents)
    engine = p.statements('UniformPriceRepairAuction', '_partition')
    for statement, check in zip(engine, (
        'leftBudget = Math.mulDiv(budget, left, total)',
        'Math.mulDiv(budget, left + own, total)',
        'ownBudget = throughOwn - leftBudget',
        'rightBudget = budget - throughOwn',
    ), strict=True):
        p.check(statement.get('expression', statement.get('initialValue')), check)
    (work / 'Inv61Source.lean').write_text('''import Std.Tactic
namespace Inv61
def partition (budget left own total : Nat) : Nat × Nat × Nat :=
  let leftBudget := budget * left / total
  let throughOwn := budget * (left + own) / total
  (leftBudget, throughOwn - leftBudget, budget - throughOwn)
end Inv61
''')

    claim = p.statements('CapitalRepairAuctionDelegate', 'materializeBid')
    p.check(claim[2]['initialValue'], 'auction.bidPosition(bidId)')
    p.check(claim[3]['initialValue'], 'bid.bidder')
    p.check(claim[5]['initialValue'], 'owners[bidder]')
    p.check(claim[6]['initialValue'], 'state.account')
    p.check(claim[7]['condition'], 'repairAuctionBidClaimed[bidId]')
    p.check(claim[7]['trueBody'], 'return account.positionId')
    p.check(claim[10]['condition'], 'bid.filledLots == 0')
    p.check(claim[10]['trueBody'], 'return account.positionId')
    p.check(claim[12]['expression'], '_settleOwner(bidder)')
    p.check(claim[15]['initialValue'], 'auction.claimAndRemoveFees(bidId, addedEth)')
    p.check(claim[14]['initialValue'], 'commitmentIndex.claim(cohort.positionId)')
    move = p.statements('CommitmentIndex', 'moveRepairAuctionShare')
    merge = move[12]['falseBody']['statements']
    engine_claim = p.statements('UniformPriceRepairAuction', 'allocateAndRemoveFees')
    p.check(engine_claim[2]['expression'], 'nodes[root].pendingAttoEth += _amount128(addedAttoEth)')
    p.check(engine_claim[3]['expression'], 'ownedAttoEth = _removeFees(root, bidId, 0, fill.filledLots)')
    p.check(engine_claim[4]['expression'], 'bids[bidId].feesRemoved = true')
    adapter = p.statements('RepairAuction', 'claimAndRemoveFees')
    p.check(adapter[0]['expression'], 'engine.allocateAndRemoveFees(bidId, addedAttoEth)')
    index_claim = p.statements('CommitmentIndex', 'claim')
    p.check(index_claim[0]['expression'], '_touch(id)')
    p.read(index_claim[4], 'ethFees', 'leaf.ethFees')
    p.read(index_claim[5], 'leaf.ethFees', '0')
    push = p.statements('CommitmentTree', '_push')[-1]['trueBody']['statements']
    p.check(push[0]['initialValue'],
            'Math.mulDiv(node.ethFees, left.commitment, node.commitment)')
    p.check(push[1]['expression'], '_addFees(left, ethAmount)')
    p.check(push[2]['expression'], '_addFees(right, node.ethFees - ethAmount)')
    p.read(push[3], 'node.ethFees', '0')
    settle = p.statements('CapitalState', '_settleOwner')
    p.check(settle[1]['initialValue'], 'owners[owner].account')
    p.check(settle[2]['initialValue'], 'account.positionId')
    p.check(settle[4]['initialValue'], 'commitmentIndex.claim(id)')
    p.check(settle[4]['declarations'][1], 'uint256 ethFees')
    p.check(claim[15]['declarations'][0], 'uint256 ethFees')
    p.check(claim[14]['declarations'][1], 'uint256 addedEth')
    payout = p.statements('CapitalLifecycleDelegate', 'claimEarnings')
    p.check(payout[1]['expression'], '_settleOwner(_capitalOwner())')
    p.check(payout[2]['initialValue'], 'owners[_capitalOwner()].account')
    p.check(payout[3]['initialValue'], 'owner.feesAttoEth')
    p.read(payout[4], 'owner.feesAttoEth', '0')
    p.check(payout[5]['expression'], '_sendCollateral(recipient, ethAmount)')
    p.lines = ['import Inv62Source', 'namespace Inv22.Source', 'open Inv62']
    for name, expr, lhs, rhs, op in (
        ('settleFee', settle[8]['expression'], 'account.feesAttoEth', 'ethFees', '+'),
        ('principal', claim[16]['initialValue'], 'bid.filledLots', 'cohort.repPerLot', '*'),
        ('removeLots', claim[18]['expression'], 'cohort.remainingLots', 'bid.filledLots', '-'),
        ('award', claim[26]['expression'], 'account.feesAttoEth', 'ethFees', '+'),
        ('removeRep', move[9]['expression'], 'from.rep', 'rep', '-'),
        ('mergeRep', merge[7]['expression'], 'to.rep', 'rep', '+'),
    ):
        p.word(name, expr, lhs, rhs, op)
    (work / 'Inv22Source.lean').write_text('\n'.join([*p.lines, 'end Inv22.Source', '']))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--toolchain', required=True, type=Path)
    parser.add_argument('--solidcore', required=True, type=Path)
    args = parser.parse_args()
    solc = args.solc.resolve()
    lean = args.toolchain.resolve() / 'bin/lean'
    if 'Version: 0.8.35+' not in run(solc, '--version', text=True):
        raise SystemExit('Expected solc 0.8.35')
    if 'version 4.28.0,' not in run(lean, '--version', text=True):
        raise SystemExit('Expected Lean 4.28.0')
    solidcore = args.solidcore.resolve()
    commit = run('git', 'rev-parse', 'HEAD', cwd=solidcore, text=True).strip()
    if commit != '6f899b80263ba63aa69b46aed4907c9e37e0b06e':
        raise SystemExit('Unexpected SolidCore base commit')
    cache = solidcore / '.lake'
    if not (cache / 'build/lib/lean/SolidCore/Solidity/Interpreter.olean').is_file():
        raise SystemExit('Expected a previously built patched SolidCore cache')
    with TemporaryDirectory(prefix='inv22-') as tmp:
        work = Path(tmp)
        bind(work, solc)
        for package, names in (
            ('inv61', ('Inv61',)), ('inv62', ('Inv62Words', 'Inv62')),
            ('inv22', ('Inv22', 'IndexFees', 'Controls')),
        ):
            for name in names:
                file = f'{name}.lean'
                shutil.copyfile(HERE.parent / package / file, work / file)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (
            work, cache / 'build/lib/lean', *sorted((cache / 'packages').glob('*/.lake/build/lib/lean')),
        ))))
        for name in ('Inv61Source', 'Inv61', 'Inv62Words', 'Inv62Source', 'Inv62',
                     'Inv22Source', 'IndexFees', 'Inv22', 'Controls'):
            result = run(lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean',
                         cwd=work, env=env, text=True)
            if name in ('IndexFees', 'Inv22'):
                for line in result.splitlines():
                    axioms = re.fullmatch(r"'[^']+' depends on axioms: \[(.*)\]", line)
                    if axioms and set(axioms[1].split(', ')) - {'propext', 'Classical.choice', 'Quot.sound'}:
                        raise SystemExit(line)
                print(result, end='')
    print('INV-22 source correspondence, proof checks, and focused controls passed')


if __name__ == '__main__':
    main()
