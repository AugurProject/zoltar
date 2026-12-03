"""Check the writer inventory and emit the journal's source entry types."""

from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import runpy
import subprocess
import sys

repo = Path(sys.argv[1])
baseline = '2ab8fc01d4e8b692bebe31b62ca5f281ea5a984c'


def expect(actual, expected, label):
    if actual != expected:
        raise SystemExit(f'{label}: got {actual!r}, expected {expected!r}')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=repo)


paths = git('ls-tree', '-r', '-z', '--name-only', baseline, '--', 'solidity/contracts/')
pinned = {p.decode() for p in paths.split(b'\0') if p.endswith(b'.sol')}
expect({p.relative_to(repo).as_posix() for p in (repo / 'solidity/contracts').rglob('*.sol')},
       pinned, 'Solidity source paths')
for name in sorted(pinned):
    expect((repo / name).read_bytes() == git('show', f'{baseline}:{name}'), True, name)

with redirect_stdout(StringIO()) as older_source:
    child = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'ChildActivation/bind.py'))

activation = child['activation']
walk, fragment, clauses, contracts = (
    activation[k] for k in ('walk', 'fragment', 'clauses', 'contracts')
)
coordinator = 'SecurityPoolForkCoordinator'
protocol = 'Zoltar'


def function_name(fn):
    return 'constructor' if fn.get('kind') == 'constructor' else fn['name']


def functions(owner):
    contract = contracts[owner]
    expect(contract['linearizedBaseContracts'], [contract['id']], owner + ' bases')
    expect(any(n.get('nodeType') == 'InlineAssembly' or n.get('memberName') in
               ('delegatecall', 'callcode', 'slot') for n in walk(contract)), False, owner + ' raw storage')
    return [n for n in contract['nodes'] if n['nodeType'] in ('FunctionDefinition', 'ModifierDefinition')]


def inventory(owner, root_name, record, field, expected_writes, expected_aliases, expected_calls):
    contract = contracts[owner]
    root, = (n for n in contract['nodes'] if n.get('name') == root_name)
    expect(root.get('value'), None, root_name + ' initializer')
    record_decl, = (n for n in contract['nodes'] if n.get('name') == record)
    member, = (n for n in record_decl['members'] if n['name'] == field)
    types = {'frozen': 'bool', 'forkTime': 'uint256', 'reputationToken': 'contract ReputationToken'}
    expect(member['typeDescriptions']['typeString'], types[field], field + ' type')
    fns = functions(owner)
    aliases = {
        n['id']: (function_name(fn), n['name'])
        for fn in fns for n in walk(fn)
        if n.get('nodeType') == 'VariableDeclaration' and n.get('storageLocation') == 'storage'
        and n['typeDescriptions']['typeString'].endswith(f'.{record}')
    }
    expect(sorted(aliases.values()), sorted(expected_aliases), root_name + ' storage aliases')
    tracked = {root['id'], *aliases}

    def relevant(n):
        kind = n.get('nodeType')
        if kind == 'TupleExpression':
            return any(relevant(c) for c in n['components'] if c is not None)
        if kind == 'MemberAccess':
            return n.get('referencedDeclaration') in {member['id']}  # exact struct field
        if kind == 'IndexAccess':
            return relevant(n['baseExpression'])
        return kind == 'Identifier' and n.get('referencedDeclaration') in tracked

    writes = []
    calls = []
    for fn in fns:
        name = function_name(fn)
        for n in walk(fn):
            kind = n.get('nodeType')
            if kind == 'Assignment' and relevant(n['leftHandSide']):
                writes.append((name, fragment(n)))
            if kind == 'UnaryOperation' and n['operator'] in ('delete', '++', '--') and relevant(n['subExpression']):
                writes.append((name, fragment(n)))
            if kind == 'FunctionCall' and any(relevant(arg) for arg in n['arguments']):
                # Scalar pass-by-value reads cannot write either tracked slot.
                if any(relevant(arg) and ' storage' in arg['typeDescriptions']['typeString']
                       for arg in n['arguments']):
                    calls.append((name, fragment(n)))
    expect(writes, expected_writes, root_name + ' writes')
    expect(calls, expected_calls, root_name + ' storage arguments')


inventory(coordinator, 'forks', 'Fork', 'frozen',
          [('_freeze', 'fork.frozen = true')],
          [(fn, 'fork') for fn in ('_freeze', 'choose', '_start', '_prepareSourceMigration',
                                    '_createBranchRepairAuctionIfNeeded', '_recoveryQuestion', '_recordRecovery')],
          [('prepareSourceMigration', '_prepareSourceMigration(source, forks[source])'),
           ('_start', '_prepareSourceMigration(branch.parent, fork)'),
           ('_start', '_createBranchRepairAuctionIfNeeded(child, branch, fork, token, inventoryAttoRep)')])
genesis = 'universes[0] = Universe({forkTime: 0, forkQuestionId: 0, forkingOutcomeIndex: 0, reputationToken: ReputationToken(address(_genesisReputationToken)), parentUniverseId: 0})'
install = 'universes[childUniverseId] = Universe({forkTime: 0, forkQuestionId: universe.forkQuestionId, forkingOutcomeIndex: outcomeIndex, reputationToken: childReputationToken, parentUniverseId: universeId})'
aliases = [(fn, 'universe') for fn in ('forkUniverse', 'deployChild', 'addRepToMigrationBalance')]
inventory(protocol, 'universes', 'Universe', 'forkTime',
          [('constructor', genesis), ('forkUniverse', 'universe.forkTime = block.timestamp'),
           ('deployChild', install)], aliases, [])
inventory(protocol, 'universes', 'Universe', 'reputationToken',
          [('constructor', genesis), ('deployChild', install)], aliases, [])

freeze_entries = [
    ('freeze', '_freeze(universeId)'),
    ('choose', '_freeze(source)'),
    ('prepareBranch', '_freeze(parent)'),
    ('prepareSourceMigration', '_freeze(source)'),
    ('startBranch', '_freeze(parent)'),
    ('ensureReady', '_freeze(parent)'),
    ('recoverUnchosenCash', '_freeze(source)'),
]
freeze_id = activation['member'](coordinator, '_freeze')['id']
expect([(function_name(fn), fragment(n)) for fn in functions(coordinator) for n in walk(fn)
        if n.get('nodeType') == 'FunctionCall' and n['expression'].get('referencedDeclaration') == freeze_id],
       freeze_entries, '_freeze call sites')
# Bind the freeze guard and write to the same universe record, and the
# opening registry observation to the address stored at the admission key.
clauses(coordinator, '_freeze', 'Fork storage fork = forks[universeId];',
        'if (fork.frozen) return;', 'uint256 forkTime = zoltar.getForkTime(universeId);',
        "require(forkTime != 0, 'Native fork missing');", 'fork.frozen = true;')
clauses(protocol, 'getForkTime', 'return universes[universeId].forkTime;')
clauses(protocol, 'getRepToken', 'return universes[universeId].reputationToken;')
clauses('SecurityPoolReporterLedger', '_liveQuestion', 'zoltar.getForkTime(universeId) == 0')
clauses('SecurityPoolReporterLedger', 'triggerFork',
        '_liveQuestion(universeId, questionId, 0)', 'zoltar.getRepToken(universeId)')
clauses(coordinator, '', 'securityPool = ISecurityPoolForkRoot(authority);', 'zoltar = protocol;',
        'clocks[origin].registered = true;')
clauses(protocol, 'forkUniverse',
        'Universe storage universe = universes[universeId];',
        "require(universe.forkTime == 0, 'Universe already forked');",
        'block.timestamp >= getEarliestForkTime(universeId)',
        'getUniverseTheoreticalSupplyAttoRep(universeId);',
        'universe.forkTime = block.timestamp;', '_burnRep(universe.reputationToken')
clauses(protocol, 'getEarliestForkTime', 'if (universeId == 0) return 0;',
        'require(address(universes[universeId].reputationToken) != address(0)')
clauses(protocol, 'deployChild', 'Universe storage universe = universes[universeId];',
        'require(universe.forkTime != 0',
        'uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);',
        'require(address(universes[childUniverseId].reputationToken) == address(0)',
        'new ReputationToken{salt: bytes32(uint256(childUniverseId))}(address(this));',
        'childReputationToken.initialize(childUniverseId, childUniverseTheoreticalSupplyAttoRep, repNumber);',
        install)
# Inspect the calls before each native store. The guard cannot become stale
# before the store through a mutable external call. The CREATE2 and initialize
# exceptions in deployChild use canonical token code with no outgoing callbacks.
def calls(owner, method, before=None):
    fn = activation['member'](owner, method)
    nodes = list(walk(fn['body']))
    def offset(node):
        return int(node['src'].split(':', 1)[0])

    stop = next((offset(n) for n in nodes if n.get('nodeType') == 'Assignment'
                 and fragment(n).startswith(before)), None) if before else None
    if before and stop is None:
        raise SystemExit(f'Missing store in {owner}.{method}: {before}')
    return [fragment(n['expression']) for n in nodes
            if n.get('nodeType') == 'FunctionCall' and n['kind'] == 'functionCall'
            and n['expression'].get('name') != 'require'
            and (stop is None or offset(n) < stop)
            and activation['members'].get(n['expression'].get('referencedDeclaration'),
                                          ('', {}, ''))[1].get('nodeType') != 'EventDefinition']


expect(calls(protocol, 'forkUniverse', 'universe.forkTime ='),
       ['getEarliestForkTime', 'zoltarQuestionData.questionCreatedTimestamp',
        'zoltarQuestionData.getQuestionEndDate', 'getUniverseTheoreticalSupplyAttoRep'],
       'calls before fork timestamp store')
expect(calls(protocol, 'deployChild', 'universes[childUniverseId] ='),
       ['zoltarQuestionData.isMalformedAnswerOption', 'getChildUniverseId',
        'new ReputationToken{salt: bytes32(uint256(childUniverseId))}', 'childReputationToken.initialize'],
       'calls before child record store')
for owner, method in ((protocol, 'getEarliestForkTime'), (protocol, 'getUniverseTheoreticalSupplyAttoRep'),
                      ('ZoltarQuestionData', 'questionCreatedTimestamp'),
                      ('ZoltarQuestionData', 'getQuestionEndDate'),
                      ('ZoltarQuestionData', 'isMalformedAnswerOption')):
    declaration, = (n for n in contracts[owner]['nodes'] if n.get('name') == method)
    readonly = declaration.get('stateMutability') in ('view', 'pure')
    getter = declaration['nodeType'] == 'VariableDeclaration' and declaration['visibility'] == 'public'
    if not (readonly or getter):
        raise SystemExit(f'Expected a read-only call to {owner}.{method}')
expect(calls('ReputationToken', ''), [], 'child constructor calls')
expect(calls('ERC20', ''), [], 'child base constructor calls')
expect(calls('ReputationToken', 'initialize'),
       ['DecimalStrings.toString', 'string.concat', 'string.concat'], 'child initializer calls')
expect(calls('DecimalStrings', 'toString'), ['new bytes'], 'decimal conversion calls')
clauses(protocol, 'getChildUniverseId', 'return UniverseIds.child(universeId, outcomeIndex);')
clauses('UniverseIds', 'child', 'uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex))))')
clauses(protocol, 'splitMigrationRep',
        'uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);',
        'if (address(universes[childUniverseId].reputationToken) == address(0x0)) deployChild(universeId, outcomeIndex);',
        'universes[childUniverseId].reputationToken.mint(msg.sender, amountAttoRep);')
clauses(protocol, 'prepareAndSplitMigrationRep', 'splitMigrationRep(universeId, amountAttoRep, outcomeIndexes);')
clauses('SecurityPool', 'prepareForkChild',
        'uint248 child = zoltar.getChildUniverseId(parent, outcome);',
        'if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome);')
clauses('SecurityPool', 'prepareNext', 'if (setupStage == SETUP_COMPLETE) return;',
        'reporters = deployers.reporters.create(address(this), zoltar, originUniverseId);',
        'forkController = deployers.forks.create(address(this), zoltar);')
deployer = 'SecurityPoolForkCoordinatorDeployer'
constructor = activation['member'](deployer, '')
expect([fragment(n) for n in constructor['modifiers']],
       ['CreationCodeDeployer(type(SecurityPoolForkCoordinator).creationCode)'], deployer + ' init code')
clauses('CreationCodeDeployer', '_deploy', 'return CreationCodeStorage.deploy(_initCode(arguments));')
clauses('CreationCodeDeployer', '_initCode', 'abi.encodePacked(CreationCodeStorage.load(firstCode, secondCode), arguments)')
clauses(deployer, 'create', 'return _deploy(abi.encode(authority, zoltar));')
for owner, field in ((coordinator, 'zoltar'), (coordinator, 'securityPool'), ('SecurityPool', 'zoltar')):
    declaration, = (n for n in contracts[owner]['nodes'] if n.get('name') == field)
    expect(declaration.get('mutability'), 'immutable', f'{owner}.{field}')

print('import FactoryCatalogue\n')
print('namespace Inv49.OpeningState.Source')
for enum, entries in (
    ('FreezeEntry', [name for name, _ in freeze_entries]),
    ('DeployEntry', ['direct', 'split', 'prepareAndSplit', 'poolPreparation']),
    ('ReuseEntry', ['split', 'prepareAndSplit', 'poolPreparation']),
):
    print(f'inductive {enum} where')
    for entry in entries:
        print(f'  | {entry}')
print("""
def DeployEntry.fundingSite : DeployEntry → Inv39.FactoryHistory.DeploySite
  | .direct | .poolPreparation => .standalone
  | .split | .prepareAndSplit => .splitIteration
""")
print('end Inv49.OpeningState.Source')
Path(sys.argv[3]).write_text(older_source.getvalue())
