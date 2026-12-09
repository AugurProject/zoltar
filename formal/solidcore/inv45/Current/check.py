"""Bind the source projection to the current source, selectors and layout."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

SOURCES = {
    'ZoltarQuestionData.sol': '5bce6098ecc3dcf914ffdde43b397012448b0cf8af774763305587296cb7a003',
    'ScalarOutcomes.sol': '89cf210206f5cd3fa2f288908e4ec00d22a547f0b077d9cbe3b155cd6b975c06',
    'DecimalStrings.sol': 'cdc518e4c4bfb70f7963996618c6da544c96d852c328f4f107f03bbb1a2d7fa2',
    'Pagination.sol': 'ff15423649a6d963b1e65b21223db9f7631b21e2c658e83a43b5b8e37b9a677e',
}
SELECTORS = {
    'getAnswerOptionName': ('ac9087c0', 'string'),
    'isMalformedAnswerOption': ('29d637e6', 'bool'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def positions(fields):
    return [(v['label'], v['slot'], v['offset'], v['type']) for v in fields]


def compile_bound_sources(solidity, solc):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Unexpected solc: {version}')
    sources = {}
    for path, digest in SOURCES.items():
        data = (solidity / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'INV-45 source changed: {path}')
        sources[path] = {'content': data.decode()}

    source = 'ZoltarQuestionData.sol'
    name = 'ZoltarQuestionData'
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'viaIR': True, 'outputSelection': {source: {name: [
            'abi', 'storageLayout', 'evm.methodIdentifiers', 'evm.bytecode.object',
        ]}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=30))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    target = output['contracts'][source][name]
    for name, (selector, returns) in SELECTORS.items():
        entry, = [e for e in target['abi'] if e.get('name') == name]
        require(entry['type'] == 'function' and entry['stateMutability'] == 'view'
                and [x['type'] for x in entry['inputs']] == ['uint256', 'uint256']
                and [x['type'] for x in entry['outputs']] == [returns]
                and target['evm']['methodIdentifiers'][f'{name}(uint256,uint256)'] == selector,
                f'Unexpected public ABI: {entry}')

    layout = target['storageLayout']
    storage = {s['label']: s for s in layout['storage']}
    labels, questions = storage['outcomeLabels'], storage['questions']
    types = layout['types']
    labels_type, questions_type = types[labels['type']], types[questions['type']]
    for entry, slot, kind in [(labels, '1', labels_type), (questions, '2', questions_type)]:
        require(entry['slot'] == slot and entry['offset'] == 0 and kind['encoding'] == 'mapping'
                and kind['key'] == 't_uint256', f'Unexpected mapping: {entry}')
    label_array = types[labels_type['value']]
    require(label_array['encoding'] == 'dynamic_array' and label_array['base'] == 't_string_storage',
            f'Unexpected label array: {label_array}')
    fields = positions(types[questions_type['value']]['members'])
    require(fields == [
        ('title', '0', 0, 't_string_storage'),
        ('description', '1', 0, 't_string_storage'),
        ('startTime', '2', 0, 't_uint48'),
        ('endTime', '2', 6, 't_uint48'),
        ('numTicks', '2', 12, 't_uint120'),
        ('displayValueMin', '3', 0, 't_int256'),
        ('displayValueMax', '4', 0, 't_int256'),
        ('answerUnit', '5', 0, 't_string_storage'),
    ] and types['t_string_storage']['encoding'] == 'bytes', f'Unexpected question layout: {fields}')
    print('INV-45: 4 source hashes, 2 selectors and scalar storage layout verified')
    return target['evm']['bytecode']['object']


if __name__ == '__main__':
    bytecode = compile_bound_sources(Path(sys.argv[1]), sys.argv[2])
    if len(sys.argv) == 4:
        Path(sys.argv[3]).write_text(bytecode)
