"""Bind the INV-61 projection to baseline Solidity and replay the Lean proof."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
BASE = 'fcaeb34162055f7a2498f729b3b17b9f1480fb40'
POOL = 'contracts/statoblast/'
CATALOGUE = 'docs/reference/invariants.html'
CLAUSE = (
    'If a fixed collateral fee award goes to the aggregate auction position before any further '
    'winning bid is claimed, the <em>individual</em> amounts that belong to each winning bid are '
    'independent of the order in which bids are claimed. Each matches the preview taken before '
    'that bid is claimed. Later fee accrual changes the set of eligible owners and begins a new comparison.'
)
PARTITION = '''
leftBudget = Math.mulDiv(budget, left, total);
uint256 throughOwn = Math.mulDiv(budget, left + own, total);
ownBudget = throughOwn - leftBudget;
rightBudget = budget - throughOwn;
'''
ANCHORS = {
    'SecurityPoolForkCoordinator': {
        '_settleBranchRepairAuction': ('repairAuction.finalize()', 'if (result.filledLots != 0)',
                                      '.installRepairAuctionCohort(address(repairAuction), result.filledLots,'),
    },
    'SecurityPoolUniformPriceRepairAuction': {
        'previewBid': ('uint256 before = _bidPrefix(bidId);', 'fill.bidder = bid.bidder;',
                       'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);'),
        '_acceptedPrefix': ('Math.min(rawLots, clearing.filledLots)',),
        '_remainingWeight': ('_acceptedPrefix(start + node.subtreeLots) - _acceptedPrefix(start) - node.removedLots',),
        '_feeWeights': ('before = start + nodes[node.left].subtreeLots', '_remainingWeight(node.left, start)',
                        'bids[id].feesRemoved ? 0', '_remainingWeight(id, start)'),
        'allocateAndRemoveFees': ('!bids[bidId].feesRemoved', 'nodes[root].pendingAttoEth +=',
                                  '_removeFees(root, bidId, 0, fill.filledLots)', 'bids[bidId].feesRemoved = true'),
        'previewBidFees': ('fill.filledLots == 0 || bids[bidId].feesRemoved', '_feeWeights(id, start)',
                           '_partition(', 'node.pendingAttoEth) + addedAttoEth', 'node.ownedAttoEth) + ownEth',
                           '_before(bidId, id)', 'addedAttoEth = leftEth', 'addedAttoEth = rightEth'),
        '_pushFees': ('if (eth == 0) return', '_feeWeights(id, start)', '_partition(eth, leftWeight, ownWeight, total)',
                      'node.pendingAttoEth = 0', 'node.ownedAttoEth +=', 'nodes[node.left].pendingAttoEth +=',
                      'nodes[node.right].pendingAttoEth +='),
        '_removeFees': ('_pushFees(id, start)', 'eth = node.ownedAttoEth', 'node.ownedAttoEth = 0',
                        '_before(target, id)', '_removeFees(node.left, target, start, weight)',
                        '_removeFees(node.right, target, start + nodes[node.left].subtreeLots + bids[id].lots, weight)',
                        'node.removedLots +='),
        'refundBid': ('bid.settled = true;', 'Collateral.send('),
    },
    'SecurityPoolCapitalRepairAuctionDelegate': {
        'install': ('commitmentIndex.importPosition(adapter,', 'repairAuctionCohort = RepairAuctionCohort('),
        'materializeBid': ('auction.bidPosition(bidId)', 'address bidder = bid.bidder', 'owners[bidder]',
                           'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
                           'repairAuctionBidClaimed[bidId] = true;', 'state.unclaimedRepairAuctionBids -= 1;',
                           'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
                           'commitmentIndex.claim(cohort.positionId)', 'auction.claimAndRemoveFees(bidId, addedEth)',
                           'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder,',
                           'account.feesAttoEth += ethFees;', 'return id;'),
        'previewRepairAuctionPositions': ('result.bidder = bid.bidder', 'result.claimed = host.repairAuctionBidClaimed(',
                                          'if (result.claimed) continue;', 'index.accountOf(cohortId)',
                                          'result.earnedAttoEth = auction.previewBidFees('),
    },
    'SecurityPoolCapitalLedger': {
        'materializeRepairAuctionBids': ('_checkpointAccounting()', '_materializeRepairAuctionBid('),
        'takeOverRepairAuctionBid': ('_checkpointAccounting()', '_materializeRepairAuctionBid(', 'return _takeOver('),
        '_materializeRepairAuctionBid': ('DelegateCall.invoke(address(repairAuctionDelegate)', 'repairAuctionDelegate.materializeBid'),
        'repairAuctionPositions': ('repairAuctionDelegate.previewRepairAuctionPositions(',),
    },
    'SecurityPoolRepairAuction': {
        'bidPosition': ('engine.previewBid(bidId)', 'BidPosition(fill.bidder, fill.filledLots)'),
        'claimAndRemoveFees': ('engine.allocateAndRemoveFees(bidId, addedAttoEth)',),
        'previewBidFees': ('engine.previewBidFees(bidId, addedAttoEth)',),
    },
    'SecurityPoolCommitmentIndex': {
        'claim': ('_touch(id)', 'ethFees = leaf.ethFees', 'leaf.ethFees = 0'),
        'accountOf': ('_preview(position.node)', 'account.ethFees = ethFees'),
        'moveRepairAuctionShare': ('require(id != receiverId', '_touch(id)', '_detach(0, source.node)',
                                   'from.commitment -= commitment', '_reinsert(source)'),
        '_reinsert': ('if (leaf.commitment != 0) _insert(position.batch, position.node)',),
    },
    'SecurityPoolCommitmentTree': {
        '_insert': ('_push(cursor)', '_attach(batch, parent, cursor, branch)'),
        '_rotateLeft': ('_push(id)', '_push(replacement)'),
        '_rotateRight': ('_push(id)', '_push(replacement)'),
        '_touch': ('path[depth++] = cursor', '_push(path[--depth])'),
        '_preview': ('ethFees += node.ethFees', 'Math.mulDiv(ethFees, nodes[node.left].commitment, node.commitment)',
                     'child == node.left ? leftEth : ethFees - leftEth'),
        '_push': ('Math.mulDiv(node.ethFees, left.commitment, node.commitment)', '_addFees(left, ethAmount)',
                  '_addFees(right, node.ethFees - ethAmount)', 'node.ethFees = 0'),
    },
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(args, **kwargs):
    return subprocess.check_output(args, timeout=120, **kwargs)


def pinned(repo, path):
    return run(['git', 'show', f'{BASE}:{path}'], cwd=repo)


def check_pinned(repo, path):
    data = (repo / path).read_bytes()
    require(PR3.matches(path, pinned(repo, path), data, repo), f'{BASE} input drift: {path}')
    return data


def bind(repo, work, solc):
    catalogue = check_pinned(repo, CATALOGUE).decode()
    properties = re.findall(r'id="inv-61".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require([' '.join(entry.split()) for entry in properties] == [CLAUSE], 'INV-61 clause drift')

    # Use the checkout's source bytes. Mirror only Solidity files into scratch
    # so the oracle's exact-version pragma can be adapted for this AST pass.
    for source in (repo / 'solidity/contracts').rglob('*.sol'):
        local = work / source.relative_to(repo / 'solidity')
        local.parent.mkdir(parents=True, exist_ok=True)
        text = source.read_bytes()
        if local.is_relative_to(work / (POOL + 'openOracle')):
            text = text.replace(b'pragma solidity 0.8.28;', b'pragma solidity 0.8.35;')
        local.write_bytes(text)
    request = {
        'language': 'Solidity',
        'sources': {POOL + name + '.sol': {'urls': [POOL + name + '.sol']} for name in sorted(ANCHORS)},
        'settings': {
            'remappings': ['@openzeppelin/contracts/=' + POOL + 'openOracle/openzeppelin/contracts/'],
            'outputSelection': {'*': {'': ['ast']}},
        },
    }
    result = json.loads(run([solc, '--standard-json', '--base-path', '.'], cwd=work,
                            input=json.dumps(request), text=True))
    errors = [issue['formattedMessage'] for issue in result.get('errors', []) if issue['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    for path in result['sources']:
        check_pinned(repo, 'solidity/' + path)

    def body(owner, name):
        path = POOL + owner + '.sol'
        contract, = (node for node in result['sources'][path]['ast']['nodes']
                     if node['nodeType'] == 'ContractDefinition' and node['name'] == owner)
        function, = (node for node in contract['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == name)
        start, length, _ = map(int, function['body']['src'].split(':'))
        source = (work / path).read_bytes()[start + 1:start + length - 1].decode()
        return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())

    for owner, functions in ANCHORS.items():
        for name, anchors in functions.items():
            rest = body(owner, name)
            for anchor in anchors:
                _, found, rest = rest.partition(anchor)
                require(found, f'Missing ordered anchor {owner}.{name}: {anchor}')
    require(body('SecurityPoolUniformPriceRepairAuction', '_partition') == ' '.join(PARTITION.split()),
            'Unsupported _partition')
    # The existing binder emits the partition model consumed by Inv61.lean.
    # Run it only after also checking the current baseline and typed source path.
    return run(['python3', '-I', '-B', HERE.parent / 'bind-source.py', repo], text=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default=os.environ.get('LEAN', 'lean'))
    parser.add_argument('--solc', default=os.environ.get('SOLC_035', 'solc-0.8.35'))
    args = parser.parse_args()
    lean = Path(shutil.which(args.lean) or args.lean).resolve()
    solc = Path(shutil.which(args.solc) or args.solc).resolve()
    repo = Path(run(['git', 'rev-parse', '--show-toplevel'], cwd=HERE, text=True).strip())
    require(run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in run([solc, '--version'], text=True), 'Expected native solc 0.8.35')
    scratch = Path(tempfile.gettempdir()).resolve()
    require(not scratch.is_relative_to(repo), 'Temporary directory must be outside the repository')
    with tempfile.TemporaryDirectory(prefix='inv61-claim-order-', dir=scratch) as tmp:
        work = Path(tmp)
        check_pinned(repo, 'formal/solidcore/inv61/Inv61.lean')
        check_pinned(repo, 'formal/solidcore/inv61/bind-source.py')
        (work / 'Inv61Source.lean').write_text(bind(repo, work, solc))
        shutil.copyfile(HERE.parent / 'Inv61.lean', work / 'Inv61.lean')
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        for module in ('Inv61Source', 'Inv61'):
            run([lean, '-DwarningAsError=true', '-o', f'{module}.olean', f'{module}.lean'], cwd=work, env=env)
        proof = run([lean, '-DwarningAsError=true', HERE / 'Proof.lean'], cwd=work, env=env, text=True)
        expected = {'snapshot_weight', 'remove_projection', 'prefix_inputs', 'epoch_claim',
                    'committed_claim', 'same_bid_two_orders', 'fresh_live', 'later_eligibility',
                    'committed_winner_remaining', 'later_epoch_claim', 'final_winner_no_later_claim',
                    'later_credit_example', 'final_winner_example'}
        for line in proof.splitlines():
            match = re.fullmatch(r"'ClaimOrder\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
            require(match is not None, f'Unexpected proof output: {line}')
            name, axioms = match.groups()
            require(name in expected and (not axioms or set(axioms.split(', ')) <= {'propext', 'Quot.sound'}),
                    f'Unexpected axiom report: {line}')
            expected.remove(name)
        require(not expected, f'Missing axiom reports: {expected}')
        print(proof, end='')
        print('INV-61 ClaimOrder source binding and proof passed')


if __name__ == '__main__':
    main()
