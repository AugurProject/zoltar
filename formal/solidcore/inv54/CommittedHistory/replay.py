"""Rebuild and audit the focused INV-54 committed-history proof from published sources."""

from hashlib import sha256
import json
import os
import re
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV54 = HERE.parent
CORE = INV54.parent
INV18 = CORE / 'inv18'
BASELINE = 'df6eec285c595010382aa7bed1ec0fae2342bc06'
REPO = CORE.parents[1]
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'
PROOF_ROOTS = {
    'Inv18CommittedClose': {
        'Inv18.CommittedClose.invocation_operands',
        'Inv18.CommittedClose.accounting',
    },
    'Inv54Finalization': {'Inv54.Finalization.successful_readback'},
    'Inv54CommittedHistory': {
        'Inv54.CommittedHistory.admitted_bid',
        'Inv54.CommittedHistory.Continuation.track',
        'Inv54.CommittedHistory.catalogue',
        'Inv54.CommittedHistory.committed_position',
        'Inv54.CommittedHistory.controller_committed_position',
    },
    'CommittedHistoryExamples': {
        'Inv54.CommittedHistory.Examples.refunded_position',
        'Inv54.CommittedHistory.Examples.cancelled_position',
        'Inv54.CommittedHistory.Examples.winning_control',
        'Inv54.CommittedHistory.Examples.later_admission_position',
    },
}


def pinned(path):
    relative = path.relative_to(REPO).as_posix()
    expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{relative}'], cwd=REPO)
    actual = path.read_bytes()
    if not PR3.matches(relative, expected, actual):
        raise SystemExit(f'{relative} differs from {BASELINE}')
    return actual.decode()


def pinned_lean(path):
    relative = path.relative_to(REPO).as_posix()
    expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{relative}'], cwd=REPO)
    reviewed = (REPO / REVIEWED).read_bytes()
    if sha256(reviewed).hexdigest() != REVIEWED_SHA256:
        raise SystemExit(f'{REVIEWED} differs from its pinned digest')
    audited = {}
    exec(compile(reviewed, REVIEWED, 'exec'), audited)
    if not PR3.matches(relative, expected, path.read_bytes(), REPO,
                       inner=lambda old, new: audited['matches'](REPO, relative, old, new)):
        raise SystemExit(f'{relative} differs from {BASELINE} and its audited documentation revision')


def bind_catalogue_and_engine(inv54, require):
    catalogue = pinned(REPO / inv54['CATALOGUE'])
    details = re.search(r'<details\b[^>]*\bid="inv-54"[^>]*>(.*?)</details>', catalogue, re.S)
    claim = re.search(r'<div class="invariant-property">(.*?)</div>', details[1], re.S) if details else None
    require(claim is not None and ' '.join(claim[1].split()) == inv54['CLAIM'],
            'INV-54 required property differs from the checked claim')

    engine = REPO / inv54['CONTRACTS'] / (inv54['ENGINE'] + '.sol')
    source = pinned(engine)

    # Bind the top-level quote and fill operations used by quoteAt/fillAt.
    def body(signature):
        _, found, following = source.partition(signature)
        section, end, _ = following.partition('\n\t}')
        require(found and end, f'Missing engine function: {signature}')
        return ' '.join(section.split())

    require(body('function earlyRefundAttoEth(uint256 bidId) public view returns (uint256) {') ==
            'Bid storage bid = bids[bidId]; // Only a started auction records bidders. '
            'if (finalized || bid.bidder == address(0) || bid.settled) return 0; '
            'uint256 capacity = Math.min(targetLots, inventoryAttoRep / bid.minimumAttoRepPerLot); '
            'if (_bidPrefix(bidId) < capacity) return 0; return bid.lots * lotAttoEth;',
            'Engine early-refund view differs from quote model')
    position = body('function previewBid(uint256 bidId) public view returns (Fill memory fill) {')
    require(position.startswith("require(finalized, 'Auction has not been finalized'); "
            "Bid storage bid = bids[bidId]; require(bid.bidder != address(0), 'Auction bid does not exist'); "
            'uint256 before = _bidPrefix(bidId); fill.bidder = bid.bidder; '
            'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);'),
            'Engine position projections differ from fill model')

    require(body('function _acceptedPrefix(uint256 rawLots) private view returns (uint256) {') ==
            'return Math.min(rawLots, clearing.filledLots);',
            'Accepted-prefix clamp differs from fill model')
    finalize = body('function finalize(uint256 maximumFilledLots, uint256 floorAttoRepPerLot) '
                    'external onlyController returns (Clearing memory result) {')
    require(finalize ==
            "require(initialized() && !finalized, 'Auction cannot be finalized'); "
            "require(block.timestamp >= closesAt, 'Auction bidding window has not closed'); "
            'result = previewFinalization(maximumFilledLots, floorAttoRepPerLot); '
            'clearing = result; finalized = true; '
            'emit RepairAuctionFinalized(result.attoRepPerLot, result.filledLots, '
            'result.raisedAttoEth, result.soldAttoRep); '
            'if (result.raisedAttoEth == 0) return result; '
            'withdrawnCollateral += result.raisedAttoEth; '
            'Collateral.send(collateralToken, controller, result.raisedAttoEth);',
            'Engine finalize differs from committed write model')


def main():
    public = runpy.run_path(str(INV18 / 'PublicHistory/check.py'))
    inv18 = public['BASE']
    inv54 = runpy.run_path(str(CORE / 'inv54/check.py'))
    close_path = CORE / 'inv20/ClosingRead/Proof.lean'
    close = runpy.run_path(str(close_path.with_name('replay.py')))
    require = inv18['require']
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    require(lean and solc, 'Set LEAN and SOLC or put them on PATH')
    lean, solc = Path(lean).absolute(), Path(solc).absolute()
    require(close['run']([lean, '--version']).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    bind_catalogue_and_engine(inv54, require)
    inv18['check_source'](solc)
    public['check_history_source'](solc)
    sources = close['checked_inputs']()
    inv54['check_compiler'](solc, {
        'solidity/' + name if name.startswith('contracts/') else name: source
        for name, source in sources.items()
    })
    published = runpy.run_path(str(CORE / 'inv20/bind_source.py'))
    request = {'language': 'Solidity', 'sources': sources,
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    compiled = json.loads(close['run']([solc, '--standard-json'], input=json.dumps(request)))
    errors = [item['formattedMessage'] for item in compiled.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    published['bind'](sources, compiled['sources'])
    close['bind_extra'](sources, compiled['sources'])
    inv20_source, constants = close['definitions'](sources, published)

    groups = (*inv18['PREREQUISITES'], (INV18, inv18['MODULES']),
              (INV18, ('PublicHistory/PublicHistory',)),
              (CORE / 'inv54', ('ClosingRead/Inv54ClosingRead', 'Finalization/Inv54Finalization')),
              (CORE, ('inv20/Inv20', 'inv28/Inv28', 'inv20/ClosingRead/Proof')),
              (INV18 / 'CommittedClose', ('Inv18CommittedClose',)),
              (CORE / 'shared/fixtures', ('TwoBidAuction',)),
              (HERE, ('Inv54CommittedHistory', 'CommittedHistoryExamples')))
    with tempfile.TemporaryDirectory(prefix='inv54-committed-history-') as tmp:
        build = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(build))

        def compile_module(staged):
            output = subprocess.run(
                [lean, '-DwarningAsError=true', '-o', staged.with_suffix('.olean').name, staged.name],
                cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120,
            )
            require(output.returncode == 0, f'{staged.name}:\n{output.stdout}')
            roots = [line.split()[2] for line in staged.read_text().splitlines()
                     if line.startswith('#print axioms ')]
            reports = inv18['AUDIT'].findall(output.stdout)
            names = [name for name, _ in reports]
            require(len(roots) == len(names) and all(
                name == root or name.endswith('.' + root) for root, name in zip(roots, names)),
                    f'Axiom audit coverage mismatch in {staged.name}:\n{output.stdout}')
            require(PROOF_ROOTS.get(staged.stem, set()) <= set(names),
                    f'Missing required proof roots in {staged.name}')
            for name, axioms in reports:
                require({axiom.strip() for axiom in axioms.split(',') if axiom.strip()} <= inv18['STANDARD_AXIOMS'],
                        f'Unexpected axioms for {name}: {axioms}')
            return len(reports)

        count = 0
        for name, source in (('Inv20Source', inv20_source), ('CloseConstants', constants)):
            staged = build / f'{name}.lean'
            staged.write_text(source)
            count += compile_module(staged)
        for root, modules in groups:
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                if root not in (HERE, CORE / 'shared/fixtures'):
                    pinned_lean(source)
                shutil.copyfile(source, staged)
                count += compile_module(staged)
        print(f'PASS: exact INV-54 catalogue, source bindings, focused replay and {count} axiom audits', flush=True)


if __name__ == '__main__':
    main()
