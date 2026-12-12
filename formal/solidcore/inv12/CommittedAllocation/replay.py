"""Rebuild the committed allocation proof from the pinned Git archive."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASE = '20b89dd32a7ea763ceaf71ad7c4e92277aaf2b48'
PREFIX = 'solidity/contracts/statoblast/'
COORDINATOR = PREFIX + 'SecurityPoolForkCoordinator.sol'
AUCTION = PREFIX + 'SecurityPoolRepairAuction.sol'


def archive(repo):
    data = subprocess.check_output(['git', 'archive', BASE], cwd=REPO)
    subprocess.run(["tar", "-xf", "-", "-C", repo], input=data, check=True)
    PR3.overlay(repo, REPO)
    objects = subprocess.check_output(
        ['git', 'rev-parse', '--path-format=absolute', '--git-path', 'objects'], cwd=REPO, text=True).strip()
    subprocess.run(['git', 'init', '-q', str(repo)], check=True)
    (repo / '.git/objects/info/alternates').write_text(objects + '\n')
    subprocess.run(['git', 'read-tree', BASE], cwd=repo, check=True)


def bind_recovery(formal, solc, tool, require):
    choices = runpy.run_path(str(formal / 'inv12/Choices/check.py'))
    sources = choices['solidity_inputs']()
    settings = {'remappings': [f'@openzeppelin/={choices["OZ"]}'],
                'outputSelection': {'*': {'': ['ast']},
                    COORDINATOR: {'SecurityPoolForkCoordinator': ['storageLayout']}}}
    output = json.loads(tool([solc, '--standard-json', '--no-import-callback'], data=json.dumps(
        {'language': 'Solidity', 'sources': sources, 'settings': settings})))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    layout = output['contracts'][COORDINATOR]['SecurityPoolForkCoordinator']['storageLayout']
    fork, = (field for field in layout['storage'] if field['label'] == 'forks')
    types = layout['types']
    members = {member['label']: (member['slot'], member['offset'], types[member['type']]['label'])
               for member in types[types[fork['type']]['value']]['members']}
    require((fork['slot'], fork['offset'], types[types[fork['type']]['key']]['label']) == ('2', 0, 'uint248')
            and all(members.get(name) == field for name, field in {
                'frozen': ('7', 0, 'bool'), 'recoveryFunded': ('7', 1, 'bool'),
                'migrationPrepared': ('7', 2, 'bool'), 'commitment': ('1', 0, 'uint256'),
                'cash': ('2', 0, 'uint256'), 'assignedCash': ('4', 0, 'uint256'),
                'neutralCash': ('5', 0, 'uint256'),
            }.items()), 'Unexpected coordinator funding layout')
    def statements(path, contract, name):
        definition, = (node for node in output['sources'][path]['ast']['nodes']
                       if node.get('name') == contract)
        function, = (node for node in definition['nodes'] if node.get('name') == name)
        return function['body']['statements']

    def fragment(node, path=COORDINATOR):
        start, length, _ = map(int, node['src'].split(':'))
        contents = sources[path]['content'].encode()
        return ' '.join(contents[start:start + length].decode().split()).removesuffix(';')

    def body(name):
        return statements(COORDINATOR, 'SecurityPoolForkCoordinator', name)

    recover = body('recoverUnchosenCash')
    require([fragment(node) for node in recover[:3]] == [
        '_freeze(source)',
        "require(block.timestamp >= zoltar.getForkChoiceDeadline(source), 'Fork choices still open')",
        'SecurityPoolSettlementBook.Question memory question = _recoveryQuestion(source, questionId)',
    ], 'Unexpected recovery prefix')
    row, _, funding, *_ = body('_recoveryQuestion')
    require(fragment(row) == 'Fork storage fork = forks[source]' and
            fragment(funding['condition']) == '!fork.recoveryFunded' and
            [fragment(node) for node in funding['trueBody']['statements']] == [
                'fork.recoveryFunded = true',
                'fork.neutralCash = fork.cash - fork.assignedCash',
                'if (fork.neutralCash != 0) settlement.withdrawForkRecoveryCash(source, fork.neutralCash)',
            ], 'Unexpected first funding write')


    require([fragment(node) for node in body('startBranch')] == [
        '_freeze(parent)', 'child = _prepare(parent, outcome)', '_start(child)',
    ], 'Unexpected branch start path')
    require([fragment(node) for node in body('_prepare')[:3]] == [
        'child = zoltar.getChildUniverseId(parent, outcome)',
        'Branch storage branch = branches[child]',
        'if (branch.prepared) return child',
    ], 'Unexpected prepared child reuse')
    require([fragment(node) for node in body('_start')[:3]] == [
        'Branch storage branch = branches[child]',
        'if (branch.started) return',
        "require(block.timestamp >= zoltar.getForkChoiceDeadline(branch.parent), 'Fork choices still open')",
    ], 'Unexpected branch start guards')
    require([fragment(node) for node in body('_finalize')[:6]] == [
        'Branch storage branch = branches[child]',
        "require(branch.prepared, 'Fork branch unknown')",
        'if (branch.ready) return',
        '_start(child)',
        "require(block.timestamp >= zoltar.getForkRecapitalizationDeadline(branch.parent), 'Fork activation window still open')",
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch)',
    ], 'Unexpected branch finalization path')

    def auction_body(name):
        return [fragment(node, AUCTION) for node in statements(AUCTION, 'SecurityPoolRepairAuction', name)]

    opened = auction_body('open')
    require(opened[:4] == [
        "require(!opened && block.timestamp < closesAt, 'Collateral repair auction opening unavailable')",
        "require(closesAt - block.timestamp >= 1 days, 'Collateral repair auction requires one day of bidding')",
        "require(zoltar.getForkTime(universeId) == 0, 'Collateral repair auction universe forked')",
        "require(targetLots != 0 && inventoryAttoRep != 0, 'Collateral repair auction has no saleable lots')",
    ] and opened[-4:-1] == [
        "require(_fundedQuote(feed, block.timestamp, REQUIRE_FRESH_QUOTE), 'Collateral repair auction quote does not cover final lots')",
        'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid)',
        'opened = true',
    ], 'Unexpected auction opening guards or engine start')
    require(auction_body('_fundedQuote') == [
        'uint256 settled = feed.lastSettlementTimestamp()',
        'return settled != 0 && settled <= atTime && (!requireFresh || feed.priceValidUntil() > atTime) && '
        'feed.acceptedExposureLimitAttoEth() >= securityPool.oracleExposure(universeId) && '
        'feed.acceptedRepExposureLimitAttoRep() >= inventoryAttoRep',
    ], 'Unexpected funded quote guards')
    require(auction_body('submitBid')[-3:] == [
        'Collateral.pull(collateralToken, msg.sender, address(engine), lots * lotAttoEth)',
        'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot)',
        'capital.registerRepairAuctionBidder(msg.sender)',
    ], 'Unexpected bid funding and registration path')

    def contains(contract, name, *clauses):
        path = PREFIX + contract + '.sol'
        parts = ' '.join(fragment(node, path) for node in statements(path, contract, name))
        for clause in clauses:
            _, found, parts = parts.partition(clause)
            require(found, f'Unexpected {contract}.{name} binding: {clause}')

    index = 'SecurityPoolCommitmentIndex'
    tree = 'SecurityPoolCommitmentTree'
    for contract, counter, width in ((index, 'lastPositionId', 'uint96'), (tree, 'lastNode', 'uint256')):
        definition, = (node for node in output['sources'][PREFIX + contract + '.sol']['ast']['nodes']
                       if node.get('name') == contract)
        field, = (node for node in definition['nodes'] if node.get('name') == counter)
        require(field['stateVariable'] and field['typeDescriptions']['typeString'] == width
                and field.get('value') is None, f'Unexpected fresh allocator field {counter}')

    contains('SecurityPool', 'prepareForkChild', '_createCapital(child).beginForkImport()')
    contains('SecurityPool', '_createCapital',
             'capital.initialize(deployers.commitments.create(address(capital))')
    deployer = 'SecurityPoolCommitmentIndexDeployer'
    path = PREFIX + 'SecurityPoolModuleDeployers.sol'
    require([fragment(node, path) for node in statements(path, deployer, 'create')] == [
        'index = SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(authority)))',
        'index.initialize()',
    ], 'Unexpected commitment index clone initialization')
    contains('SecurityPoolCapitalLifecycleDelegate', 'beginForkImport', 'commitmentIndex.initCohorts(1, 2)')
    contains(index, 'initCohorts', 'nextBatch == 1 && lastPositionId == 0',
             'currentBatch = currentId', 'nextBatch = nextId', 'importsOpen = true')
    contains('SecurityPoolForkCoordinator', '_settleBranchRepairAuction', 'result = repairAuction.finalize()',
             'if (result.filledLots != 0)',
             'securityPool.capitalLedger(child).installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth())')
    contains('SecurityPoolCapitalLedger', 'installRepairAuctionCohort',
             'abi.encodeCall(repairAuctionDelegate.install, (adapter, lots, repPerLot, commitmentPerLot))')
    contains('SecurityPoolCapitalRepairAuctionDelegate', 'install',
             'uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)',
             'positionId: id', 'emit RepairAuctionCohortInstalled(adapter, id, lots, repPerLot, commitmentPerLot)')
    contains(index, 'importPosition', 'return _create(owner, batch, rep, commitment, maxHealthyPrice, remainingCommitment, order)')
    contains(index, 'create', 'return _create(owner, 0, rep, commitment, maxHealthyPrice, 0, 0)')
    contains(index, '_create', 'lastPositionId != type(uint96).max', 'id = ++lastPositionId',
             'uint256 node = ++lastNode', 'positionId: id', 'positions[id] = Position({owner: owner, batch: batch, node: node',
             '_insert(batch, node)')
    contains(tree, '_insert', 'uint256 cursor = roots[batch]', 'if (cursor == 0)',
             'roots[batch] = leafId', 'return;', 'uint256 branch = ++lastNode')
    contains('SecurityPoolCapitalLifecycleDelegate', 'authorize',
             'id = owner.positionId', 'if (id == 0)',
             'id = commitmentIndex.create(_capitalOwner(), rep, commitment, maxPrice)', 'owner.positionId = id')
    contains(index, 'requestRetirement', '_detach(0, position.node)', 'position.batch = nextBatch',
             '_assignRetirementOrder(id)', '_insert(nextBatch, position.node)')
    contains(index, 'retire', '_promote()', '_detach(position.batch, position.node)',
             'if (leaf.retainedCommitment == 0)', 'leaf.retired = true')
    contains('SecurityPoolCapitalRepairAuctionDelegate', 'materializeBid',
             'commitmentIndex.claim(cohort.positionId)', 'uint96 id = account.positionId',
             'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
             'account.positionId = id', 'return id')

    contains('SecurityPoolForkCoordinator', 'prepareBranch',
             '_freeze(parent)', 'return _prepare(parent, outcome)')
    contains('SecurityPoolForkCoordinator', '_freeze',
             '(fork.cash, fork.units) = securityPool.settlement().sealUniverse',
             'fork.backing = capital.frozenBackingAttoRep()',
             'fork.commitment = capital.frozenCommitmentAttoEth()')
    contains('SecurityPoolForkCoordinator', '_start',
             'uint256 migratingPrincipalAttoRep = _prepareSourceMigration(branch.parent, fork)',
             'uint256 inventoryAttoRep = migratingPrincipalAttoRep - branch.chosenBacking',
             '_createBranchRepairAuctionIfNeeded(child, branch, fork, token, inventoryAttoRep)')
    contains('SecurityPoolForkCoordinator', '_prepareSourceMigration',
             'migratingPrincipalAttoRep = fork.backing')
    contains('SecurityPoolForkCoordinator', '_createBranchRepairAuctionIfNeeded',
             'settlement.ledger().requiredForkCash(settlement.bookIds(branch.parent))',
             'uint256 settlementShortfallAttoEth = targetCash - branch.parentCash',
             'fork.units != 0 && settlementShortfallAttoEth >= securityPool.minimumCommitmentAttoEth()')
    contains('SecurityPoolForkCoordinator', 'isPriceReportingOpen',
             'if (zoltar.getForkTime(universeId) != 0) return false',
             'if (clocks[universeId].ready) return true',
             'return branch.started && block.timestamp < zoltar.getForkRecapitalizationDeadline(branch.parent)')
    contains('SecurityPoolForkCoordinator', 'repairAuctionExposure',
             'if (!branch.started || branch.ready) return (0, 0)',
             'branch.chosenCommitment + repairAuction.targetLots() * repairAuction.lotAttoEth()',
             'repairAuction.inventoryAttoRep()')
    contains('SecurityPoolRepairAuction', '_coveringLots',
             'lot = Math.max(minimumLot, Math.ceilDiv(shortfall, requestedLots))',
             'lots = Math.ceilDiv(shortfall, lot)')
    contains('SecurityPool', 'oracleExposure',
             'capitalLedger[universeId].totals()',
             'repairAuctionExposure(universeId)',
             'Math.max(Math.max(commitment, repairAuctionCommitment), capitalLedger[universeId].demandAttoEth())')
    contains('SecurityPool', 'oracleRepExposure',
             'repairAuctionExposure(universeId)',
             '(uint256 pledged, , ) = capitalLedger[universeId].totals()', 'rep += pledged')
    contains('SecurityPool', 'onSharedPriceAccepted',
             'factory.sharedPriceFeeds(address(this), universeId)',
             'capitalLedger[universeId].acceptPrice(price, validUntil)')
    contains('SharedPoolPriceFeed', '_validateSettledReport',
             'isPriceReportingOpen(universeId())',
             'numReports == 0 || !_isProfitableForExposure(amount1, aggregateExposureAttoEth())',
             'amount2 < minimumToken2ReportAttoRep()',
             'priceTimestamp = uint256(finalReportTimestamp) + settlementTime',
             '!_isFreshPriceTimestamp(priceTimestamp)',
             'price = Math.mulDiv(amount2, SecurityPoolUtils.PRICE_PRECISION, amount1)')
    contains('SharedPoolPriceFeed', '_completeReport',
             'acceptedExposureLimitAttoEth = (amount1 - minimumReportCollateral) * OPEN_INTEREST_DIVIDER',
             'acceptedRepExposureLimitAttoRep = amount2 * OPEN_INTEREST_DIVIDER',
             '.onSharedPriceAccepted(universeId(), candidatePrice, uint48(priceTimestamp + validForSeconds))')
    contains('SharedPoolPriceFeed', '_isProfitableForExposure',
             'minimumReportCollateral + Math.ceilDiv(exposure, OPEN_INTEREST_DIVIDER)')
    contains('SharedPoolPriceFeed', 'minimumToken2ReportAttoRep',
             'oracleRepExposure(universeId()), OPEN_INTEREST_DIVIDER')
    contains('SecurityPoolCapitalLedger', 'acceptPrice',
             'priceFeed(universeId())',
             'abi.encodeCall(lifecycleDelegate.acceptPrice, (feed, price, validUntil))')
    contains('SecurityPoolCapitalLifecycleDelegate', 'acceptPrice',
             'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty)',
             'priceValidUntil = validUntil')
    contains('SecurityPoolCapitalLifecycleDelegate', 'authorize',
             'owner.freeAttoRep + oldRep',
             'rep >= _requiredRep(commitment, health, multiplier)',
             'maximumHealthyPriceOf(rep, commitment, multiplier)',
             'commitmentIndex.create(_capitalOwner(), rep, commitment, maxPrice)',
             'feed.validateExposure()')
    contains('SecurityPoolCommitmentIndex', 'create',
             '_create(owner, 0, rep, commitment, maxHealthyPrice, 0, 0)')
    contains('SecurityPoolCommitmentIndex', 'eligibleActiveCommitment',
             '_eligibleAmount(roots[0], acceptedPrice, false)')
    contains('SecurityPoolCommitmentTree', '_eligibleAmount',
             'if (node.price >= price) return amount + (retained ? node.retainedCommitment : node.commitment)')
    contains('SecurityPoolServices', 'purchase',
             'quoteHelper.purchaseQuote(universeId, questionId, cash)',
             'Collateral.pull(collateral, trader, address(root.settlement()), cash)',
             'cash <= quoteHelper.availableMintCapacity(universeId)',
             'currentPurchase = Purchase(address(pool), cash)',
             'pool.createCompleteSet(cash, recipient, minimumShares, fee)')
    contains('SecurityPoolPurchase', 'purchaseQuote',
             'quoteMintPrincipal(engine.bookIds(universeId), questionId, cash)',
             'Math.max(root.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal), root.annualFeeBps(), root.purchaseFeePeriod()))')
    contains('SecurityPoolPurchase', '_periodFee',
             'Math.mulDiv(principal, annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil)')
    contains('SecurityPoolPurchase', 'availableMintCapacity',
             '!IPurchaseForkReadiness(coordinator).isReady(universeId)',
             'capital.zoltar().getForkTime(universeId) != 0 || !capital.isPriceValid()',
             '!book.isCashFunded(bookId)',
             'capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice())',
             'return active > demand ? active - demand : 0')
    contains('SecurityPool', 'mintQuestionSettlement',
             '_pool(msg.sender)', 'services.mintQuestionSettlement(pool, cash)')
    contains('SecurityPoolServices', 'mintQuestionSettlement',
             'cash != 0 && cash == active.cash',
             'capital.setDemand(capital.demandAttoEth() + cash)',
             'root.settlement().mint(address(pool), cash, root.securityPoolTime(universeId))')
    contains('SecurityPoolCapitalLedger', 'setDemand',
             '_requireOpen()', '_checkpointAccounting()', '_requireFresh()',
             'demand <= commitmentIndex.eligibleActiveCommitment(conservativePrice)', 'demandAttoEth = demand')
    contains('SecurityPoolSettlement', 'mint',
             '_question(pool)', 'ledger.mint(bookId, source.questionId, cash, timestamp)')
    contains('SecurityPoolSettlementBook', 'createBook', 'FundingTarget(1, 1)')
    contains('SecurityPoolSettlementBook', 'mint',
             '_quoteMint(bookId, questionId, cashAttoEth)', 'outcomeShares > 0',
             'book.cashAttoEth += cashAttoEth', 'book.units += creditedUnits')
    contains('SecurityPoolSettlementPricing', '_quoteMint',
             'isCashFunded(bookId)', 'frozenBookId == 0 && state.finalAfter == 0',
             '_mintUnits(bookId, book, cashAttoEth)', 'state.outcomeSupplyAttoShares == 0',
             'return (cashAttoEth, state, addedUnits)')
    contains('SecurityPoolSettlementPricing', '_mintUnits',
             'cash < AMOUNT_BOUND - book.cashAttoEth',
             'SettlementMath.mintUnits(cash, book.units, _netCash(bookId, book))',
             'added < AMOUNT_BOUND - book.units')
    contains('SecurityPoolSettlementMath', 'mintUnits', 'if (units == 0) return cash * SCALE')
    scale, = (node for node in output['sources'][PREFIX + 'SecurityPoolSettlementMath.sol']['ast']['nodes']
              if node.get('name') == 'SecurityPoolSettlementMath')
    scale, = (node for node in scale['nodes'] if node.get('name') == 'SCALE')
    require(scale['value']['value'] == '1e9', 'Unexpected settlement unit scale')
    contains('SecurityPoolSettlement', 'sealUniverse',
             'ledger.sealForFork(bookId, timestamp)',
             'cashAttoEth = _collectFees(bookId).demandAttoEth', 'units = ledger.scaledUnits(bookId)')
    contains('SecurityPoolSettlementPricing', 'requiredForkCash',
             '_childTarget(bookId, book)', 'SettlementMath.requiredCash(book.units, target.numerator, target.denominator, 0)')
    contains('SecurityPoolSettlementPricing', '_childTarget',
             'book.units != 0 && isCashFunded(bookId)', 'FundingTarget(book.cashAttoEth * UNIT_SCALE, book.units)')
    contains('SecurityPoolSettlementMath', 'requiredCash',
             'Math.ceilDiv(Math.mulDiv(units, numerator, denominator, Math.Rounding.Ceil) + remainder, SCALE)')

PCQ = {'propext', 'Classical.choice', 'Quot.sound'}
AXIOMS = {
    'CommittedAllocation': {'Stream.inventory': PCQ, 'Stream.writes': {'propext'}, 'recoveryOperands': {'propext'}, 'firstRecovery': PCQ},
    'Fixtures': {
        'Fixtures.installedPosition': PCQ,
        'Fixtures.schedule': set(),
        'Fixtures.reportWrites': PCQ,
        'Fixtures.parentFunding': {'propext'},
        'Fixtures.parentFinalization': PCQ,
        'Fixtures.auctionGuards': PCQ,
        'Fixtures.auctionRegistration': {'propext'},
        'Fixtures.earlierCommitDisqualifies': PCQ,
        'Fixtures.fullAllocation': PCQ,
        'Fixtures.partialAllocation': PCQ,
    },
}


def audit(module, output):
    pattern = r"'Inv12\.CommittedAllocation\.([\w.]+)' (?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)"
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    if len(matches) != len(found) or found != AXIOMS[module] or re.sub(pattern, '', output).strip():
        raise SystemExit(f'Unexpected exact axiom reports for {module}:\n{output}')
    print(output, end='', flush=True)


def audit_first_funding(formal, output):
    first = runpy.run_path(str(formal / 'inv12/FirstFunding/replay.py'))
    checker = runpy.run_path(str(formal / 'inv12/RecoveryBoundary/replay.py'))['audit']
    with patch.dict(checker.__globals__, {
        'THEOREMS': first['REPORTS']['FirstFunding'], 'NAMESPACE': 'Inv12.FirstFunding'
    }):
        checker(output)
    print(output, end='', flush=True)


def replay(repo, work, lean, solc, solidcore):
    formal = repo / 'formal/solidcore'
    choice = runpy.run_path(str(formal / 'inv11/ChoiceWrites/replay.py'))
    pending = runpy.run_path(str(formal / 'inv12/PendingHistory/replay.py'))
    freeze, export = choice['FREEZE'], choice['EXPORT']
    tool, require = choice['tool'], choice['require']
    require('version 4.36.0,' in tool([lean, '--version']), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in tool([solc, '--version']), 'Expected native solc 0.8.35')
    (work / 'ChoiceSource.lean').write_text(choice['lower'](solc))
    pending['bind'](solc)
    bind_recovery(formal, solc, tool, require)
    export['bind_export'](solc)
    freeze['bind'](solc, work)
    prove = freeze['prove']
    with patch.dict(prove.__globals__, {'AXIOMS': {
        name: freeze['AXIOMS'][name] for name in ('Cohort', 'FreezeInventory')
    }}):
        prove(lean, solc, solidcore, work)
    paths = [work, work / 'delivery', solidcore / '.lake/build/lib/lean',
             *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, paths)))
    env.pop('LEAN_SRC_PATH', None)
    journal_keys = runpy.run_path(str(formal / 'inv11/JournalKeys/replay.py'))
    (work / 'Inv29.lean').write_bytes((formal / 'inv29/Inv29.lean').read_bytes())
    tool([lean, '-DwarningAsError=true', '-o', 'Inv29.olean', 'Inv29.lean'], cwd=work, env=env)
    for module, source, check in (
        ('FirstFunding', formal / 'inv12/FirstFunding', lambda _, out: audit_first_funding(formal, out)),
        ('ExportInventory', formal / 'inv12/ExportInventory', export['audit']),
        ('PendingHistory', formal / 'inv12/PendingHistory', pending['audit']),
        ('JournalKeys', formal / 'inv11/JournalKeys', journal_keys['audit']),
        ('ChoiceMachine', formal / 'inv11/ChoiceWrites', choice['audit']),
        ('ChoiceSource', work, choice['audit']),
        ('ChoiceWrites', formal / 'inv11/ChoiceWrites', choice['audit']),
        *((name, HERE, audit) for name in AXIOMS),
    ):
        src = work / f'{module}.lean'
        if source != work:
            src.write_bytes((source / src.name).read_bytes())
        check(module, tool([lean, '-DwarningAsError=true', '-o', f'{module}.olean', src.name],
                           cwd=work, env=env))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv12-committed-allocation-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        archive(repo)
        replay(repo, work, args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve())
    print('INV-12 committed allocation replay passed')


if __name__ == '__main__':
    main()
