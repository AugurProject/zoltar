"""Rebind the holding-rate proof to the compiled question writers and fee quote."""
import argparse
from importlib.util import module_from_spec, spec_from_file_location
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
repo = here.parents[3]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--solc', required=True)
parser.add_argument('--lean', required=True)
args = parser.parse_args()
spec = spec_from_file_location('compiler', here.parents[1] / 'inv64/bind-source.py')
compiler = module_from_spec(spec)
spec.loader.exec_module(compiler)
compiler.BASELINE = '007d38df2d340043442fd757e9dc2a3a08d80bff'
sources, ast = compiler.compile_sources(repo, args.solc)


def nodes(tree):
    if isinstance(tree, dict):
        yield tree
        for child in tree.values():
            yield from nodes(child)
    elif isinstance(tree, list):
        for child in tree:
            yield from nodes(child)


def body(contract, name):
    key = f'contracts/statoblast/{contract}.sol'
    function, = (n for n in nodes(ast[key]['ast']) if n.get('nodeType') == 'FunctionDefinition'
                 and n['name'] == name and n.get('body'))
    start, size, _ = map(int, function['body']['src'].split(':'))
    return ' '.join(sources[key].encode()[start:start + size].decode().split())


def ordered(text, *clauses):
    for clause in clauses:
        _, found, text = text.partition(clause)
        if not found:
            raise SystemExit(f'Missing source clause: {clause}')


book = 'SecurityPoolSettlementBook'
state = 'SecurityPoolSettlementState'
purchase = 'SecurityPoolPurchase'
writes = []
for key, data in ast.items():
    if not key.startswith('contracts/statoblast/') or '/openOracle/' in key:
        continue
    for func in nodes(data['ast']):
        if func.get('nodeType') != 'FunctionDefinition':
            continue
        for n in nodes(func.get('body')):
            if n.get('nodeType') != 'Assignment':
                continue
            lhs = n['leftHandSide']
            if lhs.get('memberName') == 'feePrincipalAttoEth' or lhs.get('baseExpression', {}).get('name') == 'questionStates':
                writes.append((Path(key).stem, func['name']))
expected = [(book, 'mint'), (book, 'redeem'), ('SecurityPoolSettlementPricing', 'question'),
            (state, 'writeQuestion')]
if sorted(writes) != sorted(expected):
    raise SystemExit(f'Unexpected principal or snapshot assignments: {writes}')
ordered(body(book, 'mint'), 'state.feePrincipalAttoEth += SettlementMath.principal(',
        'require(state.feePrincipalAttoEth < AMOUNT_BOUND,', '_storeQuestion(')
ordered(body(book, 'redeem'), 'outcomeShares > 0 && outcomeShares <= state.outcomeSupplyAttoShares',
        'state.feePrincipalAttoEth = Math.mulDiv(state.feePrincipalAttoEth, state.outcomeSupplyAttoShares - outcomeShares, state.outcomeSupplyAttoShares, Math.Rounding.Ceil);', '_storeQuestion(')
ordered(body(state, 'writeQuestion'), 'uint64 stateId = ++lastQuestionStateId;',
        'questionStates[stateId] = StoredQuestionState({question: state,')
ordered(body(book, 'scaledQuestion'), 'questionStates[uint64(questionMap.get(book.questionRoot, questionId))]',
        'state = _materializeFees(book, stored.question);')
ordered(body(purchase, 'feeStream'), 'book.scaledQuestion(bookId, questionId)',
        '_periodFee(question.feePrincipalAttoEth, root.annualFeeBps(), 1)',
        'book.normalizeFeeStream(uint128(calculated),')
ordered(body(book, 'normalizeFeeStream'), 'if (rate == 0) return (0, 0);',
        'if (last <= clock) return (0, 0);', 'return (rate, uint48(last));')
ordered(body(purchase, '_periodFee'), 'Math.mulDiv(principal, annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil)')
ordered(body(purchase, 'purchaseQuote'), 'Math.max(root.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal),')
ordered(body('SecurityPool', ''), 'config.annualFeeBps <= 10_000', 'annualFeeBps = config.annualFeeBps;')
ordered(sources['contracts/statoblast/SecurityPoolUtils.sol'], 'BPS_DENOMINATOR = 10_000;')
ordered(sources['contracts/statoblast/SecurityPoolSettlementPricing.sol'], 'AMOUNT_BOUND = 1 << 128;')
math = 'SecurityPoolSettlementMath'
ordered(sources[f'contracts/statoblast/{math}.sol'], 'SCALE = 1e9;')
ordered(body('SecurityPoolSettlementPricing', 'quoteMintPrincipal'),
        'uint256 increment = SettlementMath.principal(', 'book.units == 0 ? cashAttoEth',
        'SettlementMath.rawValue(increment, _netCash(bookId, book), book.units, Math.Rounding.Ceil)')
ordered(body(math, 'rawValue'), 'weight == 0 || units == 0 ? 0 : Math.mulDiv(weight, net, units * SCALE, rounding)')
ordered(body(math, 'scaledValue'), 'weight == 0 || units == 0 ? 0 : Math.mulDiv(weight, net, units)')
ordered(body(math, 'feeCash'), 'scaledValue(fees, net, units) + remainder',
        'return (earned / SCALE, earned % SCALE);')
ordered(body('SecurityPoolSettlementPricing', '_chargeFees'),
        'SettlementMath.feeCash(units, _netCash(bookId, book), book.units, feeRemainders[bookId])',
        'book.units -= units;', 'feeRemainders[bookId] = remainder;',
        '_escrowFees(bookId, book, cashAttoEth);')
ordered(body(book, '_accrueFees'), '_chargeFees(bookId, book, _feeIntegral(book, nextFeeTime) - _feeIntegral(book, previousFeeTime));')
streams = 'SecurityPoolCapitalFeeStreams'
ordered(body(streams, 'addStream'), 'uint48 end = releasedThrough + rewardDuration;',
        'ethRateNumerator: previous.ethRateNumerator + ethAmount,',
        'lastEthIntegralNumerator += ethAmount * releasedThrough;')
ordered(body(streams, '_preview'), '(_integral(until, expiredId) - lastEthIntegralNumerator) / rewardDuration')
ordered(body(streams, 'release'), '_preview(until)', 'lastEthIntegralNumerator += ethAmount * rewardDuration;')
if 'version 4.36.0,' not in subprocess.check_output([args.lean, '--version'], text=True):
    raise SystemExit('Expected Lean 4.36.0')
with TemporaryDirectory() as tmp:
    work = Path(tmp)
    shutil.copyfile(here.parent / 'Current/PeriodFee.lean', work / 'PeriodFee.lean')
    env = dict(os.environ, LEAN_PATH=str(work))
    lean = [args.lean, '-DwarningAsError=true']
    subprocess.run([*lean, '-o', 'PeriodFee.olean', 'PeriodFee.lean'], cwd=work, env=env, check=True)
    reports = ''
    for name in ('HoldingRate', 'ReleaseBound'):
        shutil.copyfile(here / f'{name}.lean', work / f'{name}.lean')
        reports += subprocess.check_output([*lean, '-o', f'{name}.olean', f'{name}.lean'],
                                           cwd=work, env=env, text=True)
    if reports != (here / 'axioms.txt').read_text():
        raise SystemExit(f'Unexpected axiom report:\n{reports}')
    print(reports, end='')
