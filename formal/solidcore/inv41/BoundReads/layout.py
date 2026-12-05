"""Generate the relative frozen-row and public root-array layout from solc."""

import json
from pathlib import Path
import subprocess
import sys


HARNESS = 'solidity/contracts/test/statoblast/SettlementPersistentMapHarness.sol'


def main():
    solc, output = sys.argv[1:]
    request = {
        'language': 'Solidity',
        'sources': {HARNESS: {'urls': [HARNESS]}},
        'settings': {'outputSelection': {HARNESS: {'*': ['storageLayout']}}},
    }
    result = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--base-path', '.'], input=json.dumps(request), text=True,
    ))
    for diagnostic in result.get('errors', []):
        if diagnostic['severity'] == 'error':
            raise SystemExit(diagnostic['formattedMessage'])
    layout = result['contracts'][HARNESS]['SettlementPersistentMapHarness']['storageLayout']
    types = layout['types']
    state = {item['label']: item for item in layout['storage']}

    def member(entry, label, encoding='inplace'):
        typ = types[entry['type']]
        if (typ['label'], typ['encoding']) != (label, encoding):
            raise SystemExit(f'Unexpected type for {entry["label"]}: {typ}')
        return typ

    words = {}
    offsets = {}
    for name in ('tree', 'frozenHistory', 'roots', 'frozenRoots'):
        entry = state[name]
        if entry['offset'] != 0:
            raise SystemExit(f'Unexpected byte offset for {name}')
        words[name] = int(entry['slot'])
        if name in ('roots', 'frozenRoots'):
            array = member(entry, 'uint64[]', 'dynamic_array')
            if types[array['base']]['numberOfBytes'] != '8':
                raise SystemExit(f'Unexpected element width for {name}')

    frozen = member(state['frozenHistory'], 'struct SecurityPoolFrozenHistory.Store')
    fields = {item['label']: item for item in frozen['members']}
    member(fields['lastId'], 'uint64')
    words['lastId'] = int(fields['lastId']['slot'])
    offsets['lastId'] = fields['lastId']['offset']
    nodes = member(fields['nodes'], 'mapping(uint64 => struct SecurityPoolFrozenHistory.Node)', 'mapping')
    if fields['nodes']['offset'] != 0 or types[nodes['key']]['label'] != 'uint64':
        raise SystemExit('Unexpected frozen mapping layout')
    words['nodes'] = int(fields['nodes']['slot'])
    row = {item['label']: item for item in types[nodes['value']]['members']}
    for name, width in [('timestamp', 48), ('size', 48), ('left', 64),
                        ('right', 64), ('next', 64), ('value', 256)]:
        entry = row[name]
        member(entry, f'uint{width}')
        words[name] = int(entry['slot'])
        offsets[name] = entry['offset']
    if offsets.pop('value') != 0:
        raise SystemExit('Unexpected frozen value byte offset')

    lines = ['namespace Inv41.BoundReads.Layout']
    lines.extend(f'def {name}Slot : BitVec 256 := {value}' for name, value in words.items())
    lines.extend(f'def {name}Byte : Nat := {value}' for name, value in offsets.items())
    lines.append('end Inv41.BoundReads.Layout')
    Path(output).write_text('\n'.join(lines) + '\n')


if __name__ == '__main__':
    main()
