"""Check both configured REPv2 source records, including the successful getter arm."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

here = Path(__file__).resolve().parent
identity = runpy.run_path(str(here.parents[1] / 'inv64/check-genesis-rep.py'))
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--records', type=Path, help='cached Blockscout responses as ADDRESS.source (or augur.source)')
args = parser.parse_args()


def record(address, name):
    if args.records:
        filename = 'augur.source' if name == 'Augur' else address + '.source'
        data = json.loads((args.records / filename).read_bytes())
    else:
        data = identity['fetch']('https://eth.blockscout.com/api/v2/smart-contracts/' + address)
    source = data['source_code']
    pins = identity['PINS'][name]
    if (data['name'] != name or not data['is_verified'] or data['is_changed_bytecode']
            or data['proxy_type'] is not None or data['implementations']
            or hashlib.sha256(source.encode()).hexdigest() != pins[0]
            or identity['runtime_digest'](data['deployed_bytecode']) != pins[1]):
        raise SystemExit(f'Unrecognized {name} record for {address}')
    return ' '.join(source.split())


# The current manifests retain Zoltar but configure newer factory deployments.
factories = {
    'yes': '0x13809c0a6EAf0fE817Cb2b765dB6443D5D3708F6',
    'no': '0x800DC08677D0c6203276655aeAfA17B996b870D8',
}
record(identity['AUGUR'], 'Augur')
for profile, manifest, zoltar, _, token, universe in identity['PROFILES']:
    source = record(token, 'ReputationToken')
    record(universe, 'Universe')
    path = here.parents[3] / 'docs' / (manifest + '-deployment-addresses.json')
    identity['check_configuration'](json.loads(path.read_bytes()), path, profile, zoltar, factories[profile], token)
    for fragment in (
        '_transfer(_sender, _recipient, _amount); _approve(_sender, msg.sender, allowances[_sender][msg.sender].sub(_amount));',
        'balances[_sender] = balances[_sender].sub(_amount); balances[_recipient] = balances[_recipient].add(_amount);',
        'allowances[_owner][_spender] = _amount;',
        'uint256 _totalSupply = totalSupply;',
        'else if (augur.getTimestamp() >= parentUniverse.getForkEndTime()) { return _totalSupply;',
        'augur.logReputationTokensTransferred(universe, _from, _to, _value, balances[_from], balances[_to]);',
    ):
        if fragment not in source:
            raise SystemExit(f'{profile}: missing token source binding: {fragment}')
    print(f'{profile}: token, universe, logger records and configured token match')
