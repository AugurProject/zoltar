"""Replay the committed INV-10 claim projection with native solc and Lean."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
BASELINE = '0074213168624d703af58bceadf2f2a096f6149b'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('comparison', HERE.parent / 'Comparison/replay.py')
comparison = importlib.util.module_from_spec(spec)
spec.loader.exec_module(comparison)
source = comparison.SOURCE


def check_claim(solc):
    engine = 'SecurityPoolUniformPriceRepairAuction'
    contracts = (source.AUCTION, engine, source.CLAIM, source.STATE, source.INDEX, source.LEDGER,
                 source.LIFECYCLE, source.TREE)
    request = {
        'language': 'Solidity',
        'sources': {f'{source.BASE}{name}.sol': {'urls': [f'{source.BASE}{name}.sol']}
                    for name in contracts},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'],
                                   source.REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [entry['formattedMessage'] for entry in output.get('errors', [])
              if entry['severity'] == 'error']
    source.require(not errors, '\n'.join(errors))
    contents = {}
    for path, entry in output['sources'].items():
        relative = f'solidity/{path}'
        data = (source.REPO / relative).read_bytes()
        source.require(data == source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                       f'Compiler input drift: {relative}')
        contents[entry['id']] = data

    def check(contract, member, *clauses):
        ast = output['sources'][f'{source.BASE}{contract}.sol']['ast']
        definition, = (node for node in ast['nodes']
                       if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        function, = (node for node in definition['nodes'] if node.get('name') == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        body = ' '.join(contents[file_id][start:start + size].decode().split())
        for clause in clauses:
            _, found, body = body.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')

    check(source.CLAIM, '_repairAuction', 'ICapitalRepairAuctions(authority).repairAuctions(universe)')
    check(source.AUCTION, 'finalize', 'finalized = true;',
          'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);')
    check(engine, 'finalize', 'result = previewFinalization(', 'clearing = result;', 'finalized = true;')
    check(engine, 'previewBid', 'require(finalized,', 'Bid storage bid = bids[bidId];',
          'uint256 before = _bidPrefix(bidId);', 'fill.bidder = bid.bidder;',
          'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);',
          'fill.usedAttoEth = fill.filledLots * lotAttoEth;',
          'fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot;')
    check(engine, '_bidPrefix', 'uint256 id = root;', 'while (id != target)',
          'lots += nodes[node.left].subtreeLots + bids[id].lots;',
          'return lots + nodes[nodes[id].left].subtreeLots;')
    check(engine, '_acceptedPrefix', 'return Math.min(rawLots, clearing.filledLots);')
    check(engine, 'allocateAndRemoveFees', 'Fill memory fill = previewBid(bidId);',
          '_removeFees(root, bidId, 0, fill.filledLots);', 'bids[bidId].feesRemoved = true;')
    check(source.LEDGER, 'materializeRepairAuctionBids', '_checkpointAccounting();',
          '_materializeRepairAuctionBid(bidIds[slot])')
    check(source.CLAIM, 'materializeBid',
          "require(!importing, 'Auction capital unavailable');",
          '_repairAuction(forkAuthority, universeId());', 'auction.bidPosition(bidId);',
          'address bidder = bid.bidder;', 'OwnerState storage state = owners[bidder];',
          'Owner storage account = state.account;', '_settleOwner(bidder);',
          "require(!state.exported, 'Auction bidder already exported');",
          'commitmentIndex.claim(cohort.positionId)', 'auction.claimAndRemoveFees(bidId, addedEth);',
          'uint96 id = account.positionId;', 'bool merged = id != 0;',
          'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);',
          'if (merged && maxPrice >= liquidationPrice && isPriceValid()) commitmentIndex.clearLiquidation(id);',
          'account.positionId = id;',
          'account.feesAttoEth += ethFees;', 'return id;')
    check(source.STATE, 'isPriceValid', 'return block.timestamp < priceValidUntil;')
    check(source.LIFECYCLE, 'acceptPrice',
          'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);',
          'if (!importing && block.timestamp >= priceValidUntil) commitmentIndex.restartLiquidationClock();',
          'priceValidUntil = validUntil;', 'if (!importing) commitmentIndex.observeHealthy(liquidationPrice);')
    check(source.LIFECYCLE, 'finishForkImport', 'commitmentIndex.sealImports();', 'importing = false;',
          'if (isPriceValid()) commitmentIndex.observeHealthy(liquidationPrice);')
    check(source.INDEX, 'sealImports', 'importsOpen = false;')
    check(source.INDEX, 'operational', "require(!importsOpen, 'Commitment imports are open');", '_;')
    check(source.INDEX, 'restartLiquidationClock', 'distressRestart = CheckedCast.toUint48(block.timestamp);')
    check(source.INDEX, 'observeHealthy', 'uint64 epoch = ++healthObservationEpoch;',
          'observationTimes[epoch] = uint48(block.timestamp);', 'observedPrice = price;')
    check(source.INDEX, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')
    check(source.STATE, '_target',
          'return owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;')
    check(source.STATE, '_settleOwner', 'Owner storage account = owners[owner].account;',
          'if (id == 0) return;', 'commitmentIndex.claim(id)', 'if (commitment == 0) account.positionId = 0;')
    check(source.INDEX, 'claim', '_touch(id);', 'if (leaf.retired && !position.retiredRepClaimed)',
          'position.retiredRepClaimed = true;', 'leaf.ethFees = 0;',
          'if (!leaf.retired) commitment = leaf.commitment;')
    check(source.LEDGER, 'ownerAccount', 'return owners[owner].account;')
    check(source.CLAIM, 'previewCollateral', 'Owner memory owner = host.ownerAccount(holder);',
          'index.accountOf(owner.positionId);', 'principal = withdrawable + position.rep;',
          'commitment = position.commitment;',
          'owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;')
    check(source.INDEX, '_create', 'id = ++lastPositionId;', 'uint256 node = ++lastNode;',
          'nodes[node] = Node({', 'rep: rep, commitment: commitment,', 'price: price,',
          'positions[id] = Position({owner: owner, batch: batch, node: node,')
    check(source.INDEX, 'moveRepairAuctionShare',
          '_touch(id);', 'Position storage source = positions[id];', 'Node storage from = nodes[source.node];',
          '(uint64 observed, uint64 mutation) = (from.healthEpoch, source.healthyMutationEpoch);',
          '_detach(0, source.node);',
          'from.rep -= rep;', 'from.commitment -= commitment;',
          'receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
          '_touch(receiverId);', 'Position storage receiver = positions[receiverId];',
          'Node storage to = nodes[receiver.node];',
          'mutation = observed = uint64(Math.max(to.healthEpoch, receiver.healthyMutationEpoch));',
          'if (observed == healthObservationEpoch && receiverMaxPrice < observedPrice) {',
          'mutation = --observed;', 'auctionStartFloors[receiverId] = CheckedCast.toUint48(block.timestamp);',
          'delete liquidationPenalties[receiverId];', '_detach(receiver.batch, receiver.node);',
          'to.rep += rep;', 'to.commitment += commitment;', 'to.price = receiverMaxPrice;',
          'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;', 'return receiverId;')
    check(source.INDEX, 'accountOf', 'Position storage position = positions[id];',
          'Node storage leaf = nodes[position.node];', 'account.maxHealthyPrice = leaf.price;',
          'if (retired)', 'else { account.rep = leaf.rep; account.commitment = leaf.commitment; }')
    check(source.INDEX, '_distressObservation', 'uint256 cursor = positions[id].node;',
          'Node storage leaf = nodes[cursor];', 'leaf.price >= observedPrice) return 0;',
          'Math.max(healthEpoch(id), positions[id].healthyMutationEpoch)')
    check(source.TREE, 'healthEpoch', 'uint256 cursor = positions[id].node;',
          'Node storage node = nodes[cursor];', 'if (epoch < node.healthEpoch) epoch = node.healthEpoch;',
          'cursor = node.parent;')
    check(source.TREE, '_touch', 'path[depth++] = cursor;', 'while (depth != 0) _push(path[--depth]);')
    check(source.TREE, '_push',
          'Node storage left = nodes[node.left]; Node storage right = nodes[node.right];',
          'if (node.healthEpoch != 0) {',
          'if (left.healthEpoch < node.healthEpoch) left.healthEpoch = node.healthEpoch;',
          'if (right.healthEpoch < node.healthEpoch) right.healthEpoch = node.healthEpoch;',
          'node.healthEpoch = 0; }',
          'if (node.ethFees != 0) { uint256 ethAmount = Math.mulDiv(node.ethFees, left.commitment, node.commitment);',
          '_addFees(left, ethAmount); _addFees(right, node.ethFees - ethAmount); node.ethFees = 0; }')
    check(source.TREE, '_addFees', 'node.ethFees = uint128(ethTotal);')
    check(source.INDEX, '_reinsert', 'if (leaf.commitment != 0) _insert(position.batch, position.node);')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    source.require('Version: 0.8.35+commit.47b9dedd.' in source.run([solc, '--version'], text=True),
                   'Expected solc 0.8.35')
    source.require(source.run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
                   'Expected Lean 4.36.0')

    source.BASELINE = BASELINE
    dependencies = [HERE.parent / 'Inv10.lean', HERE.parent / 'Comparison/Inv10Comparison.lean',
                    HERE.parent / 'replay.py', HERE.parent / 'Comparison/replay.py']
    for path in dependencies:
        relative = path.relative_to(source.REPO).as_posix()
        source.require(PR3.matches(relative, source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                                   path.read_bytes()),
                       f'Proof dependency drift: {relative}')
    constants = source.source_projection(solc)
    comparison.check_activation(solc)
    check_claim(solc)
    with TemporaryDirectory(prefix='inv10-committed-claim-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        for path in dependencies[:2]:
            shutil.copyfile(path, work / path.name)
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        command = [lean, '-DwarningAsError=true']
        for module in ('Inv10Source', 'Inv10', 'Inv10Comparison'):
            source.run([*command, '-o', f'{module}.olean', f'{module}.lean'], work, env=env)
        proof = source.run([*command, str(HERE / 'Inv10CommittedClaim.lean')], work, env=env, text=True)

    expected = {
        'sealed_prices', 'accepted_prices', 'merge_clock_on_source_domain',
        'push_preserves_normalized', 'shared_push_preserves_normalized', 'pushes_preserve_normalized',
        'recorded_bid_and_target', 'permissionless', 'source_frame', 'standalone_frame',
        'committed_position', 'committed_fresh', 'committed_merge', 'merge_frame', 'merge_ignores_cohort_history', 'settled_live', 'inherits',
        'open_liquidation', 'fresh_healthy', 'fresh_healthy_next', 'fresh_distress_same_winner',
        'expired_healthy', 'expired_seal_winner', 'latest_healthy_receiver',
        'first_applicable_observation', 'first_import_observation', 'return_after_recovery',
    }
    for line in proof.splitlines():
        match = re.fullmatch(
            r"'Inv10\.CommittedClaim\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        source.require(name in expected and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        expected.remove(name)
    source.require(not expected, f'Missing axiom reports: {sorted(expected)}')
    print(proof, end='')
    print('Committed INV-10 claim source bindings and Lean checks passed')


if __name__ == '__main__':
    main()
