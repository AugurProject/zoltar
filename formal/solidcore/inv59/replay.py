#!/usr/bin/env python3
"""Check the pinned Solidity projection and compile only the INV-59 proofs."""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '3cb143ecc5d02b4683f8d2639c0fa1993a699673'


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=REPO, **kwargs)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def nodes(tree):
    if isinstance(tree, dict):
        if 'nodeType' in tree:
            yield tree
        for child in tree.values():
            yield from nodes(child)
    elif isinstance(tree, list):
        for child in tree:
            yield from nodes(child)


def compile_sources(solc):
    require(b'Version: 0.8.35+commit.47b9dedd' in run(solc, '--version'), 'Expected solc 0.8.35')
    paths = ('solidity/contracts', 'solidity/ts/compile.ts', 'docs/reference/invariants.html')
    require(not run('git', 'diff', '--name-only', BASELINE, '--', *paths),
            f'Compiler inputs or catalogue differ from {BASELINE}')
    require(not list(set((REPO / 'solidity/contracts').rglob('*.sol')) -
                     {REPO / path for path in run('git', 'ls-tree', '-r', '--name-only', BASELINE,
                                                 'solidity/contracts').decode().splitlines()}),
            'Unexpected Solidity inputs outside the baseline')
    sources = json.loads(run('bun', '-e', '''
import {loadContractSources, createMainCompilerSources} from './solidity/ts/compile.ts'
console.log(JSON.stringify(Object.fromEntries(createMainCompilerSources(await loadContractSources()))))
'''))
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': source} for name, source in sources.items()},
        'settings': {'outputSelection': {
            '*': {'': ['ast']},
            'contracts/statoblast/SecurityPoolServices.sol': {'*': ['evm.methodIdentifiers']},
            'contracts/statoblast/SecurityPoolCapitalLedger.sol': {'*': ['evm.methodIdentifiers']},
            'contracts/statoblast/SecurityPoolSettlement.sol': {'*': ['evm.methodIdentifiers']},
            'contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol': {'*': ['evm.methodIdentifiers']},
            'contracts/IERC20.sol': {'*': ['evm.methodIdentifiers']},
        }},
    }
    output = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources, output


class Source:
    def __init__(self, sources, output):
        self.texts = {entry['id']: sources[path].encode() for path, entry in output['sources'].items()}
        self.asts = [entry['ast'] for entry in output['sources'].values()]
        self.contracts = {node['name']: node for ast in self.asts for node in ast['nodes']
                          if node['nodeType'] == 'ContractDefinition'}
        self.abi = {name: contract['evm']['methodIdentifiers']
                    for contracts in output['contracts'].values()
                    for name, contract in contracts.items()}

    def text(self, node):
        start, size, file = map(int, node['src'].split(':'))
        return self.texts[file][start:start + size].decode()

    def member(self, contract, name):
        member, = (node for node in self.contracts[contract]['nodes'] if node.get('name') == name)
        return member

    def body(self, contract, name, statements, modifiers=()):
        member = self.member(contract, name)
        actual = [self.text(node) for node in member['body']['statements']]
        normalize = lambda value: ' '.join(value.removesuffix(';').split())
        require(list(map(normalize, actual)) == list(map(normalize, statements)),
                f'Unexpected body for {contract}.{name}: {actual}')
        require(tuple(self.text(node['modifierName']) for node in member.get('modifiers', [])) == modifiers,
                f'Unexpected modifiers for {contract}.{name}')

    def census(self, contract, field, expected, reads):
        declaration = self.member(contract, field)['id']
        writes = []
        refs = []
        for ast in self.asts:
            for node in nodes(ast):
                if node.get('referencedDeclaration') == declaration:
                    refs.append(node['id'])
                if node['nodeType'] == 'Assignment':
                    lhs = node['leftHandSide']
                    base = lhs['baseExpression'] if lhs['nodeType'] == 'IndexAccess' else lhs
                    if base.get('referencedDeclaration') == declaration:
                        writes.append(self.text(node))
        require(Counter(writes) == Counter(expected), f'Unexpected writers for {contract}.{field}: {writes}')
        require(len(refs) == len(writes) + reads, f'Unexpected uses of {contract}.{field}: {len(refs)}')
        print(f'{contract}.{field}: {len(refs)} resolved uses, {len(writes)} assignments')
        for write in writes:
            print(f'  {write}')

    def dispatch(self, contract, signature):
        selector = self.abi[contract][signature]
        require(re.fullmatch('[0-9a-f]{8}', selector), f'Invalid selector: {selector}')
        print(f'{contract}.{signature}: 0x{selector}')
        return selector


def project(source):
    services = 'SecurityPoolServices'
    ledger = 'SecurityPoolCapitalLedger'
    state = 'SecurityPoolCapitalState'
    settlement = 'SecurityPoolSettlement'
    source.census(services, 'pendingCapitalCash', [
        'pendingCapitalCash[address(capital)] += resolutionFee',
        'pendingCapitalCash[address(capital)] += amount',
        'pendingCapitalCash[msg.sender] = 0',
    ], reads=1)
    source.census(services, 'pendingBurnCash', [
        'pendingBurnCash[universeId] += amount', 'pendingBurnCash[universeId] = 0',
    ], reads=1)
    source.census(state, 'pendingBurnCash', [
        'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount)',
        'pendingBurnCash = 0',
    ], reads=1)
    source.census(state, 'pendingServiceCash', ['pendingServiceCash += cash'] * 2 + ['pendingServiceCash = 0'], reads=1)
    source.census(settlement, 'pendingServiceFees', [
        'pendingServiceFees += feesAttoEth', 'pendingServiceFees = 0',
    ], reads=1)
    burn_writer = source.member(services, '_burn')
    require(burn_writer['visibility'] == 'private' and not any(
        node.get('referencedDeclaration') == burn_writer['id']
        for ast in source.asts for node in nodes(ast)), 'Services._burn acquired a caller')
    cap_lookup = 'SecurityPoolCapitalLedger capital = root.capitalLedger(universeId);'
    source.body(services, 'onQuestionFinalityChanged', [
        'ISecurityPoolServiceRoot root = ISecurityPoolServiceRoot(securityPool);',
        'uint248 universeId = pool.universeId();', cap_lookup, 'capital.checkpoint();',
        'uint48 finalAfter = nativeFinalAfter == 0 ? 0 : root.securityPoolTimeForNative(universeId, nativeFinalAfter);',
        '(SecurityPoolSettlement.Snapshot memory snapshot, uint256 resolutionFee) = root.settlement().scheduleFinality(address(pool), finalAfter, root.securityPoolTime(universeId), root.annualFeeBps() * root.resolutionFeePeriod());',
        'snapshot.earnedFeesAttoEth -= resolutionFee;', '_creditSnapshot(universeId, snapshot);',
        'if (resolutionFee == 0) return;', 'emit ResolutionFeeCharged(universeId, pool.questionId(), resolutionFee);',
        'pendingCapitalCash[address(capital)] += resolutionFee;', 'capital.fundDeferredResolutionFees(resolutionFee);',
    ], ('onlySecurityPool',))
    source.body(services, '_creditSnapshot', [
        '_creditUniverse(universeId, snapshot.earnedFeesAttoEth, snapshot.demandAttoEth);',
    ])
    source.body(services, '_creditUniverse', [
        'SecurityPoolCapitalLedger capital = ISecurityPoolServiceRoot(securityPool).capitalLedger(universeId);',
        'if (fees != 0) _creditTimedFees(capital, fees);', 'capital.synchronizeDemand(demand);',
    ])
    source.body(services, '_creditTimedFees', [
        'pendingCapitalCash[address(capital)] += amount;', 'capital.creditDeferredTimedFees(amount);',
    ])
    source.body(services, '_burn', [
        'if (amount == 0) return;', 'pendingBurnCash[universeId] += amount;',
    ])
    pull = 'ISecurityPoolServiceRoot(securityPool).settlement().withdrawServiceFees();'
    source.body(services, 'withdrawCapitalCash', [
        'uint256 amount = pendingCapitalCash[msg.sender];', "require(amount != 0, 'No assigned capital cash');",
        'pendingCapitalCash[msg.sender] = 0;', pull, '_send(msg.sender, amount);',
    ], ('nonReentrant',))
    source.body(services, 'flushBurn', [
        'uint256 amount = pendingBurnCash[universeId];', 'pendingBurnCash[universeId] = 0;',
        'if (amount == 0) return;', pull, '_send(Constants.BURN_ADDRESS, amount);',
        'emit UnusedServiceCashBurned(universeId, amount);',
    ], ('nonReentrant',))
    source.body(services, '_send', [
        'if (amount == 0) return;',
        'Collateral.send(ICollateralConfig(securityPool).collateralToken(), recipient, amount);',
    ])
    source.body(settlement, 'withdrawServiceFees', [
        "require(msg.sender == services, 'Only settlement services');", 'uint256 amount = pendingServiceFees;',
        'pendingServiceFees = 0;', 'Collateral.send(collateralToken, services, amount);',
    ], ('nonReentrant',))
    source.body(ledger, '_creditEarnings', [
        'if (ethAmount == 0) return;',
        'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);',
    ])
    source.body(ledger, 'flushBurn', [
        'uint256 amount = pendingBurnCash;', 'pendingBurnCash = 0;',
        '_sendCollateral(Constants.BURN_ADDRESS, amount);',
        'if (amount != 0) emit UnassignedFeesBurned(amount);',
    ], ('nonReentrant',))
    source.body(state, '_sendCollateral', [
        'if (amount == 0) return;',
        'if (pendingServiceCash != 0) { pendingServiceCash = 0; ICapitalServiceCash(services).withdrawCapitalCash(); }',
        'Collateral.send(ICollateralConfig(ICapitalHost(address(this)).securityPool()).collateralToken(), recipient, amount);',
    ])
    source.body(ledger, 'creditDeferredTimedFees', ['pendingServiceCash += cash;', '_creditEarnings(cash);'], ('onlyServices',))
    source.body(ledger, 'fundDeferredResolutionFees', [
        "require(!importing, 'Capital imports are not complete');", '_checkpointAccounting();',
        'pendingServiceCash += cash;', 'resolutionFeeStreams.addStream(cash);',
    ], ('onlyServices',))
    source.body(ledger, 'claimEarnings', [
        '_checkpointAccounting();',
        'DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.claimEarnings, (recipient)));',
    ], ('nonReentrant',))
    delegate = 'SecurityPoolCapitalLifecycleDelegate'
    source.body(delegate, 'claimEarnings', [
        "require(recipient != address(0) && recipient != address(this), 'Invalid earnings recipient');",
        '_settleOwner(_capitalOwner());', 'Owner storage owner = owners[_capitalOwner()].account;',
        'uint256 ethAmount = owner.feesAttoEth;', 'owner.feesAttoEth = 0;',
        '_sendCollateral(recipient, ethAmount);', 'emit EarningsClaimed(_capitalOwner(), ethAmount);',
    ], ('onlyDelegateCall',))
    source.body('DelegateCall', 'invoke', [
        'bool success;', '(success, returnData) = target.delegatecall(callData);',
        'if (!success) bubbleRevert(returnData);',
    ])
    source.body('DelegateCall', 'bubbleRevert', [
        "assembly ('memory-safe') { revert(add(revertData, 0x20), mload(revertData)) }",
    ])
    source.body('Collateral', 'send', [
        'if (amount == 0) return;', 'uint256 beforeBalance = token.balanceOf(to);',
        'uint256 beforeSender = token.balanceOf(address(this));', 'token.safeTransfer(to, amount);',
        "require(token.balanceOf(to) == beforeBalance + amount && token.balanceOf(address(this)) + amount == beforeSender, 'Collateral transfer amount mismatch');",
    ])
    source.body('SafeERC20Ops', 'safeTransfer', [
        '_callOptionalReturn(token, abi.encodeCall(IERC20.transfer, (receiver, amount)));',
    ])
    source.body('SafeERC20Ops', '_callOptionalReturn', [
        "require(address(token).code.length > 0, 'SafeERC20Ops token address must contain contract code');",
        '(bool success, bytes memory returnData) = address(token).call(callData);',
        "require(success, 'SafeERC20Ops token call reverted');",
        "if (returnData.length > 0) { require(abi.decode(returnData, (bool)), 'SafeERC20Ops token returned false from ERC20 call'); }",
    ])
    for contract, message in [(services, 'Service operation active'), (ledger, 'Capital operation active'),
                              (settlement, 'Settlement reentry')]:
        prefix = ['_requireInitialized();'] if contract == ledger else []
        source.body(contract, 'nonReentrant', prefix + [
            f"require(!entered, '{message}');", 'entered = true;', '_', 'entered = false;',
        ])
    for contract, signature in [
        (services, 'withdrawCapitalCash()'), (services, 'flushBurn(uint248)'),
        (ledger, 'flushBurn()'), (ledger, 'claimEarnings(address)'), (delegate, 'claimEarnings(address)'),
        (settlement, 'withdrawServiceFees()'), ('IERC20', 'transfer(address,uint256)'),
    ]:
        source.dispatch(contract, signature)
    root = 'SecurityPool'
    require(source.member(root, 'capitalLedger')['typeDescriptions']['typeString'] ==
            'mapping(uint248 => contract SecurityPoolCapitalLedger)', 'Expected canonical capital mapping')
    source.census(root, 'capitalLedger', ['capitalLedger[universeId] = capital'], reads=7)
    source.body(root, '_createCapital', [
        'capital = deployers.capital.create(capitalImplementation, universeId);',
        'ICapitalFeeStreams purchaseStreams = ICapitalFeeStreams(address(deployers.fees.create(address(capital), purchaseFeePeriod)));',
        'ICapitalFeeStreams resolutionStreams = ICapitalFeeStreams(address(deployers.fees.create(address(capital), resolutionFeePeriod)));',
        'capital.initialize(deployers.commitments.create(address(capital)), purchaseStreams, resolutionStreams, forkController, address(services));',
        'capitalLedger[universeId] = capital;', 'emit UniversePrepared(universeId, address(capital));',
    ])
    burn = source.member('Constants', 'BURN_ADDRESS')
    require(burn['constant'] and burn['typeDescriptions']['typeString'] == 'address', 'Expected address constant')
    return int(source.text(burn['value']), 16)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies with bun install --frozen-lockfile')
    solc = shutil.which(args.solc)
    lean = shutil.which(args.lean)
    require(solc and lean, 'Supply solc 0.8.35 and Lean 4.36.0 with --solc and --lean')
    require(b'version 4.36.0' in run(lean, '--version'), 'Expected Lean 4.36.0')
    burn = project(Source(*compile_sources(solc)))
    with TemporaryDirectory(prefix='inv59-') as directory:
        work = Path(directory)
        for name in ['Model.lean', 'Proof.lean']:
            shutil.copyfile(HERE / name, work / name)
        # Emit the projection only after the typed production bodies match.
        template = (HERE / 'Source.lean.in').read_text()
        (work / 'Source.lean').write_text(template.replace('@BURN_ADDRESS@', str(burn)))
        environment = dict(os.environ, LEAN_PATH=str(work))
        for module in ['Model', 'Source', 'Proof']:
            result = subprocess.run([lean, '-o', module + '.olean', module + '.lean'],
                                    cwd=work, env=environment, check=True, capture_output=True, text=True)
            print(result.stdout, end='')
            require(not result.stderr and 'warning:' not in result.stdout, result.stderr or result.stdout)
            for axioms in re.findall(r'depends on axioms: \[(.*?)\]', result.stdout):
                require(set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                        f'Unexpected axioms: {axioms}')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stdout or error.stderr or str(error)) from error
