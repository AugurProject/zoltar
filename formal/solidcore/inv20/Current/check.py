"""Bind INV-20 to main's repair auction, fork coordinator and feed, and replay its Lean proof.

On main (#1905) a child may fork natively at any time. The repair auction's close is the
parent's fixed recapitalization deadline, written into the clone at creation. Closing
eligibility is evaluated at that instant, allows an expired quote, and reads no fork time.
Usage:

    python3 -B check.py SOLC LEAN [--write-pins]
"""

import hashlib
import html
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
sys.path.insert(0, str(FORMAL / 'shared'))
from main_sources import IMPORT_PREFIX, OPEN_ORACLE_VENDOR_PREFIX, main_compiler_sources  # noqa: E402

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
VERSION = '0.8.39+commit.ce47f2c8'
AUCTION = 'contracts/statoblast/SecurityPoolRepairAuction.sol'
COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'
FEED = 'contracts/statoblast/SharedPoolPriceFeed.sol'
ROOTS = (AUCTION, COORDINATOR, FEED, 'contracts/statoblast/SecurityPool.sol')
CLAIM = (
    'Closing eligibility uses the close instant. A native fork of the child, before or after that '
    'instant, does not cancel the sale: bidding and preparation price reports continue to the fixed '
    'close, and winning lots join the child\'s own fork, whose choice window starts at branch '
    'activation. A final-day observation can qualify even if its short ordinary price window has '
    'expired by the time finalization runs.'
)
ANCHORS = {
    ('SecurityPoolRepairAuction', 'finalize'): [
        'uint256 deadline = closesAt();',
        "require(!finalized && block.timestamp >= deadline, 'Collateral repair auction closing unavailable');",
        'finalized = true;', 'if (opened) {',
        'ICollateralRepairAuctionPriceFeed feed = _priceFeed();',
        'bool eligible = _fundedQuote(feed, deadline, ALLOW_EXPIRED_QUOTE) && deadline - feed.lastSettlementTimestamp() <= 1 days;',
        'if (eligible) (, floorAttoRepPerLot) = _lotFloor(feed.conservativePrice());',
        'result = _clear(eligible ? targetLots : 0, floorAttoRepPerLot);',
    ],
    ('SecurityPoolRepairAuction', '_fundedQuote'): [
        'uint256 settled = feed.lastSettlementTimestamp();',
        'return settled != 0 && settled <= atTime && (!requireFresh || feed.priceValidUntil() > atTime) && '
        'feed.acceptedExposureLimitAttoEth() >= securityPool().oracleExposure(universeId()) && '
        'feed.acceptedRepExposureLimitAttoRep() >= inventoryAttoRep();',
    ],
    ('SecurityPoolRepairAuction', 'closesAt'): ['return SecurityPoolBoundClones.word(3, BINDING_WORDS);'],
    ('SecurityPoolRepairAuction', 'submitBid'): [
        "require(opened, 'Auction is not accepting bids');",
        "require(block.timestamp < closesAt(), 'Auction bidding window is closed');",
    ],
    ('SecurityPoolForkCoordinator', '_createBranchRepairAuctionIfNeeded'): [
        'abi.encode(address(this), securityPool(), child, _recapitalizationDeadline(branch.parent), inventoryAttoRep, settlementShortfallAttoEth)',
        'repairAuction.initialize();',
    ],
    ('SecurityPoolForkCoordinator', '_recapitalizationDeadline'): [
        'return _choiceDeadline(universeId) + FORK_RECAPITALIZATION_TIME;',
    ],
    ('SecurityPoolForkCoordinator', '_choiceDeadline'): [
        'deadline = getForkChoiceDeadline(universeId);', "require(deadline != 0, 'Fork schedule unavailable');",
    ],
    ('SecurityPoolForkCoordinator', 'getForkChoiceDeadline'): [
        'uint256 forkTime = zoltar().getForkTime(universeId);',
        'UniverseClock memory clock = clocks[universeId];',
        'if (forkTime == 0 || !clock.ready) return 0;',
        'return Math.max(forkTime, clock.wallAnchor) + FORK_CHOICE_TIME;',
    ],
    ('SecurityPoolForkCoordinator', 'isPriceReportingOpen'): [
        'Branch storage branch = branches[universeId];',
        'if (branch.started && !clocks[universeId].ready) return block.timestamp < _recapitalizationDeadline(branch.parent);',
        'return clocks[universeId].ready && zoltar().getForkTime(universeId) == 0;',
    ],
    ('SecurityPoolForkCoordinator', '_finalize'): [
        'if (clocks[child].ready) return;', '_start(child);',
        "require(block.timestamp >= _recapitalizationDeadline(branch.parent), 'Fork activation window still open');",
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch);',
        'clocks[child].wallAnchor = CheckedCast.toUint48(block.timestamp);',
        'clocks[child].ready = true;',
    ],
    ('SecurityPoolForkCoordinator', '_settleBranchRepairAuction'): [
        'SecurityPoolRepairAuction.Clearing memory result = repairAuction.finalize();',
        'if (result.filledLots != 0) {',
        'capital.installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());',
    ],
    ('SecurityPoolForkCoordinator', '_freeze'): [
        "require(forkTime != 0, 'Native fork missing');",
        "require(clocks[universeId].ready, 'Prepare source branch first');",
    ],
    ('SecurityPoolForkCoordinator', 'choose'): [
        '_freeze(source);', "require(block.timestamp < _choiceDeadline(source), 'Fork choice window closed');",
    ],
    ('SharedPoolPriceFeed', '_requestPrice'): [
        "require(securityPool().forkController().isPriceReportingOpen(universeId()), 'Security pool reporting window closed');",
    ],
    ('SharedPoolPriceFeed', '_validateSettledReport'): [
        'if (!securityPool().forkController().isPriceReportingOpen(universeId())) return (PriceReportRejectionReason.ReportingClosed, 0, 0);',
        'priceTimestamp = uint256(finalReportTimestamp) + settlementTime;',
        'if (priceTimestamp < lastSettlementTimestamp) return (PriceReportRejectionReason.NotNewer, 0, 0);',
        'if (!_isFreshPriceTimestamp(priceTimestamp)) return (PriceReportRejectionReason.Stale, 0, 0);',
    ],
    ('SharedPoolPriceFeed', '_completeReport'): [
        'bool accepted = reason == PriceReportRejectionReason.None;',
        'if (accepted) {', 'bool canonicalUpdated = priceTimestamp > lastSettlementTimestamp;',
        'if (canonicalUpdated) {', 'lastSettlementTimestamp = priceTimestamp;', 'lastPrice = candidatePrice;',
    ],
    ('SharedPoolPriceFeed', 'priceValidUntil'): [
        'return lastSettlementTimestamp == 0 ? 0 : lastSettlementTimestamp + priceValidityWindowSeconds();',
    ],
    ('SecurityPool', 'oracleExposure'): [
        '(, uint256 commitment, ) = capitalLedger[universeId].totals();',
        '(uint256 repairAuctionCommitment, ) = forkController.repairAuctionExposure(universeId);',
        'return Math.max(Math.max(commitment, repairAuctionCommitment), capitalLedger[universeId].demandAttoEth());',
    ],
    ('SecurityPoolForkCoordinator', 'repairAuctionExposure'): [
        'if (!branch.started || clocks[universeId].ready) return (0, 0);',
        'branch.chosenCommitment + repairAuction.targetLots() * repairAuction.lotAttoEth(),',
    ],
}
# Functions on the closing and bidding paths must not read any fork time.
FORK_FREE = (('SecurityPoolRepairAuction', n) for n in ('finalize', '_fundedQuote', '_clear', '_fundedLots', 'submitBid', '_lotFloor'))
CONSTANTS = {'FORK_CHOICE_TIME': ('choiceTime', 'weeks'), 'FORK_RECAPITALIZATION_TIME': ('recapTime', 'weeks')}
UNITS = {'days': 86400, 'weeks': 604800}
THEOREMS = {f'Inv20Current.{n}' for n in (
    'eligible_iff', 'preparation_reports_until_close', 'completion_at_or_after_close', 'selected',
    'frozen_until_finalize', 'fork_does_not_cancel', 'delayed_native_close', 'boundaries',
    'expiry_does_not_change_eligibility', 'choice_window_from_activation')}
ALLOWED = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(args, **kwargs):
    return subprocess.check_output(args, timeout=600, **kwargs)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def check_catalogue():
    text = (REPO / 'docs/reference/invariants.html').read_text()
    entries = re.findall(r'<details[^>]*id="inv-20".*?<div class="invariant-property">(.*?)</div>', text, re.S)
    require(len(entries) == 1, 'Expected one INV-20 entry')
    claim = ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entries[0])).split())
    require(claim == CLAIM, f'INV-20 catalogue property changed: {claim}')


def compile_sources(solc, sources):
    require(VERSION in run([solc, '--version'], text=True), f'Expected solc {VERSION}')
    request = {'language': 'Solidity',
               'sources': {key: {'content': value} for key, value in sources.items()},
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    output = json.loads(run([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output['sources']


def closure(compiled):
    seen, pending = set(), list(ROOTS)
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        pending += [n['absolutePath'] for n in compiled[path]['ast']['nodes'] if n['nodeType'] == 'ImportDirective']
    return sorted(seen)


def physical(path):
    return OPEN_ORACLE_VENDOR_PREFIX + path.removeprefix(IMPORT_PREFIX) if path.startswith(IMPORT_PREFIX) else path


def pins(paths):
    return {f'solidity/{p}': hashlib.sha256((REPO / 'solidity' / p).read_bytes()).hexdigest()
            for p in sorted({physical(p) for p in paths})}


def contracts_of(compiled):
    contracts = {}
    for entry in compiled.values():
        for node in entry['ast']['nodes']:
            if node['nodeType'] == 'ContractDefinition':
                contracts.setdefault(node['name'], []).append(node)
    return contracts


def function(contracts, contract, name):
    owners = contracts.get(contract, [])
    require(len(owners) == 1, f'Expected one contract {contract}')
    found = [n for n in owners[0]['nodes'] if n['nodeType'] == 'FunctionDefinition' and n['name'] == name]
    require(len(found) == 1, f'Expected one {contract}.{name}')
    return found[0]


def bind(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = contracts_of(compiled)
    for (contract, name), anchors in ANCHORS.items():
        body = function(contracts, contract, name)['body']
        start, length, file_id = map(int, body['src'].split(':'))
        text = sources[files[file_id]].encode()[start:start + length].decode()
        text = ' '.join(re.sub(r'//[^\n]*', '', text).split())
        for anchor in anchors:
            offset = text.find(anchor)
            require(offset >= 0, f'{contract}.{name}: missing ordered anchor {anchor}')
            text = text[offset + len(anchor):]
    for contract, name in FORK_FREE:
        body = function(contracts, contract, name)['body']
        names = {n.get('memberName') or n.get('name') for n in walk(body)}
        require(not any(isinstance(x, str) and 'fork' in x.lower() and 'time' in x.lower() for x in names),
                f'{contract}.{name} reads a fork time')
    auction = contracts['SecurityPoolRepairAuction'][0]
    flags = {n['name']: n['value'].get('value') for n in auction['nodes']
             if n['nodeType'] == 'VariableDeclaration' and n['name'] in ('REQUIRE_FRESH_QUOTE', 'ALLOW_EXPIRED_QUOTE')}
    require(flags == {'REQUIRE_FRESH_QUOTE': 'true', 'ALLOW_EXPIRED_QUOTE': 'false'}, f'Unexpected freshness flags: {flags}')
    coordinator = contracts['SecurityPoolForkCoordinator'][0]
    constants = {}
    for node in coordinator['nodes']:
        if node['nodeType'] == 'VariableDeclaration' and node['name'] in CONSTANTS:
            value = node['value']
            lean, unit = CONSTANTS[node['name']]
            require(value['nodeType'] == 'Literal' and value.get('subdenomination') == unit,
                    f'Unexpected constant {node["name"]}')
            constants[lean] = int(value['value']) * UNITS[unit]
    require(set(constants) == {'choiceTime', 'recapTime'}, 'Missing coordinator constants')
    return constants


def source_module(constants):
    return f'''namespace Inv20Current

/-- `1 days` in the closing freshness test of `finalize`. -/
def day : Nat := {UNITS['days']}
/-- `FORK_CHOICE_TIME` and `FORK_RECAPITALIZATION_TIME`. -/
def choiceTime : Nat := {constants['choiceTime']}
def recapTime : Nat := {constants['recapTime']}
/-- `ALLOW_EXPIRED_QUOTE`, the freshness flag `finalize` passes to `_fundedQuote`. -/
def allowExpired : Bool := false

end Inv20Current
'''


def lean_check(lean, constants):
    require(run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv20-current-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)
        (work / 'Inv20CurrentSource.lean').write_text(source_module(constants))
        (work / 'Inv20Current.lean').write_bytes((HERE / 'Inv20Current.lean').read_bytes())
        run([lean, '-j1', '-DwarningAsError=true', '-o', 'Inv20CurrentSource.olean', 'Inv20CurrentSource.lean'], cwd=work, env=env)
        output = run([lean, '-j1', '-DwarningAsError=true', 'Inv20Current.lean'], cwd=work, env=env, text=True)
    print(output, end='')
    seen = set()
    for line in output.splitlines():
        match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in THEOREMS and not (axioms and set(axioms.split(', ')) - ALLOWED),
                f'Unexpected axiom report: {line}')
        seen.add(name)
    require(seen == THEOREMS, f'Missing axiom reports: {THEOREMS - seen}')


def main():
    solc, lean = sys.argv[1:3]
    check_catalogue()
    sources = main_compiler_sources(REPO / 'solidity')
    compiled = compile_sources(solc, sources)
    digests = pins(closure(compiled))
    if '--write-pins' in sys.argv:
        (HERE / 'sources.sha256').write_text(''.join(f'{d}  {p}\n' for p, d in sorted(digests.items())))
    expected = dict(reversed(line.split('  ', 1)) for line in (HERE / 'sources.sha256').read_text().splitlines())
    require(expected == digests, 'Solidity closure differs from sources.sha256 (main 4e35331bcc)')
    for path in digests:
        require(run(['git', 'show', f'{BASELINE}:{path}'], cwd=REPO) == (REPO / path).read_bytes(),
                f'{path} differs from main {BASELINE[:10]}')
    constants = bind(sources, compiled)
    print(f'PASS: INV-20 catalogue and {len(digests)} Solidity sources at {BASELINE[:10]}, closing, '
          'reporting and choice-window statements bound')
    lean_check(lean, constants)
    print('PASS: INV-20 current closing proof')


if __name__ == '__main__':
    main()
