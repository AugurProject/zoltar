"""Compile the pinned source, resolve INV-01 declarations, and run compiled calls."""

from collections import Counter
import json
from pathlib import Path
import socket
import subprocess
import sys
import time
from urllib.request import Request, urlopen
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

ROOT = Path(__file__).resolve().parents[4]
BASELINE = 'be7b56b45c4ac3814602829fcb3f8d1a612a252a'
STATO = 'solidity/contracts/statoblast/'
INDEX = STATO + 'SecurityPoolCommitmentIndex.sol'
UTILS = STATO + 'SecurityPoolUtils.sol'
MATH = STATO + 'openOracle/openzeppelin/contracts/utils/math/Math.sol'
HARNESS = 'solidity/contracts/test/statoblast/CommitmentIndexHarness.sol'
BPS = 10_000
SCALE = 10**18
MAX = 2**256 - 1
OVERFLOW = '0x4e487b71' + f'{0x11:064x}'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, **kwargs)


def pinned(path):
    data = (ROOT / path).read_bytes()
    require(PR3.matches(path, run('git', 'show', f'{BASELINE}:{path}'), data), f'Source drift: {path}')
    return data


def compile_sources(solc, paths, output, ast_only=False):
    sources = {path: pinned(path) for path in paths}
    if ast_only:
        # Legacy exact-pragmas belong to a separate compiler profile. Only
        # widen them for the production AST census, in memory.
        for path in (
            STATO + 'openOracle/OpenOracle.sol',
            STATO + 'openOracle/interfaces/ISignatureTransfer.sol',
            STATO + 'openOracle/libraries/Errors.sol',
        ):
            sources[path] = pinned(path).replace(b'pragma solidity 0.8.28;', b'pragma solidity 0.8.35;')
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': data.decode()} for path, data in sources.items()},
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'remappings': [f'@openzeppelin/={STATO}openOracle/openzeppelin/'],
            'outputSelection': output,
        },
    }
    result = json.loads(run(solc, '--standard-json', '--base-path', '.', input=json.dumps(request).encode()))
    for issue in result.get('errors', []):
        require(issue['severity'] != 'error', issue['formattedMessage'])
    for path in result['sources'].keys() - sources.keys():
        sources[path] = pinned(path)
    return result, sources


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def bind(solc, bindings):
    paths = sorted(str(path.relative_to(ROOT)) for path in (ROOT / STATO).glob('*.sol'))
    result, sources = compile_sources(solc, [*paths, HARNESS], {'*': {'': ['ast']}}, ast_only=True)
    by_id = {entry['id']: sources[path] for path, entry in result['sources'].items()}
    top = {path: entry['ast']['nodes'] for path, entry in result['sources'].items()}

    def source(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(by_id[file_id][start:start + length].decode().split())

    def named(nodes, name, kind):
        hits = [node for node in nodes if node.get('name') == name and node['nodeType'] == kind]
        require(len(hits) == 1, f'Expected one {kind} {name}')
        return hits[0]

    def owner(path, name):
        return named(top[path], name, 'ContractDefinition')['nodes']

    backing = named(top[INDEX], 'repBackedAmount', 'FunctionDefinition')
    inverse = named(top[INDEX], 'maximumHealthyPriceOf', 'FunctionDefinition')
    forward = named(top[INDEX], 'requiredRepOf', 'FunctionDefinition')
    wrapper = named(owner(INDEX, 'SecurityPoolCommitmentIndex'), 'requiredRep', 'FunctionDefinition')
    harness = named(owner(HARNESS, 'InspectableCommitmentIndex'), 'maximumHealthyPrice', 'FunctionDefinition')
    expected_bodies = [
        (backing, '{ return Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor); }'),
        (inverse, '{ if (commitment == 0) return type(uint256).max; return repBackedAmount(rep, multiplier, commitment); }'),
        (forward, "{ require(health >= SecurityPoolUtils.BPS_DENOMINATOR && price > 0, 'Invalid health or price'); uint256 base = Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil); base = Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil); return Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil); }"),
        (wrapper, '{ return requiredRepOf(commitment, price, multiplier, health); }'),
        (harness, '{ return maximumHealthyPriceOf(rep, commitment, multiplier); }'),
    ]
    for function, expected in expected_bodies:
        require(source(function['body']) == expected, f'Unexpected body: {function["name"]}')
        require(all(p['typeDescriptions']['typeString'] == 'uint256'
                    for group in ('parameters', 'returnParameters')
                    for p in function[group]['parameters']), f'Unexpected word type: {function["name"]}')

    def calls(function):
        return Counter(
            node['expression'].get('referencedDeclaration')
            for node in walk(function.get('body')) if node['nodeType'] == 'FunctionCall'
        )

    math = owner(MATH, 'Math')
    floors, ceils = sorted((node for node in math if node.get('name') == 'mulDiv'),
                           key=lambda node: len(node['parameters']['parameters']))
    require(calls(backing)[floors['id']] == 2, 'Expected two resolved floor mulDiv calls')
    require(calls(forward)[ceils['id']] == 3, 'Expected three resolved rounding mulDiv calls')
    require(calls(ceils)[floors['id']] == 1, 'Expected the rounding overload to call the floor overload')
    rounding = named(math, 'Rounding', 'EnumDefinition')
    require([member['name'] for member in rounding['members']][:2] == ['Floor', 'Ceil'],
            'Unexpected round-up enum member')
    require(sum(node.get('referencedDeclaration') == rounding['members'][1]['id']
                for node in walk(forward['body'])) == 3, 'Expected resolved Ceil operands')
    utils = owner(UTILS, 'SecurityPoolUtils')
    equalities = ['import Model', 'open Inv01.Current']
    for name, field, value in [('PRICE_PRECISION', 'scale', SCALE), ('BPS_DENOMINATOR', 'bps', BPS)]:
        constant = named(utils, name, 'VariableDeclaration')
        require(constant['constant'], f'Expected constant {name}')
        literal = constant['value']['value'].replace('_', '')
        mantissa, _, exponent = literal.partition('e')
        resolved = int(mantissa) * 10**int(exponent or '0')
        equalities.append(f'example : {field} = {resolved} := rfl')
        require(resolved == value, f'Unexpected {name} value')
        require(any(node.get('referencedDeclaration') == constant['id'] for node in walk(forward['body']))
                and any(node.get('referencedDeclaration') == constant['id'] for node in walk(backing['body'])),
                f'Expected both helpers to reference {name}')

    bindings.write_text('\n'.join(equalities) + '\n')

    def callers(target):
        inventory = Counter()
        for nodes in top.values():
            for node in nodes:
                functions = node['nodes'] if node['nodeType'] == 'ContractDefinition' else [node]
                for function in functions:
                    if function['nodeType'] == 'FunctionDefinition':
                        count = calls(function)[target['id']]
                        if count:
                            prefix = node['name'] + '.' if node['nodeType'] == 'ContractDefinition' else ''
                            inventory[prefix + function['name']] += count
        return inventory

    expected = {
        'maximumHealthyPriceOf': [
            'InspectableCommitmentIndex.maximumHealthyPrice',
            'SecurityPoolCapitalLedger._deposit',
            'SecurityPoolCapitalLedger._replace',
            'SecurityPoolCapitalLifecycleDelegate.authorize',
            'SecurityPoolCapitalLifecycleDelegate.withdrawPrincipal',
            'SecurityPoolCapitalLifecycleDelegate.takeOver',
            'SecurityPoolCapitalLifecycleDelegate._transferTakeoverPosition',
            'SecurityPoolCapitalLifecycleDelegate.importChoice',
            'SecurityPoolCapitalRepairAuctionDelegate.install',
            'SecurityPoolCapitalRepairAuctionDelegate.materializeBid',
        ],
        'requiredRepOf': [
            'SecurityPoolCommitmentIndex.requiredRep',
            'SecurityPoolCapitalLifecycleDelegate._requiredRep',
            'SecurityPoolCapitalRepairAuctionDelegate.previewCollateral',
            'SecurityPoolRepairAuction._lotFloor',
        ],
    }
    for target in (inverse, forward):
        actual = callers(target)
        require(actual == Counter(expected[target['name']]), f'Unexpected {target["name"]} callers: {actual}')
    require(callers(backing) == Counter({
        'maximumHealthyPriceOf': 1,
        'SecurityPoolCommitmentIndex.cure': 2,
        'SecurityPoolCommitmentIndex.takeover': 3,
    }), 'Unexpected repBackedAmount call inventory')
    require(calls(wrapper)[forward['id']] == 1, 'Expected resolved index wrapper')
    require(calls(harness)[inverse['id']] == 1, 'Expected resolved inverse harness wrapper')
    require(callers(wrapper)['SecurityPoolCapitalLedger.requiredRep'] == 1, 'Expected ledger forward wrapper')
    require(not any(node.get('name') == 'maximumHealthyPrice' for node in owner(INDEX, 'SecurityPoolCommitmentIndex')),
            'Unexpected production-index inverse selector')
    entry = pinned('docs/reference/invariants.html').split(b'id="inv-01">', 1)[1].split(b'</details>', 1)[0]
    require(b'If the inverse boundary exceeds that limit, the helper reverts' in entry,
            'Unexpected revised INV-01 catalogue entry')
    print(f'AST binding PASS: {len(result["sources"])} pinned sources, 10 inverse and 4 forward direct callers')


def fixtures(solc, anvil):
    index = 'SecurityPoolCommitmentIndex'
    harness = 'InspectableCommitmentIndex'
    outputs = ['evm.bytecode.object', 'evm.methodIdentifiers']
    result, sources = compile_sources(solc, [INDEX, HARNESS], {INDEX: {index: outputs}, HARNESS: {harness: outputs}})
    artifacts = [result['contracts'][path][contract]['evm']
                 for path, contract in [(INDEX, index), (HARNESS, harness)]]
    maximum = 'maximumHealthyPrice(uint256,uint256,uint256)'
    required = 'requiredRep(uint256,uint256,uint256,uint256)'
    require(maximum not in artifacts[0]['methodIdentifiers'], 'Unexpected inverse selector on compiled index')
    require(required in artifacts[0]['methodIdentifiers'] and maximum in artifacts[1]['methodIdentifiers'],
            'Missing compiled quote selectors')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    command = [anvil, '--hardfork', 'osaka', '--port', str(port), '--silent']
    with subprocess.Popen(command, stdout=subprocess.DEVNULL) as process:
        try:
            def rpc(method, params):
                body = json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
                request = Request(f'http://127.0.0.1:{port}', body.encode(), {'Content-Type': 'application/json'})
                with urlopen(request, timeout=5) as response:
                    return json.load(response)

            for _ in range(100):
                require(process.poll() is None, 'Anvil exited during startup')
                try:
                    account = rpc('eth_accounts', [])['result'][0]
                    break
                except OSError:
                    time.sleep(0.05)
            else:
                raise SystemExit('Anvil startup timed out')

            def deploy(artifact):
                tx = rpc('eth_sendTransaction', [{'from': account,
                    'data': '0x' + artifact['bytecode']['object'], 'gas': hex(12_000_000)}])
                require('result' in tx, f'Deployment rejected: {tx}')
                for _ in range(100):
                    receipt = rpc('eth_getTransactionReceipt', [tx['result']])['result']
                    if receipt:
                        break
                    time.sleep(0.05)
                require(receipt and receipt['status'] == '0x1', f'Failed deployment: {tx}, {receipt}')
                return receipt['contractAddress']

            addresses = [deploy(artifact) for artifact in artifacts]
            counts = Counter()

            def quote(signature, args, expected):
                which = int(signature == maximum)
                selector = artifacts[which]['methodIdentifiers'][signature]
                data = '0x' + selector + ''.join(f'{arg:064x}' for arg in args)
                reply = rpc('eth_call', [{'to': addresses[which], 'data': data}, 'latest'])
                actual = reply.get('error', {}).get('data') if isinstance(expected, str) else reply.get('result')
                wanted = expected if isinstance(expected, str) else f'0x{expected:064x}'
                require(actual == wanted, f'{signature} {args}: expected {wanted}, got {reply}')
                counts['panic' if isinstance(expected, str) else 'return'] += 1

            def ceil(n, d):
                return (n + d - 1) // d

            for m in [BPS, BPS + 1, 13_750, 17_500]:
                for k in [1, SCALE + 1]:
                    for r in [7, SCALE + 11]:
                        for h in [BPS, BPS + 1, 21_357]:
                            adjusted = r * BPS // h
                            last = (adjusted * BPS // m) * SCALE // k
                            quote(maximum, (adjusted, k, m), last)
                            for p in (last, last + 1):
                                if p:
                                    needed = ceil(ceil(ceil(k * p, SCALE) * m, BPS) * h, BPS)
                                    require((needed <= r) == (p <= last), 'Fixture arithmetic mismatch')
                                    quote(required, (k, p, m, h), needed)
            print(f'Adjacent grid PASS: 48 domains, {counts["return"]} compiled calls')
            grid_calls = counts['return']

            q = MAX // SCALE
            for factor in [1, 2]:
                m = factor * BPS
                r = factor * (q + 1)
                quote(required, (1, MAX, m, BPS), r)
                quote(maximum, (r - 1, 1, m), q * SCALE)
                quote(maximum, (r, 1, m), OVERFLOW)  # Final inverse stage.
            quote(required, (1, q * SCALE, BPS, BPS), q)
            quote(required, (1, q * SCALE + 1, BPS, BPS), q + 1)
            quote(maximum, (MAX, SCALE, BPS), MAX)
            quote(required, (SCALE, MAX, BPS, BPS), MAX)
            quote(maximum, (MAX, 0, 0), MAX)  # Zero commitment sentinel.
            require((MAX * BPS) * SCALE // MAX == BPS * SCALE, 'Expected final inverse to fit')
            quote(maximum, (MAX, MAX, 1), OVERFLOW)  # Intermediate inverse stage.
            last = MAX // 2
            quote(maximum, (MAX - 1, SCALE, 2 * BPS), last)
            quote(required, (SCALE, last, 2 * BPS, BPS), MAX - 1)
            quote(required, (SCALE, last + 1, 2 * BPS, BPS), OVERFLOW)
            quote(required, (SCALE, last + 1, BPS, 2 * BPS), OVERFLOW)
            quote(required, (MAX, MAX, 1, BPS), OVERFLOW)
            k = SCALE + 1
            p = MAX * SCALE // k + 1
            require(divmod(k * p, SCALE)[0] == MAX and k * p % SCALE > 0,
                    'Expected overflow from the checked ceiling increment')
            quote(required, (k, p, BPS, BPS), OVERFLOW)
            print(f'Boundary controls PASS: {counts["return"] - grid_calls} returns, '
                  f'{counts["panic"]} exact Panic(0x11) reverts')
            print(f'Compiled fixture closure: {len(sources)} pinned sources with original pragmas')
        finally:
            process.terminate()


if __name__ == '__main__':
    solc, anvil, bindings = sys.argv[1:]
    require('Version: 0.8.35+commit.47b9dedd.' in run(solc, '--version').decode(),
            'Expected native solc 0.8.35')
    bind(solc, Path(bindings))
    fixtures(solc, anvil)
