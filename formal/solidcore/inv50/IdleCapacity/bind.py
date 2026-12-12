"""Rebind the checkpoint source projection and verify fee and capacity consumers."""
from pathlib import Path
import runpy
import sys
import tempfile

here = Path(__file__).resolve().parent
repo = Path(sys.argv[1])
baseline = '007d38df2d340043442fd757e9dc2a3a08d80bff'

# The checkpoint audit owns the compiler aliases, resolved calls and source
# scale. Its historical standalone replay keeps its original source pin.
audit = (here.parent / 'Checkpoints/bind_source.py').read_text()
pin = "BASELINE = '4874d5987c'"
if audit.count(pin) != 1:
    raise SystemExit('Unexpected checkpoint audit revision pin')
# The rebound copy runs from a temporary directory; make the reviewed PR3
# authentication module importable for it.
sys.path.insert(0, str(here.parents[1] / 'inv-pr3'))
with tempfile.TemporaryDirectory() as tmp:
    rebound = Path(tmp) / 'checkpoint.py'
    rebound.write_text(audit.replace(pin, f"BASELINE = '{baseline}'"))
    checked = runpy.run_path(str(rebound))

declaration = checked['declaration']
walk = checked['walk']
files = {data['id']: repo / path for path, data in checked['result']['sources'].items()}


def fragment(node):
    start, size, source = map(int, node['src'].split(':'))
    return ' '.join(files[source].read_bytes()[start:start + size].decode().split())


def statements(owner, method):
    return [fragment(s) for s in declaration(owner, method)['body']['statements']]


def check(actual, expected, label):
    if actual != expected:
        raise SystemExit(f'{label}: got {actual!r}, expected {expected!r}')


root = 'SecurityPool'
services = 'SecurityPoolServices'
helper = 'SecurityPoolPurchase'
for name in ('minimumPurchaseFeeAttoEth', 'annualFeeBps', 'purchaseFeePeriod', 'quoteHelper'):
    check(declaration(root, name, 'VariableDeclaration')['mutability'], 'immutable', name)
check(statements(helper, 'purchaseQuote'), [
    'ISecurityPoolPurchaseRoot root = ISecurityPoolPurchaseRoot(securityPool)',
    'SecurityPoolSettlement engine = root.settlement()',
    'uint256 principal = engine.ledger().quoteMintPrincipal(engine.bookIds(universeId), questionId, cash)',
    'fee = Math.max(root.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal), root.annualFeeBps(), root.purchaseFeePeriod()))',
], 'helper fee inputs')
check(statements(helper, '_periodFee'), [
    'return Math.mulDiv(principal, annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil)',
], 'period rounding')
check(statements(helper, 'availableMintCapacity')[-3:], [
    'uint256 active = capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice())',
    'uint256 demand = capital.demandAttoEth()',
    'return active > demand ? active - demand : 0',
], 'successful available capacity')
# Check every statement that uses the named fee result, plus checkpoint and
# capacity order. No later assignment may discount the fee or alter its funding.
fn = declaration(services, 'purchase')
fee, = (p for p in fn['returnParameters']['parameters'] if p['name'] == 'fee')
consumers = [fragment(s) for s in fn['body']['statements'] if
             any(n.get('referencedDeclaration') == fee['id'] for n in walk(s))]
check(consumers, [
    'fee = quoteHelper.purchaseQuote(universeId, questionId, cash)',
    "require(fee <= maximumFee, 'Purchase fee exceeds budget')",
    'Collateral.pull(collateral, trader, address(this), fee)',
    'minted = pool.createCompleteSet(cash, recipient, minimumShares, fee)',
], 'all fee reads and writes in Services.purchase')
order = statements(services, 'purchase')
required = ['IQuestionLedger pool = root.prepareServicePurchase(universeId, questionId)',
            'root.capitalLedger(universeId).checkpoint()', *consumers[:3],
            "require(cash <= quoteHelper.availableMintCapacity(universeId), 'Purchase exceeds healthy capacity')",
            consumers[3]]
indexes = [order.index(item) for item in required]
check(indexes, sorted(indexes), 'purchase order')
check(statements(root, 'purchaseQuote'), [
    'return quoteHelper.purchaseQuote(universeId, questionId, mintAttoEth)',
], 'public quote')
for owner, method, statement in (
    (root, 'createCompleteSet', '(uint256 minted, uint256 fee) = services.purchase(msg.sender, universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee)'),
    ('SecurityPoolCapitalLedger', 'fundVestedFees', 'feeStreams.addStream(cash)'),
    (root, 'createCompleteSet', 'emit CompleteSetsFunded(universeId, questionId, recipient, mintAttoEth, minted, fee)'),
    ('QuestionLedger', 'createCompleteSet', 'ICompletePurchaseFunding(msg.sender).completePurchaseFunding(fee)'),
    (services, 'completePurchaseFunding', 'capital.fundVestedFees(fee)'),
):
    if statement not in statements(owner, method):
        raise SystemExit(f'{owner}.{method}: missing {statement}')

# Close the view call graph. The abstract scaledQuestion call dispatches to
# the canonical settlement book. The helper's root interface uses getters.
members = {node['id']: (contract['name'], node) for contract in checked['contracts']
           for node in contract['nodes']}
owners = {helper, root, 'SecurityPoolSettlement', 'SecurityPoolSettlementBook',
          'SecurityPoolSettlementState', 'SecurityPoolSettlementPricing',
          'SecurityPoolSettlementMath', 'SecurityPoolQuestionMap',
          'SecurityPoolPersistentMap', 'SecurityPoolFrozenHistory', 'SecurityPoolUtils', 'Math'}
seen = set()


def visit(owner, fn):
    if fn['id'] in seen:
        return
    seen.add(fn['id'])
    if owner not in owners:
        raise SystemExit(f'Unbound fee dependency: {owner}.{fn["name"]}')
    if fn['nodeType'] == 'VariableDeclaration':
        if not fn['stateVariable']:
            raise SystemExit(f'Unbound getter: {owner}.{fn["name"]}')
        return
    if fn.get('stateMutability') == 'pure':
        return
    if fn.get('stateMutability') != 'view' or not fn.get('body') or fn['modifiers']:
        raise SystemExit(f'Unbound view: {owner}.{fn["name"]}')
    for node in walk(fn['body']):
        if node['nodeType'] == 'InlineAssembly':
            raise SystemExit(f'Unbound assembly: {owner}.{fn["name"]}')
        if node['nodeType'] != 'FunctionCall' or node['kind'] == 'typeConversion':
            continue
        expression = node['expression']
        if expression.get('name') in ('require', 'assert', 'type'):
            continue
        target = members.get(expression.get('referencedDeclaration'))
        if not target:
            raise SystemExit(f'Unresolved quote call: {fragment(node)}')
        callee, called = target
        if callee == 'ISecurityPoolPurchaseRoot' and called['name'] in (
                'settlement', 'minimumPurchaseFeeAttoEth', 'annualFeeBps', 'purchaseFeePeriod'):
            callee = root
            called = declaration(root, called['name'], 'VariableDeclaration')
        if callee == 'SecurityPoolSettlementPricing' and called['name'] == 'scaledQuestion':
            callee = 'SecurityPoolSettlementBook'
            called = declaration(callee, 'scaledQuestion')
        visit(callee, called)


visit(helper, declaration(helper, 'purchaseQuote'))
