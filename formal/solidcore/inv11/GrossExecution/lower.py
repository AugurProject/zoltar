"""Generate checked SolidCore units from the pinned coordinator and INV-32 harness."""

import json
from pathlib import Path
import posixpath
import runpy
import subprocess
import sys

COORDINATOR = 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol'
HARNESS = 'solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol'
MATH = 'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/math/Math.sol'


def generate(stage, work, solidcore, solc):
    core = stage / 'formal/solidcore'
    sys.path[:0] = [str(core), str(solidcore / 'prototypes/source'), str(solidcore / 'scripts')]
    from assembly import lower_assembly
    from call_types import preserve_numeric_call_types
    from project import project
    from solc_ast_to_lean_source import render_module

    choices = runpy.run_path(str(core / 'inv12/Choices/check.py'))
    oracle, oz, imports = (choices[name] for name in ('ORACLE', 'OZ', 'IMPORT'))
    for path, module in ((COORDINATOR, 'GrossGenerated'), (HARNESS, 'Inv32Generated')):
        contract = Path(path).stem
        sources = {}
        pending = [path]
        while pending:
            name = pending.pop()
            if name in sources:
                continue
            data = (stage / name).read_bytes()
            content = data.decode()
            if name.startswith(oracle):
                content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
            sources[name] = {'content': content}
            for dependency in imports.findall(data):
                dependency = dependency.decode()
                if dependency.startswith('@openzeppelin/'):
                    pending.append(oz + dependency.removeprefix('@openzeppelin/'))
                else:
                    pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(name), dependency)))
        settings = {'remappings': [f'@openzeppelin/={oz}'], 'outputSelection': {'*': {'': ['ast']}}}
        request = {'language': 'Solidity', 'sources': sources, 'settings': settings}
        result = json.loads(subprocess.check_output([solc, '--standard-json', '--no-import-callback'],
                                                   input=json.dumps(request), text=True))
        errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
        if errors or result['sources'].keys() != sources.keys():
            raise SystemExit('\n'.join(errors) or 'Unexpected compiler source closure')
        ast = result['sources'][path]['ast']
        ast['nodes'] = [node for source in result['sources'].values() for node in source['ast']['nodes']
                        if node['nodeType'] != 'ImportDirective']
        if path == HARNESS:
            # Inv32ExecutionBridge indexes the Math declaration as in the
            # published harness model. Keep that declaration ordering.
            safe_cast, = (node for node in ast['nodes'] if node.get('name') == 'SafeCast')
            math, = (node for node in ast['nodes'] if node.get('name') == 'Math')
            ast['nodes'].remove(safe_cast)
            ast['nodes'].insert(ast['nodes'].index(math), safe_cast)
        if path == COORDINATOR:
            root, = (node for node in ast['nodes'] if node.get('name') == contract)
            choose, = (node for node in root['nodes'] if node.get('name') == 'choose')
            statements = choose['body']['statements']
            math, = (node for node in result['sources'][MATH]['ast']['nodes']
                     if node.get('name') == 'Math')
            floor, = (node for node in math['nodes'] if node.get('name') == 'mulDiv' and
                      len(node['parameters']['parameters']) == 3)
            call = statements[15]['expression']['rightHandSide']['expression']
            if call['referencedDeclaration'] != floor['id']:
                raise SystemExit('Coordinator call does not resolve to vendored three-word Math.mulDiv')
            # Keep the two aliases and the typed statements from the
            # commitment update through the parentCash write. ChoiceWrites
            # independently checks statement order and the full storage layout.
            # The prepared child and exported commitment enter at this cut.
            choose['modifiers'] = []
            choose['parameters']['parameters'] = [choose['parameters']['parameters'][0],
                statements[3]['declarations'][0], statements[7]['declarations'][0]]
            choose['body']['statements'] = [*statements[9:11], *statements[13:16]]
            root['nodes'] = [choose, *(node for node in root['nodes']
                if node.get('name') in {'entered', 'clocks', 'UniverseClock', 'Fork', 'Branch', 'forks', 'branches'})]
            branch, = (node for node in root['nodes'] if node.get('name') == 'Branch')
            branch['members'] = branch['members'][:5]
            root['baseContracts'] = []
            root['linearizedBaseContracts'] = [root['id']]
        typed, _ = preserve_numeric_call_types(project(ast, contract))
        code = render_module(lower_assembly(typed), path.removeprefix('solidity/'), contract,
                             f'SolidCore.Solidity.{module}', True)
        (work / f'{module}.lean').write_text('import SolidCore.Solidity.Checked\n' + code)
