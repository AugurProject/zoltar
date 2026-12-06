"""Bind INV-54 to current sources and check its Lean proofs from source."""

from hashlib import sha256
import json
import os
from pathlib import Path
import posixpath
import re
import runpy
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

REVISION = '86a319552b5cb8ad5c6d961e69246ee8a75ea9da'
PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[2]
INV51 = PACKAGE.parent / 'inv51'
CONTROLLER = 'SecurityPoolRepairAuction'
ENGINE = 'SecurityPoolUniformPriceRepairAuction'
CONTRACTS = 'solidity/contracts/statoblast'
CATALOGUE = 'docs/reference/invariants.html'
CLAIM = (
    'For an existing unsettled bid in an open auction, immediate early-refund eligibility is '
    'equivalent to receiving zero lots if bidding stopped now and the engine closed at its '
    'original maximum raise with floor zero. Once this most favorable close cannot include '
    'the bid, extensions of bidding, a higher floor, or a smaller raise limit cannot restore it.'
)
IMPORT = re.compile(r'^import\s+[^;]*?["\']([^"\']+)["\']\s*;', re.MULTILINE)
TREE_MODULES = ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored', 'History')
STORAGE_MODULES = ('Layout', 'Packed', 'Refresh')
SHARED_SOURCES = (
    *(INV51 / f'Inv51{name}.lean' for name in TREE_MODULES),
    *(INV51 / 'Storage' / f'Inv51{name}.lean' for name in STORAGE_MODULES),
)
STORAGE_CHECKER = INV51 / 'Storage/check.py'
# Exact old and new digests of the documentation-only INV-51 source revision.
REVIEWED = 'formal/solidcore/inv51/reviewed_sources.py'
REVIEWED_SHA256 = 'b9a0606f2de3b3ea9c06b0f8f8206930f60c272d00c733170013a82ed892a168'
STANDARD_AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
AUDIT_ROOTS = {
    'Inv54BidPrefix': (
        'Inv54.BidPrefix.represented_prefix', 'Inv54.BidPrefix.run_matches',
        'Inv54.BidPrefix.empty_zero', 'Inv54.BidPrefix.add256_exact',
    ),
    'Inv54Composition': ('Inv54.Composition.quote_refund_then_position',),
}


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    if not PR3.matches(path, expected, actual):
        raise SystemExit(f'{path} differs from {REVISION}')
    return actual.decode()


def pinned_lean(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    reviewed = (REPO / REVIEWED).read_bytes()
    if sha256(reviewed).hexdigest() != REVIEWED_SHA256:
        raise SystemExit(f'{REVIEWED} differs from its pinned digest')
    audited = {}
    exec(compile(reviewed, REVIEWED, 'exec'), audited)
    if not PR3.matches(path, expected, actual, REPO,
                       inner=lambda old, new: audited['matches'](REPO, path, old, new)):
        raise SystemExit(f'{path} differs from {REVISION} and its audited documentation revision')
    return actual.decode()


def check_sources():
    pending = [f'{CONTRACTS}/{contract}.sol' for contract in (CONTROLLER, ENGINE)]
    sources = {}
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        source = pinned(path)
        sources[path] = {'content': source}
        for imported in IMPORT.findall(source):
            if not imported.startswith(('./', '../')):
                raise SystemExit(f'Expected a relative import in {path}: {imported}')
            pending.append(posixpath.normpath(posixpath.join(posixpath.dirname(path), imported)))
    entry = re.search(r'<details\b[^>]*\bid="inv-54"[^>]*>(.*?)</details>',
                      pinned(CATALOGUE), re.DOTALL)
    property_text = re.search(r'<div class="invariant-property">(.*?)</div>',
                              entry[1], re.DOTALL) if entry else None
    if property_text is None or ' '.join(property_text[1].split()) != CLAIM:
        raise SystemExit('Current INV-54 required property differs from the checked claim')
    for source in SHARED_SOURCES:
        pinned_lean(source.relative_to(REPO).as_posix())
    pinned(STORAGE_CHECKER.relative_to(REPO).as_posix())
    print(f'Current INV-54 wording and {len(sources)} transitive Solidity sources match {REVISION}',
          flush=True)
    return sources


def check_compiler(solc, sources):
    version = subprocess.check_output([solc, '--version'], text=True)
    if 'Version: 0.8.35+commit.47b9dedd' not in version:
        raise SystemExit(f'Expected native solc 0.8.35+commit.47b9dedd, got {version.strip()}')
    engine_path = f'{CONTRACTS}/{ENGINE}.sol'
    controller_path = f'{CONTRACTS}/{CONTROLLER}.sol'
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {
            controller_path: {CONTROLLER: ['abi']},
            engine_path: {'': ['ast'], ENGINE: ['storageLayout']},
        }},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    if not output['contracts'][controller_path][CONTROLLER]['abi']:
        raise SystemExit('Missing compiled controller ABI')
    layout = output['contracts'][engine_path][ENGINE]['storageLayout']
    storage = runpy.run_path(str(STORAGE_CHECKER))
    storage['check_layout'](layout)
    storage['check_bodies'](sources[engine_path]['content'], output['sources'][engine_path]['ast'])

    variables = {field['label']: field for field in layout['storage']}
    types = layout['types']
    bid_type = types[types[variables['bids']['type']]['value']]
    minimum, = (field for field in bid_type['members'] if field['label'] == 'minimumAttoRepPerLot')
    definitions = set((PACKAGE / 'BidPrefix/Inv54BidPrefix.lean').read_text().splitlines())
    for name, field, kind in (('rootField', variables['root'], 'uint96'),
                              ('bidMinimumField', minimum, 'uint256')):
        width = int(kind[4:])
        slot, offset = field['slot'], field['offset'] * 8
        if types[field['type']]['label'] != kind or offset != 0:
            raise SystemExit(f'Unexpected type or offset for {field["label"]}')
        if f'def {name} : Field := ⟨{slot}, {offset}, {width}⟩' not in definitions:
            raise SystemExit(f'Lean layout mismatch for {field["label"]}')
    print('Native solc checked both contracts. Packed layout and INV-51 write bodies agree.',
          flush=True)


def check_axioms(output, roots):
    for root in roots:
        match = re.search(rf"^'{re.escape(root)}' (.*)$", output, re.MULTILINE)
        if match is None:
            raise SystemExit(f'Missing axiom report for {root}')
        if match[1] == 'does not depend on any axioms':
            continue
        axioms = re.fullmatch(r'depends on axioms: \[(.*)\]', match[1])
        if axioms is None or set(axioms[1].split(', ')) - STANDARD_AXIOMS:
            raise SystemExit(f'Unexpected axiom report for {root}: {match[1]}')


def check_lean(lean):
    prefix = subprocess.check_output([lean, '--print-prefix'], text=True).strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit(f'Expected Lean 4.36.0, got {version.strip()}')
    proofs = (
        'Inv54Book.lean', 'Inv54Catalogue.lean', 'Inv54Check.lean',
        'BidPrefix/Inv54BidPrefix.lean', 'Lifecycle/Inv54Lifecycle.lean',
        'Lifecycle/Inv54LifecycleCheck.lean', 'Composition/Inv54Composition.lean',
    )
    with tempfile.TemporaryDirectory(prefix='inv54-check-') as build:
        env = dict(os.environ, LEAN_PATH=build)
        for source in (*SHARED_SOURCES, *(PACKAGE / proof for proof in proofs)):
            print(f'Checking {source.stem}', flush=True)
            (Path(build) / source.name).write_bytes(source.read_bytes())
            result = subprocess.run(
                [lean, '-DwarningAsError=true', '-o', f'{source.stem}.olean', source.name],
                cwd=build, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            print(result.stdout, end='', flush=True)
            result.check_returncode()
            check_axioms(result.stdout, AUDIT_ROOTS.get(source.stem, ()))
    print('PASS: INV-54 catalogue, computed bid prefix, lifecycle and composition', flush=True)


if __name__ == '__main__':
    check_compiler(os.environ.get('SOLC', 'solc'), check_sources())
    check_lean(os.environ.get('LEAN', 'lean'))
