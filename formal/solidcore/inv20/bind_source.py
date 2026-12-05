"""Typecheck the pinned source and emit the reviewed INV-20 projection."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

BASELINE = '7c5ca6df326927b85d51dfdb025da728bef215b7'
VENDOR = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
CORE = 'contracts/'
POOL = CORE + 'statoblast/'
ADAPTER = POOL + 'SecurityPoolRepairAuction.sol'
COORDINATOR = POOL + 'SecurityPoolForkCoordinator.sol'
ZOLTAR = CORE + 'Zoltar.sol'
FEED = POOL + 'SharedPoolPriceFeed.sol'
ORACLE = POOL + 'openOracle/OpenOracle.sol'
FACTORY = POOL + 'factories/SecurityPoolFactory.sol'
ESCROW = POOL + 'SharedPoolReportEscrow.sol'
ROOT = POOL + 'SecurityPool.sol'
ENGINE = POOL + 'SecurityPoolUniformPriceRepairAuction.sol'

# Each fragment is matched in order inside the typed function body, without
# consuming comments. The Git pin covers the omitted code and dependencies.
ANCHORS = {
    (COORDINATOR, 'finalizeBranch'): ['_finalize(child);'],
    (COORDINATOR, 'ensureReady'): ['_finalize(child);'],
    (ZOLTAR, 'deployChild'): [
        'require(universe.forkTime != 0,', 'uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);',
        'forkTime: 0,', 'parentUniverseId: universeId',
    ],
    (ZOLTAR, 'getForkTime'): ['return universes[universeId].forkTime;'],
    (ZOLTAR, 'getForkChoiceDeadline'): ['return forkTime == 0 ? 0 : forkTime + Constants.FORK_CHOICE_TIME;'],
    (ZOLTAR, 'getForkRecapitalizationDeadline'): [
        'uint256 choiceDeadline = getForkChoiceDeadline(universeId);',
        'return choiceDeadline == 0 ? 0 : choiceDeadline + Constants.FORK_RECAPITALIZATION_TIME;',
    ],
    (ZOLTAR, 'getEarliestForkTime'): [
        'if (universeId == 0) return 0;', "require(address(universes[universeId].reputationToken) != address(0),",
        'return getForkRecapitalizationDeadline(universes[universeId].parentUniverseId) + Constants.FORK_RESPONSE_TIME;',
    ],
    (ZOLTAR, 'forkUniverse'): [
        'require(universe.forkTime == 0,', 'require(block.timestamp >= getEarliestForkTime(universeId),',
        'universe.forkTime = block.timestamp;',
    ],
    (COORDINATOR, 'choose'): [
        'require(block.timestamp < zoltar.getForkChoiceDeadline(source),',
        'branch.chosenCommitment += commitment;', 'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);',
    ],
    (ROOT, 'prepareForkChild'): [
        'uint248 child = zoltar.getChildUniverseId(parent, outcome);',
        'zoltar.deployChild(parent, outcome);', '_createCapital(child).beginForkImport();',
    ],
    (COORDINATOR, '_prepare'): [
        'child = zoltar.getChildUniverseId(parent, outcome);', 'ready: false',
        'securityPool.prepareForkChild(parent, outcome);', 'branch.parent = parent;',
    ],
    (COORDINATOR, '_start'): [
        'if (branch.started) return;', 'require(block.timestamp >= zoltar.getForkChoiceDeadline(branch.parent),',
        'branch.started = true;', '_createBranchRepairAuctionIfNeeded(child, branch, fork, token, inventoryAttoRep)',
    ],
    (COORDINATOR, '_createBranchRepairAuctionIfNeeded'): [
        '.create(address(this), address(securityPool), child, zoltar.getForkRecapitalizationDeadline(branch.parent), inventoryAttoRep, settlementShortfallAttoEth)',
        'branch.repairAuction = repairAuction;',
    ],
    (COORDINATOR, '_finalize'): [
        'if (branch.ready) return;', '_start(child);',
        'require(block.timestamp >= zoltar.getForkRecapitalizationDeadline(branch.parent),',
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch);',
        'branch.ready = true;', 'clocks[child].ready = true;',
    ],
    (COORDINATOR, '_settleBranchRepairAuction'): [
        'SecurityPoolRepairAuction repairAuction = branch.repairAuction;',
        'SecurityPoolUniformPriceRepairAuction.Clearing memory result = repairAuction.finalize();',
    ],
    (COORDINATOR, 'isPriceReportingOpen'): [
        'if (zoltar.getForkTime(universeId) != 0) return false;',
        'if (clocks[universeId].ready) return true;',
        'return branch.started && block.timestamp < zoltar.getForkRecapitalizationDeadline(branch.parent);',
    ],
    (COORDINATOR, 'repairAuctionExposure'): [
        'if (!branch.started || branch.ready) return (0, 0);',
        'branch.chosenCommitment + repairAuction.targetLots() * repairAuction.lotAttoEth(),',
        'repairAuction.inventoryAttoRep()',
    ],
    (ROOT, 'oracleExposure'): [
        'capitalLedger[universeId].totals();',
        '.repairAuctionExposure(universeId);',
        'return Math.max(Math.max(commitment, repairAuctionCommitment), capitalLedger[universeId].demandAttoEth());',
    ],
    (ROOT, 'priceFeed'): ['return factory.sharedPriceFeeds(address(this), universeId);'],
    (ROOT, 'isPriceReportingOpen'): ['return ISecurityPoolForkCoordinator(forkController).isPriceReportingOpen(universeId);'],
    (FACTORY, '_getOrCreateSharedPriceFeed'): [
        'sharedPriceFeeds[securityPool][universeId]', 'if (address(feed) == address(0))',
        'deploySharedPoolPriceFeed(openOracle, securityPoolPriorityFees[securityPool], securityPool, universeId,',
        'sharedPriceFeeds[securityPool][universeId] = address(feed);',
    ],
    (ADAPTER, ''): [
        'forkAuthority = authority;', 'universeId = child;', 'closesAt = deadline;', 'inventoryAttoRep = inventory;',
    ],
    (ADAPTER, 'create'): ['return _deploy(abi.encode(authority, securityPool, child, close, inventory, shortfall));'],
    (ADAPTER, 'open'): [
        "require(!opened && block.timestamp < closesAt,",
        'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid);',
        'opened = true;',
    ],
    (ENGINE, 'submitBid'): ["require(block.timestamp < closesAt,"],
    (ENGINE, 'previewFinalization'): ['if (maximumFilledLots == 0) return result;'],
    (ADAPTER, 'finalize'): [
        'require(msg.sender == forkAuthority,', 'require(!finalized && block.timestamp >= closesAt,',
        'finalized = true;', 'if (opened)', 'securityPool.priceFeed(universeId)', 'zoltar.getForkTime(universeId)',
        'bool eligible = (forkTime == 0 || forkTime > closesAt) && _fundedQuote(feed, closesAt, ALLOW_EXPIRED_QUOTE) && closesAt - feed.lastSettlementTimestamp() <= 1 days;',
        'if (eligible) (, floorAttoRepPerLot) = _lotFloor(feed.conservativePrice());',
        'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);',
        'else engine.finalizeUnopened();',
    ],
    (ADAPTER, '_fundedQuote'): [
        'uint256 settled = feed.lastSettlementTimestamp();',
        'return settled != 0 && settled <= atTime && (!requireFresh || feed.priceValidUntil() > atTime) && feed.acceptedExposureLimitAttoEth() >= securityPool.oracleExposure(universeId) && feed.acceptedRepExposureLimitAttoRep() >= inventoryAttoRep;',
    ],
    (FEED, '_createReportEscrow'): [
        'parameters.settlementTime = settlementTime;', 'OPEN_ORACLE_FLAG_STORE_ALL | OPEN_ORACLE_FLAG_TRACK_DISPUTES | OPEN_ORACLE_FLAG_TIME_TYPE',
        'escrow.start{value: bounty}(parameters);',
    ],
    (ESCROW, 'start'): ['require(msg.sender == feed && reportId == 0,', 'openOracle.report{value: msg.value}(parameters,'],
    (ORACLE, 'report'): [
        'bool timeType = _hasFlag(params.flags, FLAG_TIME_TYPE);',
        'uint48 reportTimestamp = timeType ? uint48(block.timestamp) : blockNumber;',
        'if (_hasFlag(params.flags, FLAG_STORE_ALL))', 'storedGame[reportId] = staged;',
    ],
    (ORACLE, 'dispute'): [
        'uint48 currentTime = timeType ? uint48(block.timestamp) : blockNumber;',
        'oracle.reportTimestamp = currentTime;',
        'if (_hasFlag(oracle.flags, FLAG_STORE_ALL))', 'stored.reportTimestamp = currentTime;',
    ],
    (ORACLE, 'settle'): [
        'uint256 reportTimestamp = oracle.reportTimestamp;', 'bool timeType = _hasFlag(oracle.flags, FLAG_TIME_TYPE);',
        'uint256 currentTime = timeType ? block.timestamp : _getBlockNumber();',
        'if (currentTime < reportTimestamp + settlementTime) revert Errors.SettleTooEarly();',
        'oracle.settlementTimestamp = uint48(currentTime);',
        'if (_hasFlag(oracle.flags, FLAG_STORE_ALL)) storedGame[reportId] = oracle;',
        'CALLBACK_SELECTOR, reportId, currentAmount1, currentAmount2,',
    ],
    (ESCROW, 'openOracleCallback'): [
        'require(msg.sender == address(openOracle) && id == reportId,',
        'ISharedReportReceiver(feed).settleReport(id, amount1, amount2);',
    ],
    (FEED, 'settleReport'): [
        'require(address(candidate.escrow) == msg.sender,', '_completeReport(reportId, amount1, amount2, candidate);',
    ],
    (FEED, 'recoverReport'): [
        'IStoredOpenOracleGame(address(openOracle)).storedGame(reportId);',
        "require(settlementTimestamp != 0, 'Report not settled');",
        'require(_completeReport(reportId, amount1, amount2, candidate),',
    ],
    (FEED, '_validateSettledReport'): [
        'if (!ISharedPoolSecurityPoolPriceCheckpoint(securityPool).isPriceReportingOpen(universeId()))',
        'uint48 finalReportTimestamp,', 'openOracle.storedGame(reportId);',
        '!_isProfitableForExposure(amount1, aggregateExposureAttoEth())',
        'if (amount2 < minimumToken2ReportAttoRep())',
        'priceTimestamp = uint256(finalReportTimestamp) + settlementTime;',
        'if (priceTimestamp < lastSettlementTimestamp)', 'if (!_isFreshPriceTimestamp(priceTimestamp))',
        'price = Math.mulDiv(amount2, SecurityPoolUtils.PRICE_PRECISION, amount1);',
    ],
    (FEED, '_completeReport'): [
        'bool accepted = bytes(reason).length == 0;', 'block.basefee > candidate.maxSettlementBaseFee',
        'return false;', 'if (accepted)', 'bool canonicalUpdated = priceTimestamp > lastSettlementTimestamp;',
        'if (canonicalUpdated)', 'acceptedExposureLimitAttoEth = (amount1 - minimumReportCollateral) * OPEN_INTEREST_DIVIDER;',
        'acceptedRepExposureLimitAttoRep = amount2 * OPEN_INTEREST_DIVIDER;',
        'lastSettlementTimestamp = priceTimestamp;', 'lastPrice = candidatePrice;',
    ],
    (FEED, 'priceValidUntil'): [
        'return lastSettlementTimestamp == 0 ? 0 : lastSettlementTimestamp + priceValidityWindowSeconds();',
    ],
    (FEED, '_isFreshPriceTimestamp'): [
        'return priceTimestamp != 0 && priceTimestamp + priceValidityWindowSeconds() > block.timestamp;',
    ],
    (FEED, 'conservativePrice'): ['return OraclePriceMath.conservativePrice(lastPrice, targetPriceErrorForDispute);'],
}

PROJECTION = '''
structure Quote where
  time : Nat
  price : Nat
  cashLimit : Nat
  repLimit : Nat
  expiry : Nat

structure Completion where
  reportedAt : Nat
  challenge : Nat
  settledAt : Nat
  window : Nat
  amount1 : Nat
  amount2 : Nat
  minimumCollateral : Nat
  passesOtherChecks : Bool

def observationTime (reported challenge : Nat) : Nat := reported + challenge

def Completion.quote (r : Completion) : Quote :=
  let t := observationTime r.reportedAt r.challenge
  ⟨t, r.amount2 * pricePrecision / r.amount1, (r.amount1 - r.minimumCollateral) * divider,
    r.amount2 * divider, t + r.window⟩

def Completion.accepted (r : Completion) (now : Nat) : Prop :=
  r.passesOtherChecks = true ∧ r.quote.time ≠ 0 ∧ now < r.quote.expiry

def deadline (parent : Nat) : Nat :=
  let choice := if parent = 0 then 0 else parent + choiceTime
  if choice = 0 then 0 else choice + recapTime

def earliest (parent : Nat) : Nat := deadline parent + response

def reportingOpen (close now fork : Nat) (started ready : Bool) : Prop :=
  fork = 0 ∧ (ready = true ∨ (started = true ∧ now < close))

noncomputable def update (close now fork : Nat) (started ready : Bool)
    (q : Quote) (r : Completion) : Quote :=
  open Classical in
  if (reportingOpen close now fork started ready ∧ r.accepted now) ∧ q.time < r.quote.time
  then r.quote else q

def oracleExposure (commitment chosen lots lot demand : Nat) : Nat :=
  max (max commitment (chosen + lots * lot)) demand

def funded (atTime exposure inventory : Nat) (requireFresh : Bool) (q : Quote) : Prop :=
  q.time ≠ 0 ∧ q.time ≤ atTime ∧ (requireFresh = true → q.expiry > atTime) ∧
  exposure ≤ q.cashLimit ∧ inventory ≤ q.repLimit

def eligible (close fork exposure inventory : Nat) (q : Quote) : Prop :=
  (fork = 0 ∨ close < fork) ∧ funded close exposure inventory allowExpired q ∧
  close - q.time ≤ day

-- Some raw price supplies the canonical input to conservativePrice and _lotFloor.
noncomputable def engineRequest (close fork exposure inventory lots : Nat) (q : Quote) :
    Nat × Option Nat :=
  open Classical in
  if eligible close fork exposure inventory q then (lots, some q.price) else (0, none)
'''


def run(args, **kwargs):
    return subprocess.check_output(args, timeout=120, **kwargs)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def load_sources(repo):
    entries = run(['git', 'ls-tree', '-r', '-z', BASELINE, '--', 'solidity/contracts'],
                  cwd=repo).decode().split('\0')
    sources = {}
    pinned = set()
    for entry in filter(None, entries):
        metadata, path = entry.split('\t', 1)
        if not path.endswith('.sol'):
            continue
        _, kind, oid = metadata.split()
        contents = (repo / path).read_bytes()
        header = f'blob {len(contents)}\0'.encode()
        require(kind == 'blob' and hashlib.sha1(header + contents).hexdigest() == oid,
                f'Solidity differs from the baseline: {path}')
        pinned.add(path)
        key = path.removeprefix('solidity/')
        content = contents.decode().replace('\r\n', '\n')
        if key.startswith(POOL + 'openOracle/'):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[key] = {'content': content}
        if key.startswith(VENDOR):
            sources['@openzeppelin/contracts/' + key.removeprefix(VENDOR)] = {'content': content}
    current = {path.relative_to(repo).as_posix() for path in (repo / 'solidity/contracts').rglob('*.sol')}
    require(pinned and current == pinned, 'Solidity source set differs from the baseline')
    return sources


def bind(sources, compiled):
    for (path, name), anchors in ANCHORS.items():
        owner = Path(path).stem if name != 'create' else 'SecurityPoolRepairAuctionDeployer'
        contract, = (node for node in compiled[path]['ast']['nodes']
                     if node['nodeType'] == 'ContractDefinition' and node['name'] == owner)
        function, = (node for node in contract['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == name)
        start, length, _ = map(int, function['body']['src'].split(':'))
        source = sources[path]['content'].encode()[start:start + length].decode()
        source = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())
        for anchor in anchors:
            offset = source.find(anchor)
            require(offset >= 0, f'{owner}.{name}: missing ordered anchor {anchor}')
            source = source[offset + len(anchor):]


def main():
    repo, compiler = sys.argv[1:]
    require('Version: 0.8.35+commit.47b9dedd.' in run([compiler, '--version'], text=True),
            'Expected native solc 0.8.35')
    sources = load_sources(Path(repo))
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(run([compiler, '--standard-json'], input=json.dumps(request), text=True))
    errors = [entry['formattedMessage'] for entry in output.get('errors', []) if entry['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    bind(sources, output['sources'])
    constants = sources[CORE + 'Constants.sol']['content']
    scale = {'days': 86400, 'weeks': 604800}
    print('import Lean\n\nnamespace Inv20')
    for lean_name, sol_name in [('choiceTime', 'CHOICE_TIME'), ('recapTime', 'RECAPITALIZATION_TIME'),
                                ('response', 'RESPONSE_TIME')]:
        size, unit = re.findall(rf'FORK_{sol_name} = (\d+) (days|weeks);', constants)[0]
        print(f'def {lean_name} : Nat := {int(size) * scale[unit]}')
    print(f'def day : Nat := {scale["days"]}')
    allow, = re.findall(r'constant ALLOW_EXPIRED_QUOTE = (true|false);', sources[ADAPTER]['content'])
    print(f'def allowExpired : Bool := {allow}')
    divider, = re.findall(r'OPEN_INTEREST_DIVIDER = (\d+);', sources[FEED]['content'])
    precision, = re.findall(r'PRICE_PRECISION = 1e(\d+);', sources[POOL + 'SecurityPoolUtils.sol']['content'])
    print(f'def divider : Nat := {divider}')
    print(f'def pricePrecision : Nat := {10 ** int(precision)}')
    print(PROJECTION)
    print('end Inv20')


if __name__ == '__main__':
    main()
