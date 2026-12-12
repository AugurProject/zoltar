"""Replay only the ClaimHistory source checks, proofs and focused examples."""
import argparse
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
CATALOGUE = (
    'For eligible recovery questions at a fixed source snapshot, neutral cash <code>N</code>, '
    'total units <code>U&gt;0</code>, question units <code>uᵢ</code>, supply <code>sᵢ&gt;0</code> '
    'and cumulative recovered shares <code>xᵢ</code>, total cash paid from zero recovered shares '
    'equals <code>⌊N × Σ ⌊uᵢ × xᵢ / sᵢ⌋ / U⌋</code>. Splitting or reordering claims that end '
    'at the same vector leaves total payout unchanged. Individual claimants may receive different '
    'rounding units.'
)

# The parent checker covers the typed public entry, all _recordRecovery
# statements, cumulativeShare's declarations and checked arithmetic, and pins
# the transitive sources. These anchors bind the additional read/effect model.
BOUNDARIES = {
    'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol': {
        'getForkChoiceDeadline': (
            'if (forkTime == 0 || !clock.ready) return 0',
            'return Math.max(forkTime, clock.wallAnchor) + FORK_CHOICE_TIME',
        ),
        '_freeze': (
            'if (fork.frozen) return',
            '(fork.cash, fork.units) = securityPool().settlement().sealUniverse',
            'fork.frozen = true',
        ),
        'choose': (
            'block.timestamp < _choiceDeadline(source)',
            'fork.assignedCash += branch.parentCash - previousCash',
        ),
        '_recoveryQuestion': (
            'if (!fork.recoveryFunded)',
            'fork.recoveryFunded = true',
            'fork.neutralCash = fork.cash - fork.assignedCash',
            'if (fork.neutralCash != 0) settlement.withdrawForkRecoveryCash(source, fork.neutralCash)',
            'uint64 bookId = settlement.bookIds(source)',
            '(question, ) = ledger.scaledQuestion(bookId, questionId)',
            'ledger.hasLiveForkRecoveryRight(bookId, questionId, 0)',
        ),
    },
    'solidity/contracts/statoblast/SecurityPoolSettlement.sol': {
        'bookIds': ('return universes[universeId].bookId',),
        'sealUniverse': (
            'ledger.sealForFork(bookId, timestamp)',
            'cashAttoEth = _collectFees(universeId, bookId).demandAttoEth',
            'units = ledger.scaledUnits(bookId)',
        ),
        'withdrawForkRecoveryCash': (
            'cashAttoEth <= universes[universeId].availableForkCashAttoEth',
            'universes[universeId].availableForkCashAttoEth -= cashAttoEth',
            'Collateral.send(collateralToken(), msg.sender, cashAttoEth)',
        ),
    },
    'solidity/contracts/statoblast/SecurityPoolSettlementBook.sol': {
        'sealForFork': ('_freezeMatured(bookId, book, securityPoolTimestamp, false)', 'book.isSealed = true'),
        'scaledQuestion': (
            'questionMap.get(book.questionRoot, questionId)',
            '_materializeFees(book, stored.question)',
            '_frozenBookId(book, stored)',
        ),
        'hasLiveForkRecoveryRight': (
            'scaledQuestion(bookId, questionId)',
            'book.isSealed ? book.securityPoolTimestamp : forkTimestamp',
            'frozenBookId == 0 && state.outcomeSupplyAttoShares != 0 && '
            '(cutoff <= book.minimumFinalAfter || state.finalAfter == 0 || state.finalAfter >= cutoff)',
        ),
    },
    'solidity/contracts/statoblast/SecurityPool.sol': {
        'getQuestionLedger': (
            'pool = factory.getQuestionLedger(address(this), questionId, universeId)',
            'if (address(pool) != address(0)) return pool',
        ),
    },
    'solidity/contracts/statoblast/tokens/ShareToken.sol': {
        '_liveRecoveryAuthority': (
            'canonicalQuestionLedgerByUniverse[sourceUniverse]',
            'settlement.ledger().hasLiveForkRecoveryRight(settlement.bookIds(sourceUniverse), source.questionId(), securityPool.forkController().forkSecurityPoolTime(sourceUniverse))',
        ),
        'consumeSecurityPoolRecoveryCompleteSets': (
            'msg.sender == address(_requireSecurityPoolRecoverySource(sourceUniverse).forkController())',
            'amountAttoShares != 0',
            'outcome < Constants.NUM_OUTCOMES',
            '_spendSecurityPoolRecoveryRights(id, holder, amountAttoShares',
            'recoveredCompleteSetShares[sourceUniverse][holder] + amountAttoShares',
        ),
    },
    'solidity/contracts/SafeERC20Ops.sol': {
        'safeTransfer': ('_callOptionalReturn(token, abi.encodeCall(IERC20.transfer, (receiver, amount)))',),
        '_callOptionalReturn': (
            'address(token).code.length > 0',
            'address(token).call(callData)',
            'require(success,',
            'if (returnData.length > 0)',
            'abi.decode(returnData, (bool))',
        ),
    },
    'solidity/contracts/Collateral.sol': {
        'send': (
            'if (amount == 0) return',
            'uint256 beforeBalance = token.balanceOf(to)',
            'uint256 beforeSender = token.balanceOf(address(this))',
            'token.safeTransfer(to, amount)',
            'token.balanceOf(to) == beforeBalance + amount && token.balanceOf(address(this)) + amount == beforeSender',
        ),
    },
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_source(solc):
    text = (ROOT / 'docs/reference/invariants.html').read_text(encoding='utf-8')
    match = re.findall(r'id="inv-13".*?<div class="invariant-property">(.*?)</div>', text, re.S)
    require([' '.join(entry.split()) for entry in match] == [CATALOGUE], 'INV-13 catalogue changed')

    source_check = runpy.run_path(str(HERE.parent / 'check.py'))['source_check']
    checker = source_check.__globals__
    original_run = checker['run']
    typed = None

    def capture(args, **kwargs):
        nonlocal typed
        output = original_run(args, **kwargs)
        if args == [solc, '--standard-json']:
            typed = json.loads(output[output.index(b'{'):])['sources']
        return output

    # Use the existing typed binding at this task's pinned source revision.
    checker.update(BASELINE=BASELINE, run=capture)
    os.environ['SOLC'] = solc
    source_check()
    require(typed is not None, 'Expected native solc typed AST')
    for path, functions in BOUNDARIES.items():
        data = (ROOT / path).read_bytes()
        owner, = [node for node in typed[path]['ast']['nodes']
                  if node.get('name') == Path(path).stem and node['nodeType'] == 'ContractDefinition']
        for name, anchors in functions.items():
            fn, = [node for node in owner['nodes']
                   if node.get('name') == name and node['nodeType'] == 'FunctionDefinition']
            offset, length, _ = map(int, fn['body']['src'].split(':'))
            body = data[offset:offset + length].decode()
            body = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', body, flags=re.S).split())
            for anchor in anchors:
                _, found, body = body.partition(anchor)
                require(found, f'Missing typed source anchor {path}:{name}: {anchor}')
    print('INV-13 literal catalogue and additional read/effect bindings checked', flush=True)


def check_lean(lean):
    options = dict(text=True, timeout=90)
    version = subprocess.check_output([lean, '--version'], **options)
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0: {version}')
    print(version, end='', flush=True)
    with TemporaryDirectory(prefix='inv13-claim-history-') as build:
        env = dict(os.environ, LEAN_PATH=build)
        for directory, name in [(HERE.parent, 'FiniteClaims'), (HERE.parent, 'WordBounds'),
                                (HERE.parent, 'PublicRecovery'), (HERE, 'Execution'), (HERE, 'Examples')]:
            compiled = subprocess.run(
                [lean, '-DwarningAsError=true', '-DautoImplicit=false', '--threads=1',
                 '-o', str(Path(build) / f'{name}.olean'), f'{name}.lean'],
                cwd=directory, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **options)
            output = compiled.stdout
            print(output, end='')
            require(compiled.returncode == 0, f'Lean compilation failed in {name}')
            require('sorryAx' not in output, f'Admitted proof in {name}')
            if name == 'Execution':
                reports = dict(re.findall(
                    r"^'Inv13ClaimHistory\.(\w+)' depends on axioms: \[([^\]]*)\]$",
                    output, re.M))
                require(set(reports) == {'execute_observed', 'replay_observed', 'catalogue_of_history',
                                         'split_or_reorder', 'same_recovered_vector'},
                        f'Missing ClaimHistory theorem reports: {list(reports)}')
                for proof, axioms in reports.items():
                    require(set(axioms.split(', ')) <= {'propext', 'Quot.sound'},
                            f'Unexpected axioms in {proof}: {axioms}')
    print('INV-13 ClaimHistory proofs and focused examples checked')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default=os.environ.get('LEAN', 'lean'))
    parser.add_argument('--solc', default=os.environ.get('SOLC', 'solc'))
    args = parser.parse_args()
    lean = str(Path(shutil.which(args.lean) or args.lean).resolve())
    solc = str(Path(shutil.which(args.solc) or args.solc).resolve())
    version = subprocess.check_output([solc, '--version'], text=True, timeout=20)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Expected native solc 0.8.39: {version}')
    check_source(solc)
    check_lean(lean)


if __name__ == '__main__':
    main()
