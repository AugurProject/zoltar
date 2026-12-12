"""Check the production source boundary and emit the Lean constant definitions."""

import json
from collections import Counter
from decimal import Decimal
from pathlib import Path
import subprocess
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
ROOT = 'solidity/contracts/statoblast/'
repo, solc = sys.argv[1:]


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=repo, **kwargs)


def require(ok, message):
    if not ok:
        sys.exit(message)


def pinned(path):
    source = (Path(repo) / path).read_bytes()
    require(PR3.matches(path, run('git', 'show', f'{BASELINE}:{path}'), source), f'Source drift: {path}')
    return source


version = run(solc, '--version').decode()
require('Version: 0.8.39+commit.ce47f2c8.' in version, 'Expected solc 0.8.39')
catalogue = pinned('docs/reference/invariants.html')
entry = catalogue.split(b'id="inv-17">', 1)[1].split(b'</details>', 1)[0]
for phrase in (
    b'One resolution fee',
    b'with a positive fee while its book is funded',
    b'A schedule that requests no fee leaves the question uncharged',
    b'A book in runoff neither debits collateral nor marks the question charged',
    b'the first positive schedule after the book is funded again charges it',
    b'feeRemainders',
    b'The whole raw units of that sum',
    b'records no question or fee kind',
    b'when reporting first schedules it',
    b'capped by its budget above the backing floor',
    b'Later schedules, ties and forks never charge it again',
):
    require(phrase in entry, f'Unexpected INV-17 property: {phrase!r}')

# Compile the production protocol and its import closure, with no build products.
paths = run('git', 'ls-tree', '-r', '--name-only', BASELINE, ROOT).decode().splitlines()
inputs = {
    path: {'content': pinned(path).decode()}
    for path in paths
    if path.endswith('.sol')
}
# The main compiler profile compiles OpenOracle's exact 0.8.28 pragma as the main 0.8.39 pragma.
# solidity/ts/compile.ts also compiles the imported WETH9 and Multicall3 0.8.35 sources at 0.8.39.
for path, file in inputs.items():
    file['content'] = file['content'].replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
    if path.endswith(('statoblast/WETH9.sol', 'statoblast/Multicall3.sol')):
        file['content'] = file['content'].replace('pragma solidity 0.8.35;', 'pragma solidity 0.8.39;', 1)
request = {
    'language': 'Solidity',
    'sources': inputs,
    'settings': {
        'outputSelection': {'*': {'': ['ast']}},
        'remappings': [f'@openzeppelin/={ROOT}openOracle/openzeppelin/'],
    },
}
result = json.loads(run(solc, '--standard-json', '--base-path', '.', input=json.dumps(request).encode()))
for issue in result.get('errors', []):
    require(issue['severity'] != 'error', issue['formattedMessage'])
for path in result['sources'].keys() - inputs.keys():
    pinned(path)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


contracts = [
    node for compiled in result['sources'].values()
    for node in compiled['ast']['nodes']
    if node['nodeType'] == 'ContractDefinition'
]


def declaration(contract, name, kind='FunctionDefinition'):
    owners = [node for node in contracts if node['name'] == contract]
    require(len(owners) == 1, f'Expected one AST contract: {contract}')
    hits = [
        node for node in owners[0]['nodes']
        if node['nodeType'] == kind and node['name'] == name
    ]
    require(len(hits) == 1, f'Expected one {contract}.{name}')
    return hits[0]


def direct_call(caller, callee):
    target = declaration(*callee)['id']
    require(any(
        node['nodeType'] == 'FunctionCall' and
        node['expression'].get('referencedDeclaration') == target
        for node in walk(declaration(*caller)['body'])
    ), f'Missing resolved call {caller} -> {callee}')


def accesses(target):
    for ast in contracts:
        for function in ast['nodes']:
            if function['nodeType'] == 'FunctionDefinition':
                for node in walk(function.get('body')):
                    if node.get('referencedDeclaration') == target:
                        yield (ast['name'], function['name']), node


def callers(callee):
    return {owner for owner, _ in accesses(declaration(*callee)['id'])}


sources = {
    compiled['id']: (inputs[path]['content'].encode() if path in inputs else pinned(path))
    for path, compiled in result['sources'].items()
}


def source_text(node):
    start, length, file_id = map(int, node['src'].split(':'))
    return b' '.join(sources[file_id][start:start + length].split())


def contains(function, *expected, kind=None):
    nodes = {
        source_text(node) for node in walk(declaration(*function)['body'])
        if kind is None or node['nodeType'] == kind
    }
    for snippet in expected:
        require(snippet in nodes, f'Missing {snippet!r} in {function}')


def sole_caller(callee, caller):
    direct_call(caller, callee)
    require(callers(callee) == {caller}, f'Unexpected callers of {callee}: {callers(callee)}')


deposit = ('EscalationGameDepositDelegate', 'recordDeposit')
host = ('SecurityPool', 'onQuestionFinalityChanged')
service = ('SecurityPoolServices', 'onQuestionFinalityChanged')
schedule = ('SecurityPoolSettlement', 'scheduleFinality')
book = ('SecurityPoolSettlementBook', 'scheduleFinality')
fork = ('SecurityPoolSettlement', 'createChildUniverse')
charge = ('SecurityPoolSettlementPricing', '_chargeFees')
capital = ('SecurityPoolCapitalLedger', 'fundDeferredResolutionFees')
# The question ledger records a deposit by delegatecalling the deposit delegate.
contains(('EscalationGame', 'recordDepositFromQuestionLedger'),
         b'abi.encodeCall(EscalationGameDepositDelegate.recordDeposit, (depositor, outcome, amountAttoRep, expectedCumulativeAttoRep))',
         kind='FunctionCall')
direct_call(('EscalationGameDepositDelegate', 'resumeFromFork'),
            ('EscalationGameRepCustody', 'scheduleFinality'))
direct_call(('EscalationGameRepCustody', 'scheduleFinality'),
            ('ISecurityPool', 'onQuestionFinalityChanged'))
direct_call(('QuestionLedger', 'depositWalletRepToEscalationGame'),
            ('EscalationGame', 'recordDepositFromQuestionLedger'))
direct_call(deposit, ('ISecurityPool', 'onQuestionFinalityChanged'))
direct_call(host, service)
direct_call(service, schedule)
direct_call(schedule, ('SecurityPoolSettlement', '_collectFees'))
direct_call(book, charge)
funding = ('SecurityPoolSettlementPricing', 'isCashFunded')
direct_call(book, funding)
contains(funding, b'_book(bookId).cashAttoEth >= requiredCash(bookId)', kind='BinaryOperation')
direct_call(service, capital)
direct_call(capital, ('ICapitalFeeStreams', 'addStream'))
direct_call(fork, ('SecurityPoolSettlementBook', 'createChildBook'))
direct_call(('SecurityPoolForkCoordinator', '_initializeChildSettlement'), fork)
direct_call(('SecurityPoolServices', 'checkpointQuestionSettlement'),
            ('SecurityPoolServices', 'feeStream'))
direct_call(('SecurityPoolServices', 'feeStream'),
            ('SecurityPoolSettlementBook', 'normalizeFeeStream'))
direct_call(('SecurityPoolSettlementPricing', '_feeBudget'),
            ('SecurityPoolSettlementMath', 'feeBudget'))
direct_call(charge, ('SecurityPoolSettlementMath', 'feeCash'))
direct_call(('SecurityPoolSettlementWriter', 'writeQuestion'),
            ('SecurityPoolQuestionMap', 'set'))
direct_call(('SecurityPoolSettlementBook', 'scaledQuestion'),
            ('SecurityPoolQuestionMap', 'get'))
require(callers(book) == {schedule, fork}, f'Unexpected book schedule callers: {callers(book)}')

question = declaration('SecurityPoolSettlementState', 'Question', 'StructDefinition')
paid = next(member['id'] for member in question['members'] if member['name'] == 'resolutionFeeCharged')
references = [
    (ast['name'], function['name'], node['id'])
    for ast in contracts
    for function in ast['nodes']
    if function['nodeType'] == 'FunctionDefinition'
    for node in walk(function.get('body'))
    if node.get('referencedDeclaration') == paid
]
require(len(references) == 2 and all(ref[:2] == book for ref in references),
        f'Unexpected paid field references: {references}')
assignments = [
    node for node in walk(declaration(*book)['body'])
    if node['nodeType'] == 'Assignment' and
    node['leftHandSide'].get('referencedDeclaration') == paid
]
require(len(assignments) == 1 and assignments[0]['rightHandSide'].get('value') == 'true',
        'The sole explicit paid write must set it to true')
fork_calls = [
    node for node in walk(declaration(*fork)['body'])
    if node['nodeType'] == 'FunctionCall' and
    node['expression'].get('referencedDeclaration') == declaration(*book)['id']
]
require(len(fork_calls) == 1 and fork_calls[0]['arguments'][-1].get('value') == '0',
        'The fixed child schedule must pass zero fee units')

# Validate the nesting and order before emitting the successful charge projection.
# The static pin also covers surrounding guards and every non-projected statement.
book_body = declaration(*book)['body']['statements']
(gate,) = [
    statement for statement in book_body
    if statement['nodeType'] == 'IfStatement'
]
require(source_text(gate['condition']) == b'resolutionFeeUnits != 0 && !state.resolutionFeeCharged && isCashFunded(bookId)'
        and gate.get('falseBody') is None, 'Unexpected resolution fee gate')
require([source_text(statement) for statement in gate['trueBody']['statements']] == [
    b'state.resolutionFeeCharged = true',
    b'resolutionFeeUnits = Math.min(resolutionFeeUnits, _feeBudget(bookId, book, state))',
    b'resolutionFeeAttoEth = _chargeFees(bookId, book, resolutionFeeUnits)',
    b'state.units -= resolutionFeeUnits',
], 'Unexpected funded debit')
require(source_text(book_body[book_body.index(gate) + 1]) ==
        b'_storeQuestion(bookId, questionId, state, 0)', 'Expected charge to persist its question')


# Track the conversion output to the same resolution stream, including the zero-return branch.
require(source_text(declaration('SecurityPoolSettlementState', 'feeRemainders', 'VariableDeclaration'))
        == b'mapping(uint64 => uint256) internal feeRemainders', 'Unexpected fee remainder key')
contains(charge,
         b'(cashAttoEth, remainder) = SettlementMath.feeCash(units, _netCash(bookId, book), book.units, feeRemainders[bookId])',
         b'feeRemainders[bookId] = remainder', kind='Assignment')
contains(charge, b'_escrowFees(bookId, book, cashAttoEth)', kind='FunctionCall')
contains(('SecurityPoolSettlementMath', 'feeCash'), b'scaledValue(fees, net, units) + remainder',
         b'(earned / SCALE, earned % SCALE)')
contains(('SecurityPoolSettlementPricing', '_escrowFees'), b'book.cashAttoEth -= cashAttoEth',
         b'book.feeCashAttoEth += cashAttoEth', kind='Assignment')
contains(service, b'snapshot.earnedFeesAttoEth -= resolutionFee', b'if (resolutionFee == 0) return;',
         b'capital.fundDeferredResolutionFees(resolutionFee)')
contains(capital, b'feeStreams.addStream(RESOLUTION_FEES, cash)')
# One fee-stream clone keeps both schedules; the resolution schedule vests over the
# root's resolution period.
for owner in ('SecurityPoolCapitalLedger', 'SecurityPoolCapitalFeeStreams'):
    require(source_text(declaration(owner, 'RESOLUTION_FEES', 'VariableDeclaration')['value']) == b'1',
            f'Unexpected {owner}.RESOLUTION_FEES')
contains(('SecurityPool', '_createCapital'), b'capital.initialize(SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(commitmentIndexImplementation, bindings)), ICapitalFeeStreams(SecurityPoolBoundClones.create(feeStreamsImplementation, bindings)), purchaseFeePeriod, resolutionFeePeriod, address(forkController), address(services))',
         kind='FunctionCall')
contains(('SecurityPoolCapitalLedger', 'initialize'), b'streams.initialize(purchaseFeePeriod, resolutionFeePeriod)',
         kind='FunctionCall')
contains(('SecurityPoolCapitalFeeStreams', 'initialize'),
         b'schedules[RESOLUTION_FEES].rewardDuration = resolutionFeePeriod', kind='Assignment')

streams = 'SecurityPoolCapitalFeeStreams'
contains((streams, 'addStream'), b'releasedThrough == block.timestamp',
         b'releasedThrough + schedule.rewardDuration', b'previous.ethRateNumerator + ethAmount',
         b'previous.ethIntegralNumerator + ethAmount * end', b'schedule.lastEthIntegralNumerator += ethAmount * releasedThrough')
contains((streams, '_preview'), b'(_integral(schedule, until, expiredId) - schedule.lastEthIntegralNumerator) / schedule.rewardDuration')
contains(('SecurityPoolServices', 'feeStream'),
         b'_periodFee(question.feePrincipalAttoEth, securityPool().annualFeeBps(), securityPool().resolutionFeePeriod())',
         b'budget > reserve ? budget - reserve : 0')

# Bind the actual reporting input, the immutable root and its positive period.
contains(service, b'securityPool().annualFeeBps() * securityPool().resolutionFeePeriod()', kind='BinaryOperation')
# Services is a clone whose only bound word is its root; clone code cannot change.
contains(('SecurityPoolServices', 'securityPool'), b'ISecurityPool(SecurityPoolBoundClones.boundAddress(0, 1))',
         kind='FunctionCall')
contains(('SecurityPoolBoundClones', 'word'),
         b"require(index < count && address(this).code.length == FORWARDER_LENGTH + count * 32, 'Module requires a clone')",
         kind='FunctionCall')
contains(('SecurityPool', ''),
         b'services = SecurityPoolServices(payable(SecurityPoolBoundClones.create(deployment.services, abi.encode(address(this)))))',
         kind='Assignment')
contains(host, b"require(address(pool.escalationGame()) == msg.sender, 'Finality caller is not canonical')",
         kind='FunctionCall')
require(callers(('ISecurityPool', 'onQuestionFinalityChanged')) ==
        {deposit, ('EscalationGameRepCustody', 'scheduleFinality')},
        'Unexpected game-to-root finality callbacks')
service_root = declaration('SecurityPool', 'services', 'VariableDeclaration')
require(service_root['mutability'] == 'immutable', 'Expected immutable root Services clone')
for name in ('annualFeeBps', 'resolutionFeePeriod'):
    field = declaration('SecurityPool', name, 'VariableDeclaration')
    require(field['mutability'] == 'immutable', f'Expected immutable {name}')
    require(Counter(owner for owner, _ in accesses(field['id']))[('SecurityPool', '')] == 1,
            f'Expected one constructor reference to {name}')
    contains(('SecurityPool', ''), f'{name} = config.{name}'.encode(), kind='Assignment')
contains(('SecurityPool', ''), b'config.resolutionFeePeriod >= MINIMUM_RESOLUTION_FEE_PERIOD',
         kind='BinaryOperation')
contains(schedule,
         b'ledger.scaledQuestion(bookId, source.questionId)',
         b'Math.mulDiv(state.feePrincipalAttoEth, resolutionFeeNumerator, RESOLUTION_FEE_DENOMINATOR, Math.Rounding.Ceil)',
         b'ledger.scheduleFinality(bookId, source.questionId, finalAfter, timestamp, units)',
         kind='FunctionCall')
require(callers(schedule) == {service}, 'Unexpected reporting schedule callers')
require(callers(service) == {host}, 'Unexpected Services finality callers')

# The Services mint callback reaches the native pre-end guard; wallet deposits
# reach the game only after the question ends.
mint_gate = ('QuestionLedger', 'createCompleteSet')
wallet = ('QuestionLedger', 'depositWalletRepToEscalationGame')
end_date = ('ZoltarQuestionData', 'getQuestionEndDate')
contains(mint_gate,
         b"require(msg.sender == address(services), 'Use security pool purchase')",
         b"require(address(escalationGame) == address(0), 'Escalation mint closed')",
         b"require(block.timestamp < questionData.getQuestionEndDate(questionId()), 'Question ended')",
         kind='FunctionCall')
contains(wallet,
         b"require(block.timestamp >= questionData.getQuestionEndDate(questionId()), 'Question active')",
         kind='FunctionCall')
direct_call(mint_gate, end_date)
direct_call(wallet, end_date)
contains(end_date, b'questions[questionId].endTime', kind='MemberAccess')
contains(('ZoltarQuestionData', 'createQuestion'),
         b'questionCreatedTimestamp[questionId] == 0', kind='BinaryOperation')
sole_caller(('SecurityPoolServices', 'mintQuestionSettlement'), mint_gate)
sole_caller(('SecurityPoolSettlement', 'mint'), ('SecurityPoolServices', 'mintQuestionSettlement'))
mint = ('SecurityPoolSettlementBook', 'mint')
redeem = ('SecurityPoolSettlementBook', 'redeem')
sole_caller(mint, ('SecurityPoolSettlement', 'mint'))
sole_caller(redeem, ('SecurityPoolSettlement', 'redeem'))
sole_caller(('SecurityPoolSettlement', 'redeem'), ('SecurityPoolServices', 'redeemQuestionSettlement'))
redeem_callback = ('QuestionLedger', '_redeemSecurityPoolSettlement')
sole_caller(('SecurityPoolServices', 'redeemQuestionSettlement'), redeem_callback)
require(callers(redeem_callback) == {('QuestionLedger', 'redeemCompleteSet'), ('QuestionLedger', 'redeemShares')},
        'Unexpected redemption callbacks')
factory = 'EscalationGameFactory'
sole_caller((factory, 'deployEscalationGame'), wallet)
sole_caller((factory, 'deployEscalationGameFromFork'), ('QuestionLedger', 'initializeForkedEscalationGame'))
sole_caller(('IQuestionLedger', 'initializeForkedEscalationGame'), ('QuestionForker', '_initializeReporterGame'))
contains(('QuestionForker', '_prepareSecurityPoolQuestion'),
         b'sourceGame == address(0) || sourceGame == address(source.escalationGame())', kind='BinaryOperation')
contains(('QuestionForker', '_prepareSecurityPoolQuestion'),
         b'factory.deployChildQuestionLedger(source, targetUniverse)', kind='FunctionCall')
# A child ledger binds its parent's question ID as clone word 6.
contains(('SecurityPoolFactory', 'deployChildQuestionLedger'), b'parent.questionId()', kind='FunctionCall')
contains(('SecurityPoolFactory', '_deployQuestionLedger'),
         b'abi.encode(securityPool, deployment.parent, deployment.shareToken, deployment.priceFeed, zoltar.getRepToken(deployment.universeId), deployment.universeId, deployment.questionId, deployment.statoblastSecurityMultiplierBps)',
         kind='FunctionCall')
contains(('QuestionLedger', 'questionId'), b'SecurityPoolBoundClones.word(6, BINDING_WORDS)', kind='FunctionCall')
require(declaration('QuestionLedger', 'questionData', 'VariableDeclaration')['mutability'] == 'immutable',
        'Expected immutable ledger questionData')

# Distinguish the raw-value view assignment from actual persisted scaled weights.
# Fail closed on any additional use of the field in the compiled source closure.
principal = next(member['id'] for member in question['members'] if member['name'] == 'feePrincipalAttoEth')
principal_accesses = Counter(owner for owner, _ in accesses(principal))
require(principal_accesses == {
    mint: 3,
    redeem: 2,
    schedule: 1,
    ('SecurityPoolSettlementPricing', 'question'): 2,
    ('SecurityPoolSettlementPricing', 'quoteMintPrincipal'): 2,
    ('SecurityPoolServices', 'feeStream'): 2,
}, f'Unexpected scaled principal access inventory: {principal_accesses}')
contains(mint,
         b'state.feePrincipalAttoEth += SettlementMath.principal(state.feePrincipalAttoEth, state.outcomeSupplyAttoShares, outcomeShares, creditedUnits)',
         kind='Assignment')
contains(redeem,
         b'state.feePrincipalAttoEth = Math.mulDiv(state.feePrincipalAttoEth, state.outcomeSupplyAttoShares - outcomeShares, state.outcomeSupplyAttoShares, Math.Rounding.Ceil)',
         kind='Assignment')
contains(redeem, b'outcomeShares > 0 && outcomeShares <= state.outcomeSupplyAttoShares',
         kind='BinaryOperation')
for function in (mint, redeem):
    contains(function, b'_storeQuestion(bookId, questionId, state, 0)', kind='FunctionCall')
require(declaration('SecurityPoolSettlementPricing', 'question')['stateMutability'] == 'view',
        'Expected raw principal valuation to be view-only')
contains(('SecurityPoolSettlementBook', 'createChildBook'), b'child.questionRoot = source.questionRoot',
         kind='Assignment')
contains(('SecurityPoolSettlementBook', 'scaledQuestion'), b'_materializeFees(book, stored.question)',
         kind='FunctionCall')
writer = ('SecurityPoolSettlementWriter', 'writeQuestion')
contains(writer,
         b'questionStates[stateId] = StoredQuestionState({question: state, frozenBookId: frozenBookId == 0 ? stored.frozenBookId : frozenBookId})',
         b'book.questionRoot = questionMap.set(book.questionRoot, questionId, stateId)',
         kind='Assignment')
require(callers(writer) == {('SecurityPoolSettlementBook', '_storeQuestion')},
        'Unexpected scaled snapshot writer entry')
snapshot_slots = declaration('SecurityPoolSettlementState', 'questionStates', 'VariableDeclaration')['id']
require(Counter(owner for owner, _ in accesses(snapshot_slots)) == {
    writer: 2,
    ('SecurityPoolSettlementBook', 'scaledQuestion'): 1,
}, 'Unexpected direct scaled snapshot access')


def constant(contract, name):
    """Evaluate the AST subset used in the proof's Solidity constants."""
    def evaluate(node):
        kind = node['nodeType']
        if kind == 'Literal':
            seconds = {None: 1, 'days': 86400}
            return int(Decimal(node['value'].replace('_', ''))) * seconds[node.get('subdenomination')]
        if kind == 'BinaryOperation' and node['operator'] == '*':
            return evaluate(node['leftExpression']) * evaluate(node['rightExpression'])
        raise ValueError(f'Unexpected constant expression in {contract}.{name}: {node}')

    return evaluate(declaration(contract, name, 'VariableDeclaration')['value'])


minimum_period = declaration('SecurityPool', 'MINIMUM_RESOLUTION_FEE_PERIOD', 'VariableDeclaration')
require(minimum_period['value']['referencedDeclaration'] ==
        declaration('Constants', 'FORK_RESPONSE_DELAY', 'VariableDeclaration')['id'],
        'Unexpected minimum resolution period source')

print('namespace OneResolutionFee')
for name, contract, symbol in [
    ('minimumResolutionPeriod', 'Constants', 'FORK_RESPONSE_DELAY'),
    ('scale', 'SecurityPoolSettlementMath', 'SCALE'),
    ('yearBps', 'SecurityPoolSettlement', 'RESOLUTION_FEE_DENOMINATOR'),
    ('exchangeRateScale', 'SecurityPoolSettlementPricing', 'EXCHANGE_RATE_SCALE'),
]:
    print(f'def {name} : Nat := {constant(contract, symbol)}')
print("""def charge (paid funded : Bool) (request available : Nat) : Bool × Nat :=
  if request != 0 && !paid && funded then
    (true, min request available)
  else (paid, 0)
end OneResolutionFee""")
