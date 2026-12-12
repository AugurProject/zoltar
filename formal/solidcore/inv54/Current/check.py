"""Bind INV-54 to the current repair auction and replay its Lean closure.

On main the clearing engine is `SecurityPoolRepairAuction`, a clone whose closing time
and REP inventory are immutable words of its binding. The historical logical proof
(`inv54/Eligibility/Eligibility.lean`) is reused unchanged. This check binds it to the
current contract: source pins, statement-level bodies, a writer census of the book,
flags and terms, and the compiler storage layout. It then replays the logical proof,
the current storage reads and INV-54's public-read theorems.
"""

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
INV54 = HERE.parent
FORMAL = INV54.parent
REPO = FORMAL.parents[1]
sys.path.insert(0, str(FORMAL / 'shared'))
from main_sources import IMPORT_PREFIX, OPEN_ORACLE_VENDOR_PREFIX, main_compiler_sources  # noqa: E402

_SPEC = importlib.util.spec_from_file_location('inv18_current_check', FORMAL / 'inv18/Current/check.py')
INV18 = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(INV18)

CONTRACT = INV18.CONTRACT
ENTRY = INV18.ENTRY
VERSION = INV18.VERSION
CATALOGUE = 'docs/reference/invariants.html#inv-54'
# The INV-18 current closure up to its public history, without its examples, then the
# historical logical eligibility proof and the current reads.
MODULES = (
    *((root, modules) for root, modules in INV18.PREREQUISITES),
    (INV18.INV18, tuple(module for module in INV18.MODULES if module != 'Current/Examples')),
    (INV54, ('Eligibility/Eligibility',)),
    (FORMAL / 'inv51', ('Inv51Claims',)),
    (FORMAL / 'inv21', ('Inv21Cursor', 'Inv21Sweep', 'Inv21Removal', 'Inv21History')),
    (HERE, ('Inv54CurrentReads', 'Inv54PreClaims', 'Inv54CursorStart', 'Inv54PreClaimExamples', 'Inv54CurrentExamples')),
)
STANDARD_AXIOMS = INV18.STANDARD_AXIOMS
require = INV18.require

# Statement sequences, comments removed, in source order.
BODIES = {
    'earlyRefundAttoEth': [
        'Bid storage bid = bids[bidId]',
        'if (finalized || bid.bidder == address(0) || bid.settled) return 0',
        'uint256 capacity = Math.min(targetLots, inventoryAttoRep() / bid.minimumAttoRepPerLot)',
        'if (_bidPrefix(bidId) < capacity) return 0',
        'return bid.lots * lotAttoEth',
    ],
    '_bidPrefix': [
        'uint256 id = root',
        'while (id != target) { Node storage node = nodes[id]; if (_before(target, id)) id = node.left; '
        'else { lots += nodes[node.left].subtreeLots + bids[id].lots; id = node.right; } }',
        'return lots + nodes[nodes[id].left].subtreeLots',
    ],
    '_before': [
        'uint256 first = bids[a].minimumAttoRepPerLot',
        'uint256 second = bids[b].minimumAttoRepPerLot',
        'return first < second || (first == second && a < b)',
    ],
    'previewBid': [
        "require(finalized, 'Auction has not been finalized')",
        'Bid storage bid = bids[bidId]',
        "require(bid.bidder != address(0), 'Auction bid does not exist')",
        'uint256 before = _bidPrefix(bidId)',
        'fill.bidder = bid.bidder',
        'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before)',
        'fill.usedAttoEth = fill.filledLots * lotAttoEth',
        'fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot',
        'fill.refundAttoEth = (bid.lots - fill.filledLots) * lotAttoEth',
    ],
    '_acceptedPrefix': ['return Math.min(rawLots, clearing.filledLots)'],
    'bidPosition': [
        'Bid storage bid = bids[bidId]',
        "if (!finalized) { require(bid.settled, 'Auction has not been finalized'); "
        'return BidPosition(bid.bidder, 0, bid.claimed); }',
        'Fill memory fill = previewBid(bidId)',
        'return BidPosition(fill.bidder, fill.filledLots, bid.claimed)',
    ],
    'finalize': [
        'address authority = forkAuthority()',
        'uint256 deadline = closesAt()',
        "require(msg.sender == authority, 'Only collateral repair auction fork authority')",
        "require(!finalized && block.timestamp >= deadline, 'Collateral repair auction closing unavailable')",
        'finalized = true',
        'if (opened) { ICollateralRepairAuctionPriceFeed feed = _priceFeed(); bool eligible = '
        '_fundedQuote(feed, deadline, ALLOW_EXPIRED_QUOTE) && deadline - feed.lastSettlementTimestamp() <= 1 days; '
        'uint256 floorAttoRepPerLot; if (eligible) (, floorAttoRepPerLot) = _lotFloor(feed.conservativePrice()); '
        'result = _clear(eligible ? targetLots : 0, floorAttoRepPerLot); clearing = result; }',
        'emit RepairAuctionFinalized(result.attoRepPerLot, result.filledLots, result.raisedAttoEth, result.soldAttoRep)',
        'uint256 shortfall = shortfallAttoEth()',
        'if (result.raisedAttoEth > shortfall) { Collateral.send(collateralToken, Constants.BURN_ADDRESS, '
        'result.raisedAttoEth - shortfall); result.raisedAttoEth = shortfall; }',
        'Collateral.send(collateralToken, authority, result.raisedAttoEth)',
    ],
    '_insert': [
        'if (id == 0) return added',
        'Node storage node = nodes[id]',
        'if (_before(added, id)) node.left = _insert(node.left, added); else node.right = _insert(node.right, added)',
        '_refresh(id)',
        'if (nodes[node.left].height > nodes[node.right].height + 1) { if (!_before(added, node.left)) '
        'node.left = _rotateLeft(node.left); return _rotateRight(id); }',
        'if (nodes[node.right].height > nodes[node.left].height + 1) { if (_before(added, node.right)) '
        'node.right = _rotateRight(node.right); return _rotateLeft(id); }',
        'return id',
    ],
    '_lotFloor': [
        'required = requiredRepOf(lotAttoEth, price, securityMultiplierBps, SecurityPoolUtils.BPS_DENOMINATOR)',
        'floor = Math.ceilDiv(required, repGrid) * repGrid',
    ],
}
# Guards that fix the terms: initialization runs once, opening runs once.
GUARDS = {
    'initialize': "require(msg.sender == forkAuthority() && lotAttoEth == 0, "
                  "'Collateral repair auction initialization unavailable')",
    'open': "require(!opened && block.timestamp < deadline, 'Collateral repair auction opening unavailable')",
}
OPEN_FACTS = (
    "require(targetLots <= type(uint128).max / lotAttoEth, 'Auction ETH target is outside the supported range')",
    'uint256 maximum = inventory - (inventory % repGrid)',
)
# Every function whose body writes each state variable, through storage pointers too.
WRITERS = {
    'opened': {'open'},
    'finalized': {'finalize'},
    'lotAttoEth': {'initialize', 'open'},
    'targetLots': {'initialize', 'open'},
    'repGrid': {'initialize'},
    'clearing': {'finalize'},
    'root': {'submitBid'},
    'bidCount': {'submitBid'},
    'bids': {'submitBid', 'refundBid', 'claimBid'},
    'nodes': {'submitBid', 'claimBid', '_refresh', '_rotateLeft', '_rotateRight', '_insert'},
}
# Internal writers and their only callers.
CALLERS = {
    '_insert': {'submitBid', '_insert'},
    '_rotateLeft': {'_insert'},
    '_rotateRight': {'_insert'},
    '_refresh': {'_insert', '_rotateLeft', '_rotateRight'},
}
AUDIT = INV18.AUDIT


def nodes_of(value):
    if isinstance(value, dict):
        if 'nodeType' in value:
            yield value
        for child in value.values():
            yield from nodes_of(child)
    elif isinstance(value, list):
        for child in value:
            yield from nodes_of(child)


def compile_current(solc, overrides=None):
    """Compile the main profile with optional in-memory replacements of repository files.

    Returns the on-disk bytes of every closure file (after replacements) and the output."""
    require(VERSION in subprocess.check_output([solc, '--version'], text=True), f'Expected solc {VERSION}')
    overrides = overrides or {}
    sources = main_compiler_sources(REPO / 'solidity')
    for path, text in overrides.items():
        require(path.startswith('solidity/') and path[len('solidity/'):] in sources, f'Unknown override {path}')
        sources[path[len('solidity/'):]] = text
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': text} for name, text in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}, ENTRY: {CONTRACT: ['storageLayout']}}},
    }
    output = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    closure, pending = set(), [ENTRY]
    while pending:
        name = pending.pop()
        if name not in closure:
            closure.add(name)
            pending += [node['absolutePath'] for node in output['sources'][name]['ast']['nodes']
                        if node['nodeType'] == 'ImportDirective']
    files = {}
    for name in closure:
        path = INV18.on_disk(name)
        files[path] = overrides[path].encode() if path in overrides else (REPO / path).read_bytes()
    return files, output


def check_pins(files):
    pins = dict(reversed(line.split('  ', 1)) for line in (HERE / 'sources.sha256').read_text().splitlines())
    catalogue = pins.pop(CATALOGUE)
    entry = re.search(r'<details[^>]*id="inv-54".*?</details>', (REPO / 'docs/reference/invariants.html').read_text(), re.S)
    require(entry and hashlib.sha256(entry[0].encode()).hexdigest() == catalogue, 'INV-54 catalogue entry changed')
    require(set(pins) == set(files), 'Solidity pins differ from the auction import closure')
    for path, digest in pins.items():
        require(hashlib.sha256(files[path]).hexdigest() == digest, f'Source pin mismatch: {path}')


def check_contract(output, text):
    """Statement bodies, guards, the writer census and the absence of indirect writes."""
    source = text.encode()
    unit = output['sources'][ENTRY]['ast']
    owner, = (node for node in unit['nodes'] if node['nodeType'] == 'ContractDefinition' and node['name'] == CONTRACT)
    functions = {node['name'] or node['kind']: node for node in owner['nodes'] if node['nodeType'] == 'FunctionDefinition'}
    variables = {node['id']: node['name'] for node in owner['nodes']
                 if node['nodeType'] == 'VariableDeclaration' and not node['constant']
                 and node['mutability'] == 'mutable'}

    def snippet(node):
        start, length, _ = map(int, node['src'].split(':'))
        raw = re.sub(r'//[^\n]*', '', source[start:start + length].decode())
        return ' '.join(raw.strip().rstrip(';').split())

    def statements(name):
        return [snippet(node) for node in functions[name]['body']['statements']]

    # The admission, refund and claim bodies, as bound by the INV-18 current check.
    for name in ('submitBid', 'refundBid', 'claimBid'):
        require(statements(name) == INV18.HISTORY[name], f'Unexpected typed-AST body for {name}')
    for name, body in BODIES.items():
        require(statements(name) == body, f'Unexpected typed-AST body for {name}')
    for name, guard in GUARDS.items():
        require(statements(name)[0 if name == 'initialize' else 2] == guard, f'Unexpected guard of {name}')
    opening = statements('open')
    require(all(fact in opening for fact in OPEN_FACTS)
            and opening.index('opened = true') > max(opening.index(fact) for fact in OPEN_FACTS)
            and opening.index('opened = true') > next(i for i, s in enumerate(opening) if s.startswith('while (')),
            'Opening must fix the terms before it sets opened')
    for name in ('submitBid', 'refundBid', 'finalize', 'open'):
        require([m['modifierName']['name'] for m in functions[name]['modifiers']] == ['nonReentrant'],
                f'{name} must take the reentrancy lock')
    require([m['modifierName']['name'] for m in functions['claimBid']['modifiers']] == ['onlyCapital'],
            'claimBid must be capital-only')
    for name in ('earlyRefundAttoEth', 'previewBid', 'bidPosition', '_bidPrefix', '_before', '_acceptedPrefix'):
        require(functions[name]['stateMutability'] in ('view', 'pure'), f'{name} must not write')
    require(not any(node['nodeType'] == 'InlineAssembly' or
                    (node['nodeType'] == 'MemberAccess' and node['memberName'] in ('delegatecall', 'callcode'))
                    for node in nodes_of(owner)), 'Unexpected indirect storage access in the auction')

    # Writer census, following storage pointers to the state variable they alias.
    writers = {}
    for name, function in functions.items():
        aliases = {}
        for node in nodes_of(function.get('body')):
            if node['nodeType'] == 'VariableDeclarationStatement' and node.get('initialValue'):
                for declaration in node['declarations']:
                    if declaration and declaration.get('storageLocation') == 'storage':
                        roots = [n['referencedDeclaration'] for n in nodes_of(node['initialValue'])
                                 if n.get('referencedDeclaration') in variables]
                        require(len(roots) >= 1, f'Unresolved storage pointer in {name}')
                        aliases[declaration['id']] = variables[roots[0]]
        for node in nodes_of(function.get('body')):
            target = None
            if node['nodeType'] == 'Assignment':
                target = node['leftHandSide']
            elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            if target is None:
                continue
            for part in nodes_of(target):
                declaration = part.get('referencedDeclaration')
                written = variables.get(declaration) or aliases.get(declaration)
                if written:
                    writers.setdefault(written, set()).add(name)
            # Storage pointers passed to an internal call are not used in this contract.
        for node in nodes_of(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                for argument in node.get('arguments', []):
                    require(argument.get('referencedDeclaration') not in aliases,
                            f'Storage pointer escapes in {name}')
    for variable, expected in WRITERS.items():
        require(writers.get(variable, set()) == expected,
                f'Unexpected writers of {variable}: {sorted(writers.get(variable, set()))}')
    ids = {function['id']: name for name, function in functions.items()}
    for callee, expected in CALLERS.items():
        callers = {name for name, function in functions.items() for node in nodes_of(function.get('body'))
                   if node.get('nodeType') == 'FunctionCall'
                   and node['expression'].get('referencedDeclaration') == functions[callee]['id']}
        require(callers == expected, f'Unexpected callers of {callee}: {sorted(callers)}')
    del ids
    # Clone words: the inventory is word 4 of a code-only binding.
    require(statements('inventoryAttoRep') == ['return SecurityPoolBoundClones.word(4, BINDING_WORDS)'],
            'Unexpected inventory binding')


def check_proofs(lean, generated):
    version = subprocess.check_output([lean, '--version'], text=True).strip()
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0, got {version}')
    count = 0
    with tempfile.TemporaryDirectory(prefix='inv54-current-') as directory:
        build = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(build))
        for root, modules in MODULES:
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                if source in generated:
                    staged.write_text(generated[source])
                else:
                    shutil.copyfile(source, staged)
                print(f'Checking {source.relative_to(FORMAL)}{" (current layout)" if source in generated else ""}', flush=True)
                output = subprocess.run(
                    [lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', staged.with_suffix('.olean').name, staged.name],
                    cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                )
                print(output.stdout, end='', flush=True)
                require(output.returncode == 0, f'Lean rejected {source.name}')
                require('sorryAx' not in output.stdout, f'Admitted proof in {source.name}')
                reports = dict(AUDIT.findall(output.stdout))
                if root == HERE or (root == INV54 and module == 'Eligibility/Eligibility'):
                    roots = set(re.findall(r'^#print axioms (\S+)$', staged.read_text(), re.MULTILINE))
                    require(roots and roots <= reports.keys(), f'Missing axiom audits in {source.name}')
                for theorem, report in reports.items():
                    axioms = set(re.split(r',\s*', report.strip())) - {''}
                    require(axioms <= STANDARD_AXIOMS, f'Unexpected axioms for {theorem}: {axioms}')
                count += len(reports)
    print(f'PASS: INV-54 eligibility on the current auction with {count} axiom audits')


def bind(solc, overrides=None):
    files, output = compile_current(solc, overrides)
    check_pins(files)
    check_contract(output, files['solidity/' + ENTRY].decode())
    if not overrides:
        INV18.check_declarations(output)
    return INV18.generated_layouts(output['contracts'][ENTRY][CONTRACT]['storageLayout'])


if __name__ == '__main__':
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
    require(lean, 'Set LEAN to Lean 4.36.0 or put it on PATH')
    require(solc, f'Set SOLC_039 to native solc {VERSION}')
    generated = bind(Path(solc).absolute())
    print('PASS: current import closure and INV-54 entry, bodies, writer census, clone words and storage layout',
          flush=True)
    check_proofs(Path(lean).absolute(), generated)
