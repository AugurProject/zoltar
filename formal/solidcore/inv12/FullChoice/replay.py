"""Replay the source census, added writer bindings and FullChoice kernel checks."""

import argparse
import os
from pathlib import Path
import re
import runpy
import shutil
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
REPO = HERE.parents[3]
PIN = '6ec1efa9678d4f961e5630d629e8aafde644f69f'
OBSERVATION_PIN = '4d1c70a49e0753255fa42c04c5fec2d5414572a4'
PUBLISHED = HERE.parents[1] / 'inv11/CashAllocation'

STANDARD = {'propext', 'Classical.choice', 'Quot.sound'}
AXIOMS = {
    'project': set(),
    'groupedDeltas': STANDARD,
    'fromDeploymentDeltas': STANDARD,
    'fullChoiceBound': STANDARD,
    'firstFundBound': STANDARD,
    'fundedPersists': {'propext'},
}


def pinned(path):
    return subprocess.check_output(['git', 'show', f'{PIN}:{path.relative_to(REPO)}'], cwd=REPO)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_catalogue():
    catalogue = pinned(REPO / 'docs/reference/invariants.html').decode()
    property_text = re.search(r'id="inv-12".*?<div class="invariant-property">(.*?)</div>',
                              catalogue, re.S).group(1)
    expected = ('If all source commitment chooses among <code>b&gt;0</code> nonempty branches, '
                'unassigned cash from rounding is between zero and <code>b−1</code> raw units. '
                'If any commitment remains unchosen, this bound no longer applies to the entire '
                'neutral cash balance.')
    require(' '.join(property_text.split()) == expected, 'INV-12 catalogue property drift')


def verify_observation_inputs():
    # Use the published observation and check the same input paths as its replay.
    paths = ['solidity', 'shared', 'tooling', 'ui/coreShared', 'ui/zoltarShared',
             'ui/statoblastShared', 'package.json', 'bun.lock', 'bunfig.toml', 'tsconfig.json',
             'bun-test-setup.ts', 'docs/reference/invariants.html',
             'formal/solidcore/inv12/CommittedAllocation']
    subprocess.run(['git', 'diff', '--exit-code', OBSERVATION_PIN, PIN, '--', *paths],
                   cwd=REPO, check=True)
    evidence = HERE.parent / 'PartialChoiceExecution'
    for name in ['README.md', 'execution.test.ts', 'PartialChoiceExecution.lean', 'replay.py']:
        path = evidence / name
        require(PR3.matches(path, pinned(path), path.read_bytes(), REPO), f'Published observation input drift: {path}')
    print('Published partial-choice evidence and deployment inputs pinned')


def verify_added_writers(driver, sources, ast):
    files = {info['id']: name for name, info in ast.items()}
    path = driver['POOL'] + 'SecurityPoolForkCoordinator.sol'
    coordinator, = [node for node in ast[path]['ast']['nodes']
                    if node.get('name') == 'SecurityPoolForkCoordinator']
    nodes = coordinator['nodes']
    fork, = [node for node in nodes if node.get('name') == 'Fork']
    names = {'assignedCash', 'neutralCash', 'recoveryFunded'}
    fields = {node['id'] for node in fork['members'] if node['name'] in names}
    require(len(fields) == len(names), 'Missing fork fields')
    for member in fork['members']:
        if member['id'] in fields:
            require(member['typeDescriptions']['typeString'] ==
                    ('bool' if member['name'] == 'recoveryFunded' else 'uint256'),
                    'Unexpected fork field type')

    # The inherited census includes assignments through the forks declaration
    # itself, covering replacements of complete rows in addition to member writes.
    functions = {node['name'] or node['kind']: node for node in nodes
                 if node['nodeType'] == 'FunctionDefinition'}
    sites = {}
    for name, node in functions.items():
        writes = [driver['source_span'](sources, files, effect)
                  for effect in driver['writes'](node, fields)]
        if writes:
            sites[name] = writes
    require(sites == {
        'choose': ['fork.assignedCash += branch.parentCash - previousCash'],
        '_recoveryQuestion': ['fork.recoveryFunded = true',
                              'fork.neutralCash = fork.cash - fork.assignedCash'],
    }, f'Assigned or funded writer census drift: {sites}')

    def ordered(name, *clauses):
        body = ' '.join(driver['source_span'](sources, files, functions[name]['body']).split())
        for clause in clauses:
            _, found, body = body.partition(clause)
            require(found, f'Missing or out-of-order operand in {name}: {clause}')

    ordered('choose', 'Fork storage fork = forks[source];', 'Branch storage branch = branches[child];',
            'uint256 previousCash = branch.parentCash;', 'branch.chosenCommitment += commitment;',
            'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);',
            sites['choose'][0] + ';', 'choices[source][msg.sender] = Choice(outcome, true);',
            'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);')
    ordered('recoverUnchosenCash', '_freeze(source);',
            'require(block.timestamp >= zoltar.getForkChoiceDeadline(source),',
            '_recoveryQuestion(source, questionId);', '.consumeSecurityPoolRecoveryCompleteSets(',
            'cash = _recordRecovery(source, questionId, question, shares);', 'Collateral.send(',
            'emit NeutralCashRecovered(')
    ordered('_recoveryQuestion', 'Fork storage fork = forks[source];',
            'if (!fork.recoveryFunded) { fork.recoveryFunded = true;',
            'fork.neutralCash = fork.cash - fork.assignedCash;',
            'if (fork.neutralCash != 0) settlement.withdrawForkRecoveryCash(source, fork.neutralCash); }',
            'require(ledger.hasLiveForkRecoveryRight(bookId, questionId, 0),')
    recovery = functions['_recoveryQuestion']
    callers = [name for name, node in functions.items()
               for call in driver['walk'](node['body'])
               if call['nodeType'] == 'FunctionCall' and
               call['expression'].get('referencedDeclaration') == recovery['id']]
    lock, = [node for node in nodes if node.get('name') == 'nonReentrant']
    require(recovery['visibility'] == 'private' and callers == ['recoverUnchosenCash'],
            'Unexpected funding entry')
    for entry in ['choose', 'recoverUnchosenCash']:
        require([m['modifierName']['referencedDeclaration'] for m in functions[entry]['modifiers']]
                == [lock['id']], f'Unexpected modifiers on {entry}')
    for name, writes in sites.items():
        for write in writes:
            print(f'{name}: {write}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    lean, solc = (str(Path(shutil.which(binary) or binary).absolute())
                  for binary in (args.lean, args.solc))
    for name in ['replay.py', 'CashAllocation.lean', 'writers.txt', 'theorems.axioms']:
        path = PUBLISHED / name
        require(PR3.matches(path, pinned(path), path.read_bytes(), REPO), f'Published input drift: {path}')
    verify_catalogue()
    verify_observation_inputs()
    subprocess.run(['python3', '-IB', str(PUBLISHED / 'replay.py'), '--lean', lean, '--solc', solc],
                   cwd=REPO, check=True)

    driver = runpy.run_path(str(PUBLISHED / 'replay.py'))
    with patch.dict(driver['compile_sources'].__globals__, REVISION=PIN):
        sources, ast = driver['compile_sources'](solc)
        require(driver['census'](sources, ast) == (PUBLISHED / 'writers.txt').read_text(),
                'INV-11 census differs at the INV-12 pin')
        driver['check_operands'](sources, ast)
        driver['check_published_slices']()
    verify_added_writers(driver, sources, ast)

    with TemporaryDirectory(prefix='inv12-full-choice-') as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        (work / 'CashAllocation.lean').write_bytes(
            PR3.build_bytes(PUBLISHED / 'CashAllocation.lean', pinned(PUBLISHED / 'CashAllocation.lean'), REPO))
        shutil.copyfile(HERE / 'FullChoice.lean', work / 'FullChoice.lean')
        cmd = [lean, '-DwarningAsError=true']
        subprocess.run(cmd + ['-o', 'CashAllocation.olean', 'CashAllocation.lean'],
                       cwd=work, env=env, check=True, stdout=subprocess.DEVNULL)
        output = subprocess.check_output(cmd + ['FullChoice.lean'], cwd=work, env=env, text=True)
    pattern = (r"'Inv12\.FullChoice\.(\w+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    require(len(matches) == len(AXIOMS) and found == AXIOMS and not re.sub(pattern, '', output).strip(),
            f'Unexpected FullChoice axiom reports:\n{output}')
    print(output, end='')
    print('INV-12 FullChoice scoped replay passed')


if __name__ == '__main__':
    main()
