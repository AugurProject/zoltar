"""Type-check the pinned Solidity tree and emit the INV-63 Lean projection."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

BASELINE = '3cb143ecc5d02b4683f8d2639c0fa1993a699673'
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
    sources = {}
    for entry in filter(None, entries):
        metadata, path = entry.split('\t', 1)
        if not path.endswith('.sol'):
            continue
        _, kind, oid = metadata.split()
        contents = (repo / path).read_bytes()
        header = f'blob {len(contents)}\0'.encode()
        require(kind == 'blob' and hashlib.sha1(header + contents).hexdigest() == oid,
                f'Solidity differs from the baseline: {path}')
        key = path.removeprefix('solidity/')
        content = contents.decode().replace('\r\n', '\n')
        # The repository's main compiler input aliases the OpenOracle
        # vendor tree and adjusts this exact pragma for the main pass.
        if key.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[key] = content
        if key.startswith(VENDOR):
            sources['@openzeppelin/contracts/' + key.removeprefix(VENDOR)] = content
    require(sources, 'No pinned Solidity sources')
    return sources


def compile_ast(compiler, sources):
    version = run([compiler, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, version)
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
    engine = 'SecurityPoolUniformPriceRepairAuction'
    index = 'SecurityPoolCommitmentIndex'

    def check_modifier(contract, function, modifier):
        modifiers = member(contract, function)['modifiers']
        require(any(source(node['modifierName']) == modifier for node in modifiers),
                f'{contract}.{function}: missing {modifier}')

    for contract, function, modifier in [
        (auction, 'submitBid', 'nonReentrant'), (auction, 'finalize', 'nonReentrant'),
        (engine, 'submitBid', 'onlyController'), (claims, 'materializeBid', 'onlyDelegateCall'),
        (ledger, 'materializeRepairAuctionBids', 'nonReentrant'),
        (ledger, 'takeOverRepairAuctionBid', 'nonReentrant'),
        (ledger, 'exportChoice', 'onlyForkAuthority'),
        (ledger, 'installRepairAuctionCohort', 'onlyForkAuthority'),
        (ledger, 'finishForkImport', 'onlyForkAuthority'),
        (lifecycle, 'exportChoice', 'onlyDelegateCall'),
        (coordinator, 'choose', 'nonReentrant'),
    ]:
        check_modifier(contract, function, modifier)

    sequence(auction, 'submitBid', [
        'require(zoltar.getForkTime(universeId) == 0,',
        'Collateral.pull(collateralToken, msg.sender, address(engine), lots * lotAttoEth)',
        'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot)',
        'capital.registerRepairAuctionBidder(msg.sender)',
    ])
    sequence(engine, 'submitBid', [
        'require(bidCount < type(uint96).max,',
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: bidder, settled: false, feesRemoved: false,',
    ])
    sequence(ledger, 'registerRepairAuctionBidder', [
        'require(msg.sender == address(ICapitalRepairAuctions(forkAuthority).repairAuctions(universeId())),',
        'owners[bidder].unclaimedRepairAuctionBids += 1',
    ])
    constructor = unique((node for node in contracts[auction]['nodes']
                          if node.get('kind') == 'constructor'), 'repair auction constructor')
    constructor_body = source(constructor['body'])
    require('capital = securityPool.capitalLedger(child);' in constructor_body and
            'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken);'
            in constructor_body, 'Missing canonical auction bindings')
    sequence(auction, 'bidPosition', [
        'if (!finalized) { (address bidder, bool settled, , , ) = engine.bids(bidId);',
        'SecurityPoolUniformPriceRepairAuction.Fill memory fill = engine.previewBid(bidId)',
        'return BidPosition(fill.bidder, fill.filledLots)',
    ])
    sequence(engine, 'previewBid', [
        'Bid storage bid = bids[bidId]',
        'fill.bidder = bid.bidder',
        'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before)',
    ])
    sequence(claims, 'materializeBid', [
        "require(!importing, 'Auction capital unavailable')",
        'ISecurityPoolRepairAuctionCapital auction = _repairAuction(forkAuthority, universeId())',
        'ISecurityPoolRepairAuctionCapital.BidPosition memory bid = auction.bidPosition(bidId)',
        'address bidder = bid.bidder',
        "require(bidder != address(0), 'Auction bid missing')",
        'OwnerState storage state = owners[bidder]',
        'Owner storage account = state.account',
        'if (repairAuctionBidClaimed[bidId]) return account.positionId',
        'repairAuctionBidClaimed[bidId] = true',
        'state.unclaimedRepairAuctionBids -= 1',
        'if (bid.filledLots == 0) return account.positionId',
        '_settleOwner(bidder)',
        'uint256 principal = bid.filledLots * cohort.repPerLot',
        'uint256 commitment = bid.filledLots * cohort.commitmentPerLot',
        'uint96 id = account.positionId',
        'id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
        'account.positionId = id',
    ])
    sequence(index, 'moveRepairAuctionShare', [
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
    sequence(ledger, 'materializeRepairAuctionBids', [
        '_checkpointAccounting()',
        'positionIds = new uint96[](bidIds.length)',
        'for (uint256 slot = 0; slot < bidIds.length; slot++) positionIds[slot] = '
        '_materializeRepairAuctionBid(bidIds[slot])',
    ])
    sequence(ledger, 'takeOverRepairAuctionBid', [
        'uint96 id = _materializeRepairAuctionBid(bidId)',
        'return _takeOver(id, commitment, minimumTakeoverReward, maximumOwnRep, bounds, ENFORCE_TAKEOVER_BOUNDS)',
    ])
    sequence(ledger, '_materializeRepairAuctionBid', [
        'return abi.decode(DelegateCall.invoke(address(repairAuctionDelegate), '
        'abi.encodeCall(repairAuctionDelegate.materializeBid, (bidId))), (uint96))',
    ])
    sequence(ledger, 'exportChoice', [
        'return abi.decode(DelegateCall.invoke(address(lifecycleDelegate), '
        'abi.encodeCall(lifecycleDelegate.exportChoice, (owner))), (ChoicePosition, uint256))',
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
        'SecurityPoolCapitalLedger capital = securityPool.capitalLedger(universeId)',
        'capital.freeze()',
    ])
    sequence(claims, 'install', [
        'require(importing && address(repairAuctionCohort.adapter) == address(0),',
        'uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)',
        'repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), '
        'positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot})',
    ])
    sequence(coordinator, '_finalize', [
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch)',
        'securityPool.capitalLedger(child).finishForkImport(branch.parentCash + raisedAttoEth)',
        'clocks[child].ready = true',
    ])
    settle = source(member(coordinator, '_settleBranchRepairAuction')['body'])
    require('repairAuction.finalize()' in settle and
            'if (result.filledLots != 0) securityPool.capitalLedger(child).installRepairAuctionCohort('
            'address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());'
            in settle, 'Missing auction finalization or cohort installation')
    sequence(coordinator, 'choose', [
        '_freeze(source)',
        'SecurityPoolCapitalLedger parentCapital = securityPool.capitalLedger(source)',
        '(SecurityPoolCapitalLedger.ChoicePosition memory position, uint256 target) = parentCapital.exportChoice(msg.sender)',
        'choices[source][msg.sender] = Choice(outcome, true)',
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

    state = contracts['SecurityPoolCapitalState']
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
        (claims, 'materializeBid', 'state.unclaimedRepairAuctionBids'),
        (lifecycle, 'exportChoice', 'owners[owner].unclaimedRepairAuctionBids'),
    ])
    check_references(member(state['name'], 'repairAuctionBidClaimed', 'VariableDeclaration'), [
        (claims, 'materializeBid', 'repairAuctionBidClaimed'),
        (claims, 'materializeBid', 'repairAuctionBidClaimed'),
    ])
    print(f'''-- Generated by bind-source.py from the pinned, type-checked Solidity.
namespace Inv63.Source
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
    sources = load_sources(Path(repo))
    bind(sources, compile_ast(compiler, sources))


if __name__ == '__main__':
    main()
