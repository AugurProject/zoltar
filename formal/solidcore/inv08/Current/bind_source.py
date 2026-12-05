"""Check the exact Solidity sources and compiler layout used by the projection."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

CONTRACT = 'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol'
NAME = 'SecurityPoolCapitalFeeStreams'
SOURCES = {
    CONTRACT: 'c0afe5fbca40625af887f32a24b57cbd8bc40d7a3bbf4a4bcc170c6880f96e5e',
    'contracts/statoblast/SecurityPoolCapitalModule.sol':
        'e24c1f3ffb30a44181026058e43cb2aa6e6e7428b4d9b91c883a8e87877174d5',
    'contracts/statoblast/SecurityPoolBoundClones.sol':
        '68fef866d4c06c291f11d51b38c6e8ff66325b3be7dbe56e6cb30cc0ee9d2fe2',
    'contracts/statoblast/CreationCodeStorage.sol':
        '2a1995db9d97e0cc58dbc8dd78e738ff5768845266c0c506f77e89fcdbc64b81',
    'contracts/CheckedCast.sol':
        '634c1c1fb4335fb30e11b57084c0685587cd6e0fec86af6455221b8af64a35e4',
}
ABI = {
    'initialize': (('uint48',), (), 'nonpayable'),
    'addStream': (('uint256',), (), 'nonpayable'),
    'checkpoint': ((), ('uint256',), 'nonpayable'),
    'release': (('uint48',), ('uint256',), 'nonpayable'),
    'preview': (('uint48',), ('uint256',), 'view'),
    'capitalLedger': ((), ('address',), 'view'),
    'outstandingEth': ((), ('uint256',), 'view'),
    'releasedThrough': ((), ('uint48',), 'view'),
    'rewardDuration': ((), ('uint48',), 'view'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def positions(fields):
    return [(v['label'], v['slot'], v['offset'], v['type']) for v in fields]


def main(solidity, solc):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.35+commit.47b9dedd.' in version, f'Unexpected solc: {version}')
    sources = {}
    for path, digest in SOURCES.items():
        data = (solidity / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'INV-08 source changed: {path}')
        sources[path] = {'content': data.decode()}

    # Compile precisely the bytes checked above. Standard JSON has no filesystem import fallback.
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {CONTRACT: {NAME: ['abi', 'storageLayout']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=30))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    target = output['contracts'][CONTRACT][NAME]
    entries = target['abi']
    require(len(entries) == len(ABI) and all(f['type'] == 'function' for f in entries),
            'Unexpected fee-stream ABI entries')
    actual = {
        f['name']: (tuple(v['type'] for v in f['inputs']),
                    tuple(v['type'] for v in f['outputs']), f['stateMutability'])
        for f in entries
    }
    require(actual == ABI, f'Unexpected fee-stream ABI: {actual}')

    layout = target['storageLayout']
    storage = positions(layout['storage'])
    require(len(storage) == 7, f'Unexpected storage fields: {storage}')
    mapping_type = storage[-1][-1]
    require(storage == [
        ('releasedThrough', '0', 0, 't_uint48'),
        ('lastExpiryId', '0', 6, 't_uint48'),
        ('releasedExpiryId', '0', 12, 't_uint48'),
        ('rewardDuration', '0', 18, 't_uint48'),
        ('outstandingEth', '1', 0, 't_uint256'),
        ('lastEthIntegralNumerator', '2', 0, 't_uint256'),
        ('expiries', '3', 0, mapping_type),
    ], f'Unexpected fee-stream layout: {storage}')
    types = layout['types']
    mapping = types[mapping_type]
    require(mapping['encoding'] == 'mapping' and mapping['key'] == 't_uint48',
            f'Unexpected expiry map: {mapping}')
    expiry = types[mapping['value']]
    require(expiry['encoding'] == 'inplace' and expiry['numberOfBytes'] == '96'
            and positions(expiry['members']) == [
                ('end', '0', 0, 't_uint48'),
                ('ethRateNumerator', '1', 0, 't_uint256'),
                ('ethIntegralNumerator', '2', 0, 't_uint256'),
            ], f'Unexpected expiry layout: {expiry}')
    print(f'INV-08 source, ABI and storage layout verified for {NAME}')


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
