"""Rebuild the focused native prepare certificate at the published source revision."""

import argparse
import json
import os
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
INV16 = HERE.parent
FORMAL = INV16.parent
ROOT = FORMAL.parents[1]
BASELINE = 'f1d6ec0a03ba8064eb0f97b163c0c4b08978e72e'
ZOLTAR = 'contracts/Zoltar.sol'
POOL = 'contracts/statoblast/SecurityPool.sol'
QUESTION = 'contracts/ZoltarQuestionData.sol'
REPORTS = {
    'Inv16NativePrepare': {
        'canonicalKey', 'exactRequest', 'installedRow', 'resolve', 'setupNativeReads',
        'certifiedFields', 'committedPreparation', 'siblingReadback', 'shortcut',
    },
    'NativePrepareExamples': {'real_siblings_admissible', 'creates_and_reuses'},
}


def capture(args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, **kwargs)


def pin(paths):
    for path in paths:
        relative = path.relative_to(ROOT).as_posix()
        if not PR3.matches(relative, capture(['git', 'show', f'{BASELINE}:{relative}']), path.read_bytes()):
            raise SystemExit(f'Source differs from {BASELINE}: {relative}')


def published_files(roots):
    paths = [path.relative_to(ROOT).as_posix() for path in roots]
    return [ROOT / path for path in capture(
        ['git', 'ls-tree', '-r', '-z', '--name-only', BASELINE, '--', *paths],
        text=True,
    ).split('\0') if path]


def bind_native(solc, profile, ir, layout):
    names = {ZOLTAR: 'Zoltar', POOL: 'SecurityPool'}
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': source} for path, source in profile.items()},
        'settings': {
            'evmVersion': 'osaka',
            'outputSelection': {path: {name: ['storageLayout', 'ir']} for path, name in names.items()},
        },
    }
    output = json.loads(capture([solc, '--standard-json'], input=json.dumps(request), text=True))
    for diagnostic in output.get('errors', []):
        if diagnostic['severity'] == 'error':
            raise SystemExit(diagnostic['formattedMessage'])
    contracts = output['contracts']
    native = layout(contracts, ZOLTAR, 'Zoltar', 'universes', '0')
    token = native.pop('reputationToken')
    if native != {
        'forkTime': ('0', 0, 't_uint256'),
        'forkQuestionId': ('1', 0, 't_uint256'),
        'forkingOutcomeIndex': ('2', 0, 't_uint256'),
        'parentUniverseId': ('4', 0, 't_uint248'),
    } or token[:2] != ('3', 0) or not token[2].startswith('t_contract(ReputationToken)'):
        raise SystemExit('Unexpected native universe layout')

    ordered, unique = ir['ordered'], ir['unique']
    z = ir['ir_functions'](contracts[ZOLTAR]['Zoltar']['ir'])
    p = ir['ir_functions'](contracts[POOL]['SecurityPool']['ir'])
    ordered(unique(z, 'fun_getChildUniverseId_'), ':= fun_child_')
    ordered(unique(z, 'fun_child_'), ':= abi_encode_tuple_t_uint248_t_uint256__',
            ':= keccak256(', ':= convert_t_uint256_to_t_uint248(')
    ordered(unique(z, 'fun_getRepToken_'), ':= mapping_index_access_', 'add(', ', 3)',
            ':= read_from_storage_split_offset_0_t_contract')
    ordered(unique(z, 'fun_deployChild_'), '"universe.forkTime != 0"',
            '"zoltarQuestionData.isMalformedAnswerOption(universe.forkQuestionId, outcomeIndex)"',
            ':= fun_getChildUniverseId_', 'Child universe already deployed for this outcome',
            ':= create2(', ':= call(gas(),', 'if iszero(',
            'Universe({forkTime: 0, forkQuestionId: universe.forkQuestionId, '
            'forkingOutcomeIndex: outcomeIndex, reputationToken: childReputationToken, '
            'parentUniverseId: universeId})',
            'update_storage_value_offset_0_t_struct$_Universe_', 'array_push_from_',
            'DeployChild(msg.sender, universeId, outcomeIndex, childUniverseId, childReputationToken,',
            '0x97bdbe20b4f8cb7a10b3a49e6894fc97eb428a54807f00c3a178f31f9066b10f',
            'abi_encode_tuple_t_address_t_contract$_ReputationToken_', 'log4(')
    copy = unique(z, 'copy_struct_to_storage_from_t_struct$_Universe_')
    expected = []
    for offset, kind in enumerate(('uint256', 'uint256', 'uint256', 'contract$_ReputationToken_', 'uint248')):
        expected.extend((f'let memberSlot := add(slot, {offset})',
                         f'let memberSrcPtr := add(value, {32 * offset})',
                         f'update_storage_value_offset_0_t_{kind}'))
    ordered(copy, *expected)
    ordered(z['update_storage_value_offset_0_t_uint256_to_t_uint256'], 'sstore(slot,')
    for size, kind in ((20, 'contract$_ReputationToken_'), (31, 'uint248')):
        helper = f'update_byte_slice_{size}_shift_0'
        names = [name for name in z if name.startswith(f'update_storage_value_offset_0_t_{kind}')]
        if len(names) != 1:
            raise SystemExit(f'Expected one native writer for {kind}')
        ordered(z[names[0]], f'sstore(slot, {helper}(sload(slot),')
        ordered(z[helper], f'let mask := 0x{"ff" * size}',
                'value := and(value, not(mask))', 'result := or(value, and(toInsert, mask))')
    inner = [body for name, body in p.items()
             if name.startswith('fun_prepareForkChild_') and name.endswith('_inner')]
    if len(inner) != 1:
        raise SystemExit('Missing native pool preparation body')
    ordered(inner[0], '"zoltar.getChildUniverseId(parent, outcome)"', ':= staticcall(',
            'Child already prepared', '"zoltar.getRepToken(child)"', ':= staticcall(',
            '"if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome)"',
            ':= call(gas(),', '"_createCapital(child)"', '"_createCapital(child).beginForkImport()"',
            ':= call(gas(),')
    if 'if (labelCount != 0) return answer > labelCount;' not in profile[QUESTION]:
        raise SystemExit('Missing categorical outcome admissibility rule')
    print('Bound native child key, token arm, row writes, receipt and categorical guard to published sources')


def compile_source(lean, env, source, output):
    result = capture([lean, '--root=' + str(source.parent), '-DwarningAsError=true',
                      '-o', str(output / (source.stem + '.olean')), str(source)],
                     env=env, text=True, stderr=subprocess.STDOUT)
    print(result, end='')
    return result


def audit(module, result):
    namespace = 'Inv16FreshRoot.NativePrepare' + ('.Examples' if module.endswith('Examples') else '')
    reported = set()
    for name, axioms in re.findall(
        rf"^'{re.escape(namespace)}\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
        result, re.M,
    ):
        reported.add(name)
        unexpected = {name.strip() for name in axioms.split(',') if name.strip()} - {
            'propext', 'Classical.choice', 'Quot.sound',
        }
        if unexpected:
            raise SystemExit(f'{name} has unexpected axioms: {sorted(unexpected)}')
    if reported != REPORTS[module]:
        raise SystemExit(f'Incorrect axiom report for {module}: {reported}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True, type=Path)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--solidcore', required=True, type=Path)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    if 'version 4.36.0,' not in capture([lean, '--version'], text=True):
        raise SystemExit('Expected Lean 4.36.0')
    if 'Version: 0.8.35+' not in capture([solc, '--version'], text=True):
        raise SystemExit('Expected native solc 0.8.35')
    os.environ['PYTHONDONTWRITEBYTECODE'] = '1'
    sys.dont_write_bytecode = True
    helper = FORMAL / 'inv11/JournalKeys/replay.py'
    pin([helper])
    journal = runpy.run_path(str(helper))
    roots = [FORMAL / path for path in journal['IMPORT_ROOTS']]
    roots += [FORMAL / 'inv11/JournalKeys']
    roots += [path for path in INV16.iterdir() if path.is_dir() and path != HERE]
    pin(published_files(roots))
    journal['bind_installation_and_readback']()

    with TemporaryDirectory(prefix='inv16-native-prepare-') as tmp:
        build = Path(tmp)
        inv11 = build / 'inv11'
        inv11.mkdir()
        env = journal['build_imports'](solc, lean, solidcore, inv11)
        for module in ('JournalKeys', 'Installation'):
            source = FORMAL / 'inv11/JournalKeys' / f'{module}.lean'
            result = compile_source(lean, env, source, inv11)
            journal['audit'](module, result)

        catalogue = build / 'catalogue'
        env.update(LEAN=str(lean), SOLC=str(solc), INV16_CATALOGUE_OUTPUT=str(catalogue),
                   INV16_SHARED_IMPORTS=env['LEAN_PATH'])
        subprocess.run(['sh', INV16 / 'Catalogue/check.sh'], cwd=ROOT, env=env, check=True)
        profile = catalogue / 'profile.json'
        sources = json.loads(profile.read_text())
        pin([ROOT / 'solidity' / name for name in sources if name.startswith('contracts/')])
        layout = runpy.run_path(str(INV16 / 'PrepareHistory/bind_cut.py'))
        setup = runpy.run_path(str(INV16 / 'SetupWrites/bind_setup.py'))
        bind_native(solc, sources, setup, layout['mapping_members'])
        subprocess.run([sys.executable, INV16 / 'SetupWrites/bind_setup.py', solc, profile,
                        build / 'Inv16SetupLayout.lean'], cwd=ROOT, env=env, check=True)
        env['LEAN_PATH'] = os.pathsep.join((str(build), str(catalogue), env['LEAN_PATH']))
        for source in (
            INV16 / 'SetterStorage/Inv16SetterStorage.lean',
            INV16 / 'SetterTrace/Inv16SetterTrace.lean',
            INV16 / 'FirstFixExecution/Inv16FirstFixExecution.lean',
            INV16 / 'PrepareHistory/Inv16PrepareHistory.lean',
            build / 'Inv16SetupLayout.lean',
            INV16 / 'SetupWrites/Inv16SetupWrites.lean',
        ):
            compile_source(lean, env, source, build)
        for module in REPORTS:
            source = HERE / f'{module}.lean'
            if re.search(r'\b(sorry|admit|axiom|unsafe|native_decide)\b', source.read_text()):
                raise SystemExit(f'Proof escape hatch in {source}')
            audit(module, compile_source(lean, env, source, build))
    print('INV-16 NativePrepare replay passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
