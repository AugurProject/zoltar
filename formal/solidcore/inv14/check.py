"""Check the current INV-14 catalogue entry, Solidity binding and Lean proof."""
import hashlib
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASE = '7e12dbd7c6987f9defefa1d49068d4457cca9d05'
CLAIM = (
    'In an eligible source, a holder’s recovery rights for each outcome equal source shares less '
    'previously detached rights, plus independently received credits. Forwarding credits spends them '
    'first. Consuming x complete sets reduces each of the three rights by exactly x and leaves child '
    'shares unchanged.'
)
CORE = 'contracts/statoblast/'
FIXTURES = {
    'ShareToken': CORE + 'tokens/ShareToken.sol',
    'SecurityPoolSettlementBook': CORE + 'SecurityPoolSettlementBook.sol',
    'SecurityPoolForkCoordinator': CORE + 'SecurityPoolForkCoordinator.sol',
    'ShareTokenRecoveryTestPool': 'contracts/test/statoblast/ShareTokenRecoveryTestPool.sol',
}
AUDITED = set(FIXTURES.values()) | {
    CORE + 'tokens/ERC1155.sol',
    CORE + 'tokens/TokenId.sol',
    CORE + 'BinaryOutcomes.sol',
    'contracts/Constants.sol',
}
ENTRYPOINTS = {
    'rights_view', 'eligible_rights_view', 'writer_valid', 'reachable_valid', 'token_id_injective',
    'spend_spec', 'transfer_spec', 'consume_spec', 'consume_live_view', 'forwarding_spec',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


class Catalogue(HTMLParser):
    def __init__(self):
        super().__init__()
        self.entries = 0
        self.depth = 0
        self.capture = None
        self.properties = []

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if values.get('id') == 'inv-14':
            require(tag == 'details' and not self.depth, 'Invalid INV-14 anchor')
            self.entries += 1
            self.depth = 1
        elif self.depth and tag == 'details':
            self.depth += 1
        if self.depth and 'invariant-property' in (values.get('class') or '').split():
            require(tag == 'div' and self.capture is None, 'Invalid INV-14 property element')
            self.properties.append([])
            self.capture = 1
        elif self.capture is not None and tag == 'div':
            self.capture += 1

    def handle_endtag(self, tag):
        if self.capture is not None and tag == 'div':
            self.capture = self.capture - 1 or None
        if self.depth and tag == 'details':
            self.depth -= 1
            require(self.depth or self.capture is None, 'Unclosed INV-14 property')

    def handle_data(self, data):
        if self.capture is not None:
            self.properties[-1].append(data)


def check_catalogue():
    catalogue = Catalogue()
    catalogue.feed((REPO / 'docs/reference/invariants.html').read_text(encoding='utf-8'))
    catalogue.close()
    require(catalogue.entries == 1 and catalogue.depth == 0, 'Expected one closed INV-14 entry')
    require(len(catalogue.properties) == 1, 'Expected one INV-14 property')
    actual = ' '.join(''.join(catalogue.properties[0]).split())
    require(actual == CLAIM, f'INV-14 property changed: {actual}')


def compile_fixtures():
    solc = os.environ.get('SOLC_035', 'solc-0.8.35')
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, 'Expected native solc 0.8.35')
    base = REPO / 'solidity'
    oracle = CORE + 'openOracle/'
    vendor = oracle + 'openzeppelin/contracts/'
    sources = {}
    for file in sorted((base / 'contracts').rglob('*.sol')):
        key = file.relative_to(base).as_posix()
        content = file.read_text(encoding='utf-8')
        if key.startswith(oracle):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
        sources[key] = {'content': content}
        if key.startswith(vendor):
            sources['@openzeppelin/contracts/' + key.removeprefix(vendor)] = sources[key]

    fields = ['evm.bytecode.object', 'evm.deployedBytecode.object']
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'outputSelection': {path: {name: fields} for name, path in FIXTURES.items()},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, cwd=REPO,
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    fixtures = {}
    for name, path in FIXTURES.items():
        evm = output['contracts'][path][name]['evm']
        fixtures[name] = {
            field: hashlib.sha256(bytes.fromhex(evm[field]['object'])).hexdigest()
            for field in ('bytecode', 'deployedBytecode')
        }
    return fixtures


def audit_lean():
    lean = os.environ.get('LEAN', 'lean')
    env = {key: value for key, value in os.environ.items() if key not in ('LEAN_PATH', 'LEAN_SRC_PATH')}
    version = subprocess.check_output([lean, '--version'], text=True, env=env)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    result = subprocess.run(
        [lean, '-j1', '-DwarningAsError=true', 'Inv14.lean'], cwd=HERE, env=env,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    print(result.stdout, end='')
    require(result.returncode == 0, 'Lean proof failed')
    expected = ENTRYPOINTS.copy()
    for line in result.stdout.splitlines():
        report = re.fullmatch(r"'Inv14\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(report is not None, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in expected, f'Unexpected Lean entrypoint: {name}')
        require(not axioms or set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                f'Unexpected axioms: {line}')
        expected.remove(name)
    require(not expected, f'Missing Lean audit reports: {sorted(expected)}')


def main():
    check_catalogue()
    for key in sorted(AUDITED):
        path = 'solidity/' + key
        expected = subprocess.check_output(['git', 'rev-parse', f'{BASE}:{path}'], cwd=REPO).strip()
        current = subprocess.check_output(['git', 'hash-object', '--no-filters', path], cwd=REPO).strip()
        require(current == expected, f'Audited Solidity changed: {path}')
    expected = json.loads((HERE / 'fixtures.json').read_text(encoding='utf-8'))
    require(compile_fixtures() == expected, 'Compiled INV-14 fixtures changed')
    audit_lean()
    print('INV-14 live property, audited Solidity, compiled fixtures and Lean checks passed')


if __name__ == '__main__':
    main()
