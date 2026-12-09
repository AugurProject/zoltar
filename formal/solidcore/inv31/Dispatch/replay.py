"""Replay the source-bound dispatch proof and compiled normal-path witness."""
import argparse
from hashlib import sha256
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
from tempfile import TemporaryDirectory
import time
from urllib.request import urlopen, Request

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('inv31_check', HERE.parent / 'check.py')
base = importlib.util.module_from_spec(spec)
BASELINE_INPUTS = {
    'Inv31.lean': 'b679130f597f6f9dcc746f488625625fe8fcce7b0fc69a05f3213185655f41f5',
    'check.py': '9d5afa70f85d58e5e4513259ac33234dcba3864e303e2ba84bbc25cb12a12759',
    'sources.sha256': '9febea71064a644df39981c8c9dc012a5e0c127b9acba7d4725204c2b2a5c23f',
}
for filename, expected in BASELINE_INPUTS.items():
    if sha256((HERE.parent / filename).read_bytes()).hexdigest() != expected:
        raise ValueError(f'INV-31 baseline input changed: {filename}')
spec.loader.exec_module(base)


def definition(source, name):
    """Extract an audited declaration, preserving its original body."""
    return re.search(rf'\bfunction {name}\(.*?\n\t}}', source, re.S)[0]


def compile_fixture(solc, sources, identifiers):
    feed = sources[base.CONTRACTS + 'SharedPoolPriceFeed.sol']
    ledger = sources[base.CONTRACTS + 'SecurityPoolCapitalLedger.sol']
    # On main the ledger wrapper, not the feed, filters listed owner operations.
    allowlist = definition(ledger, '_isReportOperation')
    state = sources[base.CONTRACTS + 'SecurityPoolCapitalState.sol']
    names = re.findall(r'selector == this\.(\w+)\.selector', allowlist)
    modifier = re.search(r'\bmodifier onlyPriceFeed\(\) \{.*?\n\t\}', ledger, re.S)[0]
    signatures = {sig.partition('(')[0]: sig for sig in identifiers if sig.partition('(')[0] in names}
    # Unused selectors have their native signatures for the unchanged filter.
    stubs = []
    for name in names:
        if name == 'withdrawPrincipal':
            continue
        signature = signatures[name]
        # Replace tuple spelling with the canonical production struct.
        args = signature[signature.index('(') + 1:-1]
        args = re.sub(r'\([^()]+\)', 'TakeoverBounds calldata', args)
        args = args.replace('[]', '[] calldata')
        stubs.append(f'function {name}({args}) external pure {{ revert(); }}')
    bounds = next((re.search(r'\(([^()]+)\)', sig[sig.index('(') + 1:])[1]
                   for sig in signatures.values() if '((' in sig or ',(' in sig))
    fields = ' '.join(f'{kind} f{i};' for i, kind in enumerate(bounds.split(',')))
    substitutions = {
        'OWNER': definition(state, '_capitalOwner'),
        'WRAPPER': definition(ledger, 'executeReportOperation'),
        'FEED_GUARD': modifier,
        'INITIALIZED': definition(ledger, '_requireInitialized'),
        'REFUND': definition(feed, '_refundExcessBounty'),
        'REGISTER': definition(feed, 'requestSecurityPoolPriceWithOperations'),
        'ALLOWLIST': allowlist,
        'LOOP': definition(feed, '_executeReportOperations'),
        'OVERHEAD': base.numeric_constant(feed, 'REPORT_OPERATION_GAS_OVERHEAD'),
        'MAX_DATA': base.numeric_constant(feed, 'MAXIMUM_REPORT_OPERATION_DATA_BYTES'),
        'MAX_CALLBACK': base.numeric_constant(feed, 'MAXIMUM_REPORT_CALLBACK_GAS'),
        'BASE_CALLBACK': base.numeric_constant(sources[base.CONTRACTS + 'OraclePriceTypes.sol'],
                                               'FEED_SETTLEMENT_CALLBACK_GAS'),
        'SELECTOR_STUBS': f'struct TakeoverBounds {{ {fields} }}\n' + '\n'.join(stubs),
    }
    source = (HERE / 'Fixture.sol.in').read_text()
    for name, value in substitutions.items():
        source = source.replace(f'@{name}@', str(value))
    path = 'Fixture.sol'
    request = {'language': 'Solidity', 'sources': {path: {'content': source}}, 'settings': {
        'outputSelection': {path: {'*': ['evm.bytecode.object', 'evm.deployedBytecode.sourceMap', 'evm.methodIdentifiers']}},
    }}
    result = json.loads(subprocess.check_output([solc, '--base-path', '.', '--standard-json'],
                         input=json.dumps(request), text=True, cwd=base.REPO))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    if errors:
        raise ValueError('\n'.join(errors))
    contracts = result['contracts'][path]
    actual = contracts['SecurityPoolCapitalLedger']['evm']['methodIdentifiers']
    if any(actual.get(signatures[name]) != identifiers[signatures[name]] for name in names):
        raise ValueError('Fixture allowlist selectors differ from compiled ledger')
    return contracts['Feed']['evm'], actual, source


def require(condition, message):
    if not condition:
        raise ValueError(message)


def observe(anvil, feed, ledger_methods, source):
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    command = [anvil, '--port', str(port), '--hardfork', 'osaka', '--timestamp', '1700000000',
               '--base-fee', '0', '--no-mining', '--steps-tracing', '--silent']
    with subprocess.Popen(command, stdout=subprocess.DEVNULL) as node:
        def rpc(method, *params):
            data = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
            request = Request(f'http://127.0.0.1:{port}', data.encode(), {'Content-Type': 'application/json'})
            with urlopen(request, timeout=30) as reply:
                result = json.load(reply)
            if 'error' in result:
                raise ValueError(result['error'])
            return result['result']

        try:
            for attempt in range(100):
                try:
                    sponsor, settler, *_ = rpc('eth_accounts')
                    break
                except OSError:
                    if node.poll() is not None or attempt == 99:
                        raise
                    time.sleep(0.05)

            next_timestamp = 1700000000

            def send(sender, data, target=None):
                tx = {'from': sender, 'data': '0x' + data, 'gas': hex(8_000_000)}
                if target is not None:
                    tx['to'] = target
                nonlocal next_timestamp
                next_timestamp += 1
                tx_hash = rpc('eth_sendTransaction', tx)
                rpc('evm_setNextBlockTimestamp', next_timestamp)
                rpc('evm_mine')
                receipt = rpc('eth_getTransactionReceipt', tx_hash)
                require(receipt['status'] == '0x1', f'Fixture transaction failed: {receipt}')
                return receipt

            def read(target, data):
                return rpc('eth_call', {'to': target, 'data': '0x' + data}, 'latest')[2:]

            def word(value):
                return f'{value:064x}'

            def address(value):
                return '0x' + value[-40:]

            def timestamp(receipt):
                return int(rpc('eth_getBlockByHash', receipt['blockHash'], False)['timestamp'], 16)

            methods = feed['methodIdentifiers']
            feed_address = send(sponsor, feed['bytecode']['object'])['contractAddress']
            ledger_address = address(read(feed_address, methods['capitalLedger(uint248)'] + word(1)))
            encoded = read(feed_address, methods['registrationData()'])
            data = encoded[128:128 + 2 * int(encoded[64:128], 16)]
            args = bytes.fromhex(data[8:])

            def uint(payload, offset):
                return int.from_bytes(payload[offset:offset + 32], 'big')

            batch = args[uint(args, 96):]
            operations = batch[uint(batch, 128):]
            expected = []
            for i in range(uint(operations, 0)):
                op = operations[32 + uint(operations, 32 + 32 * i):]
                start = uint(op, 32)
                expected.append((uint(op, 0), op[start + 32:start + 32 + uint(op, start)]))

            registration = send(sponsor, data, feed_address)
            report = int(read(feed_address, methods['sponsorOperationReport(address)'] + word(int(sponsor, 16))), 16)
            stored = read(feed_address, methods['reports(uint256)'] + word(report))
            require(report == 1 and address(stored) == sponsor, 'Wrong registered sponsor or report')
            principal = ledger_methods['principal(address)']
            initial = int(read(ledger_address, principal + word(int(sponsor, 16))), 16)
            require(initial == 5 and sponsor != settler, 'Wrong initial fixture accounts')
            settlement = send(settler, methods['settle()'], feed_address)
            require(int(read(feed_address, methods['completed()']), 16) == 1, 'Feed did not complete')
            logs = settlement['logs']
            require(len(logs) == 3, 'Wrong number of attempt events')
            for i, log in enumerate(logs):
                require(log['address'] == feed_address and
                        [int(topic, 16) for topic in log['topics'][1:]] == [report, int(sponsor, 16), i] and
                        int(log['data'], 16) == (i != 1), 'Wrong attempt event')
            final = int(read(ledger_address, principal + word(int(sponsor, 16))), 16)
            require(final == 0 and int(read(ledger_address, principal + word(int(settler, 16))), 16) == 0,
                    'Unexpected final principal')

            trace = rpc('debug_traceTransaction', settlement['transactionHash'],
                        {'disableStorage': True, 'enableMemory': True})['structLogs']

            def stack(log, index):
                return int(log['stack'][-index], 16)

            def payload(log):
                memory = bytes.fromhex(''.join(log['memory']))
                offset, size = stack(log, 4), stack(log, 5)
                return memory[offset:offset + size]

            root = trace[0]['depth']
            parent_steps = [i for i, log in enumerate(trace) if log['depth'] == root]
            parent = [trace[i] for i in parent_steps]
            runtime = bytes.fromhex(rpc('eth_getCode', feed_address, 'latest')[2:])
            mapped = {}
            pc = 0
            start, length, file_id = 0, 0, -1
            for item in feed['deployedBytecode']['sourceMap'].split(';'):
                fields = (item.split(':') + ['', '', ''])[:3]
                start, length, file_id = (int(value) if value else default
                                          for value, default in zip(fields, (start, length, file_id)))
                if file_id == 0:
                    mapped[pc] = source[start:start + length]
                opcode = runtime[pc]
                pc += 1 + (opcode - 0x5f if 0x60 <= opcode <= 0x7f else 0)
            gas_ops = [i for i, log in enumerate(parent)
                       if log['op'] == 'GAS' and mapped.get(log['pc']) == 'gasleft()']
            require(len(gas_ops) == len(expected) + 1 and
                    len({parent[i]['pc'] for i in gas_ops}) == 2, 'Wrong mapped gas guards')
            samples = []
            last_gas = None
            for i, log in enumerate(parent):
                if i in gas_ops[1:]:
                    last_gas = parent[i + 1]['stack'][-1]
                if log['op'] == 'CALL':
                    require(last_gas is not None and stack(log, 2) == int(ledger_address, 16)
                            and stack(log, 3) == 0, 'Wrong bounded CALL target or value')
                    data = payload(log)
                    offset = 4 + uint(data, 36)
                    require(data[:4].hex() == ledger_methods['executeReportOperation(address,bytes)']
                            and uint(data, 4) == int(sponsor, 16), 'Wrong wrapper calldata')
                    actual = (stack(log, 1), data[offset + 32:offset + 32 + uint(data, offset)])
                    require(len(samples) < len(expected) and actual == expected[len(samples)],
                            'CALL operand or operation order changed')
                    child_entry = trace[parent_steps[i] + 1]
                    require(child_entry['depth'] == root + 1 and child_entry['gas'] == actual[0],
                            'Fixture ledger did not receive the declared allowance')
                    samples.append((int(last_gas, 16), parent[i + 1]['gas'], stack(parent[i + 1], 1)))
                    last_gas = None
            self_calls = [log for log in trace if log['depth'] == root + 1 and log['op'] == 'CALL']
            require(len(self_calls) == len(expected) and all(
                stack(log, 2) == int(ledger_address, 16) and stack(log, 3) == 0 and payload(log) == op
                for log, (_, op) in zip(self_calls, expected)), 'Wrong ledger self-call context')
            inner = [log for log in trace if log['depth'] == root + 2]
            writes = [stack(log, 2) for log in inner if log['op'] == 'SSTORE']
            require(writes == [3, final], 'Wrong inner principal writes')
            rejected = [log for log in inner if log['op'] == 'REVERT']
            require(len(rejected) == 1, 'Expected one ordinary inner revert')
            error = rejected[0]
            memory = bytes.fromhex(''.join(error['memory']))
            offset, size = stack(error, 1), stack(error, 2)
            require(b'Insufficient fixture principal' in memory[offset:offset + size],
                    'Wrong ordinary rejection')
            require([sample[2] for sample in samples] == [1, 0, 1], 'Wrong bounded CALL return flags')
            require(parent[-1]['op'] in ('STOP', 'RETURN'), 'Expected successful outer return')
            terminal_gas = parent[-1]['gas'] - parent[-1]['gasCost']
            entry = gas_ops[0]
            entry_gas = stack(parent[entry + 1], 1)
            require(entry_gas > uint(batch, 0) + 100000, 'Wrong entry gas sample')
            for (cap, _), (guard, _, _) in zip(expected, samples):
                require(guard > cap + (cap + 62) // 63 + 100000, 'Wrong dispatch gas sample')
            require(samples[1][1] >= samples[2][0], 'Gas grew between return and next guard')
            print(f'Observed registration report {report}, sponsor {sponsor}, distinct settler {settler}')
            print(f'Entry guard gas: {entry_gas}')
            print(f'Observed bounded calls (guard gas, parent resume gas, success): {samples}')
            return {
                'report': report, 'sponsor': int(sponsor, 16), 'settler': int(settler, 16),
                'feed': int(feed_address, 16), 'ledger': int(ledger_address, 16), 'entryGas': entry_gas,
                'registeredAt': timestamp(registration), 'settledAt': timestamp(settlement),
                'batchGas': uint(batch, 0), 'minimum': uint(batch, 32), 'maximum': uint(batch, 64),
                'deadline': uint(batch, 96), 'samples': samples, 'terminalGas': terminal_gas, 'operations': expected,
                'initial': initial, 'intermediate': writes[0], 'final': final,
            }
        finally:
            node.terminate()


def observed_lean(obs):
    declarations = '\n'.join(f'def {name} : Operation := ⟨{cap}, {list(data)}⟩'
                             for name, (cap, data) in zip(('first', 'refused', 'last'), obs['operations']))
    flags = ', '.join('true' if sample[2] else 'false' for sample in obs['samples'])
    gas = ', '.join(str(g) for g in [*(sample[0] for sample in obs['samples']), obs['terminalGas']])
    after = obs['samples'][1][1]
    spent = after - obs['samples'][2][0]
    return f'''import Dispatch
namespace Inv31.Dispatch.Example
{declarations}
def ops : List Operation := [first, refused, last]
def returnedFlags : List Bool := [{flags}]
def initialBalance : Nat := {obs['initial']}
def intermediateBalance : Nat := {obs['intermediate']}
def finalBalance : Nat := {obs['final']}
def request : Registration :=
  ⟨{obs['report']}, {obs['sponsor']}, ⟨{obs['batchGas']}, {obs['minimum']}, {obs['maximum']},
    {obs['deadline']}, ops⟩, {obs['registeredAt']}, 0⟩
def saved : Stored := ⟨request.reportId, request.caller, request.submitted⟩
def env : Environment :=
  ⟨{obs['feed']}, {obs['feed']}, {obs['ledger']}, {obs['settler']}, {obs['settledAt']},
    {obs['entryGas']}, fun i => ([{gas}] : List Nat)[i]?.getD 0⟩
def remaining : Remaining env 2 := ⟨{after}, {spent}, by decide⟩
end Inv31.Dispatch.Example
'''


def audit(log, namespace, expected):
    print(log, end='')
    pattern = (rf"^'{re.escape(namespace)}\.(\w+)' "
               r"(?:does not depend on any axioms|depends on axioms: \[([^\]]*)\])$")
    reports = re.findall(pattern, log, re.M)
    require(sorted(name for name, _ in reports) == sorted(expected),
            f'Unexpected theorem audit for {namespace}')
    for theorem, axioms in reports:
        require(set(re.split(r',\s*', axioms)) <= {'', 'propext', 'Quot.sound', 'Classical.choice'},
                f'Unexpected axioms in {theorem}: {axioms}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--anvil', default=str(base.REPO / 'node_modules/.bin/anvil'))
    args = parser.parse_args()
    require(subprocess.check_output([args.lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    base.check_claim((base.REPO / base.CATALOGUE).read_text())
    sources = base.checked_sources(base.REPO)
    identifiers = base.method_identifiers(args.solc)
    fixture, ledger, source = compile_fixture(args.solc, sources, identifiers)
    observations = observe(args.anvil, fixture, ledger, source)
    with TemporaryDirectory(prefix='inv31-dispatch-') as name:
        work = Path(name)
        (work / 'Source.lean').write_text(base.generate_source(sources, identifiers))
        (work / 'Observed.lean').write_text(observed_lean(observations))
        for file in ('Inv31.lean', 'Dispatch.lean', 'Examples.lean'):
            original = HERE.parent if file == 'Inv31.lean' else HERE
            shutil.copyfile(original / file, work / file)

        def run(module):
            return subprocess.check_output(
                [args.lean, '-DwarningAsError=true', '-o', module + '.olean', module + '.lean'],
                cwd=work, env=dict(os.environ, LEAN_PATH=str(work)), text=True, stderr=subprocess.STDOUT)

        run('Source')
        base.audit(run('Inv31'))
        audit(run('Dispatch'), 'Inv31.Dispatch', {
            'registered', 'exact_call', 'unlisted_call_fails', 'adjacent_after_failure', 'next_dispatch',
            'registered_margin', 'dispatch_registered', 'funded_suffix', 'dispatch_from_entry', 'exact_dispatch_budget', 'executable_after_failure',
            'settled_order_and_authority', 'later_eligible_slot',
        })
        run('Observed')
        audit(run('Examples'), 'Inv31.Dispatch.Example', {
            'example_registration', 'example_completion', 'example_failure_preserves_next_dispatch',
            'example_exact_next_call', 'example_forward_reserve', 'example_suffix_budget',
        })
    print('INV-31 dispatch replay passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stdout or str(error)) from error
