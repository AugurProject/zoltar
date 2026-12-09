"""Rebuild the settled-export bridge using the pinned production and proof sources."""

import argparse
import os
from pathlib import Path
import re
import runpy
import subprocess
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
REPO = HERE.parents[3]
BASE = '4e35331bccf864d51559617cd82986ab517b20bc'

PE = {'propext'}
PCQ = {'propext', 'Classical.choice', 'Quot.sound'}
AXIOMS = {
    'SettledExports': {
        'Settlement.preserves': PE,
        'request_addShare': PCQ,
        'request_reinsert': PE,
        'ShareMove.preserves': PCQ,
        'Step.preserves': PCQ,
        'Suffix.common': PCQ,
        'observed_export': PE,
        'queuedExport': PE,
        'common_cut': PE,
        'pending_and_common': PCQ,
        'fresh_import': PCQ,
        'import_step': PE,
        'sealed_prefix': PCQ,
    },
    'Fixtures': {
        'Fixtures.winning_merge_export': PCQ,
        'Fixtures.imports_then_prefix': PCQ,
        'Fixtures.rejects_reused_key': set(),
        'Fixtures.rejects_different_binding': set(),
        'Fixtures.rejects_changed_reduction': set(),
    },
}



def archive(repo):
    data = subprocess.check_output(['git', 'archive', BASE], cwd=REPO)
    subprocess.run(["tar", "-xf", "-", "-C", repo], input=data, check=True)
    PR3.overlay(repo, REPO)
    objects = subprocess.check_output(
        ['git', 'rev-parse', '--path-format=absolute', '--git-path', 'objects'], cwd=REPO, text=True).strip()
    subprocess.run(['git', 'init', '-q', str(repo)], check=True)
    (repo / '.git/objects/info/alternates').write_text(objects + '\n')
    subprocess.run(['git', 'read-tree', BASE], cwd=repo, check=True)


def audit(module, output):
    pattern = (r"'Inv09\.SettledExports\.([\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    if len(matches) != len(found) or found != AXIOMS[module] or re.sub(pattern, '', output).strip():
        raise SystemExit(f'Unexpected exact axiom reports for {module}:\n{output}')
    print(output, end='', flush=True)


def replay(repo, work, lean, solc, solidcore):
    formal = repo / 'formal/solidcore'
    pending = runpy.run_path(str(formal / 'inv12/PendingHistory/replay.py'))
    export, freeze = pending['EXPORT'], pending['FREEZE']
    tool, require = pending['tool'], pending['require']
    require('version 4.36.0,' in tool([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.39+commit.ce47f2c8.' in tool([solc, '--version']), 'Expected native solc 0.8.39')

    order = runpy.run_path(str(formal / 'inv09/OrderHistory/check.py'))
    ready, inv, reservation = (order[name] for name in ('ready', 'inv', 'reservation'))
    projection = order['migration_projection'](solc)
    order['audit_flow'](projection)
    service = ready.load_checker('service_check', 'Service')
    writer = ready.load_checker('writer_check', 'WriterHistory')
    order['audit_inventory'](projection, service.walk, writer.root_target)
    order['audit_migration_callers'](projection, service.walk)
    service.audit(projection)
    reservation.audit_assignments(projection)
    ready.audit_reads(projection)
    ready.audit_sync_order(projection)
    ready.audit_read_layout(projection)
    audit_writes(projection, service.walk)
    pending['bind'](solc)
    export['bind_export'](solc)
    freeze['bind'](solc, work)
    prove = freeze['prove']
    with patch.dict(prove.__globals__, {'AXIOMS': {
        name: freeze['AXIOMS'][name] for name in ('Cohort', 'FreezeInventory')
    }}):
        prove(lean, solc, solidcore, work)

    ready.frame.BASELINE = order['BASELINE']
    with patch.object(inv, 'pinned', order['pinned']):
        current, service_source = ready.frame.bind(solc)
    order_build = work / 'order'
    order_build.mkdir()
    reservation.build(inv, lean, order_build, projection, current, service_source,
                      ready.load_checker('storage_check', 'PositionStorage'),
                      ready.load_checker('order_check', 'PositionOrder'))

    roots = [work, order_build, work / 'delivery', solidcore / '.lake/build/lib/lean',
             *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)
    order_env = dict(env, LEAN_PATH=str(order_build))
    tool([lean, '-DwarningAsError=true', '-o', order_build / 'OrderHistory.olean',
          'OrderHistory.lean'], cwd=formal / 'inv09/OrderHistory', env=order_env)
    for module, directory, check in (
        ('ExportInventory', formal / 'inv12/ExportInventory', export['audit']),
        ('PendingHistory', formal / 'inv12/PendingHistory', pending['audit']),
        *((name, HERE, audit) for name in AXIOMS),
    ):
        src = work / f'{module}.lean'
        src.write_bytes((directory / src.name).read_bytes())
        check(module, tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', src.name],
                           cwd=work, env=env))


def audit_writes(projection, walk):
    rows = {
        ('CapitalLedger', 'materializeRepairAuctionBids'): (
            '_materializeRepairAuctionBid(bidIds[slot]);',
        ),
        ('CapitalLedger', 'takeOverRepairAuctionBid'): (
            '_requireOpen();', '_materializeRepairAuctionBid(bidId);', '_takeOver(',
        ),
        ('CapitalLedger', '_requireOpen'): (
            'require(!importing && zoltar.getForkTime(universeId()) == 0,',
        ),
        ('CapitalLifecycleDelegate', '_requireOpen'): (
            'host.zoltar().getForkTime(universeId()) == 0',
        ),
        ('CapitalState', '_settleOwner'): (
            'uint96 id = account.positionId;', 'commitmentIndex.claim(id);',
            'if (commitment == 0) account.positionId = 0;',
        ),
        ('CommitmentIndex', 'claim'): (
            '_touch(id);', 'position.retiredRepClaimed = true;',
            'leaf.ethFees = 0;', 'if (!leaf.retired) commitment = leaf.commitment;',
        ),
        ('CapitalRepairAuctionDelegate', 'materializeBid'): (
            'auction.bidPosition(bidId);', 'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
            'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
            'require(!state.exported,', 'uint96 id = account.positionId;',
            'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);',
            'commitmentIndex.clearLiquidation(id);', 'account.positionId = id;',
        ),
        ('CommitmentIndex', 'moveRepairAuctionShare'): (
            "require(id != receiverId, 'Same commitment position');", 'require(source.batch == 0',
            'from.commitment -= commitment;', '_reinsert(source);',
            'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
            'to.rep += rep;', 'to.commitment += commitment;',
            'if (receiver.batch != 0) to.retainedCommitment += commitment;',
            '_reinsert(receiver);', 'return receiverId;',
        ),
        ('CommitmentTree', '_preview'): ('retired = nodes[leafId].retired;',),
        ('CommitmentTree', '_touch'): ('while (depth != 0) _push(path[--depth]);',),
        ('CommitmentIndex', '_syncReservation'): (
            'uint256 old = reservedReduction[id];', 'if (old == amount) return;',
            'reservedReduction[id] = amount;',
        ),
        ('CommitmentIndex', '_reinsert'): (
            'leaf.retainedCommitment != 0 && leaf.commitment <= leaf.retainedCommitment',
            'leaf.retainedCommitment = 0;', 'position.batch = 0;', '_syncReservation(leaf.positionId,',
        ),
        ('CapitalLedger', 'withdrawPrincipal'): (
            'if (zoltar.getForkTime(universeId()) == 0) _serveRetirement(',
            'abi.encodeCall(lifecycleDelegate.withdrawPrincipal,',
        ),
        ('CapitalLifecycleDelegate', 'withdrawPrincipal'): (
            '_settleOwner(_capitalOwner());', 'if (pledged != 0) {', '_requireOpen(host);', '_replaceAndClear(',
        ),
    }
    for (contract, method), fragments in rows.items():
        tail = ' '.join(projection.source(projection.body(contract, method)).split())
        for fragment in fragments:
            _, found, tail = tail.partition(fragment)
            if not found:
                raise SystemExit(f'Missing {contract}.{method} fragment: {fragment}')
    functions = [
        ((contract['name'], node['name']), node)
        for entry in projection.sources.values() for contract in entry['ast']['nodes']
        if contract['nodeType'] == 'ContractDefinition' for node in contract['nodes']
        if node['nodeType'] == 'FunctionDefinition' and node.get('body')
    ]
    ledger = 'SecurityPoolCapitalLedger'
    repair = 'SecurityPoolCapitalRepairAuctionDelegate'
    index = 'SecurityPoolCommitmentIndex'
    calls = {
        (ledger, '_materializeRepairAuctionBid'): {
            (ledger, 'materializeRepairAuctionBids'), (ledger, 'takeOverRepairAuctionBid'),
        },
        (index, 'moveRepairAuctionShare'): {(repair, 'materializeBid')},
    }
    for target, expected in calls.items():
        declaration, = (function['id'] for name, function in functions if name == target)
        actual = {
            caller for caller, function in functions
            if any(node['nodeType'] == 'FunctionCall' and
                   node['expression'].get('referencedDeclaration') == declaration
                   for node in walk(function['body']))
        }
        if actual != expected:
            raise SystemExit(f'Unexpected callers for {target}: {actual}')

    bindings = []
    for name in (ledger, repair, 'SecurityPoolCapitalLifecycleDelegate'):
        layout = projection.contracts[f'contracts/statoblast/{name}.sol'][name]['storageLayout']
        types = layout['types']
        owners, = (field for field in layout['storage'] if field['label'] == 'owners')
        owner_type = types[owners['type']]
        account, = (field for field in types[owner_type['value']]['members'] if field['label'] == 'account')
        position, = (field for field in types[account['type']]['members'] if field['label'] == 'positionId')
        if types[owner_type['key']]['label'] != 'address' or types[position['type']]['label'] != 'uint96':
            raise SystemExit(f'Unexpected owner binding type for {name}')
        bindings.append(tuple((field['astId'], field['slot'], field['offset'])
                              for field in (owners, account, position)))
    if any(binding != bindings[0] for binding in bindings):
        raise SystemExit('Host and delegate owner bindings differ')
    print('Checked settled export, independent claim and share-move write operands', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv09-settled-exports-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        archive(repo)
        replay(repo, work, args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve())
    print('INV-09 settled exports replay passed')


if __name__ == '__main__':
    main()
