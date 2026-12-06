"""Check the canonical pending-bid writers and replay their Lean accounting proof."""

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
BASE = '0d3cbe291c87ae4d255f3e0950c8a9719c21a847'
EXPORT = runpy.run_path(str(HERE.parent / 'ExportInventory/replay.py'))
FREEZE = EXPORT['FREEZE']
REPO, require, git, tool = (EXPORT[name] for name in ('REPO', 'require', 'git', 'tool'))
PREFIX = 'solidity/contracts/statoblast/'
LEDGER = 'SecurityPoolCapitalLedger'
REPAIR = 'SecurityPoolCapitalRepairAuctionDelegate'
LIFECYCLE = 'SecurityPoolCapitalLifecycleDelegate'

AXIOMS = {
    'PendingHistory': {
        'History.account': {'propext', 'Classical.choice', 'Quot.sound'},
        'pendingAtExport': {'propext', 'Classical.choice', 'Quot.sound'},
    },
    'Examples': {
        'Examples.two_owners_at_export': {'propext', 'Classical.choice', 'Quot.sound'},
    },
}


def pinned(path):
    name = path.relative_to(REPO).as_posix()
    data = path.read_bytes()
    require(PR3.matches(name, git('cat-file', 'blob', f'{BASE}:{name}'), data), f'Input drift: {name}')
    return data


def nodes(root):
    if isinstance(root, dict):
        if 'nodeType' in root:
            yield root
        for child in root.values():
            yield from nodes(child)
    elif isinstance(root, list):
        for child in root:
            yield from nodes(child)


def bind(solc):
    choices = runpy.run_path(str(HERE.parent / 'Choices/check.py'))
    sources = choices['solidity_inputs']()
    for path in sources:
        pinned(REPO / path)
    names = (LEDGER, REPAIR, LIFECYCLE)
    settings = {'remappings': [f'@openzeppelin/={choices["OZ"]}'],
                'outputSelection': {'*': {'': ['ast']},
                                    **{f'{PREFIX}{name}.sol': {name: ['storageLayout']} for name in names}}}
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps(
        {'language': 'Solidity', 'sources': sources, 'settings': settings})))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(output['sources'].keys() == sources.keys(), 'Unexpected compiler source inputs')

    def contract(name):
        return next(node for node in output['sources'][f'{PREFIX}{name}.sol']['ast']['nodes']
                    if node.get('name') == name)

    content = {info['id']: sources[path]['content'].encode() for path, info in output['sources'].items()}

    def source(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return content[file_id][start:start + length].decode()

    def clauses(name, method, *expected):
        fn, = (node for node in contract(name)['nodes']
               if node['nodeType'] == 'FunctionDefinition' and node['name'] == method)
        rest = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source(fn), flags=re.S).split())
        for clause in expected:
            _, found, rest = rest.partition(clause)
            require(found, f'Missing {name}.{method} clause: {clause}')
        return fn

    auction = 'SecurityPoolRepairAuction'
    engine = 'SecurityPoolUniformPriceRepairAuction'
    clauses('SecurityPoolForkCoordinator', 'repairAuctions', 'return branches[universeId].repairAuction;')
    clauses('SecurityPoolForkCoordinator', '_createBranchRepairAuctionIfNeeded',
            'repairAuctionDeployer().create(address(this), address(securityPool), child,',
            'branch.repairAuction = repairAuction;')
    clauses(auction, '', 'capital = securityPool.capitalLedger(child);',
            'universeId = child;', 'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken);')
    clauses(auction, 'submitBid', 'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot);',
            'capital.registerRepairAuctionBidder(msg.sender);')
    clauses(engine, '', 'controller = controller_;')
    clauses(engine, 'refundBid', 'amountAttoEth = earlyRefundAttoEth(bidId);',
            'require(amountAttoEth != 0,', 'bid.settled = true;')
    clauses(engine, 'earlyRefundAttoEth', 'uint256 capacity = Math.min(targetLots, inventoryAttoRep / bid.minimumAttoRepPerLot);',
            'if (_bidPrefix(bidId) < capacity) return 0;', 'return bid.lots * lotAttoEth;')
    clauses(engine, 'submitBid', 'external onlyController returns (uint256 bidId)',
            "require(bidCount < type(uint96).max,", 'bidId = ++bidCount;',
            'bids[bidId] = Bid({bidder: bidder, settled: false, feesRemoved: false, lots: lots,')
    register = clauses(LEDGER, 'registerRepairAuctionBidder',
                       'require(msg.sender == address(ICapitalRepairAuctions(forkAuthority).repairAuctions(universeId())),',
                       'owners[bidder].unclaimedRepairAuctionBids += 1;')
    clauses(LEDGER, 'materializeRepairAuctionBids', 'external nonReentrant',
            'positionIds[slot] = _materializeRepairAuctionBid(bidIds[slot]);')
    clauses(LEDGER, '_materializeRepairAuctionBid',
            'DelegateCall.invoke(address(repairAuctionDelegate), abi.encodeCall(repairAuctionDelegate.materializeBid, (bidId)))')
    clauses('DelegateCall', 'invoke', 'target.delegatecall(callData);', 'if (!success) bubbleRevert(returnData);')
    clauses('DelegateCall', 'bubbleRevert', 'revert(add(revertData, 0x20), mload(revertData))')
    clauses(REPAIR, '_repairAuction', 'ICapitalRepairAuctions(authority).repairAuctions(universe)')
    clauses(auction, 'bidPosition', 'if (!finalized) {', 'engine.bids(bidId);',
            'require(settled,', 'return BidPosition(bidder, 0);', 'engine.previewBid(bidId);',
            'return BidPosition(fill.bidder, fill.filledLots);')
    clauses(engine, 'previewBid', 'Bid storage bid = bids[bidId];', 'fill.bidder = bid.bidder;',
            'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);')
    claim = clauses(REPAIR, 'materializeBid',
                    '_repairAuction(forkAuthority, universeId());', 'auction.bidPosition(bidId);',
                    'address bidder = bid.bidder;', 'require(bidder != address(0),',
                    'OwnerState storage state = owners[bidder];',
                    'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
                    'repairAuctionBidClaimed[bidId] = true;', 'state.unclaimedRepairAuctionBids -= 1;',
                    'if (bid.filledLots == 0) return account.positionId;',
                    'auction.claimAndRemoveFees(bidId, addedEth);',
                    'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);',
                    'account.positionId = id;')
    clauses(LIFECYCLE, 'exportChoice', 'require(owners[owner].unclaimedRepairAuctionBids == 0,', '_settleOwner(owner);')

    def layout(name):
        storage = output['contracts'][f'{PREFIX}{name}.sol'][name]['storageLayout']
        fields = {field['label']: field for field in storage['storage']}
        types = storage['types']
        owners, claimed = (fields[label] for label in ('owners', 'repairAuctionBidClaimed'))
        owner_type = types[owners['type']]
        bit_type = types[claimed['type']]
        require(types[owner_type['key']]['label'] == 'address', 'Wrong owner mapping key')
        require(types[bit_type['key']]['label'] == 'uint256' and types[bit_type['value']]['label'] == 'bool',
                'Wrong claimed mapping type')
        counter, = (field for field in types[owner_type['value']]['members']
                    if field['label'] == 'unclaimedRepairAuctionBids')
        require(types[counter['type']]['label'] == 'uint64', 'Wrong owner counter width')
        return tuple((f['astId'], f['slot'], f['offset']) for f in (owners, claimed, counter))

    fields = layout(LEDGER)
    require(all(layout(name) == fields for name in names), 'Host/delegate storage projection differs')
    _, (bit_id, bit_slot, _), (counter_id, counter_slot, counter_offset) = fields
    require(all('value' not in node for node in contract('SecurityPoolCapitalState')['nodes']
                if node.get('id') in (fields[0][0], bit_id)), 'Unexpected mapping initialization')

    def writes(root, field):
        return {node['id'] for node in nodes(root) if node['nodeType'] in ('Assignment', 'UnaryOperation')
                and any(part.get('referencedDeclaration') == field
                        for part in nodes(node.get('leftHandSide', node.get('subExpression'))))}

    for field, sites in ((counter_id, (register, claim)), (bit_id, (claim,))):
        expected = set().union(*(writes(site, field) for site in sites))
        actual = set().union(*(writes(info['ast'], field) for info in output['sources'].values()))
        require(all(len(writes(site, field)) == 1 for site in sites) and actual == expected,
                f'Unexpected direct pending-history writer for AST field {field}')
    print(f'Bound canonical bid submit, claims, rollback propagation and export at {BASE[:10]} '
          f'(claimed mapping slot {bit_slot}, owner counter slot +{counter_slot}:{counter_offset})', flush=True)


def audit(module, output):
    pattern = (r"'Inv12\.PendingHistory\.([\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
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
        'inv09', 'inv11/ChildSlots', 'inv11/GrossShare', 'inv11/JournalKeys', 'inv11/Inv11.lean',
        'inv11/replay.py', 'inv12/Choices', 'inv12/RecoveryBoundary', 'inv12/FullAllocation',
        'inv12/Journal', 'inv12/FirstFunding', 'inv12/FreezeInventory', 'inv12/ExportInventory',
        'inv12/check.py', 'inv12/Inv12.lean', 'inv22', 'inv61', 'inv62',
    )]
    require(not PR3.drift(REPO, BASE, dependencies), 'Replay dependency drift')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *dependencies),
            'Unexpected untracked replay dependency')
    bind(solc)
    EXPORT['bind_export'](solc)
    with TemporaryDirectory(prefix='inv12-pending-history-') as tmp:
        work = Path(tmp)
        FREEZE['bind'](solc, work)
        prove = FREEZE['prove']
        with patch.dict(prove.__globals__,
                        {'AXIOMS': {name: FREEZE['AXIOMS'][name] for name in ('Cohort', 'FreezeInventory')}}):
            prove(lean, solc, solidcore, work)
        roots = [work, work / 'delivery', solidcore / '.lake/build/lib/lean',
                 *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
        env.pop('LEAN_SRC_PATH', None)
        for module, directory, check in (
                ('ExportInventory', HERE.parent / 'ExportInventory', EXPORT['audit']),
                *((module, HERE, audit) for module in AXIOMS)):
            src = work / f'{module}.lean'
            src.write_bytes((directory / src.name).read_bytes())
            check(module, tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', src.name],
                               cwd=work, env=env))
    print('INV-12 pending history replay passed')


if __name__ == '__main__':
    main()
