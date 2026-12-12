"""Bind the child-only observations and reuse Activation's verified footprints."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import runpy
import subprocess
import sys

repo = Path(sys.argv[1])
baseline = '690838129c'


def git(*args):
    return subprocess.check_output(['git', *args], cwd=repo)


paths = git('ls-tree', '-r', '-z', '--name-only', baseline, '--', 'solidity/contracts/')
pinned = {p.decode() for p in paths.split(b'\0') if p.endswith(b'.sol')}
actual = {p.relative_to(repo).as_posix() for p in (repo / 'solidity/contracts').rglob('*.sol')}
if actual != pinned:
    raise SystemExit('Child activation Solidity source paths drifted')
for name in sorted(pinned | {'docs/reference/invariants.html'}):
    if (repo / name).read_bytes() != git('show', f'{baseline}:{name}'):
        raise SystemExit(f'Child activation source drift: {name}')

with redirect_stdout(StringIO()) as activation_source:
    activation = runpy.run_path(str(Path(__file__).resolve().parent.parent / 'Activation/bind.py'))

clauses = activation['clauses']
reporter = 'SecurityPoolReporterLedger'
coordinator = 'SecurityPoolForkCoordinator'

clauses(reporter, '_liveQuestion', 'require(!book.isSealed && zoltar.getForkTime(universeId) == 0',
        '_securityPoolTime(universeId)', '_freezeMatured(universeId, book, timestamp)',
        '_question(universeId, questionId)', 'require(!finalClaim')
clauses(reporter, 'triggerFork', '_liveQuestion(universeId, questionId, 0)',
        'zoltar.getForkThresholdAttoRep(universeId)', 'zoltar.getRepToken(universeId)',
        'repToken.safeTransferFrom(payer, address(this), shortfall);',
        'uint256 haircut = threshold / zoltar.forkBurnDivisor();',
        'state.balanceAttoRep -= haircut;', 'state.winnerHaircutPaidByFork = true;',
        '_writeQuestion(book, questionId, state);', 'repToken.safeApprove(address(zoltar), threshold);',
        'zoltar.forkUniverse(universeId, questionId, threshold);', '_sealFork(universeId, book);')
clauses(reporter, '_writeQuestion', '++lastQuestionStateId', 'questions[id] = state;',
        'book.questionRoot = questionMap.set(book.questionRoot, questionId, id);')
clauses('Zoltar', 'getUniverseTheoreticalSupplyAttoRep', 'if (universeId == 0)',
        'ReputationToken token = universes[universeId].reputationToken;',
        'token.getTotalTheoreticalSupply()')
clauses('Zoltar', 'forkUniverse', "require(universe.forkTime == 0, 'Universe already forked');",
        'getUniverseTheoreticalSupplyAttoRep(universeId)', 'universe.forkTime = block.timestamp;',
        'universe.forkQuestionId = questionId;', '_forkThresholdAttoRep(theoreticalSupplyAttoRep)',
        'require(forkThresholdAttoRep <= maximumThresholdAttoRep',
        '_burnRep(universe.reputationToken, msg.sender, forkThresholdAttoRep);',
        'theoreticalSupplyAttoRep -= forkThresholdAttoRep;',
        'forkThresholdAttoRep - forkThresholdAttoRep / forkBurnDivisor',
        'childUniverseTheoreticalSupplySnapshotsAttoRep[universeId] = theoreticalSupplyAttoRep + migrationRepBalanceAttoRep;',
        'migrationRepBalances[msg.sender][universeId].migrationRepBalanceAttoRep = migrationRepBalanceAttoRep;')
clauses('Zoltar', '_burnRep', 'if (address(reputationToken) == address(genesisReputationToken))',
        'else { ReputationToken(address(reputationToken)).burn(migrator, amountAttoRep);')
clauses('Zoltar', 'addRepToMigrationBalance', 'require(universe.forkTime != 0',
        '_burnRep(universe.reputationToken, msg.sender, amountAttoRep);',
        'migration.migrationRepBalanceAttoRep += amountAttoRep;')
clauses('ReputationToken', 'burn', '_burn(account, valueAttoRep);',
        'totalTheoreticalSupplyAttoRep -= valueAttoRep;')
clauses('ERC20', '_burn', 'if (account == address(0))', '_update(account, address(0), value);')
clauses('ERC20', '_update', 'uint256 fromBalance = _balances[from];',
        'if (fromBalance < value)', '_balances[from] = fromBalance - value;',
        'if (to == address(0))', '_totalSupply -= value;')
clauses('Zoltar', 'deployChild',
        "require(address(universes[childUniverseId].reputationToken) == address(0)",
        'new ReputationToken', 'universes[childUniverseId] = Universe({forkTime: 0')
clauses(coordinator, '_freeze', 'if (fork.frozen) return;',
        'zoltar.getForkTime(universeId)', "require(forkTime != 0, 'Native fork missing');",
        'securityPool.reporters().freezeFork(universeId);', 'fork.frozen = true;')
clauses(reporter, '_securityPoolTime', 'IReporterSecurityPoolClock(securityPool).securityPoolTime(universeId)')
clauses(reporter, '_sealBook', 'if (book.isSealed) return;',
        'IReporterSecurityPoolClock(securityPool).forkSecurityPoolTime(universeId)', 'book.isSealed = true;')
for method in ('securityPoolTime', 'forkSecurityPoolTime'):
    clauses('SecurityPool', method, f'ISecurityPoolForkCoordinator(forkController).{method}(universeId)')
clauses(coordinator, 'securityPoolTime', 'zoltar.getForkTime(universeId)',
        '_securityPoolTimeAt(universeId, wall == 0 ? block.timestamp')
clauses(coordinator, 'forkSecurityPoolTime', 'zoltar.getForkTime(universeId)',
        'return _securityPoolTimeAt(universeId, forkTime);')

# The admission/activation bridge must leave the opening freeze flag alone.
# Activation closes both return footprints and binds the fresh branch order.
footprint = activation['footprint']
for owner, method, cut in (
    ('SecurityPool', 'forkWithReporterQuestion', ((reporter, 'triggerFork'),)),
    ('QuestionForker', 'forkZoltarWithOwnEscalationGame',
     (('SecurityPool', 'forkWithReporterQuestion'), ('QuestionLedger', 'activateForkMode'))),
):
    if coordinator in footprint(owner, method, cut):
        raise SystemExit(f'Coordinator writes in {owner}.{method}')

print(activation_source.getvalue(), end='')
print('namespace Inv49.ChildActivation.Source')
print('def tokenOwner : String := "ReputationToken"')
print('end Inv49.ChildActivation.Source')
