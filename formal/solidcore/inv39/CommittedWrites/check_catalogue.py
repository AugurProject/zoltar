"""Bind the physical factory slots, exact REP writers, and lowered REP model."""
import collections
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent / 'Current'), str(HERE.parent.parent)]
from bind import ERC20, ROOT, TOKEN, ZOLTAR, named, require, walk
from check_contracts import order_bases, read_ast

def compile_layout(solc, sources):
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity',
        'sources': {p: {'content': data} for p, data in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast'], '*': ['storageLayout']}}},
    }), text=True))
    for diagnostic in result.get('errors', []):
        require(diagnostic['severity'] != 'error', diagnostic['formattedMessage'])
    return result

def census(result):
    layout = result['contracts'][ZOLTAR]['Zoltar']['storageLayout']
    fields = {s['label']: (s['slot'], s['offset'], s['type']) for s in layout['storage']}
    registry = fields['universes']
    snapshot = fields['childUniverseTheoreticalSupplySnapshotsAttoRep']
    require(registry[:2] == ('0', 0) and snapshot[:2] == ('3', 0), 'Factory mapping slots changed')
    types = layout['types']
    for entry in (registry, snapshot):
        mapping = types[entry[2]]
        require(mapping['encoding'] == 'mapping' and types[mapping['key']]['label'] == 'uint248',
                'Factory mapping key encoding changed')
    require(types[types[snapshot[2]]['value']]['label'] == 'uint256', 'Snapshot word type changed')
    members = types[types[registry[2]]['value']]['members']
    require([(m['label'], m['slot'], m['offset'], types[m['type']]['numberOfBytes']) for m in members] == [
        ('forkTime', '0', 0, '32'), ('forkQuestionId', '1', 0, '32'),
        ('forkingOutcomeIndex', '2', 0, '32'), ('reputationToken', '3', 0, '20'),
        ('parentUniverseId', '4', 0, '31'),
    ], 'Registry row layout changed')

    units = {path: value['ast']['nodes'] for path, value in result['sources'].items()}
    erc20 = named(units[ERC20], 'ERC20', 'ContractDefinition')
    balances = named(erc20['nodes'], '_balances', 'VariableDeclaration')['id']
    writes = collections.Counter()
    for unit in units.values():
        for contract in (node for node in unit if node['nodeType'] == 'ContractDefinition'):
            for fn in (node for node in contract['nodes'] if node['nodeType'] in (
                    'FunctionDefinition', 'ModifierDefinition')):
                for node in walk([fn.get('body'), fn.get('modifiers')]):
                    if node['nodeType'] == 'Assignment':
                        lhs = node['leftHandSide']
                    elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                        lhs = node['subExpression']
                    else:
                        continue
                    if any(part.get('referencedDeclaration') == balances for part in walk(lhs)):
                        writes[(contract['name'], fn['name'], node['operator'])] += 1
    require(writes == {('ERC20', '_update', '='): 1, ('ERC20', '_update', '+='): 1},
            f'Balance writer census changed: {writes}')
    print('Bound factory word layout and both REP balance writers')

def lowered_rep(solc, solidcore, scratch, sources):
    """Use the same flatten/project/render pipeline as check_contracts."""
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=solidcore, text=True).strip()
    require(revision == 'e35dfa436c3855f16a9ed15d251ec5c640dd4399', 'Unexpected SolidCore revision')
    subprocess.run(['git', 'diff', '--quiet', 'HEAD', '--', 'SolidCore', 'prototypes', 'scripts'],
                   cwd=solidcore, check=True)
    sys.path[:0] = [str(solidcore / 'prototypes/source'), str(solidcore / 'scripts')]
    from assembly import lower_assembly
    from call_types import preserve_numeric_call_types
    from project import project
    import solc_ast_to_lean_source as importer

    project_dir = scratch / 'solidity'
    for name, data in sources.items():
        dest = scratch / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(data)
    flat = scratch / 'FlatRep.sol'
    key = TOKEN.removeprefix('solidity/')
    subprocess.run([os.environ.get('FORGE', 'forge'), 'flatten', '--root', str(project_dir),
                    '-j', '1', str(project_dir / key), '-o', str(flat)], check=True,
                   cwd=project_dir, env={**os.environ, 'FOUNDRY_SOLC': solc, 'FOUNDRY_OFFLINE': 'true'},
                   stdout=subprocess.DEVNULL)
    source = flat.read_text()
    try:
        ast = read_ast(solc, {'Flat.sol': source})['Flat.sol']
    except ValueError as exc:
        if 'Definition of base has to precede' not in str(exc):
            raise
        ast = read_ast(solc, {'Flat.sol': order_bases(source, solc)})['Flat.sol']
    target, _ = preserve_numeric_call_types(project(ast, 'ReputationToken'))
    namespace = 'SolidCore.Solidity.Inv39Generated'
    body = importer.render_module(lower_assembly(target), key, 'ReputationToken', namespace, True,
                                  analyzed_solc_028=False)
    return 'import SolidCore.Solidity.Checked\n' + body + f'''
#eval match SolidCore.Solidity.TypeCheck.CheckedInput.contract {namespace}.importedSourceUnit "ReputationToken" with
      | .ok contract => if (contract.program.constructorFunctionFor? contract.decl).isSome then "PASS" else "FAIL constructor translation"
      | .error e => "FAIL " ++ reprStr e
'''

if __name__ == '__main__':
    solc, solidcore, scratch = sys.argv[1:]
    pins = (HERE.parent / 'Current' / 'sources.sha256').read_text().splitlines()
    sources = {}
    for digest, path in (line.split() for line in pins):
        data = (ROOT / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'Reviewed source drift: {path}')
        sources[path] = data.decode()
    census(compile_layout(solc, sources))
    source = lowered_rep(solc, Path(solidcore), Path(scratch), sources)
    (Path(scratch) / "FreshRep.lean").write_text(source)
    expected = (HERE / 'current-model.sha256').read_text().strip()
    require(hashlib.sha256(source.encode()).hexdigest() == expected, 'Current lowered REP source drift')
    print('Bound the freshly lowered current REP model')
