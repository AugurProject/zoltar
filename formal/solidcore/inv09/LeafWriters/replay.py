"""Audit the index writer and helper census and check the position-leaf induction."""

import argparse
import os
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
INV = HERE.parent
BASE = '4e35331bccf864d51559617cd82986ab517b20bc'


def inventory(projection, walk, root_target):
    names = ('SecurityPoolCommitmentTree', 'SecurityPoolCommitmentIndex')
    contracts = [node for unit in projection.sources.values() for node in unit['ast']['nodes']
                 if node.get('name') in names and node['nodeType'] == 'ContractDefinition']
    fields = {}
    helpers = {}
    functions = []
    for contract in contracts:
        for declaration in contract['nodes']:
            kind = declaration['nodeType']
            name = declaration.get('name')
            if kind == 'StructDefinition' and name in ('Node', 'Position'):
                for field in declaration['members']:
                    if field['name'] in ('parent', 'height', 'commitment', 'rep', 'price',
                                         'retainedCommitment', 'node', 'left', 'right'):
                        fields[field['id']] = name + '.' + field['name']
            if kind == 'VariableDeclaration' and name in ('positions', 'nodes', 'lastNode', 'lastPositionId'):
                fields[declaration['id']] = name
            if kind in ('FunctionDefinition', 'ModifierDefinition'):
                functions.append((name, declaration))
                if name in ('_attach', '_detach', '_repair', '_balance', '_rotateLeft', '_rotateRight',
                            '_branch', '_refresh', '_insert'):
                    helpers[declaration['id']] = name
    rows = []
    for name, function in functions:
        for node in walk(function.get('body')):
            kind = node['nodeType']
            if kind == 'InlineAssembly':
                raise ValueError(f'Unexpected inline assembly in {name}')
            if kind == 'FunctionCall' and node['expression'].get('referencedDeclaration') in helpers:
                rows.append(f'{name} calls {projection.source(node)}')
            if kind == 'Assignment':
                target = node['leftHandSide']
            elif kind == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            else:
                continue
            parts = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
            for part in parts:
                field = fields.get(root_target(part)) if part else None
                if field:
                    rows.append(f'{name} writes {field} via {projection.source(node)}')
    return '\n'.join(sorted(rows)) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    base = runpy.run_path(str(INV / 'check.py'))
    walk = runpy.run_path(str(INV / 'Service/check.py'))['walk']
    target = runpy.run_path(str(INV / 'WriterHistory/check.py'))['root_target']
    for tool, version in ((args.solc, '0.8.39+commit.ce47f2c8'), (args.lean, 'version 4.36.0,')):
        if version not in subprocess.check_output([tool, '--version'], text=True):
            raise SystemExit(f'Expected {tool} version {version}')
    with patch.dict(base['production'].__globals__, BASELINE=BASE):
        projection = base['Projection'](*base['production'](args.solc))
    actual = inventory(projection, walk, target)
    if actual != (HERE / 'writers.txt').read_text():
        raise SystemExit('Unexpected writer census:\n' + actual)
    print(f'Checked {len(actual.splitlines())} writer and internal call sites')
    guards = projection.body('CommitmentTree', '_balance')['statements'][1:3]
    for branch, side, opposite in zip(guards, ('left', 'right'), ('right', 'left'), strict=True):
        projection.check(branch['condition'], f'nodes[node.{side}].height > nodes[node.{opposite}].height + 1')
        inner = branch['trueBody']['statements'][1]
        projection.check(inner['condition'], f'nodes[nodes[{side}].{opposite}].height > nodes[nodes[{side}].{side}].height')
    repair = projection.body('CommitmentTree', '_repair')['statements'][0]
    projection.check(repair['condition'], 'cursor != 0')
    projection.check(repair['body']['statements'][0], 'uint256 parent = nodes[cursor].parent')
    projection.check(repair['body']['statements'][-1], 'cursor = parent')
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(work))
        generated = work / 'CurrentSource.lean'
        generated.write_text(projection.generate())
        for name in ('Word', 'CurrentSource', 'Path', 'Eligibility', 'Cursor'):
            src = generated if name == 'CurrentSource' else INV / (name + '.lean')
            subprocess.run([args.lean, '-DwarningAsError=true', '--root=' + str(src.parent),
                            '-o', work / (name + '.olean'), src], env=env, check=True)
        axioms = subprocess.check_output([args.lean, '-DwarningAsError=true', HERE / 'LeafWriters.lean'],
                                         env=env, text=True)
    if axioms != (HERE / 'axioms.txt').read_text():
        raise SystemExit('Unexpected axiom report:\n' + axioms)
    print(axioms, end='')


if __name__ == '__main__':
    main()
