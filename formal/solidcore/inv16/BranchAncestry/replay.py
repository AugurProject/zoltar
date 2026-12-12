"""Rebind the two ancestry relations and replay the logical path proof."""
import argparse
import importlib.util
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV16 = HERE.parent
REPO = INV16.parents[2]
BASE = 'de6c1cb656cc47170132344b0bd4736ee5db6f91'
LINEAGE = '7e62bf553e27b020692a3a5b51bce68d1aa755bd'


def blob(revision, path):
    return subprocess.check_output(['git', 'show', f'{revision}:{path.relative_to(REPO)}'], cwd=REPO)


def source(solc):
    binder_path = INV16.parent / 'inv64/bind-source.py'
    spec = importlib.util.spec_from_file_location('compiler', binder_path)
    binder = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(binder)
    binder.BASELINE = BASE
    sources, compiled = binder.compile_sources(REPO, solc)
    # The complete previously audited bodies for the relevant operations
    # must occur at the reviewed revision as well as in this compiler's AST.
    root = REPO / 'solidity'
    checked = {
        'contracts/Zoltar.sol': ('Zoltar', ('deployChild', 'getChildUniverseId', 'getRepToken', 'forkUniverse')),
        'contracts/statoblast/SecurityPoolForkCoordinator.sol':
            ('SecurityPoolForkCoordinator', ('_prepare', '_freeze', 'prepareBranch', 'choose', 'startBranch',
                                            'ensureReady', 'inheritedFixedOutcome')),
        'contracts/statoblast/SecurityPool.sol':
            ('SecurityPool', ('prepareForkChild', '_createCapital', 'inheritedFixedOutcome', 'prepareNext')),
    }
    for key, (name, methods) in checked.items():
        entry, = (n for n in compiled[key]['ast']['nodes']
                  if n.get('name') == name and n['nodeType'] == 'ContractDefinition')
        old = blob(LINEAGE, root / key)
        for method in methods:
            function, = (n for n in entry['nodes'] if n['nodeType'] == 'FunctionDefinition' and n['name'] == method)
            start, size, _ = map(int, function['src'].split(':'))
            body = sources[key].encode()[start:start + size]
            if body not in old:
                raise SystemExit(f'Changed source operation {name}.{method}')
    for path in ('contracts/UniverseIds.sol', 'contracts/statoblast/SecurityPoolQuestionMap.sol',
                 'contracts/statoblast/SecurityPoolPersistentMap.sol'):
        if (root / path).read_bytes() != blob(LINEAGE, root / path):
            raise SystemExit(f'Changed reviewed map or key derivation: {path}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    version = subprocess.check_output([args.lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    source(args.solc)
    groups = {
        'Tree': ('Inv16AncestorModel Inv16Ancestor Inv16AncestorSplit Inv16PathComposition '
                 'Inv16ValidPops Inv16PathBound Inv16Preservation Inv16Tree'),
        'Catalogue/Support': ('Inv16QuestionMapNonzero SourceSlice FixedInvalid AlreadyFixed FirstWrite '
                              'Inv16CoordinatorEdges'),
        'Coordinator': 'Inv16Coordinator',
        'Lineage': 'Inv16LineageHistory',
        'SourceLineage': 'Inv16SourceLineage',
    }
    with TemporaryDirectory(prefix='inv16-branch-ancestry-') as tmp:
        work = Path(tmp)
        modules = {}
        for folder, names in groups.items():
            for n in names.split():
                path = INV16 / folder / f'{n}.lean'
                data = path.read_bytes()
                if not PR3.matches(path, blob(BASE, path), data, REPO):
                    raise SystemExit(f'Changed inherited proof: {path}')
                modules[n] = data
        local = (HERE / 'BranchAncestry.lean').read_bytes()
        for name, body in {**modules, 'BranchAncestry': local}.items():
            (work / f'{name}.lean').write_bytes(body)
            result = subprocess.run([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                                    cwd=work, env=dict(os.environ, LEAN_PATH=tmp), text=True, stdout=subprocess.PIPE)
            if result.returncode:
                raise SystemExit(result.stdout)
        expected = re.findall(r'^theorem ([\w.]+)', local.decode(), re.M)
        reports = re.findall(r"^'Inv16FreshRoot\.BranchAncestry\.([\w.]+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$",
                             result.stdout, re.M)
        if sorted(n for n, _ in reports) != sorted(expected):
            raise SystemExit('Unexpected theorem inventory: ' + result.stdout)
        for _, axioms in reports:
            if axioms and not set(axioms.split(', ')) <= {'propext', 'Quot.sound', 'Classical.choice'}:
                raise SystemExit('Unexpected axioms: ' + axioms)
        print(result.stdout, end='')
    print('PASS: committed branch ancestry and source bindings at', BASE)


if __name__ == '__main__':
    main()
