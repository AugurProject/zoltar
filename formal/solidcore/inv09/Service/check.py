#!/usr/bin/env python3
"""Check the current service source binding and typecheck the focused proof."""

import argparse
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import check as inv09


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def audit(projection):
    # The parent checker pins the entire compiler input closure, including all
    # bodies below and the floor mulDiv implementation.
    index = 'SecurityPoolCommitmentIndex'
    units = [entry['ast'] for entry in projection.sources.values()]
    contracts = [node for unit in units for node in unit['nodes']
                 if node['nodeType'] == 'ContractDefinition']
    declaration, = (node for node in contracts if node['name'] == index)
    callers = {
        'create': ['SecurityPoolCapitalLifecycleDelegate.authorize'],
        'importPosition': ['SecurityPoolCapitalLifecycleDelegate.importChoice',
                           'SecurityPoolCapitalRepairAuctionDelegate.install'],
        'replace': ['SecurityPoolCapitalLedger._replace',
                    'SecurityPoolCapitalLifecycleDelegate._replaceAndClear',
                    'SecurityPoolCommitmentIndex.cure'],
        'split': ['SecurityPoolCapitalLifecycleDelegate._transferTakeoverPosition'],
        'transferTo': ['SecurityPoolCapitalLifecycleDelegate._transferTakeoverPosition'],
        'moveRepairAuctionShare': ['SecurityPoolCapitalRepairAuctionDelegate.materializeBid'],
        '_create': ['SecurityPoolCommitmentIndex.create', 'SecurityPoolCommitmentIndex.importPosition',
                    'SecurityPoolCommitmentIndex.moveRepairAuctionShare', 'SecurityPoolCommitmentIndex.split'],
        'retire': ['SecurityPoolCapitalLedger._serveRetirement'],
    }
    ids = {node['id']: node['name'] for node in declaration['nodes']
           if node.get('name') in callers and node['nodeType'] == 'FunctionDefinition'}
    actual = {name: set() for name in callers}
    for contract in contracts:
        for function in contract['nodes']:
            if function['nodeType'] != 'FunctionDefinition':
                continue
            for node in walk(function.get('body')):
                if node['nodeType'] == 'FunctionCall':
                    target = ids.get(node['expression'].get('referencedDeclaration'))
                    if target is not None:
                        actual[target].add(f"{contract['name']}.{function['name']}")
    for name, expected in callers.items():
        if actual[name] != set(expected):
            raise SystemExit(f'Unexpected callers of {name}: {sorted(actual[name])}')

    unit = projection.sources[inv09.BASE + index + '.sol']['ast']
    functions = {node['name']: node['body'] for node in unit['nodes']
                 if node['nodeType'] == 'FunctionDefinition'}
    projection.check(functions['repBackedAmount'], '''
        { return Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier),
          SecurityPoolUtils.PRICE_PRECISION, divisor); }
    ''')
    projection.check(functions['maximumHealthyPriceOf'], '''
        { if (commitment == 0) return type(uint256).max;
          return repBackedAmount(rep, multiplier, commitment); }
    ''')
    projection.check(projection.body('CapitalLedger', '_serveRetirement'), '''
        { if (id == 0 || !isPriceValid()) return;
          SecurityPoolCommitmentIndex.Retirement memory result =
            commitmentIndex.retire(conservativePrice, demandAttoEth, id);
          retirementCashAttoRep += result.rep;
          // A partial retirement leaves the served position itself as the boundary.
          if (result.boundaryPositionId != 0) {
            SecurityPoolCommitmentIndex.Account memory boundary = commitmentIndex.accountOf(id);
            _replace(id, boundary.rep, boundary.commitment);
          }
          if (result.commitment != 0) emit RetirementServed(result.rep, result.commitment);
        }
    ''')
    projection.check(projection.body('CommitmentIndex', '_reinsert'), '''
        { Node storage leaf = nodes[position.node];
          if (leaf.retainedCommitment != 0 && leaf.commitment <= leaf.retainedCommitment) {
            leaf.retainedCommitment = 0;
            position.batch = 0;
          }
          if (leaf.commitment != 0) _insert(position.batch, position.node);
          _syncReservation(leaf.positionId, position.batch == 0 || leaf.commitment == 0 ?
            0 : leaf.commitment - leaf.retainedCommitment);
        }
    ''')
    install = projection.body('CapitalRepairAuctionDelegate', 'install')['statements']
    projection.check(install[4], "require(mulmod(repPerLot, SecurityPoolUtils.BPS_DENOMINATOR, multiplier) == 0, 'Auction collateral ratio rounds per vault');")
    projection.check(install[5], 'uint256 principal = lots * repPerLot;')
    projection.check(install[6], 'uint256 commitment = lots * commitmentPerLot;')
    projection.check(install[9], 'uint256 threshold = maximumHealthyPriceOf(repPerLot, commitmentPerLot, multiplier);')
    projection.check(install[10], 'uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0);')

    utils = projection.sources[inv09.BASE + 'SecurityPoolUtils.sol']['ast']
    constants = {node['name']: node['value']['value'] for node in walk(utils)
                 if node['nodeType'] == 'VariableDeclaration' and node.get('constant')}
    bps = int(constants['BPS_DENOMINATOR'])
    mantissa, _, exponent = constants['PRICE_PRECISION'].partition('e')
    precision = int(mantissa) * 10 ** int(exponent or '0')
    print('Checked indexed writer callers and two-stage pricing')
    return (f'namespace Inv09.Source\ndef serviceBps : Nat := {bps}\n'
            f'def servicePrecision : Nat := {precision}\nend Inv09.Source\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--lean', required=True, type=Path)
    parser.add_argument('--imports', type=Path,
                        help='Directory holding the already checked current INV-09 .olean files')
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    if b'Version: 0.8.35+' not in inv09.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.35')
    if b'version 4.36.0,' not in inv09.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')

    projection = inv09.Projection(*inv09.production(solc))
    base_source = projection.generate()
    service_source = audit(projection)
    with TemporaryDirectory(prefix='inv09-service-') as scratch:
        build = Path(scratch)
        imports = args.imports.resolve() if args.imports else build
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (build, imports))))

        def check(module, output=True):
            flags = ['-o', str(build / module.with_suffix('.olean').name)] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        if args.imports:
            if not (imports / 'Completion.olean').is_file():
                raise SystemExit(f'Missing checked Completion.olean in {imports}')
        else:
            generated = build / 'CurrentSource.lean'
            generated.write_text(base_source)
            for name in ('Word', 'CurrentSource', 'Path', 'Eligibility', 'Cursor', 'Completion'):
                check(generated if name == 'CurrentSource' else HERE.parent / (name + '.lean'))
        generated = build / 'ServiceSource.lean'
        generated.write_text(service_source)
        check(generated)
        check(HERE / 'ServiceCompletion.lean')
        check(HERE / 'ServiceAudit.lean', output=False)


if __name__ == '__main__':
    main()
