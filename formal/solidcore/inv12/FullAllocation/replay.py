"""Replay the source-bound INV-12 frozen allocation proof."""

import argparse
import os
from pathlib import Path
import re
import runpy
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

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = '0d30b3e750296a8fffaa37781407a6829cfcaa63'
THEOREMS = {
    'root_inventory_weight', 'denominator', 'export_commitment',
    'export_removes_once', 'conservation', 'residual_membership', 'unique_exports', 'full_export_sum',
    'full_recovery', 'full_example', 'pending_example', 'empty_position_example',
}


def verify_published():
    for path in (HERE / 'published-inputs.txt').read_text(encoding='utf-8').splitlines():
        content = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=REPO)
        if not PR3.matches(path, content, (REPO / path).read_bytes()):
            raise SystemExit(f'Source or proof dependency differs from {BASELINE}: {path}')


def bind_export_paths():
    # The published-byte checks establish the source identity. These ordered
    # anchors make the additional projection points explicit.
    anchors = {
        ('CapitalLedger', 'freeze'): (
            'if (frozen) return;',
            '_checkpointAccounting();',
            '(frozenBackingAttoRep, frozenCommitmentAttoEth) = commitmentIndex.totals();',
            'frozen = true;',
        ),
        ('CapitalLedger', 'exportChoice'): ('abi.encodeCall(lifecycleDelegate.exportChoice, (owner))',),
        ('CommitmentIndex', 'totals'): (
            'nodes[roots[0]]', 'nodes[_currentRoot()]', 'nodes[roots[nextBatch]]',
            'active.commitment + current.commitment + next.commitment',
        ),
        ('CommitmentIndex', '_currentRoot'): ('currentBatch == 0 ? 0 : roots[currentBatch]',),
        ('CommitmentTree', '_refresh'): ('node.commitment = left.commitment + right.commitment;',),
        ('CapitalLifecycleDelegate', 'exportChoice'): (
            'require(frozen && !owners[owner].exported,',
            'require(owners[owner].unclaimedRepairAuctionBids == 0,',
            '_settleOwner(owner);',
            'uint96 id = account.positionId;',
            'if (id != 0)',
            'commitmentIndex.accountOf(id)',
            'rep: position.rep, commitment: position.commitment,',
            'remainingCommitment: position.remainingCommitment,',
            'owners[owner].exported = true;',
        ),
        ('CapitalState', '_settleOwner'): (
            'require(owner != address(repairAuctionCohort.adapter),',
            'if (id == 0) return;',
            'commitmentIndex.claim(id);',
            'account.freeAttoRep += rep;',
            'if (commitment == 0) account.positionId = 0;',
        ),
        ('CommitmentIndex', 'claim'): ('_touch(id);', 'if (!leaf.retired) commitment = leaf.commitment;'),
        ('CommitmentIndex', 'accountOf'): (
            'if (position.node == 0) return account;',
            'if (retired)', 'account.releasedRep = leaf.rep;',
            'account.rep = leaf.rep;', 'account.commitment = leaf.commitment;',
        ),
        ('CapitalLifecycleDelegate', 'importChoice'): ('require(position.commitment != 0 && position.rep != 0,',),
        ('CapitalRepairAuctionDelegate', 'materializeBid'): (
            'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
            'repairAuctionBidClaimed[bidId] = true;',
            'state.unclaimedRepairAuctionBids -= 1;',
            'if (bid.filledLots == 0) return account.positionId;',
            'require(!state.exported,',
            'uint256 commitment = bid.filledLots * cohort.commitmentPerLot;',
            'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);',
        ),
        ('CommitmentIndex', 'moveRepairAuctionShare'): (
            'from.commitment -= commitment;',
            'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment,',
            'to.commitment += commitment;',
        ),
        ('CommitmentIndex', 'retire'): (
            '_detach(position.batch, position.node);',
            'leaf.retired = true;',
            'leaf.commitment = leaf.retainedCommitment;',
            '_reinsert(position);',
        ),
    }
    for (contract, function), clauses in anchors.items():
        path = REPO / f'solidity/contracts/statoblast/SecurityPool{contract}.sol'
        source = path.read_text(encoding='utf-8')
        match = re.search(rf'^\tfunction {function}\(.*?^\t}}', source, re.M | re.S)
        body = ' '.join(match.group().split()) if match else ''
        for clause in clauses:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'Missing source clause in {path.name}.{function}: {clause}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc = str(Path(shutil.which(args.solc) or args.solc).resolve())
    launcher = str(Path(shutil.which(args.lean) or args.lean).absolute())
    prefix = subprocess.check_output([launcher, '--print-prefix'], cwd=REPO, text=True).strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    verify_published()
    bind_export_paths()

    recovery = runpy.run_path(str(HERE.parent / 'RecoveryBoundary/replay.py'))
    with TemporaryDirectory(prefix='inv12-full-allocation-') as tmp:
        work = Path(tmp)
        recovery['replay'](solc, lean, work)
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        shutil.copyfile(HERE / 'FullAllocation.lean', work / 'FullAllocation.lean')
        result = subprocess.run(
            [lean, '-DwarningAsError=true', 'FullAllocation.lean'], cwd=work, env=env,
            text=True, stdout=subprocess.PIPE,
        )
        print(result.stdout, end='')
        if result.returncode:
            raise SystemExit('Full allocation Lean check failed')
        audit = recovery['audit']
        audit.__globals__['THEOREMS'] = THEOREMS
        audit.__globals__['NAMESPACE'] = 'Inv12.FullAllocation'
        audit(result.stdout)
    print('INV-12 full allocation source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
