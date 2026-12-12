"""Bind the activation call order and conservatively close its mutating call graph."""
from pathlib import Path
import json
import runpy
import subprocess
import sys

repo, solc = Path(sys.argv[1]), sys.argv[2]
base = Path(__file__).resolve().parents[2]
baseline = '0d3cbe291c'


def git(*args):
    return subprocess.check_output(['git', *args], cwd=repo)


for name in git('ls-tree', '-r', '--name-only', baseline, '--',
                'solidity/contracts', 'docs/reference/invariants.html').decode().splitlines():
    if (repo / name).read_bytes() != git('show', f'{baseline}:{name}'):
        raise SystemExit(f'Activation source drift: {name}')

binder = runpy.run_path(str(base / 'inv64/CanonicalRescue/bind.py'))
sources, ast = binder['compile_sources'](solc)
files = {entry['id']: name for name, entry in ast.items()}
contracts = {
    node['name']: node
    for path, entry in ast.items()
    if path.startswith('contracts/') and '/openOracle/' not in path
    for node in entry['ast']['nodes']
    if node['nodeType'] == 'ContractDefinition'
}
members = {
    node['id']: (contract['name'], node, contract['contractKind'])
    for entry in ast.values() for contract in entry['ast']['nodes']
    if contract['nodeType'] == 'ContractDefinition'
    for node in contract['nodes'] if 'id' in node
}


def fragment(node):
    start, size, file_id = map(int, node['src'].split(':'))
    return ' '.join(sources[files[file_id]].encode()[start:start + size].decode().split())


def member(contract, name):
    node, = (n for n in contracts[contract]['nodes']
             if n['nodeType'] == 'FunctionDefinition' and n['name'] == name)
    return node


def clauses(contract, method, *expected):
    body = fragment(member(contract, method)['body'])
    for clause in expected:
        _, found, body = body.partition(clause)
        if not found:
            raise SystemExit(f'{contract}.{method} missing ordered clause {clause}')


pool = 'SecurityPool'
controller = 'SecurityPoolForkCoordinator'
reporter = 'SecurityPoolReporterLedger'
capital = 'SecurityPoolCapitalLedger'
streams = 'SecurityPoolCapitalFeeStreams'
services = 'SecurityPoolServices'
settlement = 'SecurityPoolSettlement'
book = 'SecurityPoolSettlementBook'
question = 'QuestionLedger'

clauses('QuestionForker', 'forkZoltarWithOwnEscalationGame',
        'questionLedger.securityPoolFactory().securityPoolOf(questionLedger)',
        '_inheritedFixedOutcome(securityPool, questionLedger);', "require(!isFixed, 'Forked');",
        'securityPool.forkWithReporterQuestion(questionLedger, msg.sender);',
        'questionLedger.activateForkMode();')
clauses('SecurityPoolFactory', 'securityPoolOf', 'return questionLedgerMetadata[questionLedger].securityPool;')
clauses(pool, '_pool', 'require(registeredLedgers[caller]', 'return IQuestionLedger(payable(caller));')
clauses(pool, 'forkWithReporterQuestion', '_pool(address(pool));',
        'msg.sender == pool.questionForker()', 'pool.escalationGame().canTriggerOwnFork()',
        'uint248 universeId = pool.universeId();',
        'reporters.triggerFork(universeId, pool.questionId(), payer);')
for field in ('questionId', 'universeId'):
    declaration, = (node for node in contracts[question]['nodes']
                    if node['nodeType'] == 'VariableDeclaration' and node['name'] == field)
    if declaration['mutability'] != 'immutable':
        raise SystemExit(f'QuestionLedger.{field} lost its immutable identity')
clauses(question, 'activateForkMode', 'securityPoolAccounting.freezeForFork();',
        'if (systemState == SystemState.PoolForked) return;',
        'systemState = SystemState.PoolForked;', 'emit SystemStateSet(systemState);')
clauses(pool, 'freezeForFork', 'IQuestionLedger pool = _pool(msg.sender);',
        'ISecurityPoolForkCoordinator(forkController).freeze(pool.universeId());')
clauses(controller, 'freeze', '_freeze(universeId);')
clauses(controller, '_freeze', 'Fork storage fork = forks[universeId];',
        'if (fork.frozen) return;', 'uint256 forkTime = zoltar.getForkTime(universeId);',
        'require(forkTime != 0', 'require(clocks[universeId].ready',
        'SecurityPoolCapitalLedger capital = securityPool.capitalLedger(universeId);',
        'capital.freeze();',
        '(fork.cash, fork.units) = securityPool.settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime));',
        'capital.synchronizeDemand(fork.cash);', 'securityPool.reporters().freezeFork(universeId);',
        'fork.backing = capital.frozenBackingAttoRep();',
        'fork.commitment = capital.frozenCommitmentAttoEth();', 'fork.frozen = true;')
clauses(reporter, 'question', 'return _question(universeId, questionId);')
clauses(reporter, '_question', 'questionMap.get(books[universeId].questionRoot, questionId)',
        'frozenHistory.ceiling(books[universeId].frozenRoot, state.finalAfter)',
        'if (finalClaim && finalizingUniversePlusOne - 1 != universeId) state.balanceAttoRep = 0;')
clauses(reporter, '_book', 'book = books[universeId];', 'require(book.exists')
clauses(controller, '_securityPoolTimeAt', 'UniverseClock memory clock = clocks[universeId];',
        'clock.securityPoolTimeAnchor', '(clock.ready || universeId == originUniverseId) && wall > clock.wallAnchor',
        '? wall - clock.wallAnchor', 'return uint48(securityPoolTimestamp);')

# Interface dispatch requires installed canonical implementations. Static calls
# cannot write even if their targets differ. Library calls, including on storage
# references, retain the calling contract's storage domain.
dispatch = {
    ('ISecurityPoolNative', 'forkWithReporterQuestion'): pool,
    ('IQuestionLedger', 'activateForkMode'): question,
    ('ISecurityPoolAccounting', 'freezeForFork'): pool,
    ('ISecurityPoolForkCoordinator', 'freeze'): controller,
    ('ICapitalServiceAccounting', 'checkpointCapitalFees'): services,
    ('ICapitalFeeStreams', 'checkpoint'): streams,
}


def walk(node):
    if isinstance(node, dict):
        yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def footprint(contract, method, cut=()):
    seen = set()
    domains = set()

    def visit(owner, fn, storage):
        key = (fn['id'], storage)
        if key in seen or (owner, fn['name']) in cut:
            return
        seen.add(key)
        if fn.get('stateMutability') in ('view', 'pure'):
            return
        if storage == controller:
            # Narrow the coordinator's contract-wide footprint to the fork
            # record and the reentrancy flag, excluding the clock mapping.
            allowed = {
                'freeze': [],
                '_freeze': ['(fork.cash, fork.units)', 'fork.backing', 'fork.commitment', 'fork.frozen'],
                'nonReentrant': ['entered', 'entered'],
            }
            if owner != controller or fn['name'] not in allowed:
                raise SystemExit(f'Unbound coordinator write scope: {owner}.{fn["name"]}')
            writes(owner, fn, allowed[fn['name']])
        domains.add(storage)
        for node in walk([fn['body'], fn.get('modifiers', [])]):
            kind = node.get('nodeType')
            if kind in ('InlineAssembly', 'NewExpression'):
                raise SystemExit(f'Unsupported {kind} in {owner}.{fn["name"]}')
            if kind == 'FunctionCall':
                if node['kind'] in ('typeConversion', 'structConstructorCall'):
                    continue
                expression = node['expression']
                target = members.get(expression.get('referencedDeclaration'))
                if target is None:
                    if expression.get('name') in ('require', 'assert', 'revert', 'type'):
                        continue
                    raise SystemExit(f'Unresolved call in {owner}.{fn["name"]}: {fragment(node)}')
            elif kind == 'ModifierInvocation':
                target = members[node['modifierName']['referencedDeclaration']]
            else:
                continue
            callee, called, contract_kind = target
            if called['nodeType'] in ('EventDefinition', 'ErrorDefinition', 'VariableDeclaration', 'UserDefinedValueTypeDefinition'):
                continue
            if called.get('stateMutability') in ('view', 'pure'):
                continue
            if contract_kind == 'interface':
                callee = dispatch[callee, called['name']]
                called = member(callee, called['name'])
            if called.get('body') is None or called.get('virtual'):
                raise SystemExit(f'Unresolved mutable dispatch: {callee}.{called["name"]}')
            internal = kind == "ModifierInvocation" or expression["nodeType"] == "Identifier"
            next_storage = storage if contract_kind == "library" or internal else callee
            visit(callee, called, next_storage)

    visit(contract, member(contract, method), contract)
    return sorted(domains)


def writes(contract, fn, expected):
    assigned = [fragment(node['leftHandSide']) for node in walk(fn['body'])
                if node.get('nodeType') == 'Assignment']
    unary_writes = [node for node in walk(fn['body'])
                    if node.get('nodeType') == 'UnaryOperation'
                    and node['operator'] in ('++', '--', 'delete')]
    if assigned != expected or unary_writes:
        raise SystemExit(f'Unexpected local writes in {contract}.{fn["name"]}: {assigned}')


writes(question, member(question, 'activateForkMode'), ['systemState'])
clauses('QuestionLedgerDelegate', 'setSecurityPoolCustody',
        'msg.sender == pool.securityPoolFactory().securityPoolOf(pool)',
        'securityPoolAccounting = ISecurityPoolAccounting(msg.sender);')
clauses(reporter, 'freezeFork', 'Book storage book = _book(universeId);', '_sealFork(universeId, book);')
clauses(reporter, '_sealBook', 'if (book.isSealed) return;', '_freezeMatured(universeId, book,')
clauses(reporter, '_sealFork', '_sealBook(universeId, book);',
        'zoltar.getMigrationRepBalanceAttoRep(address(this), universeId);',
        'require(prepared <= book.liveAttoRep', 'uint256 remaining = book.liveAttoRep - prepared;',
        'if (remaining != 0)', 'zoltar.getRepToken(universeId)',
        'zoltar.addRepToMigrationBalance(universeId, remaining);',
        'emit ReporterForkFrozen(universeId, book.liveAttoRep, book.finalAttoRep);')
clauses('Zoltar', 'getRepToken', 'return universes[universeId].reputationToken;')
clauses('Zoltar', 'getForkTime', 'return universes[universeId].forkTime;')
clauses('Zoltar', 'getMigrationRepBalanceAttoRep',
        'return migrationRepBalances[migrator][universeId].migrationRepBalanceAttoRep;')

print('namespace Inv49.Activation.Source')
for name, owner, method, cut in (
    ('capitalFreeze', capital, 'freeze', ()),
    ('settlementSeal', settlement, 'sealUniverse', ()),
    ('demandSync', capital, 'synchronizeDemand', ()),
    ('shell', question, 'activateForkMode', ((reporter, 'freezeFork'),
        (capital, 'freeze'), (capital, 'synchronizeDemand'), (settlement, 'sealUniverse'))),
    ('admissionReturn', pool, 'forkWithReporterQuestion', ((reporter, 'triggerFork'),)),
    ('wrapperReturn', 'QuestionForker', 'forkZoltarWithOwnEscalationGame',
        ((pool, 'forkWithReporterQuestion'), (question, 'activateForkMode'))),
):
    print(f'def {name} : List String := {json.dumps(footprint(owner, method, cut))}')
print('end Inv49.Activation.Source')
