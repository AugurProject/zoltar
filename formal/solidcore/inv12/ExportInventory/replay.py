"""Bind the ordinary export operands and replay the INV-12 inventory refinement."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
from tempfile import TemporaryDirectory
from unittest.mock import patch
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
BASE = '01e67813d43a35c540fc41365e14bd09a9a0a4a8'
FREEZE = runpy.run_path(str(HERE.parent / 'FreezeInventory/replay.py'))
REPO, require, git, tool = (FREEZE[name] for name in ('REPO', 'require', 'git', 'tool'))


def bind_export(solc):
    choices = runpy.run_path(str(HERE.parent / 'Choices/check.py'))
    sources = choices['solidity_inputs']()
    settings = {'remappings': [f'@openzeppelin/={choices["OZ"]}'],
                'outputSelection': {'*': {'': ['ast']}}}
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps(
        {'language': 'Solidity', 'sources': sources, 'settings': settings})))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(output['sources'].keys() == sources.keys(), 'Unexpected compiler source inputs')
    for path in sources:
        require((REPO / path).read_bytes() == git('cat-file', 'blob', f'{BASE}:{path}'),
                f'Export source drift: {path}')
    index = runpy.run_path(str(FORMAL / 'inv09/check.py'))
    projection = index['Projection'](
        {name.removeprefix('solidity/'): info for name, info in output['sources'].items()},
        {info['id']: sources[name]['content'].encode() for name, info in output['sources'].items()},
        {})

    def clauses(contract, method, *expected):
        body = projection.source(projection.body(contract, method))
        rest = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', body, flags=re.S).split())
        for clause in expected:
            _, found, rest = rest.partition(clause)
            require(found, f'Missing {contract}.{method} clause: {clause}')

    clauses('CapitalLifecycleDelegate', 'exportChoice',
            'require(frozen && !owners[owner].exported,',
            'require(owners[owner].unclaimedRepairAuctionBids == 0,',
            '_settleOwner(owner);', 'Owner storage account = owners[owner].account;',
            'uint96 id = account.positionId;', 'if (id != 0) {',
            'SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(id);',
            'if (position.batch != 0) batch = position.batch == commitmentIndex.currentBatch() ? 1 : 2;',
            'choice = ChoicePosition({rep: position.rep, commitment: position.commitment, batch: batch, '
            'remainingCommitment: position.remainingCommitment, retirementOrder: commitmentIndex.retirementOrder(id)});',
            'owners[owner].exported = true;', 'target = _target(account);')
    clauses('CapitalState', '_settleOwner',
            'require(owner != address(repairAuctionCohort.adapter),',
            'Owner storage account = owners[owner].account;', 'uint96 id = account.positionId;',
            'if (id == 0) return;', '(uint256 rep, uint256 ethFees, uint256 commitment) = commitmentIndex.claim(id);',
            'account.freeAttoRep += rep;', 'totalFreeAttoRep += rep;', 'retirementCashAttoRep -= rep;',
            'account.feesAttoEth += ethFees;', 'if (commitment == 0) account.positionId = 0;')
    clauses('CommitmentIndex', 'claim', '_touch(id);', 'Position storage position = positions[id];',
            'Node storage leaf = nodes[position.node];', 'if (leaf.retired && !position.retiredRepClaimed) {',
            'releasedRep = leaf.rep;', 'position.retiredRepClaimed = true;', 'ethFees = leaf.ethFees;',
            'leaf.ethFees = 0;', 'if (!leaf.retired) commitment = leaf.commitment;')
    clauses('CommitmentIndex', 'accountOf', 'Position storage position = positions[id];',
            'if (position.node == 0) return account;', 'Node storage leaf = nodes[position.node];',
            'account.batch = position.batch;', 'account.remainingCommitment = leaf.retainedCommitment;',
            '(bool retired, uint256 ethFees) = _preview(position.node);', 'if (retired) {',
            'if (!position.retiredRepClaimed) account.releasedRep = leaf.rep;',
            '} else {', 'account.rep = leaf.rep;', 'account.commitment = leaf.commitment;')
    clauses('CommitmentTree', '_touch', 'uint256 cursor = positions[id].node;',
            "require(cursor != 0, 'Unknown commitment position');", '_push(path[--depth]);')
    clauses('CommitmentTree', '_push', 'if (node.left == 0) return;', 'node.healthEpoch = 0;',
            '_addFees(left, ethAmount);', '_addFees(right, node.ethFees - ethAmount);', 'node.ethFees = 0;')
    clauses('CommitmentTree', '_preview', 'retired = nodes[leafId].retired;')
    clauses('CapitalLedger', 'exportChoice',
            'abi.decode(DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.exportChoice, (owner))), (ChoicePosition, uint256));')
    clauses('ForkCoordinator', 'choose', '_freeze(source);',
            'require(block.timestamp < zoltar.getForkChoiceDeadline(source),',
            'require(!choices[source][msg.sender].recorded,', 'uint248 child = _prepare(source, outcome);',
            'SecurityPoolCapitalLedger parentCapital = securityPool.capitalLedger(source);',
            'parentCapital.exportChoice(msg.sender);', 'uint256 rep = position.rep;',
            'uint256 commitment = position.commitment;', 'require(rep != 0,',
            'Branch storage branch = branches[child];', 'branch.chosenBacking += rep;',
            'branch.chosenCommitment += commitment;', 'require(fork.commitment != 0,',
            'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);',
            'fork.assignedCash += branch.parentCash - previousCash;',
            'choices[source][msg.sender] = Choice(outcome, true);',
            'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);',
            'emit BranchChosen(source, msg.sender, outcome, rep, commitment);')
    clauses('CapitalLedger', 'importChoice',
            'DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.importChoice, (owner, position, target)));')
    clauses('CapitalLifecycleDelegate', 'importChoice', 'Owner storage account = owners[owner].account;',
            "require(position.commitment != 0 && position.rep != 0, 'Empty fork choice');")
    clauses('RepairAuction', 'submitBid', 'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot);',
            'capital.registerRepairAuctionBidder(msg.sender);')
    clauses('CapitalLedger', 'registerRepairAuctionBidder', 'require(msg.sender == address(',
            'owners[bidder].unclaimedRepairAuctionBids += 1;')
    clauses('CapitalRepairAuctionDelegate', 'materializeBid', 'address bidder = bid.bidder;',
            'OwnerState storage state = owners[bidder];', 'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
            'repairAuctionBidClaimed[bidId] = true;', 'state.unclaimedRepairAuctionBids -= 1;',
            'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
            'uint96 id = account.positionId;', 'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);',
            'account.positionId = id;')
    print(f'Bound ordinary export, committed choice and bid-counter clauses at {BASE[:10]}', flush=True)


P = frozenset({'propext'})
PQ = P | {'Quot.sound'}
PCQ = PQ | {'Classical.choice'}
AXIOMS = {
    'ExportInventory': {
        'choice_commitment': P, 'freeze_owner': PCQ, 'settled_key': P, 'returned_position': P,
        'other_inventory': PCQ, 'from_freeze': PCQ, 'coordinator_event': P, 'coordinator_counters': P,
    },
    'ExportInventoryExamples': {
        'Examples.missing_retired_live': PCQ, 'Examples.detached_retired': PCQ,
        'Examples.delivery_then_choice': PCQ, 'Examples.no_claimed_piece_without_delivery': PCQ,
        'Examples.credited_child': PCQ,
    },
}


def audit(module, output):
    pattern = (r"'Inv12\.ExportInventory\.([\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: frozenset(axioms.replace(',', ' ').split()) for name, axioms in matches}
    require(len(matches) == len(found) and found == AXIOMS[module] and not re.sub(pattern, '', output).strip(),
            f'Unexpected exact axiom reports for {module}:\n{output}')
    print(output, end='', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    require('version 4.36.0,' in tool([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in tool([solc, '--version']), 'Expected native solc 0.8.35')
    dependencies = [f'formal/solidcore/{path}' for path in (
        'inv09', 'inv11', 'inv12/Choices', 'inv12/RecoveryBoundary', 'inv12/FullAllocation',
        'inv12/Journal', 'inv12/FirstFunding', 'inv12/FreezeInventory', 'inv12/check.py',
        'inv12/Inv12.lean', 'inv22', 'inv61', 'inv62',
    )]
    require(not PR3.drift(REPO, BASE, dependencies), 'Replay dependency drift')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *dependencies),
            'Unexpected untracked replay dependency')
    bind_export(solc)
    with TemporaryDirectory(prefix='inv12-export-inventory-') as tmp:
        work = Path(tmp)
        FREEZE['bind'](solc, work)
        prove = FREEZE['prove']
        dependency_axioms = {name: FREEZE['AXIOMS'][name] for name in ('Cohort', 'FreezeInventory')}
        with patch.dict(prove.__globals__, {'AXIOMS': dependency_axioms}):
            prove(lean, solc, solidcore, work)
        roots = [work, work / 'delivery', solidcore / '.lake/build/lib/lean',
                 *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
        env.pop('LEAN_SRC_PATH', None)
        for module in AXIOMS:
            src = work / f'{module}.lean'
            src.write_bytes((HERE / src.name).read_bytes())
            audit(module, tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', src.name],
                               cwd=work, env=env))
    print('INV-12 ordinary committed export inventory replay passed')


if __name__ == '__main__':
    main()
