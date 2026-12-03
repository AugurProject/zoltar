"""Execute the current ledger and installed index in an isolated Anvil fixture."""

import json
from pathlib import Path
import socket
import subprocess
import time
from urllib.error import URLError
from urllib.request import Request, urlopen

from replay import REPO, require, run

HARNESS = 'contracts/test/statoblast/CapitalLedgerHarness.sol'
STATO = 'contracts/statoblast/'
UNIT = 10**18


def compile_fixture(solc, sources):
    contracts = {
        HARNESS: ('CapitalLedgerHarness', 'CapitalLedgerTestComponents'),
        STATO + 'SecurityPoolModuleDeployers.sol': ('SecurityPoolCapitalLedgerDeployer',),
        STATO + 'SecurityPoolCapitalLedger.sol': ('SecurityPoolCapitalLedger',),
        STATO + 'SecurityPoolCommitmentIndex.sol': ('SecurityPoolCommitmentIndex',),
        'contracts/ReputationToken.sol': ('ReputationToken',),
    }
    settings = json.loads(run('bun', '-e', '''
import { mainCompilerSettings } from './solidity/ts/compile.ts'
console.log(JSON.stringify(mainCompilerSettings))
'''))
    settings['outputSelection'] = {
        path: {name: ['evm.bytecode.object', 'evm.methodIdentifiers'] for name in names}
        for path, names in contracts.items()
    }
    request = {'language': 'Solidity', 'settings': settings,
               'sources': {name: {'content': value} for name, value in sources.items()}}
    result = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return {name: artifact['evm'] for file in result['contracts'].values() for name, artifact in file.items()}


def word(value):
    return f'{int(value, 16) if isinstance(value, str) else value:064x}'


class Rpc:
    def __init__(self, port, compiled):
        self.url = f'http://127.0.0.1:{port}'
        self.compiled = compiled

    def request(self, method, *params, revert=None):
        data = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
        with urlopen(Request(self.url, data.encode(), {'Content-Type': 'application/json'}), timeout=10) as response:
            result = json.load(response)
        if revert is not None:
            require(revert in result.get('error', {}).get('message', ''), f'Expected {revert}: {result}')
            return
        require('result' in result, f'{method}: {result}')
        return result['result']

    def data(self, contract, signature, *args):
        return '0x' + self.compiled[contract]['methodIdentifiers'][signature] + ''.join(map(word, args))

    def send(self, sender, data, to=None, value=0, success=True):
        tx = {'from': sender, 'data': data, 'gas': hex(28_000_000), 'value': hex(value)}
        if to is not None:
            tx['to'] = to
        tx_hash = self.request('eth_sendTransaction', tx)
        for _ in range(100):
            receipt = self.request('eth_getTransactionReceipt', tx_hash)
            if receipt is not None:
                break
            time.sleep(0.02)
        else:
            raise SystemExit(f'Transaction receipt timed out: {tx_hash}')
        require(int(receipt['status'], 16) == int(success), f'Unexpected transaction status: {tx_hash}')
        return receipt

    def deploy(self, sender, name, *args):
        data = self.compiled[name]['bytecode']['object'] + ''.join(map(word, args))
        return self.send(sender, '0x' + data)['contractAddress']

    def read(self, to, data, sender):
        raw = self.request('eth_call', {'to': to, 'data': data, 'from': sender}, 'latest')[2:]
        return tuple(int(raw[i:i + 64], 16) for i in range(0, len(raw), 64))

    def now(self):
        return int(self.request('eth_getBlockByNumber', 'latest', False)['timestamp'], 16)

    def advance(self, timestamp):
        self.request('evm_setNextBlockTimestamp', timestamp)
        self.request('evm_mine')


def exercise(rpc):
    admin, selected, sibling, *_ = rpc.request('eth_accounts')
    deployer = rpc.deploy(admin, 'SecurityPoolCapitalLedgerDeployer')
    components = rpc.deploy(admin, 'CapitalLedgerTestComponents', deployer)
    harness = rpc.deploy(admin, 'CapitalLedgerHarness', components)
    ledger_name = 'SecurityPoolCapitalLedger'
    index_name = 'SecurityPoolCommitmentIndex'

    def read(address, name, signature, *args):
        result = rpc.read(address, rpc.data(name, signature, *args), admin)
        return result[0] if len(result) == 1 else result

    def address_at(address, name, signature):
        return f'0x{read(address, name, signature):040x}'

    ledger = address_at(harness, 'CapitalLedgerHarness', 'ledger()')
    index = address_at(ledger, ledger_name, 'commitmentIndex()')
    token = address_at(harness, 'CapitalLedgerHarness', 'token()')

    def configure(signature, *args, value=0):
        rpc.send(admin, rpc.data('CapitalLedgerHarness', signature, *args), harness, value)

    def position(id):
        return read(index, index_name, 'accountOf(uint96)', id)

    def account(owner):
        return read(ledger, ledger_name, 'ownerAccount(address)', owner)

    def started():
        return read(ledger, ledger_name, 'liquidationStarted(uint96)', selected_id)

    def elapsed():
        return read(ledger, ledger_name, 'liquidationElapsed(uint96)', selected_id)

    configure('setPrice(uint256,uint48)', UNIT, rpc.now() + 172800)
    for owner, principal, commitment in ((selected, 110, 100), (sibling, 500, 200)):
        configure('mint(address,uint256)', owner, 1000 * UNIT)
        rpc.send(owner, rpc.data('ReputationToken', 'approve(address,uint256)', ledger, 1000 * UNIT), token)
        rpc.send(owner, rpc.data(ledger_name, 'deposit(uint256)', principal * UNIT), ledger)
        rpc.send(owner, rpc.data(ledger_name, 'setCommitment(uint256)', commitment * UNIT), ledger)
    selected_id = account(selected)[3]
    sibling_id = account(sibling)[3]
    require(selected_id == 1 and sibling_id == 2, 'Expected two distinct live positions')

    configure('setPrice(uint256,uint48)', UNIT, rpc.now() + 172800)
    healthy_epoch = read(index, index_name, 'healthEpoch(uint96)', selected_id)
    require(healthy_epoch >= 2, 'Selected leaf must inherit a later healthy observation')
    configure('fundFees()', value=UNIT)
    rpc.advance(rpc.now() + 3600)
    expiry = rpc.now() + 100
    configure('setPrice(uint256,uint48)', 2 * UNIT, expiry)
    rpc.advance(rpc.now() + 3)
    require(read(index, index_name, 'healthEpoch(uint96)', selected_id) == healthy_epoch,
            'Adverse report changed selected health epoch')
    pending = position(selected_id)[6]
    require(pending > 0 and account(selected)[1] == 0, 'Expected unsettled leaf fees')
    required = read(ledger, ledger_name, 'requiredRep(uint256,uint256)', 100 * UNIT, 10_000)
    amount = required - 110 * UNIT

    def observed():
        return (account(selected), account(sibling), position(selected_id), position(sibling_id),
                read(index, index_name, 'healthEpoch(uint96)', selected_id), started(),
                read(token, 'ReputationToken', 'balanceOf(address)', selected),
                read(token, 'ReputationToken', 'balanceOf(address)', ledger),
                read(token, 'ReputationToken', 'allowance(address,address)', selected, ledger))

    def calls(frame):
        yield frame
        for child in frame.get('calls', []):
            yield from calls(child)

    def verify_prefix(receipt, reason=None):
        trace = rpc.request('debug_traceTransaction', receipt['transactionHash'], {'tracer': 'callTracer'})
        frames = list(calls(trace))
        checkpoint_data = rpc.data('CapitalLedgerHarness', 'checkpointCapitalFees(uint248,uint48)')
        claim_data = rpc.data(index_name, 'claim(uint96)', selected_id)
        read_data = rpc.data(index_name, 'accountOf(uint96)', selected_id)
        checkpoint, = [i for i, frame in enumerate(frames)
                       if frame.get('to', '').lower() == harness and frame['input'].startswith(checkpoint_data)]
        (claim_at, claim), = [(i, frame) for i, frame in enumerate(frames)
                              if frame.get('to', '').lower() == index and frame['input'] == claim_data]
        (read_at, readback), = [(i, frame) for i, frame in enumerate(frames)
                                if frame.get('to', '').lower() == index and frame['input'] == read_data]
        released, credited, held = 0, pending, 100 * UNIT
        require(claim.get('from', '').lower() == ledger and checkpoint < claim_at < read_at
                and claim['output'] == '0x' + word(released) + word(credited) + word(held),
                'Unexpected checkpoint, claim result or same-id accountOf ordering')
        words = readback['output'][2:]
        require(words[:64] == word(selected) and words[128:192] == word(110 * UNIT)
                and words[192:256] == word(held) and words[384:448] == word(0),
                'accountOf did not read the selected settled position')
        replace = rpc.data(index_name, 'replace(uint96,uint256,uint256,uint256)')
        transfer = rpc.data('ReputationToken', 'transferFrom(address,address,uint256)')
        clear = rpc.data(index_name, 'clearLiquidation(uint96)')

        def matching(to, selector):
            return [(i, f) for i, f in enumerate(frames)
                    if f.get('to', '').lower() == to and f['input'].startswith(selector)]

        replaces, clears, transfers = matching(index, replace), matching(index, clear), matching(token, transfer)
        if reason is None:
            (replace_at, replaced), = replaces
            (clear_at, cleared), = clears
            (transfer_at, transferred), = transfers
            multiplier = read(ledger, ledger_name, 'securityMultiplierBps()')
            max_price = (required * 10_000 // multiplier) * UNIT // held
            require(read_at < replace_at < clear_at < transfer_at
                    and all(not frame.get('error') for frame in (replaced, cleared, transferred))
                    and replaced['from'].lower() == ledger
                    and replaced['input'] == replace + word(selected_id) + word(required) + word(held) + word(max_price)
                    and cleared['from'].lower() == ledger and cleared['input'] == clear + word(selected_id)
                    and transferred['from'].lower() == ledger
                    and transferred['input'] == transfer + word(selected) + word(ledger) + word(amount),
                    'Incorrect replacement, liquidation clear or REP transfer')
        else:
            encoded = reason.encode()
            payload = '0x08c379a0' + word(32) + word(len(encoded)) + encoded.hex() + '00' * (-len(encoded) % 32)
            require(trace.get('output') == payload and trace.get('error'),
                    'Mined deposit reverted with a different payload')
            require(not replaces and not clears and not transfers, 'Rejected guard reached a rescue write')

    def reject(signature, args, reason):
        data = rpc.data(ledger_name, signature, *args)
        before, clock, now = observed(), elapsed(), rpc.now()
        require(started() > 0 and clock > 0, 'Expected a running liquidation clock')
        rpc.request('eth_call', {'to': ledger, 'from': selected, 'data': data}, 'latest', revert=reason)
        failed = rpc.send(selected, data, ledger, success=False)
        verify_prefix(failed, reason)
        require(observed() == before and elapsed() == clock + rpc.now() - now,
                'Reverted deposit changed the owner, REP, fee, epoch or clock frame')

    reject('depositAndSetHealthTarget(uint256,uint256)', (amount - 1, 12000),
           'Deposit must fully rescue the liquidating position')
    fresh = rpc.request('evm_snapshot')
    rpc.advance(expiry)
    reject('deposit(uint256)', (amount,), 'Capital price stale')
    require(rpc.request('evm_revert', fresh), 'Could not restore fresh branch')
    paid = rpc.send(selected, rpc.data(ledger_name, 'deposit(uint256)', amount), ledger)
    verify_prefix(paid)
    require(account(selected)[3] == selected_id and account(selected)[1] == pending
            and position(selected_id)[2] == required and position(selected_id)[6] == 0
            and started() == 0 and elapsed() == 0, 'Full rescue did not settle fees and clear both clocks')
    print(f'PASS: deployed ledger/index, owners 1 and 2, fee={pending}, healthy epoch={healthy_epoch}; '
          'undersized, stale and exact rescue')


def replay(solc, sources):
    compiled = compile_fixture(solc, sources)
    anvil = Path(REPO / 'node_modules/.bin/anvil')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    rpc = Rpc(port, compiled)
    with subprocess.Popen([str(anvil), '--host', '127.0.0.1', '--port', str(port), '--hardfork', 'osaka',
                           '--silent'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as process:
        try:
            for _ in range(100):
                try:
                    rpc.request('eth_chainId')
                    break
                except URLError:
                    require(process.poll() is None, 'Anvil exited during startup')
                    time.sleep(0.05)
            else:
                raise SystemExit('Anvil startup timed out')
            exercise(rpc)
        finally:
            process.terminate()
