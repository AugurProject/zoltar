"""Bind and check the positive INV-58 OpeningReads proof at its reviewed baseline."""

import argparse
from contextlib import redirect_stdout
import io
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SOLIDCORE = HERE.parents[1]
BASELINE = '54f79323fc4810b9b24a6d0e1508f96904d53623'

MODULES = {
    'Inv39History': 'inv39/Inv39History.lean',
    'Inv39Balances': 'inv39/Inv39Balances.lean',
    'Inv39CurrentProof': 'inv39/Current/Proof.lean',
    'FactoryHistory': 'inv39/FactoryHistory/FactoryHistory.lean',
    'Inv64': 'inv64/Inv64.lean',
    'CanonicalRescue': 'inv64/CanonicalRescue/CanonicalRescue.lean',
    'Inv58': 'inv58/Inv58.lean',
    'Accounting': 'inv58/Withdrawal/Accounting.lean',
    'Canonical': 'inv58/CanonicalWithdrawal/Canonical.lean',
    'SupplyHistory': 'inv64/SupplyHistory/SupplyHistory.lean',
    'BaseModel': 'inv59/Model.lean',
    'BaseSource': 'inv59/Source.lean.in',
    'BaseProof': 'inv59/Proof.lean',
    'Model': 'inv59/Payout/Model.lean',
    'Source': 'inv59/Payout/Source.lean.in',
    'Proof': 'inv59/Payout/Proof.lean',
    'ServiceWrites': 'inv59/ServiceWrites/ServiceWrites.lean',
    'Delivery': 'inv59/CanonicalDelivery/Delivery.lean',
    'EntryReads': 'inv59/EntryReads/EntryReads.lean',
    'Installation': 'inv59/Installation/Installation.lean',
}
BINDERS = (
    'inv39/Current/bind.py', 'inv39/Current/sources.sha256',
    'inv39/FactoryHistory/check_catalogue.py',
    'inv58/Withdrawal/replay.py', 'inv58/CanonicalWithdrawal/replay.py',
    'inv64/bind-source.py', 'inv64/CanonicalRescue/bind.py',
    'inv64/CanonicalRescue/baseline.sha256', 'inv64/SupplyHistory/check_sources.py',
    'inv59/replay.py', 'inv59/Installation/replay.py',
)
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=kwargs.pop('cwd', REPO), **kwargs)


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def pin(path):
    relative = path.relative_to(REPO).as_posix()
    actual = path.read_bytes()
    pinned = run('git', 'show', f'{BASELINE}:{relative}')
    # A proof refactored after this baseline compiles as the pinned historical proof.
    historical = PR3.historical_source(relative, pinned, actual)
    if historical is not None:
        return historical
    require(PR3.matches(relative, pinned, actual), f'Input drift: {relative}')
    return actual


def bind_reads(source, nodes):
    for contract, public, fields in (
        ('SharedPoolReportEscrow', True, ('sponsor', 'openOracle', 'feed', 'collateralToken', 'reputationToken')),
        ('SharedPoolPriceFeed', True, ('securityPool', 'openOracle', 'collateralToken')),
        ('SecurityPoolFactory', True, ('zoltar',)),
        ('SecurityPoolFactory', False, ('openOracle',)),
        ('SecurityPool', True, ('collateralToken',)),
    ):
        for name in fields:
            field = source.member(contract, name)
            require(field['nodeType'] == 'VariableDeclaration' and field['mutability'] == 'immutable'
                    and (field['visibility'] == 'public') == public,
                    f'Changed address observation: {contract}.{name}')

    registry = source.member('SecurityPoolFactory', 'sharedPriceFeeds')
    require(registry['visibility'] == 'public' and registry['typeDescriptions']['typeString'] ==
            'mapping(address => mapping(uint248 => address))', 'Changed pool/universe registry')

    clone = 'SecurityPoolBoundClones'
    decode = source.member(clone, 'universeBindings')
    require(source.member(clone, 'FORWARDER_LENGTH')['value']['value'] == '45', 'Changed clone prefix')
    source.body(clone, 'universeBindings', [
        'uint256 offset = FORWARDER_LENGTH;',
        "require(address(this).code.length == offset + 51, 'Universe module requires a clone');",
        "assembly ('memory-safe') { let ptr := mload(0x40) extcodecopy(address(), ptr, offset, 51) "
        "universe := shr(8, mload(ptr)) token := shr(96, mload(add(ptr, 31))) }",
    ])
    for method, statements in (
        ('universeId', ['(universe, ) = SecurityPoolBoundClones.universeBindings();']),
        ('reputationToken', ['(, address token) = SecurityPoolBoundClones.universeBindings();',
                             'return ReputationToken(token);']),
    ):
        source.body('SharedPoolPriceFeed', method, statements)
        body = source.member('SharedPoolPriceFeed', method)['body']
        require(any(node.get('referencedDeclaration') == decode['id'] for node in nodes(body)),
                f'Unresolved feed clone read: {method}')


def bind_sources(work, solc):
    for relative in BINDERS:
        pin(SOLIDCORE / relative)
    pin(REPO / 'bun.lock')
    pin(REPO / 'solidity/ts/compile.ts')

    canonical = runpy.run_path(str(SOLIDCORE / 'inv58/CanonicalWithdrawal/replay.py'))
    withdrawal = canonical['withdrawal_dependency']()
    withdrawal.BASELINE = BASELINE
    withdrawal.check_catalogue()
    withdrawal.bind_source(*withdrawal.compile_sources(solc))
    canonical['check_installation'](withdrawal)
    canonical['check_weth'](withdrawal, solc)

    subprocess.run([
        sys.executable, '-B', str(SOLIDCORE / 'inv39/FactoryHistory/check_catalogue.py'),
        solc, str(work / 'Inv39CurrentSource.lean'), str(work / 'FactoryCatalogue.lean'),
    ], cwd=REPO, check=True)
    supply = runpy.run_path(str(SOLIDCORE / 'inv64/SupplyHistory/check_sources.py'))
    rescue = supply['load']('opening_rescue', SOLIDCORE / 'inv64/CanonicalRescue/bind.py')
    sources, asts = rescue.compile_sources(solc)
    rescue.inv64.BASELINE = rescue.BASELINE
    generated = io.StringIO()
    with redirect_stdout(generated):
        rescue.inv64.bind(sources, asts)
    (work / 'Inv64Source.lean').write_text(generated.getvalue())
    supply['check_readers'](sources, asts)

    inv59 = runpy.run_path(str(SOLIDCORE / 'inv59/replay.py'))
    inv59['compile_sources'].__globals__['BASELINE'] = BASELINE
    sources, output = inv59['compile_sources'](solc)
    source = inv59['Source'](sources, output)
    bind_reads(source, inv59['nodes'])
    burn = source.member('Constants', 'BURN_ADDRESS')
    require(burn['constant'] and burn['typeDescriptions']['typeString'] == 'address',
            'Expected the INV-59 burn address constant')
    install = SOLIDCORE / 'inv59/Installation/replay.py'
    sys.path.insert(0, str(install.parents[1]))
    weth = runpy.run_path(str(install))['compiled_weth'](solc, sources)
    (work / 'WethRuntime.lean').write_text(
        f'namespace Inv59Installation\ndef compiledWeth : String := "{weth}"\nend Inv59Installation\n')
    print('PASS: withdrawal entry, installation, keyed readers, and child supply source bindings')
    return int(source.text(burn['value']), 16)


def check_lean(work, lean, burn):
    env = dict(os.environ, LEAN_PATH=str(work))
    env.pop('LEAN_SRC_PATH', None)

    def compile(module):
        result = subprocess.run([lean, '-j1', '-DwarningAsError=true', '-o', f'{module}.olean', f'{module}.lean'],
                                cwd=work, env=env, capture_output=True, text=True)
        require(result.returncode == 0 and not result.stderr, result.stdout + result.stderr)

    for name in ('Inv39CurrentSource', 'FactoryCatalogue', 'Inv64Source', 'WethRuntime'):
        compile(name)
    for name, relative in MODULES.items():
        content = pin(SOLIDCORE / relative).decode().replace('@BURN_ADDRESS@', str(burn))
        if name.startswith('Base'):
            content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
        (work / f'{name}.lean').write_text(content)
        compile(name)
    fixture = 'ChildRepHistoryExample'
    (work / f'{fixture}.lean').write_bytes((SOLIDCORE / 'shared/fixtures' / f'{fixture}.lean').read_bytes())
    compile(fixture)
    roots = []
    for name in ('OpeningReads', 'Examples'):
        content = (HERE / f'{name}.lean').read_text()
        (work / f'{name}.lean').write_text(content)
        compile(name)
        namespace = f'Inv58.OpeningReads{".Examples" if name == "Examples" else ""}'
        roots.extend(f'{namespace}.{theorem}' for theorem in re.findall(r'^theorem (\w+)', content, re.M))
    audit = work / 'Audit.lean'
    audit.write_text('import Examples\n' + ''.join(f'#print axioms {root}\n' for root in roots))
    reports = run(lean, '-DwarningAsError=true', audit.name, cwd=work, env=env, text=True)
    parsed = re.findall(r"^'([\w.]+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$", reports, re.M)
    require([name for name, _ in parsed] == roots and
            all(set(axioms.replace(',', '').split()) <= AXIOMS for _, axioms in parsed),
            f'Unexpected Lean axiom reports:\n{reports}')
    print(reports, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Run bun install --frozen-lockfile first')
    lean, solc = (str(Path(tool).resolve()) if '/' in tool else tool for tool in (args.lean, args.solc))
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    solc_version = run(solc, '--version')
    require(b'Version: 0.8.35+commit.47b9dedd' in solc_version and b'Emscripten' not in solc_version,
            'Expected native solc 0.8.35')
    with tempfile.TemporaryDirectory(prefix='inv58-opening-') as directory:
        work = Path(directory)
        burn = bind_sources(work, solc)
        check_lean(work, lean, burn)
    print(f'PASS: INV-58 OpeningReads at {BASELINE}')


if __name__ == '__main__':
    sys.dont_write_bytecode = True
    main()
