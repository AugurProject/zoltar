"""Replay the baseline-708df98748 INV-22 delivery projection with native Lean and solc."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory, gettempdir
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
BASE = '708df98748e892a422b76b56dd1a8f89ce926134'
CATALOG = 'docs/reference/invariants.html'
CLAUSE = (
    'A winner detached from the aggregate position owns its accrued fees through detachment. '
    'Further fees credited to the remaining winners cannot flow back to it. '
    'The two tokens’ budgets each reconcile to detached credits plus remaining credits.'
)
ANCHORS = {
    'CapitalRepairAuctionDelegate': {
        'materializeBid': (
            'address bidder = bid.bidder;', 'owners[bidder]', 'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
            'repairAuctionBidClaimed[bidId] = true;', 'state.unclaimedRepairAuctionBids -= 1;',
            'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
            '(, uint256 addedEth, ) = commitmentIndex.claim(cohort.positionId);',
            'uint256 ethFees = auction.claimAndRemoveFees(bidId, addedEth);',
            'uint256 principal = bid.filledLots * cohort.repPerLot;',
            'uint256 commitment = bid.filledLots * cohort.commitmentPerLot;',
            'cohort.remainingLots -= bid.filledLots;', 'uint96 id = account.positionId;',
            'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
            'account.positionId = id;', 'account.feesAttoEth += ethFees;',
        ),
    },
    'CapitalLedger': {
        'materializeRepairAuctionBids': ('_checkpointAccounting();', '_materializeRepairAuctionBid(bidIds[slot])'),
        'takeOverRepairAuctionBid': ('_checkpointAccounting();', '_materializeRepairAuctionBid(bidId)', 'return _takeOver(id,'),
        'claimEarnings': ('_checkpointAccounting();', 'abi.encodeCall(lifecycleDelegate.claimEarnings, (recipient))'),
    },
    'CapitalState': {
        '_settleOwner': (
            'owners[owner].account', 'account.positionId', 'if (id == 0) return;',
            'commitmentIndex.claim(id)', 'account.freeAttoRep += rep;', 'totalFreeAttoRep += rep;',
            'retirementCashAttoRep -= rep;', 'account.feesAttoEth += ethFees;',
            'if (commitment == 0) account.positionId = 0;',
        ),
        '_capitalOwner': ('msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender',),
        '_sendCollateral': ('if (amount == 0) return;', 'withdrawCapitalCash();', 'collateralToken(), recipient, amount'),
    },
    'CapitalLifecycleDelegate': {
        'claimEarnings': ('_settleOwner(_capitalOwner());', 'owners[_capitalOwner()].account',
                          'owner.feesAttoEth', 'owner.feesAttoEth = 0;', '_sendCollateral(recipient, ethAmount);'),
    },
    'CommitmentIndex': {
        'claim': ('_touch(id);', 'if (leaf.retired && !position.retiredRepClaimed)', 'releasedRep = leaf.rep;',
                  'position.retiredRepClaimed = true;', 'ethFees = leaf.ethFees;', 'leaf.ethFees = 0;'),
        'moveRepairAuctionShare': (
            'require(id != receiverId', '_touch(id);', '_detach(0, source.node);', 'from.rep -= rep;',
            'from.commitment -= commitment;', '_reinsert(source);',
            '_create(owner, 0, rep, commitment, from.price, 0, 0)', '_touch(receiverId);',
            'to.rep += rep;', 'to.commitment += commitment;', '_reinsert(receiver);',
        ),
        '_create': ('rep: rep, commitment: commitment, ethFees: 0', 'Position({owner: owner,'),
    },
    'CommitmentTree': {
        '_preview': ('ethFees += node.ethFees;', 'Math.mulDiv(ethFees, nodes[node.left].commitment, node.commitment)',
                     'child == node.left ? leftEth : ethFees - leftEth'),
    },
}


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def pinned(path):
    relative = path.relative_to(REPO).as_posix()
    contents = path.read_bytes()
    require(PR3.matches(relative, git('cat-file', 'blob', f'{BASE}:{relative}'), contents), f'Input drift: {relative}')
    return contents


def load(path):
    pinned(path)
    spec = importlib.util.spec_from_file_location(path.parent.name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind(solc):
    paths = ('solidity/contracts', CATALOG)
    require(not git('diff', '--name-only', BASE, '--', *paths), 'Production or catalogue drift')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *paths), 'Unexpected production input')
    catalogue = pinned(REPO / CATALOG).decode()
    clauses = re.findall(r'id="inv-22".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require([' '.join(clause.split()) for clause in clauses] == [CLAUSE], 'INV-22 clause drift')

    claim_order = load(FORMAL / 'inv61/ClaimOrder/replay.py')
    projection = load(FORMAL / 'inv62/replay.py')
    anchors = {key.removeprefix('SecurityPool'): value for key, value in claim_order.ANCHORS.items()
               if key != 'SecurityPoolForkCoordinator'}
    for contract, functions in ANCHORS.items():
        anchors[contract] = {**anchors.get(contract, {}), **functions}
    entries = [f'{projection.BASE}SecurityPool{name}.sol' for name in sorted(anchors)]
    request = {
        'language': 'Solidity',
        'sources': {path: {'urls': [path]} for path in entries},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output([solc, '--base-path', '.', '--standard-json'],
                                                cwd=REPO / 'solidity', input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    sources = output['sources']
    contents = {path: pinned(REPO / 'solidity' / path) for path in sources}
    for owner, functions in anchors.items():
        file = f'{projection.BASE}SecurityPool{owner}.sol'
        contract, = (node for node in sources[file]['ast']['nodes']
                     if node.get('name') == f'SecurityPool{owner}')
        for name, sequence in functions.items():
            body, = (node['body'] for node in contract['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == name)
            start, size, _ = map(int, body['src'].split(':'))
            source = contents[file][start + 1:start + size - 1].decode()
            rest = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())
            for anchor in sequence:
                _, found, rest = rest.partition(anchor)
                require(found, f'Missing {owner}.{name}: {anchor}')
    return projection.Projection(sources, contents)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    lean, solc = (Path(shutil.which(exe) or exe).resolve() for exe in (args.lean, args.solc))
    require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in subprocess.check_output([solc, '--version'], text=True),
            'Expected native solc 0.8.35')
    scratch = Path(gettempdir()).resolve()
    require(not scratch.is_relative_to(REPO), 'Temporary directory must be outside the repository')
    with TemporaryDirectory(prefix='inv22-delivery-', dir=scratch) as tmp:
        work = Path(tmp)
        p = bind(solc)
        # Reuse the published AST binder without invoking its historical replay.
        inv22 = load(HERE.parent / 'replay.py')
        inv22.BASELINE = BASE
        pinned(FORMAL / 'inv62/replay.py')
        inv22.bind(work, solc)

        # The published arithmetic projection uses only these four definitions
        # from Inv62Words. Reuse its exact Nat operations without SolidCore.
        words = pinned(FORMAL / 'inv62/Inv62Words.lean').decode()
        ops = [line for line in words.splitlines() if re.match(r'(?:abbrev|def) (limit|add|mul|sub) ', line)]
        require(len(ops) == 4, 'Unexpected Inv62Words operations')
        ops[0] = 'def limit : Nat := 2^256'
        (work / 'Inv62Words.lean').write_text('import Std.Tactic\nnamespace Inv62\n' +
                                            '\n'.join(ops) + '\nend Inv62\n')

        # Replace two Mathlib tactics in the pinned proof with their core
        # classical argument. The theorem statements and definitions stay intact.
        inv62_proof = pinned(FORMAL / 'inv62/Inv62.lean').decode()
        # Both substitutions must apply; a silent no-op would compile the Mathlib tactics.
        for marker in ('    by_contra failure\n    push Not at failure',
                       '              Nat.not_lt_of_ge (failure (Nat.pos_of_ne_zero positive) distinct available)'):
            require(inv62_proof.count(marker) == 1, 'Unexpected INV-62 proof shape for the core-tactic substitution')
        inv62_proof = inv62_proof.replace(
            '    by_contra failure\n    push Not at failure',
            '    apply Classical.byContradiction\n    intro failure',
        ).replace(
            '              Nat.not_lt_of_ge (failure (Nat.pos_of_ne_zero positive) distinct available)',
            '              fun fit => failure ⟨Nat.pos_of_ne_zero positive, distinct, available, fit⟩',
        )
        (work / 'Inv62.lean').write_text(inv62_proof)

        p.lines = ['import Inv22', 'namespace Delivery.Source', 'open Inv62']
        claim = p.statements('CapitalRepairAuctionDelegate', 'materializeBid')
        move = p.statements('CommitmentIndex', 'moveRepairAuctionShare')
        p.word('commitment', claim[17]['initialValue'], 'bid.filledLots', 'cohort.commitmentPerLot', '*')
        p.word('mergeCommitment', move[12]['falseBody']['statements'][8]['expression'],
               'to.commitment', 'commitment', '+')
        (work / 'DeliverySource.lean').write_text('\n'.join([*p.lines, 'end Delivery.Source', '']))
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        for relative, module in (
            ('inv61/Inv61.lean', 'Inv61'), ('inv61/ClaimOrder/Proof.lean', 'ClaimOrder'),
            ('inv22/IndexFees.lean', 'IndexFees'), ('inv22/Inv22.lean', 'Inv22'),
        ):
            (work / f'{module}.lean').write_bytes(pinned(FORMAL / relative))
        shutil.copyfile(HERE / 'Proof.lean', work / 'Proof.lean')
        for module in ('Inv61Source', 'Inv61', 'ClaimOrder', 'Inv62Words', 'Inv62Source', 'Inv62',
                       'Inv22Source', 'IndexFees', 'Inv22', 'DeliverySource', 'Proof'):
            source = f'{module}.lean'
            # Print axiom names in full: Lean 4.36 shortens them under `open Classical`.
            result = subprocess.run([lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', f'{module}.olean', source],
                                    cwd=work, env=env, text=True, stdout=subprocess.PIPE)
            if result.returncode:
                raise SystemExit(result.stdout)
            for report in re.findall(r'depends on axioms: \[(.*?)\]', result.stdout):
                require(set(report.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'}, result.stdout)
            if module == 'Proof':
                expected = {
                    'committed_operands', 'committed_booking', 'pending_frame', 'live_fill',
                    'committed_projection', 'checked_delivery_operands', 'committed_backing',
                    'repeated_claim', 'payout_frame', 'delivery_budget',
                }
                reports = re.findall(r"^'Delivery\.(\w+)' ", result.stdout, re.M)
                require(len(reports) == len(expected) and set(reports) == expected,
                        f'Unexpected delivery axiom reports: {result.stdout}')
                print(result.stdout, end='')
    print('INV-22 Delivery source binding and native Lean replay passed')


if __name__ == '__main__':
    main()
