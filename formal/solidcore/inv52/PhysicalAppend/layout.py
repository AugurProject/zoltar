"""Extract and validate the frozen-history layout in the production owners."""
import json
import re
import subprocess
import sys
from pathlib import Path, PurePosixPath


def compile_layouts(repo, solc):
    root = 'contracts/statoblast/'
    targets = {root + name + '.sol': name for name in
               ('SecurityPoolReporterLedger', 'SecurityPoolSettlementBook')}
    sources = {}
    pending = list(targets)
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        source = (repo / 'solidity' / path).read_text()
        if path.startswith(root + "openOracle/"):
            source = source.replace("pragma solidity 0.8.28;", "pragma solidity 0.8.35;", 1)
        sources[path] = {'content': source}
        for target in re.findall(r'\bimport\b[^;]*?[\'"]([^\'"]+)[\'"]\s*;', source):
            if target.startswith('.'):
                resolved = (repo / 'solidity' / PurePosixPath(path).parent / target).resolve()
                pending.append(resolved.relative_to(repo / 'solidity').as_posix())
            elif target.startswith('@openzeppelin/contracts/'):
                pending.append(root + 'openOracle/openzeppelin/contracts/' +
                               target.removeprefix('@openzeppelin/contracts/'))
            else:
                pending.append(target)
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'remappings': ['@openzeppelin/contracts/=' +
                           root + 'openOracle/openzeppelin/contracts/'],
            'outputSelection': {path: {name: ['storageLayout']} for path, name in targets.items()},
        },
    }
    output = json.loads(subprocess.run([solc, '--standard-json'], input=json.dumps(request),
                                       text=True, capture_output=True, check=True).stdout)
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    return {name: output['contracts'][path][name]['storageLayout']
            for path, name in targets.items()}


def extract(layout):
    types = layout['types']
    store, = (field for field in layout['storage'] if field['label'] == 'frozenHistory')
    assert store['offset'] == 0
    store_type = types[store['type']]
    assert store_type['label'] == 'struct SecurityPoolFrozenHistory.Store'
    assert store_type['encoding'] == 'inplace' and store_type['numberOfBytes'] == '64'
    last_id, nodes = store_type['members']
    assert [last_id['label'], nodes['label']] == ['lastId', 'nodes']
    mapping = types[nodes['type']]
    assert nodes['offset'] == 0 and mapping['encoding'] == 'mapping'
    assert types[mapping['key']]['label'] == 'uint64'
    node_type = types[mapping['value']]
    assert node_type['label'] == 'struct SecurityPoolFrozenHistory.Node'
    assert node_type['encoding'] == 'inplace' and node_type['numberOfBytes'] == '96'
    widths = {'lastId': 8, 'timestamp': 6, 'size': 6, 'left': 8, 'right': 8,
              'next': 8, 'value': 32}
    fields = [last_id, *node_type['members']]
    assert [field['label'] for field in fields] == list(widths)
    values = {}
    for field in fields:
        name = field['label']
        width = widths[name]
        ty = types[field['type']]
        assert ty['encoding'] == 'inplace' and ty['label'] == f'uint{width * 8}'
        assert int(ty['numberOfBytes']) == width
        values[name + 'Slot'] = int(field['slot'])
        values[name + 'Offset'] = field['offset']
        values[name + 'Bytes'] = width
    values['nodesSlot'] = int(nodes['slot'])
    return int(store['slot']), values


def main():
    repo, solc = sys.argv[1:]
    layouts = compile_layouts(Path(repo), solc)
    reporter, reporter_layout = extract(layouts['SecurityPoolReporterLedger'])
    settlement, settlement_layout = extract(layouts['SecurityPoolSettlementBook'])
    assert reporter_layout == settlement_layout
    print('namespace Inv52.Physical')
    for name, value in [*reporter_layout.items(), ('reporterBase', reporter),
                        ('settlementBase', settlement)]:
        print(f'def {name} : Nat := {value}')
    print('end Inv52.Physical')


if __name__ == '__main__':
    main()
