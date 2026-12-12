"""Compile the bound Solidity source and replay the INV-18 Lean dependency closure."""

import hashlib
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
INV51 = HERE.parent / 'inv51'
INV54 = HERE.parent / 'inv54'

# Transitive imports of the clearing and refund proofs, in dependency order.
PREREQUISITES = (
    (INV51, (
        'Inv51Height', 'Inv51Rotations', 'Inv51Order', 'Inv51Insert',
        'Inv51Traversal', 'Inv51Stored', 'Inv51History',
        'Storage/Inv51Layout', 'Storage/Inv51Packed', 'Storage/Inv51Refresh',
    )),
    (INV54, ('Inv54Book', 'Inv54Catalogue', 'BidPrefix/Inv54BidPrefix',
             'Lifecycle/Inv54Lifecycle', 'Composition/Inv54Composition')),
)
MODULES = (
    'Prefix/FixedPrefix', 'Prefix/LeftPrune', 'Prefix/MiddleBranch',
    'Prefix/FundedRightStep', 'Prefix/GreatestPrefix', 'Prefix/FundedFloorOrder',
    'Book/RankedBook', 'LotAt/LotAt', 'OrdinalPrices/OrdinalPrices',
    'Book/StorageRows/StorageRows', 'Clearing/Clearing',
    'Clearing/RepresentedClearing', 'PublicView/PublicView', 'Refund/RefundRead', 'Eligible/Eligible',
)
STANDARD_AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
AUDIT = re.compile(
    r"^'([^']+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
    re.MULTILINE,
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_source(solc):
    storage = runpy.run_path(str(INV51 / 'Storage/check.py'))
    pins = {}
    for line in (HERE / 'sources.sha256').read_text().splitlines():
        digest, path = line.split()
        contents = (REPO / path).read_bytes()
        require(hashlib.sha256(contents).hexdigest() == digest, f'Source pin mismatch: {path}')
        pins[path] = contents.decode()

    # Check that every source supplied to the compiler belongs to the pinned closure.
    remaining = [storage['ENTRY']]
    closure = set()
    while remaining:
        path = remaining.pop()
        if path not in closure:
            require(path in pins, f'Unpinned Solidity dependency: {path}')
            closure.add(path)
            remaining.extend(
                (REPO / Path(path).parent / dependency).resolve().relative_to(REPO).as_posix()
                for dependency in storage['IMPORT'].findall(pins[path])
            )
    require(closure == {path for path in pins if path.endswith('.sol')},
            'Solidity pins differ from the engine import closure')

    _, ast, layout = storage['compile_current'](solc)
    storage['check_layout'](layout)
    owner, = (node for node in ast['nodes'] if node['nodeType'] == 'ContractDefinition'
              and node['name'] == storage['CONTRACT'])
    functions = {node['name']: node for node in owner['nodes']
                 if node['nodeType'] == 'FunctionDefinition'}
    for name, visibility, arguments, result in (
        ('initialized', 'public', (), 'bool'),
        ('previewFinalization', 'public', ('uint256', 'uint256'),
         f"struct {storage['CONTRACT']}.Clearing"),
        ('_fundedLots', 'private', ('uint256', 'uint256'), 'uint256'),
        ('_lotAt', 'private', ('uint256',), 'uint256'),
        ('_before', 'private', ('uint256', 'uint256'), 'bool'),
    ):
        function = functions[name]
        inputs = tuple(p['typeDescriptions']['typeString']
                       for p in function['parameters']['parameters'])
        outputs = tuple(p['typeDescriptions']['typeString']
                        for p in function['returnParameters']['parameters'])
        require(function['body'] and function['visibility'] == visibility
                and function['stateMutability'] == 'view'
                and inputs == arguments and outputs == (result,),
                f'Unexpected typed declaration: {name}')

    preview = functions['previewFinalization']['body']
    calls = {
        node['expression'].get('referencedDeclaration')
        for node in ast_nodes(preview)
        if node.get('nodeType') == 'FunctionCall'
    }
    for name in ('initialized', '_fundedLots', '_lotAt'):
        require(functions[name]['id'] in calls, f'Preview does not resolve its call to {name}')

    check_read_layout(layout)
    print('PASS: pinned Solidity import closure and catalogue, typed declarations and storage bindings',
          flush=True)


def ast_nodes(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from ast_nodes(child)
    elif isinstance(value, list):
        for child in value:
            yield from ast_nodes(child)


def check_read_layout(layout):
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}

    def shape(field):
        return int(field['slot']), field['offset'], types[field['type']]['label']

    bid_type = types[types[fields['bids']['type']]['value']]
    minimum, = (field for field in bid_type['members'] if field['label'] == 'minimumAttoRepPerLot')
    prefix = (INV54 / 'BidPrefix/Inv54BidPrefix.lean').read_text().splitlines()
    for name, field, kind in (('rootField', fields['root'], 'uint96'),
                              ('bidMinimumField', minimum, 'uint256')):
        slot, offset, label = shape(field)
        require(label == kind, f'Unexpected type for {name}: {label}')
        definition = f'def {name} : Field := ⟨{slot}, {offset * 8}, {kind[4:]}⟩'
        require(definition in prefix, f'Lean layout mismatch for {name}')

    view = (HERE / 'PublicView/PublicView.lean').read_text()
    for name, kind in (
        ('closesAt', 'uint256'), ('lotAttoEth', 'uint256'), ('targetLots', 'uint256'),
        ('inventoryAttoRep', 'uint256'), ('repGrid', 'uint256'), ('finalized', 'bool'),
    ):
        slot, offset, label = shape(fields[name])
        read = 'boolSlot' if kind == 'bool' else 'slot'
        require(label == kind and offset == 0 and f'  {name} := {read} memory {slot}\n' in view,
                f'PublicView layout mismatch for {name}')
    clearing = fields['clearing']
    base, offset, _ = shape(clearing)
    members = types[clearing['type']]['members']
    expected = [
        ('attoRepPerLot', 0, 0, 'uint256'), ('filledLots', 1, 0, 'uint256'),
        ('raisedAttoEth', 2, 0, 'uint256'), ('soldAttoRep', 3, 0, 'uint256'),
        ('raiseLimitReached', 4, 0, 'bool'),
    ]
    require(offset == 0 and [(field['label'], *shape(field)) for field in members] == expected,
            'Clearing member layout mismatch')
    reads = [f'(slot memory {base + index}).toNat' for index in range(4)]
    reads.append(f'boolSlot memory {base + 4}')
    expected_read = 'clearing := ⟨' + ', '.join(reads) + '⟩'
    require(expected_read in ' '.join(view.split()),
            'PublicView Clearing reads differ from the compiler layout')


def check_proofs(lean):
    version = subprocess.check_output([lean, '--version'], text=True).strip()
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0, got {version}')
    count = 0
    with tempfile.TemporaryDirectory(prefix='.replay-', dir=HERE) as directory:
        build = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(build))
        for root, modules in (*PREREQUISITES, (HERE, MODULES)):
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                shutil.copyfile(source, staged)
                print(f'Checking {source.relative_to(HERE.parent)}', flush=True)
                output = subprocess.run(
                    [lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', staged.with_suffix('.olean').name, staged.name],
                    cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                )
                print(output.stdout, end='', flush=True)
                require(output.returncode == 0, f'Lean rejected {source.name}')
                reports = dict(AUDIT.findall(output.stdout))
                if root == HERE:
                    roots = set(re.findall(r'^#print axioms (\S+)$', staged.read_text(), re.MULTILINE))
                    require(roots and roots <= reports.keys(), f'Missing axiom audits in {source.name}')
                for theorem, report in reports.items():
                    # Lean 4.36 wraps long axiom lists over lines.
                    axioms = set(re.split(r',\s*', report.strip())) - {''}
                    require(axioms <= STANDARD_AXIOMS, f'Unexpected axioms for {theorem}: {axioms}')
                count += len(reports)
    print(f'PASS: {len(MODULES)} INV-18 modules rebuilt from source and {count} axiom audits')


if __name__ == '__main__':
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    require(lean, 'Set LEAN to Lean 4.36.0 or put it on PATH')
    require(solc, 'Set SOLC to native solc 0.8.35+commit.47b9dedd or put it on PATH')
    check_source(Path(solc).absolute())
    check_proofs(Path(lean).absolute())
