"""Call both public selectors on freshly compiled, deployed question data."""

import json
from pathlib import Path
import subprocess
import sys
import time
from urllib.request import Request, urlopen

from check import SELECTORS, require

FLAG = 1 << 255
RADIX = 1 << 120


def word(value):
    return (value % (1 << 256)).to_bytes(32, 'big')


def string(data):
    return word(len(data)) + data + b'\0' * (-len(data) % 32)


def create_data(n, low, high, unit):
    # Dynamic tuple of (title, description, start, end, ticks, low, high, unit).
    head = 8 * 32
    empty = string(b'')
    question = b''.join(map(word, [head, head + len(empty), 0, 0, n, low, high,
                                    head + 2 * len(empty)]))
    question += empty + empty + string(unit)
    return word(64) + word(64 + len(question)) + question + word(0)


def encode(n, k):
    return FLAG + (n - k) * RADIX + k


def check_fixtures(url, bytecode):
    def rpc(method, *params):
        request = Request(url, json.dumps({
            'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params,
        }).encode(), {'Content-Type': 'application/json'})
        with urlopen(request, timeout=5) as response:
            result = json.load(response)
        require('error' not in result, f'{method}: {result.get("error")}')
        return result['result']

    account = rpc('eth_accounts')[0]

    def send(data, **transaction):
        tx = rpc('eth_sendTransaction', {'from': account, 'data': '0x' + data, **transaction})
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            receipt = rpc('eth_getTransactionReceipt', tx)
            if receipt is not None:
                require(receipt['status'] == '0x1', f'Transaction reverted: {tx}')
                return receipt
            time.sleep(0.05)
        raise SystemExit(f'No receipt for {tx}')

    address = send(bytecode)['contractAddress']

    def call(selector, data):
        return bytes.fromhex(rpc('eth_call', {
            'to': address, 'data': '0x' + selector + data.hex(),
        }, 'latest')[2:])

    def create(n, low, high, unit):
        data = create_data(n, low, high, unit)
        q = call('62c93b98', data)  # getQuestionId
        require(len(q) == 32, 'Invalid question ID response')
        send('e6f09f00' + data.hex(), to=address)  # createQuestion
        return q

    count = 0

    def check(q, answer, malformed, expected):
        nonlocal count
        actual = call(SELECTORS['isMalformedAnswerOption'][0], q + word(answer))
        require(actual == word(int(malformed)), f'Unexpected malformed flag for {answer:#x}')
        name = call(SELECTORS['getAnswerOptionName'][0], q + word(answer))
        size = int.from_bytes(name[32:64], 'big')
        require(name == word(32) + string(expected),
                f'Label for {answer:#x}: {name[64:64 + size]!r}, expected {expected!r}')
        count += 1

    unit = b'unit (tick 1 of 3) with a long storage string'
    q = create(3, -1, 0, unit)
    for k, expected in enumerate([
        b'-0.000000000000000001 ' + unit,
        b'-0.000000000000000001 ' + unit + b' (tick 1 of 3)',
        b'-0.000000000000000001 ' + unit + b' (tick 2 of 3)',
        b'0 ' + unit,
    ]):
        check(q, encode(3, k), False, expected)
    check(q, 0, False, b'Invalid')
    for answer in [1, RADIX, FLAG, FLAG + 4, encode(3, 1) | (1 << 240),
                   encode(3, 1) | (1 << 254), (1 << 256) - 1]:
        check(q, answer, True, b'Malformed')

    q = create(2, -FLAG, FLAG - 1, b'')
    check(q, encode(2, 0), False,
          b'-57896044618658097711785492504343953926634992332820282019728.792003956564819968')
    check(q, encode(2, 1), False, b'-0.000000000000000001')
    check(q, encode(2, 2), False,
          b'57896044618658097711785492504343953926634992332820282019728.792003956564819967')

    n = RADIX - 1
    q = create(n, 10000000000000000, 10000000000000001, b'')
    check(q, encode(n, 0), False, b'0.01')
    check(q, encode(n, 1), False, f'0.01 (tick 1 of {n})'.encode())
    check(q, encode(n, n), False, b'0.010000000000000001')

    unregistered = word(0)
    check(unregistered, 0, False, b'Invalid')
    check(unregistered, FLAG, True, b'Malformed')
    print(f'INV-45 EVM fixtures: {count} cases, {2 * count} public calls passed')


def main(bytecode, anvil):
    # Anvil chooses a free loopback port. Its local development keys are never printed.
    with subprocess.Popen([anvil, '--host', '127.0.0.1', '--port', '0'],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as node:
        try:
            for line in node.stdout:
                if line.startswith('Listening on '):
                    check_fixtures('http://' + line.split()[-1], bytecode)
                    return
            raise SystemExit('Anvil exited without listening')
        finally:
            node.terminate()


if __name__ == '__main__':
    main(Path(sys.argv[1]).read_text(), sys.argv[2])
