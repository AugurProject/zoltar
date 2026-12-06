"""Check the current Solidity inputs and the INV-12 keyed choice trace."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import posixpath
import re
import runpy
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = 'e6823a22e8efe654bd23bafa75ddbf5ba42f0b03'
CONTRACTS = 'solidity/contracts/'
COORDINATOR = CONTRACTS + 'statoblast/SecurityPoolForkCoordinator.sol'
POOL = CONTRACTS + 'statoblast/SecurityPool.sol'
ORACLE = CONTRACTS + 'statoblast/openOracle/'
OZ = ORACLE + 'openzeppelin/'
IMPORT = re.compile(rb'(?m)^import\s+[^;]*?["\']([^"\']+)["\'][^;]*;')
THEOREMS = {
    'totals_from_initial', 'count_after_choice', 'dust_from_initial',
    'repeated_child_example', 'zero_gross_example',
}
FOUNDATIONS = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


DIGESTS = {path: digest for digest, path in (
    line.split('  ', 1) for line in (HERE / 'inputs.sha256').read_text().splitlines()
)}


def audited_input(path):
    current = (REPO / path).read_bytes()
    require(sha256(current).hexdigest() == DIGESTS.get(str(path)), f'Audited input differs from {BASELINE}: {path}')
    return current


def solidity_inputs():
    sources = {}
    pending = [COORDINATOR, POOL]
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        data = audited_input(path)
        # The AST/layout pass uses one compiler. Preserve and check the original blobs first.
        content = data.decode()
        if path.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
        sources[path] = {'content': content}
        for name in IMPORT.findall(data):
            name = name.decode()
            if name.startswith('@openzeppelin/'):
                target = OZ + name.removeprefix('@openzeppelin/')
            else:
                target = posixpath.normpath(posixpath.join(posixpath.dirname(path), name))
                require(name.startswith('.') and target.startswith(CONTRACTS),
                        f'Unexpected import in {path}: {name}')
            pending.append(target)
    return sources


def verify_solidity(solc, work):
    version = subprocess.check_output([solc, '--version'], cwd=work, text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, 'Expected solc 0.8.35')
    sources = solidity_inputs()
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'remappings': [f'@openzeppelin/={OZ}'],
            'outputSelection': {'*': {'': ['ast']}, COORDINATOR: {
                'SecurityPoolForkCoordinator': ['storageLayout'],
            }},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'],
        input=json.dumps(request), cwd=work, text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(output['sources'].keys() == sources.keys(), 'Unexpected compiler source inputs')
    for path, result in output['sources'].items():
        for directive in result['ast']['nodes']:
            if directive['nodeType'] == 'ImportDirective':
                require(directive['absolutePath'] in sources,
                        f'Compiler resolved an import outside the supplied sources: {path}')

    coordinator = next(node for node in output['sources'][COORDINATOR]['ast']['nodes']
                       if node.get('name') == 'SecurityPoolForkCoordinator')
    choose = next(node for node in coordinator['nodes'] if node.get('name') == 'choose')
    source = sources[COORDINATOR]['content'].encode()
    statements = []
    for statement in choose['body']['statements']:
        start, length, _ = map(int, statement['src'].split(':'))
        statements.append(' '.join(source[start:start + length].decode().split()).removesuffix(';'))
    require(choose['visibility'] == 'external'
            and [item['modifierName']['name'] for item in choose['modifiers']] == ['nonReentrant']
            and statements == [
                '_freeze(source)',
                "require(block.timestamp < zoltar.getForkChoiceDeadline(source), 'Fork choice window closed')",
                "require(!choices[source][msg.sender].recorded, 'Fork choice already recorded')",
                'uint248 child = _prepare(source, outcome)',
                'SecurityPoolCapitalLedger parentCapital = securityPool.capitalLedger(source)',
                '(SecurityPoolCapitalLedger.ChoicePosition memory position, uint256 target) = parentCapital.exportChoice(msg.sender)',
                'uint256 rep = position.rep',
                'uint256 commitment = position.commitment',
                "require(rep != 0, 'No pledged fork principal')",
                'Fork storage fork = forks[source]',
                'Branch storage branch = branches[child]',
                'uint256 previousCash = branch.parentCash',
                'branch.chosenBacking += rep',
                'branch.chosenCommitment += commitment',
                "require(fork.commitment != 0, 'Fork commitment missing')",
                'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment)',
                'fork.assignedCash += branch.parentCash - previousCash',
                'choices[source][msg.sender] = Choice(outcome, true)',
                'securityPool.capitalLedger(child).importChoice(msg.sender, position, target)',
                'emit BranchChosen(source, msg.sender, outcome, rep, commitment)',
            ], 'Unexpected coordinator choose body')

    layout = output['contracts'][COORDINATOR]['SecurityPoolForkCoordinator']['storageLayout']
    storage = {item['label']: item['type'] for item in layout['storage']}
    for name, struct, fields in (
        ('forks', 'Fork', ('cash', 'commitment', 'assignedCash', 'neutralCash')),
        ('branches', 'Branch', ('chosenBacking', 'chosenCommitment', 'parentCash')),
    ):
        mapping = layout['types'][storage[name]]
        value = layout['types'][mapping['value']]
        members = {member['label']: member for member in value['members']}
        require(mapping['encoding'] == 'mapping' and mapping['key'] == 't_uint248'
                and value['label'] == f'struct SecurityPoolForkCoordinator.{struct}'
                and all(members.get(field, {}).get('type') == 't_uint256' for field in fields),
                f'Unexpected {name} key or accounting fields')
    print(f'Checked {len(sources)} current Solidity inputs, coordinator choose body and storage layout')


def check_lean(lean, work):
    parent = HERE.parent.relative_to(REPO)
    for name in ('check.py', 'Inv12.lean', 'sources.sha256'):
        audited_input(parent / name)
    existing = runpy.run_path(str(HERE.parent / 'check.py'))
    existing['bind_claim']((REPO / 'docs/reference/invariants.html').read_text(encoding='utf-8'))
    (work / 'Inv12Source.lean').write_text(existing['projection'](), encoding='utf-8')
    shutil.copyfile(HERE.parent / 'Inv12.lean', work / 'Inv12.lean')
    shutil.copyfile(HERE / 'Choices.lean', work / 'Choices.lean')

    env = dict(os.environ, LEAN_PATH=str(work))
    env.pop('LEAN_SRC_PATH', None)
    prefix = subprocess.check_output([lean, '--print-prefix'], cwd=REPO, env=env, text=True)
    lean = str(Path(prefix.strip()) / 'bin' / 'lean')
    version = subprocess.check_output([lean, '--version'], cwd=work, env=env, text=True)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    command = [lean, '-DwarningAsError=true']
    for module in ('Inv12Source', 'Inv12'):
        proof = subprocess.run([*command, '-o', f'{module}.olean', f'{module}.lean'],
                               cwd=work, env=env, check=True, text=True, stdout=subprocess.PIPE)
        if module == 'Inv12':
            existing['audit_axioms'](proof.stdout)
    proof = subprocess.run([*command, 'Choices.lean'], cwd=work, env=env, text=True,
                           stdout=subprocess.PIPE)
    print(proof.stdout, end='')
    require(proof.returncode == 0, 'INV-12 keyed Lean check failed')
    pending = set(THEOREMS)
    for line in proof.stdout.splitlines():
        match = re.fullmatch(
            r"'Inv12\.Choices\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= FOUNDATIONS),
                f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc = Path(shutil.which(args.solc) or args.solc).absolute()
    lean = Path(shutil.which(args.lean) or args.lean).absolute()
    with TemporaryDirectory(prefix='inv12-choices-') as tmp:
        work = Path(tmp)
        verify_solidity(solc, work)
        check_lean(lean, work)
    print('INV-12 keyed trace and axiom checks passed')


if __name__ == '__main__':
    main()
