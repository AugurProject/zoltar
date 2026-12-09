"""Rebind the published rescue model and check the fresh-observation induction."""
import argparse
import hashlib
import importlib.util
import io
import os
import subprocess
import tempfile
from contextlib import redirect_stdout
from pathlib import Path
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASE = '4e35331bccf864d51559617cd82986ab517b20bc'
PARENT_INPUTS = {
    'bind-source.py': '6ec277998976418ee04d0f172e2f9e8c2c093a52fb4155048192941f5dcb268e',
    'Inv64.lean': '9967b04118c0f56ce35e678411edab6ed1a59aa41497080a715fe3860293a52a',
}


def bind_price_writes(sources, compiled):
    state = 'SecurityPoolCapitalState'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    index = 'SecurityPoolCommitmentIndex'
    expected = {
        'importing': [(lifecycle, 'beginForkImport', 'importing = true'),
                      (lifecycle, 'finishForkImport', 'importing = false')],
        'priceValidUntil': [(lifecycle, 'acceptPrice', 'priceValidUntil = validUntil')],
        'liquidationPrice': [(lifecycle, 'acceptPrice',
                              'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty)')],
        'observedPrice': [(index, 'observeHealthy', 'observedPrice = price')],
    }
    declarations = {}
    readbacks = {name: [] for name in expected}
    calls = []
    observation_sites = []

    def walk(node, key, contract='', function=''):
        if isinstance(node, list):
            for item in node:
                walk(item, key, contract, function)
            return
        if not isinstance(node, dict):
            return
        kind = node.get('nodeType')
        if kind == 'ContractDefinition':
            contract = node['name']
        if kind == 'FunctionDefinition':
            function = node['name']
        if kind == 'VariableDeclaration' and node.get('stateVariable') and contract in (state, index):
            if node['name'] in expected:
                declarations[node['id']] = node['name']
        if kind in ('Assignment', 'UnaryOperation'):
            operand = node.get('leftHandSide', node.get('subExpression', {}))
            if kind == 'Assignment' or node['operator'] in ('++', '--', 'delete'):
                writes.append((operand.get('referencedDeclaration'), contract, function, key, node['src']))
        if kind == 'MemberAccess' and node['memberName'] == 'observeHealthy' and '/test/' not in key:
            observation_sites.append((contract, function))
        if kind == 'IfStatement' and contract == lifecycle:
            start, length, _ = map(int, node['src'].split(':'))
            statement = sources[key].encode()[start:start + length].decode()
            if 'commitmentIndex.observeHealthy' in statement:
                calls.append((function, statement))
        for value in node.values():
            walk(value, key, contract, function)

    writes = []
    for key, entry in compiled.items():
        walk(entry['ast'], key)
    for declaration, contract, function, key, span in writes:
        if declaration in declarations:
            start, length, _ = map(int, span.split(':'))
            statement = sources[key].encode()[start:start + length].decode()
            readbacks[declarations[declaration]].append((contract, function, statement))
    if readbacks != expected:
        raise SystemExit(f'Unexpected price writes: {readbacks}')
    if sorted(observation_sites) != [(lifecycle, 'acceptPrice'), (lifecycle, 'finishForkImport')]:
        raise SystemExit(f'Unexpected observation sites: {observation_sites}')
    if calls != [('acceptPrice', 'if (!importing) commitmentIndex.observeHealthy(liquidationPrice)'),
                 ('finishForkImport', 'if (isPriceValid()) commitmentIndex.observeHealthy(liquidationPrice)')]:
        raise SystemExit(f'Unexpected observation guards: {calls}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    binder = HERE.parent / 'bind-source.py'
    # Pin the parent proof inputs this replay extends by content. The main baseline has no
    # formal tree to compare against, so the reviewed digests are recorded here.
    for path, expected in PARENT_INPUTS.items():
        actual = hashlib.sha256((HERE.parent / path).read_bytes()).hexdigest()
        if actual != expected:
            raise SystemExit(f'Parent INV-64 input changed: {path}')
    spec = importlib.util.spec_from_file_location('rescue', binder)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    # The parent binder is itself pinned to main; this replay extends it in place.
    if module.BASELINE != BASE:
        raise SystemExit(f'Parent INV-64 binder is pinned to {module.BASELINE}, expected {BASE}')
    generated = io.StringIO()
    with redirect_stdout(generated):
        sources, compiled = module.compile_sources(REPO, args.solc)
        module.bind(sources, compiled)
        bind_price_writes(sources, compiled)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / 'Inv64Source.lean').write_text(generated.getvalue())
        (work / 'Inv64.lean').write_bytes((HERE.parent / 'Inv64.lean').read_bytes())
        env = dict(os.environ, LEAN_PATH=str(work))
        for name in ['Inv64Source', 'Inv64']:
            subprocess.run([args.lean, '-DwarningAsError=true', '-o', name + '.olean',
                            name + '.lean'], cwd=work, env=env, check=True)
        proof = (HERE / 'ObservedPrice.lean').read_text()
        names = ['fresh_observation', 'rescue_clocks']
        (work / 'ObservedPrice.lean').write_text(proof + ''.join(
            f'\n#print axioms Inv64.ObservedPrice.{name}' for name in names) + '\n')
        result = subprocess.run([args.lean, '-DwarningAsError=true', 'ObservedPrice.lean'],
                                         cwd=work, env=env, text=True, stdout=subprocess.PIPE)
        print(result.stdout, end='')
        result.check_returncode()
        expected = [f"'Inv64.ObservedPrice.{name}' depends on axioms: [{axioms}]"
                    for name, axioms in zip(names, ['propext', 'propext, Quot.sound'])]
        if result.stdout.splitlines() != expected:
            raise SystemExit('Unexpected Lean axiom audit')



if __name__ == '__main__':
    main()
