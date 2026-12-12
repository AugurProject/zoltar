"""Check the relative Store and Node layout against pinned native solc."""

import json
from pathlib import Path
import subprocess
import sys


SOURCE = 'solidity/contracts/statoblast/SecurityPoolMaturityMap.sol'
PROBE = 'Inv42LayoutProbe.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def solc_pragma(solc):
    """The exact pragma for pinned native solc: 0.8.35 for historical sources, 0.8.39 for current ones."""
    version = subprocess.check_output([solc, '--version'], text=True)
    for release in ('0.8.35+commit.47b9dedd', '0.8.39+commit.ce47f2c8'):
        if f'Version: {release}' in version:
            return release.split('+')[0]
    raise SystemExit('Expected native solc 0.8.35+commit.47b9dedd or 0.8.39+commit.ce47f2c8')


def main(solc, destination):
    pragma = solc_pragma(solc)
    request = {
        'language': 'Solidity',
        'sources': {
            SOURCE: {'urls': [SOURCE]},
            PROBE: {'content': f'''
                pragma solidity {pragma};
                import {{ SecurityPoolMaturityMap }} from "{SOURCE}";
                contract Probe {{ SecurityPoolMaturityMap.Store store; }}
            '''},
        },
        'settings': {'outputSelection': {PROBE: {'Probe': ['storageLayout']}}},
    }
    output = json.loads(subprocess.run(
        [solc, '--base-path', '.', '--standard-json'], input=json.dumps(request),
        text=True, capture_output=True, check=True,
    ).stdout)
    errors = [error['formattedMessage'] for error in output.get('errors', [])
              if error['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    layout = output['contracts'][PROBE]['Probe']['storageLayout']
    types = layout['types']

    def signature(entry):
        return entry['label'], int(entry['slot']), entry['offset'], types[entry['type']]['label']

    [store] = layout['storage']
    require(signature(store) == ('store', 0, 0, 'struct SecurityPoolMaturityMap.Store'),
            'Unexpected probe store')
    last_id, nodes = types[store['type']]['members']
    require(signature(last_id) == ('lastId', 0, 0, 'uint48'), 'Unexpected allocation counter')
    require(signature(nodes) ==
            ('nodes', 1, 0, 'mapping(uint48 => struct SecurityPoolMaturityMap.Node)'),
            'Unexpected nodes mapping')
    mapping = types[nodes['type']]
    require(mapping['encoding'] == 'mapping' and types[mapping['key']]['numberOfBytes'] == '6',
            'Unexpected mapping key encoding')
    row = types[mapping['value']]
    require(row['numberOfBytes'] == '96' and [signature(field) for field in row['members']] ==
            [('path', 0, 0, 'uint256'), ('units', 1, 0, 'uint256'),
             ('correction', 2, 0, 'uint256')], 'Unexpected node row layout')
    Path(destination).write_text(
        'namespace Inv42.Physical.Layout\n'
        'def counter : BitVec 256 := 0\n'
        'def nodes : BitVec 256 := 1\n'
        'def path : Fin 3 := 0\n'
        'def units : Fin 3 := 1\n'
        'def correction : Fin 3 := 2\n'
        'end Inv42.Physical.Layout\n', encoding='utf-8',
    )


if __name__ == '__main__':
    main(*sys.argv[1:])
