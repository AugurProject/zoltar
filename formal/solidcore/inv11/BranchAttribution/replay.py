"""Rebuild branch attribution and check the production event and allocation operands."""

import argparse
import os
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent / 'CashAllocation'
BASE = 'de6c1cb656cc47170132344b0bd4736ee5db6f91'


def replay(solc, lean):
    tools = runpy.run_path(str(PARENT / 'replay.py'))
    git, require = tools['git'], tools['require']
    require('0.8.35+commit.47b9dedd.' in subprocess.check_output([solc, '--version'], text=True), 'Expected solc 0.8.35')
    require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True), 'Expected Lean 4.36.0')
    require(not git('diff', '--name-only', BASE, '--', 'solidity/contracts'),
            'Production sources differ from the branch-attribution baseline')
    compile_sources = tools['compile_sources']
    with patch.dict(compile_sources.__globals__, {'REVISION': BASE}):
        sources, ast = compile_sources(solc)
    require(tools['census'](sources, ast) == (PARENT / 'writers.txt').read_text(), 'Allocation writer census drift')
    tools['check_operands'](sources, ast)
    coordinator = 'SecurityPoolForkCoordinator'
    members, = (n['nodes'] for n in ast[tools['POOL'] + coordinator + '.sol']['ast']['nodes']
                if n.get('name') == coordinator and n['nodeType'] == 'ContractDefinition')
    event, = (n for n in members if n['nodeType'] == 'EventDefinition' and n['name'] == 'BranchChosen')
    shape = [(p['name'], p['typeDescriptions']['typeString'], p['indexed']) for p in event['parameters']['parameters']]
    require(shape == [('universeId', 'uint248', True), ('owner', 'address', True), ('outcome', 'uint256', True),
                      ('backing', 'uint256', False), ('commitment', 'uint256', False)], 'BranchChosen ABI drift')
    emitters = [(n['name'], emitted) for n in members if n['nodeType'] == 'FunctionDefinition'
                for emitted in tools['walk'](n.get('body')) if emitted['nodeType'] == 'EmitStatement'
                and emitted['eventCall']['expression'].get('referencedDeclaration') == event['id']]
    files = {info['id']: name for name, info in ast.items()}
    require([(name, tools['source_span'](sources, files, node)) for name, node in emitters] ==
            [('choose', 'emit BranchChosen(source, msg.sender, outcome, rep, commitment)')],
            'Choice receipt must identify the committing source, outcome, owner and exported commitment')
    proof = PARENT / 'CashAllocation.lean'
    require(PR3.matches(proof, git('show', f'{BASE}:{proof.relative_to(tools["REPO"])}'), proof.read_bytes(),
                        tools['REPO']), 'Imported proof drift')
    with TemporaryDirectory(prefix='inv11-attribution-') as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(work))
        for module in (proof, HERE / 'BranchAttribution.lean'):
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            '-o', work / (module.stem + '.olean'), module], env=env, check=True,
                           stdout=subprocess.DEVNULL)
        audit = subprocess.check_output([lean, '-DwarningAsError=true', HERE / 'Audit.lean'], env=env, text=True)
        require(audit == (HERE / 'axioms.txt').read_text(), 'Unexpected axiom report:\n' + audit)
        print(audit, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    replay(args.solc.resolve(), args.lean.resolve())
