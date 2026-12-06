"""Replay the scoped INV-11 journal key certificate and its published imports."""

import argparse
from contextlib import nullcontext
from hashlib import sha1
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
BASELINE = '23c2caa6923a45a9c0456e27c8398dc08e8349f0'

IMPORT_ROOTS = (
    'inv11/Inv11.lean', 'inv11/replay.py', 'inv11/GrossShare', 'inv11/ChildSlots',
    'inv12/Inv12.lean', 'inv12/check.py', 'inv12/sources.sha256',
    'inv12/Choices', 'inv12/RecoveryBoundary', 'inv12/FullAllocation', 'inv12/Journal',
    'inv22/Delivery', 'inv22/replay.py', 'inv22/Inv22.lean', 'inv22/IndexFees.lean',
    'inv61/Inv61.lean', 'inv61/ClaimOrder',
    'inv62/Inv62Words.lean', 'inv62/Inv62.lean', 'inv62/replay.py',
)

REPORTS = {
    'JournalKeys': {'check_separate', 'same_source_alias', 'prefix_covered', 'native_certificate', 'query_covered',
                    'gross_readback', 'coordinator_reuse', 'journal_valid', 'journal_funding'},
    'Installation': {'installation_provenance', 'prepare_provenance'},
    'Examples': {'native_two_source_check', 'native_two_source_separation', 'native_two_source_readback',
                 'same_source_alias_check', 'native_creation_and_reuse'},
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=REPO)


def authenticate_inputs():
    roots = ('solidity/contracts', 'docs/reference/invariants.html',
             *(f'formal/solidcore/{path}' for path in IMPORT_ROOTS))
    entries = git('ls-tree', '-r', '-z', BASELINE, '--', *roots).decode().split('\0')
    for entry in filter(None, entries):
        metadata, relative = entry.split('\t', 1)
        _, kind, oid = metadata.split()
        data = (REPO / relative).read_bytes()
        digest = sha1(f'blob {len(data)}\0'.encode() + data).hexdigest()
        require(kind == 'blob' and digest == oid, f'Input differs from {BASELINE}: {relative}')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *roots),
            'Unexpected input under a published import root')


def bind_installation_and_readback():
    contracts = REPO / 'solidity/contracts'
    anchors = (
        ('statoblast/SecurityPoolForkCoordinator.sol', 'struct Branch', ('uint256 parentCash;',)),
        ('statoblast/SecurityPoolForkCoordinator.sol', None, ('mapping(uint248 => Branch) public branches;',)),
        ('statoblast/SecurityPoolForkCoordinator.sol', 'function prepareBranch', ('return _prepare(parent, outcome);',)),
        ('statoblast/SecurityPoolForkCoordinator.sol', 'function startBranch', (
            '_freeze(parent); child = _prepare(parent, outcome); _start(child);',
        )),
        ('statoblast/SecurityPoolForkCoordinator.sol', 'function ensureReady', (
            'if (child != originUniverseId) { if (!branches[child].prepared) {',
            '(, , uint256 outcome, , uint248 parent) = zoltar.universes(child);',
            "require(address(zoltar.getRepToken(child)) != address(0), 'Native child not deployed');",
            "_freeze(parent); require(_prepare(parent, outcome) == child, 'Wrong native child');",
        )),
        ('statoblast/SecurityPool.sol', 'function _createCapital', (
            'capital = deployers.capital.create(capitalImplementation, universeId);',
            'capitalLedger[universeId] = capital;',
        )),
        ('statoblast/SecurityPoolModuleDeployers.sol', 'function create', (
            'function create(SecurityPoolCapitalLedger implementation, uint248 universeId)',
            "require(implementation.securityPool() == msg.sender, 'Only capital security pool');",
            'address rep = address(implementation.zoltar().getRepToken(universeId));',
            "require(rep != address(0), 'Capital REP unavailable');",
            'capital = SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(address(implementation), '
            'abi.encodePacked(universeId, rep)));',
        )),
        ('statoblast/SecurityPoolCapitalState.sol', 'function repToken', (
            '(, address token) = SecurityPoolBoundClones.universeBindings(); return IERC20(token);',
        )),
        ('statoblast/SecurityPool.sol', 'function prepareForkChild', (
            'external onlyForkController {',
            'uint248 child = zoltar.getChildUniverseId(parent, outcome);',
            'if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome);',
            '_createCapital(child).beginForkImport();',
        )),
        ('Zoltar.sol', 'function getRepToken', ('return universes[universeId].reputationToken;',)),
        ('Zoltar.sol', 'function deployChild', (
            'uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);',
            "require(address(universes[childUniverseId].reputationToken) == address(0),",
            'ReputationToken childReputationToken = new ReputationToken',
            'childReputationToken.initialize(childUniverseId, childUniverseTheoreticalSupplyAttoRep, repNumber);',
            'universes[childUniverseId] = Universe({forkTime: 0, forkQuestionId: universe.forkQuestionId, '
            'forkingOutcomeIndex: outcomeIndex, reputationToken: childReputationToken, parentUniverseId: universeId});',
            'emit DeployChild(msg.sender, universeId, outcomeIndex, childUniverseId, childReputationToken, '
            'childUniverseTheoreticalSupplyAttoRep);',
        )),
    )
    for file, declaration, clauses in anchors:
        source = (contracts / file).read_text(encoding='utf-8')
        if declaration:
            match = re.search(rf'^\t{declaration}\b.*?^\t}}', source, re.M | re.S)
            require(match is not None, f'Missing {declaration} in {file}')
            source = match.group()
        rest = ' '.join(source.split())
        for clause in clauses:
            _, found, rest = rest.partition(clause)
            require(found, f'Missing ordered clause in {file}: {clause}')


def audit(module, output):
    pending = set(REPORTS[module])
    namespace = 'Inv11.JournalKeys' + ('.Examples' if module == 'Examples' else '')
    for line in output.splitlines():
        report = re.fullmatch(
            rf"'{re.escape(namespace)}\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        require(report, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <=
                {'propext', 'Classical.choice', 'Quot.sound'}), f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def build_imports(solc, lean, solidcore, work):
    journal = runpy.run_path(str(FORMAL / 'inv12/Journal/replay.py'))
    journal['bind_keys']()
    inv11 = runpy.run_path(str(FORMAL / 'inv11/replay.py'))
    inv11['bind_claim']((REPO / inv11['CATALOGUE']).read_text(encoding='utf-8'))
    full = runpy.run_path(str(FORMAL / 'inv12/FullAllocation/replay.py'))
    full['verify_published']()
    full['bind_export_paths']()
    recovery = runpy.run_path(str(FORMAL / 'inv12/RecoveryBoundary/replay.py'))
    recovery['replay'](str(solc), str(lean), work)
    delivery = runpy.run_path(str(FORMAL / 'inv22/Delivery/replay.py'))
    delivery_work = work / 'delivery'
    delivery_work.mkdir()
    with patch.dict(delivery['main'].__globals__,
                    {'TemporaryDirectory': lambda **_: nullcontext(delivery_work)}), \
            patch.object(sys, 'argv', [sys.argv[0], '--lean', str(lean), '--solc', str(solc)]):
        delivery['main']()

    slots = runpy.run_path(str(FORMAL / 'inv11/ChildSlots/replay.py'))
    search = [work, delivery_work, solidcore / '.lake/build/lib/lean',
              *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    slots['verify_key_modules'](search)
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, search)))
    env.pop('LEAN_SRC_PATH', None)
    for path in ('inv12/FullAllocation/FullAllocation.lean', 'inv11/ChildSlots/ChildSlots.lean',
                 'inv12/Journal/Journal.lean'):
        source = FORMAL / path
        shutil.copyfile(source, work / source.name)
        output = compile_module(lean, env, work, source.stem)
        if source.stem == 'Journal':
            check = recovery['audit']
            with patch.dict(check.__globals__, {'THEOREMS': journal['REPORTS']['Journal'],
                                                'NAMESPACE': 'Inv12.Journal'}):
                check(output)
    return env


def compile_module(lean, env, work, name):
    return subprocess.check_output(
        [lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
        cwd=work, env=env, text=True, stderr=subprocess.STDOUT,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--solidcore', type=Path, required=True)
    args = parser.parse_args()
    lean, solc = (Path(shutil.which(exe) or exe).resolve() for exe in (args.lean, args.solc))
    authenticate_inputs()
    bind_installation_and_readback()
    require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True), 'Expected Lean 4.36.0')
    with TemporaryDirectory(prefix='inv11-journal-keys-') as tmp:
        work = Path(tmp)
        env = build_imports(solc, lean, args.solidcore.resolve(), work)
        for name in REPORTS:
            shutil.copyfile(HERE / f'{name}.lean', work / f'{name}.lean')
            output = compile_module(lean, env, work, name)
            audit(name, output)
            print(output, end='')
    print('INV-11 journal key certificate replay passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
