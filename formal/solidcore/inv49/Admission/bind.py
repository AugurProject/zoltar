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
current = '792b1ad096488db56925320e150e054d7571751e'
# CanonicalRescue's digest covers all compiler inputs, including the alias setup.
digest = '24ce30e040d8dafca41077a39b9d26a024379a54761bb9c6698eac29fb0de9fd'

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
for name in ('solidity', 'docs'):
    (root / name).symlink_to(repo / name, target_is_directory=True)
git_dir = subprocess.check_output(['git', 'rev-parse', '--absolute-git-dir'], cwd=repo, text=True).strip()
with (work / 'Inv49OpeningSource.lean').open('w') as output:
    subprocess.run([sys.executable, '-IB', root / formal / 'inv49/OpeningState/bind.py',
                    root, sys.argv[2], work / 'Inv49ChildActivationSource.lean'],
                   env={**os.environ, 'GIT_DIR': git_dir, 'GIT_WORK_TREE': str(root)},
                   stdout=output, check=True)
