"""Check the INV-10 same-bid comparison against the pinned Solidity sources."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
PARENT_REPLAY = HERE.parent / 'replay.py'
SPEC = importlib.util.spec_from_file_location('inv10_source', PARENT_REPLAY)
SOURCE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SOURCE)


def check_activation(solc):
    coordinator = 'SecurityPoolForkCoordinator'
    roots = (coordinator, SOURCE.LEDGER, SOURCE.INDEX, SOURCE.CLAIM, SOURCE.LIFECYCLE)
    request = {
        'language': 'Solidity',
        'sources': {f'{SOURCE.BASE}{name}.sol': {'urls': [f'{SOURCE.BASE}{name}.sol']}
                    for name in roots},
        # The coordinator's transitive imports include OpenOracle pinned to 0.8.28.
        'settings': {'stopAfter': 'parsing', 'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(SOURCE.run([solc, '--base-path', '.', '--standard-json'],
                                   SOURCE.REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    SOURCE.require(not errors, '\n'.join(errors))
    contents = {}
    for path, entry in output['sources'].items():
        relative = f'solidity/{path}'
        data = (SOURCE.REPO / relative).read_bytes()
        SOURCE.require(data == SOURCE.run(['git', 'cat-file', 'blob', f'{SOURCE.BASELINE}:{relative}']),
                       f'Compiler input drift: {relative}')
        contents[entry['id']] = data

    def check(contract, name, *clauses):
        ast = output['sources'][f'{SOURCE.BASE}{contract}.sol']['ast']
        definition, = (node for node in ast['nodes']
                       if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        function, = (node for node in definition['nodes'] if node.get('name') == name)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        body = ' '.join(contents[file_id][start:start + size].decode().split())
        for clause in clauses:
            _, found, body = body.partition(clause)
            SOURCE.require(found, f'{contract}.{name} missing ordered source clause: {clause}')

    check(coordinator, '_finalize', '_settleBranchRepairAuction(child, branch);',
          'finishForkImport(branch.parentCash + raisedAttoEth);', 'activateForkChild(child);')
    check(coordinator, '_settleBranchRepairAuction', 'repairAuction.finalize();',
          'if (result.filledLots != 0)',
          'installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());')
    check(SOURCE.LEDGER, 'installRepairAuctionCohort',
          'abi.encodeCall(repairAuctionDelegate.install, (adapter, lots, repPerLot, commitmentPerLot))')
    check(SOURCE.CLAIM, 'install', 'require(importing &&',
          'commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)')
    check(SOURCE.CLAIM, 'materializeBid', "require(!importing, 'Auction capital unavailable');",
          'bid = auction.bidPosition(bidId);', '_settleOwner(bidder);',
          'Account memory current = commitmentIndex.accountOf(id);',
          'maximumHealthyPriceOf(current.rep + principal, current.commitment + commitment,')
    check(SOURCE.INDEX, 'importPosition', 'return _create(owner, batch, rep, commitment, maxHealthyPrice,')
    check(SOURCE.INDEX, 'moveRepairAuctionShare', '_touch(id);', '_detach(0, source.node);',
          'from.rep -= rep;', 'from.commitment -= commitment;', '_reinsert(source);',
          '_create(owner, 0, rep, commitment, from.price, 0, 0);')
    check(SOURCE.LIFECYCLE, 'acceptPrice', 'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);',
          'priceValidUntil = validUntil;', 'if (!importing) commitmentIndex.observeHealthy(liquidationPrice);')
    check(SOURCE.INDEX, 'takeover', "require(id != cohort, 'Materialize an individual repair auction bidder');")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    SOURCE.require('Version: 0.8.35+commit.47b9dedd.' in SOURCE.run([solc, '--version'], text=True),
                   'Expected solc 0.8.35')
    SOURCE.require(SOURCE.run([lean, '--version'], text=True).startswith('Lean (version 4.28.0,'),
                   'Expected Lean 4.28.0')

    constants = SOURCE.source_projection(solc)
    check_activation(solc)
    with TemporaryDirectory(prefix='inv10-comparison-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        shutil.copyfile(HERE.parent / 'Inv10.lean', work / 'Inv10.lean')
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        command = [lean, '-DwarningAsError=true']
        for module in ('Inv10Source', 'Inv10'):
            SOURCE.run([*command, '-o', f'{module}.olean', f'{module}.lean'], work, env=env)
        proof = SOURCE.run([*command, str(HERE / 'Inv10Comparison.lean')], work, env=env, text=True)

    expected = {'combined_healthy', 'history_bounds', 'standalone_observation', 'same_bid_no_faster'}
    for line in proof.splitlines():
        match = re.fullmatch(r"'Inv10\.Comparison\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        SOURCE.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        SOURCE.require(name in expected and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        expected.remove(name)
    SOURCE.require(not expected, f'Missing axiom reports: {sorted(expected)}')
    print(proof, end='')
    print('INV-10 comparison source bindings and Lean checks passed')


if __name__ == '__main__':
    main()
