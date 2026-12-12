"""Replay the source-bound INV-16 zero arm with native Lean and solc."""

import json
from pathlib import Path
import re
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
BASELINE = '7c7d5dd739'
COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'


def bind_tail(solc, sources, helpers):
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': body} for name, body in sources.items()},
        'settings': {
            'evmVersion': 'osaka',
            'outputSelection': {COORDINATOR: {'SecurityPoolForkCoordinator': ['ir']}},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True,
    ))
    for error in output.get('errors', []):
        if error['severity'] == 'error':
            raise SystemExit(error['formattedMessage'])
    ir = output['contracts'][COORDINATOR]['SecurityPoolForkCoordinator']['ir']
    helpers['bind_ir'](ir)
    functions = helpers['ir_functions'](ir)
    prepare = helpers['unique'](functions, 'fun__prepare_')
    # Strip source comments so the guard/return/store checks bind actual IR operands.
    code = re.sub(r'//[^\n]*', '', prepare)
    word = r'\w+'
    pattern = (
        rf'let (?P<lookup>{word}) := fun_get_\d+\([^\n]+\).*?'
        rf'let (?P<zero>{word}) := 0x00\s+'
        rf'let (?P<guard>{word}) := eq\(cleanup_t_uint256\((?P=lookup)\), '
        rf'convert_t_rational_0_by_1_to_t_uint256\((?P=zero)\)\)\s+if (?P=guard) \{{.*?'
        rf'let (?P<one>{word}) := 0x01\s+'
        rf'let (?P<value>{word}) := checked_add_t_uint256\({word}, '
        rf'convert_t_rational_1_by_1_to_t_uint256\((?P=one)\)\)\s+'
        rf'let (?P<result>{word}) := (?P<setter>fun_set_\d+)\([^\n]+, (?P=value)\).*?'
        rf'(?P<root>var_root_\d+) := (?P=result)\s+let {word} := (?P=result)\s+\}}\s+'
        rf'let (?P<copy>{word}) := (?P=root)\s+let (?P<operand>{word}) := (?P=copy)\s+'
        rf'let (?P<branch>{word}) := var_branch_\d+_slot\s+'
        rf'let (?P<ptr>{word}) := (?P=branch)\s+let (?P<slot>{word}) := add\((?P=ptr), 5\)\s+'
        rf'update_storage_value_offset_23_t_uint64_to_t_uint64\((?P=slot), (?P=operand)\)'
    )
    match = re.search(pattern, code, re.S)
    if not match:
        raise SystemExit('Missing zero-guard/setter-return/packed-publication data flow')
    ordered = helpers['ordered']
    setter = functions[match['setter']]
    ordered(setter, 'read_from_storage_split_offset_0_t_uint64',
            'update_storage_value_offset_0_t_uint64_to_t_uint64',
            'update_storage_value_offset_0_t_uint64_to_t_uint64', ':= fun_set_')
    nested = re.search(r':= (fun_set_\d+)\(', setter)
    tree = functions[nested[1]]
    ordered(tree, 'for {', 'read_from_storage_split_offset_0_t_uint256',
            ':= fun__leaf_', 'read_from_storage_split_offset_0_t_uint256',
            ':= fun__join_', 'for {', ':= fun__join_')
    for prefix in ('fun__leaf_', 'fun__join_'):
        ordered(helpers['unique'](functions, prefix),
                'read_from_storage_split_offset_0_t_uint64', ':= increment_t_uint64',
                'update_storage_value_offset_0_t_uint64_to_t_uint64',
                'update_storage_value_offset_0_t_struct$_Node_')
    row = helpers['unique'](functions, 'copy_struct_to_storage_from_t_struct$_Node_')
    writes = []
    for field, offset, kind in ((0, 0, 'uint256'), (1, 0, 'uint256'), (2, 0, 'uint64'),
                                (2, 8, 'uint64'), (2, 16, 'uint16')):
        writes.extend((f'let memberSlot := add(slot, {field})',
                       f'update_storage_value_offset_{offset}_t_{kind}_to_t_{kind}(memberSlot,'))
    ordered(row, *writes)
    print('Bound zero guard, ordered setter path and returned-root packed store')


# Reuse the published dependency build and native/setup binding in its scratch area.
sys.dont_write_bytecode = True
root = HERE.parents[3]
package = HERE.relative_to(root).as_posix()
PR3.require_clean(root, BASELINE, ['formal/solidcore/inv11', 'formal/solidcore/inv16', 'solidity/contracts',
                                   f':(exclude){package}/**'])

native = runpy.run_path(str(HERE.parent / 'NativePrepare/replay.py'))
runner = native['main'].__globals__
runner['REPORTS'].pop('NativePrepareExamples')
original_compile = runner['compile_source']
original_bind = runner['bind_native']

EXPECTED = {
    'Inv16TailExecution': {
        'SetterSlots.separate': {'propext'},
        'ZeroExecution.reached': {'propext', 'Quot.sound'},
        'onZero': {'propext', 'Quot.sound'},
        'zeroTailCut': {'propext', 'Quot.sound'},
        'freshPublic': {'propext', 'Classical.choice', 'Quot.sound'},
    },
    'TailExecutionExamples': {},
}


def exact_audit(module, result):
    pattern = r"^'Inv16FreshRoot\.TailExecution\.(\S+)' (?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)$"
    actual = {}
    for name, body in re.findall(pattern, result, re.M):
        if name in actual:
            raise SystemExit(f'Duplicate axiom report for {name}')
        actual[name] = {part.strip() for part in body.split(',') if part.strip()}
    if actual != EXPECTED[module]:
        raise SystemExit(f'Incorrect exact axiom report for {module}: {actual}')


def compile_with_tail(lean, env, source, output):
    result = original_compile(lean, env, source, output)
    if source.stem == 'Inv16NativePrepare':
        for module in EXPECTED:
            tail = HERE / f'{module}.lean'
            if re.search(r'\b(sorry|admit|axiom|unsafe|native_decide)\b', tail.read_text()):
                raise SystemExit(f'Proof escape hatch in {tail}')
            exact_audit(module, original_compile(lean, env, tail, output))
    return result


def bind_at_revision(solc, sources, helpers, layout):
    original_bind(solc, sources, helpers, layout)
    setter = HERE.parent / 'SetterStorage/bind_setter.py'
    getter_path = str(HERE.parent / 'Getter')
    with TemporaryDirectory(prefix='inv16-tail-layout-') as tmp:
        subprocess.run([sys.executable, setter, solc, Path(tmp) / 'Inv16GetterLayout.lean'],
                       cwd=native['ROOT'], check=True,
                       env={**native['os'].environ, 'PYTHONPATH': getter_path})
    bind_tail(solc, sources, helpers)


if __name__ == '__main__':
    runner['compile_source'] = compile_with_tail
    runner['bind_native'] = bind_at_revision
    try:
        runner['main']()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
    print('INV-16 TailExecution replay passed')
