"""Check the packed write proof against the current compiler layout and function bodies."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
CONTRACT = 'SecurityPoolUniformPriceRepairAuction'
ENTRY = f'solidity/contracts/statoblast/{CONTRACT}.sol'
IMPORT = re.compile(r'^import\s+[^;]*?["\']([^"\']+)["\']\s*;', re.MULTILINE)
MODULES = ('Inv51Layout', 'Inv51Packed', 'Inv51Refresh', 'Inv51RotationWrites', 'Inv51StoredBridge')
THEOREMS = (
    'replace_bit', 'replace_preserves_outside_mask', 'write_left_decoded',
    'write_right_decoded', 'write_height_decoded', 'write_lots_decoded',
    'writeNode_other', 'writeNode_bid', 'refresh_success', 'rewire_decoded',
    'rotate_success', 'refresh_matches_stored',
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def compile_current(solc):
    require('Version: 0.8.35+commit.47b9dedd' in subprocess.check_output(
        [solc, '--version'], text=True), 'Expected native solc 0.8.35+commit.47b9dedd')
    sources = {}
    todo = [ENTRY]
    while todo:
        path = todo.pop()
        if path in sources:
            continue
        source = (REPO / path).read_text()
        sources[path] = {'content': source}
        for dependency in IMPORT.findall(source):
            require(dependency.startswith('.'), f'Unexpected external import in {path}')
            todo.append((REPO / Path(path).parent / dependency).resolve().relative_to(REPO).as_posix())
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {ENTRY: {'': ['ast'], CONTRACT: ['storageLayout']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources[ENTRY]['content'], output['sources'][ENTRY]['ast'], output['contracts'][ENTRY][CONTRACT]['storageLayout']


def check_bodies(source, ast):
    owner, = [node for node in ast['nodes']
              if node['nodeType'] == 'ContractDefinition' and node['name'] == CONTRACT]
    functions = {node['name']: node for node in owner['nodes'] if node['nodeType'] == 'FunctionDefinition'}
    source = source.encode()

    def statement(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().strip().rstrip(';').split())

    expected = {
        '_refresh': [
            'Node storage node = nodes[id]',
            'uint8 leftHeight = nodes[node.left].height',
            'uint8 rightHeight = nodes[node.right].height',
            'node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 1',
            'node.subtreeLots = _amount128(uint256(nodes[node.left].subtreeLots) + bids[id].lots + nodes[node.right].subtreeLots)',
        ],
        '_amount128': [
            "require(value <= type(uint128).max, 'Auction amount exceeds the supported range')",
            'return uint128(value)',
        ],
    }
    for name, outer, inner in (('_rotateLeft', 'right', 'left'), ('_rotateRight', 'left', 'right')):
        expected[name] = [
            f'pivot = nodes[id].{outer}',
            f'nodes[id].{outer} = nodes[pivot].{inner}',
            f'nodes[pivot].{inner} = id',
            '_refresh(id)', '_refresh(pivot)',
        ]
    for name, statements in expected.items():
        actual = [statement(node) for node in functions[name]['body']['statements']]
        require(actual == statements, f'Unexpected typed-AST body for {name}')


def check_layout(layout):
    types = layout['types']
    variables = {field['label']: field for field in layout['storage']}

    def mapping(name):
        variable = variables[name]
        kind = types[variable['type']]
        require(kind['encoding'] == 'mapping' and types[kind['key']]['label'] == 'uint256'
                and variable['offset'] == 0, f'Unexpected mapping declaration for {name}')
        value = types[kind['value']]
        require(value['numberOfBytes'] == '96', f'Unexpected mapping extent for {name}')
        return int(variable['slot']), {field['label']: field for field in value['members']}

    def check_member(lean_name, field):
        label = types[field['type']]['label']
        require(re.fullmatch(r'uint(?:8|96|128|256)', label), f'Unexpected type for {lean_name}: {label}')
        slot, offset, width = int(field['slot']), field['offset'] * 8, int(types[field['type']]['numberOfBytes']) * 8
        require(f'def {lean_name} : Field := ⟨{slot}, {offset}, {width}⟩' in definitions,
                f'Lean layout mismatch for {lean_name}')

    definitions = set((HERE / 'Inv51Layout.lean').read_text().splitlines())
    nodes_slot, nodes = mapping('nodes')
    bids_slot, bids = mapping('bids')
    for name, slot in (('nodes', nodes_slot), ('bids', bids_slot)):
        require(f'def {name}Slot : Nat := {slot}' in definitions, f'Lean mapping root mismatch for {name}')
    for name, field in nodes.items():
        check_member('node' + name[0].upper() + name[1:], field)
    require(set(nodes) == {'left', 'right', 'height', 'subtreeLots', 'removedLots',
                           'pendingAttoEth', 'ownedAttoEth'}, 'Unexpected Node members')
    check_member('bidLots', bids['lots'])


def check_proofs(lean):
    require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True),
            'Expected Lean 4.36.0')
    prior = os.environ.get('INV51_OLEANS', '')
    require(prior and (Path(prior) / 'Inv51Stored.olean').is_file(),
            'Set INV51_OLEANS to the existing build directory containing Inv51Stored.olean')
    with tempfile.TemporaryDirectory(prefix='inv51-storage-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join((str(work), str(Path(prior).resolve()))))
        for module in MODULES:
            source = (HERE / f'{module}.lean').read_text()
            require(not re.search(r'\b(sorry|admit|axiom)\b', source), f'Proof hole in {module}')
            (work / f'{module}.lean').write_text(source)
            subprocess.run([lean, '-o', f'{module}.olean', f'{module}.lean'], cwd=work, env=env, check=True)
        (work / 'Audit.lean').write_text(
            'import Inv51RotationWrites\nimport Inv51StoredBridge\n'
            + ''.join(f'#print axioms Inv51.Storage.{name}\n' for name in THEOREMS))
        result = subprocess.check_output([lean, 'Audit.lean'], cwd=work, env=env, text=True)
        for name in THEOREMS:
            match = re.search(
                rf"'Inv51\.Storage\.{name}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
                result)
            require(match is not None, f'Missing axiom audit for {name}')
            used = set((match[1] or '').split(', ')) - {''}
            require(used <= {'propext', 'Classical.choice', 'Quot.sound'}, f'Unexpected axioms for {name}: {used}')
    print(f'PASS: {len(MODULES)} new Lean modules and {len(THEOREMS)} axiom audits')


if __name__ == '__main__':
    source, ast, layout = compile_current(os.environ.get('SOLC_035', 'solc'))
    check_bodies(source, ast)
    check_layout(layout)
    print('PASS: current solc layout and ordered refresh and rotation statements', flush=True)
    check_proofs(os.environ.get('LEAN', 'lean'))
