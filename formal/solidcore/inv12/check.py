"""Check the current INV-12 source binding and Lean proof."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
SOLIDITY = REPO / 'solidity/contracts/statoblast'
CLAIM = (
    'If all source commitment chooses among <code>b&gt;0</code> nonempty branches, '
    'unassigned cash from rounding is between zero and <code>b−1</code> raw units. '
    'If any commitment remains unchosen, this bound no longer applies to the entire neutral cash balance.'
)
THEOREMS = {
    'choice_preserves_assigned', 'assigned_from_choices', 'neutral_decomposition',
    'fully_chosen_floor_dust', 'fully_chosen_trace_floor_dust', 'partial_exceeds_dust',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def bind_claim(html):
    entries = re.findall(r'<details\b[^>]*\sid=["\']inv-12["\'][^>]*>(.*?)</details\s*>', html, re.S)
    claims = [
        claim for entry in entries
        for claim in re.findall(r'<div class="invariant-property">(.*?)</div\s*>', entry, re.S)
    ]
    require(len(entries) == 1 and [' '.join(claim.split()) for claim in claims] == [CLAIM],
            'Expected the audited INV-12 Required property')


def projection():
    for line in (HERE / 'sources.sha256').read_text(encoding='utf-8').splitlines():
        expected, path = line.split('  ', 1)
        require(sha256((SOLIDITY / path).read_bytes()).hexdigest() == expected,
                f'Solidity source drift: {path}')

    coordinator = (SOLIDITY / 'SecurityPoolForkCoordinator.sol').read_text(encoding='utf-8')
    # Audited Solidity statements and their natural-number interpretations on successful paths.
    formulas = (
        ('branch.chosenCommitment += commitment;',
         'def addChoice (prior exported : Nat) : Nat := prior + exported'),
        ('branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);',
         'def grossCash (cash chosen commitment : Nat) : Nat := cash * chosen / commitment'),
        ('fork.assignedCash += branch.parentCash - previousCash;',
         'def assignDelta (assigned previous current : Nat) : Nat := assigned + (current - previous)'),
        ('fork.neutralCash = fork.cash - fork.assignedCash;',
         'def neutralCash (cash assigned : Nat) : Nat := cash - assigned'),
    )
    for statement, _ in formulas:
        require(coordinator.count(statement) == 1, f'Expected one source statement: {statement}')
    return '\n'.join(['namespace Inv12', *(definition for _, definition in formulas), 'end Inv12', ''])


def audit_axioms(output):
    pending = set(THEOREMS)
    for line in output.splitlines():
        match = re.fullmatch(r"'Inv12\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    lean = str(Path(shutil.which(args.lean) or args.lean).absolute())
    prefix = subprocess.check_output([lean, '--print-prefix'], cwd=REPO, text=True).strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    bind_claim((REPO / 'docs/reference/invariants.html').read_text(encoding='utf-8'))
    with TemporaryDirectory(prefix='inv12-') as tmp:
        work = Path(tmp)
        (work / 'Inv12Source.lean').write_text(projection(), encoding='utf-8')
        shutil.copyfile(HERE / 'Inv12.lean', work / 'Inv12.lean')
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        require(subprocess.check_output([lean, '--version'], cwd=work, env=env, text=True)
                .startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
        command = [lean, '-DwarningAsError=true']
        subprocess.run([*command, '-o', 'Inv12Source.olean', 'Inv12Source.lean'], cwd=work, env=env, check=True)
        proof = subprocess.run([*command, 'Inv12.lean'], cwd=work, env=env, text=True, stdout=subprocess.PIPE)
        print(proof.stdout, end='')
        require(proof.returncode == 0, 'INV-12 Lean check failed')
        audit_axioms(proof.stdout)
    print('INV-12 source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
