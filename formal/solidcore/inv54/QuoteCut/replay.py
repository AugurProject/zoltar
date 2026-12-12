"""Rebuild and audit the focused INV-54 quote-cut proof from published sources."""

from hashlib import sha256
import json
import os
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
BASELINE = 'f667349ae68c2b343c21f945979c6a265c50a6d6'
REPO = CORE.parents[1]
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'
# Exact old and new digests of a checker that now authenticates that revision.
REVIEWED_CHECKERS = {
    'inv54/check.py': ('f97ca8f3b22f8db79d42936181b0a8a393423dc8e098c5406fbdc98d69f5a528',
                       '9addeb413424237e7f7ab76dbb033e7010fc656b84486a70965737a2e2d13ce2'),
}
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
    'Inv54QuoteCut': {
        'Inv54.QuoteCut.Segment.continuation',
        'Inv54.QuoteCut.Segment.origin',
        'Inv54.QuoteCut.Opening.setup',
        'Inv54.QuoteCut.catalogue',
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


def bind_quote_cut(inv54, require):
    # Run the inherited binding from its Git object at BASELINE. Later revisions of
    # that driver change only its own replay closure, not this binding.
    inherited_path = INV54 / 'CommittedHistory/replay.py'
    archived = subprocess.check_output(
        ['git', 'show', f'{BASELINE}:{inherited_path.relative_to(REPO).as_posix()}'], cwd=REPO)
    inherited = {'__file__': str(inherited_path), '__name__': 'inv54_committed_history'}
    archived = PR3.build_bytes(inherited_path, archived, REPO)
    exec(compile(archived, str(inherited_path), 'exec'), inherited)
    inherited['bind_catalogue_and_engine'](inv54, require)
    pinned(REPO / inv54['CATALOGUE'])
    directory = REPO / inv54['CONTRACTS']
    engine = pinned(directory / (inv54['ENGINE'] + '.sol'))
    controller = pinned(directory / 'SecurityPoolRepairAuction.sol')

    def body(source, signature):
        _, found, following = source.partition(signature)
        section, end, _ = following.partition('\n\t}')
        require(found and end, f'Missing function: {signature}')
        return ' '.join(section.split())

    start = body(engine, 'function startRepairAuction(')
    require(start.startswith('uint256 closesAt_, uint256 lotAttoEth_, uint256 targetLots_, '
                             'uint256 inventoryAttoRep_, uint256 repGrid_) external onlyController {'),
            'Engine start argument or authority mismatch')
    require(all(line in start for line in (
        'lotAttoEth_ > 0 && targetLots_ <= type(uint128).max / lotAttoEth_',
        'inventoryAttoRep_ % repGrid_',
        'closesAt = closesAt_; lotAttoEth = lotAttoEth_; targetLots = targetLots_; '
        'inventoryAttoRep = inventoryAttoRep_; maximumBidAttoRepPerLot = maximum; repGrid = repGrid_;',
    )), 'Engine start guards or scalar stores differ')
    opened = body(controller, 'function open()')
    require(all(line in opened for line in (
        '!opened && block.timestamp < closesAt',
        'closesAt - block.timestamp >= 1 days',
        'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid); opened = true;',
    )), 'Controller open guards or engine route differ')
    require('mapping(uint256 => Bid) public bids;' in engine and
            'bidId = ++bidCount;' in body(engine, 'function submitBid('),
            'Full-width bid mapping or returned counter differs')
    print('PASS: pinned quote cut, open guards and full-width bid key', flush=True)


def main():
    # PublicHistory loads INV-18 and INV-51 at module import time.
    for dependency in (
        'inv18/PublicHistory/check.py', 'inv18/check.py', 'inv18/sources.sha256',
        'inv51/Storage/check.py', 'inv54/check.py',
        'inv20/ClosingRead/replay.py', 'inv20/ClosingRead/inputs.sha256', 'inv20/bind_source.py',
    ):
        if dependency in REVIEWED_CHECKERS:
            path = CORE / dependency
            expected = subprocess.check_output(
                ['git', 'show', f'{BASELINE}:{path.relative_to(REPO).as_posix()}'], cwd=REPO)
            if (sha256(expected).hexdigest(), sha256(path.read_bytes()).hexdigest()) not in (
                    (REVIEWED_CHECKERS[dependency][0],) * 2, REVIEWED_CHECKERS[dependency]):
                raise SystemExit(f'{dependency} differs from {BASELINE} and its audited revision')
        else:
            pinned(CORE / dependency)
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
    bind_quote_cut(inv54, require)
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
              (INV54 / 'CommittedHistory', ('Inv54CommittedHistory',)),
              (HERE, ('Inv54QuoteCut',)))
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
                if root != HERE:
                    pinned_lean(source)
                shutil.copyfile(source, staged)
                count += compile_module(staged)
        print(f'PASS: exact INV-54 catalogue, source bindings, focused replay and {count} axiom audits', flush=True)


if __name__ == '__main__':
    main()
