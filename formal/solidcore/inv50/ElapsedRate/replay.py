"""Bind purchase and holding units, clock and release math, then replay elapsed-rate theorems."""
import argparse
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

here = Path(__file__).resolve().parent
repo = here.parents[3]
base = 'bd53210dd06b892dc9bcf89272396a294744e0a6'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--solc', required=True)
parser.add_argument('--lean', required=True)
args = parser.parse_args()
spec = importlib.util.spec_from_file_location('compiler', here.parents[1] / 'inv64/bind-source.py')
compiler = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compiler)
compiler.BASELINE = base
sources, compiled = compiler.compile_sources(repo, args.solc)


def ordered(text, *pieces):
    tail = ' '.join(text.split())
    for piece in pieces:
        _, found, tail = tail.partition(piece)
        if not found:
            raise SystemExit(f'Missing source clause: {piece}')


def body(contract, name):
    key = f'contracts/statoblast/{contract}.sol'
    ast = compiled[key]['ast']
    c, = [n for n in ast['nodes'] if n['nodeType'] == 'ContractDefinition' and n['name'] == contract]
    fn, = [n for n in c['nodes'] if n['nodeType'] == 'FunctionDefinition' and n['name'] == name]
    start, size, _ = map(int, fn['body']['src'].split(':'))
    return sources[key].encode()[start:start + size].decode()


def pinned(path):
    data = (repo / path).read_bytes()
    if not PR3.matches(path, subprocess.check_output(['git', 'show', base + ':' + path], cwd=repo), data):
        raise SystemExit(f'{path} differs from {base}')
    return data.decode()


clause = pinned('docs/reference/invariants.html').split('<summary><code>INV-50</code>', 1)[1].split('</details>', 1)[0]
ordered(clause, 'The fee vests over the same period, so above the minimum it never pays providers faster than the holding rate on that principal.')
ordered(pinned('docs/reference/contract-inventory.html'), 'both in seconds.',
        'fee rate to raw cash multiplied by <code>UNIT_SCALE</code> per second.')
ordered(pinned('docs/explanation/fees.html'), 'below one raw token unit per second.',
        'linear component rounds upward, adding less than one raw collateral unit')
purchase = 'SecurityPoolPurchase'
pool = 'SecurityPool'
streams = 'SecurityPoolCapitalFeeStreams'
ordered(body(purchase, 'purchaseQuote'), 'Math.max(root.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal), root.annualFeeBps(), root.purchaseFeePeriod()))')
ordered(body(purchase, '_periodFee'), 'annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil')
ordered(body(pool, ''), 'config.purchaseFeePeriod >= MINIMUM_PURCHASE_FEE_PERIOD',
        'config.purchaseFeePeriod <= MAXIMUM_FEE_PERIOD', 'purchaseFeePeriod = config.purchaseFeePeriod;')
ordered(sources['contracts/statoblast/SecurityPoolUtils.sol'], 'BPS_DENOMINATOR = 10_000;')
ordered(sources['contracts/statoblast/SecurityPoolSettlementMath.sol'], 'SCALE = 1e9;')
ordered(sources['contracts/statoblast/SecurityPool.sol'], 'deployers.fees.create(address(capital), purchaseFeePeriod)')
ordered(body(purchase, 'feeStream'), 'book.scaledQuestion(bookId, questionId)',
        '_periodFee(question.feePrincipalAttoEth, root.annualFeeBps(), 1)', 'book.normalizeFeeStream(')
ordered(body('SecurityPoolSettlementPricing', 'question'),
        'state.feeRateAttoEthPerSecond = SettlementMath.scaledValue(state.feeRateAttoEthPerSecond, net, units);')
ordered(body(streams, 'initialize'), 'rewardDuration = vestingDuration;', 'releasedThrough = CheckedCast.toUint48(block.timestamp);')
ordered(body(streams, 'addStream'), 'releasedThrough == block.timestamp', 'uint48 end = releasedThrough + rewardDuration;',
        'ethRateNumerator: previous.ethRateNumerator + ethAmount,',
        'ethIntegralNumerator: previous.ethIntegralNumerator + ethAmount * end', 'lastEthIntegralNumerator += ethAmount * releasedThrough;')
ordered(body(streams, '_preview'), '(_integral(until, expiredId) - lastEthIntegralNumerator) / rewardDuration')
ordered(body(streams, 'release'), '_preview(until)', 'lastEthIntegralNumerator += ethAmount * rewardDuration;')
ordered(sources['contracts/statoblast/SecurityPoolCapitalLedger.sol'], '_creditEarnings(feeStreams.checkpoint() + resolutionFeeStreams.checkpoint());',
        'feeStreams.addStream(cash);')
ordered(body(pool, ''), 'config.annualFeeBps <= 10_000', 'config.minimumOutcomeRate >= MINIMUM_OUTCOME_RATE',
        'config.minimumOutcomeRate <= 1e18')
ordered(sources['contracts/statoblast/SecurityPool.sol'], 'MINIMUM_OUTCOME_RATE = 1e15;')
ordered(body('SecurityPoolSettlementBook', 'normalizeFeeStream'), 'if (rate == 0) return (0, 0);',
        'Math.min(Math.min(end, FEE_END_LIMIT - 1), uint256(clock) + budget / rate)',
        'last -= last % feeEndGranularity;', 'if (last <= clock) return (0, 0);', 'return (rate, uint48(last));')
ordered(body('SecurityPoolSettlementPricing', 'quoteMintPrincipal'), 'book.units == 0 ? cashAttoEth')
ordered(body('SecurityPoolSettlementMath', 'feeCash'), 'scaledValue(fees, net, units) + remainder',
        'return (earned / SCALE, earned % SCALE);')
ordered(body('SecurityPoolCommitmentIndex', 'creditProportionalFees'),
        'uint256 assignedEth = total == 0 ? 0 : Math.mulDiv(ethAmount, eligible, total);',
        '_creditFees(acceptedPrice, eligible, assignedEth);')
ordered(body('SecurityPoolCommitmentIndex', '_creditFees'), 'uint256 ethPart = Math.mulDiv(ethAmount, eligible, total);',
        '_credit(root, acceptedPrice, eligible, ethPart);')
if 'version 4.36.0,' not in subprocess.check_output([args.lean, '--version'], text=True):
    raise SystemExit('Expected Lean 4.36.0')
with TemporaryDirectory() as tmp:
    work = Path(tmp)
    (work / 'PeriodFee.lean').write_text(pinned('formal/solidcore/inv50/Current/PeriodFee.lean'))
    for file in ('ElapsedRate.lean', 'SlotCertificate.lean'):
        shutil.copyfile(here / file, work / file)
    env = dict(os.environ, LEAN_PATH=tmp)
    env.pop('LEAN_SRC_PATH', None)
    local_reports = []
    for name in ('PeriodFee', 'ElapsedRate', 'SlotCertificate'):
        reports = subprocess.check_output([args.lean, '-DwarningAsError=true', '-o', name + '.olean', name + '.lean'],
                                          cwd=work, env=env, text=True)
        if name != 'PeriodFee':
            local_reports.append(reports)
    reports = ''.join(local_reports)
    if reports != (here / 'axioms.txt').read_text():
        raise SystemExit('Unexpected Lean axiom reports: ' + reports)
    print(reports, end='')
