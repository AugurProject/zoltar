"""Compare pinned Solidity executions with the Lean word-transition fixtures."""

from hashlib import sha256
import json
from pathlib import Path
import socket
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import Request, urlopen

from layout import SOURCE, require, solc_pragma


PROBE = 'Inv42PhysicalProbe.sol'
HARNESS = f'''
pragma solidity {{pragma}};
import {{SecurityPoolMaturityMap as Map}} from "{SOURCE}";
contract Probe {{
    Map.Store private store;
    function update(uint64 root, uint48 key, uint256 units, uint256 correction)
        external returns (uint64) {{ return Map.add(store, root, key, units, correction); }}
    function get(uint64 root, uint48 key) external view returns (uint256, uint256)
        {{ return Map.get(store, root, key); }}
    function prefix(uint64 root, uint48 cutoff) external view returns (uint256, uint256)
        {{ return Map.prefix(store, root, cutoff); }}
    function total(uint64 root) external view returns (uint256) {{ return Map.total(store, root); }}
}}
'''


class Mismatch(Exception):
    """The compiler and RPC succeeded, but a word-transition observation differed."""


def compare(label, actual, expected):
    if actual != expected:
        raise Mismatch(f'{label}: got {actual}, expected {expected}')


def compile_probe(solc, source, digest):
    require(sha256(source).hexdigest() == digest, 'Probe source digest mismatch')
    request = {
        'language': 'Solidity',
        'sources': {SOURCE: {'content': source.decode()},
                    PROBE: {'content': HARNESS.replace('{pragma}', solc_pragma(solc), 1)}},
        'settings': {'outputSelection': {PROBE: {'Probe': [
            'evm.bytecode.object', 'evm.methodIdentifiers',
        ]}}},
    }
    output = json.loads(subprocess.run(
        [solc, '--base-path', '.', '--standard-json'], input=json.dumps(request),
        text=True, capture_output=True, check=True,
    ).stdout)
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output['contracts'][PROBE]['Probe']['evm']


def rpc_at(port):
    def rpc(method, *params):
        payload = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
        request = Request(f'http://127.0.0.1:{port}', payload.encode(),
                          {'Content-Type': 'application/json'})
        with urlopen(request, timeout=10) as response:
            reply = json.load(response)
        require('error' not in reply, f'{method}: {reply.get("error")}')
        return reply['result']

    return rpc


def words(result):
    return [int(result[i:i + 64], 16) for i in range(2, len(result), 64)]


def execute(rpc, probe, fixture):
    sender = rpc('eth_accounts')[0]
    selectors = probe['methodIdentifiers']

    def send(data, **target):
        tx = rpc('eth_sendTransaction', {'from': sender, 'data': data, 'gas': '0x500000', **target})
        for _ in range(100):
            receipt = rpc('eth_getTransactionReceipt', tx)
            if receipt is not None:
                require(receipt['status'] == '0x1', f'Probe transaction failed: {tx}')
                return receipt
            time.sleep(0.02)
        raise SystemExit(f'No receipt for probe transaction: {tx}')

    def data(signature, *args):
        return '0x' + selectors[signature] + ''.join(f'{arg:064x}' for arg in args)

    for line in fixture.splitlines():
        if line == 'history':
            address = send('0x' + probe['bytecode']['object'])['contractAddress']
            image = {}
            previous = None
            continue
        header, count, *observations = json.loads(line)
        root, key, units, correction, out = header
        if previous is not None:
            compare('input root chain', root, previous)
        [count] = count
        expected, queries = observations[:count], observations[count:]
        update = data('update(uint64,uint48,uint256,uint256)', root, key, units, correction)

        def call(calldata):
            return words(rpc('eth_call', {'to': address, 'data': calldata}, 'latest'))

        actual_root = call(update)
        compare(f'update root at key {key}', actual_root, [out])
        [previous] = actual_root
        receipt = send(update, to=address)
        trace = rpc('debug_traceTransaction', receipt['transactionHash'],
                    {'disableMemory': True, 'disableStorage': True})
        actual = [[int(op['stack'][-1], 16), int(op['stack'][-2], 16)]
                  for op in trace['structLogs'] if op['op'] == 'SSTORE']
        compare(f'word writes at key {key}', actual, expected)
        image.update(expected)
        for slot, value in image.items():
            stored = rpc('eth_getStorageAt', address, hex(slot), 'latest')
            compare(f'storage readback at slot {slot}', int(stored, 16), value)

        if queries:
            compare('total', call(data('total(uint64)', out)), queries[0])
            for cutoff, u, c, pu, pc in queries[1:]:
                compare(f'get at {cutoff}', call(data('get(uint64,uint48)', out, cutoff)), [u, c])
                compare(f'prefix at {cutoff}', call(data('prefix(uint64,uint48)', out, cutoff)), [pu, pc])


def main(solc, anvil, manifest, fixture_path):
    source = Path(SOURCE).read_bytes()
    pins = dict((path, digest) for digest, path in
                (line.split() for line in Path(manifest).read_text().splitlines()))
    fixture = Path(fixture_path).read_text()
    controls = [
        ('zero guard', b'key == 0 || (units == 0 && correction == 0)',
         b'units == 0 && correction == 0', 'update root at key 0:'),
        ('branch write', b'_key(self.nodes[first].path)) << 200), units: units, correction: correction',
         b'_key(self.nodes[first].path)) << 200), units: units, correction: 0', 'word writes at key 1:'),
        ('inclusive cutoff', b'if (key <= cutoff)', b'if (key < cutoff)', 'prefix at 1:'),
    ]
    baseline = compile_probe(solc, source, pins[SOURCE])
    with socket.socket() as listener:
        listener.bind(('127.0.0.1', 0))
        port = listener.getsockname()[1]
    with subprocess.Popen([anvil, '--silent', '--steps-tracing', '--port', str(port)],
                          stdout=subprocess.DEVNULL) as process:
        try:
            rpc = rpc_at(port)
            for _ in range(100):
                try:
                    rpc('eth_chainId')
                    break
                except URLError:
                    require(process.poll() is None, 'Anvil exited during startup')
                    time.sleep(0.05)
            else:
                raise SystemExit('Anvil did not start')

            execute(rpc, baseline, fixture)
            print('Pinned Solidity roots, SSTORE transitions and query readbacks match Lean')
            for label, old, new, diagnostic in controls:
                require(source.count(old) == 1, f'Mutation site for {label} is ambiguous')
                mutated = source.replace(old, new)
                # The mutated body independently passes its own source digest before execution.
                probe = compile_probe(solc, mutated, sha256(mutated).hexdigest())
                try:
                    execute(rpc, probe, fixture)
                except Mismatch as error:
                    require(str(error).startswith(diagnostic), f'{label} failed at wrong check: {error}')
                    print(f'Refreshed-digest {label} mutation rejected by {diagnostic[:-1]}')
                else:
                    raise SystemExit(f'Refreshed-digest {label} mutation survived')
        finally:
            process.terminate()


if __name__ == '__main__':
    main(*sys.argv[1:])
