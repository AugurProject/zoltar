"""Exact native IR bindings for the reviewed source-level execution cuts."""

from hashlib import sha256
import re

from fixture import compile_solidity, COORDINATOR

ZOLTAR = 'contracts/Zoltar.sol'
CUTS = {
    COORDINATOR: (
        'external_fun_prepareBranch_', 'fun_prepareBranch_', 'fun_prepareBranch_inner',
        'prepareBranch_modifier', 'fun__prepare_', 'external_fun_inheritedFixedOutcome_',
        'fun_inheritedFixedOutcome_', 'question_get', 'tree_get',
        'read_from_storage_split_offset_0_t_bool', 'read_from_storage_split_offset_23_t_uint64',
        'update_storage_value_offset_23_t_uint64_to_t_uint64', 'update_byte_slice_8_shift_23',
    ),
    ZOLTAR: ('external_fun_getChildUniverseId_', 'fun_getChildUniverseId_', 'fun_child_'),
}


def ir_digests(solc, sources, helpers):
    contracts = compile_solidity(solc, sources, {
        'evmVersion': 'osaka',
        'outputSelection': {
            COORDINATOR: {'SecurityPoolForkCoordinator': ['ir']},
            ZOLTAR: {'Zoltar': ['ir']},
        },
    })
    for path, prefixes in CUTS.items():
        name = path.rsplit('/', 1)[1].removesuffix('.sol')
        functions = helpers['ir_functions'](contracts[path][name]['ir'])
        # The helper returns bodies. Select numbered functions and resolve
        # their actual callees from the generated forwarding instructions.
        def binding(prefix, *, inner=False):
            matches = [(key, body) for key, body in functions.items() if key.startswith(prefix)
                       and key.endswith('_inner') == inner]
            if len(matches) != 1:
                raise SystemExit(f'Expected one binding for {prefix}: {[key for key, _ in matches]}')
            return matches[0][1]

        def callee(body, pattern):
            matches = set(re.findall(pattern, body))
            if len(matches) != 1:
                raise SystemExit(f'Expected a unique call for {pattern}: {sorted(matches)}')
            return functions[matches.pop()]

        def code(body):
            # Remove source annotations and normalize whitespace while retaining
            # every instruction and operand, including all skipped-arm suffixes.
            return ' '.join(re.sub(r'//[^\n]*', '', body).split())

        for prefix in prefixes:
            if prefix == 'fun_prepareBranch_inner':
                body = binding('fun_prepareBranch_', inner=True)
            elif prefix == 'prepareBranch_modifier':
                body = callee(code(binding('fun_prepareBranch_')), r'\b(modifier_nonReentrant_\d+)\(')
            elif prefix in ('question_get', 'tree_get'):
                body = callee(code(binding('fun__prepare_')), r'\b(fun_get_\d+)\(')
                if prefix == 'tree_get':
                    body = callee(code(body), r'\b(fun_get_\d+)\(')
            else:
                body = binding(prefix)
            yield prefix, sha256(code(body).encode()).hexdigest()
