#!/usr/bin/env python3
"""Replay the source-bound INV-59 payment proof at the merged Services revision."""

import argparse
import secrets
from collections import Counter
from contextlib import redirect_stdout
import hashlib
from html.parser import HTMLParser
from io import StringIO
import json
import os
import subprocess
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
SERVICES_REVISION = 'a6fa9329014c6c2711c3d94003eb91b9bfd31999'
TRADING_REVISION = '7acfd24847a796624553b8336e36a6fd0e6eba8c'
GAME_REVISION = 'e70d2f1e866d99519be57d90fd6d5f44d357839a'
CURRENT = '6d939ad55a442a01d033d6b90f6d11e11f482f5a'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INV59))
from replay import BASELINE, REPO, Source, nodes, require, run

SERVICES = 'SecurityPoolServices'
SERVICE_PATH = f'contracts/statoblast/{SERVICES}.sol'
CONTRACTS = 'solidity/contracts'
COMPILER_PATHS = (CONTRACTS, 'solidity/ts/compile.ts', 'solidity/ts/contractProjects.ts',
                  'solidity/ts/nativeSolc.ts')
# Exact digest of the reviewed Lean 4.36 report (axioms-4.36.txt). The Lean 4.28 report (axioms-4.28.txt)
# had digest af959605747ee998f053dd55e3765b5fffc4aef818d566b707f729ae3c58bc8b; the four theorems that differ
# gain only standard axioms through Lean 4.36 core instances, with unchanged statements (README).
AXIOM_REPORT_SHA256 = '3b559ccda522793d8fa069f72fa5d130dcf2e4f7e342095c65de7324a2e65979'


def pin(path):
    relative = path.relative_to(REPO)
    data = run('git', 'show', f'{CURRENT}:{relative}')
    actual = path.read_bytes()
    require(PR3.matches(relative, data, actual, REPO), f'Changed reviewed dependency: {relative}')
    return actual


def load(path):
    pin(path)
    return runpy.run_path(str(path))


def catalogue_entry(content):
    # Latin-1 preserves byte offsets, including non-ASCII text before the entry.
    document = content.decode('latin-1')
    lines = [0, *(pos + 1 for pos, char in enumerate(document) if char == '\n')]
    entries = []
    stack = []

    class DetailsParser(HTMLParser):
        def byte_offset(self):
            line, column = self.getpos()
            return lines[line - 1] + column

        def handle_starttag(self, tag, attrs):
            if tag == 'details':
                stack.append(self.byte_offset() if ('id', 'inv-59') in attrs else None)

        def handle_endtag(self, tag):
            if tag == 'details' and stack:
                start = stack.pop()
                if start is not None:
                    entries.append(content[start:document.index('>', self.byte_offset()) + 1])

    parser = DetailsParser()
    parser.feed(document)
    parser.close()
    require(len(entries) == 1 and all(start is None for start in stack),
            'Expected exactly one complete INV-59 catalogue entry')
    return entries[0]


def check_catalogue(catalogue):
    baseline = run('git', 'show', f'{CURRENT}:docs/reference/invariants.html')
    entry = catalogue_entry(baseline)
    content = catalogue.read_bytes()
    marker = b'data-inv59-exact-entry'
    lower = content.lower()
    while marker in lower:
        marker += b'-x'
    marked = content.replace(entry, entry.replace(b'<details ', b'<details ' + marker + b' ', 1))
    nonce = secrets.token_hex(16)
    # Parse the candidate as a document with scripting enabled, so noscript
    # fallback and inert elements get browser semantics. Only the probe runs.
    probe = f"""<meta http-equiv="Content-Security-Policy"
content="default-src 'none'; script-src 'nonce-{nonce}'; base-uri 'none'; form-action 'none'">
<script nonce="{nonce}">
document.addEventListener('DOMContentLoaded', () => {{
    const entries = document.querySelectorAll('details[id="inv-59"]')
    if (entries.length === 1 && entries[0] instanceof HTMLDetailsElement &&
        entries[0].hasAttribute('{marker.decode('ascii')}')) {{
        document.documentElement.dataset.inv59Result = '{nonce}'
    }}
}})
</script>""".encode()
    with TemporaryDirectory() as tmp:
        page = Path(tmp) / 'check.html'
        markup = re.sub(br'^\s*<!doctype html>', b'', marked, count=1, flags=re.I)
        page.write_bytes(b'<!doctype html>' + probe + markup)
        command = [os.environ.get('CHROMIUM', 'chromium'), '--headless', '--disable-gpu',
                   '--dump-dom', f'--user-data-dir={tmp}/profile']
        if os.geteuid() == 0:
            command.append('--no-sandbox')
        result = subprocess.run([*command, page.as_uri()], capture_output=True, timeout=30, check=True)
    require(f'data-inv59-result="{nonce}"'.encode() in result.stdout, 'Changed or inactive INV-59 entry')


def compile_current(solc, compile_projection):
    require(b'Version: 0.8.35+commit.47b9dedd' in run(solc, '--version'), 'Expected solc 0.8.35')
    require(not run('git', 'diff', '--name-only', CURRENT, '--', *COMPILER_PATHS),
            f'Compiler inputs differ from {CURRENT}')
    tracked = run('git', 'ls-tree', '-r', '--name-only', CURRENT, CONTRACTS)
    require(not (set((REPO / CONTRACTS).rglob('*.sol')) -
                 {REPO / path for path in tracked.decode().splitlines()}),
            'Unexpected Solidity inputs outside the baseline')
    sources = json.loads(run('bun', '-e', '''
import {loadContractSources, createMainCompilerSources} from './solidity/ts/compile.ts'
console.log(JSON.stringify(Object.fromEntries(createMainCompilerSources(await loadContractSources()))))
'''))
    signatures = {path: {'*': ['evm.methodIdentifiers']} for path in (
        SERVICE_PATH,
        'contracts/statoblast/SecurityPoolCapitalLedger.sol',
        'contracts/statoblast/SecurityPoolSettlement.sol',
        'contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol',
        'contracts/IERC20.sol',
    )}
    output = compile_projection(solc, sources, {'outputSelection': {'*': {'': ['ast']}, **signatures}})
    # The intervening trading changes must be outside every payment component's
    # compiler-resolved import closure.
    changed = set(run('git', 'diff', '--name-only', SERVICES_REVISION, TRADING_REVISION,
                      '--', *COMPILER_PATHS).decode().splitlines())
    require(all(path.startswith('solidity/contracts/trading/') for path in changed),
            'Unexpected input change since Services revision')
    pending = [path for path in sources if path.startswith('contracts/statoblast/')]
    reached = set()
    while pending:
        path = pending.pop()
        if path in reached:
            continue
        reached.add(path)
        pending.extend(node['absolutePath'] for node in output['sources'][path]['ast']['nodes']
                       if node['nodeType'] == 'ImportDirective')
    require(all('solidity/' + path not in changed for path in reached),
            'Changed trading input in payment import closure')
    game_changes = {f'{CONTRACTS}/statoblast/{name}.sol' for name in (
        'EscalationGameCalculations', 'EscalationGameDepositDelegate',
        'EscalationGameProofVerifier', 'EscalationGameStorage')}
    game_changes.add(f'{CONTRACTS}/test/statoblast/EscalationGameForkThresholdHarness.sol')
    require(set(run('git', 'diff', '--name-only', TRADING_REVISION, GAME_REVISION, '--',
                    *COMPILER_PATHS).decode().splitlines()) == game_changes,
            'Unexpected input change since trading revision')
    cleanup = {f'{CONTRACTS}/{name}.sol' for name in (
        'chaos/GenesisUniswapV3Seeder', 'statoblast/EscalationGameDepositDelegate',
        'statoblast/SecurityPoolCapitalLedger', 'statoblast/SecurityPoolForkCoordinator',
        'statoblast/interfaces/IERC1155', 'statoblast/interfaces/IEscalationGameDelegateContexts',
        'statoblast/interfaces/IQuestionLedger', 'statoblast/interfaces/ISecurityPoolServiceRoot',
        'statoblast/interfaces/IWeth9')}
    require(set(run('git', 'diff', '--name-only', GAME_REVISION, CURRENT, '--',
                    *COMPILER_PATHS).decode().splitlines()) == cleanup,
            'Unexpected input change in the interface cleanup')
    return sources, output


def check_delta(sources):
    # The base source projection remains applicable to the unchanged bodies.
    # These EscalationGame changes are outside the modeled accounting and
    # installation bodies, even where factory imports pull them into solc.
    changes = {f'solidity/contracts/statoblast/{name}.sol' for name in (
        SERVICES, 'EscalationGame', 'EscalationGameSettlement', 'EscalationGameState',
    )}
    for baseline in (
        BASELINE,
        '45b5bbdd598a3b718a3a98978bb347123f5efb71',  # ServiceWrites
        'fd1498b84e2527472e6cb584dc394ad9b9ae2683',  # CanonicalDelivery
        '50b17d0297bc31ab6170ce60165718e190effe16',  # EntryReads
        '20b89dd32a7ea763ceaf71ad7c4e92277aaf2b48',  # Installation
        '9a866d6895cd44b58e078409032bb0653968e8aa',  # InstalledPayments
        'f5c67d2133ab35c577a0677bf2836e6d10301af3',  # ClaimSettlement
    ):
        actual = set(run('git', 'diff', '--name-only', baseline, SERVICES_REVISION, '--', *COMPILER_PATHS).decode().splitlines())
        require(actual == changes, f'Unexpected Solidity scope relative to {baseline}: {actual}')
    old = run('git', 'show', f'{BASELINE}:solidity/{SERVICE_PATH}').decode()
    old = old.replace('\n\tfunction _burn(uint248 universeId, uint256 amount) private {\n'
                      '\t\tif (amount == 0) return;\n\t\tpendingBurnCash[universeId] += amount;\n\t}\n', '\n', 1)
    old = old.replace('\tfunction _send(address recipient, uint256 amount) private {\n\t\tif (amount == 0) return;',
                      '\t/// @dev Both callers have already established a nonzero payout.\n'
                      '\tfunction _send(address recipient, uint256 amount) private {', 1)
    require(sources[SERVICE_PATH] == old, 'Services differs beyond the reviewed removal')


def check_queues(source):
    require(not any(member.get('name') == '_burn' for member in source.contracts[SERVICES]['nodes']),
            'Removed Services._burn is present')
    fields = {
        (SERVICES, 'pendingCapitalCash'): (
            ['pendingCapitalCash[address(capital)] += resolutionFee',
             'pendingCapitalCash[address(capital)] += amount', 'pendingCapitalCash[msg.sender] = 0'], 1),
        (SERVICES, 'pendingBurnCash'): (['pendingBurnCash[universeId] = 0'], 1),
        ('SecurityPoolCapitalState', 'pendingBurnCash'): (
            ['pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount)',
             'pendingBurnCash = 0'], 1),
        ('SecurityPoolCapitalState', 'pendingServiceCash'): (
            ['pendingServiceCash += cash', 'pendingServiceCash += cash', 'pendingServiceCash = 0'], 1),
        ('SecurityPoolSettlement', 'pendingServiceFees'): (
            ['pendingServiceFees += feesAttoEth', 'pendingServiceFees = 0'], 1),
    }
    for (contract, field), (writes, reads) in fields.items():
        declaration = source.member(contract, field)
        require(declaration.get('value') is None, f'Unexpected initializer for {contract}.{field}')
        source.census(contract, field, writes, reads)
    services = source.contracts[SERVICES]
    require(not services['baseContracts'] and
            not any(node['nodeType'] == 'InlineAssembly' or
                    node.get('memberName') == 'delegatecall' for node in nodes(services)),
            'Unexpected inherited or indirect Services storage writer')
    source.body(SERVICES, '', ['securityPool = authority;'])

    source.census(SERVICES, 'entered', ['entered = true', 'entered = false'], 1)
    source.body(SERVICES, 'nonReentrant', [
        "require(!entered, 'Service operation active');", 'entered = true;', '_', 'entered = false;',
    ])

    pull = 'ISecurityPoolServiceRoot(securityPool).settlement().withdrawServiceFees();'
    source.body(SERVICES, 'withdrawCapitalCash', [
        'uint256 amount = pendingCapitalCash[msg.sender];', "require(amount != 0, 'No assigned capital cash');",
        'pendingCapitalCash[msg.sender] = 0;', pull, '_send(msg.sender, amount);',
    ], ('nonReentrant',))
    source.body(SERVICES, 'flushBurn', [
        'uint256 amount = pendingBurnCash[universeId];', 'pendingBurnCash[universeId] = 0;',
        'if (amount == 0) return;', pull, '_send(Constants.BURN_ADDRESS, amount);',
        'emit UnusedServiceCashBurned(universeId, amount);',
    ], ('nonReentrant',))
    source.body(SERVICES, '_send', [
        'Collateral.send(ICollateralConfig(securityPool).collateralToken(), recipient, amount);',
    ])
    helper = source.member(SERVICES, '_send')
    require(helper['visibility'] == 'private', 'Services._send must remain private')
    references = Counter()
    for ast in source.asts:
        for declaration in ast['nodes']:
            for member in declaration.get('nodes', []):
                references.update((declaration.get('name'), member.get('name'))
                                  for node in nodes(member) if node.get('referencedDeclaration') == helper['id'])
    occurrences = sum(node.get('referencedDeclaration') == helper['id']
                      for ast in source.asts for node in nodes(ast))
    require(occurrences == 2 and
            references == Counter({(SERVICES, 'withdrawCapitalCash'): 1, (SERVICES, 'flushBurn'): 1}),
            f'Unexpected Services._send references: {references}')

    for contract, signature, selector in (
        (SERVICES, 'withdrawCapitalCash()', 'f933301f'), (SERVICES, 'flushBurn(uint248)', '8ad1ff6e'),
        ('SecurityPoolCapitalLedger', 'flushBurn()', '8d949f20'),
        ('SecurityPoolSettlement', 'withdrawServiceFees()', 'd72e481d'),
    ):
        require(source.dispatch(contract, signature) == selector, f'Changed selector for {signature}')
    burn = source.member('Constants', 'BURN_ADDRESS')
    require(burn['constant'] and burn['typeDescriptions']['typeString'] == 'address', 'Expected burn constant')
    return int(source.text(burn['value']), 16)


def check_capital_delivery(source):
    capital = 'SecurityPoolCapitalLedger'
    source.census('SecurityPoolCapitalState', 'entered', ['entered = true', 'entered = false'], 2)
    source.body(capital, 'nonReentrant', [
        '_requireInitialized();', "require(!entered, 'Capital operation active');",
        'entered = true;', '_', 'entered = false;',
    ])
    source.body(capital, '_creditEarnings', [
        'if (ethAmount == 0) return;',
        'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);',
    ])
    source.body(capital, 'flushBurn', [
        'uint256 amount = pendingBurnCash;', 'pendingBurnCash = 0;',
        '_sendCollateral(Constants.BURN_ADDRESS, amount);',
        'if (amount != 0) emit UnassignedFeesBurned(amount);',
    ], ('nonReentrant',))
    source.body('SecurityPoolCapitalState', '_sendCollateral', [
        'if (amount == 0) return;',
        'if (pendingServiceCash != 0) { pendingServiceCash = 0; ICapitalServiceCash(services).withdrawCapitalCash(); }',
        'Collateral.send(ICollateralConfig(ICapitalHost(address(this)).securityPool()).collateralToken(), recipient, amount);',
    ])
    source.body('SecurityPoolSettlement', 'withdrawServiceFees', [
        "require(msg.sender == services, 'Only settlement services');", 'uint256 amount = pendingServiceFees;',
        'pendingServiceFees = 0;', 'Collateral.send(collateralToken, services, amount);',
    ], ('nonReentrant',))


def check_mutations(solc, sources, compile_projection):
    # Bypass the byte pins so these regressions exercise the typed checks.
    mutations = (
        ("require(amount != 0, 'No assigned capital cash');", '',
         'Unexpected body for SecurityPoolServices.withdrawCapitalCash'),
        ('if (amount == 0) return;\n\t\tISecurityPoolServiceRoot(securityPool).settlement().withdrawServiceFees();',
         'ISecurityPoolServiceRoot(securityPool).settlement().withdrawServiceFees();',
         'Unexpected body for SecurityPoolServices.flushBurn'),
        ('pendingBurnCash[universeId] = 0;', 'pendingBurnCash[universeId] = 1;',
         'Unexpected writers for SecurityPoolServices.pendingBurnCash'),
        ('function _send(', 'function unsoundSend() external { _send(msg.sender, 0); }\n\tfunction _send(',
         'Unexpected Services._send references'),
    )
    settings = {'outputSelection': {'*': {'': ['ast']}, SERVICE_PATH: {'*': ['evm.methodIdentifiers']}}}
    original = sources[SERVICE_PATH]
    for old, new, diagnostic in mutations:
        require(original.count(old) == 1, f'Expected unique mutation site: {old}')
        altered = original.replace(old, new, 1)
        inputs = {**sources, SERVICE_PATH: altered}
        output = compile_projection(solc, inputs, settings)
        try:
            with redirect_stdout(StringIO()):
                check_queues(Source(inputs, output))
        except SystemExit as error:
            require(str(error).startswith(diagnostic), f'Wrong mutation rejection: {error}')
        else:
            raise SystemExit(f'Mutation was accepted: {diagnostic}')
    print('PASS: rejected each missing caller guard, a nonzero queue writer and an extra helper caller')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = (shutil.which(arg) for arg in (args.solc, args.lean))
    require(solc and lean, 'Supply pinned native solc 0.8.35 and Lean 4.36.0')
    solc, lean = (str(Path(tool).resolve()) for tool in (solc, lean))
    compiler_bytes = Path(solc).read_bytes()
    require(compiler_bytes.startswith(b'\x7fELF') and hashlib.sha256(compiler_bytes).hexdigest() ==
            'fa8ac9a32d301ad023a36ee5a29f8e291fe3200c60244e43c142539e82a617f4',
            'Expected the pinned Linux x86-64 ELF solc 0.8.35')
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    for path in (INV59 / 'replay.py', REPO / 'bun.lock', REPO / 'tooling/contracts/uniswap-deployment.mts',
                 INV58 / 'Withdrawal/replay.py'):
        pin(path)
    check_catalogue(REPO / 'docs/reference/invariants.html')
    install = load(INV59 / 'Installation/replay.py')
    sources, output = compile_current(solc, install['compile_projection'])
    check_delta(sources)
    source = Source(sources, output)
    burn = check_queues(source)
    check_capital_delivery(source)
    check_mutations(solc, sources, install['compile_projection'])
    install['check_installation'](source)
    load(INV59 / 'Payout/replay.py')['check_owner'](source)
    load(INV59 / 'EntryReads/replay.py')['check_entries'](source)
    delivery = load(INV59 / 'CanonicalDelivery/replay.py')
    delivery['check_balance_calls'](source)
    delivery['check_installation_edges'](source)
    collection = load(INV59 / 'Collection/replay.py')
    collection['validate'](collection['production_source'](sources, output),
                           json.loads(pin(INV59 / 'Collection/declarations.json')))
    settlement = load(INV59 / 'ClaimSettlement/replay.py')
    for check in ('check_checkpoint', 'check_tree', 'check_settlement'):
        settlement[check](source)
    audit = load(INV59 / 'ServiceWrites/replay.py')
    weth = load(INV58 / 'CanonicalWithdrawal/replay.py')
    weth['check_weth'](weth['withdrawal_dependency'](), solc)
    weth_runtime = install['compiled_weth'](solc, sources)
    print('PASS: merged Services guards and writer census, installation, collection, claim and WETH bindings')
    replay_lean(lean, audit['compile_module'], burn, weth_runtime)


def replay_lean(lean, compile_module, burn, weth_runtime):
    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((INV59, 'Base'), (INV59 / 'Payout', ''))
        for module in ('Model', 'Source', 'Proof')
    }
    modules.update({
        'ServiceWrites': INV59 / 'ServiceWrites/ServiceWrites.lean',
        'Inv58': INV58 / 'Inv58.lean',
        'Accounting': INV58 / 'Withdrawal/Accounting.lean',
        'Canonical': INV58 / 'CanonicalWithdrawal/Canonical.lean',
        'Delivery': INV59 / 'CanonicalDelivery/Delivery.lean',
        'EntryReads': INV59 / 'EntryReads/EntryReads.lean',
        'Installation': INV59 / 'Installation/Installation.lean',
        'InstalledPayments': INV59 / 'InstalledPayments/InstalledPayments.lean',
        'PaymentExamples': INV59 / 'InstalledPayments/PaymentExamples.lean',
    })
    with TemporaryDirectory(prefix='inv59-current-') as directory:
        work = Path(directory)
        (work / 'WethRuntime.lean').write_text(
            f'namespace Inv59Installation\ndef compiledWeth : String := "{weth_runtime}"\n'
            'end Inv59Installation\n')
        for module, path in modules.items():
            content = pin(path).decode().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            (work / f'{module}.lean').write_text(content)
        for name in ('Current', 'ObservedBurn', 'QueuePayments', 'WithdrawalCallbacks', 'BurnCallbacks'):
            local = (HERE / f'{name}.lean').read_text()
            roots = re.findall(r'^#print axioms ([\w.]+)$', local, re.M)
            declarations = re.findall(r'^theorem (\w+)', local, re.M)
            require(roots == declarations, f'Unexpected theorem inventory in {name}')
            (work / f'{name}.lean').write_text(local)
        order = list(modules)
        order.insert(order.index('Installation'), 'WethRuntime')
        reports = StringIO()
        with redirect_stdout(reports):
            count = sum(compile_module(work, lean, module) for module in (*order, 'Current', 'ObservedBurn', 'QueuePayments', 'WithdrawalCallbacks', 'BurnCallbacks'))
        report = reports.getvalue()
        print(report, end='')
        require(hashlib.sha256(report.encode()).hexdigest() == AXIOM_REPORT_SHA256,
                f'Changed exact axiom reports: {hashlib.sha256(report.encode()).hexdigest()}')
    print(f'PASS: {count} exact INV-59 axiom reports at {CURRENT}')


if __name__ == '__main__':
    main()
