"""Replay the literal INV-58 rights against ordinary supported-token accounting."""
import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

here = Path(__file__).resolve().parent
inv58 = here.parent
baseline = '019f9fc495821e9f28599f1877b0b1dece7f4682'


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind_accounting(binder, sources, result):
    path = binder.OPEN_ORACLE
    source = sources[path].encode()
    contract = binder.named(result['sources'][path]['ast']['nodes'], 'OpenOracle', 'ContractDefinition')
    holder = binder.named(contract['nodes'], 'tokenHolder', 'VariableDeclaration')['id']

    def fragment(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().split())

    bodies = {}
    writers = set()
    for fn in contract['nodes']:
        if fn['nodeType'] != 'FunctionDefinition' or fn['body'] is None:
            continue
        bodies[fn['name']] = fragment(fn['body'])
        for node in binder.walk(fn['body']):
            if node['nodeType'] == 'Assignment' and any(
                n.get('referencedDeclaration') == holder for n in binder.walk(node['leftHandSide'])
            ):
                writers.add(fn['name'])
    binder.require(writers == {'dispute', 'settle', '_withdraw', '_dust', '_credit', 'internalTransferFrom',
                               '_pushOrCredit', '_tryInternalBalanceFull'}, f'Holder writers changed: {writers}')
    clauses = {
        'report': ['if (token1 == token2)', '_getDustAmounts(reporter, token1, token2);',
                   '_tryInternalBalanceFull(reporter, token1, amount1, tryInternalBalance1)',
                   '_tryInternalBalanceFull(reporter, token2, amount2, tryInternalBalance2)'],
        'dispute': ['if (preStateHash != oracleGame[reportId])', 'if (oracle.settlementTimestamp != 0)',
                    'oracle.currentAmount1 = newAmount1;', 'oracle.currentAmount2 = newAmount2;',
                    'oracle.currentReporter = disputer;', '_getDustAmounts(disputer, token1, token2);',
                    'uint256 netToken2Contribution = newAmount2 >= oldAmount2 ? newAmount2 - oldAmount2 : 0;',
                    'uint256 netToken2Receive = newAmount2 < oldAmount2 ? oldAmount2 - newAmount2 : 0;',
                    'tokenHolder[oracle.protocolFeeRecipient][token1] += protocolFee;',
                    'tokenHolder[disputer][token2] += netToken2Receive;',
                    'uint256 token1Contribution = newAmount1 - oldAmount1 + protocolFee;',
                    'newAmount1 + oldAmount1 + fee + protocolFee,',
                    'tokenHolder[previousReporter][token1] += 2 * oldAmount1 + fee;',
                    'uint256 netToken1Contribution = newAmount1 > (oldAmount1) ? newAmount1 - oldAmount1 : 0;',
                    'tokenHolder[oracle.protocolFeeRecipient][token2] += protocolFee;',
                    'uint256 token2Needed = newAmount2 + protocolFee;', 'token2Needed - oldAmount2,',
                    'tokenHolder[disputer][token2] += oldAmount2 - token2Needed;',
                    'newAmount2 + oldAmount2 + fee + protocolFee,',
                    'tokenHolder[previousReporter][token2] += 2 * oldAmount2 + fee;'],
        'settle': ['if (preStateHash != oracleGame[reportId])', 'if (settlementTimestamp != 0)',
                   'oracle.settlementTimestamp = uint48(currentTime);',
                   'tokenHolder[currentReporter][token1] += currentAmount1;',
                   'tokenHolder[currentReporter][token2] += currentAmount2;'],
        '_dust': ['if (tokenHolder[user][token] == 0)', 'tokenHolder[user][token] = 1;'],
        '_credit': ['tokenHolder[recipient][token] = bal == 0 ? amount + 1 : bal + amount;'],
        '_tryInternalBalanceFull': ['uint256 available = internalBalance - 1;',
                                    'fromInternal = available > amount ? amount : available;',
                                    'tokenHolder[owner][token] = internalBalance - fromInternal;',
                                    'uint256 fromExternal = amount - fromInternal;',
                                    '_transferTokens(token, msg.sender, address(this), fromExternal);'],
        'deposit': ['_credit(beneficiary, token, amount);', 'safeTransferFrom(msg.sender, address(this), amount);'],
        'depositFromPermit2': ['to: address(this)', 'requestedAmount: amount', '_credit(beneficiary, permit.permitted.token, amount);'],
        'internalTransferFrom': ['tokenHolder[from][token] = bal - amount;', '_credit(to, token, amount);'],
        '_pushOrCredit': ['tokenHolder[msg.sender][token] = bal - amount;', 'IERC20.transfer.selector, to, amount',
                          'if (!ok) _credit(to, token, amount);'],
    }
    for name, pieces in clauses.items():
        tail = bodies[name]
        for piece in pieces:
            _, found, tail = tail.partition(piece)
            binder.require(found, f'Missing {name} statement: {piece}')
    escrow = sources[binder.ESCROW]
    binder.require('openOracle.report{value: msg.value}(parameters, false, false,' in escrow, 'Escrow funding flags')
    feed = binder.pinned(binder.STATO + 'SharedPoolPriceFeed.sol').decode()
    binder.require('_createReportEscrow(msg.sender,' in feed and 'parameters.currentReporter = address(escrow);' in feed,
                   'Feed sponsor or initial reporter changed')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    binder = load('withdrawal', inv58 / 'Withdrawal/replay.py')
    binder.BASELINE = baseline
    binder.require('Lean (version 4.36.0,' in subprocess.check_output([args.lean, '--version'], text=True), 'Lean version')
    binder.require('0.8.35+commit.47b9dedd' in subprocess.check_output([args.solc, '--version'], text=True), 'solc version')
    binder.check_catalogue()
    model = binder.pinned('docs/reference/security-model.html').decode()
    for clause in ['Transfers deliver exactly the raw units requested.',
                   'unexpected callbacks', 'Recipients must be able to receive the asset',
                   'Users and integrations must still verify post-deployment wiring',
                   'correct EVM execution and atomic rollback']:
        binder.require(clause in model, f'Documented asset/deployment model changed: {clause}')
    sources, result = binder.compile_sources(args.solc)
    binder.bind_source(sources, result)
    bind_accounting(binder, sources, result)
    load('canonical', inv58 / 'CanonicalWithdrawal/replay.py').check_installation(binder)
    deps = ['Inv58.lean', 'Withdrawal/Accounting.lean', 'CanonicalWithdrawal/Canonical.lean',
            'ConfiguredWithdrawal/Direct.lean', 'IndependentRetry/Retry.lean']
    with TemporaryDirectory(prefix='inv58-supported-') as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        for path in deps:
            (work / Path(path).name).write_bytes(binder.pinned('formal/solidcore/inv58/' + path))
        for name in ['Delivery.lean', 'Custody.lean', 'Adapter.lean']:
            (work / name).write_bytes((here / name).read_bytes())
        local_reports = []
        for name in [Path(p).stem for p in deps] + ['Delivery', 'Custody', 'Adapter']:
            report = subprocess.check_output([args.lean, '-DwarningAsError=true', '-o', name + '.olean', name + '.lean'],
                                             cwd=work, env=env, text=True)
            if name in ('Custody', 'Adapter'):
                local_reports.append(report)
        report = ''.join(local_reports)
        binder.require(report == (here / 'axioms.txt').read_text(), 'Unexpected proof report: ' + report)
        print(report, end='')


if __name__ == '__main__':
    main()
