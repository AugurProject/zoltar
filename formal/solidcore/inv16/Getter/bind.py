"""Bind the read-only Lean semantics to solc's selected getter bodies and layout."""

import argparse
import json
from pathlib import Path
import re
import subprocess


TREE = 'solidity/contracts/statoblast/SecurityPoolPersistentMap.sol'
QUESTION = 'solidity/contracts/statoblast/SecurityPoolQuestionMap.sol'
PROBE = 'Inv16GetterLayoutProbe.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def compact(source):
    return re.sub(r'\s+', '', source)


def declarations(ast, kind, name):
    return [
        item for item in ast['nodes']
        if item['nodeType'] == kind and item['name'] == name
    ]


def select_getter(output, path, library, parameters, body):
    [contract] = declarations(output['sources'][path]['ast'], 'ContractDefinition', library)
    [getter] = declarations(contract, 'FunctionDefinition', 'get')
    require(getter['visibility'] == 'internal' and getter['stateMutability'] == 'view',
            f'{library}.get calling convention changed')
    actual = [
        (param['name'], param['typeDescriptions']['typeString'], param['storageLocation'])
        for param in getter['parameters']['parameters']
    ]
    require(actual == parameters, f'{library}.get parameters changed')
    [result] = getter['returnParameters']['parameters']
    require(result['typeDescriptions']['typeString'] == 'uint256'
            and result['name'] == ('value' if path == TREE else ''),
            f'{library}.get return convention changed')
    start, length, _ = map(int, getter['body']['src'].split(':'))
    source = Path(path).read_bytes()[start:start + length].decode()
    require(compact(source) == compact(body), f'{library}.get body changed')
    return getter


def layout_definitions(layout):
    types = layout['types']

    def members(type_id):
        return {member['label']: member for member in types[type_id]['members']}

    def member(fields, name, label):
        entry = fields[name]
        require(types[entry['type']]['label'] == label, f'Unexpected type for {name}')
        return entry, int(entry['slot']), entry['offset']

    [store] = layout['storage']
    require((store['label'], store['slot'], store['offset']) == ('questions', '0', 0),
            'Layout probe must start at slot zero')
    questions = members(store['type'])
    tree, tree_slot, tree_byte = member(
        questions, 'tree', 'struct SecurityPoolPersistentMap.Store')
    indices, index_slot, index_byte = member(questions, 'indices', 'mapping(uint256 => uint64)')
    require(tree_byte == index_byte == 0 and types[indices['type']]['encoding'] == 'mapping',
            'Unexpected question store layout')

    tree_fields = members(tree['type'])
    _, last_id_slot, last_id_byte = member(tree_fields, 'lastId', 'uint64')
    nodes, nodes_slot, nodes_byte = member(
        tree_fields, 'nodes', 'mapping(uint64 => struct SecurityPoolPersistentMap.Node)')
    node_map = types[nodes['type']]
    require(nodes_byte == 0 and node_map['encoding'] == 'mapping',
            'Unexpected node mapping layout')
    row = members(node_map['value'])
    _, key_slot, key_byte = member(row, 'key', 'uint256')
    _, value_slot, value_byte = member(row, 'value', 'uint256')
    _, left_slot, left_byte = member(row, 'left', 'uint64')
    _, right_slot, right_byte = member(row, 'right', 'uint64')
    _, bit_slot, bit_byte = member(row, 'bit', 'uint16')
    require(key_byte == value_byte == 0 and left_slot == right_slot == bit_slot,
            'Unexpected node field packing')

    slots = dict(tree=tree_slot, indices=index_slot, lastId=last_id_slot, nodes=nodes_slot,
                 key=key_slot, value=value_slot, links=left_slot)
    offsets = dict(lastIdByte=last_id_byte, leftByte=left_byte, rightByte=right_byte, bitByte=bit_byte)
    lines = ['namespace Inv16FreshRoot.Getter.Layout']
    lines.extend(f'def {name} : BitVec 256 := {value}' for name, value in slots.items())
    lines.extend(f'def {name} : Nat := {value}' for name, value in offsets.items())
    lines.append('end Inv16FreshRoot.Getter.Layout')
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('solc')
    parser.add_argument('lean_output', type=Path)
    args = parser.parse_args()
    version = subprocess.check_output([args.solc, '--version'], text=True)
    # Historical sources declare 0.8.35; the current sources declare 0.8.39.
    match = re.search(r'^Version: (0\.8\.(?:35|39))(?:\+|$)', version, re.MULTILINE)
    require(match, 'Expected solc 0.8.35 or 0.8.39')
    request = {
        'language': 'Solidity',
        'sources': {
            path: {'urls': [path]} for path in (TREE, QUESTION)
        } | {
            PROBE: {'content': f'''
                pragma solidity {match[1]};
                import {{ SecurityPoolQuestionMap }} from "{QUESTION}";
                contract Inv16GetterLayoutProbe {{ SecurityPoolQuestionMap.Store questions; }}
            '''},
        },
        'settings': {'outputSelection': {
            TREE: {'': ['ast']},
            QUESTION: {'': ['ast']},
            PROBE: {'Inv16GetterLayoutProbe': ['storageLayout']},
        }},
    }
    output = json.loads(subprocess.run(
        [args.solc, '--base-path', '.', '--standard-json'],
        input=json.dumps(request), text=True, capture_output=True, check=True,
    ).stdout)
    errors = [diag['formattedMessage'] for diag in output.get('errors', [])
              if diag['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    tree_getter = select_getter(output, TREE, 'SecurityPoolPersistentMap', [
        ('self', 'struct SecurityPoolPersistentMap.Store', 'storage'),
        ('root', 'uint64', 'default'), ('key', 'uint256', 'default'),
    ], '''{
        while (root != 0) {
            Node storage node = self.nodes[root];
            if (node.bit == 0) return node.key == key ? node.value : 0;
            root = (key & (uint256(1) << (node.bit - 1))) == 0 ? node.left : node.right;
        }
    }''')
    question_getter = select_getter(output, QUESTION, 'SecurityPoolQuestionMap', [
        ('self', 'struct SecurityPoolQuestionMap.Store', 'storage'),
        ('root', 'uint64', 'default'), ('questionId', 'uint256', 'default'),
    ], '''{
        uint64 index = self.indices[questionId];
        return index == 0 ? 0 : self.tree.get(root, index);
    }''')
    call = question_getter['body']['statements'][1]['expression']['falseExpression']
    require(call['expression']['referencedDeclaration'] == tree_getter['id'],
            'Question getter must call the selected persistent getter')

    layout = output['contracts'][PROBE]['Inv16GetterLayoutProbe']['storageLayout']
    args.lean_output.write_text(layout_definitions(layout))
    print('Bound both production getter bodies and their storage layout')


if __name__ == '__main__':
    main()
