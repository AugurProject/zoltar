"""Rebuild INV12 Journal imports and replay the compiled coordinator's funding boundary."""

import argparse
from contextlib import contextmanager, nullcontext
from itertools import groupby
import json
import os
from pathlib import Path
import runpy
import socket
import subprocess
import sys
import time
from tempfile import TemporaryDirectory
from unittest.mock import patch
from urllib.request import Request, urlopen
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASE = '9bcb2702de'
COORDINATOR = 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned_journal():
    paths = ['formal/solidcore/inv12/Journal', 'solidity/contracts']
    PR3.require_clean(REPO, BASE, paths)
    extra = subprocess.check_output(['git', 'ls-files', '--others', '--exclude-standard', '--', *paths], cwd=REPO)
    require(not extra, f'Unexpected untracked input: {extra.decode()}')


def compile_fixture(solc):
    fixture = HERE.relative_to(REPO).as_posix() + '/Fixture.sol'
    choice = runpy.run_path(str(HERE.parent / 'Choices/check.py'))
    sources = choice['solidity_inputs']()
    sources[fixture] = {'content': (HERE / 'Fixture.sol').read_text()}
    settings = {'remappings': [f'@openzeppelin/={choice["OZ"]}'], 'optimizer': {'enabled': True, 'runs': 200}, 'viaIR': True, 'evmVersion': 'cancun',
                'outputSelection': {fixture: {'Fixture': ['evm.bytecode.object', 'evm.methodIdentifiers']},
                                    COORDINATOR: {'SecurityPoolForkCoordinator': [
                                        'storageLayout', 'evm.methodIdentifiers']}}}
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], cwd=REPO,
        input=json.dumps({'language': 'Solidity', 'sources': sources,
                          'settings': settings}), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    contracts = output['contracts']
    return contracts[fixture]['Fixture']['evm'], contracts[COORDINATOR]['SecurityPoolForkCoordinator']


@contextmanager
def chain(anvil, work):
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    url = f'http://127.0.0.1:{port}'

    def rpc(method, *params):
        payload = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params}).encode()
        with urlopen(Request(url, payload, {'Content-Type': 'application/json'}), timeout=10) as response:
            result = json.load(response)
        require('error' not in result, f'{method}: {result.get("error")}')
        return result['result']

    with (work / 'anvil.log').open('w') as log:
        proc = subprocess.Popen([anvil, '--port', str(port), '--timestamp', '1', '--hardfork', 'cancun', '--no-mining', '--steps-tracing'],
                                stdout=log, stderr=subprocess.STDOUT)
        try:
            for _ in range(100):
                try:
                    rpc('eth_chainId')
                    break
                except OSError:
                    require(proc.poll() is None, (work / 'anvil.log').read_text())
                    time.sleep(0.05)
            else:
                raise SystemExit('Anvil did not start')
            yield rpc
        finally:
            proc.terminate()
            proc.wait(timeout=10)


def concrete(anvil, work, fixture, coordinator):
    layout = coordinator['storageLayout']
    forks = next(s for s in layout['storage'] if s['label'] == 'forks')
    row = layout['types'][layout['types'][forks['type']]['value']]['members']
    fields = {m['label']: (int(m['slot']), m['offset']) for m in row}
    expected = {'cash': (2, 0), 'assignedCash': (4, 0), 'neutralCash': (5, 0),
                'recoveredUnits': (6, 0), 'frozen': (7, 0), 'recoveryFunded': (7, 1),
                'migrationPrepared': (7, 2)}
    require(all(fields[name] == value for name, value in expected.items()), f'Unexpected Fork layout: {fields}')
    branches = next(s for s in layout['storage'] if s['label'] == 'branches')
    branch = layout['types'][layout['types'][branches['type']]['value']]['members']
    flags = {m['label']: (int(m['slot']), m['offset']) for m in branch}
    require(flags['prepared'] == (5, 0) and flags['started'] == (5, 1),
            f'Unexpected Branch flags: {flags}')
    with chain(anvil, work) as rpc:
        owner = rpc('eth_accounts')[0]

        def send(to, data, success=True):
            tx = {'from': owner, 'data': data, 'gas': hex(15_000_000)}
            if to is not None:
                tx['to'] = to
            tx_hash = rpc('eth_sendTransaction', tx)
            rpc('evm_mine')
            receipt = rpc('eth_getTransactionReceipt', tx_hash)
            require(receipt['status'] == ('0x1' if success else '0x0'), f'Unexpected execution: {receipt}')
            return tx_hash, receipt

        def calldata(artifact, sig, *args):
            return '0x' + artifact['methodIdentifiers'][sig] + ''.join(f'{a:064x}' for a in args)

        def read(to, artifact, sig, *args):
            return rpc('eth_call', {'from': owner, 'to': to, 'data': calldata(artifact, sig, *args)}, 'latest')

        mock = send(None, '0x' + fixture['bytecode']['object'])[1]['contractAddress']
        coord = coordinator['evm']

        def deploy():
            predicted = '0x' + read(mock, fixture, 'deploy()')[-40:]
            send(mock, calldata(fixture, 'deploy()'))
            return predicted

        chosen = deploy()
        inline = deploy()
        starting = deploy()
        base = int(rpc('web3_sha3', f'0x{7:064x}{int(forks["slot"]):064x}'), 16)

        def words(address):
            return [int(rpc('eth_getStorageAt', address, hex(base + i), 'latest'), 16) for i in range(8)]

        def row_is(address, expected):
            actual = words(address)
            require(actual == expected, f'Unexpected fork row: {actual} != {expected}')

        def trace(tx_hash):
            return rpc('debug_traceTransaction', tx_hash, {'disableMemory': True, 'disableStorage': True})

        def writes(execution, offsets, origin=base):
            stores = [(int(s['stack'][-1], 16) - origin, int(s['stack'][-2], 16))
                      for s in execution['structLogs'] if s['depth'] == 1 and s['op'] == 'SSTORE']
            return [(offset, value) for offset, value in stores if offset in offsets]

        def reverted_with(execution, reason):
            data = bytes.fromhex(execution['returnValue'].removeprefix('0x'))
            expected = reason.encode()
            require(data[:4] == bytes.fromhex('08c379a0') and data[68:68 + len(expected)] == expected,
                    f'Expected revert: {reason}')

        def recover(address, success=True):
            tx_hash, receipt = send(
                address, calldata(coord, 'recoverUnchosenCash(uint248,uint256,uint256)', 7, 3, 1), success)
            execution = trace(tx_hash)
            if success:
                signature = 'NeutralCashRecovered(uint248,uint256,address,uint256,uint256)'
                topic = rpc('web3_sha3', '0x' + signature.encode().hex())
                logs = [event for event in receipt['logs']
                        if event['address'].lower() == address.lower() and event['topics'][0] == topic]
                require(len(logs) == 1 and [int(t, 16) for t in logs[0]['topics'][1:]] == [7, 3, int(owner, 16)]
                        and int(logs[0]['data'][2:66], 16) == 1, 'Recovery receipt identity changed')
            return execution

        row_is(chosen, [0] * 8)
        row_is(inline, [0] * 8)
        early = recover(inline, False)
        reverted_with(early, 'Fork choices still open')
        require((7, 1) in writes(early, {7}), 'Pre-deadline call did not execute inline freeze')
        require(not writes(early, {5}), 'Pre-deadline call reached neutral write')
        row_is(inline, [0] * 8)

        send(chosen, calldata(coord, 'choose(uint248,uint256)', 7, 0))
        send(chosen, calldata(coord, 'prepareSourceMigration(uint248)', 7))
        prior = [0, 10, 100, 10, 40, 0, 0, 0x10001]
        row_is(chosen, prior)
        child = int(rpc('web3_sha3', f'0x{7:064x}{0:064x}'), 16) % 2**248
        raw = read(chosen, coord, 'branches(uint248)', child)[2:]
        values = [int(raw[i:i + 64], 16) for i in range(0, len(raw), 64)]
        require(values[:5] == [7, 0, 2, 4, 40], f'Unexpected chosen child counters: {values}')

        send(mock, calldata(fixture, 'setFailConsumption(bool)', 1))
        deadline = int(read(mock, fixture, 'deadline()'), 16)
        rpc('evm_setNextBlockTimestamp', deadline)
        failed = recover(chosen, False)
        reverted_with(failed, 'Fixture rejects share consumption')
        require(writes(failed, {5, 7}) == [(7, 0x10101), (5, 60)], 'Rolled-back write boundary changed')
        row_is(chosen, prior)
        require(int(read(mock, fixture, 'withdrawals()'), 16) == 0, 'Withdrawal escaped rollback')
        row_is(inline, [0] * 8)
        failed_inline = recover(inline, False)
        require(writes(failed_inline, {5, 7}) == [(7, 1), (7, 0x101), (5, 100)],
                'Rolled-back inline freeze/funding boundary changed')
        row_is(inline, [0] * 8)

        send(mock, calldata(fixture, 'setFailConsumption(bool)', 0))
        first = recover(chosen)
        require(writes(first, {5, 7}) == [(7, 0x10101), (5, 60)], 'First funding stores changed')
        row_is(chosen, [0, 10, 100, 10, 40, 60, 1, 0x10101])
        require(int(read(mock, fixture, 'withdrawn()'), 16) == 60, 'Withdrawal amount differs from write')
        later = recover(chosen)
        require(not writes(later, {5, 7}), 'Later recovery reinitialized funding')
        row_is(chosen, [0, 10, 100, 10, 40, 60, 2, 0x10101])
        require(int(read(mock, fixture, 'withdrawals()'), 16) == 1, 'Later recovery withdrew again')
        first_inline = recover(inline)
        require(writes(first_inline, {5, 7}) == [(7, 1), (7, 0x101), (5, 100)],
                'First inline funding stores changed')
        row_is(inline, [0, 10, 100, 10, 0, 100, 1, 0x101])

        # An unprepared, unchosen child exercises both writes in one startBranch.
        branch_base = int(rpc('web3_sha3', f'0x{child:064x}{int(branches["slot"]):064x}'), 16)

        def start(success):
            return trace(send(starting, calldata(coord, 'startBranch(uint248,uint256)', 7, 0), success)[0])

        def branch_flags():
            return int(rpc('eth_getStorageAt', starting, hex(branch_base + 5), 'latest'), 16) & 0xFFFF

        def start_writes(execution):
            require(writes(execution, {7}) == [(7, 1), (7, 0x10001)], 'Start migration stores changed')
            branch_writes = writes(execution, {5}, branch_base)
            transitions = [flags for flags, _ in groupby(value & 0xFFFF for _, value in branch_writes)]
            require(transitions == [1, 0x101], f'Start child stores changed: {branch_writes}')

        row_is(starting, [0] * 8)
        require(branch_flags() == 0, 'Child already prepared')
        send(mock, calldata(fixture, 'setFailCreateChild(bool)', 1))
        failed_start = start(False)
        reverted_with(failed_start, 'Fixture rejects child creation')
        start_writes(failed_start)
        row_is(starting, [0] * 8)
        require(branch_flags() == 0, 'Child preparation escaped rollback')
        send(mock, calldata(fixture, 'setFailCreateChild(bool)', 0))
        start_writes(start(True))
        row_is(starting, [0, 10, 100, 10, 0, 0, 0, 0x10001])
        require(branch_flags() == 0x101, 'Start did not commit child preparation')
        first_started = recover(starting)
        require(writes(first_started, {5, 7}) == [(7, 0x10101), (5, 100)],
                'Recovery did not preserve the migration byte from startBranch')
        row_is(starting, [0, 10, 100, 10, 0, 100, 1, 0x10101])
        require(branch_flags() == 0x101, 'Recovery changed the started child')
    print('Compiled coordinator replay passed')


REPORTS = {
    'FirstFunding': {'funded_step', 'firstness', 'predeadline', 'rollback', 'first_write',
                     'staged_start', 'recovery_preserves_migration', 'journal_prefix_events', 'later_recovery', 'funded_suffix', 'slots_run', 'committed_attempt', 'journal_first_funding'},
    'FirstFundingExamples': {'early', 'failed', 'first', 'later', 'inline', 'same_journal', 'finalizer_paths', 'finalizer_guards', 'start_branch', 'retimed_prefix', 'inline_journal'},
}


def proofs(args, work):
    journal = runpy.run_path(str(HERE.parent / 'Journal/replay.py'))
    with patch.dict(journal['main'].__globals__,
                    {'TemporaryDirectory': lambda **_: nullcontext(work)}), patch.object(
                        sys, 'argv', [sys.argv[0], '--lean', args.lean, '--solc', args.solc,
                                      '--solidcore', str(args.solidcore)]):
        journal['main']()
    core = args.solidcore.resolve()
    roots = [work, work / 'delivery', core / '.lake/build/lib/lean',
             *sorted((core / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)
    audit = runpy.run_path(str(HERE.parent / 'RecoveryBoundary/replay.py'))['audit']
    for name, theorems in REPORTS.items():
        path = work / f'{name}.lean'
        path.write_bytes((HERE / path.name).read_bytes())
        output = subprocess.check_output(
            [args.lean, '-DwarningAsError=true', '-o', str(path.with_suffix('.olean')), path.name],
            cwd=work, env=env, text=True, stderr=subprocess.STDOUT)
        audit.__globals__['THEOREMS'] = theorems
        audit.__globals__['NAMESPACE'] = 'Inv12.FirstFunding' + ('.Examples' if name.endswith('Examples') else '')
        audit(output)
        print(output, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--solidcore', required=True, type=Path)
    parser.add_argument('--anvil', default='anvil')
    args = parser.parse_args()
    pinned_journal()
    with TemporaryDirectory(prefix='inv12-first-funding-') as tmp:
        work = Path(tmp)
        concrete(args.anvil, work, *compile_fixture(args.solc))
        proofs(args, work)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
