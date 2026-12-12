"""Lower the pinned coordinator IR between the settlement lookup and ledger lookup."""

import hashlib
import json
from pathlib import Path
import re
import runpy
import subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASE = '85cb643c6991d2bc6c78609464d4c0d0724868cf'
PATH = 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol'
NAME = 'SecurityPoolForkCoordinator'
IDENT = r'[\w$]+'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def body(ir, name):
    args, result, contents = re.findall(
        rf'^            function {re.escape(name)}\(([^)]*)\)(?: -> ({IDENT}))? \{{\n(.*?)^            \}}',
        ir, re.M | re.S,
    )[0]
    return args.split(','), result, contents


def clean(code):
    without_comments = re.sub(r'//[^\n]*', '', code)
    joined = re.sub(r':=\s*\n\s*', ':= ', without_comments)
    return [line.strip() for line in joined.splitlines() if line.strip()]


def split_args(args):
    depth, start = 0, 0
    for i, char in enumerate(args):
        if char == '(':
            depth += 1
        if char == ')':
            depth -= 1
        if char == ',' and depth == 0:
            yield args[start:i].strip()
            start = i + 1
    if args:
        yield args[start:].strip()


class Lower:
    """Inline straight-line Yul helpers while retaining the caller's SSA temporaries."""

    def __init__(self, ir):
        self.ir = ir

    def expr(self, expression, env, storage):
        if expression in env:
            return env[expression]
        if re.fullmatch(r'0x[0-9a-f]+|[0-9]+', expression):
            return str(int(expression, 0))
        name, raw = re.fullmatch(rf'({IDENT})\((.*)\)', expression).groups()
        operands = [self.expr(arg, env, storage) for arg in split_args(raw)]
        primitive = {'add': '+', 'sub': '-', 'and': '&&&', 'or': '|||',
                     'shl': '<<<', 'shr': '>>>'}
        if name in ('shl', 'shr'):
            operands.reverse()
        if name in primitive:
            x, y = operands
            return f'({x} {primitive[name]} {y})'
        if name == 'not':
            return f'(~~~({operands[0]} : Word))'
        if name == 'sload':
            return f'({storage} {operands[0]})'
        if name in ('iszero', 'eq'):
            x, *rest = operands
            y = rest[0] if rest else '0'
            return f'(if {x} = {y} then (1 : Word) else 0)'
        args, result, contents = body(self.ir, name)
        require(bool(result), f'Expected pure helper {name}')
        local = dict(zip(map(str.strip, args), operands, strict=True))
        for line in clean(contents):
            variable, rhs = self.assignment(line)
            local[variable] = self.expr(rhs, local, storage)
        return local[result]

    @staticmethod
    def assignment(line):
        return re.fullmatch(rf'(?:let )?({IDENT}) := (.*)', line).groups()

    def statements(self, lines, env, output, storage, indent):
        for line in lines:
            if line.startswith('sstore('):
                address, value = split_args(line[7:-1])
                output.append(f'{indent}let next := store {storage} '
                              f'{self.expr(address, env, storage)} {self.expr(value, env, storage)}')
                storage = 'next'
                continue
            if line.startswith('update_storage_value_'):
                name, args = line.split('(', 1)
                params, result, contents = body(self.ir, name)
                require(not result, 'Unexpected storage helper return')
                local = dict(zip(map(str.strip, params),
                                 [self.expr(x, env, storage) for x in split_args(args[:-1])], strict=True))
                storage, indent = self.statements(clean(contents), local, output, storage, indent)
                continue
            variable, rhs = self.assignment(line)
            if rhs.startswith('checked_sub_t_uint256('):
                params, result, contents = body(self.ir, 'checked_sub_t_uint256')
                x, y = [self.expr(arg, env, storage) for arg in split_args(rhs[rhs.index('(')+1:-1])]
                require(list(map(str.strip, params)) == ['x', 'y'] and result == 'diff' and clean(contents) == [
                    'x := cleanup_t_uint256(x)', 'y := cleanup_t_uint256(y)',
                    'diff := sub(x, y)', 'if gt(diff, x) { panic_error_0x11() }',
                ], 'Unexpected checked subtraction helper')
                output.append(f'{indent}let {variable} : Word := ({x} - {y})')
                output.append(f'{indent}if {x} < {variable} then .panic else')
                indent += '  '
            else:
                output.append(f'{indent}let {variable} : Word := {self.expr(rhs, env, storage)}')
            env[variable] = variable
        return storage, indent


def lower(work, solc):
    choices = runpy.run_path(str(REPO / 'formal/solidcore/inv12/Choices/check.py'))
    sources = choices['solidity_inputs']()
    for path in sources:
        frozen = subprocess.check_output(['git', 'show', f'{BASE}:{path}'], cwd=REPO)
        require(frozen == (REPO / path).read_bytes(), f'Source differs from {BASE}: {path}')
    request = {'language': 'Solidity', 'sources': sources, 'settings': {
        'viaIR': True, 'remappings': [f'@openzeppelin/={choices["OZ"]}'],
        'outputSelection': {PATH: {NAME: ['ir', 'storageLayout']}},
    }}
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(request), text=True))
    require(not any(e['severity'] == 'error' for e in output.get('errors', [])), output.get('errors'))
    contract = output['contracts'][PATH][NAME]
    ir = contract['ir']
    # Also pins the helpers at the two external boundaries, including ABI cleanup,
    # scratch memory, selector, target, value, input size and empty return decoding.
    digest = hashlib.sha256(ir.encode()).hexdigest()
    require(digest == '47cc65174ffc890d634b7a4604d641a1a74fa6f6043f9c952adc031f158fc326', f'Unexpected coordinator IR: {digest}')
    layout = contract['storageLayout']
    fork, = (field for field in layout['storage'] if field['label'] == 'forks')
    types = layout['types']
    require((fork['slot'], fork['offset'], types[types[fork['type']]['key']]['label']) ==
            ('2', 0, 'uint248'), 'Unexpected forks mapping')
    fields = {m['label']: (int(m['slot']), m['offset'], types[m['type']]['label'])
              for m in types[types[fork['type']]['value']]['members']}
    wanted = {'frozen': (7, 0, 'bool'), 'recoveryFunded': (7, 1, 'bool'),
              'migrationPrepared': (7, 2, 'bool'), 'cash': (2, 0, 'uint256'),
              'assignedCash': (4, 0, 'uint256'), 'neutralCash': (5, 0, 'uint256')}
    require(all(fields[k] == v for k, v in wanted.items()), 'Unexpected fork leaf layout')

    _, _, code = body(ir, 'fun__recoveryQuestion_26642')
    lines = clean(code)
    start = lines.index('let var_settlement_26569_address := expr_26572_address') + 1
    mapping = next(line for line in lines if line.startswith('let _843 := mapping_index_access'))
    map_helper = mapping.split(' := ')[1].split('(')[0]
    _, _, map_code = body(ir, map_helper)
    require(clean(map_code) == ['mstore(0, convert_t_uint248_to_t_uint248(key))',
                               'mstore(0x20, slot)', 'dataSlot := keccak256(0, 0x40)'],
            'Unexpected physical map address')
    compiler = Lower(ir)
    key = compiler.expr('convert_t_uint248_to_t_uint248(source)', {'source': 'source'}, 'storage')
    _, _, key_encoder = body(ir, 'abi_encode_t_uint248_to_t_uint248_fromStack')
    _, _, cash_encoder = body(ir, 'abi_encode_t_uint256_to_t_uint256_fromStack')
    key_payload, = clean(key_encoder)
    cash_payload, = clean(cash_encoder)
    key_pos, key_expr = split_args(key_payload.removeprefix('mstore(')[:-1])
    cash_pos, cash_expr = split_args(cash_payload.removeprefix('mstore(')[:-1])
    require(key_pos == cash_pos == 'pos', 'Unexpected ABI word write')
    abi_key = compiler.expr(key_expr, {'value': 'source'}, 'storage')
    out = ['import RecoveryMachine', '', 'namespace Inv12.RecoveryExecution', '',
           'def sourceKey (source : Word) : Word :=', f'  {key}', '',
           'def abiSource (source : Word) : Word :=', f'  {abi_key}', '',
           'def forkSlot (source : Word) : Word :=',
           f'  hashWords (sourceKey source) {int(lines[2].split()[-1], 0)}', '',
           'def executeAt (storage : Storage) (row source settlement : Word) : Result :=']
    env = {'var_fork_26562_slot': 'row', 'var_source_26552': 'source',
           'var_settlement_26569_address': 'settlement'}
    outer = lines.index('if expr_26576 {')
    compiler.statements(lines[start:outer], env, out, 'storage', '  ')
    out.extend(['  if expr_26576 = 0 then .next storage none else'])
    inner = lines.index('if expr_26596 {')
    storage, indent = compiler.statements(lines[outer+1:inner], env, out, 'storage', '    ')
    out.append(f'{indent}if expr_26596 = 0 then .next {storage} none else')
    end = next(i for i, line in enumerate(lines) if line.startswith('if iszero(extcodesize'))
    compiler.statements(lines[inner+1:end], env, out, storage, indent + '  ')
    abi = next(line for line in lines[end:] if 'abi_encode_tuple_t_uint248_t_uint256__' in line)
    head, source, amount = split_args(abi.split('fromStack(', 1)[1][:-1])
    require(head == 'add(_871, 4)' and
            'let _873 := call(gas(), expr_26599_address,  0,  _871, sub(_872, _871), _871, 0)' in lines,
            'Unexpected withdrawal ABI call')
    cash_word = compiler.expr(cash_expr, {'value': env[amount]}, storage)
    out.extend([f'{indent}  .next {storage} (some ⟨expr_26599_address, 0, expr_26599_functionSelector, '
                f'abiSource {source}, {cash_word}⟩)', '', 'end Inv12.RecoveryExecution'])
    (work / 'RecoveryLowered.lean').write_text(re.sub(r'\bexpr_', '_expr_', '\n'.join(out)) + '\n')
