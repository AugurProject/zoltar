"""Bind the source fragment, storage layout and CREATE2 code to native solc."""
import hashlib
import json
import re
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'Current'))
from bind import ROOT, TOKEN, ZOLTAR, named, require

IDS = 'solidity/contracts/UniverseIds.sol'
PROFILE = {
    'viaIR': True,
    'evmVersion': 'osaka',
    'optimizer': {'enabled': True, 'runs': 0},
    'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
}



def lower_expression(expr, bindings):
    """Lower the word/ABI expressions in the pinned factory fragment."""
    node = expr['nodeType']
    if node == 'Identifier':
        return bindings[expr['referencedDeclaration']]
    if node == 'Literal' and expr['kind'] == 'number':
        return str(int(expr['value'], 0))
    if node == 'BinaryOperation' and expr['operator'] == '+':
        left, right = (lower_expression(expr[field], bindings)
                       for field in ('leftExpression', 'rightExpression'))
        return f'({left} + {right})'
    if node == 'MemberAccess':
        return bindings[expr['referencedDeclaration']]
    if node == 'FunctionCall':
        callee = expr['expression']
        args = [lower_expression(arg, bindings) for arg in expr['arguments']]
        if expr['kind'] == 'typeConversion':
            arg, = args
            ty = callee['typeName']['name']
            if ty in ('uint256', 'bytes32'):
                return arg
            width = {'uint248': 248, 'address': 160}[ty]
            return f'({arg} % 2^{width})'
        if callee.get('name') == 'keccak256':
            arg, = args
            return f'(keccakWord {arg})'
        if callee.get('memberName') == 'encode' and callee['expression'].get('name') == 'abi':
            return '(' + ' ++ '.join(f'storageWordBytes {arg}' for arg in args) + ')'
    raise ValueError(f'Unsupported factory operand at {expr["src"]}')


def operands(trees, count):
    child, wrapper, deploy, _ = trees
    def parameters(fn):
        return [p['id'] for p in fn['parameters']['parameters']]

    bindings = dict(zip(parameters(child), ('parent', 'outcome'), strict=True))
    key = lower_expression(child['body']['statements'][0]['expression'], bindings)

    def forwarded(call, declaration, operands):
        require(call['expression']['referencedDeclaration'] == declaration and
                [arg['referencedDeclaration'] for arg in call['arguments']] == operands,
                'Child key forwarding drift')

    forwarded(wrapper['body']['statements'][0]['expression'], child['id'], parameters(wrapper))
    statements = deploy['body']['statements']
    forwarded(statements[3]['initialValue'], wrapper['id'], parameters(deploy))
    parent, outcome = parameters(deploy)

    def local(index):
        declaration, = statements[index]['declarations']
        return declaration['id']

    creation = statements[5]['initialValue']
    ctor_arg, = creation['arguments']
    salt, = creation['expression']['options']
    self_id = ctor_arg['arguments'][0]['referencedDeclaration']
    owner = lower_expression(ctor_arg, {self_id: 'owner'})
    salt = lower_expression(salt, {local(3): 'child'})
    init = statements[8]['expression']
    locals_ = {local(3): 'child', local(5): 'receiver', local(6): 'cap', local(7): 'number'}
    receiver = lower_expression(init['expression']['expression'], locals_)
    args = ', '.join(f'.word {lower_expression(arg, locals_)}' for arg in init['arguments'])
    number = lower_expression(statements[7]['initialValue'], {int(count['astId']): '(s.loadSlot countSlot)'})
    row = statements[10]['expression']['rightHandSide']
    fields = dict(zip(row['names'], row['arguments'], strict=True))
    row_bindings = {**locals_, parent: 'parent', outcome: 'outcome',
                    fields['forkQuestionId']['referencedDeclaration']: 'question'}
    row_values = ', '.join(lower_expression(fields[field], row_bindings) for field in
                           ('forkTime', 'forkQuestionId', 'forkingOutcomeIndex', 'reputationToken', 'parentUniverseId'))
    return (
        f'def key (parent outcome : Nat) : Nat := {key}\n'
        f'def constructorOwner (owner : Nat) : Nat := {owner}\n'
        f'def constructorSalt (child : Nat) : Nat := {salt}\n'
        f'def repNumber (s : State) : Nat := {number}\n'
        f'def initializerOperands (receiver child cap number : Nat) : Nat × List Value := ({receiver}, [{args}])\n'
        f'def rowValues (parent outcome question receiver : Nat) : Nat × Nat × Nat × Nat × Nat := ({row_values})\n'
    )


def lower(solc, output):
    sources = {}
    pins = HERE.parent / 'Current/sources.sha256'
    for digest, path in (line.split() for line in pins.read_text().splitlines()):
        data = (ROOT / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'Source drift: {path}')
        sources[path] = {'content': data.decode()}
    compiled = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity', 'sources': sources,
        'settings': {**PROFILE, 'outputSelection': {
            '*': {'': ['ast']}, ZOLTAR: {'Zoltar': ['storageLayout', 'irOptimized']},
            TOKEN: {'ReputationToken': ['evm.bytecode.object']},
        }},
    }), text=True))
    for diagnostic in compiled.get('errors', []):
        require(diagnostic['severity'] != 'error', diagnostic['formattedMessage'])
    require(set(compiled['sources']) == set(sources), 'Source closure drift')

    def body(path, contract, function):
        unit = compiled['sources'][path]['ast']['nodes']
        return named(named(unit, contract, 'ContractDefinition')['nodes'], function, 'FunctionDefinition')

    # These typed trees include declaration references, operand types, all
    # statement order, and the complete split loop. Interpreter boundary and
    # projection for these particular trees are specified in README.md.
    trees = [
        body(IDS, 'UniverseIds', 'child'),
        *(body(ZOLTAR, 'Zoltar', entry) for entry in
          ('getChildUniverseId', 'deployChild', 'splitMigrationRep')),
    ]
    outputs = compiled['contracts']
    factory_ir = outputs[ZOLTAR]['Zoltar']['irOptimized']
    code = ' '.join(re.sub(r'/\*.*?\*/|///[^\n]*', '', factory_ir, flags=re.S).split())
    guard = ('let oldLen := sload(dataSlot_2) if iszero(lt(oldLen, shl(64, 1))) { '
             'mstore(_1, shl(224, 0x4e487b71)) mstore(4, 0x41) revert(_1, 36) } '
             'sstore(dataSlot_2, add(oldLen, 1)) '
             'let slot, offset := storage_array_index_access_uint256_dyn__ptr(dataSlot_2, oldLen)')
    require(code.replace('( ', '(').count(guard) == 1, 'Factory outcome append length guard or index changed')
    layout = outputs[ZOLTAR]['Zoltar']['storageLayout']
    fields = {field['label']: field for field in layout['storage']}
    count = fields['childReputationTokenCount']
    outcomes = fields['deployedChildOutcomeIndexes']
    types = layout['types']
    array = types[types[outcomes['type']]['value']]
    require(count['offset'] == outcomes['offset'] == 0 and
            types[count['type']]['label'] == 'uint256' and
            types[types[outcomes['type']]['key']]['label'] == 'uint248' and
            array['encoding'] == 'dynamic_array' and types[array['base']]['label'] == 'uint256',
            'Factory side-write layout drift')
    bytecode = bytes.fromhex(outputs[TOKEN]['ReputationToken']['evm']['bytecode']['object'])
    actual = [
        hashlib.sha256(json.dumps(trees, sort_keys=True, separators=(',', ':')).encode()).hexdigest(),
        hashlib.sha256(bytecode).hexdigest(),
    ]
    require(actual == (HERE / 'compiler.sha256').read_text().split(), f'Factory compiler drift: {actual}')
    output.write_text(
        'import Install\nopen SolidCore.Solidity SolidCore.Solidity.Source\nnamespace Inv39.FactoryExecution\n'
        f'def countSlot : Nat := {int(count["slot"])}\n'
        f'def outcomesSlot : Nat := {int(outcomes["slot"])}\n'
        f'def repCreationHex : String := "{bytecode.hex()}"\n'
        + operands(trees, count) +
        'end Inv39.FactoryExecution\n')
    print('Bound factory typed AST slice, storage layout, and native REP creation bytecode')


if __name__ == '__main__':
    lower(sys.argv[1], Path(sys.argv[2]))
