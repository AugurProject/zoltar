#!/usr/bin/env python3
"""Replay INV-59 claim settlement with native Solidity and Lean compilers."""

import argparse
from contextlib import redirect_stdout
import io
import importlib.util
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
sys.path.insert(0, str(HERE.parent))
from replay import REPO, Source, compile_sources, project, require, run

BASE = 'f5c67d2133ab35c577a0677bf2836e6d10301af3'


def pin(path):
    name = path.relative_to(REPO)
    data = run('git', 'show', f'{BASE}:{name}')
    actual = path.read_bytes()
    # A proof refactored after this baseline compiles as the pinned historical proof.
    historical = PR3.historical_source(name, data, actual, REPO)
    if historical is not None:
        return historical
    require(PR3.matches(name, data, actual, REPO), f'Changed reviewed input: {name}')
    return actual


def load(path):
    pin(path)
    spec = importlib.util.spec_from_file_location(path.parent.name + '_binding', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_order(source, contract, function, anchors):
    body = source.member(contract, function)['body']
    rest = ' '.join(source.text(body).split())
    for anchor in anchors:
        _, found, rest = rest.partition(anchor)
        require(found, f'Missing ordered {contract}.{function} statement: {anchor}')


# Every local root must have precisely the recorded standard axioms.
LOCAL_AXIOMS = {
    'ClaimSettlement': {
        'touch_preserves_effective': '', 'pathLeaf_in_book': '', 'touched_leaf_fee': 'quot',
        'retained_frames': '', 'prepare_reads': 'classical', 'prepared_touch_word': 'classical',
        'settlement_writes': 'quot', 'settlement_amount': 'quot', 'payout_amount': 'classical',
        'payout_frames': 'quot', 'read_after_checkpoint': 'classical', 'installed_claim': 'classical',
    },
    'ClaimExamples': {
        'initial_allocation': '', 'branches': '', 'rejected_settlement': '', 'installed': 'classical', 'addressed': '',
        'synthetic_already_claimed': '', 'live_touch_application': 'classical',
        'detached_touch_application': 'classical', 'public_application': 'classical',
        'failed_delivery_application': 'classical',
    },
}
AXIOM_SETS = {
    '': {'propext'},
    'quot': {'propext', 'Quot.sound'},
    'classical': {'propext', 'Classical.choice', 'Quot.sound'},
}


def check_tree(source):
    tree = 'SecurityPoolCommitmentTree'
    check_order(source, tree, '_detach', [
        'if (parent == 0)', 'roots[batch] = 0;',
        '_attach(batch, grandparent, parent, sibling);', 'nodes[leafId].parent = 0;',
    ])
    check_order(source, tree, '_touch', [
        'uint256 cursor = positions[id].node;', "require(cursor != 0, 'Unknown commitment position');",
        'while (nodes[cursor].parent != 0)', 'cursor = nodes[cursor].parent;',
        'path[depth++] = cursor;', 'while (depth != 0) _push(path[--depth]);',
    ])
    check_order(source, tree, '_push', [
        'Node storage left = nodes[node.left];', 'Node storage right = nodes[node.right];',
        'Math.mulDiv(node.ethFees, left.commitment, node.commitment);',
        '_addFees(left, ethAmount);', '_addFees(right, node.ethFees - ethAmount);', 'node.ethFees = 0;',
    ])
    check_order(source, tree, '_preview', [
        'ethFees += node.ethFees;', 'Math.mulDiv(ethFees, nodes[node.left].commitment, node.commitment);',
        'ethFees = child == node.left ? leftEth : ethFees - leftEth;',
    ])
    check_order(source, tree, '_credit', [
        'if (node.price >= price)', '_addFees(node, ethAmount);',
        'Math.mulDiv(ethAmount, right.commitment, eligible);', '_addFees(right, ethPart);',
        'eligible -= right.commitment;', 'ethAmount -= ethPart;',
    ])
    index = 'SecurityPoolCommitmentIndex'
    check_order(source, index, '_create', [
        'id = ++lastPositionId;', 'uint256 node = ++lastNode;',
        'positions[id] = Position(', 'node: node', '_insert(batch, node);',
    ])
    check_order(source, tree, '_insert', [
        'if (cursor == 0)', 'roots[batch] = leafId;', 'return;', 'uint256 branch = ++lastNode;',
        '_attach(batch, parent, cursor, branch);',
    ])
    check_order(source, index, 'retire', [
        '_touch(id);', '_detach(position.batch, position.node);',
        'if (leaf.retainedCommitment == 0)', 'leaf.retired = true;', '_reinsert(position);',
    ])
    check_order(source, index, '_creditFees', [
        '[roots[0], _currentRoot(), roots[nextBatch]]', '_eligibleAmount(root, acceptedPrice, false);',
        '_credit(root, acceptedPrice, eligible, ethPart);',
    ])
    check_order(source, index, 'claim', [
        '_touch(id);', 'if (leaf.retired && !position.retiredRepClaimed)',
        'releasedRep = leaf.rep;', 'position.retiredRepClaimed = true;',
        'ethFees = leaf.ethFees;', 'leaf.ethFees = 0;', 'if (!leaf.retired) commitment = leaf.commitment;',
    ])
    check_order(source, index, 'creditProportionalFees', [
        'eligibleCommitment(acceptedPrice);', 'Math.mulDiv(ethAmount, eligible, total);',
        '_creditFees(acceptedPrice, eligible, assignedEth);', 'return ethAmount - assignedEth;',
    ])
    source.body(index, 'operational', ["require(!importsOpen, 'Commitment imports are open')", '_'])


def check_settlement(source):
    check_order(source, 'SecurityPoolCapitalState', '_settleOwner', [
        "require(owner != address(repairAuctionCohort.adapter)",
        'uint96 id = account.positionId;', 'if (id == 0) return;', 'commitmentIndex.claim(id);',
        'account.freeAttoRep += rep;', 'totalFreeAttoRep += rep;', 'retirementCashAttoRep -= rep;',
        'account.feesAttoEth += ethFees;', 'if (commitment == 0) account.positionId = 0;',
    ])
    check_order(source, 'SecurityPoolCapitalLifecycleDelegate', 'claimEarnings', [
        '_settleOwner(_capitalOwner());', 'uint256 ethAmount = owner.feesAttoEth;',
        'owner.feesAttoEth = 0;', '_sendCollateral(recipient, ethAmount);',
    ])


def check_checkpoint(source):
    services = 'SecurityPoolServices'
    settlement = 'SecurityPoolSettlement'
    check_order(source, services, 'checkpointCapitalFees', [
        'root.capitalLedger(universeId)', 'require(msg.sender == address(capital)',
        'if (!isSealed)', 'setFeesEnabled(universeId, false,',
        '_creditUniverse(universeId, stoppedFees, stoppedDemand);',
        'checkpointUniverse(universeId, nowTime);', '_creditUniverse(universeId, fees, demand);',
    ])
    check_order(source, settlement, '_collectFees', [
        'ledger.totals(bookId)', 'if (feesAttoEth == 0) return snapshot;',
        'ledger.collectFees(bookId, feesAttoEth);', 'pendingServiceFees += feesAttoEth;',
        'snapshot.earnedFeesAttoEth = feesAttoEth;',
    ])
    for function, first in [('setFeesEnabled', 'ledger.setFeeAccrualEnabled'),
                            ('checkpointUniverse', 'ledger.checkpointFees')]:
        check_order(source, settlement, function, [first, '_collectFees(bookId)'])
    source.body(services, '_creditTimedFees', [
        'pendingCapitalCash[address(capital)] += amount', 'capital.creditDeferredTimedFees(amount)',
    ])
    source.body(services, '_creditUniverse', [
        'SecurityPoolCapitalLedger capital = ISecurityPoolServiceRoot(securityPool).capitalLedger(universeId)',
        'if (fees != 0) _creditTimedFees(capital, fees);',
        'capital.synchronizeDemand(demand)',
    ])
    ledger = 'SecurityPoolCapitalLedger'
    source.body(ledger, 'creditDeferredTimedFees', [
        'pendingServiceCash += cash', '_creditEarnings(cash)',
    ], ('onlyServices',))
    source.body(ledger, '_creditEarnings', [
        'if (ethAmount == 0) return;',
        'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount)',
    ])
    source.body(ledger, 'nonReentrant', [
        '_requireInitialized()', "require(!entered, 'Capital operation active')",
        'entered = true', '_', 'entered = false',
    ])
    source.body('SecurityPoolCapitalModule', 'onlyCapitalLedger', [
        "require(msg.sender == capitalLedger(), 'Only capital ledger')", '_',
    ])
    source.body('SecurityPoolCommitmentTree', '_addFees', [
        'uint256 ethTotal = uint256(node.ethFees) + ethAmount',
        "require(ethTotal <= type(uint128).max, 'Fee budget exceeds token domain')",
        'node.ethFees = uint128(ethTotal)',
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    lean, solc = (str(Path(shutil.which(exe) or exe).resolve()) for exe in (args.lean, args.solc))
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    version = run(solc, '--version')
    require(b'Version: 0.8.35+commit.47b9dedd.' in version and b'Emscripten' not in version,
            'Expected native solc 0.8.35')
    compile_sources.__globals__['BASELINE'] = BASE
    pin(HERE.parent / 'replay.py')
    pin(REPO / 'bun.lock')
    pin(REPO / 'tooling/contracts/uniswap-deployment.mts')
    sources, output = compile_sources(solc)
    source = Source(sources, output)
    burn = project(source)
    install = load(HERE.parent / 'Installation/replay.py')
    install.check_installation(source)
    load(HERE.parent / 'Payout/replay.py').check_owner(source)
    load(HERE.parent / 'EntryReads/replay.py').check_entries(source)
    delivery = load(HERE.parent / 'CanonicalDelivery/replay.py')
    delivery.check_balance_calls(source)
    delivery.check_installation_edges(source)
    weth = load(FORMAL / 'inv58/CanonicalWithdrawal/replay.py')
    pin(FORMAL / 'inv58/Withdrawal/replay.py')
    weth.check_weth(weth.withdrawal_dependency(), solc)
    weth_runtime = install.compiled_weth(solc, sources)
    check_checkpoint(source)
    check_tree(source)
    check_settlement(source)
    print('PASS: typed checkpoint, touch and claim source projection')

    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((HERE.parent, 'Base'), (HERE.parent / 'Payout', ''))
        for module in ('Model', 'Source', 'Proof')
    }
    modules.update({name: FORMAL / path for name, path in [
        ('ServiceWrites', 'inv59/ServiceWrites/ServiceWrites.lean'),
        ('Inv58', 'inv58/Inv58.lean'), ('Accounting', 'inv58/Withdrawal/Accounting.lean'),
        ('Canonical', 'inv58/CanonicalWithdrawal/Canonical.lean'),
        ('Delivery', 'inv59/CanonicalDelivery/Delivery.lean'), ('EntryReads', 'inv59/EntryReads/EntryReads.lean'),
        ('Installation', 'inv59/Installation/Installation.lean'),
        ('Inv39History', 'inv39/Inv39History.lean'), ('Inv39Balances', 'inv39/Inv39Balances.lean'),
        ('Inv39CurrentProof', 'inv39/Current/Proof.lean'), ('FactoryHistory', 'inv39/FactoryHistory/FactoryHistory.lean'),
        ('Inv64', 'inv64/Inv64.lean'), ('CanonicalRescue', 'inv64/CanonicalRescue/CanonicalRescue.lean'),
        ('SupplyHistory', 'inv64/SupplyHistory/SupplyHistory.lean'), ('DepositRead', 'inv64/DepositRead/DepositRead.lean'),
        ('Inv61', 'inv61/Inv61.lean'), ('IndexFees', 'inv22/IndexFees.lean'),
    ]})
    audit = load(HERE.parent / 'ServiceWrites/replay.py')
    with TemporaryDirectory(prefix='inv59-claim-settlement-') as tmp:
        work = Path(tmp)
        catalogue = FORMAL / 'inv39/FactoryHistory/check_catalogue.py'
        pin(catalogue)
        pin(FORMAL / 'inv39/Current/bind.py')
        pin(FORMAL / 'inv39/Current/sources.sha256')
        print(run(sys.executable, '-B', str(catalogue), solc, str(work / 'Inv39CurrentSource.lean'),
                  str(work / 'FactoryCatalogue.lean')).decode(), end='')
        rescue = FORMAL / 'inv64/CanonicalRescue/bind.py'
        pin(rescue)
        pin(FORMAL / 'inv64/bind-source.py')
        pin(rescue.with_name('baseline.sha256'))
        (work / 'Inv64Source.lean').write_bytes(run(sys.executable, '-B', str(rescue), solc))
        partition = FORMAL / 'inv61/bind-source.py'
        pin(partition)
        (work / 'Inv61Source.lean').write_bytes(run(sys.executable, '-B', str(partition), str(REPO)))
        (work / 'WethRuntime.lean').write_text(
            f'namespace Inv59Installation\ndef compiledWeth : String := "{weth_runtime}"\n'
            'end Inv59Installation\n')
        generated = ('Inv39CurrentSource', 'FactoryCatalogue', 'Inv64Source', 'Inv61Source', 'WethRuntime')
        local = LOCAL_AXIOMS
        for module, path in modules.items():
            content = pin(path).decode().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            (work / f'{module}.lean').write_text(content)
        for module in local:
            content = (HERE / f'{module}.lean').read_text()
            roots = re.findall(r'^#print axioms ([\w.]+)$', content, re.M)
            declarations = re.findall(r'^(?:private )?(?:theorem|lemma) (\w+)', content, re.M)
            require(sorted(roots) == sorted(declarations) == sorted(local[module]),
                    f'Unexpected theorem inventory in {module}')
            (work / f'{module}.lean').write_text(content)
        count = sum(audit.compile_module(work, lean, module) for module in (*generated, *modules))
        for module, expected in local.items():
            reports = io.StringIO()
            with redirect_stdout(reports):
                count += audit.compile_module(work, lean, module)
            for line in reports.getvalue().splitlines():
                root, axioms = audit.REPORT.fullmatch(line).groups()
                actual = set(axioms.split(', ')) if axioms else set()
                require(actual == AXIOM_SETS[expected[root.rsplit('.', 1)[-1]]],
                        f'Changed exact axiom set: {line}')
            print(reports.getvalue(), end='')
    print(f'PASS: INV-59 ClaimSettlement with {count} audited reports at {BASE}')


if __name__ == '__main__':
    main()
