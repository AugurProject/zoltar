#!/usr/bin/env python3
"""Check the pinned Ready projection and run the canonical ledger fixture."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
from unittest.mock import patch
from urllib.error import URLError
from urllib.request import Request, urlopen

HERE = Path(__file__).resolve().parent
INV = HERE.parent
BASELINE = '2241065fafd28c0d0d8f3fb701366a031be5d5fb'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('reservation_check', INV / 'ReservationHistory/check.py')
reservation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reservation)
ready = reservation.ready
inv = ready.inv09


def pinned(path):
    baseline = inv.run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=inv.REPO)
    return ready.check_pin(path, (inv.REPO / path).read_bytes(), baseline)


def audit_purchase():
    purchase = pinned('solidity/' + inv.BASE + 'SecurityPoolPurchase.sol').decode()
    services = pinned('solidity/' + inv.BASE + 'SecurityPoolServices.sol').decode()
    signature = 'function availableMintCapacity(uint248 universeId) external view returns (uint256) {'
    body = purchase.split(signature)[1].split('\n\t}', 1)[0]
    expected = """
        ISecurityPoolPurchaseRoot root = ISecurityPoolPurchaseRoot(securityPool);
        address coordinator = root.forkController();
        if (coordinator == address(0) || !IPurchaseForkReadiness(coordinator).isReady(universeId)) return 0;
        SecurityPoolCapitalLedger capital = root.capitalLedger(universeId);
        if (capital.zoltar().getForkTime(universeId) != 0 || !capital.isPriceValid()) return 0;
        SecurityPoolSettlement engine = root.settlement();
        SecurityPoolSettlementBook book = engine.ledger();
        uint64 bookId = engine.bookIds(universeId);
        if (!book.isCashFunded(bookId)) return 0;
        uint256 active = capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice());
        uint256 demand = capital.demandAttoEth();
        return active > demand ? active - demand : 0;
    """
    if purchase.count(signature) != 1 or body.split() != expected.split():
        raise SystemExit('Purchase capacity guard or operand changed')
    consumer = services.split('function purchase(', 1)[1].split('\n\t}', 1)[0]
    ordered = (
        'root.capitalLedger(universeId).checkpoint();',
        'SecurityPoolPurchase quoteHelper = root.quoteHelper();',
        "require(cash <= quoteHelper.availableMintCapacity(universeId), 'Purchase exceeds healthy capacity');",
        'minted = pool.createCompleteSet(cash, recipient, minimumShares, fee);',
    )
    for statement in ordered:
        if statement not in consumer:
            raise SystemExit(f'Missing ordered purchase statement: {statement}')
        consumer = consumer.split(statement, 1)[1]


def audit_ledger(projection):
    projection.check(projection.body('CommitmentIndex', 'totals'), """
        { Node storage active = nodes[roots[0]];
          Node storage current = nodes[_currentRoot()];
          Node storage next = nodes[roots[nextBatch]];
          return (active.rep + current.rep + next.rep, active.commitment + current.commitment + next.commitment); }
    """)
    projection.check(projection.body('CapitalLedger', '_serveRetirement'), """
        { if (id == 0 || !isPriceValid()) return;
          SecurityPoolCommitmentIndex.Retirement memory result =
            commitmentIndex.retire(conservativePrice, demandAttoEth, id);
          retirementCashAttoRep += result.rep;
          // A partial retirement leaves the served position itself as the boundary.
          if (result.boundaryPositionId != 0) {
            SecurityPoolCommitmentIndex.Account memory boundary = commitmentIndex.accountOf(id);
            _replace(id, boundary.rep, boundary.commitment);
          }
          if (result.commitment != 0) emit RetirementServed(result.rep, result.commitment); }
    """)
    projection.check(projection.body('CapitalLedger', 'totals'), """
        { (rep, commitment) = commitmentIndex.totals();
          healthy = isPriceValid() ? commitmentIndex.eligibleCommitment(conservativePrice) : 0; }
    """)
    state, = (node for node in projection.sources[inv.BASE + 'SecurityPoolCapitalState.sol']['ast']['nodes']
              if node.get('name') == 'SecurityPoolCapitalState')
    freshness, = (node for node in state['nodes']
                  if node['nodeType'] == 'FunctionDefinition' and node['name'] == 'isPriceValid')
    projection.check(freshness['body'], '{ return block.timestamp < priceValidUntil; }')
    fields = {node['name']: (node['visibility'], node['typeDescriptions']['typeString'])
              for node in state['nodes'] if node['nodeType'] == 'VariableDeclaration'}
    for name in ('conservativePrice', 'demandAttoEth', 'retirementCashAttoRep'):
        if fields[name] != ('public', 'uint256'):
            raise SystemExit(f'Unexpected ledger getter {name}')
    print('Checked Ready ledger operands, cash write and fresh totals getter', flush=True)


def prove(solc, lean, scratch):
    ready.frame.BASELINE = BASELINE
    with patch.object(inv, 'pinned', pinned):
        current, service = ready.frame.bind(solc)
        projection = inv.Projection(*inv.production(solc))
    ready.audit_reads(projection)
    ready.audit_sync_order(projection)
    ready.audit_read_layout(projection)
    reservation.audit_assignments(projection)
    storage = ready.load_checker('storage_check', 'PositionStorage')
    order = ready.load_checker('order_check', 'PositionOrder')
    writer = ready.load_checker('writer_check', 'WriterHistory')
    walk = ready.load_checker('service_check', 'Service').walk
    storage.audit_projection(projection)
    writer.audit_writes(projection, walk)
    order.audit_topology(inv, projection, walk, writer.root_target)
    ready.load_checker('catalogue_check', 'Catalogue').audit_entrypoints(projection, walk)
    audit_ledger(projection)
    audit_purchase()
    env = dict(os.environ, LEAN_PATH=str(scratch))

    def check(module, output=True):
        flags = ['-o', scratch / module.with_suffix('.olean').name] if output else []
        return subprocess.check_output([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                                        *flags, module], env=env, stderr=subprocess.STDOUT, text=True)

    def generated(name, content):
        path = scratch / f'{name}.lean'
        path.write_text(content)
        check(path)

    check(INV / 'Word.lean')
    generated('CurrentSource', current)
    for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
        check(INV / f'{name}.lean')
    generated('ServiceSource', service)
    for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                 'ServiceFrame/ServiceFrame', 'Catalogue/Catalogue'):
        check(INV / f'{name}.lean')
    generated('PositionLayout', storage.layout_source(projection, inv.BASE))
    generated('PositionOrderSource', order.bind_layout(inv, projection))
    for name in ('PositionStorage/PositionStorage', 'PositionOrder/PositionOrder',
                 'ReadyRead/ReadHistory', 'ReadyRead/ReadyRead', 'ReservationHistory/Fenwick',
                 'ReservationHistory/ReservationHistory', 'ReservationHistory/Composition',
                 'QueuedOrder/Origin', 'ReadyExecution/Getters', 'ReadyExecution/Execution'):
        check(INV / f'{name}.lean')
    audit = check(HERE / 'Audit.lean', output=False)
    reports = re.findall(r"^'Inv09\.ReadyExecution\.\w+' depends on axioms: \[(.*)\]$", audit, re.M)
    allowed = {'propext', 'Quot.sound', 'Classical.choice'}
    if len(reports) != 5 or any(set(report.split(', ')) - allowed for report in reports):
        raise SystemExit(f'Unexpected Lean axiom audit:\n{audit}')
    print(audit, end='', flush=True)


def fixture(solc, anvil):
    fixture_name = 'ReadyFixture.sol'
    harness = 'contracts/test/statoblast/CapitalLedgerHarness.sol'
    deployers = 'contracts/statoblast/SecurityPoolModuleDeployers.sol'
    contracts = [(deployers, 'SecurityPoolCapitalLedgerDeployer'),
                 (harness, 'CapitalLedgerTestComponents'), (fixture_name, 'ReadyFixture')]
    # Match the repository's main compiler pass for the imported oracle
    # interface/types. The fixture never deploys or calls OpenOracle.
    sources = {fixture_name: {'content': (HERE / fixture_name).read_text()}}
    for name in ('OpenOracle.sol', 'interfaces/ISignatureTransfer.sol', 'libraries/Errors.sol'):
        path = inv.BASE + 'openOracle/' + name
        content = pinned('solidity/' + path).decode()
        sources[path] = {'content': content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)}
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'evmVersion': 'osaka', 'viaIR': True, 'optimizer': {'enabled': True, 'runs': 0},
            'remappings': ['@openzeppelin/=contracts/statoblast/openOracle/openzeppelin/'],
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'outputSelection': {path: {name: ['evm.bytecode.object']} for path, name in contracts},
        },
    }
    output = json.loads(inv.run(solc, '--base-path', '.', '--standard-json',
                               cwd=inv.REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    for name in output['sources']:
        if name != fixture_name:
            pinned('solidity/' + name)
    codes = [output['contracts'][path][name]['evm']['bytecode']['object'] for path, name in contracts]

    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    url = f'http://127.0.0.1:{port}'

    def rpc(method, *params):
        body = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params}).encode()
        with urlopen(Request(url, body, {'Content-Type': 'application/json'}), timeout=10) as response:
            result = json.load(response)
        if 'error' in result:
            raise SystemExit(f'{method}: {result["error"]}')
        return result['result']

    with subprocess.Popen([anvil, '--silent', '--port', str(port), '--hardfork', 'osaka',
                           '--gas-limit', '30000000'], stdout=subprocess.DEVNULL) as node:
        try:
            for _ in range(50):
                try:
                    sender = rpc('eth_accounts')[0]
                    break
                except URLError:
                    if node.poll() is not None:
                        raise SystemExit('Anvil exited during startup')
                    time.sleep(0.1)
            else:
                raise SystemExit('Anvil did not start')

            def creation(code, address=None):
                argument = address[2:].zfill(64) if address else ''
                return {'from': sender, 'data': '0x' + code + argument, 'gas': hex(16_000_000)}

            def deploy(code, address=None):
                tx = rpc('eth_sendTransaction', creation(code, address))
                for _ in range(50):
                    receipt = rpc('eth_getTransactionReceipt', tx)
                    if receipt is not None:
                        break
                    time.sleep(0.1)
                else:
                    raise SystemExit(f'No fixture deployment receipt: {tx}')
                if receipt['status'] != '0x1':
                    raise SystemExit(f'Fixture deployment failed: {tx}')
                return receipt['contractAddress']

            deployer = deploy(codes[0])
            components = deploy(codes[1], deployer)
            rpc('eth_call', creation(codes[2], components), 'latest')
        finally:
            node.terminate()
    print('Canonical ledger replay passed both Ready branches and exact getter assertions')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('solc', 'lean', 'anvil'):
        parser.add_argument('--' + name, type=Path, required=True)
    args = parser.parse_args()
    solc, lean, anvil = (getattr(args, name).resolve() for name in ('solc', 'lean', 'anvil'))
    if b'Version: 0.8.35+' not in inv.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.35')
    if b'version 4.36.0,' not in inv.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    with TemporaryDirectory(prefix='inv09-ready-execution-') as scratch:
        try:
            prove(solc, lean, Path(scratch))
        except subprocess.CalledProcessError as error:
            raise SystemExit(error.output) from error
    fixture(solc, anvil)


if __name__ == '__main__':
    main()
