"""Replay the source-pinned INV-46 proof with native Lean and solc."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
CHILD = HERE.parent / 'ChildFunding'
BASE = '0d30b3e750296a8fffaa37781407a6829cfcaa63'
sys.dont_write_bytecode = True
sys.path.insert(0, str(CHILD))
import replay as child


def main():
    for path in (CHILD / 'replay.py', CHILD / 'Proof.lean',
                 HERE.parent / 'bind_source.py', HERE.parent / 'Inv46.lean'):
        relative = path.relative_to(child.REPO)
        child.require(PR3.matches(relative, child.capture(['git', 'show', f'{BASE}:{relative}']),
                                  path.read_bytes()),
                      f'Proof dependency drift: {relative}')
    catalogue = 'docs/reference/invariants.html'
    child.require((child.REPO / catalogue).read_bytes() ==
                  child.capture(['git', 'show', f'{BASE}:{catalogue}']), 'Catalogue drift')
    child.BASE = BASE
    constants, projection = child.project()
    lean = os.environ.get('LEAN', 'lean')
    child.require('version 4.36.0,' in child.capture([lean, '--version'], text=True),
                  'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv46-committed-') as scratch:
        directory = Path(scratch)
        modules = {
            'Inv46Source': constants, 'Inv46': (HERE.parent / 'Inv46.lean').read_text(),
            'Source': projection, 'Proof': (CHILD / 'Proof.lean').read_text(),
            'Committed': (HERE / 'Committed.lean').read_text(),
        }
        for name in ('Routes', 'Examples'):
            modules[name] = (HERE / f'{name}.lean').read_text()
        for name, content in modules.items():
            (directory / f'{name}.lean').write_text(content)
            result = subprocess.run(
                [lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                cwd=scratch, env=dict(os.environ, LEAN_PATH=scratch),
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            )
            print(result.stdout, end='', flush=True)
            result.check_returncode()
            reports = result.stdout.splitlines()
            expected = {
                'Committed': ('same_liabilities', 'charge_all', 'release_all'),
                'Routes': ('seal_then_child', 'repair_same_units',
                           'repair_post', 'committed_catalogue'),
            }
            for theorem in expected.get(name, ()):
                prefix = f"'Inv46Committed.{theorem}' "
                child.require(sum(line.startswith(prefix) for line in reports) == 1,
                              f'Missing or duplicate axiom report for {theorem}')
            for line in reports:
                if ' depends on axioms: [' in line:
                    axioms = line.partition(' depends on axioms: [')[2].removesuffix(']')
                    child.require(set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                                  f'Unexpected axiom: {line}')


if __name__ == '__main__':
    main()
