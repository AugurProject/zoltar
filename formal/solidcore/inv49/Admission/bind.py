"""Run the opening writer and activation footprint checks on the current Solidity tree."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

repo = Path(__file__).resolve().parents[4]
work = Path(sys.argv[1])
root = work / 'admission-bindings'
formal = Path('formal/solidcore')
current = '007d38df2d340043442fd757e9dc2a3a08d80bff'
# CanonicalRescue's digest covers all compiler inputs, including the alias setup.
digest = 'b59532a5982ba7f9cf9df96965cfc09aa114aa0e42e84edb622d79e90599b251'

# The older binders hard-code their revisions. Retarget only their source pins
# in a temporary layout so all semantic checks run unchanged.
for name, revision in (
    ('OpeningState', '2ab8fc01d4e8b692bebe31b62ca5f281ea5a984c'),
    ('ChildActivation', '690838129c'),
    ('Activation', '0d3cbe291c'),
):
    path = formal / 'inv49' / name / 'bind.py'
    target = root / path
    target.parent.mkdir(parents=True)
    source = (repo / path).read_text()
    pin = f"baseline = '{revision}'"
    if source.count(pin) != 1:
        raise SystemExit(f'Unexpected revision pin in {path}')
    target.write_text(source.replace(pin, f"baseline = '{current}'"))

for name in ('Inv64.lean', 'bind-source.py', 'CanonicalRescue/bind.py'):
    path = formal / 'inv64' / name
    (root / path).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(repo / path, root / path)
(root / formal / 'inv64/CanonicalRescue/baseline.sha256').write_text(digest)
# CanonicalRescue authenticates its proof inputs through the reviewed PR3 registry.
for name in ('pr3_reviewed.py', 'sources.json', 'lineage.json'):
    (root / formal / 'inv-pr3').mkdir(parents=True, exist_ok=True)
    shutil.copyfile(repo / formal / 'inv-pr3' / name, root / formal / 'inv-pr3' / name)
for name in ('solidity', 'docs'):
    (root / name).symlink_to(repo / name, target_is_directory=True)
git_dir = subprocess.check_output(['git', 'rev-parse', '--absolute-git-dir'], cwd=repo, text=True).strip()
with (work / 'Inv49OpeningSource.lean').open('w') as output:
    subprocess.run([sys.executable, '-IB', root / formal / 'inv49/OpeningState/bind.py',
                    root, sys.argv[2], work / 'Inv49ChildActivationSource.lean'],
                   env={**os.environ, 'GIT_DIR': git_dir, 'GIT_WORK_TREE': str(root)},
                   stdout=output, check=True)
