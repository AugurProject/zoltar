"""Bind the reviewed writer projection to the current native solc input."""
import json
import posixpath
import re
import subprocess
import sys
from pathlib import Path
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

CURRENT = '83bf7101a4479120ce5633ae719af813a819d345'
HISTORICAL = 'aa0441aea18c3d02c25c65d16b16a205c7fe89a6'
ROOT = 'contracts/statoblast/'
OZ = ROOT + 'openOracle/openzeppelin/contracts/'
HARNESS = 'contracts/test/statoblast/InvariantMathHarness.sol'

BOOK = 'SecurityPoolSettlementBook'
PRICING = 'SecurityPoolSettlementPricing'
STATE = 'SecurityPoolSettlementState'
WRITER = 'SecurityPoolSettlementWriter'
MATH = 'SecurityPoolSettlementMath'
SETTLEMENT = 'SecurityPoolSettlement'


def verify(condition, message):
    if not condition:
        raise SystemExit(message)


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def expression(node):
    if node is None:
        return None
    kind = node['nodeType']
    if kind == 'Identifier':
        return ('ref', node['referencedDeclaration'])
    if kind == 'MemberAccess':
        return ('member', expression(node['expression']), node.get('referencedDeclaration'))
    if kind == 'IndexAccess':
        return ('index', expression(node['baseExpression']), expression(node['indexExpression']))
    if kind == 'FunctionCall' and not node.get('names'):
        return ('call', expression(node['expression']), *(expression(arg) for arg in node['arguments']))
    if kind == 'Literal':
        return ('literal', node['kind'], node['value'])
    if kind == 'BinaryOperation':
        return (node['operator'], expression(node['leftExpression']), expression(node['rightExpression']))
    if kind == 'Conditional':
        return ('if', *(expression(node[key]) for key in ('condition', 'trueExpression', 'falseExpression')))
    return (kind,)


def check_writer_layout(book, writer):
    # Type IDs and contract metadata are compiler references. Compare the
    # actual placements and recursively follow each layout's own type IDs.
    def placement(entry):
        return (entry['label'], entry['slot'], entry['offset'])

    def compare_type(book_id, writer_id, path):
        book_type = book['types'][book_id]
        writer_type = writer['types'][writer_id]
        for key in ('label', 'encoding', 'numberOfBytes'):
            verify(book_type[key] == writer_type[key], f'Storage layout mismatch at {path}: {key}')
        compare_entries(book_type.get('members', []), writer_type.get('members', []), path)
        for key in ('key', 'value', 'base'):
            verify((key in book_type) == (key in writer_type), f'Storage layout mismatch at {path}: {key}')
            if key in book_type:
                compare_type(book_type[key], writer_type[key], f'{path}.{key}')

    def compare_entries(book_entries, writer_entries, path):
        verify(len(book_entries) == len(writer_entries), f'Storage layout mismatch at {path}: entry count')
        for book_entry, writer_entry in zip(book_entries, writer_entries):
            entry_path = f'{path}.{book_entry["label"]}'
            verify(
                placement(book_entry) == placement(writer_entry),
                f'Storage layout mismatch at {entry_path}: book {placement(book_entry)}, writer {placement(writer_entry)}',
            )
            compare_type(book_entry['type'], writer_entry['type'], entry_path)

    compare_entries(book['storage'], writer['storage'], WRITER)


def main(repo, solc, work):
    def at(revision, path):
        return subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=repo)

    def pin(path, revision=CURRENT):
        content = (repo / path).read_bytes()
        verify(PR3.matches(path, at(revision, path), content), f'{path} differs from {revision}')
        return content.decode()

    pin('docs/reference/invariants.html')
    pin('solidity/' + ROOT + 'SecurityPool.sol')
    pin('solidity/' + ROOT + 'SecurityPoolModuleDeployers.sol')
    sources = {}
    pending = [ROOT + name + '.sol' for name in (BOOK, SETTLEMENT)] + [HARNESS]
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        physical = path.replace('@openzeppelin/contracts/', OZ, 1)
        contents = pin('solidity/' + physical)
        sources[path] = {'content': contents}
        for dep in re.findall(r'\bimport\b[^;]*?["\']([^"\']+)["\']\s*;', contents):
            pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(path), dep))
                           if dep.startswith('.') else dep)

    version = subprocess.check_output([solc, '--version'], text=True)
    verify(re.search(r'^Version: 0\.8\.35\+commit\.47b9dedd\.(?!Emscripten)', version, re.M),
           f'Expected native solc 0.8.35, got {version}')
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'outputSelection': {
                '*': {'': ['ast']},
                ROOT + BOOK + '.sol': {BOOK: ['evm.bytecode.object', 'storageLayout']},
                ROOT + STATE + '.sol': {WRITER: ['storageLayout']},
                ROOT + SETTLEMENT + '.sol': {SETTLEMENT: ['evm.bytecode.object']},
                HARNESS: {'InvariantMathHarness': ['evm.bytecode.object']},
            },
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, cwd=repo,
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    verify(not errors, '\n'.join(errors))
    artifacts = output['contracts']
    check_writer_layout(
        artifacts[ROOT + BOOK + '.sol'][BOOK]['storageLayout'],
        artifacts[ROOT + STATE + '.sol'][WRITER]['storageLayout'],
    )
    files = {entry['id']: path for path, entry in output['sources'].items()}
    contracts_by_name = {
        node['name']: node
        for entry in output['sources'].values() for node in entry['ast']['nodes']
        if node['nodeType'] == 'ContractDefinition'
    }
    contracts = {name: node['nodes'] for name, node in contracts_by_name.items()}

    def member(contract, name):
        node, = (node for node in contracts[contract] if node.get('name') == name)
        return node

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        source = sources[files[file_id]]['content'].encode()[start:start + length].decode()
        return ' '.join(source.split())

    def references(node):
        return {item.get('referencedDeclaration') for item in walk(node)}

    def connects(contract, name, *targets):
        refs = references(member(contract, name)['body'])
        for target in targets:
            verify(member(*target)['id'] in refs, f'{contract}.{name} must resolve {target}')

    def literal(node, value):
        verify(fragment(node['value']) == value, f'Unexpected value for {node["name"]}')

    scale = member(MATH, 'SCALE')
    limit = member(PRICING, 'AMOUNT_BOUND')
    literal(scale, '1e9')
    literal(limit, '1 << 128')
    literal(member(MATH, 'LIMIT'), '1 << 128')
    verify(member(PRICING, 'UNIT_SCALE')['value']['referencedDeclaration'] == scale['id'],
           'Pricing scale must resolve to SettlementMath.SCALE')

    structure = member(STATE, 'Book')
    projected = {field['id']: field['name'] for field in structure['members']
                 if field['name'] in ('cashAttoEth', 'units')}
    projected.update({member(STATE, name)['id']: name for name in ('fundingTargets', 'feeRemainders')})
    writes = {}
    for contract, declarations in contracts.items():
        for fn in declarations:
            if fn.get('body') is None:
                continue
            for node in walk(fn['body']):
                lhs = node.get('leftHandSide')
                if node.get('nodeType') == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                    lhs = node['subExpression']
                if lhs:
                    fields = {projected[ref] for ref in references(lhs) if ref in projected}
                    if fields:
                        key = f'{contract}.{fn["name"]}'
                        writes.setdefault(key, []).append((fragment(lhs), node['operator']))
    expected = {
        f'{BOOK}.createBook': [('fundingTargets[bookId]', '=')],
        f'{BOOK}.createChildBook': [('fundingTargets[bookId]', '='), ('child.cashAttoEth', '='), ('child.units', '=')],
        f'{BOOK}.topUp': [('book.cashAttoEth', '+=')],
        f'{BOOK}.mint': [('book.cashAttoEth', '+='), ('book.units', '+=')],
        f'{BOOK}._releaseUnits': [('book.cashAttoEth', '-='), ('book.units', '-=')],
        f'{BOOK}._clearEmptyBook': [('feeRemainders[bookId]', '='), ('fundingTargets[bookId]', '=')],
        f'{PRICING}._chargeFees': [('book.units', '-='), ('feeRemainders[bookId]', '=')],
        f'{PRICING}._carryDust': [('feeRemainders[bookId]', '=')],
        f'{PRICING}._escrowFees': [('book.cashAttoEth', '-=')],
    }
    verify(writes == expected, f'Unexpected projected writers: {writes}')
    def ref(node):
        return ('ref', node['id'])

    def expect_return(fn, expected):
        returns = [node for node in walk(fn['body']) if node.get('nodeType') == 'Return']
        verify(len(returns) == 1 and expression(returns[0].get('expression')) == expected,
               f'{PRICING}.{fn["name"]}: unexpected return expression')

    def expect_local(statement, initializer, location, label):
        verify(statement['nodeType'] == 'VariableDeclarationStatement' and
               len(statement['declarations']) == 1 and
               statement['declarations'][0] is not None and
               statement['declarations'][0]['storageLocation'] == location and
               expression(statement.get('initialValue')) == initializer,
               f'{PRICING}.{label}: unexpected {location} binding')
        return ref(statement['declarations'][0])

    lookup = member(PRICING, '_book')
    lookup_id, = lookup['parameters']['parameters']
    expect_return(lookup, ('index', ref(member(STATE, 'books')), ref(lookup_id)))

    target_type = member(STATE, 'FundingTarget')
    target_fields = {field['name']: field['id'] for field in target_type['members']}
    book_fields = {field['name']: field['id'] for field in structure['members']}
    targets = ref(member(STATE, 'fundingTargets'))
    carry = ref(member(STATE, 'feeRemainders'))
    funded = member(PRICING, 'isCashFunded')
    funded_id, = map(ref, funded['parameters']['parameters'])
    expect_return(funded, (
        '>=',
        ('member', ('call', ref(lookup), funded_id), book_fields['cashAttoEth']),
        ('call', ref(member(PRICING, 'requiredCash')), funded_id),
    ))

    selector = member(PRICING, '_childTarget')
    selector_id, selector_book = map(ref, selector['parameters']['parameters'])
    zero = ('literal', 'number', '0')
    selector_units = ('member', selector_book, book_fields['units'])
    expect_return(selector, (
        'if',
        ('&&', ('!=', selector_units, zero), ('call', ref(funded), selector_id)),
        ('call', ref(target_type),
         ('*', ('member', selector_book, book_fields['cashAttoEth']), ref(member(PRICING, 'UNIT_SCALE'))),
         selector_units),
        ('index', targets, selector_id),
    ))

    for read in ('requiredCash', 'requiredForkCash'):
        fn = member(PRICING, read)
        book_id, = map(ref, fn['parameters']['parameters'])
        statements = fn['body']['statements']
        verify(len(statements) == 3, f'{PRICING}.{read}: unexpected body')
        book_decl, target_decl, result = statements
        book = expect_local(book_decl, ('call', ref(lookup), book_id), 'storage', read)
        if read == 'requiredCash':
            target = expect_local(target_decl, ('index', targets, book_id), 'storage', read)
            remainder = ('index', carry, book_id)
        else:
            target = expect_local(target_decl, ('call', ref(selector), book_id, book), 'memory', read)
            remainder = zero
        verify(result['nodeType'] == 'Return', f'{PRICING}.{read}: expected direct return')
        expect_return(fn, (
            'call', ('member', ref(contracts_by_name[MATH]), member(MATH, 'requiredCash')['id']),
            ('member', book, book_fields['units']),
            ('member', target, target_fields['numerator']),
            ('member', target, target_fields['denominator']),
            remainder,
        ))
    connects(BOOK, 'createChildBook', (PRICING, 'requiredForkCash'), (PRICING, '_childTarget'))
    connects(BOOK, 'mint', (BOOK, '_accrueFees'), (PRICING, '_quoteMint'), (PRICING, '_carryDust'))
    connects(PRICING, '_quoteMint', (PRICING, '_mintUnits'), (PRICING, 'isCashFunded'))
    connects(PRICING, '_mintUnits', (MATH, 'mintUnits'))
    connects(BOOK, 'redeem', (BOOK, '_accrueFees'), (BOOK, '_finalizeQuestion'),
             (BOOK, '_releaseUnits'))
    connects(BOOK, 'finalizeQuestion', (BOOK, '_accrueFees'), (BOOK, '_finalizeQuestion'))
    connects(BOOK, 'freezeMatured', (BOOK, '_freezeMatured'))
    connects(BOOK, 'sealForFork', (BOOK, '_freezeMatured'))
    connects(BOOK, '_freezeMatured', (BOOK, '_accrueFees'), (BOOK, '_reserveClaim'))
    connects(BOOK, '_finalizeQuestion', (BOOK, '_reserveClaim'))
    connects(BOOK, '_reserveClaim', (BOOK, '_releaseUnits'))
    connects(BOOK, 'checkpointFees', (BOOK, '_accrueFees'))
    connects(BOOK, 'setFeeAccrualEnabled', (BOOK, '_accrueFees'))
    connects(BOOK, '_liveQuestion', (BOOK, '_accrueFees'))
    connects(BOOK, 'replaceFeeStream', (BOOK, '_liveQuestion'))
    connects(BOOK, '_releaseUnits', (PRICING, '_carryDust'), (BOOK, '_clearEmptyBook'))
    connects(PRICING, '_chargeFees', (MATH, 'feeCash'), (PRICING, '_escrowFees'))
    connects(PRICING, '_carryDust', (PRICING, '_escrowFees'))
    connects(BOOK, 'scheduleFinality', (BOOK, '_liveQuestion'), (PRICING, '_chargeFees'),
             (PRICING, '_feeBudget'))
    connects(PRICING, '_feeBudget', (MATH, 'feeBudget'))
    connects(BOOK, '_accrueFees', (PRICING, '_chargeFees'))
    # These are the source edges used by the fee-slice induction in README.md.
    literal(member(PRICING, 'EXCHANGE_RATE_SCALE'), '1e18')
    literal(member(BOOK, 'FEE_END_LIMIT'), 'uint48(1) << 33')
    verify('minimumExchangeRate > 0 && minimumExchangeRate <= EXCHANGE_RATE_SCALE' in
           fragment(member(PRICING, '')['body']), 'Unexpected minimum exchange rate domain')
    connects(BOOK, '_replaceFeeStream', (BOOK, 'normalizeFeeStream'), (BOOK, '_changeFeeRate'),
             (PRICING, '_feeBudget'))
    connects(BOOK, '_accrueFees', (BOOK, '_feeIntegral'), (BOOK, '_feeTimestamp'))
    connects(BOOK, 'scaledQuestion', (BOOK, '_materializeFees'), (STATE, '_frozenBookId'))
    connects(BOOK, '_materializeFees', (BOOK, '_fundedSeconds'), (BOOK, '_feeTimestamp'))
    connects(BOOK, '_setFeeMode', (BOOK, '_fundedSeconds'), (BOOK, '_feeTimestamp'))
    connects(BOOK, 'setFeeClock', (BOOK, '_setFeeMode'), (BOOK, '_feeTimestamp'))
    connects(BOOK, 'createChildBook', (BOOK, '_setFeeMode'))
    connects(BOOK, 'setFeeAccrualEnabled', (BOOK, '_syncFeeMode'))
    connects(BOOK, '_syncFeeMode', (BOOK, '_setFeeMode'))
    connects(BOOK, 'redeem', (BOOK, '_changeFeeRate'), (BOOK, '_storeQuestion'),
             (MATH, 'unitsForRedeemedShares'))
    connects(BOOK, 'scheduleFinality', (BOOK, '_replaceFeeStream'), (BOOK, '_storeQuestion'))
    connects(BOOK, '_changeFeeRate', (BOOK, '_addFeeRate'))
    connects(BOOK, '_addFeeRate', (WRITER, 'addFeeRate'))
    connects(BOOK, '_storeQuestion', (WRITER, 'writeQuestion'))
    connects(BOOK, '_feeIntegral', ('SecurityPoolMaturityMap', 'prefix'),
             ('SecurityPoolMaturityMap', 'total'))
    connects(BOOK, '_freezeMatured', ('SecurityPoolMaturityMap', 'prefix'),
             ('SecurityPoolFrozenHistory', 'append'))
    connects(BOOK, 'topUp', (BOOK, '_syncFeeMode'))
    connects(SETTLEMENT, '_repair', (BOOK, 'topUp'), (PRICING, 'requiredCash'),
             (BOOK, 'totals'), ('Collateral', 'pull'))
    connects(SETTLEMENT, 'topUp', (SETTLEMENT, '_repair'))
    connects('InvariantMathHarness', 'requiredCash', (MATH, 'requiredCash'))

    for path, contract in ((ROOT + BOOK + '.sol', BOOK), (ROOT + SETTLEMENT + '.sol', SETTLEMENT),
                           (HARNESS, 'InvariantMathHarness')):
        verify(output['contracts'][path][contract]['evm']['bytecode']['object'],
               f'No native bytecode emitted for {contract}')

    def historical_function(path, contract, name):
        current = fragment(member(contract, name))
        old = ' '.join(at(HISTORICAL, 'solidity/' + path).decode().split())
        verify(current in old, f'{contract}.{name} differs from historical INV-04')

    historical_function(ROOT + MATH + '.sol', MATH, 'requiredCash')
    historical_function(HARNESS, 'InvariantMathHarness', 'requiredCash')
    oz_math = OZ + 'utils/math/Math.sol'
    verify(sources[oz_math]['content'].encode() == at(HISTORICAL, 'solidity/' + oz_math),
           'Historical OpenZeppelin Math semantics changed')

    historical = pin('formal/solidcore/inv04/Inv04RequiredCash.lean', HISTORICAL)
    arithmetic = historical.split('namespace Inv04Source\n', 1)[1].split(
        '/-- Exact fit condition', 1)[0]
    (work / 'Inv04Arithmetic.lean').write_text(
        'import Lean\n\nnamespace Inv04Source\n' + arithmetic + 'end Inv04Source\n')
    (work / 'Inv04Constants.lean').write_text(
        'namespace Inv04Constants\ndef limit : Nat := 2^128\nend Inv04Constants\n')
    (work / 'Inv66Source.lean').write_text(
        'namespace Inv66\ndef scale : Nat := 1000000000\nend Inv66\n')
    (work / 'Inv66.lean').write_text(pin('formal/solidcore/inv66/Inv66.lean'))
    print('Native solc checked pinned source, read operands, writer layout, projected writes and historical helper.')


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]))
