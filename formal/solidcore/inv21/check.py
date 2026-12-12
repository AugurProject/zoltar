"""Check the INV-21 cursor binding on main and kernel-check the INV-21 cursor proof."""

from hashlib import sha256
import html
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile
import sys

PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[2]
REVISION = '4e35331bccf864d51559617cd82986ab517b20bc'
AUCTION = 'contracts/statoblast/SecurityPoolRepairAuction.sol'
CLAIM = (
    'From a frozen auction book, repeatedly requesting the next unclaimed winning bid visits each '
    'remaining winner exactly once in price and time priority. A winning claim between cursor calls '
    'removes that bid from future results. Bid settlement alone preserves cursor eligibility. '
    'Bid IDs themselves need not increase.'
)
TREE = ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored', 'History')
# The shared INV-51 decoded-tree modules, pinned by content. Main has no formal tree to
# compare against; these are the reviewed bytes the INV-51 runner also checks.
TREE_SHA256 = {
    'Height': '1dfad9cca4e13605b96b4d92cf60cc8c635a5931cc89b6e79c4914a1f32e3c8f',
    'Rotations': 'fa011b8197a9b4dd07ae540c575f09bdcfb573aa2fa8387bfb0349aaa7c953fd',
    'Order': '041cab07a072d9ab52bf06f0dd2ce9deb99c517a73f25b809b2ac6905b47998a',
    'Insert': '84888336ee547a61620440b388071107b8b9f7d505c66c3eece6239d6c625302',
    'Traversal': 'b0a399a434ef3a87823c255176235339e5a4a9d35c1140333857a71852275a88',
    'Stored': '992aa93ed06555ea311968d3be738e2cf0c9464d975f0d42b0ed657c44a4f253',
    'History': '226f66419bebd0f0e60fca52a784cbc97dcf850d627fe7d8493381cbbd882d5c',
}
PROOFS = ('Cursor', 'Sweep', 'Removal', 'History', 'Fixture')
AUDIT = ('search_correct', 'locate_correct', 'next_suffix', 'initial_exact',
         'writes_preserve', 'refund_cursor', 'claim_next', 'stable_sweep',
         'sweep_terminates', 'sweep_complete', 'reachable_sweep', 'interleaved_sweep_fixture',
         'removal_path_nodup', 'path_writes', 'updates_preserve', 'history_consistent', 'frozen_cutoff',
         'public_iteration', 'public_history', 'catalogue_updates', 'empty_claim_cursor',
         'interleaved_public_fixture', 'interleaved_cache_fixture', 'empty_claim_fixture')
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
# The cursor read and its helpers, statement by statement, on main.
CURSOR = {
    'nextUnclaimedWinningBid': [
        "require(finalized, 'Auction has not been finalized')",
        "require(afterBidId <= bidCount, 'Auction cursor does not exist')",
        'uint256 cutoff = afterBidId == 0 ? 0 : _bidPrefix(afterBidId) + bids[afterBidId].lots',
        'return _nextUnclaimedWinner(root, 0, cutoff)',
    ],
    '_nextUnclaimedWinner': [
        'if (id == 0 || start + nodes[id].subtreeLots <= cutoff || _unclaimedWinningLots(id, start) == 0) return 0',
        'Node storage node = nodes[id]',
        'uint256 found = _nextUnclaimedWinner(node.left, start, cutoff)',
        'if (found != 0) return found',
        'uint256 before = start + nodes[node.left].subtreeLots',
        'uint256 end = before + bids[id].lots',
        'if (end > cutoff && !bids[id].claimed && _acceptedPrefix(end) > _acceptedPrefix(before)) return id',
        'return _nextUnclaimedWinner(node.right, end, cutoff)',
    ],
    '_acceptedPrefix': ['return Math.min(rawLots, clearing.filledLots)'],
    '_unclaimedWinningLots': [
        'Node storage node = nodes[id]',
        'return _acceptedPrefix(start + node.subtreeLots) - _acceptedPrefix(start) - node.claimedWinningLots',
    ],
    '_bidPrefix': [
        'uint256 id = root',
        'while (id != target) { Node storage node = nodes[id]; if (_before(target, id)) id = node.left; else { lots += nodes[node.left].subtreeLots + bids[id].lots; id = node.right; } }',
        'return lots + nodes[nodes[id].left].subtreeLots',
    ],
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def executable(variable, default):
    name = os.environ.get(variable, default)
    path = shutil.which(name)
    require(path is not None, f'Set {variable} to the path of {default}')
    return str(Path(path).resolve())


def check_sources(solc):
    # The INV-51 binding pins the auction closure and the catalogue, and checks the tree
    # statements, claimBid's path loop, the storage writer census and the layout.
    inv51 = runpy.run_path(str(PACKAGE.parent / 'inv51/check.py'))
    inv51['source_check'](solc)
    catalogue = (REPO / 'docs/reference/invariants.html').read_text()
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:docs/reference/invariants.html'], cwd=REPO)
    require(catalogue.encode() == expected, 'Catalogue differs from main')
    entry = re.search(r'<details[^>]*id="inv-21".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require(entry is not None, 'Missing INV-21 catalogue entry')
    text = ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entry[1])).split())
    require(text == CLAIM, f'Unexpected INV-21 catalogue property: {text}')

    sys.path.insert(0, str(PACKAGE.parent / 'shared'))
    from main_sources import main_compiler_sources
    profile = main_compiler_sources(REPO / 'solidity')
    payload = {'language': 'Solidity', 'sources': {k: {'content': v} for k, v in profile.items()},
               'settings': {'outputSelection': {AUCTION: {'': ['ast']}}}}
    output = json.loads(subprocess.check_output([solc, '--standard-json', '--no-import-callback'],
                                                input=json.dumps(payload), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    check_cursor(output['sources'][AUCTION]['ast'], profile[AUCTION])
    print(f'PASS: INV-21 catalogue at {REVISION[:10]} and the cursor read statements', flush=True)


def check_cursor(ast, text_source):
    owner, = [node for node in ast['nodes']
              if node['nodeType'] == 'ContractDefinition' and node['name'] == 'SecurityPoolRepairAuction']
    functions = {node['name']: node for node in owner['nodes'] if node['nodeType'] == 'FunctionDefinition'}
    source = text_source.encode()

    def text(node):
        start, length, _ = map(int, node['src'].split(':'))
        fragment = re.sub(r'//[^\n]*', '', source[start:start + length].decode())
        return ' '.join(fragment.strip().rstrip(';').split())

    for name, statements in CURSOR.items():
        require([text(node) for node in functions[name]['body']['statements']] == statements,
                f'Unexpected cursor statement in {name}')
    require(functions['nextUnclaimedWinningBid']['stateMutability'] == 'view'
            and functions['_nextUnclaimedWinner']['stateMutability'] == 'view',
            'The cursor must be a read')


def check_proofs(lean):
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv21-') as build:
        work = Path(build)
        environment = dict(os.environ, LEAN_PATH=build)
        tree_sources = []
        for name in TREE:
            data = (PACKAGE.parent / f'inv51/Inv51{name}.lean').read_bytes()
            require(sha256(data).hexdigest() == TREE_SHA256[name], f'Inv51{name}.lean differs from its pinned digest')
            tree_sources.append((f'Inv51{name}', data))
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
    check_sources(executable('SOLC_039', 'solc'))
    check_proofs(executable('LEAN', 'lean'))
