"""Replay the source-bound INV-61 checkpoint projection with native Lean and solc."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory, gettempdir
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
BASE = '0074213168624d703af58bceadf2f2a096f6149b'
CLAUSE = (
    'If a fixed collateral fee award goes to the aggregate auction position before any further winning bid '
    'is claimed, the <em>individual</em> amounts that belong to each winning bid are independent of the order '
    'in which bids are claimed. Each matches the preview taken before that bid is claimed. '
    'Later fee accrual changes the set of eligible owners and begins a new comparison.'
)
ANCHORS = {
    'CapitalLedger': {
        '_checkpointAccounting': (
            'if (importing) return;', 'if (checkpointing) return;', 'checkpointing = true;',
            'checkpointCapitalFees(universeId(), uint48(Math.min(effectiveTime(), priceValidUntil)))',
            '_creditEarnings(feeStreams.checkpoint() + resolutionFeeStreams.checkpoint());',
            'checkpointing = false;',
        ),
        '_creditEarnings': ('if (ethAmount == 0) return;',
                            'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);'),
        'creditDeferredTimedFees': ('pendingServiceCash += cash;', '_creditEarnings(cash);'),
        'synchronizeDemand': ('require(demand <= demandAttoEth,', 'demandAttoEth = demand;'),
    },
    'Services': {
        'checkpointCapitalFees': (
            'if (!isSealed)', 'if (through < capital.effectiveTime() && feesEnabled[universeId])',
            'settlement.setFeesEnabled(', '_creditUniverse(universeId, stoppedFees, stoppedDemand);',
            'settlement.checkpointUniverse(universeId, nowTime)', '_creditUniverse(universeId, fees, demand);',
        ),
        '_creditUniverse': ('if (fees != 0) _creditTimedFees(capital, fees);', 'capital.synchronizeDemand(demand);'),
        '_creditTimedFees': ('pendingCapitalCash[address(capital)] += amount;', 'capital.creditDeferredTimedFees(amount);'),
    },
    'CapitalFeeStreams': {
        'checkpoint': ('if (block.timestamp > releasedThrough) return release(CheckedCast.toUint48(block.timestamp));',),
        'release': ('(ethAmount, expiredId) = _preview(until);', 'outstandingEth -= ethAmount;',
                    'releasedThrough = until;'),
    },
    'CommitmentIndex': {
        'accountOf': ('if (position.node == 0) return account;', '_preview(position.node)', 'account.ethFees = ethFees;'),
        'creditProportionalFees': (
            'acceptedPrice == 0 ? 0 : eligibleCommitment(acceptedPrice)',
            'total == 0 ? 0 : Math.mulDiv(ethAmount, eligible, total)',
            'if (eligible != 0)', '_creditFees(acceptedPrice, eligible, assignedEth);',
        ),
        '_creditFees': (
            '[roots[0], _currentRoot(), roots[nextBatch]]', 'if (eligible == 0) continue;',
            'Math.mulDiv(ethAmount, eligible, total)', '_credit(root, acceptedPrice, eligible, ethPart);',
            'total -= eligible;', 'ethAmount -= ethPart;',
        ),
    },
    'CommitmentTree': {
        '_credit': (
            'if (node.price >= price)', '_addFees(node, ethAmount);', 'if (nodes[node.right].price < price)',
            'Math.mulDiv(ethAmount, right.commitment, eligible)', '_addFees(right, ethPart);',
            'eligible -= right.commitment;', 'ethAmount -= ethPart;',
        ),
        '_addFees': ('uint256(node.ethFees) + ethAmount', 'require(ethTotal <= type(uint128).max,',
                     'node.ethFees = uint128(ethTotal);'),
    },
    'CapitalRepairAuctionDelegate': {
        'previewRepairAuctionPositions': (
            'auction.bidPosition(bidIds[slot])', 'host.repairAuctionBidClaimed(bidIds[slot])',
            'if (address(adapter) != address(auction) || bid.filledLots == 0) continue;',
            'if (result.claimed) continue;', 'index.accountOf(cohortId)',
            'result.earnedAttoEth = auction.previewBidFees(bidIds[slot], aggregate.ethFees);',
        ),
    },
}


def pinned(path):
    relative = path.relative_to(REPO).as_posix()
    contents = path.read_bytes()
    if not PR3.matches(relative, subprocess.check_output(['git', 'cat-file', 'blob', f'{BASE}:{relative}'], cwd=REPO),
                       contents):
        raise SystemExit(f'Input drift: {relative}')
    return contents


def load(path):
    pinned(path)
    spec = importlib.util.spec_from_file_location(path.parent.name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind_checkpoint(solc):
    root = REPO / 'solidity'
    prefix = 'contracts/statoblast/'
    sources = {
        file.relative_to(root).as_posix(): {'content': pinned(file).decode()}
        for file in sorted((root / 'contracts').rglob('*.sol'))
        if '/test/' not in file.as_posix()
    }
    # The exact-pragmas in these imported interfaces and oracle are normalized
    # only in compiler input. No normalized body is used as a proof anchor.
    for name in ('OpenOracle.sol', 'interfaces/ISignatureTransfer.sol', 'libraries/Errors.sol'):
        path = prefix + 'openOracle/' + name
        sources[path]['content'] = sources[path]['content'].replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'remappings': [f'@openzeppelin/={prefix}openOracle/openzeppelin/'],
                     'outputSelection': {
            f'{prefix}SecurityPool{contract}.sol': {'': ['ast']} for contract in ANCHORS
        }},
    }
    output = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    for contract, functions in ANCHORS.items():
        name = f'SecurityPool{contract}'
        file = f'{prefix}{name}.sol'
        definition, = (node for node in output['sources'][file]['ast']['nodes']
                       if node.get('name') == name)
        for function, sequence in functions.items():
            body, = (node['body'] for node in definition['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == function)
            start, size, _ = map(int, body['src'].split(':'))
            source = sources[file]['content'].encode()[start:start + size].decode()
            rest = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())
            for anchor in sequence:
                _, found, rest = rest.partition(anchor)
                if not found:
                    raise SystemExit(f'Missing {name}.{function}: {anchor}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    lean, solc = (Path(shutil.which(exe) or exe).resolve() for exe in (args.lean, args.solc))
    catalogue = pinned(REPO / 'docs/reference/invariants.html').decode()
    clauses = re.findall(r'id="inv-61".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    if [' '.join(clause.split()) for clause in clauses] != [CLAUSE]:
        raise SystemExit('INV-61 clause drift')

    delivery_dir = FORMAL / 'inv22/Delivery'
    delivery = load(delivery_dir / 'replay.py')
    delivery.BASE = BASE
    delivery.require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True),
                     'Expected Lean 4.36.0')
    delivery.require('Version: 0.8.35+commit.47b9dedd.' in subprocess.check_output([solc, '--version'], text=True),
                     'Expected native solc 0.8.35')
    bind_checkpoint(solc)
    scratch = Path(gettempdir()).resolve()
    delivery.require(not scratch.is_relative_to(REPO), 'Temporary directory must be outside the repository')
    with TemporaryDirectory(prefix='inv61-checkpoint-', dir=scratch) as tmp:
        work = Path(tmp)
        p = delivery.bind(solc)
        # Reuse the published AST binder without invoking its historical replay.
        inv22 = load(FORMAL / 'inv22/replay.py')
        inv22.BASELINE = BASE
        pinned(FORMAL / 'inv62/replay.py')
        inv22.bind(work, solc)

        # The published arithmetic projection uses only these four definitions
        # from Inv62Words. Reuse its exact Nat operations without SolidCore.
        words = pinned(FORMAL / 'inv62/Inv62Words.lean').decode()
        ops = [line for line in words.splitlines() if re.match(r'(?:abbrev|def) (limit|add|mul|sub) ', line)]
        delivery.require(len(ops) == 4, 'Unexpected Inv62Words operations')
        ops[0] = 'def limit : Nat := 2^256'
        (work / 'Inv62Words.lean').write_text('import Std.Tactic\nnamespace Inv62\n' +
                                            '\n'.join(ops) + '\nend Inv62\n')

        # Replace two Mathlib tactics in the pinned proof with their core
        # classical argument. The theorem statements and definitions stay intact.
        inv62_proof = pinned(FORMAL / 'inv62/Inv62.lean').decode()
        # Both substitutions must apply; a silent no-op would compile the Mathlib tactics.
        for marker in ('    by_contra failure\n    push Not at failure',
                       '              Nat.not_lt_of_ge (failure (Nat.pos_of_ne_zero positive) distinct available)'):
            if inv62_proof.count(marker) != 1:
                raise SystemExit('Unexpected INV-62 proof shape for the core-tactic substitution')
        inv62_proof = inv62_proof.replace(
            '    by_contra failure\n    push Not at failure',
            '    apply Classical.byContradiction\n    intro failure',
        ).replace(
            '              Nat.not_lt_of_ge (failure (Nat.pos_of_ne_zero positive) distinct available)',
            '              fun fit => failure ⟨Nat.pos_of_ne_zero positive, distinct, available, fit⟩',
        )
        (work / 'Inv62.lean').write_text(inv62_proof)

        p.lines = ['import Inv22', 'namespace Delivery.Source', 'open Inv62']
        claim = p.statements('CapitalRepairAuctionDelegate', 'materializeBid')
        move = p.statements('CommitmentIndex', 'moveRepairAuctionShare')
        p.word('commitment', claim[17]['initialValue'], 'bid.filledLots', 'cohort.commitmentPerLot', '*')
        p.word('mergeCommitment', move[12]['falseBody']['statements'][8]['expression'],
               'to.commitment', 'commitment', '+')
        (work / 'DeliverySource.lean').write_text('\n'.join([*p.lines, 'end Delivery.Source', '']))
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        for relative, module in (
            ('inv61/Inv61.lean', 'Inv61'), ('inv61/ClaimOrder/Proof.lean', 'ClaimOrder'),
            ('inv22/IndexFees.lean', 'IndexFees'), ('inv22/Inv22.lean', 'Inv22'),
        ):
            (work / f'{module}.lean').write_bytes(pinned(FORMAL / relative))
        (work / 'Proof.lean').write_bytes(pinned(delivery_dir / 'Proof.lean'))
        shutil.copyfile(HERE / 'Proof.lean', work / 'Checkpoint.lean')
        for module in ('Inv61Source', 'Inv61', 'ClaimOrder', 'Inv62Words', 'Inv62Source', 'Inv62',
                       'Inv22Source', 'IndexFees', 'Inv22', 'DeliverySource', 'Proof', 'Checkpoint'):
            source = f'{module}.lean'
            # Print axiom names in full: Lean 4.36 shortens them under `open Classical`.
            result = subprocess.run([lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', f'{module}.olean', source],
                                    cwd=work, env=env, text=True, stdout=subprocess.PIPE)
            if result.returncode:
                raise SystemExit(result.stdout)
            for report in re.findall(r'depends on axioms: \[(.*?)\]', result.stdout):
                delivery.require(set(report.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'}, result.stdout)
            if module == 'Checkpoint':
                expected = {
                    'fixed_claim', 'two_orders', 'surviving_credit', 'later_claim', 'fixture',
                }
                reports = re.findall(r"^'Checkpoint\.(\w+)' ", result.stdout, re.M)
                delivery.require(len(reports) == len(expected) and set(reports) == expected,
                        f'Unexpected Checkpoint axiom reports: {result.stdout}')
                print(result.stdout, end='')
    print('INV-61 Checkpoint source binding and native Lean replay passed')


if __name__ == '__main__':
    main()
