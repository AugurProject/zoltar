"""Authenticate the first resolved Keccak and word artifacts and the local encoder."""

from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys


BASELINE = '0074213168624d703af58bceadf2f2a096f6149b'
SOURCES = (
    'formal/solidcore/inv16/Getter/Inv16Getter.lean',
    'formal/solidcore/inv42/deps/PinnedMaturityBodies.lean',
    'formal/solidcore/inv42/deps/PinnedBranchBodies.lean',
    'formal/solidcore/inv51/Storage/Inv51Layout.lean',
    'formal/solidcore/inv51/Storage/Inv51Packed.lean',
)
PINS = {
    'SolidCore/Solidity/Keccak.olean': '103deb5c2716ba532590098f81acef1217e5ae3994455c52f5add62997e6fb14',
    'SolidCore/Solidity/Shared/Account.olean': '038a07f16713d4c54257f3f7c28afa5e02d1fa23e557c3762db185a682f1389b',
    'SolidCore/Solidity/Shared/Word.olean': 'b8362b426c5d20d4e7ae59023f548942b87692e5eace1310044991675ee6c6a0',
    'EvmYul/UInt256.olean': 'b54d36b5924bf525b7e2967f8f87d98f9ef354c315c545d0c1c18297f06e83e6',
    'EvmYul/SpongeHash/Keccak256.olean': '76d83a66c066b99246afb586e59ab4f9a48263be0fd44e27bfe241a6bd09eeb2',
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
        if not audited['matches'](repo, source, published, (Path(repo) / source).read_bytes()):
            raise SystemExit(f'Imported proof source differs from baseline: {source}')

    roots = [Path(root) for root in search_path.split(os.pathsep)]
    for module, digest in PINS.items():
        package = Path(module).parts[0]
        resolved = next((root / module for root in roots if (root / package).is_dir()), None)
        if resolved is None or not resolved.is_file() or sha256(resolved.read_bytes()).hexdigest() != digest:
            raise SystemExit(f'Keccak or word artifact differs from pinned build: {module} ({resolved})')


if __name__ == '__main__':
    main(*sys.argv[1:])
