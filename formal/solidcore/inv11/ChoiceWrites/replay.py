"""Replay the source-bound INV-11 choose suffix and its committed history."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
from tempfile import TemporaryDirectory
from unittest.mock import patch
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
BASE = '4fcfefef47760a989745423f0fa8c5d182ebbcfd'
EXPORT = runpy.run_path(str(FORMAL / 'inv12/ExportInventory/replay.py'))
FREEZE = EXPORT['FREEZE']
require, git, tool = (EXPORT[name] for name in ('require', 'git', 'tool'))

# Complete direct statement grammar for this slice. Unknown statements, reordered
# statements, altered operands and extra statements all fail closed.
RULES = (
    ('uint256 rep = position.rep', 'let rep := i.position.rep'),
    ('uint256 commitment = position.commitment', 'let commitment := i.position.commitment'),
    ("require(rep != 0, 'No pledged fork principal')", 'guard (rep ≠ 0)'),
    ('Fork storage fork = forks[source]', 'let source := i.source'),
    ('Branch storage branch = branches[child]', 'let child := i.child'),
    ('uint256 previousCash = branch.parentCash', 'let previousCash := s.counters child |>.gross'),
    ('branch.chosenBacking += rep',
     'let backing ← checked ((s.counters child).backing + rep)\n  let s := s.setBacking child backing'),
    ('branch.chosenCommitment += commitment',
     'let chosen ← checked ((s.counters child).commitment + commitment)\n  let s := s.setCommitment child chosen'),
    ("require(fork.commitment != 0, 'Fork commitment missing')", 'guard (i.forkCommitment ≠ 0)'),
    ('branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment)',
     'let cash ← mulDiv i.forkCash (s.counters child).commitment i.forkCommitment\n  let s := s.setParentCash child cash'),
    ('fork.assignedCash += branch.parentCash - previousCash',
     'let delta ← sub (s.counters child).gross previousCash\n'
     '  let assigned ← checked (s.assignedCash source + delta)\n  let s := s.setAssignedCash source assigned'),
    ('choices[source][msg.sender] = Choice(outcome, true)', 'let s := s.record i'),
    ('securityPool.capitalLedger(child).importChoice(msg.sender, position, target)',
     'guard (accept s ⟨child, i.owner, i.position, i.target⟩ = true)'),
    ('emit BranchChosen(source, msg.sender, outcome, rep, commitment)', 'pure s'),
)


def lower(solc):
    choices = runpy.run_path(str(FORMAL / 'inv12/Choices/check.py'))
    sources = choices['solidity_inputs']()
    for path in sources:
        require((FREEZE['REPO'] / path).read_bytes() == git('cat-file', 'blob', f'{BASE}:{path}'),
                f'Compiler input drift: {path}')
    path = 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol'
    contract = 'SecurityPoolForkCoordinator'
    settings = {'remappings': [f'@openzeppelin/={choices["OZ"]}'],
                'outputSelection': {'*': {'': ['ast']}, path: {contract: ['storageLayout']}}}
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps(
        {'language': 'Solidity', 'sources': sources, 'settings': settings})))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    layout = output['contracts'][path][contract]['storageLayout']
    slots = {entry['label']: entry for entry in layout['storage']}
    types = layout['types']

    def mapping(kind, key):
        node = types[kind]
        require(node['encoding'] == 'mapping' and types[node['key']]['label'] == key,
                f'Unexpected mapping shape: {node}')
        return node['value']

    for name, slot, fields in (
        ('forks', 2, {'commitment': (1, 'uint256'), 'cash': (2, 'uint256'), 'assignedCash': (4, 'uint256')}),
        ('branches', 3, {'chosenBacking': (2, 'uint256'), 'chosenCommitment': (3, 'uint256'),
                         'parentCash': (4, 'uint256')}),
        ('choices', 4, {'outcome': (0, 'uint256'), 'recorded': (1, 'bool')}),
    ):
        entry = slots[name]
        require((int(entry['slot']), entry['offset']) == (slot, 0), f'Unexpected {name} base slot')
        kind = mapping(entry['type'], 'uint248')
        if name == 'choices':
            kind = mapping(kind, 'address')
        members = {member['label']: member for member in types[kind]['members']}
        for field, (offset, label) in fields.items():
            member = members[field]
            require((int(member['slot']), member['offset'], types[member['type']]['label']) ==
                    (offset, 0, label), f'Unexpected layout for {name}.{field}')

    ast = output['sources'][path]['ast']
    coordinator, = (node for node in ast['nodes'] if node.get('name') == contract)
    choose, = (node for node in coordinator['nodes'] if node.get('name') == 'choose')
    statements = choose['body']['statements']
    contents = {entry['id']: sources[name]['content'].encode()
                for name, entry in output['sources'].items()}

    def fragment(node):
        start, size, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + size].decode().split()).removesuffix(';')

    prefix = (
        '_freeze(source)',
        "require(block.timestamp < zoltar.getForkChoiceDeadline(source), 'Fork choice window closed')",
        "require(!choices[source][msg.sender].recorded, 'Fork choice already recorded')",
        'uint248 child = _prepare(source, outcome)',
        'SecurityPoolCapitalLedger parentCapital = securityPool.capitalLedger(source)',
        '(SecurityPoolCapitalLedger.ChoicePosition memory position, uint256 target) = parentCapital.exportChoice(msg.sender)',
    )
    require(tuple(map(fragment, statements[:len(prefix)])) == prefix, 'Unexpected choose prefix')
    suffix = tuple(map(fragment, statements[len(prefix):]))
    require(suffix == tuple(source for source, _ in RULES), 'Unexpected choose suffix')
    defs = {node['id']: node for info in output['sources'].values()
            for declaration in info['ast']['nodes']
            for node in declaration.get('nodes', [])}
    math_call = statements[len(prefix) + 9]['expression']['rightHandSide']
    math = defs[math_call['expression']['referencedDeclaration']]
    math_path = path.replace(f'{contract}.sol', 'openOracle/openzeppelin/contracts/utils/math/Math.sol')
    library, = (node for node in output['sources'][math_path]['ast']['nodes'] if node.get('name') == 'Math')
    require(math in library['nodes'] and math['name'] == 'mulDiv' and
            [p['typeDescriptions']['typeString'] for p in math['parameters']['parameters']] == ['uint256'] * 3,
            'Unexpected mulDiv implementation')
    unchecked, = math['body']['statements']
    require(unchecked['nodeType'] == 'UncheckedBlock', 'Unexpected mulDiv arithmetic scope')
    product, narrow, overflow, *_ = unchecked['statements']
    require(fragment(product) == '(uint256 high, uint256 low) = mul512(x, y)' and
            fragment(narrow['condition']) == 'high == 0' and
            [fragment(node) for node in narrow['trueBody']['statements']] == ['return low / denominator'] and
            fragment(overflow['condition']) == 'denominator <= high',
            'Unexpected mulDiv product or fit check')
    capital_path = path.replace(f'{contract}.sol', 'SecurityPoolCapitalLedger.sol')
    capital, = (node for node in output['sources'][capital_path]['ast']['nodes']
                if node.get('name') == 'SecurityPoolCapitalLedger')
    for index, name in ((len(prefix) - 1, 'exportChoice'), (len(prefix) + 12, 'importChoice')):
        call = statements[index].get('initialValue') or statements[index]['expression']
        declaration = defs[call['expression']['referencedDeclaration']]
        require(declaration in capital['nodes'] and declaration['name'] == name,
                f'Unexpected external call target: {name}')
    prepare, = (node for node in coordinator['nodes'] if node.get('name') == '_prepare')
    derive = prepare['body']['statements'][0]
    require(fragment(derive) == 'child = zoltar.getChildUniverseId(parent, outcome)',
            'Unexpected branch key derivation')
    get_child = defs[derive['expression']['rightHandSide']['expression']['referencedDeclaration']]
    route, = get_child['body']['statements']
    require(fragment(route) == 'return UniverseIds.child(universeId, outcomeIndex)',
            'Unexpected native key route')
    hash_child = defs[route['expression']['expression']['referencedDeclaration']]
    hash_return, = hash_child['body']['statements']
    require(fragment(hash_return) ==
            'return uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex))))',
            'Unexpected native key formula')

    by_source = dict(RULES)
    return ('import ChoiceMachine\n\nnamespace Inv11.ChoiceWrites\n\n'
            'def execute (i : Input) (accept : Import) (s : Storage) : Option Storage := do\n'
            + '\n'.join('  ' + by_source[source] for source in suffix)
            + '\n\nend Inv11.ChoiceWrites\n')


P = frozenset({'propext'})
PQ = P | {'Quot.sound'}
PCQ = PQ | {'Classical.choice'}
AXIOMS = {
    'ChoiceMachine': {'quotient_fits_iff': P},
    'ChoiceSource': {},
    'ChoiceWrites': {
        'export_link': P,
        'success': PQ,
        'step_refines': PQ,
        'history_refines': PQ,
        'history_owners': PQ,
        'history_totals': PCQ,
    },
    'Examples': {
        'Examples.interleaved': P,
        'Examples.rejected_retirement_target': P,
        'Examples.rejected_import': P,
        'Examples.rejected_subtraction': P,
        'Examples.checked_arithmetic': P,
    },
}


def audit(module, output):
    pattern = (r"'Inv11\.ChoiceWrites\.([\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: frozenset(axioms.replace(',', ' ').split()) for name, axioms in matches}
    require(len(matches) == len(found) and found == AXIOMS[module] and not re.sub(pattern, '', output).strip(),
            f'Unexpected exact axiom reports for {module}:\n{output}')
    print(output, end='', flush=True)


def replay(lean, solc, solidcore, work):
    (work / 'ChoiceSource.lean').write_text(lower(solc), encoding='utf-8')
    EXPORT['bind_export'](solc)
    FREEZE['bind'](solc, work)
    prove = FREEZE['prove']
    with patch.dict(prove.__globals__, {'AXIOMS': {
        name: FREEZE['AXIOMS'][name] for name in ('Cohort', 'FreezeInventory')
    }}):
        prove(lean, solc, solidcore, work)
    roots = [work, work / 'delivery', solidcore / '.lake/build/lib/lean',
             *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)
    for module, source in (
        ('ExportInventory', FORMAL / 'inv12/ExportInventory/ExportInventory.lean'),
        ('JournalKeys', HERE.parent / 'JournalKeys/JournalKeys.lean'),
        ('ChoiceMachine', HERE / 'ChoiceMachine.lean'),
        ('ChoiceSource', work / 'ChoiceSource.lean'),
        ('ChoiceWrites', HERE / 'ChoiceWrites.lean'),
        ('Examples', HERE / 'Examples.lean'),
    ):
        dest = work / f'{module}.lean'
        if source != dest:
            dest.write_bytes(source.read_bytes())
        output = tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', dest.name], cwd=work, env=env)
        if module == 'ExportInventory':
            EXPORT['audit'](module, output)
        elif module == 'JournalKeys':
            runpy.run_path(str(HERE.parent / 'JournalKeys/replay.py'))['audit'](module, output)
        else:
            audit(module, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    require('version 4.36.0,' in tool([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in tool([solc, '--version']), 'Expected solc 0.8.35')
    roots = tuple(f'formal/solidcore/{name}' for name in (
        'inv09', 'inv11/Inv11.lean', 'inv11/replay.py', 'inv11/GrossShare', 'inv11/ChildSlots',
        'inv11/JournalKeys', 'inv12', 'inv22', 'inv61', 'inv62',
    ))
    require(not PR3.drift(FREEZE['REPO'], BASE, roots), 'Replay dependency drift')
    require(not git('ls-files', '--others', '--exclude-standard', '--', *roots),
            'Unexpected untracked replay dependency')
    with TemporaryDirectory(prefix='inv11-choice-writes-') as tmp:
        replay(lean, solc, solidcore, Path(tmp))
    print('INV-11 committed choice writes replay passed')


if __name__ == '__main__':
    main()
