"""Generate the checked quote slice and verify the compiler's storage layout."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
CORE = HERE.parents[1]
ROOT = CORE.parents[1]
REV = '934cff67b40c78613064bad8a9ec503fdf62c6b0'
TARGET = 'SecurityPoolUniformPriceRepairAuction'
SOURCE = f'contracts/statoblast/{TARGET}.sol'
BODIES = {'earlyRefundAttoEth', '_bidPrefix', '_before'}


def run(args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, text=True, **kwargs)


def generate(solidcore, solc, forge, output, pinned_core):
    if '0.8.35+commit.47b9dedd' not in run([solc, '--version']):
        raise SystemExit('Expected pinned solc 0.8.35')
    sys.path[:0] = [str(solidcore / 'prototypes/source'), str(solidcore / 'scripts'), str(pinned_core)]
    from check_contracts import order_bases, read_ast
    from call_types import preserve_numeric_call_types
    from project import project
    from assembly import lower_assembly
    from solc_ast_to_lean_source import render_module

    with tempfile.TemporaryDirectory(prefix='quote-read-source-') as tmp:
        work = Path(tmp)
        with (work / 'sources.tar').open('wb') as archive:
            subprocess.run(['git', 'archive', REV, 'solidity/contracts'],
                           cwd=ROOT, stdout=archive, check=True)
        subprocess.run(['tar', '-xf', work / 'sources.tar', '-C', work], check=True)
        flat = work / 'Flat.sol'
        subprocess.run([forge, 'flatten', '--root', str(work / 'solidity'), '-j', '1',
                        SOURCE, '-o', str(flat)], cwd=work / 'solidity', check=True, stdout=subprocess.DEVNULL)
        source = flat.read_text()

    try:
        ast = read_ast(solc, {'Flat.sol': source})['Flat.sol']
    except ValueError as error:
        if 'Definition of base has to precede' not in str(error):
            raise
        source = order_bases(source, solc)
        ast = read_ast(solc, {'Flat.sol': source})['Flat.sol']

    request = {'language': 'Solidity', 'sources': {'Flat.sol': {'content': source}},
               'settings': {'outputSelection': {'*': {TARGET: ['storageLayout']}}}}
    layout = json.loads(run([solc, '--standard-json'], input=json.dumps(request)))
    layout = layout['contracts']['Flat.sol'][TARGET]['storageLayout']
    slots = {field['label']: field for field in layout['storage']}

    def position(field):
        return int(field['slot']), field['offset']

    types = layout['types']
    for name, where in {'lotAttoEth': (1, 0, 'uint256'), 'targetLots': (2, 0, 'uint256'),
                        'inventoryAttoRep': (3, 0, 'uint256'), 'finalized': (9, 0, 'bool'),
                        'root': (18, 0, 'uint96')}.items():
        field = slots[name]
        if (*position(field), types[field['type']]['label']) != where:
            raise SystemExit(f'Unexpected scalar layout for {name}')
    for name, slot, fields in [
        ('bids', 15, {'bidder': (0, 0, '20'), 'settled': (0, 20, '1'),
                       'lots': (1, 0, '32'), 'minimumAttoRepPerLot': (2, 0, '32')}),
        ('nodes', 17, {'left': (0, 0, '12'), 'right': (0, 12, '12'),
                        'subtreeLots': (1, 0, '16')}),
    ]:
        field = slots[name]
        mapping = types[field['type']]
        if position(field) != (slot, 0) or types[mapping['key']]['label'] != 'uint256':
            raise SystemExit(f'Unexpected mapping layout for {name}')
        actual = {field['label']: (*position(field), types[field['type']]['numberOfBytes'])
                  for field in types[mapping['value']]['members']}
        if any(actual.get(field) != where for field, where in fields.items()):
            raise SystemExit(f'Unexpected row layout for {name}')

    engine = next(node for node in ast['nodes'] if node.get('name') == TARGET)
    engine['nodes'] = [node for node in engine['nodes']
                       if node['nodeType'] not in {'FunctionDefinition', 'ModifierDefinition'}
                       or node.get('name') in BODIES]
    typed, _ = preserve_numeric_call_types(project(ast, TARGET))
    output.write_text('import SolidCore.Solidity.Checked\n' +
                      render_module(lower_assembly(typed), SOURCE, TARGET,
                                    'SolidCore.Solidity.QuoteReadGenerated', True))
