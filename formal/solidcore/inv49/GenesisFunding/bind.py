"""Check baseline bytes and bind the genesis-specific Solidity projection."""
from pathlib import Path
from contextlib import redirect_stdout
import runpy
import subprocess
import sys

repo, solc = Path(sys.argv[1]), sys.argv[2]
if len(sys.argv) not in (3, 5) or (len(sys.argv) == 5 and sys.argv[3] != '--current'):
    raise SystemExit('Usage: bind.py REPO SOLC [--current RESCUE_SOURCE]')
current = len(sys.argv) == 5
baseline = ('007d38df2d340043442fd757e9dc2a3a08d80bff' if current
            else '4fcfefef47760a989745423f0fa8c5d182ebbcfd')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=repo)


root = repo / 'solidity/contracts'
pinned = set(git('ls-tree', '-r', '--name-only', baseline, '--', 'solidity/contracts').decode().splitlines())
actual = {str(p.relative_to(repo)) for p in root.rglob('*.sol')}
if actual != {p for p in pinned if p.endswith('.sol')}:
    raise SystemExit('Solidity baseline path drift')
for name in sorted(actual if current else actual | {'docs/reference/invariants.html'}):
    if (repo / name).read_bytes() != git('show', f'{baseline}:{name}'):
        raise SystemExit(f'Genesis funding source drift: {name}')

# Use the published INV64 compiler setup, including vendor aliases.
binder = runpy.run_path(str(Path(__file__).resolve().parents[2] / 'inv64/CanonicalRescue/bind.py'))
if current:
    rescue = binder['inv64']
    rescue.BASELINE = baseline
    sources, ast = rescue.compile_sources(repo, solc)
    with Path(sys.argv[4]).open('w') as rescue_source, redirect_stdout(rescue_source):
        rescue.bind(sources, ast)
else:
    sources, ast = binder['compile_sources'](solc)
binder['check_dispatch'](sources, ast)

contracts = {
    node['name']: node
    for path in ('Zoltar', 'Constants', 'GenesisReputationToken', 'ERC20',
                 'statoblast/QuestionLedger',
                 'statoblast/SecurityPool', 'statoblast/SecurityPoolForkCoordinator',
                 'statoblast/SecurityPoolReporterLedger')
    for node in ast[f'contracts/{path}.sol']['ast']['nodes']
    if node['nodeType'] == 'ContractDefinition' and node['name'] == path.rsplit('/', 1)[-1]
}
files = {entry['id']: name for name, entry in ast.items()}


def fragment(node):
    start, size, file_id = map(int, node['src'].split(':'))
    return ' '.join(sources[files[file_id]].encode()[start:start + size].decode().split())


def member(contract, name, kind='FunctionDefinition'):
    node, = (n for n in contracts[contract]['nodes']
             if n['nodeType'] == kind and n['name'] == name)
    return node


def clauses(contract, name, *expected):
    body = fragment(member(contract, name)['body'])
    for clause in expected:
        _, found, body = body.partition(clause)
        if not found:
            raise SystemExit(f'{contract}.{name} missing ordered clause {clause}')


clauses('Zoltar', 'getUniverseTheoreticalSupplyAttoRep',
        'if (universeId == 0 && universes[0].forkTime == 0)',
        'genesisReputationToken.getTotalTheoreticalSupply()',
        'externalSupply <= Constants.MAX_ATTO_REP', 'externalSupply >= burnedGenesisAttoRep',
        'return externalSupply - burnedGenesisAttoRep;',
        'if (universeId == 0) return frozenGenesisTheoreticalSupply;')
clauses('Zoltar', 'forkUniverse', 'universe.forkTime == 0',
        'theoreticalSupplyAttoRep = getUniverseTheoreticalSupplyAttoRep(universeId);',
        'if (universeId == 0) frozenGenesisTheoreticalSupply = theoreticalSupplyAttoRep;',
        'universe.forkTime = block.timestamp;', 'universe.forkQuestionId = questionId;',
        '_forkThresholdAttoRep(theoreticalSupplyAttoRep);', 'forkThresholdAttoRep != 0',
        'forkThresholdAttoRep <= maximumThresholdAttoRep',
        '_burnRep(universe.reputationToken, msg.sender, forkThresholdAttoRep);',
        'theoreticalSupplyAttoRep -= forkThresholdAttoRep;',
        'forkThresholdAttoRep - forkThresholdAttoRep / forkBurnDivisor;',
        'childUniverseTheoreticalSupplySnapshotsAttoRep[universeId] = theoreticalSupplyAttoRep + migrationRepBalanceAttoRep;',
        'migrationRepBalances[msg.sender][universeId].migrationRepBalanceAttoRep = migrationRepBalanceAttoRep;')
clauses('Zoltar', '_burnRep', 'address(reputationToken) == address(genesisReputationToken)',
        '.safeTransferFrom(migrator, Constants.BURN_ADDRESS, amountAttoRep);',
        'if (universes[0].forkTime != 0) frozenGenesisTheoreticalSupply -= amountAttoRep;',
        'else burnedGenesisAttoRep += amountAttoRep;')
clauses('Zoltar', 'burnRep', 'amountAttoRep > 0',
        '_burnRep(universes[universeId].reputationToken, msg.sender, amountAttoRep);',
        'getUniverseTheoreticalSupplyAttoRep(universeId)')
clauses('Zoltar', 'addRepToMigrationBalance', 'universe.forkTime != 0',
        '_burnRep(universe.reputationToken, msg.sender, amountAttoRep);',
        'migration.migrationRepBalanceAttoRep += amountAttoRep;')
clauses('Zoltar', 'getMigrationRepBalanceAttoRep',
        'return migrationRepBalances[migrator][universeId].migrationRepBalanceAttoRep;')
clauses('Zoltar', 'getForkTime', 'return universes[universeId].forkTime;')

# The inherited admission binder checks the exact _sealFork body. Bind the
# sealed-book return separately and follow the activation path that invokes it.
reporters = 'SecurityPoolReporterLedger'
clauses(reporters, '_sealBook', 'if (book.isSealed) return;',
        '_freezeMatured(universeId, book, IReporterSecurityPoolClock(securityPool).forkSecurityPoolTime(universeId));',
        'book.isSealed = true;')
clauses(reporters, 'freezeFork', 'Book storage book = _book(universeId);', '_sealFork(universeId, book);')
clauses('QuestionLedger', 'activateForkMode', 'securityPoolAccounting.freezeForFork();')
clauses('SecurityPool', 'freezeForFork', 'IQuestionLedger pool = _pool(msg.sender);',
        'ISecurityPoolForkCoordinator(forkController).freeze(pool.universeId());')
coordinator = 'SecurityPoolForkCoordinator'
clauses(coordinator, 'freeze', '_freeze(universeId);')
clauses(coordinator, '_freeze', 'if (fork.frozen) return;', 'capital.freeze();',
        'securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime));',
        'capital.synchronizeDemand(fork.cash);', 'securityPool.reporters().freezeFork(universeId);')

# Both clock reads use the same conversion at the native fork block timestamp.
clauses(reporters, '_liveQuestion', 'zoltar.getForkTime(universeId) == 0',
        'uint48 timestamp = _securityPoolTime(universeId);', '_freezeMatured(universeId, book, timestamp);',
        'require(!finalClaim', 'finalAfter == 0 || finalAfter >= timestamp')
clauses(reporters, '_securityPoolTime',
        'return IReporterSecurityPoolClock(securityPool).securityPoolTime(universeId);')
for clock in ('securityPoolTime', 'forkSecurityPoolTime'):
    clauses('SecurityPool', clock, f'return ISecurityPoolForkCoordinator(forkController).{clock}(universeId);')
clauses(coordinator, 'securityPoolTime', 'uint256 wall = zoltar.getForkTime(universeId);',
        'return _securityPoolTimeAt(universeId, wall == 0 ? block.timestamp : Math.min(wall, block.timestamp));')
clauses(coordinator, 'forkSecurityPoolTime', 'uint256 forkTime = zoltar.getForkTime(universeId);',
        'require(forkTime != 0', 'return _securityPoolTimeAt(universeId, forkTime);')
clauses(reporters, '_freezeMatured', 'book.timestamp = timestamp;',
        'if (timestamp <= book.minimumFinalAfter) return;', 'tree.prefix(book.finalityRoot, timestamp - 1);',
        'amountAttoRep = prefix - book.finalizedRepPrefix;', 'book.finalizedRepPrefix = prefix;',
        'if (amountAttoRep == 0) return;', 'book.frozenRoot = frozenHistory.append(')
clauses(reporters, '_changeFinality', 'if (finalAfter == 0 || amountAttoRep == 0) return;',
        'book.finalityRoot = tree.add(book.finalityRoot, finalAfter,')
clauses('ERC20', 'approve', 'address owner = msg.sender;', '_approve(owner, spender, value);', 'return true;')
if 'approve' in {n.get('name') for n in contracts['GenesisReputationToken']['nodes']}:
    raise SystemExit('Genesis token overrides ERC20 approve')


def constant(name):
    literal = member('Constants', name, 'VariableDeclaration')['value']['value'].replace('_', '')
    mantissa, _, exponent = literal.partition('e')
    return int(mantissa) * 10 ** int(exponent or '0')


burn = int(
    member('Constants', 'BURN_ADDRESS', 'VariableDeclaration')['value']['value'], 16
)
print(f"""-- Generated from solc AST at {baseline}.
namespace Inv49.GenesisFunding.Source
def burnAddress : Nat := {burn}
def maxRep : Nat := {constant('MAX_ATTO_REP')}
def minBurnDivisor : Nat := {constant('MINIMUM_FORK_BURN_DIVISOR')}
end Inv49.GenesisFunding.Source""")
