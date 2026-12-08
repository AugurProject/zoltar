"""Bind the first-freeze inventory cuts and replay their Lean proof at d34bf4232f."""

import argparse
from contextlib import nullcontext
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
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
BASE = 'd34bf4232f0e9e89f292bf1be529fa4435046077'


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def pinned(path):
    name = path.relative_to(REPO).as_posix()
    data = path.read_bytes()
    require(PR3.matches(name, git('cat-file', 'blob', f'{BASE}:{name}'), data), f'Input drift: {name}')
    return data


def tool(command, *, cwd=REPO, env=None, data=None):
    result = subprocess.run(command, cwd=cwd, env=env, input=data, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        raise SystemExit(result.stdout)
    return result.stdout


def bind(solc, work):
    choice = runpy.run_path(str(FORMAL / 'inv12/Choices/check.py'))
    inv09 = runpy.run_path(str(FORMAL / 'inv09/check.py'))
    sources = choice['solidity_inputs']()
    for path in sources:
        pinned(REPO / path)
    settings = {'remappings': [f'@openzeppelin/={choice["OZ"]}'],
                'outputSelection': {'*': {'': ['ast'], '*': ['storageLayout']}}}
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps(
        {'language': 'Solidity', 'sources': sources, 'settings': settings})))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(output['sources'].keys() == sources.keys(), 'Unexpected compiler source inputs')

    prefix = 'solidity/'
    statoblast_sources = {path.removeprefix(prefix): info for path, info in output['sources'].items()}
    statoblast_contracts = {path.removeprefix(prefix): info for path, info in output['contracts'].items()}
    contents = {info['id']: sources[path]['content'].encode() for path, info in output['sources'].items()}
    projection = inv09['Projection'](statoblast_sources, contents, statoblast_contracts)
    (work / 'CurrentSource.lean').write_text(projection.generate())

    def clauses(contract, name, *expected):
        body = projection.body(contract, name)
        rest = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', projection.source(body), flags=re.S).split())
        for clause in expected:
            _, found, rest = rest.partition(clause)
            require(found, f'Missing {contract}.{name} statement: {clause}')
        return body['statements']

    clauses('ForkCoordinator', '_freeze', 'Fork storage fork = forks[universeId];',
            'if (fork.frozen) return;', 'uint256 forkTime = zoltar.getForkTime(universeId);',
            "require(forkTime != 0, 'Native fork missing');",
            "require(clocks[universeId].ready, 'Prepare source branch first');",
            'SecurityPoolCapitalLedger capital = securityPool.capitalLedger(universeId);', 'capital.freeze();',
            '(fork.cash, fork.units) = securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime));',
            'capital.synchronizeDemand(fork.cash);', 'securityPool.reporters().freezeFork(universeId);',
            'fork.backing = capital.frozenBackingAttoRep();',
            'fork.commitment = capital.frozenCommitmentAttoEth();', 'fork.frozen = true;')
    clauses('CapitalLedger', 'freeze', "require(zoltar.getForkTime(universeId()) != 0, 'Universe has not forked');",
            'if (frozen) return;', '_checkpointAccounting();',
            '(frozenBackingAttoRep, frozenCommitmentAttoEth) = commitmentIndex.totals();', 'frozen = true;')
    clauses('CommitmentIndex', '_currentRoot', 'return currentBatch == 0 ? 0 : roots[currentBatch];')
    totals = clauses('CommitmentIndex', 'totals', 'Node storage active = nodes[roots[0]];',
                     'Node storage current = nodes[_currentRoot()];', 'Node storage next = nodes[roots[nextBatch]];',
                     'return (active.rep + current.rep + next.rep, active.commitment + current.commitment + next.commitment);')
    refresh = clauses('CommitmentTree', '_refresh', 'Node storage node = nodes[nodeId];',
                      'Node storage left = nodes[node.left];', 'Node storage right = nodes[node.right];',
                      'node.commitment = left.commitment + right.commitment;')
    clauses('CommitmentIndex', '_create', 'id = ++lastPositionId;', 'uint256 node = ++lastNode;',
            'commitment: commitment,', 'positionId: id,', 'retired: false,',
            'positions[id] = Position({owner: owner, batch: batch, node: node,',
            '_insert(batch, node);')
    clauses('CommitmentIndex', 'accountOf', 'Position storage position = positions[id];',
            'Node storage leaf = nodes[position.node];', 'account.owner = position.owner;',
            'account.batch = position.batch;', 'if (retired) {', 'account.releasedRep = leaf.rep;',
            '} else {', 'account.commitment = leaf.commitment;')
    clauses('CommitmentIndex', '_reinsert', 'if (leaf.commitment != 0) _insert(position.batch, position.node);')
    clauses('CommitmentIndex', 'retire', '_detach(position.batch, position.node);',
            'if (leaf.retainedCommitment == 0) {', 'leaf.retired = true;',
            '} else {', 'leaf.commitment = leaf.retainedCommitment;', '_reinsert(position);')
    clauses('CommitmentIndex', '_promote', 'if (_currentRoot() != 0) return;', 'currentBatch = 0;',
            'if (roots[nextBatch] == 0) return;', 'currentBatch = nextBatch;', '++nextBatch;')
    clauses('ForkCoordinator', '_settleBranchRepairAuction', 'SecurityPoolRepairAuction repairAuction = branch.repairAuction;',
            'result = repairAuction.finalize();', 'if (result.filledLots != 0)',
            'securityPool.capitalLedger(child).installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());')
    clauses('CapitalRepairAuctionDelegate', 'install', 'address(repairAuctionCohort.adapter) == address(0)',
            'lots != 0', 'uint256 commitment = lots * commitmentPerLot;',
            'uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0);',
            'repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot});')
    claims = clauses('CapitalRepairAuctionDelegate', 'materializeBid',
                     'auction = _repairAuction(forkAuthority, universeId());', 'bid = auction.bidPosition(bidId);',
                     'address bidder = bid.bidder;', 'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
                     'repairAuctionBidClaimed[bidId] = true;', 'if (bid.filledLots == 0) return account.positionId;',
                     'auction.claimAndRemoveFees(bidId, addedEth);',
                     'uint256 commitment = bid.filledLots * cohort.commitmentPerLot;',
                     'cohort.remainingLots -= bid.filledLots;',
                     'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);')
    move = clauses('CommitmentIndex', 'moveRepairAuctionShare', 'Position storage source = positions[id];',
                   'Node storage from = nodes[source.node];', 'require(source.batch == 0',
                   '_detach(0, source.node);', 'from.commitment -= commitment;', '_reinsert(source);',
                   'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
                   'to.commitment += commitment;')
    clauses('RepairAuction', 'finalize', 'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);')
    clauses('RepairAuction', 'bidPosition', 'return BidPosition(bidder, 0);',
            'fill = engine.previewBid(bidId);', 'return BidPosition(fill.bidder, fill.filledLots);')
    clauses('RepairAuction', 'claimAndRemoveFees', 'return engine.allocateAndRemoveFees(bidId, addedAttoEth);')
    engine = 'UniformPriceRepairAuction'
    clauses(engine, 'finalize', 'result = previewFinalization(maximumFilledLots, floorAttoRepPerLot);',
            'clearing = result;', 'finalized = true;')
    clauses(engine, 'previewFinalization', 'result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);',
            'if (result.filledLots == 0) return result;',
            'bids[_lotAt(result.filledLots)].minimumAttoRepPerLot;')
    clauses(engine, '_lotAt', "require(id != 0, 'Auction demand does not cover its clearing limit');",
            'uint256 left = nodes[node.left].subtreeLots;', 'else if (ordinal <= left + bids[id].lots) return id;',
            'ordinal -= left + bids[id].lots;')
    clauses(engine, '_bidPrefix', 'uint256 id = root;', 'while (id != target)', 'if (_before(target, id)) id = node.left;',
            'lots += nodes[node.left].subtreeLots + bids[id].lots;',
            'return lots + nodes[nodes[id].left].subtreeLots;')
    clauses(engine, '_acceptedPrefix', 'return Math.min(rawLots, clearing.filledLots);')
    clauses(engine, 'previewBid', 'uint256 before = _bidPrefix(bidId);', 'fill.bidder = bid.bidder;',
            'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);')
    clauses(engine, 'allocateAndRemoveFees', 'Fill memory fill = previewBid(bidId);',
            'require(fill.filledLots > 0 && !bids[bidId].feesRemoved,',
            '_removeFees(root, bidId, 0, fill.filledLots);', 'bids[bidId].feesRemoved = true;')

    def layout(contract):
        name = f'SecurityPool{contract}'
        return statoblast_contracts[f'contracts/statoblast/{name}.sol'][name]['storageLayout']

    def fields(contract, expected, struct=None):
        data = layout(contract)
        storage = {member['label']: member for member in data['storage']}
        if struct:
            variable, key = struct
            typ = data['types'][storage[variable]['type']]
            if key:
                require(typ.get('key') == key, f'Unexpected {contract}.{variable} key type')
                typ = data['types'][typ['value']]
            storage = {member['label']: member for member in typ['members']}
        for name, typ in expected.items():
            require(storage[name]['type'] == typ, f'Unexpected {contract}.{name} type')

    fields('ForkCoordinator', {'cash': 't_uint256', 'commitment': 't_uint256', 'frozen': 't_bool'},
           ('forks', 't_uint248'))
    fields('CapitalLedger', {'frozenCommitmentAttoEth': 't_uint256', 'frozen': 't_bool'})
    fields('CapitalLedger', {'positionId': 't_uint96', 'remainingLots': 't_uint256',
                             'commitmentPerLot': 't_uint256'}, ('repairAuctionCohort', None))
    fields('CommitmentIndex', {'currentBatch': 't_uint96', 'nextBatch': 't_uint96',
                               'roots': 't_mapping(t_uint96,t_uint256)'})
    fields('CommitmentIndex', {'owner': 't_address', 'batch': 't_uint96', 'node': 't_uint256'},
           ('positions', 't_uint96'))
    fields('CommitmentIndex', {'positionId': 't_uint96', 'retired': 't_bool', 'commitment': 't_uint256'},
           ('nodes', 't_uint256'))

    projection.lines = ['import Word', '', 'namespace Inv12.FreezeInventory.Source', 'open Inv09']
    total = totals[-1]['expression']['components'][1]
    projection.word('totalFirst', total['leftExpression'], 'active.commitment', '+', 'current.commitment')
    projection.word('totalLast', total, 'active.commitment + current.commitment', '+', 'next.commitment')
    projected_refresh, = (stmt['expression'] for stmt in refresh if
                          stmt['nodeType'] == 'ExpressionStatement'
                          and projection.source(stmt['expression'].get('leftHandSide', stmt)) == 'node.commitment')
    projection.word('refresh', projected_refresh['rightHandSide'], 'left.commitment', '+', 'right.commitment')

    def sub_assignment(name, statements, lhs, rhs):
        expr, = (stmt['expression'] for stmt in statements if stmt['nodeType'] == 'ExpressionStatement'
                 and stmt['expression'].get('operator') == '-='
                 and projection.source(stmt['expression']['leftHandSide']) == lhs)
        projection.check(expr['rightHandSide'], rhs)
        require(all(expr[side]['typeDescriptions']['typeString'] == 'uint256'
                    for side in ('leftHandSide', 'rightHandSide')), f'Unexpected {name} arithmetic width')
        projection.lines.append(f'def {name} (a b : Nat) : Option Nat := Inv09.Word.sub a b')

    sub_assignment('removeLots', claims, 'cohort.remainingLots', 'bid.filledLots')
    sub_assignment('removeCommitment', move, 'from.commitment', 'commitment')
    (work / 'FreezeSource.lean').write_text('\n'.join([*projection.lines, 'end Inv12.FreezeInventory.Source', '']))
    print(f'Bound freeze, index, and cohort bodies and layouts at {BASE[:10]}', flush=True)


P = frozenset({'propext'})
PQ = P | {'Quot.sound'}
PCQ = PQ | {'Classical.choice'}
AXIOMS = {
    'Cohort': {
        'prefix_fills': PQ, 'installed_lots': PQ, 'winners_spec': P,
        'Marginal.bounds': PCQ, 'Run.balance': PCQ, 'removed_bid': PCQ,
        'weighted_lots': P, 'Run.inventory': PCQ,
    },
    'FreezeInventory': {
        'Checked.nonzero': frozenset(), 'Checked.stored': P, 'Checked.position': P, 'RootRead.stored': P,
        'Roots.current_absent': P, 'Roots.position': P, 'Roots.distinct_positions': PQ,
        'CohortRead.leaf': PCQ, 'CohortRead.exhausted': PCQ, 'CohortRead.live_iff': PCQ,
        'current_projection': P, 'cut_bid_ids': PCQ, 'cut_represented': PCQ,
        'outstanding_bid_ids': PCQ, 'freeze_inventory': PCQ, 'first_funding_freeze': PCQ,
    },
    'Examples': {
        'Examples.fills_at_boundary': frozenset(), 'Examples.three_root_partial': PCQ,
        'Examples.sentinel_and_last_removal': PCQ, 'Examples.first_funding_bridge': PCQ,
    },
}


def audit(module, output):
    namespace = 'Inv12.FreezeInventory.'
    reports = {}
    pattern = (rf"'({re.escape(namespace)}[\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = list(re.finditer(pattern, output))
    for match in matches:
        name, axioms = match.groups()
        name = name.removeprefix(namespace)
        require(name not in reports, f'Duplicate axiom report: {name}')
        reports[name] = frozenset(axioms.replace(',', ' ').split()) if axioms else frozenset()
    require(not re.sub(pattern, '', output).strip() and reports == AXIOMS[module],
            f'Unexpected exact axiom reports for {module}:\n{output}')
    print(output, end='', flush=True)


def prove(lean, solc, solidcore, work):
    # Build only the imports used by this proof and the new fixtures.
    recovery = runpy.run_path(str(FORMAL / 'inv12/RecoveryBoundary/replay.py'))
    recovery['replay'](solc, lean, work)
    delivery = runpy.run_path(str(FORMAL / 'inv22/Delivery/replay.py'))
    delivery_work = work / 'delivery'
    delivery_work.mkdir()
    with patch.dict(delivery['main'].__globals__,
                    {'TemporaryDirectory': lambda **_: nullcontext(delivery_work)}), \
         patch.object(sys, 'argv', [sys.argv[0], '--lean', str(lean), '--solc', str(solc)]):
        delivery['main']()

    slots = runpy.run_path(str(FORMAL / 'inv11/ChildSlots/replay.py'))
    roots = [work, delivery_work, solidcore / '.lake/build/lib/lean',
             *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    slots['verify_key_modules'](roots)
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)

    for path in ('inv09/Word', 'inv09/Path', 'inv09/Eligibility', 'inv09/Cursor',
                 'inv11/ChildSlots/ChildSlots', 'inv12/FullAllocation/FullAllocation',
                 'inv12/Journal/Journal', 'inv12/FirstFunding/FirstFunding'):
        source = FORMAL / (path + '.lean')
        (work / source.name).write_bytes(pinned(source))
    for module in AXIOMS:
        (work / f'{module}.lean').write_bytes((HERE / f'{module}.lean').read_bytes())

    for module in ('Word', 'CurrentSource', 'Path', 'Eligibility', 'Cursor', 'FreezeSource',
                   'ChildSlots', 'FullAllocation', 'Journal', 'FirstFunding', *AXIOMS):
        output = tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', f'{module}.lean'],
                      cwd=work, env=env)
        if module in AXIOMS:
            audit(module, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    require('version 4.36.0,' in tool([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in tool([solc, '--version']), 'Expected native solc 0.8.35')

    dependencies = [f'formal/solidcore/{path}' for path in (
        'inv09/check.py', 'inv11', 'inv12/Choices', 'inv12/RecoveryBoundary',
        'inv12/check.py', 'inv12/Inv12.lean', 'inv22', 'inv61', 'inv62',
    )]
    require(not PR3.drift(REPO, BASE, dependencies), 'Replay dependency drift')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *dependencies),
            'Unexpected untracked replay dependency')
    with TemporaryDirectory(prefix='inv12-freeze-inventory-') as tmp:
        work = Path(tmp)
        bind(solc, work)
        prove(lean, solc, solidcore, work)
    print('INV-12 physical first-freeze inventory replay passed')


if __name__ == '__main__':
    main()
