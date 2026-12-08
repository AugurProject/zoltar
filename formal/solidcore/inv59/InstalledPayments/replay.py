#!/usr/bin/env python3
"""Replay the three source-bound public INV-59 payment entries."""

import argparse
from contextlib import redirect_stdout
import hashlib
from io import StringIO
from pathlib import Path
import re
import runpy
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

HERE = Path(__file__).resolve().parent
INV59 = HERE.parent
INV58 = INV59.parent / 'inv58'
BASELINE = '9a866d6895cd44b58e078409032bb0653968e8aa'
# Exact ordered Lean axiom reports, including the imported proof closure.
# Exact digest of the reviewed Lean 4.36 report (axioms-4.36.txt). The Lean 4.28 report (axioms-4.28.txt)
# had digest 8466140b5d79d01087c8f233de43fe49c3cdf244f5d5579bdae8c391b24f46e3; the four theorems that differ gain only standard axioms
# through Lean 4.36 core instances, with unchanged statements (README).
AXIOM_REPORT_SHA256 = 'd0f9d4ae668362aae39dc6ca009ab575fdbb4db005491b080c6029cbf6e526f8'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INV59))
from replay import REPO, Source, compile_sources, project, require, run


def pin(path):
    relative = path.relative_to(REPO)
    require(PR3.matches(relative, run('git', 'show', f'{BASELINE}:{relative}'), path.read_bytes(), REPO),
            f'Changed reviewed input: {relative}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = (shutil.which(arg) for arg in (args.solc, args.lean))
    require(solc and lean, 'Supply pinned ELF solc 0.8.35 and Lean 4.36.0')
    solc, lean = (str(Path(tool).resolve()) for tool in (solc, lean))
    compiler_bytes = Path(solc).read_bytes()
    require(compiler_bytes.startswith(b'\x7fELF') and hashlib.sha256(compiler_bytes).hexdigest() ==
            'fa8ac9a32d301ad023a36ee5a29f8e291fe3200c60244e43c142539e82a617f4',
            'Expected the pinned Linux x86-64 ELF solc 0.8.35')
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    require(not run('git', 'diff', '--name-only', BASELINE, '--', 'solidity/contracts',
                    'solidity/ts/compile.ts', 'bun.lock'), 'Compiler inputs differ from baseline')
    print('PASS: pinned ELF solc 0.8.35 and Lean 4.36.0')

    service = INV59 / 'ServiceWrites'
    delivery = INV59 / 'CanonicalDelivery'
    reads = INV59 / 'EntryReads'
    installation = INV59 / 'Installation'
    canonical = INV58 / 'CanonicalWithdrawal'
    dependencies = [
        INV59 / 'replay.py', INV59 / 'Payout/replay.py', service / 'replay.py',
        delivery / 'replay.py', reads / 'replay.py', installation / 'replay.py',
        canonical / 'replay.py', INV58 / 'Withdrawal/replay.py',
        REPO / 'tooling/contracts/uniswap-deployment.mts',
        REPO / 'docs/reference/invariants.html',
    ]
    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((INV59, 'Base'), (INV59 / 'Payout', ''))
        for module in ('Model', 'Source', 'Proof')
    }
    modules.update({
        'ServiceWrites': service / 'ServiceWrites.lean',
        'Inv58': INV58 / 'Inv58.lean',
        'Accounting': INV58 / 'Withdrawal/Accounting.lean',
        'Canonical': canonical / 'Canonical.lean',
        'Delivery': delivery / 'Delivery.lean',
        'EntryReads': reads / 'EntryReads.lean',
        'Installation': installation / 'Installation.lean',
    })
    for path in [*dependencies, *modules.values()]:
        pin(path)

    sources, output = compile_sources(solc)
    source = Source(sources, output)
    burn = project(source)
    install_checks = runpy.run_path(str(installation / 'replay.py'))
    install_checks['check_installation'](source)
    weth_runtime = install_checks['compiled_weth'](solc, sources)
    runpy.run_path(str(reads / 'replay.py'))['check_entries'](source)
    delivery_checks = runpy.run_path(str(delivery / 'replay.py'))
    delivery_checks['check_balance_calls'](source)
    delivery_checks['check_installation_edges'](source)
    weth = runpy.run_path(str(canonical / 'replay.py'))
    weth['check_weth'](weth['withdrawal_dependency'](), solc)
    print('PASS: typed installation, public entry, queue writer census, and WETH source bindings')

    compiler = runpy.run_path(str(service / 'replay.py'))['compile_module']
    local = ('InstalledPayments', 'PaymentExamples')
    with TemporaryDirectory(prefix='inv59-installed-payments-') as directory:
        work = Path(directory)
        (work / 'WethRuntime.lean').write_text(
            'namespace Inv59Installation\n'
            f'def compiledWeth : String := "{weth_runtime}"\n'
            'end Inv59Installation\n')
        for module, path in {**modules, **{m: HERE / f'{m}.lean' for m in local}}.items():
            content = path.read_text().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            if module in local:
                roots = re.findall(r'^#print axioms ([\w.]+)$', content, re.MULTILINE)
                declarations = re.findall(r'^(?:private )?theorem (\w+)', content, re.MULTILINE)
                require(sorted(declarations) == sorted(roots), f'Unaudited declarations in {module}')
            (work / f'{module}.lean').write_text(content)
        order = [*modules]
        order.insert(order.index('Installation'), 'WethRuntime')
        reports = StringIO()
        with redirect_stdout(reports):
            count = sum(compiler(work, lean, module) for module in (*order, *local))
        report_text = reports.getvalue()
        print(report_text, end='')
        require(hashlib.sha256(report_text.encode()).hexdigest() == AXIOM_REPORT_SHA256,
                'Exact Lean axiom reports differ from the audited closure')
    print(f'PASS: INV-59 installed payments with {count} axiom reports at {BASELINE}')


if __name__ == '__main__':
    main()
