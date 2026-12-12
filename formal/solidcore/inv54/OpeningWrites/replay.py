"""Bind and replay only the INV-54 opening-to-quote proof and its imports."""

from collections import deque
from decimal import Decimal
import json
import os
from pathlib import Path
import posixpath
import re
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
ROOT = HERE.parents[3]
BASELINE = '54f79323fc4810b9b24a6d0e1508f96904d53623'
QUOTE_SOLIDITY = '934cff67b40c78613064bad8a9ec503fdf62c6b0'
CORE = 'formal/solidcore'
ENGINE = 'SecurityPoolUniformPriceRepairAuction'
CONTROLLER = 'SecurityPoolRepairAuction'
DIRECTORY = 'solidity/contracts/statoblast/'
ENGINE_PATH = DIRECTORY + ENGINE + '.sol'
CONTROLLER_PATH = DIRECTORY + CONTROLLER + '.sol'
CONSTANTS = 'solidity/contracts/Constants.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)


def pinned(path):
    return PR3.build_bytes(path, git('show', f'{BASELINE}:{path}'), ROOT).decode()


def source_closure():
    sources = {}
    pending = deque((ENGINE_PATH, CONTROLLER_PATH))
    while pending:
        path = pending.popleft()
        if path in sources:
            continue
        source = pinned(path)
        sources[path] = {'content': source}
        for target in re.findall(r'\bimport\s+[^;]*?[\'"]([^\'"]+)[\'"]\s*;', source):
            require(target.startswith('.'), f'Unexpected import in {path}: {target}')
            pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(path), target)))
    return sources


def members(compiled, path, owner):
    node, = [node for node in compiled['sources'][path]['ast']['nodes']
             if node['nodeType'] == 'ContractDefinition' and node['name'] == owner]
    require(owner == CONTROLLER or node['linearizedBaseContracts'] == [node['id']], f'Unexpected bases: {owner}')
    return {entry.get('name') or entry.get('kind'): entry for entry in node['nodes']}


def source_text(source, node):
    offset, size, _ = map(int, node['src'].split(':'))
    return ' '.join(source.encode()[offset:offset + size].decode().split())


def bind_opening():
    solc = os.environ.get('SOLC', 'solc')
    require('Version: 0.8.35+commit.47b9dedd' in subprocess.check_output([solc, '--version'], text=True),
            'Expected native solc 0.8.35+commit.47b9dedd')
    sources = source_closure()
    for path in (ENGINE_PATH, CONTROLLER_PATH):
        require(pinned(path) == git('show', f'{QUOTE_SOLIDITY}:{path}').decode(),
                f'Opening and quote compiler inputs differ: {path}')
    request = {'language': 'Solidity', 'sources': sources, 'settings': {'outputSelection': {
        '*': {'': ['ast']},
        ENGINE_PATH: {'': ['ast'], ENGINE: ['storageLayout', 'evm.methodIdentifiers']},
        CONTROLLER_PATH: {'': ['ast'], CONTROLLER: ['evm.methodIdentifiers']},
    }}}
    result = json.loads(subprocess.check_output([solc, '--standard-json', '--no-import-callback'],
                                               input=json.dumps(request), text=True, timeout=120))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    engine = members(result, ENGINE_PATH, ENGINE)
    controller = members(result, CONTROLLER_PATH, CONTROLLER)
    engine_text = sources[ENGINE_PATH]['content']
    controller_text = sources[CONTROLLER_PATH]['content']
    require(source_text(engine_text, engine['constructor']['body']) ==
            '{ collateralToken = token; controller = controller_; }', 'Engine constructor drift')
    for name in ('collateralToken', 'controller'):
        require(engine[name]['mutability'] == 'immutable', f'{name} must be immutable')
    require(all('value' not in node for node in engine.values()
                if node.get('stateVariable') and node['mutability'] == 'mutable'),
            'Engine storage initializer drift')
    construction = controller['constructor']['body']['statements'][-1]['expression']
    require(source_text(controller_text, construction) ==
            'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken)',
            'Controller CREATE operands drift')
    require(controller['engine']['mutability'] == 'immutable', 'Controller engine binding drift')
    require(source_text(engine_text, engine['onlyController']['body']) ==
            "{ require(msg.sender == controller, 'Only the auction controller can perform this operation'); _; }",
            'Engine sender guard drift')
    start = engine['startRepairAuction']
    opened = controller['open']
    require([entry['modifierName']['referencedDeclaration'] for entry in start['modifiers']] ==
            [engine['onlyController']['id']], 'Start modifier drift')
    require([entry['modifierName']['referencedDeclaration'] for entry in opened['modifiers']] ==
            [controller['nonReentrant']['id']], 'Open modifier drift')
    require(all(not entry['returnParameters']['parameters'] for entry in (start, opened)), 'Return ABI drift')
    require(source_text(controller_text, controller['nonReentrant']['body']) ==
            "{ require(!entered, 'Collateral repair auction operation active'); entered = true; _; entered = false; }",
            'Controller lock drift')
    params = start['parameters']['parameters']
    operands = ('closesAt', 'lotAttoEth', 'targetLots', 'inventoryAttoRep', 'repGrid')
    require([param['name'] for param in params] == [name + '_' for name in operands], 'Start parameters drift')
    statements = start['body']['statements']
    require([source_text(engine_text, stmt) for stmt in statements[:3]] == [
        "require(lotAttoEth_ > 0 && targetLots_ <= type(uint128).max / lotAttoEth_, "
        "'Auction ETH target is outside the supported range')",
        "require(inventoryAttoRep_ <= Constants.MAX_ATTO_REP, 'Auction REP inventory is outside the supported range')",
        'uint256 maximum = inventoryAttoRep_ - (inventoryAttoRep_ % repGrid_)',
    ], 'Start guards or maximum drift')
    stores = statements[3:-1]
    require(statements[-1]['nodeType'] == 'EmitStatement', 'Start return boundary drift')
    names = [name for name in operands[:4]] + ['maximumBidAttoRepPerLot', 'repGrid']
    values = [name + '_' for name in operands[:4]] + ['maximum', 'repGrid_']
    require([source_text(engine_text, stmt) for stmt in stores] ==
            [f'{name} = {value}' for name, value in zip(names, values)], 'Ordered start stores drift')

    open_statements = opened['body']['statements']
    require(source_text(controller_text, open_statements[0]) ==
            "require(!opened && block.timestamp < closesAt, 'Collateral repair auction opening unavailable')",
            'Open deadline guard drift')
    delay = open_statements[1]['expression']['arguments'][0]['rightExpression']
    require(source_text(controller_text, open_statements[1]) ==
            "require(closesAt - block.timestamp >= 1 days, 'Collateral repair auction requires one day of bidding')" and
            delay['subdenomination'] == 'days' and delay['value'] == '1', 'Open delay drift')
    call = open_statements[-3]['expression']
    require(call['expression']['referencedDeclaration'] == start['id'] and
            call['expression']['expression']['referencedDeclaration'] == controller['engine']['id'] and
            [arg['referencedDeclaration'] for arg in call['arguments']] ==
            [controller[name]['id'] for name in operands], 'Nested call binding or ordered operands drift')
    require(source_text(controller_text, open_statements[-2]) == 'opened = true' and
            open_statements[-1]['nodeType'] == 'EmitStatement', 'Controller completion drift')

    compiled_engine = result['contracts'][ENGINE_PATH][ENGINE]
    compiled_controller = result['contracts'][CONTROLLER_PATH][CONTROLLER]
    require('open()' in compiled_controller['evm']['methodIdentifiers'] and
            'startRepairAuction(uint256,uint256,uint256,uint256,uint256)' in
            compiled_engine['evm']['methodIdentifiers'], 'Opening dispatch ABI drift')
    layout = compiled_engine['storageLayout']
    by_label = {entry['label']: entry for entry in layout['storage']}

    def field(name, slot, width):
        entry = by_label[name]
        require((int(entry['slot']), entry['offset'], int(layout['types'][entry['type']]['numberOfBytes'])) ==
                (slot, 0, width), f'Layout drift: {name}')
        return entry

    slots = [field(name, slot, 32)['slot'] for slot, name in enumerate(names)]
    field('bidCount', 8, 32)
    field('finalized', 9, 1)
    clearing = layout['types'][field('clearing', 10, 160)['type']]['members']
    require([(entry['label'], entry['slot'], entry['offset']) for entry in clearing] == [
        ('attoRepPerLot', '0', 0), ('filledLots', '1', 0), ('raisedAttoEth', '2', 0),
        ('soldAttoRep', '3', 0), ('raiseLimitReached', '4', 0),
    ], 'Clearing read layout drift')
    field('root', 18, 12)
    bids = field('bids', 15, 32)
    nodes = field('nodes', 17, 32)
    for entry, expected in (
        (bids, {'bidder': ('0', 0, '20')}),
        (nodes, {'left': ('0', 0, '12'), 'right': ('0', 12, '12'), 'subtreeLots': ('1', 0, '16')}),
    ):
        mapping = layout['types'][entry['type']]
        require(layout['types'][mapping['key']]['label'] == 'uint256', 'Mapping key width drift')
        actual = {member['label']: (member['slot'], member['offset'],
                  layout['types'][member['type']]['numberOfBytes'])
                  for member in layout['types'][mapping['value']]['members']}
        require(all(actual.get(name) == value for name, value in expected.items()), 'Packed engine layout drift')

    constants = members(result, CONSTANTS, 'Constants')
    cap = constants['MAX_ATTO_REP']['value']
    inventory_limit = int(Decimal(cap['value'].replace('_', '')))
    require(inventory_limit == 11_000_000 * 10**18, 'Engine inventory limit drift')
    print('PASS: pinned constructor, controller call, ordered engine stores, ABI and packed layout', flush=True)
    return f'''import Inv51Packed

namespace Inv54.OpeningWrites
structure Layout where
  slots : List Inv51.Storage.Word
  openingDelay : Nat
  inventoryLimit : Nat

def layout : Layout := ⟨[{", ".join(slots)}], {int(delay['value']) * 86400}, {inventory_limit}⟩
end Inv54.OpeningWrites
'''


def main():
    layout = bind_opening()
    # Extend the published focused driver in scratch. Its source, imports,
    # generation digests and audited theorem roots remain pinned.
    with tempfile.TemporaryDirectory(prefix='inv54-opening-writes-') as tmp:
        stage = Path(tmp)
        wrapper = stage / CORE / 'inv54/QuoteWrapper'
        wrapper.mkdir(parents=True)
        for path in git('ls-tree', '-r', '--name-only', BASELINE,
                        f'{CORE}/inv54/QuoteWrapper').decode().splitlines():
            (wrapper / Path(path).name).write_text(pinned(path))
        (wrapper / 'OpeningLayout.lean').write_text(layout)
        for name in ('OpeningWrites', 'OpeningExample'):
            (wrapper / f'{name}.lean').write_bytes((HERE / f'{name}.lean').read_bytes())
        driver = wrapper / 'replay.py'
        script = (ROOT / CORE / 'inv54/QuoteWrapper/replay.py').read_text()
        anchor = "'QuoteWrapperReached', 'QuoteWrapperPublic', 'QuoteWrapperCut'):"
        require(script.count(anchor) == 1, 'Published replay module list drift')
        script = script.replace(anchor, anchor[:-2] + ", 'OpeningLayout', 'OpeningWrites', 'OpeningExample'):")
        script = script.replace('ROOT = HERE.parents[3]', f'ROOT = Path({str(ROOT)!r})')
        audit = 'EXACT_AXIOMS = {'
        require(script.count(audit) == 1, 'Published replay audit drift')
        script = script.replace(audit, audit + """
    'Inv54.OpeningWrites.Represented.frame': WORD_AXIOMS,
    'Inv54.OpeningWrites.Represented.genesis': BASE_AXIOMS,
    'Inv54.OpeningWrites.Represented.opening': BASE_AXIOMS,
    'Inv54.OpeningWrites.abi_return_from_open': NATIVE_AXIOMS,
    'Inv54.OpeningWrites.Example.positive_public_application': NATIVE_AXIOMS,
    'Inv54.OpeningWrites.Example.opening_at_cap_one': NATIVE_AXIOMS,""")
        owners = 'NATIVE_OWNERS = {'
        require(script.count(owners) == 1, 'Published replay certificate owners drift')
        script = script.replace(owners, owners + """
    'Inv54.OpeningWrites.abi_return_from_open': WRAPPER | MIN,
    'Inv54.OpeningWrites.Example.positive_public_application': WRAPPER | MIN | {
        f'Inv54.OpeningWrites.Example.{name}' for name in (
            'separated', 'firstSnapshot', 'firstSubmission', 'secondSubmission', 'quoteSnapshot',
            'positive_public_application')},
    'Inv54.OpeningWrites.Example.opening_at_cap_one': {'Inv54.OpeningWrites.Example.separated'},""")
        driver.write_text(script)
        subprocess.run(['python3', '-IB', str(driver)], cwd=ROOT, check=True)


if __name__ == '__main__':
    main()
