"""Authenticate the first resolved Keccak and word artifacts and the local encoder."""

from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3


BASELINE = '0074213168624d703af58bceadf2f2a096f6149b'
SOURCES = (
    'formal/solidcore/inv16/Getter/Inv16Getter.lean',
    'formal/solidcore/inv42/deps/PinnedMaturityBodies.lean',
    'formal/solidcore/inv42/deps/PinnedBranchBodies.lean',
    'formal/solidcore/inv51/Storage/Inv51Layout.lean',
    'formal/solidcore/inv51/Storage/Inv51Packed.lean',
)
PINS = {
    'SolidCore/Solidity/Keccak.olean': 'e8830a7d66557b580efcbd7406cbcdb58d340ff76df94d226320d2ae9487eb21',
    'SolidCore/Solidity/Shared/Account.olean': '8539323bd66287eaee1a183d850c7d6ac1bbf45134a9c7fc0e83983163991eba',
    'SolidCore/Solidity/Shared/Word.olean': '275b55b7740bb96244c8dab3abe1cc12f35c607839ae574b619a2df7a6c6f8d3',
    'EvmYul/UInt256.olean': '4b0bc0cf52ce29e0193912b695ecfe97505533d0e9dfbb9d9800f0a99edaa038',
    'EvmYul/SpongeHash/Keccak256.olean': '87aec3336fd668bfc8e4195b10f5a5eb5b03004caa6a04a36b45c5c772bfbc5c',
}
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'


def main(repo, search_path):
    reviewed = (Path(repo) / REVIEWED).read_bytes()
    if sha256(reviewed).hexdigest() != REVIEWED_SHA256:
        raise SystemExit(f'{REVIEWED} differs from its pinned digest')
    audited = {}
    exec(compile(reviewed, REVIEWED, 'exec'), audited)
    for source in SOURCES:
        published = subprocess.check_output(['git', 'show', f'{BASELINE}:{source}'], cwd=repo)
        if not PR3.matches(source, published, (Path(repo) / source).read_bytes(), repo,
                           inner=lambda old, new: audited['matches'](repo, source, old, new)):
            raise SystemExit(f'Imported proof source differs from baseline: {source}')

    roots = [Path(root) for root in search_path.split(os.pathsep)]
    for module, digest in PINS.items():
        package = Path(module).parts[0]
        resolved = next((root / module for root in roots if (root / package).is_dir()), None)
        if resolved is None or not resolved.is_file() or sha256(resolved.read_bytes()).hexdigest() != digest:
            raise SystemExit(f'Keccak or word artifact differs from pinned build: {module} ({resolved})')


if __name__ == '__main__':
    main(*sys.argv[1:])
