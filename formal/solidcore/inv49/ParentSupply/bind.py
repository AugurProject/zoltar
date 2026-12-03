"""Bind the two Augur child getters and ancestry behind their pre-fork-end branch."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

here = Path(__file__).resolve().parent
repo = here.parents[3]
identity = runpy.run_path(str(here.parents[1] / 'inv64/check-genesis-rep.py'))
augur = identity['AUGUR']
profiles = identity['PROFILES']
factories = {'yes': '0x6E551CdfD7911F2391402117e935F8a22AEB06B7',
             'no': '0xfA8F85Fe7015A3263feb6B5E3a3bFC18ce1d0217'}
parent = '0x49244BD018Ca9fd1f06ecC07B9E9De773246e5AA'
root_rep = '0x221657776846890989a759ba2973e427dff5c9bb'
legacy = '0x1985365e9f78359a9b6ad760e32412f4a445e862'
controller = '0xb3337164e91b9f05c87c7662c7ac684e8e0ff3e7'
implementation = '0x6c114b96b7a0e679c2594e3884f11526797e43d1'
time = '0xd2a04e60a4b7f6077ac2a87a8cfd81722b75b9cf'
pins = identity['PINS']
time_hash = '72a4869b12007d1d2611d2a8f978a0ec825f273f25226cfcbceb497b08e644a3'
extras = [
    ('parent', parent, 'Universe', ('202614da6d0025f7613428672cbd9b1f26dcb4f331f0a2b783e7c20976cb7cc9', pins['Universe'][1])),
    ('parentRep', root_rep, 'ReputationToken', pins['ReputationToken']),
    ('legacy', legacy, 'Delegator', ('62a08cb7eb397facfb45132f9c0b38271b978205c1930a1be845beb2ab3d8eab', 'a26daaf2fca8664858e874a3a8ede7d5673318180e1e32018754797f03e6258d')),
    ('controller', controller, 'Controller', ('3150c2e747b6c881320a4b2a152461e0341d2b6559c876a691b4eeaac8e915b7', '623de1a9c64846802cc70356a7286e368ff3393ec036574bc0094a5bf0b3a309')),
    ('implementation', implementation, 'ReputationToken', ('dec2f7ccaada47d6cce57014aa50fb89884cdfcccc89938ebef1f91f0c6a4d0e', 'e3c058f634c74582822072871883bad703f98d602bc32a47e76eaa697f4b5ead')),
    ('time', time, None, (None, time_hash)),
]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--records', type=Path)
parser.add_argument('--rpc', help='also verify the historical runtime and storage bindings on an archive RPC')
args = parser.parse_args()
require = identity['require']
word = identity['address_word']
fetch = identity['fetch']
records = [('augur', augur, 'Augur', pins['Augur']), *extras]
for _, _, _, _, token, universe in profiles:
    records += [(token, token, 'ReputationToken', pins['ReputationToken']),
                (universe, universe, 'Universe', pins['Universe'])]
require(len({r[1].lower() for r in records}) == len(records), 'Getter and logger contexts must be distinct')
sources = {}
for key, address, name, (source_hash, runtime_hash) in records:
    data = (json.loads((args.records / (key + '.source')).read_bytes()) if args.records
            else fetch('https://eth.blockscout.com/api/v2/smart-contracts/' + address))
    runtime = data['deployed_bytecode']
    require(identity['runtime_digest'](runtime) == runtime_hash, f'{key}: runtime digest')
    if name is None:
        # Dispatcher maps 188ec356 to 0x37; it calls 0x55, which returns TIMESTAMP.
        require(runtime[2:2 + 2 * 89] ==
                '6080604052348015600f57600080fd5b506004361060325760003560e01c8063188ec356146037578063db0a087c14604f575b600080fd5b603d6055565b60408051918252519081900360200190f35b603d6059565b429056',
                'Time dispatcher or TIMESTAMP return differs')
        continue
    require(data['is_verified'] and data['name'] == name and not data['is_changed_bytecode']
            and not data['proxy_type'] and not data['implementations'], f'{key}: verification record')
    source = data['source_code']
    require(hashlib.sha256(source.encode()).hexdigest() == source_hash, f'{key}: source digest')
    sources[key] = ' '.join(source.split())


def need(key, *parts):
    for part in parts:
        require(part in sources[key], f'{key}: missing {part}')


def getter(key):
    need(key, 'uint256 _totalSupply = totalSupply; if (parentUniverse == IUniverse(0)) { return '
         '_totalSupply.add(legacyRepToken.totalSupply()).sub(legacyRepToken.balanceOf(address(1))).sub(legacyRepToken.balanceOf(address(0))); '
         '} else if (augur.getTimestamp() >= parentUniverse.getForkEndTime()) { return _totalSupply; } else { '
         'return _totalSupply + parentUniverse.getReputationToken().getTotalTheoreticalSupply(); }',
         'parentUniverse = _parentUniverse;', 'legacyRepToken = IERC20(_augur.lookup("LegacyReputationToken"));')


getter('parentRep')
for outcome, manifest, zoltar, _, token, universe in profiles:
    config = json.loads((repo / 'docs' / (manifest + '-deployment-addresses.json')).read_bytes())
    # Factory constructor slot and Zoltar genesis argument must select this profile.
    identity['check_configuration'](config, manifest, outcome, zoltar, factories[outcome], token)
    getter(token)
    need(token, 'balances[_sender] = balances[_sender].sub(_amount); balances[_recipient] = balances[_recipient].add(_amount);',
         'onTokenTransfer(_sender, _recipient, _amount);', 'allowances[_owner][_spender] = _amount;',
         '_transfer(_sender, _recipient, _amount); _approve(_sender, msg.sender, allowances[_sender][msg.sender].sub(_amount));',
         'augur.logReputationTokensTransferred(universe, _from, _to, _value, balances[_from], balances[_to]);')
    need(universe, 'function getReputationToken() public view returns (IV2ReputationToken) { return reputationToken; }')
need('parent', 'function getForkEndTime() public view returns (uint256) { return forkEndTime; }',
     'function getReputationToken() public view returns (IV2ReputationToken) { return reputationToken; }')
need('augur', 'return time.getTimestamp();', 'return universes[address(_universe)];',
     'require(isKnownUniverse(_universe)); require(_universe.getReputationToken() == IReputationToken(msg.sender));',
     'logTokensTransferred(address(_universe), msg.sender, _from, _to, _value, TokenType.ReputationToken, '
     'address(0), _fromBalance, _toBalance, 0); return true; }',
     'emit TokensTransferred(_universe, _token, _from, _to, _amount, _tokenType, _market); '
     'emit TokenBalanceChanged(_universe, _from, _token, _tokenType, _market, _fromBalance, _outcome); '
     'emit TokenBalanceChanged(_universe, _to, _token, _tokenType, _market, _toBalance, _outcome); return true; }')
need('legacy', 'address _target = controller.lookup(controllerLookupName);',
     'delegatecall(gas, _target, _calldataMemoryOffset, calldatasize, 0, 0)')
need('controller', 'return registry[_key].contractAddress;')
need('implementation', 'function totalSupply() public view returns (uint256) { return supply; }',
     'function balanceOf(address _owner) public view returns (uint256) { return balances[_owner]; }')

if args.rpc:
    def rpc(method, *params):
        r = fetch(args.rpc, {'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params})
        require('result' in r, str(r))
        return r['result']

    cuts = [(hex(25_670_000), '0xfdb2009a08fb4267489ff4bfb0d88f13e2aff5044e721a5d3fd31faa2c0beb55', True),
            (identity['BLOCK'], identity['BLOCK_HASH'], False)]
    for block, block_hash, pre_end in cuts:
        h = rpc('eth_getBlockByNumber', block, False)
        require(rpc('eth_chainId') == '0x1' and h['hash'] == block_hash, 'Wrong archive cut')
        for key, address, _, (_, digest) in records:
            require(identity['runtime_digest'](rpc('eth_getCode', address, block)) == digest, f'{key}: archive runtime')

        def read(address, selector):
            return int(rpc('eth_call', {'to': address, 'data': '0x' + selector}, block), 16)

        def check(address, selector, expected):
            require(read(address, selector) == int(expected, 16), f'{address} {selector}: different read')

        for _, _, _, _, token, universe in profiles:
            check(token, '183636c5', parent)  # parentUniverse()
            check(token, '7a0d8f8a', augur)  # augur()
            require(int(rpc('eth_getStorageAt', token, '0x3', block), 16) == int(universe, 16), 'Child universe slot')
            check(universe, 'b80907f2', token)  # getReputationToken()
            check(augur, '8cfb8f21' + word(universe), '1')  # isKnownUniverse(address)
        check(augur, '16ada547', time)  # time()
        check(augur, '188ec356', h['timestamp'])  # getTimestamp()
        check(parent, 'b80907f2', root_rep)
        check(parent, '77e71ee5', '0x6a6fe84b')  # getForkEndTime()
        check(root_rep, '183636c5', '0')
        check(root_rep, 'd5466777', legacy)  # legacyRepToken()
        check(legacy, '3018205f', controller)  # getController()
        key = 'ReputationToken'.encode().hex().ljust(64, '0')
        check(legacy, 'bef72fa2', key)  # controllerLookupName()
        check(controller, 'f39ec1f7' + key, implementation)  # lookup(bytes32)

        before_end = int(h['timestamp'], 16) < read(parent, '77e71ee5')
        require(before_end == pre_end, 'Archive cut does not match expected getter arm')
        parent_supply = read(root_rep, '18160ddd') + read(legacy, '18160ddd')
        require(parent_supply < 2**256, 'Parent gross addition overflows')
        parent_supply -= read(legacy, '70a08231' + format(1, '064x')) + read(legacy, '70a08231' + format(0, '064x'))
        require(parent_supply >= 0 and read(root_rep, '238d3590') == parent_supply, 'Parent theoretical supply')
        for _, _, _, _, token, _ in profiles:
            supply = read(token, '18160ddd')
            expected = (supply + parent_supply) % 2**256 if pre_end else supply
            require(read(token, '238d3590') == expected, f'{token}: archive theoretical supply')

print('namespace Inv49.ParentSupply.SourcePins')
for outcome, _, _, _, token, _ in profiles:
    print(f'def {outcome} : Nat := {token}')
print('end Inv49.ParentSupply.SourcePins')
