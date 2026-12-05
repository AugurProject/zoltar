"""Lower the accounting slice of the typed close AST into a Lean evaluator."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bind_source as published

BASELINE = '0909d7166e77fc1360747c3a330e8f9103e1251e'
ENGINE, ADAPTER = published.ENGINE, published.ADAPTER
require = published.require


def shape(node, kind):
    require(node['nodeType'] == kind, f"Expected {kind} at {node['src']}")
    return node


def name(node):
    if node['nodeType'] == 'ElementaryTypeNameExpression':
        return node['typeName']['name']
    if node['nodeType'] == 'Identifier':
        return node['name']
    if node['nodeType'] == 'MemberAccess':
        return name(node['expression']) + '.' + node['memberName']
    raise SystemExit(f"Unsupported reference at {node['src']}")


def binary(node, operator):
    shape(node, 'BinaryOperation')
    require(node['operator'] == operator, f"Expected {operator} at {node['src']}")
    return node['leftExpression'], node['rightExpression']


def expression(node, names):
    kind = node['nodeType']
    if kind in ('Identifier', 'MemberAccess'):
        return names[name(node)]
    if kind == 'Literal':
        if node['kind'] == 'bool':
            return node['value']
        require(node['kind'] == 'number', f"Expected number at {node['src']}")
        return str(int(node['value']) * {None: 1, 'days': 86400}[node.get('subdenomination')])
    if kind == 'TupleExpression':
        inner, = node['components']
        return expression(inner, names)
    if kind == 'Conditional':
        condition, yes, no = (expression(node[key], names) for key in
                              ('condition', 'trueExpression', 'falseExpression'))
        return f'(if {condition} then {yes} else {no})'
    operators = {'*': 'checkedMul', '-': 'checkedSub', '+': 'checkedAdd'}
    operator = shape(node, 'BinaryOperation')['operator']
    left, right = binary(node, operator)
    lhs, rhs = expression(left, names), expression(right, names)
    if operator == '==':
        return f'({lhs} = {rhs})'
    if operator == '&&':
        return f'({lhs} ∧ {rhs})'
    if operator == '||':
        return f'({lhs} ∨ {rhs})'
    if operator in operators:
        return f'({operators[operator]} true {lhs} {rhs}).toOption'
    require(operator in ('==', '>', '<=', '!='), f'Unsupported operator {operator}')
    comparison = {'==': '=', '!=': '≠'}.get(operator, operator)
    return f'({lhs} {comparison} {rhs})'


def assign(stmt, target, operator='='):
    node = shape(shape(stmt, 'ExpressionStatement')['expression'], 'Assignment')
    require(name(node['leftHandSide']) == target and node['operator'] == operator,
            f'Expected {target} {operator}')
    return node['rightHandSide']


def call(node, target, arity):
    shape(node, 'FunctionCall')
    require(name(node['expression']) == target and len(node['arguments']) == arity,
            f'Expected {target}/{arity}')
    return node['arguments']


def send(stmt, receiver, names):
    token, destination, amount = call(shape(stmt, 'ExpressionStatement')['expression'],
                                      'Collateral.send', 3)
    require(name(token) == 'collateralToken' and name(destination) == receiver,
            f'Expected collateral send to {receiver}')
    return expression(amount, names)


def early_return(stmt, names):
    shape(stmt, 'IfStatement')
    require(stmt.get('falseBody') is None, 'Unexpected else on early return')
    returned = shape(stmt['trueBody'], 'Return')['expression']
    require(name(returned) == 'result', 'Expected return of current clearing')
    return expression(stmt['condition'], names)


def declaration(stmt, variable):
    shape(stmt, 'VariableDeclarationStatement')
    declared, = stmt['declarations']
    require(declared['name'] == variable, f'Expected declaration of {variable}')
    return stmt.get('initialValue')


def lower(compiled):
    def body(contract, function):
        folder = 'statoblast/' if contract.startswith('SecurityPool') else ''
        ast = compiled[f'contracts/{folder}{contract}.sol']['ast']
        owner = published.unique((n for n in ast['nodes']
                                  if n.get('name') == contract), contract)
        fn = published.unique((n for n in owner['nodes']
                               if n['nodeType'] == 'FunctionDefinition'
                               and n['name'] == function), function)
        return shape(fn['body'], 'Block')['statements']

    # The published binder also checks the typed calls and wiring around this slice.
    cached, _, _, _, zero_cap, fund, zero_fill, marginal, reached, price, gross, sold = body(
        ENGINE, 'previewFinalization')
    require(name(cached['condition']) == 'finalized' and
            name(shape(cached['trueBody'], 'Return')['expression']) == 'clearing',
            'Expected finalized preview to return stored clearing')
    cap, floor = call(assign(fund, 'result.filledLots'), '_fundedLots', 2)
    require([name(cap), name(floor)] == ['maximumFilledLots', 'floorAttoRepPerLot'],
            'Unexpected funded-lots inputs')
    gross_names = {'result.filledLots': 'filled', 'lotAttoEth': 'lot'}
    zero_cap = early_return(zero_cap, {'maximumFilledLots': 'cap'})
    zero_fill = early_return(zero_fill, gross_names)
    shape(declaration(marginal, 'marginal'), 'MemberAccess')
    reached = expression(assign(reached, 'result.raiseLimitReached'),
                         gross_names | {'maximumFilledLots': 'cap'})
    price_args = call(assign(price, 'result.attoRepPerLot'), 'Math.max', 2)
    require([name(arg) for arg in price_args] == ['marginal', 'floorAttoRepPerLot'],
            'Unexpected clearing price operands')
    gross = expression(assign(gross, 'result.raisedAttoEth'), gross_names)
    sold = expression(assign(sold, 'result.soldAttoRep'),
                      gross_names | {'result.attoRepPerLot': 'price'})

    _, _, preview, store, finalized, _, zero_gross, withdraw, receive = body(ENGINE, 'finalize')
    cap, floor = call(assign(preview, 'result'), 'previewFinalization', 2)
    require([name(cap), name(floor)] == ['maximumFilledLots', 'floorAttoRepPerLot']
            and name(assign(store, 'clearing')) == 'result'
            and expression(assign(finalized, 'finalized'), {}) == 'true',
            'Unexpected engine preview/store')
    names = {'result.raisedAttoEth': 'gross', 'shortfallAttoEth': 'shortfall'}
    zero_gross = early_return(zero_gross, names)
    withdraw = expression(assign(withdraw, 'withdrawnCollateral', '+='), names)
    receive = send(receive, 'controller', names)
    _, finalized, event = body(ENGINE, 'finalizeUnopened')
    require(expression(assign(finalized, 'finalized'), {}) == 'true', 'Unopened finalization flag')
    shape(event, 'EmitStatement')

    _, _, finalized, branch, _, _, _, _ = body(ADAPTER, 'finalize')
    require(expression(assign(finalized, 'finalized'), {}) == 'true', 'Adapter finalization flag')
    opened = expression(shape(branch, 'IfStatement')['condition'], {'opened': 'opened'})
    call(shape(branch['falseBody'], 'ExpressionStatement')['expression'],
         'engine.finalizeUnopened', 0)
    _, _, _, _, _, close, excess, forward = shape(branch['trueBody'], 'Block')['statements']
    capacity, floor = call(assign(close, 'result'), 'engine.finalize', 2)
    require(name(floor) == 'floorAttoRepPerLot', 'Unexpected floor input')
    capacity = expression(capacity, {'eligible': 'eligible', 'targetLots': 'target'})
    shape(excess, 'IfStatement')
    require(excess.get('falseBody') is None, 'Unexpected excess else')
    burn, cap = shape(excess['trueBody'], 'Block')['statements']
    excess = expression(excess['condition'], names)
    burn = send(burn, 'Constants.BURN_ADDRESS', names)
    cap = expression(assign(cap, 'result.raisedAttoEth'), names)
    forward = send(forward, 'forkAuthority', {'result.raisedAttoEth': 'net'})

    zero, before_recipient, before_sender, transfer, check = body('Collateral', 'send')
    shape(shape(zero, 'IfStatement')['trueBody'], 'Return')
    require(zero.get('falseBody') is None, 'Unexpected zero-send else')
    zero_send = expression(zero['condition'], {'amount': 'amount'})
    recipient, = call(declaration(before_recipient, 'beforeBalance'), 'token.balanceOf', 1)
    sender, = call(declaration(before_sender, 'beforeSender'), 'token.balanceOf', 1)
    arg, = call(sender, 'address', 1)
    require(name(recipient) == 'to' and name(arg) == 'this', 'Unexpected balance accounts')
    require([name(arg) for arg in call(transfer['expression'], 'token.safeTransfer', 2)]
            == ['to', 'amount'], 'Unexpected transfer operands')
    checks, _ = call(check['expression'], 'require', 2)
    credit, debit = binary(checks, '&&')
    recipient_after, credit = binary(credit, '==')
    debit, sender_before = binary(debit, '==')
    sender_after, _ = binary(debit, '+')
    recipient, = call(recipient_after, 'token.balanceOf', 1)
    sender, = call(sender_after, 'token.balanceOf', 1)
    arg, = call(sender, 'address', 1)
    require(name(recipient) == 'to' and name(arg) == 'this'
            and name(sender_before) == 'beforeSender', 'Unexpected balance check accounts')
    credit = expression(credit, {'beforeBalance': 'm.recipientBefore', 'amount': 'amount'})
    # The balanceOf subexpression was resolved to this sender above.
    lhs, rhs = binary(debit, '+')
    require(lhs == sender_after and name(rhs) == 'amount', 'Unexpected sender debit')

    # Close eligibility short-circuits the timestamp subtraction and the floor call.
    _, _, eligibility, floor_decl, floor_branch, *_ = branch['trueBody']['statements']
    first, age = binary(declaration(eligibility, 'eligible'), '&&')
    time, quote = binary(first, '&&')
    call(quote, '_fundedQuote', 3)
    time = expression(time, {'forkTime': 'forkTime', 'closesAt': 'deadline'})
    elapsed, day = binary(age, '<=')
    deadline, settled = binary(elapsed, '-')
    call(settled, 'feed.lastSettlementTimestamp', 0)
    require(name(deadline) == 'closesAt', 'Unexpected eligibility deadline')
    day = expression(day, {})
    require(declaration(floor_decl, 'floorAttoRepPerLot') is None
            and name(floor_branch['condition']) == 'eligible'
            and floor_branch.get('falseBody') is None, 'Unexpected floor branch')
    floor_assignment = shape(floor_branch['trueBody']['expression'], 'Assignment')
    empty, floor_target = shape(floor_assignment['leftHandSide'], 'TupleExpression')['components']
    require(empty is None and name(floor_target) == 'floorAttoRepPerLot'
            and floor_assignment['operator'] == '=', 'Unexpected floor target')
    quote_price, = call(floor_assignment['rightHandSide'], '_lotFloor', 1)
    call(quote_price, 'feed.conservativePrice', 0)

    return f'''import Inv19

namespace Inv19.Close
open SolidCore.Solidity.Source (checkedAdd checkedMul checkedSub)

structure AccountingClearing where
  filled : Nat := 0
  gross : Nat := 0
  price : Nat := 0
  sold : Nat := 0
  reached : Bool := false

def preview (cap funded lot floor marginal : Nat) : Option AccountingClearing := do
  if {zero_cap} then return {{}}
  let filled := funded
  if {zero_fill} then return {{filled := filled}}
  let reached := decide {reached}
  let price := max marginal floor
  let gross ← {gross}
  let sold ← {sold}
  return ⟨filled, gross, price, sold, reached⟩

-- none records that the caller did not enter Collateral.send.
structure Trace where
  stored : AccountingClearing
  result : AccountingClearing
  withdrawnAfter : Nat
  receipt : Option Nat
  burn : Option Nat
  fork : Option Nat

def Trace.returned (trace : Trace) : Nat := trace.result.gross

def enginePayment (gross withdrawn : Nat) : Option (Nat × Option Nat) := do
  if {zero_gross} then return (withdrawn, none)
  let after ← (checkedAdd true withdrawn {withdraw}).toOption
  return (after, some {receive})

def adapterPayment (gross shortfall : Nat) : Option (Nat × Option Nat × Option Nat) := do
  if {excess} then
    let surplus ← {burn}
    let net := {cap}
    return (net, some surplus, some {forward})
  else
    let net := gross
    return (net, none, some {forward})

def close (opened eligible : Bool) (target funded lot shortfall withdrawn : Nat)
    (previous : AccountingClearing) (floor marginal : Nat) : Option Trace := do
  if {opened} then
    let stored ← preview {capacity} funded lot (if eligible then floor else 0) marginal
    let (after, receipt) ← enginePayment stored.gross withdrawn
    let (net, burn, fork) ← adapterPayment stored.gross shortfall
    return ⟨stored, {{stored with gross := net}}, after, receipt, burn, fork⟩
  else
    return ⟨previous, {{}}, withdrawn, none, none, none⟩

def tokenOperand (callAmount : Option Nat) : Option Nat := do
  let amount ← callAmount
  if {zero_send} then none else some amount

def reportedDeltas (m : Movement) (amount : Nat) : Prop :=
  {credit} = some m.recipientAfter ∧
  (checkedAdd true m.senderAfter amount).toOption = some m.senderBefore

-- quoteFunded and settled are the results of their respective reached calls.
def eligibility (forkTime deadline settled : Nat) (quoteFunded : Bool) : Option Bool := do
  if {time} then
    if quoteFunded then
      let age ← (checkedSub true deadline settled).toOption
      return decide (age <= {day})
    else return false
  else return false

structure QuoteInputs where
  forkTime : Nat
  deadline : Nat
  settled : Nat
  funded : Bool

def sourceClose (opened : Bool) (quote : QuoteInputs)
    (target funded lot shortfall withdrawn : Nat)
    (previous : AccountingClearing) (floor marginal : Nat) : Option Trace := do
  let eligible ← if opened then
    eligibility quote.forkTime quote.deadline quote.settled quote.funded
  else some false
  close opened eligible target funded lot shortfall withdrawn previous floor marginal

end Inv19.Close
'''


def main():
    repo, compiler, work = sys.argv[1:]
    # Require the publication's entire Solidity input tree to agree with the
    # requested baseline, then compile those exact bytes from the worktree.
    paths = ['--', 'solidity/contracts']
    require(not published.run(['git', 'diff', '--name-only', published.BASELINE,
                               BASELINE, *paths], cwd=repo), 'Solidity baselines differ')
    sources = published.load_sources(Path(repo))
    output = published.compile_sources(compiler, sources, {'outputSelection': {'*': {'': ['ast']}}})
    published.bind(sources, output['sources'])
    Path(work, 'CloseSource.lean').write_text(lower(output['sources']))
    Path(work, 'Inv19Source.lean').write_bytes(published.run(
        [sys.executable, '-IB', published.__file__, repo, compiler]))


if __name__ == '__main__':
    main()
