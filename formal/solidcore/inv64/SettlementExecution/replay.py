#!/usr/bin/env python3
"""Replay INV-64 deposit settlement execution with native Solidity and Lean compilers."""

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
sys.path.insert(0, str(FORMAL / 'inv59'))
from replay import REPO, Source, compile_sources, project, require, run

BASE = 'c7d3dd029ece204aeb78e2d0f8c35dd3605a4ecc'
CLAIM = FORMAL / 'inv59/ClaimSettlement'
LOCAL_AXIOMS = {
    'SettlementExecution': {
        'epoch_max': 'prop', 'touch_epoch': 'quot', 'executed_prefix': 'classical', 'checked_entry': 'classical',
        'successful_clock': 'classical', 'rescue_writes': 'classical', 'successful_deposit': 'classical',
        'stale': 'classical',
        'undersized': 'classical', 'accounting_rollback': '',
    },
    'Fixtures': {
        'selected_fee_and_epoch': 'prop', 'stale_at_expiry': 'classical',
        'sponsored_one_unit_short': 'classical', 'full_rescue': 'classical',
    },
}
AXIOM_SETS = {
    '': set(),
    'prop': {'propext'},
    'quot': {'propext', 'Quot.sound'},
    'classical': {'propext', 'Classical.choice', 'Quot.sound'},
}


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
    pin(FORMAL / 'inv59/replay.py')
    pin(REPO / 'bun.lock')
    pin(REPO / 'tooling/contracts/uniswap-deployment.mts')
    sources, output = compile_sources(solc)
    source = Source(sources, output)
    burn = project(source)
    claim = load(CLAIM / 'replay.py')
    claim.check_checkpoint(source)
    claim.check_tree(source)
    claim.check_settlement(source)
    install = load(FORMAL / 'inv59/Installation/replay.py')
    weth_runtime = install.compiled_weth(solc, sources)
    print('PASS: canonical compiler input and checkpoint, tree and claim source paths')

    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((FORMAL / 'inv59', 'Base'), (FORMAL / 'inv59/Payout', ''))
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
        ('ClaimSettlement', 'inv59/ClaimSettlement/ClaimSettlement.lean'),
        ('CombinedDeposit', 'inv64/CombinedDeposit/CombinedDeposit.lean'),
        ('RejectedDeposit', 'inv64/RejectedDeposit/RejectedDeposit.lean'),
    ]})
    audit = load(FORMAL / 'inv59/ServiceWrites/replay.py')
    with TemporaryDirectory(prefix='inv64-settlement-execution-') as tmp:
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
        partition = FORMAL / 'inv61/bind-source.py'
        pin(partition)
        (work / 'Inv61Source.lean').write_bytes(run(sys.executable, '-B', str(partition), str(REPO)))
        (work / 'WethRuntime.lean').write_text(
            f'namespace Inv59Installation\ndef compiledWeth : String := "{weth_runtime}"\n'
            'end Inv59Installation\n')
        generated = ('Inv39CurrentSource', 'FactoryCatalogue', 'Inv64Source', 'Inv61Source', 'WethRuntime')
        for checker in ('DepositRead', 'RejectedDeposit'):
            pin(FORMAL / f'inv64/{checker}/check_sources.py')
        rejected = load(FORMAL / 'inv64/RejectedDeposit/check_sources.py')
        rejected.main(FORMAL, work, solc)
        binding = load(rescue)
        binding.check_dispatch(sources, output['sources'])
        binding.inv64.BASELINE = BASE
        with redirect_stdout(io.StringIO()):
            binding.inv64.bind(sources, output['sources'])
        print('PASS: deployed compiler AST dispatch and deposit arithmetic')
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
    from reachable import replay as replay_transactions
    replay_transactions(solc, sources)
    print(f'PASS: INV-64 SettlementExecution with {count} audited reports at {BASE}')


if __name__ == '__main__':
    main()
