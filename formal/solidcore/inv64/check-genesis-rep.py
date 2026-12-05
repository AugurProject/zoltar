"""Reproduce the INV-64 mainnet genesis REP source and identity evidence."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess

BASELINE = 'de4776bf5475d37aee5fe609764b6f04eac959f6'
BLOCK = hex(25_677_103)
BLOCK_HASH = '0xab19846fa87d598ab7cf801092d94533b1fd4f3a0ebe2dc442c49f188f3af5b7'
AUGUR = '0x23916a8F5C3846e3100e5f587FF14F3098722F5d'
PROFILES = (
    ('yes', 'mainnet', '0xd9877FD29303f6AB5ecA8Ff326d3E128AE9A436A',
     '0xa6ff7E4A6B6D282b92d58DCDE97561d63922b342',
     '0xCf6A0A7826fa124B7705d6f3c675eAD76f1e540D',
     '0x281171519Fb41540528398d8ED3EA257f0F32A9f'),
    ('no', 'mainnet-no', '0x16d9a5eb4bF4846daccF00DD48272ea204ce754a',
     '0xD5D436A7017581B3A47b144FCafe4aE9Ed945018',
     '0x2F4005456c2F098358213f01DbE34abDAa2989A4',
     '0xbaaD633FAa0E4847A4b66043E3E92102e5800546'),
)
# SHA-256 of exact UTF-8 explorer source and decoded runtime bytes, respectively.
PINS = {
    'ReputationToken': (
        '9a25db1899f7c9626cdb1c7bfed4bd3802768c96a850b53ea569484c10fd6d82',
        'e63eed17ecdda4cb760f2c1aae721bd16449104a0d3e0e0811223488870b5d56',
    ),
    'Universe': (
        'a29e35a8fc8de20d07cb52bdac46ce97a56be540f2a53117e1dedbfd63f3de82',
        '77829c3ce723e7916683a2c158e1ec28f9a93d9ad3bd139b5b6eef016d5a2f84',
    ),
    'Augur': (
        'c92cc531d60a9fc0eb2f3c29a90a8bf3178fee780f73e0abb7ade94652e8c4aa',
        'caebec080c9dbe7147380461613d45c468eee2d1a51d404fe1d6f1f8f4e17927',
    ),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def address_word(address):
    return '0' * 24 + address[2:].lower()


def check_manifest(repo, outcome, manifest, zoltar, factory, token):
    path = f'docs/{manifest}-deployment-addresses.json'
    data = (repo / path).read_bytes()
    baseline = subprocess.check_output(['git', '-C', str(repo), 'show', f'{BASELINE}:{path}'])
    require(data == baseline, f'{path} differs from the INV-64 baseline')
    check_configuration(json.loads(data), path, outcome, zoltar, factory, token)


def check_configuration(config, path, outcome, zoltar, factory, token):
    network = config['network']
    require((network['chainId'], network['genesisOutcome'], network['genesisRepTokenAddress'])
            == (1, outcome, token), f'{path}: wrong network identity')
    steps = {step['id']: step for step in config['deploymentSteps']}
    require(steps['zoltar']['address'] == zoltar
            and steps['zoltar']['constructorArguments'][64:128] == address_word(token),
            f'{path}: wrong Zoltar address or genesis REP constructor word')
    require(steps['securityPoolFactory']['address'] == factory
            and steps['securityPoolFactory']['constructorArguments'][256:320] == address_word(zoltar),
            f'{path}: wrong SecurityPoolFactory address or Zoltar constructor word')


def fetch(url, request=None):
    command = ['curl', '-fsSL', '--retry', '2', '--max-time', '30']
    if request is not None:
        command += ['-H', 'Content-Type: application/json', '--data', json.dumps(request)]
    return json.loads(subprocess.check_output([*command, url]))


def runtime_digest(bytecode):
    return hashlib.sha256(bytes.fromhex(bytecode.removeprefix('0x'))).hexdigest()


def check_source(address, name):
    url = f'https://eth.blockscout.com/api/v2/smart-contracts/{address}'
    result = fetch(url)
    require(result['is_verified'] and result['name'] == name
            and result['proxy_type'] is None and not result['implementations']
            and not result['is_changed_bytecode'], f'{address}: unexpected verification status')
    source, runtime = PINS[name]
    require(hashlib.sha256(result['source_code'].encode()).hexdigest() == source
            and runtime_digest(result['deployed_bytecode']) == runtime,
            f'{address}: unexpected source or runtime checksum')


def check_chain(url):
    def rpc(method, *params):
        response = fetch(url, {'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
        require('result' in response, f'{method} {params}: {response.get("error")}')
        return response['result']

    def call(address, calldata):
        return rpc('eth_call', {'to': address, 'data': calldata}, BLOCK)

    require(rpc('eth_chainId') == '0x1'
            and rpc('eth_getBlockByNumber', BLOCK, False)['hash'] == BLOCK_HASH,
            'Wrong Ethereum mainnet block')
    require(runtime_digest(rpc('eth_getCode', AUGUR, BLOCK)) == PINS['Augur'][1],
            'Augur runtime mismatch')
    for outcome, _, zoltar, factory, token, universe in PROFILES:
        for address, name in ((token, 'ReputationToken'), (universe, 'Universe')):
            require(runtime_digest(rpc('eth_getCode', address, BLOCK)) == PINS[name][1],
                    f'{outcome}: {name} runtime mismatch')
        require(call(token, '0x7a0d8f8a') == '0x' + address_word(AUGUR),  # augur()
                f'{outcome}: wrong Augur logger')
        # ERC20 slots 0–2 are total supply, balances and allowances. The token's
        # first additional field is the internal universe at slot 3.
        require(rpc('eth_getStorageAt', token, '0x3', BLOCK) == '0x' + address_word(universe),
                f'{outcome}: wrong token universe')
        require(call(universe, '0xb80907f2') == '0x' + address_word(token),  # getReputationToken()
                f'{outcome}: wrong universe token')
        require(int(call(AUGUR, '0x8cfb8f21' + address_word(universe)), 16) == 1,  # isKnownUniverse(address)
                f'{outcome}: universe is not registered at Augur')
        require(rpc('eth_getCode', zoltar, BLOCK) == '0x'
                and rpc('eth_getCode', factory, BLOCK) == '0x',
                f'{outcome}: expected empty Zoltar and factory code at the observation block')
        print(f'{outcome}: runtimes and Augur route match, Zoltar and factory have no code at block')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rpc', help='also cross-check pinned Ethereum state using this archive RPC')
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[3]
    for outcome, manifest, zoltar, factory, token, _ in PROFILES:
        check_manifest(repo, outcome, manifest, zoltar, factory, token)
    check_source(AUGUR, 'Augur')
    for outcome, _, _, _, token, universe in PROFILES:
        check_source(token, 'ReputationToken')
        check_source(universe, 'Universe')
        print(f'{outcome}: configured address, verified source and runtime checksums match')
    if args.rpc:
        check_chain(args.rpc)


if __name__ == '__main__':
    main()
