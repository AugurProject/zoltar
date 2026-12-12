"""Type-check the pinned Solidity tree and emit the INV-63 Lean projection."""

import hashlib
import json
import posixpath
import re
import subprocess
import sys
from pathlib import Path

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
CLAUSE_SHA256 = 'c8edf5023600e81926e7962442d710eb073327f3be3a403c975091aef48dceec'
ROOT_SOURCES = (
    'contracts/statoblast/SecurityPool.sol',
    'contracts/statoblast/SecurityPoolForkCoordinator.sol',
)
OPENZEPPELIN = '@openzeppelin/contracts/'
VENDOR = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
ORACLE = 'contracts/statoblast/openOracle/'


def run(args, **kwargs):
    return subprocess.check_output(args, **kwargs)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def load_sources(repo):
    git = ['git', '-C', str(repo)]
    entries = run([*git, 'ls-tree', '-r', '-z', BASELINE,
                   '--', 'solidity/contracts']).decode().split('\0')
    pinned = {}
    for entry in filter(None, entries):
        metadata, path = entry.split('\t', 1)
        _, kind, oid = metadata.split()
        if kind == 'blob' and path.endswith('.sol'):
            pinned[path.removeprefix('solidity/')] = oid

    sources = {}
    needed = list(ROOT_SOURCES)
    while needed:
        key = needed.pop()
        if key in sources:
            continue
        physical = key
        if key.startswith(OPENZEPPELIN):
            physical = VENDOR + key.removeprefix(OPENZEPPELIN)
        contents = (repo / 'solidity' / physical).read_bytes()
        header = f'blob {len(contents)}\0'.encode()
        require(hashlib.sha1(header + contents).hexdigest() == pinned.get(physical),
                f'Solidity differs from the baseline: {physical}')
        content = contents.decode().replace('\r\n', '\n')
        # Match the main compiler profile, which compiles OpenOracle's exact 0.8.28
        # pragma and the imported WETH9/Multicall3 0.8.35 pragmas as 0.8.39.
        if physical.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;')
        if physical in ('contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol'):
            content = content.replace('pragma solidity 0.8.35;', 'pragma solidity 0.8.39;')
        sources[key] = content
        for path in re.findall(r"""(?m)^\s*import\b[^;]*?['"]([^'"]+)['"]""", content):
            if path.startswith('.'):
                path = posixpath.normpath(posixpath.join(posixpath.dirname(key), path))
            needed.append(path)
    return sources


def compile_ast(compiler, sources):
    version = run([compiler, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, version)
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': value} for key, value in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(run([compiler, '--standard-json'], input=json.dumps(request), text=True))
    errors = [entry['formattedMessage'] for entry in output.get('errors', [])
              if entry['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output['sources']


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def unique(items, label):
    values = list(items)
    require(len(values) == 1, f'{label}: expected one AST node, found {len(values)}')
    return values[0]


def bind(sources, compiled):
    by_id = {value['id']: key for key, value in compiled.items()}
    contracts = {}
    for key, value in compiled.items():
        if not key.startswith('contracts/statoblast/'):
            continue
        for node in value['ast']['nodes']:
            if node['nodeType'] == 'ContractDefinition':
                contracts[node['name']] = node

    def source(node):
        start, length, file_id = map(int, node['src'].split(':'))
        text = sources[by_id[file_id]].encode()[start:start + length].decode()
        return ' '.join(text.split())

    def member(contract, name, kind='FunctionDefinition'):
        return unique((node for node in contracts[contract]['nodes']
                       if node['nodeType'] == kind and node['name'] == name),
                      f'{contract}.{name}')

    def sequence(contract, name, fragments):
        body = member(contract, name)['body']['statements']
        offset = 0
        for fragment in fragments:
            while offset < len(body) and not source(body[offset]).startswith(fragment):
                offset += 1
            require(offset < len(body), f'{contract}.{name}: missing ordered statement {fragment}')
            offset += 1

    auction = 'SecurityPoolRepairAuction'
    ledger = 'SecurityPoolCapitalLedger'
    claims = 'SecurityPoolCapitalRepairAuctionDelegate'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    coordinator = 'SecurityPoolForkCoordinator'
    index = 'SecurityPoolCommitmentIndex'

    def check_modifier(contract, function, modifier):
        modifiers = member(contract, function)['modifiers']
        require(any(source(node['modifierName']) == modifier for node in modifiers),
                f'{contract}.{function}: missing {modifier}')

    for contract, function, modifier in [
        (auction, 'submitBid', 'nonReentrant'), (auction, 'claimBid', 'onlyCapital'),
        (claims, 'claimBid', 'onlyDelegateCall'),
        (ledger, 'claimRepairAuctionBids', 'nonReentrant'),
        (ledger, 'takeOverRepairAuctionBid', 'nonReentrant'),
        (ledger, 'exportChoice', 'onlyForkAuthority'), (ledger, 'freeze', 'onlyForkAuthority'),
        (claims, 'install', 'onlyDelegateCall'),
        (ledger, 'installRepairAuctionCohort', 'onlyForkAuthority'),
        (ledger, 'finishForkImport', 'onlyForkAuthority'),
        (lifecycle, 'exportChoice', 'onlyDelegateCall'),
        (coordinator, 'choose', 'nonReentrant'),
    ]:
        check_modifier(contract, function, modifier)

    sequence(auction, 'submitBid', [
        "require(opened, 'Auction is not accepting bids')",
        "require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted')",
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: msg.sender, settled: false, claimed: false, lots: lots,',
        'Collateral.pull(collateralToken, msg.sender, address(this), lots * lot)',
        'capital.registerRepairAuctionBidder(msg.sender)',
    ])
    sequence(ledger, 'registerRepairAuctionBidder', [
        "require(msg.sender == address(ISecurityPoolForkCoordinator(forkAuthority).repairAuctions(universeId())), 'Only the repair auction')",
        'owners[bidder].unclaimedRepairAuctionBids += 1',
    ])
    # The coordinator's one-time initialization binds the clone to its universe's ledger.
    sequence(auction, 'initialize', [
        "require(msg.sender == forkAuthority() && lotAttoEth == 0, 'Collateral repair auction initialization unavailable')",
        'ISecurityPool pool = securityPool()',
        'SecurityPoolCapitalLedger ledger = pool.capitalLedger(universeId())',
        'capital = ledger',
    ])
    sequence(auction, 'bidPosition', [
        'Bid storage bid = bids[bidId]',
        'if (!finalized) {',
        'Fill memory fill = previewBid(bidId)',
        'return BidPosition(fill.bidder, fill.filledLots, bid.claimed)',
    ])
    # Before finalization only a settled (excluded) bid has a position, with no filled lots.
    branch = member(auction, 'bidPosition')['body']['statements'][1]['trueBody']
    start, length, file_id = map(int, branch['src'].split(':'))
    open_branch = re.sub(r'//[^\n]*', '', sources[by_id[file_id]].encode()[start:start + length].decode())
    require(' '.join(open_branch.split()) == "{ require(bid.settled, 'Auction has not been finalized'); return BidPosition(bid.bidder, 0, bid.claimed); }",
            'Unexpected open-auction bid position')
    sequence(auction, 'previewBid', [
        'Bid storage bid = bids[bidId]',
        'fill.bidder = bid.bidder',
    ])
    sequence(auction, 'claimBid', [
        'position = bidPosition(bidId)',
        'if (position.claimed) return position',
        'bids[bidId].claimed = true',
        'uint256 filledLots = position.filledLots',
        'if (filledLots == 0) return position',
    ])
    sequence(claims, 'claimBid', [
        "require(!importing, 'Auction capital unavailable')",
        'ISecurityPoolRepairAuctionCapital auction = _repairAuction(forkAuthority, universeId())',
        'ISecurityPoolRepairAuctionCapital.BidPosition memory bid = auction.claimBid(bidId)',
        'address bidder = bid.bidder',
        "require(bidder != address(0), 'Auction bid missing')",
        'OwnerState storage state = owners[bidder]',
        'Owner storage account = state.account',
        'if (bid.claimed) return account.positionId',
        'state.unclaimedRepairAuctionBids -= 1',
        'if (bid.filledLots == 0) return account.positionId',
        'RepairAuctionCohort storage cohort = repairAuctionCohort',
        '_settleOwner(bidder)',
        '(, uint256 addedEth, ) = commitmentIndex.claim(cohort.positionId)',
        'uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE',
        'uint256 principal = bid.filledLots * cohort.repPerLot',
        'uint256 commitment = bid.filledLots * cohort.commitmentPerLot',
        'cohort.remainingLots -= bid.filledLots',
        'uint96 id = account.positionId',
        'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
        'account.positionId = id',
    ])
    sequence(index, 'moveRepairAuctionShare', [
        '_touch(id)',
        "require(source.batch == 0 && !from.retired && from.commitment != 0, 'Auction position is not active')",
        "require(rep != 0 && rep <= from.rep && commitment != 0 && commitment <= from.commitment, 'Invalid auction commitment split')",
        "require(Math.mulDiv(from.rep, commitment, from.commitment) == rep && mulmod(from.rep, commitment, from.commitment) == 0, 'Auction split must be proportional')",
        '_detach(0, source.node)',
        'from.rep -= rep', 'from.commitment -= commitment',
        'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
        'return receiverId',
    ])
    move = source(member(index, 'moveRepairAuctionShare')['body'])
    require('to.rep += rep; to.commitment += commitment;' in move, 'Missing winning merge')
    sequence(index, '_create', [
        'id = ++lastPositionId',
        'positions[id] = Position({owner: owner,',
    ])
    sequence(ledger, 'initialize', [
        "require(address(commitmentIndex) == address(0), 'Capital already initialized')",
        'commitmentIndex = index', 'forkAuthority = coordinator',
    ])
    sequence(ledger, 'claimRepairAuctionBids', [
        '_checkpointAccounting()',
        'positionIds = new uint96[](bidIds.length)',
        'for (uint256 slot = 0; slot < bidIds.length; slot++) positionIds[slot] = '
        '_claimRepairAuctionBid(bidIds[slot])',
    ])
    require(len(member(ledger, 'claimRepairAuctionBids')['body']['statements']) == 3,
            'Batch wrapper must checkpoint exactly once before iterating')
    sequence(ledger, 'takeOverRepairAuctionBid', [
        'uint96 id = _claimRepairAuctionBid(bidId)',
        'return _takeOver(id, commitment, minimumTakeoverReward, maximumOwnRep, bounds, ENFORCE_TAKEOVER_BOUNDS)',
    ])
    sequence(ledger, '_claimRepairAuctionBid', [
        'return abi.decode(DelegateCall.invoke(address(repairAuctionDelegate()), '
        'abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.claimBid, (bidId))), (uint96))',
    ])
    sequence(ledger, 'exportChoice', [
        'return abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), '
        'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.exportChoice, (owner))), (ChoicePosition, uint256))',
    ])
    sequence('DelegateCall', 'invoke', [
        '(success, returnData) = target.delegatecall(callData)',
        'if (!success) bubbleRevert(returnData)',
    ])
    sequence('SecurityPool', 'prepareForkChild', [
        "require(address(capitalLedger[child]) == address(0), 'Child already prepared')",
        '_createCapital(child).beginForkImport()',
    ])
    sequence(lifecycle, 'beginForkImport', ['importing = true'])
    sequence(lifecycle, 'finishForkImport', ['commitmentIndex.sealImports()', 'importing = false'])
    sequence(coordinator, '_start', [
        'if (branch.started) return', 'branch.started = true',
    ])
    sequence(coordinator, 'repairAuctions', ['return branches[universeId].repairAuction'])
    sequence(coordinator, '_freeze', [
        "require(forkTime != 0, 'Native fork missing')",
        "require(clocks[universeId].ready, 'Prepare source branch first')",
        'SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId)',
        '(fork.backing, fork.commitment) = capital.freeze()',
    ])
    sequence(ledger, 'installRepairAuctionCohort', [
        'DelegateCall.invoke(address(repairAuctionDelegate()), '
        'abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.install, (adapter, lots, repPerLot, commitmentPerLot)))',
    ])
    sequence(claims, 'install', [
        'require(importing && address(repairAuctionCohort.adapter) == address(0),',
        'uint256 principal = lots * repPerLot',
        'uint256 commitment = lots * commitmentPerLot',
        'uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)',
        'repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), '
        'positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot, '
        'unallocatedFeesAttoEth: 0, feesPerLot: 0, feesPerLotRemainder: 0})',
    ])
    sequence(coordinator, '_finalize', [
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch)',
        'securityPool().capitalLedger(child).finishForkImport(branch.parentCash + raisedAttoEth)',
        'clocks[child].ready = true',
    ])
    settle = source(member(coordinator, '_settleBranchRepairAuction')['body'])
    require('repairAuction.finalize()' in settle and
            'capital.installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, '
            'repairAuction.lotAttoEth());' in settle and 'if (result.filledLots != 0) {' in settle,
            'Missing auction finalization or cohort installation')
    sequence(coordinator, 'choose', [
        '_freeze(source)',
        'SecurityPoolCapitalLedger parentCapital = securityPool().capitalLedger(source)',
        '(SecurityPoolCapitalLedger.ChoicePosition memory position, uint256 target) = parentCapital.exportChoice(msg.sender)',
        'uint256 rep = position.rep',
        "require(rep != 0, 'No pledged fork principal')",
        'choices[source][msg.sender] = Choice(outcome, true)',
        'securityPool().capitalLedger(child).importChoice(msg.sender, position, target)',
    ])
    sequence(lifecycle, 'exportChoice', [
        "require(frozen && !owners[owner].exported, 'Fork choice unavailable')",
        "require(owners[owner].unclaimedRepairAuctionBids == 0, 'Claim repair auction bids before choosing')",
        '_settleOwner(owner)',
        'Owner storage account = owners[owner].account',
        'uint96 id = account.positionId',
        'if (id != 0) { SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(id);',
        'owners[owner].exported = true',
    ])

    capital_state = 'SecurityPoolCapitalState'
    sequence(capital_state, '_settleOwner', [
        'Owner storage account = owners[owner].account',
        'uint96 id = account.positionId',
        'if (id == 0) return',
        '(uint256 rep, uint256 ethFees, uint256 commitment) = commitmentIndex.claim(id)',
        'account.freeAttoRep += rep',
        'totalFreeAttoRep += rep',
        'retirementCashAttoRep -= rep',
        'account.feesAttoEth += ethFees',
        'if (commitment == 0) account.positionId = 0',
    ])
    sequence(ledger, '_setCommitment', [
        'if (isPriceValid()) current -= _cure(id, commitment, commitment == 0)',
        'if (current > commitment && !pending) commitmentIndex.requestRetirement',
        '_serveRetirement(id)',
    ])
    sequence(ledger, 'serveRetirement', [
        '_requireOpen()', '_checkpointAccounting()',
        'require(id == 0 || id != repairAuctionCohort.positionId,',
        '_serveRetirement(id)',
    ])
    sequence(index, 'requestRetirement', [
        'position.batch = nextBatch', '_assignRetirementOrder(id)',
        'leaf.retainedCommitment = remainingCommitment', '_insert(nextBatch, position.node)',
    ])
    sequence(ledger, '_serveRetirement', [
        'SecurityPoolCommitmentIndex.Retirement memory result = commitmentIndex.retire',
        'retirementCashAttoRep += result.rep',
    ])
    sequence(index, 'retire', [
        'RetirementPreview memory preview = previewRetirement(id, acceptedPrice, demand)',
        'if (preview.status != RetirementStatus.Ready) return result',
        '_detach(position.batch, position.node)',
        'if (leaf.retainedCommitment == 0) { result.rep = leaf.rep;',
    ])
    full_retirement = unique(
        (statement for statement in member(index, 'retire')['body']['statements']
         if statement['nodeType'] == 'IfStatement' and
         source(statement['condition']) == 'leaf.retainedCommitment == 0'),
        'full retirement branch')
    require([source(statement).rstrip(';') for statement in full_retirement['trueBody']['statements']]
            == ['result.rep = leaf.rep', 'leaf.retired = true'], 'Missing full retirement writes')
    sequence(index, 'claim', [
        '_touch(id)',
        'Position storage position = positions[id]',
        'Node storage leaf = nodes[position.node]',
        'if (leaf.retired && !position.retiredRepClaimed) {',
        'ethFees = leaf.ethFees',
        'leaf.ethFees = 0',
        'if (!leaf.retired) commitment = leaf.commitment',
    ])
    claim_body = source(member(index, 'claim')['body'])
    require('releasedRep = leaf.rep; position.retiredRepClaimed = true;' in claim_body,
            'Missing one-time released REP accounting')
    sequence(index, 'accountOf', [
        'Position storage position = positions[id]',
        'if (position.node == 0) return account',
        'Node storage leaf = nodes[position.node]',
        'account.owner = position.owner',
        'account.batch = position.batch',
        'account.remainingCommitment = leaf.retainedCommitment',
        '(bool retired, uint256 ethFees) = _preview(position.node)',
        'account.ethFees = ethFees',
        'if (retired) {',
    ])
    require('else { account.rep = leaf.rep; account.commitment = leaf.commitment; }'
            in source(member(index, 'accountOf')['body']), 'Missing live account reads')
    export = source(member(lifecycle, 'exportChoice')['body'])
    require('if (position.batch != 0) batch = position.batch == commitmentIndex.currentBatch() ? 1 : 2;'
            in export and 'choice = ChoicePosition({rep: position.rep, commitment: position.commitment, '
            'batch: batch, remainingCommitment: position.remainingCommitment, '
            'retirementOrder: commitmentIndex.retirementOrder(id)});' in export,
            'Missing export field projection')
    sequence(lifecycle, 'exportChoice', ['owners[owner].exported = true', 'target = _target(account)'])
    sequence(ledger, '_setCommitment', ['_settleOwner(_capitalOwner())',
                                       'id = owners[_capitalOwner()].account.positionId'])
    sequence(lifecycle, 'authorize', [
        'Owner storage owner = owners[_capitalOwner()].account',
        'id = owner.positionId',
        'uint256 rep = owner.freeAttoRep + oldRep',
        'owner.freeAttoRep = 0',
        'if (id == 0) { id = commitmentIndex.create(_capitalOwner(), rep, commitment, maxPrice); '
        'owner.positionId = id; } else { _replaceAndClear(id, rep, commitment, maxPrice); }',
    ])
    sequence(lifecycle, 'importChoice', [
        'Owner storage account = owners[owner].account',
        'account.targetHealthFactorBps = target',
        'uint96 id = commitmentIndex.importPosition(owner, position.rep, position.commitment,',
        'account.positionId = id',
    ])
    for creation in ('create', 'importPosition'):
        sequence(index, creation, ['return _create(owner,'])
    sequence(lifecycle, 'takeOver', [
        'address receiverOwner = _capitalOwner()',
        '_recordCure(id, cured)',
        'if (repaired == 0) return 0',
        '_settleOwner(receiverOwner)',
        'Owner storage receiver = owners[receiverOwner].account',
        'receiverId = receiver.positionId',
        'receiverId = _transferTakeoverPosition(id, commitment, debit, receiver, existing, plan, receiverOwner,',
        'receiver.freeAttoRep -= receiverFreePrincipalAttoRep',
        'owners[source.owner].account.freeAttoRep += debit - takeoverReward',
    ])
    sequence(lifecycle, '_transferTakeoverPosition', [
        'uint256 receiverPrincipalAttoRep = existing.rep + plan.receivedPrincipalAttoRep',
        'uint256 receiverCommitmentAttoEth = existing.commitment + commitment',
        'receiverId = receiver.positionId',
        'if (receiverId == 0) { receiverId = commitmentIndex.split(id, receiverOwner, debit, commitment,',
        '_replaceAndClear(receiverId, receiverPrincipalAttoRep, receiverCommitmentAttoEth, maxPrice)',
    ])
    require('else commitmentIndex.transferTo(id, receiverId, debit, commitment,'
            in source(member(lifecycle, '_transferTakeoverPosition')['body']), 'Missing takeover merge')
    sequence(ledger, '_takeOver', [
        'return abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.takeOver,',
    ])
    sequence(index, 'takeover', [
        'cured = cure(id, repairPrice, multiplier, minimumCommitment, demand, 0, false)',
        'source = accountOf(id)',
        'if (cured.removed != 0 && (source.commitment == 0 || source.maxHealthyPrice >= repairPrice))',
        "require(commitment != 0, 'Takeover commitment below minimum')",
        'debit = commitment == source.commitment ? source.rep : takeoverReward',
    ])
    early = member(index, 'takeover')['body']['statements']
    require(any(stmt['nodeType'] == 'IfStatement' and
                source(stmt['trueBody']).strip().rstrip(';') == 'return (cured, source, 0, 0, 0)' and
                source(stmt['condition']) == 'cured.removed != 0 && (source.commitment == 0 || source.maxHealthyPrice >= repairPrice)'
                for stmt in early), 'Missing cured takeover early return')
    for transfer in ('split', 'transferTo'):
        sequence(index, transfer, ['leaf.rep -= rep', 'leaf.commitment -= commitment']
                 if transfer == 'split' else ['from.rep -= rep', 'from.commitment -= commitment',
                                              'to.rep += rep', 'to.commitment += commitment'])
    sequence(index, 'split', ['receiverId = _create(receiver, batch, rep, commitment, receiverMaxPrice, remaining, 0)'])
    sequence(index, 'replace', ['leaf.rep = rep', 'leaf.commitment = commitment'])
    sequence(claims, 'claimBid', ['account.positionId = id', 'account.feesAttoEth += ethFees', 'return id'])

    sequence(ledger, 'freeze', [
        "require(!frozen, 'Capital already frozen')", '_checkpointAccounting()',
        '(backingAttoRep, commitmentAttoEth) = commitmentIndex.totals()',
        'frozen = true',
    ])
    sequence(ledger, '_checkpointAccounting', [
        'if (importing) return', 'if (checkpointing) return', 'checkpointing = true',
        'ICapitalServiceAccounting(services).checkpointCapitalFees(universeId(), '
        'uint48(Math.min(effectiveTime(), priceValidUntil)))',
        '_creditEarnings(feeStreams.checkpoint())',
        'checkpointing = false',
    ])
    services = 'SecurityPoolServices'
    sequence(services, 'checkpointCapitalFees', [
        'SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId)',
        "require(msg.sender == address(capital), 'Only universe capital ledger')",
        'if (!isSealed) {',
    ])
    checkpoint = source(member(services, 'checkpointCapitalFees')['body'])
    require('settlement.checkpointUniverse(universeId, nowTime); _creditUniverse(universeId, fees, demand);'
            in checkpoint and '_creditUniverse(universeId, stoppedFees, stoppedDemand);' in checkpoint,
            'Missing checkpoint fee callbacks')
    sequence(services, '_creditUniverse', [
        'SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId)',
        'if (fees != 0) capital.creditDeferredTimedFees(fees)',
        'capital.synchronizeDemand(demand)',
    ])
    check_modifier(ledger, 'creditDeferredTimedFees', 'onlyServices')
    sequence(ledger, 'creditDeferredTimedFees', ['_creditEarnings(cash)'])
    sequence(ledger, '_creditEarnings', [
        'if (ethAmount == 0) return',
        'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount)',
    ])
    sequence(index, 'creditProportionalFees', [
        'uint256 assignedEth = total == 0 ? 0 : Math.mulDiv(ethAmount, eligible, total)',
        'if (eligible != 0) {',
        'return ethAmount - assignedEth',
    ])
    require('_creditFees(acceptedPrice, eligible, assignedEth);' in
            source(member(index, 'creditProportionalFees')['body']), 'Missing eligible fee credit')
    require('_credit(root, acceptedPrice, eligible, ethPart);' in
            source(member(index, '_creditFees')['body']), 'Missing tree credit')
    tree = 'SecurityPoolCommitmentTree'
    require('_addFees(node, ethAmount);' in source(member(tree, '_credit')['body']) and
            '_addFees(right, ethPart);' in source(member(tree, '_credit')['body']),
            'Missing tree fee writes')
    sequence(tree, '_addFees', [
        'uint256 ethTotal = uint256(node.ethFees) + ethAmount',
        'node.ethFees = uint128(ethTotal)',
    ])
    require('_addFees(left, ethAmount); _addFees(right, node.ethFees - ethAmount); node.ethFees = 0;'
            in source(member(tree, '_push')['body']), 'Missing lazy fee propagation')
    require('ethFees += node.ethFees;' in source(member(tree, '_preview')['body']),
            'Missing effective fee readback')
    sequence(index, '_create', [
        "require(lastPositionId != type(uint96).max, 'Commitment IDs exhausted')",
        'id = ++lastPositionId',
        'uint256 node = ++lastNode',
        'nodes[node] = Node({parent: 0, left: 0, right: 0, rep: rep, commitment: commitment, ethFees: 0,',
        'positions[id] = Position({owner: owner, batch: batch, node: node, retiredRepClaimed: false,',
    ])
    sequence(index, 'cure', [
        'Account memory account = accountOf(id)',
        'result.owner = account.owner',
        'uint256 remaining = account.commitment - removed',
        'result.removed = removed',
    ])
    cure = source(member(index, 'cure')['body'])
    require('replace(id, 0, 0, 0); result.freedRep = account.rep;' in cure and
            'replace(id, account.rep, remaining,' in cure, 'Missing cure replacement branches')
    sequence(lifecycle, '_recordCure', [
        'if (result.removed == 0) return',
        'owners[result.owner].account.freeAttoRep += result.freedRep',
    ])
    sequence('SecurityPoolCommitmentTree', '_touch', [
        'uint256 cursor = positions[id].node', 'while (depth != 0) _push(path[--depth])',
    ])

    state = contracts[capital_state]
    account = member(capital_state, 'Owner', 'StructDefinition')
    pointer = unique((field for field in account['members'] if field['name'] == 'positionId'),
                     'owner position pointer')
    def assignments_to(decl):
        writes = []
        for contract in contracts.values():
            for function in contract['nodes']:
                for node in walk(function):
                    if node['nodeType'] == 'Assignment':
                        target = node['leftHandSide']
                        while target['nodeType'] == 'IndexAccess':
                            target = target['baseExpression']
                        if target.get('referencedDeclaration') == decl['id']:
                            writes.append((contract['name'], function.get('name'), source(node)))
        return sorted(writes)

    writes = assignments_to(pointer)
    require(writes == sorted([
        (capital_state, '_settleOwner', 'account.positionId = 0'),
        (claims, 'claimBid', 'account.positionId = id'),
        (lifecycle, 'authorize', 'owner.positionId = id'),
        (lifecycle, '_transferTakeoverPosition', 'receiver.positionId = receiverId'),
        (lifecycle, 'importChoice', 'account.positionId = id'),
    ]), f'Unexpected owner pointer writes: {writes}')
    position = member(tree, 'Position', 'StructDefinition')
    holder = unique((field for field in position['members'] if field['name'] == 'owner'),
                    'index position owner')
    require(not assignments_to(holder), 'An index position can be reassigned to another owner')
    writes = assignments_to(member(tree, 'positions', 'VariableDeclaration'))
    require(len(writes) == 1 and writes[0][:2] == (index, '_create') and
            writes[0][2].startswith('positions[id] = Position({owner: owner,'),
            f'Unexpected whole-position writes: {writes}')

    owner_state = member(state['name'], 'OwnerState', 'StructDefinition')
    counter = unique((field for field in owner_state['members']
                      if field['name'] == 'unclaimedRepairAuctionBids'), 'owner counter')
    width = re.fullmatch(r'uint(\d+)', counter['typeDescriptions']['typeString'])
    require(width is not None, 'Expected a checked unsigned counter')

    def check_references(decl, expected):
        refs = []
        for contract in contracts.values():
            for node in contract['nodes']:
                for ref in walk(node):
                    if ref.get('referencedDeclaration') == decl['id']:
                        refs.append((contract['name'], node.get('name'), source(ref)))
        require(sorted(refs) == sorted(expected), f'Unexpected references to {decl["name"]}: {refs}')

    check_references(counter, [
        (ledger, 'registerRepairAuctionBidder', 'owners[bidder].unclaimedRepairAuctionBids'),
        (ledger, 'unclaimedRepairAuctionBids', 'owners[owner].unclaimedRepairAuctionBids'),
        (claims, 'claimBid', 'state.unclaimedRepairAuctionBids'),
        (lifecycle, 'exportChoice', 'owners[owner].unclaimedRepairAuctionBids'),
    ])
    # The claim flag lives in the auction's bid record. Only claimBid sets it, and only
    # bidPosition reads it into the returned position.
    bid_record = member(auction, 'Bid', 'StructDefinition')
    flag = unique((field for field in bid_record['members'] if field['name'] == 'claimed'), 'bid claim flag')
    check_references(flag, [
        (auction, 'bidPosition', 'bid.claimed'),
        (auction, 'bidPosition', 'bid.claimed'),
        (auction, 'claimBid', 'bids[bidId].claimed'),
        (auction, '_nextUnclaimedWinner', 'bids[id].claimed'),
    ])
    require([write[2] for write in assignments_to(flag)] == ['bids[bidId].claimed = true'],
            'Unexpected bid claim flag writes')
    bps = member('SecurityPoolUtils', 'BPS_DENOMINATOR', 'VariableDeclaration')['value']['value'].replace('_', '')
    require(bps.isdecimal(), 'Unexpected BPS denominator')
    sequence(capital_state, '_target', [
        'return owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps',
    ])
    print(f'''-- Generated by bind-source.py from the pinned, type-checked Solidity.
namespace Inv63.Source
def bpsDenominator : Nat := {bps}
def counterMax : Nat := 2 ^ {width[1]} - 1
def register (count : Nat → Nat) (bidder owner : Nat) : Nat :=
  if owner = bidder then count owner + 1 else count owner
def unregister (count : Nat → Nat) (bidder owner : Nat) : Nat :=
  if owner = bidder then count owner - 1 else count owner
def winningAmount (filled perLot : Nat) : Nat := filled * perLot
def mayExport (count : Nat → Nat) (owner : Nat) : Prop := count owner = 0
end Inv63.Source''')


def main():
    repo, compiler = sys.argv[1:]
    repo = Path(repo)
    catalogue = (repo / 'docs/reference/invariants.html').read_bytes()
    section = unique(re.findall(
        rb'<details class="invariant-entry" id="inv-63">(.*?)</details>', catalogue, re.S),
        'INV-63 catalogue entry')
    clause = unique(re.findall(rb'<div class="invariant-property">(.*?)</div>', section, re.S),
                    'INV-63 required property')
    require(hashlib.sha256(clause).hexdigest() == CLAUSE_SHA256,
            'INV-63 required property differs from the baseline')
    sources = load_sources(repo)
    bind(sources, compile_ast(compiler, sources))


if __name__ == '__main__':
    main()
