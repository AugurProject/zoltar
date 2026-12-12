"""Check storage fields read at the prepare-history cut with native solc."""

import json
from pathlib import Path
import subprocess
import sys


def mapping_members(contracts, path, contract, name, slot):
    layout = contracts[path][contract]['storageLayout']
    entry = next(item for item in layout['storage'] if item['label'] == name)
    mapping = layout['types'][entry['type']]
    if (entry['slot'], entry['offset'], mapping['encoding'], mapping['key']) != (
        slot, 0, 'mapping', 't_uint248'
    ):
        sys.exit(f'Unexpected {contract}.{name} layout')
    return {
        item['label']: (item['slot'], item['offset'], item['type'])
        for item in layout['types'][mapping['value']]['members']
    }


def main():
    solc, profile = sys.argv[1:]
    sources = json.loads(Path(profile).read_text())
    zoltar = 'contracts/Zoltar.sol'
    coordinator = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in sources.items()},
        'settings': {
            'evmVersion': 'osaka',
            'outputSelection': {
                zoltar: {'Zoltar': ['storageLayout']},
                coordinator: {'SecurityPoolForkCoordinator': ['storageLayout']},
            },
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True,
    ))
    for error in output.get('errors', []):
        if error['severity'] == 'error':
            sys.exit(error['formattedMessage'])
    native = mapping_members(output['contracts'], zoltar, 'Zoltar', 'universes', '0')
    expected = {
        'forkTime': ('0', 0, 't_uint256'),
        'forkQuestionId': ('1', 0, 't_uint256'),
        'forkingOutcomeIndex': ('2', 0, 't_uint256'),
        'parentUniverseId': ('4', 0, 't_uint248'),
    }
    native_token = native.pop('reputationToken')
    if (native != expected or native_token[:2] != ('3', 0)
            or not native_token[2].startswith('t_contract(ReputationToken)')):
        sys.exit('Unexpected Zoltar universe tuple storage fields')
    branch = mapping_members(output['contracts'], coordinator, 'SecurityPoolForkCoordinator', 'branches', '3')
    if branch['prepared'] != ('5', 0, 't_bool') or branch['fixedRoot'] != ('5', 23, 't_uint64'):
        sys.exit('Unexpected coordinator prepared/root packed fields')
    print('Bound Zoltar universe fields and coordinator prepared/root fields')


if __name__ == '__main__':
    main()
