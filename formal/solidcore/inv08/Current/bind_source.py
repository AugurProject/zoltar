"""Check the exact Solidity sources and compiler layout used by the projection."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

CONTRACT = 'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol'
NAME = 'SecurityPoolCapitalFeeStreams'
SOURCES = {
    CONTRACT: '6fb86d011ca91ccb096f08ef1f6f48e495b00a308b28223fe5b4935bd7bfcb81',
    'contracts/statoblast/SecurityPoolCapitalModule.sol':
        'c88fb5223ea4979cf6e4dd3469458ead2141266b3e180d4bf8824ea280d2289d',
    'contracts/statoblast/SecurityPoolBoundClones.sol':
        'd299752f0fa608e57d05c036476fde3ed2a8433e94f309bd0aee2b4c3c4ca997',
    'contracts/statoblast/CreationCodeStorage.sol':
        'ae7b39cc431cc819446236ba59196f39c91cd57528f6fa45d19e21e69cdd2abd',
    'contracts/CheckedCast.sol':
        '1d84818c1279d1041e6fb4d98e78c55b2d177923e44571c4a02c70e839c0ca58',
}
ABI = {
    'PURCHASE_FEES': ((), ('uint8',), 'view'),
    'RESOLUTION_FEES': ((), ('uint8',), 'view'),
    'initialize': (('uint48', 'uint48'), (), 'nonpayable'),
    'addStream': (('uint8', 'uint256'), (), 'nonpayable'),
    'checkpoint': ((), ('uint256',), 'nonpayable'),
    'release': (('uint48',), ('uint256',), 'nonpayable'),
    'preview': (('uint48',), ('uint256',), 'view'),
    'capitalLedger': ((), ('address',), 'view'),
    'outstandingEth': (('uint8',), ('uint256',), 'view'),
    'releasedThrough': ((), ('uint48',), 'view'),
    'rewardDuration': (('uint8',), ('uint48',), 'view'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def positions(fields):
    return [(v['label'], v['slot'], v['offset'], v['type']) for v in fields]


def main(solidity, solc):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Unexpected solc: {version}')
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
    require(len(storage) == 2, f'Unexpected storage fields: {storage}')
    array_type = storage[1][-1]
    require(storage == [
        ('releasedThrough', '0', 0, 't_uint48'),
        ('schedules', '1', 0, array_type),
    ], f'Unexpected fee-stream layout: {storage}')
    types = layout['types']
    array = types[array_type]
    require(array['encoding'] == 'inplace' and array['numberOfBytes'] == '256'
            and array_type.endswith(')2_storage'), f'Unexpected schedule array: {array}')
    schedule = types[array['base']]
    members = positions(schedule['members'])
    mapping_type = members[-1][-1]
    require(schedule['encoding'] == 'inplace' and schedule['numberOfBytes'] == '128' and members == [
        ('rewardDuration', '0', 0, 't_uint48'),
        ('lastExpiryId', '0', 6, 't_uint48'),
        ('releasedExpiryId', '0', 12, 't_uint48'),
        ('outstandingEth', '1', 0, 't_uint256'),
        ('lastEthIntegralNumerator', '2', 0, 't_uint256'),
        ('expiries', '3', 0, mapping_type),
    ], f'Unexpected schedule layout: {schedule}')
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
