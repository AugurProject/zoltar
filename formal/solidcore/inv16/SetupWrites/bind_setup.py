"""Generate Lean offsets from the pinned _prepare compiler input."""

import json
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'PrepareHistory'))
from bind_cut import mapping_members

COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'
POOL = 'contracts/statoblast/SecurityPool.sol'


def ir_functions(ir):
    return dict(re.findall(r'^ {12}function ([^ (]+)\([^\n]*\{\n(.*?)^ {12}\}',
                           ir, re.MULTILINE | re.DOTALL))


def unique(functions, prefix):
    matches = [body for name, body in functions.items() if name.startswith(prefix)]
    if len(matches) != 1:
        sys.exit(f'Expected one IR function for {prefix}')
    return matches[0]


def ordered(body, *fragments):
    for fragment in fragments:
        offset = body.find(fragment)
        if offset < 0:
            sys.exit(f'Missing ordered IR fragment: {fragment}')
        body = body[offset + len(fragment):]


def bind_ir(ir):
    functions = ir_functions(ir)
    ordered(unique(functions, 'fun__prepare_'),
            '"if (branch.prepared) return child"',
            'update_storage_value_offset_0_t_struct$_UniverseClock_',
            ':= call(gas(),',
            'update_storage_value_offset_0_t_uint248_to_t_uint248(',
            'update_storage_value_offset_0_t_uint256_to_t_uint256(',
            'update_storage_value_offset_0_t_bool_to_t_bool(',
            '"branches[parent].fixedRoot"',
            'read_from_storage_split_offset_23_t_uint64(',
            '"fixedTree.get(root, questionId)"',
            '"fixedTree.set(root, questionId, outcome + 1)"',
            'update_storage_value_offset_23_t_uint64_to_t_uint64(')
    ordered(unique(functions, 'copy_struct_to_storage_from_t_struct$_UniverseClock_'),
            'update_storage_value_offset_0_t_uint48_to_t_uint48(',
            'update_storage_value_offset_6_t_uint48_to_t_uint48(',
            'update_storage_value_offset_12_t_bool_to_t_bool(',
            'update_storage_value_offset_13_t_bool_to_t_bool(')
    for byte, size, kind in ((0, 6, 'uint48'), (6, 6, 'uint48'), (12, 1, 'bool'),
                             (13, 1, 'bool'), (0, 31, 'uint248'), (0, 32, 'uint256'),
                             (0, 1, 'bool'), (23, 8, 'uint64')):
        helper = f'update_byte_slice_{size}_shift_{byte}'
        store = functions[f'update_storage_value_offset_{byte}_t_{kind}_to_t_{kind}']
        ordered(store, f'sstore(slot, {helper}(sload(slot),')
        mask = ((1 << (8 * size)) - 1) << (8 * byte)
        declared = re.search(r'let mask := (0x[0-9a-f]+|[0-9]+)\b', functions[helper])
        if declared is None or int(declared[1], 0) != mask:
            sys.exit(f'Unexpected mask for {helper}')
        ordered(functions[f'shift_left_{8 * byte}'], f'shl({8 * byte}, value)')
        ordered(functions[helper],
                f'toInsert := shift_left_{8 * byte}(toInsert)',
                'value := and(value, not(mask))',
                'result := or(value, and(toInsert, mask))')
    ordered(functions['read_from_storage_split_offset_23_t_uint64'],
            'extract_from_storage_value_offset_23_t_uint64(sload(slot))')
    ordered(functions['extract_from_storage_value_offset_23_t_uint64'],
            'cleanup_from_storage_t_uint64(shift_right_184_unsigned(slot_value))')
    ordered(functions['shift_right_184_unsigned'], 'shr(184, value)')
    ordered(functions['cleanup_from_storage_t_uint64'], 'and(value, 0xffffffffffffffff)')


def main():
    solc, profile, target = sys.argv[1:]
    sources = json.loads(Path(profile).read_text())
    for path in (COORDINATOR, POOL):
        if sources[path].encode() != Path('solidity', path).read_bytes():
            sys.exit(f'Compiler input differs from pinned source: {path}')
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in sources.items()},
        'settings': {
            'evmVersion': 'osaka',
            'outputSelection': {COORDINATOR: {'SecurityPoolForkCoordinator': ['storageLayout', 'ir']}},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True,
    ))
    for error in output.get('errors', []):
        if error['severity'] == 'error':
            sys.exit(error['formattedMessage'])
    bind_ir(output['contracts'][COORDINATOR]['SecurityPoolForkCoordinator']['ir'])
    lines = ['namespace Inv16FreshRoot.SetupWrites.Layout']
    for mapping, slot, fields in (
        ('clocks', 1, {
            'securityPoolTimeAnchor': ('clockTime', 0, 0, 't_uint48'),
            'wallAnchor': ('clockWall', 0, 6, 't_uint48'),
            'registered': ('clockRegistered', 0, 12, 't_bool'),
            'ready': ('clockReady', 0, 13, 't_bool'),
        }),
        ('branches', 3, {
            'parent': ('branchParent', 0, 0, 't_uint248'),
            'outcome': ('branchOutcome', 1, 0, 't_uint256'),
            'prepared': ('branchPrepared', 5, 0, 't_bool'),
            'started': ('branchStarted', 5, 1, 't_bool'),
            'ready': ('branchReady', 5, 2, 't_bool'),
            'repairAuction': ('branchAuction', 5, 3, 't_contract(SecurityPoolRepairAuction)'),
            'fixedRoot': ('branchRoot', 5, 23, 't_uint64'),
        }),
    ):
        members = mapping_members(output['contracts'], COORDINATOR, 'SecurityPoolForkCoordinator',
                                  mapping, str(slot))
        lines.append(f'def {mapping} : BitVec 256 := {slot}')
        for field, (name, word, byte, kind) in fields.items():
            actual_word, actual_byte, actual_kind = members[field]
            if ((int(actual_word), actual_byte) != (word, byte) or
                    (actual_kind.rstrip('0123456789') if kind.startswith('t_contract') else actual_kind) != kind):
                sys.exit(f'Unexpected layout for {mapping}.{field}: {members[field]}')
            lines += [f'def {name}Slot : BitVec 256 := {actual_word}',
                      f'def {name}Byte : Nat := {actual_byte}']
    lines.append('end Inv16FreshRoot.SetupWrites.Layout')
    Path(target).write_text('\n'.join(lines) + '\n')
    print('Bound _prepare clock and branch fields to solc storageLayout and IR')


if __name__ == '__main__':
    main()
