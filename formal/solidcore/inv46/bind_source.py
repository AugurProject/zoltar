"""Bind the live catalogue, checked Solidity and compiled fixtures to INV-46."""

from decimal import Decimal
import hashlib
import json
import re
import subprocess
import sys
from html.parser import HTMLParser
from pathlib import Path

BASE = '57a87e13388173948132d9aec137d9732c6ff7a3'
TITLE = 'INV-46Funding target through runoff'
CLAIM = (
    'Forking an underfunded settlement book with live units preserves its funding target. '
    'Repeated partial or zero funding cannot lower the amount required for those same liabilities. '
    'A book with unchanged units is still in runoff at one raw unit below the target and is funded at equality.'
)
CORE = 'contracts/statoblast/'
ORACLE = CORE + 'openOracle/'
VENDOR = ORACLE + 'openzeppelin/contracts/'
ALIAS = '@openzeppelin/contracts/'
SOLC_VERSION = '0.8.35+commit.47b9dedd'
FIXTURES = {
    'SecurityPoolSettlementBook': 'SecurityPoolSettlementBook',
    'SecurityPoolSettlementWriter': 'SecurityPoolSettlementState',
    'SecurityPoolSettlementBookDeployer': 'SecurityPoolModuleDeployers',
    'SecurityPoolSettlement': 'SecurityPoolSettlement',
    'SecurityPoolForkCoordinator': 'SecurityPoolForkCoordinator',
    'SecurityPoolPurchase': 'SecurityPoolPurchase',
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


class Catalogue(HTMLParser):
    def __init__(self):
        super().__init__()
        self.matches = 0
        self.depth = 0
        self.capture = None
        self.fields = {'summary': [], 'property': []}

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if values.get('id') == 'inv-46':
            require(tag == 'details' and not self.depth, 'INV-46 must have a unique details anchor')
            self.matches += 1
            self.depth = 1
        elif self.depth and tag == 'details':
            self.depth += 1
        if self.depth == 1:
            field = None
            if tag == 'summary':
                field = 'summary'
            if 'invariant-property' in (values.get('class') or '').split():
                require(tag == 'div', 'INV-46 property must be a div')
                field = 'property'
            if field:
                require(self.capture is None, 'Nested INV-46 claim field')
                item = []
                self.fields[field].append(item)
                self.capture = (tag, item, 0)
                return
        if self.capture and self.capture[0] == tag:
            closing, item, nested = self.capture
            self.capture = (closing, item, nested + 1)

    def handle_endtag(self, tag):
        if self.capture and self.capture[0] == tag:
            closing, item, nested = self.capture
            self.capture = (closing, item, nested - 1) if nested else None
        if self.depth and tag == 'details':
            self.depth -= 1
            require(self.depth or self.capture is None, 'Unclosed INV-46 claim field')

    def handle_data(self, data):
        if self.capture:
            self.capture[1].append(data)


def bind_catalogue(html):
    parser = Catalogue()
    parser.feed(html)
    parser.close()
    require(parser.matches == 1 and parser.depth == 0, 'Expected one closed INV-46 entry')
    require(all(len(items) == 1 for items in parser.fields.values()), 'Expected one title and one claim')
    title, claim = (' '.join(''.join(items[0]).split()) for items in parser.fields.values())
    require(title.replace('INV-46 ', 'INV-46', 1) == TITLE, 'INV-46 title changed')
    require(claim == CLAIM, 'INV-46 required property changed')


def source_inputs(repo):
    raw = {
        file.relative_to(repo / 'solidity').as_posix(): file.read_bytes()
        for file in sorted((repo / 'solidity/contracts').rglob('*.sol'))
    }
    sources = {}
    for key, data in raw.items():
        content = data.decode().replace('\r\n', '\n').replace('\r', '\n')
        if key.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
        sources[key] = {'content': content}
        if key.startswith(VENDOR):
            sources[ALIAS + key.removeprefix(VENDOR)] = {'content': content}
    return raw, sources


def fixture_path(name):
    return CORE + FIXTURES[name] + '.sol'


def recompile(compiler, sources, artifact):
    version = subprocess.check_output([compiler, '--version'], text=True)
    require(f'Version: {SOLC_VERSION}.' in version, 'Expected native solc ' + SOLC_VERSION)
    profile = artifact['compilerProfiles']['main']
    require(profile['version'].startswith(SOLC_VERSION + '.'), 'Wrong fixture compiler')
    settings = {
        'viaIR': True,
        'evmVersion': 'osaka',
        'optimizer': {'enabled': True, 'runs': 0},
        'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
    }
    for key, value in settings.items():
        require(profile['settings'].get(key) == value, 'Wrong fixture setting: ' + key)
    selection = {'*': {'': ['ast']}}
    for name in FIXTURES:
        selection.setdefault(fixture_path(name), {})[name] = [
            'abi', 'evm.bytecode.object', 'evm.deployedBytecode.object',
            'evm.deployedBytecode.immutableReferences',
        ]
    settings['outputSelection'] = selection
    request = {'language': 'Solidity', 'sources': sources, 'settings': settings}
    output = json.loads(subprocess.check_output(
        [compiler, '--standard-json'], input=json.dumps(request), text=True,
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output


def git_blobs(repo):
    entries = subprocess.check_output(
        ['git', '-C', str(repo), 'ls-tree', '-r', '-z', BASE, '--', 'solidity'],
    )
    blobs = {}
    for entry in filter(None, entries.decode().split('\0')):
        metadata, key = entry.split('\t', 1)
        _, kind, oid = metadata.split()
        if kind == 'blob':
            blobs[key.removeprefix('solidity/')] = oid
    require(blobs, 'Baseline Solidity tree is unavailable')
    return blobs


def check_dependencies(repo, raw, compiled):
    blobs = git_blobs(repo)
    todo = {fixture_path(name) for name in FIXTURES}
    seen = set()
    while todo:
        key = todo.pop()
        if key in seen:
            continue
        seen.add(key)
        local = VENDOR + key.removeprefix(ALIAS) if key.startswith(ALIAS) else key
        data = raw[local]
        git_hash = hashlib.sha1(f'blob {len(data)}\0'.encode() + data).hexdigest()
        require(git_hash == blobs.get(local), 'INV-46 source changed: ' + local)
        imports = compiled['sources'][key]['ast']['nodes']
        todo.update(node['absolutePath'] for node in imports if node['nodeType'] == 'ImportDirective')


def check_fixtures(repo, compiled, artifact):
    typescript = (repo / 'solidity/ts/types/contractArtifact.ts').read_text()
    for name in FIXTURES:
        path = fixture_path(name)
        current = artifact['contracts'][path][name]
        fresh = compiled['contracts'][path][name]
        require(current['abi'] == fresh['abi'], 'Fixture ABI mismatch: ' + name)
        for part in ('bytecode', 'deployedBytecode'):
            require(current['evm'][part]['object'] == fresh['evm'][part]['object'],
                    f'Fixture {part} mismatch: {name}')
        part = 'deployedBytecode'
        require(current['evm'][part]['immutableReferences'] == fresh['evm'][part]['immutableReferences'],
                'Fixture immutable reference mismatch: ' + name)
        export = f"export const {path.removeprefix('contracts/').removesuffix('.sol').replace('/', '_')}_{name} = "
        suffix = typescript.partition(export)[2]
        require(suffix, 'Missing TypeScript fixture: ' + name)
        ts_fixture, _ = json.JSONDecoder().raw_decode(suffix)
        require(ts_fixture == {key: current[key] for key in ('abi', 'evm')},
                'TypeScript fixture mismatch: ' + name)


def emit_lean(sources, compiled):
    paths = {v['id']: k for k, v in compiled['sources'].items()}

    def text(node):
        start, length, file_id = map(int, node['src'].split(':'))
        source = sources[paths[file_id]]['content'].encode()
        return ' '.join(source[start:start + length].decode().split())

    def member(contract, name, kind='FunctionDefinition'):
        path = CORE + contract + '.sol'
        nodes = compiled['sources'][path]['ast']['nodes']
        definitions = [n for c in nodes if c.get('name') == contract for n in c['nodes']
                       if n.get('name') == name and n['nodeType'] == kind]
        require(len(definitions) == 1, f'Expected one {contract}.{name}')
        return definitions[0]

    def statements(contract, name):
        return [text(node) for node in member(contract, name)['body']['statements']]

    book = 'SecurityPoolSettlementBook'
    pricing = 'SecurityPoolSettlementPricing'
    math = 'SecurityPoolSettlementMath'
    scale = member(math, 'SCALE', 'VariableDeclaration')['value']
    require(scale['nodeType'] == 'Literal' and scale['kind'] == 'number', 'Expected literal SCALE')
    scale_value = int(Decimal(scale['value']))
    require(text(scale) == '1e9' and scale_value == 10 ** 9, 'Unexpected SCALE')
    require(text(member(pricing, 'UNIT_SCALE', 'VariableDeclaration')['value']) == 'SettlementMath.SCALE',
            'Pricing uses a different scale')
    root = statements(book, 'createBook')
    require(root[0] == 'bookId = ++lastBookId', 'Unexpected root allocation')
    target = re.fullmatch(r'fundingTargets\[bookId\] = FundingTarget\((\d+), (\d+)\)', root[1])
    require(target and target.groups() == ('1', '1'), 'Unexpected root funding target')
    require(statements(book, 'createChildBook')[:7] == [
        'Book storage source = _book(sourceBookId)',
        "require(source.isSealed, 'Settlement source not sealed')",
        "require(fundedCashAttoEth <= requiredForkCash(sourceBookId), 'Child cash exceeds liabilities')",
        'bookId = ++lastBookId',
        'Book storage child = books[bookId]',
        'fundingTargets[bookId] = _childTarget(sourceBookId, source)',
        'child.cashAttoEth = fundedCashAttoEth',
    ] and statements(book, 'createChildBook')[7] == 'child.units = source.units', 'Child projection changed')
    expected = {
        (book, 'topUp'): 'book.cashAttoEth += cashAttoEth',
        (pricing, 'requiredCash'): 'return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, feeRemainders[bookId])',
        (pricing, 'isCashFunded'): 'return _book(bookId).cashAttoEth >= requiredCash(bookId)',
        (pricing, 'requiredForkCash'): 'return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, 0)',
        (pricing, '_childTarget'): 'return book.units != 0 && isCashFunded(bookId) ? FundingTarget(book.cashAttoEth * UNIT_SCALE, book.units) : fundingTargets[bookId]',
        (math, 'requiredCash'): 'return Math.ceilDiv(Math.mulDiv(units, numerator, denominator, Math.Rounding.Ceil) + remainder, SCALE)',
    }
    for (contract, name), statement in expected.items():
        require(statement in statements(contract, name), f'Source projection changed: {contract}.{name}')
    numerator, denominator = target.groups()
    return (
        'namespace Inv46\n'
        f'def scale : Nat := {scale_value}\n'
        f'def rootNumerator : Nat := {numerator}\n'
        f'def rootDenominator : Nat := {denominator}\n'
        'end Inv46\n'
    )


def main(repo, compiler):
    bind_catalogue((repo / 'docs/reference/invariants.html').read_text())
    artifact = json.loads((repo / 'solidity/artifacts/Contracts.json').read_text())
    raw, sources = source_inputs(repo)
    compiled = recompile(compiler, sources, artifact)
    check_dependencies(repo, raw, compiled)
    check_fixtures(repo, compiled, artifact)
    print(emit_lean(sources, compiled), end='')


if __name__ == '__main__':
    try:
        main(Path(sys.argv[1]), sys.argv[2])
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f'INV-46 binding failed: {error}') from error
