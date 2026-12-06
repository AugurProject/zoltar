"""Check the pinned Solidity inputs and kernel-check the INV-21 cursor proof."""

from hashlib import sha256
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[2]
REVISION = 'ad13c00207e91fdce61937b45016300bf193a8fe'
CONTRACTS = 'solidity/contracts/statoblast'
ROOTS = ('SecurityPoolUniformPriceRepairAuction', 'SecurityPoolRepairAuction',
         'SecurityPoolCapitalLedger', 'SecurityPoolCapitalRepairAuctionDelegate')
IMPORT = re.compile(r'^import\s+[^;]*?["\']([^"\']+)["\']\s*;', re.MULTILINE)
TREE = ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored', 'History')
PROOFS = ('Cursor', 'Sweep', 'Removal', 'History', 'Fixture')
AUDIT = ('search_correct', 'locate_correct', 'next_suffix', 'initial_exact',
         'writes_preserve', 'refund_cursor', 'claim_next', 'stable_sweep',
         'sweep_terminates', 'sweep_complete', 'reachable_sweep', 'interleaved_sweep_fixture',
         'removal_path_nodup', 'path_writes', 'updates_preserve', 'history_consistent', 'frozen_cutoff',
         'public_iteration', 'public_history', 'catalogue_updates', 'interleaved_public_fixture', 'interleaved_cache_fixture')
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    require(PR3.matches(path, expected, actual), f'{path} differs from {REVISION}')
    return actual


def pinned_lean(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    reviewed = (REPO / REVIEWED).read_bytes()
    require(sha256(reviewed).hexdigest() == REVIEWED_SHA256, f'{REVIEWED} differs from its pinned digest')
    audited = {}
    exec(compile(reviewed, REVIEWED, 'exec'), audited)
    require(PR3.matches(path, expected, actual, REPO,
                        inner=lambda old, new: audited['matches'](REPO, path, old, new)),
            f'{path} differs from {REVISION} and its audited documentation revision')
    return actual


def executable(variable, default):
    name = os.environ.get(variable, default)
    path = shutil.which(name)
    require(path is not None, f'Set {variable} to the path of {default}')
    return str(Path(path).resolve())


def check_sources(solc):
    require('Version: 0.8.35+commit.47b9dedd' in
            subprocess.check_output([solc, '--version'], text=True), 'Expected solc 0.8.35+commit.47b9dedd')
    roots = {f'{CONTRACTS}/{name}.sol': name for name in ROOTS}
    pending = list(roots)
    sources = {}
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        source = pinned(path).decode()
        sources[path] = {'content': source}
        for dependency in IMPORT.findall(source):
            require(dependency.startswith(('./', '../')), f'Unexpected external import in {path}')
            pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(path), dependency)))

    pinned(f'{CONTRACTS}/SecurityPoolForkCoordinator.sol')
    catalogue_path = 'docs/reference/invariants.html'
    catalogue = pinned(catalogue_path).decode()
    entry = catalogue.split('id="inv-21">', 1)[1].split('</details>', 1)[0]
    require('each remaining winner exactly once in price and time priority' in entry,
            'Unexpected INV-21 catalogue statement')

    selection = {path: {name: ['storageLayout']} for path, name in roots.items()}
    payload = {'language': 'Solidity', 'sources': sources, 'settings': {'outputSelection': selection}}
    result = json.loads(subprocess.check_output([solc, '--standard-json', '--no-import-callback'],
                                               input=json.dumps(payload), text=True, cwd=REPO))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    for path, name in roots.items():
        require('storageLayout' in result['contracts'][path][name], f'Missing compiled contract: {name}')
    print(f'PASS: pinned INV-21 catalogue, coordinator and {len(sources)} compiled Solidity sources', flush=True)


def check_proofs(lean):
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv21-') as build:
        work = Path(build)
        environment = dict(os.environ, LEAN_PATH=build)
        tree_sources = [(f'Inv51{name}', pinned_lean(f'formal/solidcore/inv51/Inv51{name}.lean')) for name in TREE]
        proof_sources = [(f'Inv21{name}', (PACKAGE / f'Inv21{name}.lean').read_bytes()) for name in PROOFS]
        for module, source in tree_sources + proof_sources:
            require(not re.search(rb'\b(sorry|admit|axiom)\b', source), f'Proof hole in {module}')
            filename = f'{module}.lean'
            (work / filename).write_bytes(source)
            subprocess.run([lean, '-DwarningAsError=true', '-o', f'{module}.olean', filename],
                           cwd=work, env=environment, check=True)

        (work / 'Audit.lean').write_text('import Inv21Fixture\n' +
                                        ''.join(f'#print axioms Inv21.{name}\n' for name in AUDIT))
        output = subprocess.check_output([lean, '-DwarningAsError=true', 'Audit.lean'],
                                         cwd=work, env=environment, text=True)
        for name in AUDIT:
            match = re.search(
                rf"'Inv21\.{name}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
                output)
            require(match is not None, f'Missing axiom audit for {name}')
            used = set((match[1] or '').split(', ')) - {''}
            require(used <= AXIOMS, f'Unexpected axioms for {name}: {used - AXIOMS}')
    print(f'PASS: {len(PROOFS)} INV-21 modules and {len(AUDIT)} theorem axiom audits')


if __name__ == '__main__':
    check_sources(executable('SOLC_035', 'solc'))
    check_proofs(executable('LEAN', 'lean'))
