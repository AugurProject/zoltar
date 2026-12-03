"""Bind the combined entry and its post-transfer delegate and readers."""

from contextlib import redirect_stdout
from pathlib import Path
import re
import sys


def main(root, work, solc):
    from importlib.util import module_from_spec, spec_from_file_location

    spec = spec_from_file_location('deposit_read', root / 'inv64/DepositRead/check_sources.py')
    deposit = module_from_spec(spec)
    spec.loader.exec_module(deposit)
    rescue = deposit.load('rescue_binding', root / 'inv64/CanonicalRescue/bind.py')
    history = deposit.load('history_binding', root / 'inv64/SupplyHistory/check_sources.py')
    sources, compiled = rescue.compile_sources(solc)
    rescue.check_dispatch(sources, compiled)
    history.check_readers(sources, compiled)
    deposit.check(sources, compiled)
    rescue.inv64.BASELINE = rescue.BASELINE
    with (work / 'Inv64Source.lean').open('w') as generated, redirect_stdout(generated):
        rescue.inv64.bind(sources, compiled)

    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = {
        node['name']: node for key, entry in compiled.items()
        if key.startswith('contracts/') and '/openOracle/' not in key
        for node in entry['ast']['nodes'] if node['nodeType'] == 'ContractDefinition'
    }

    def normalized(fragment):
        return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', fragment, flags=re.S).split())

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return normalized(sources[files[file_id]].encode()[start:start + length].decode())

    def member(contract, name):
        node, = [node for node in contracts[contract]['nodes']
                 if node.get('name') == name and 'body' in node]
        return node

    def contains(node, expected):
        assert normalized(expected) in fragment(node['body']), node['name']

    def exact(node, expected):
        actual = fragment(node['body'])
        assert actual == normalized('{ ' + expected + ' }'), (node['name'], actual)

    ledger = 'SecurityPoolCapitalLedger'
    state = 'SecurityPoolCapitalState'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    index = 'SecurityPoolCommitmentIndex'
    feed = 'SharedPoolPriceFeed'
    entry = member(ledger, 'depositAndSetHealthTarget')
    assert entry['visibility'] == 'external'
    assert [m['modifierName']['name'] for m in entry['modifiers']] == ['nonReentrant']
    assert [p['typeDescriptions']['typeString'] for p in entry['parameters']['parameters']] == ['uint256', 'uint256']
    exact(entry, '_deposit(amount); _setHealthTarget(targetHealthFactorBps);')
    exact(member(ledger, '_setHealthTarget'), """
        DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.setHealthTarget, (targetHealthFactorBps)));
    """)
    constructor, = [node for node in contracts[ledger]['nodes'] if node.get('kind') == 'constructor']
    contains(constructor, 'lifecycleDelegate = lifecycle;')
    deployer = 'SecurityPoolCapitalLedgerDeployer'
    delegate, = [node for node in contracts[deployer]['nodes']
                 if node.get('name') == 'lifecycleDelegate']
    assert delegate['mutability'] == 'immutable'
    assert fragment(delegate['value']) == 'new SecurityPoolCapitalLifecycleDelegate()'
    contains(member(deployer, 'createImplementation'),
             'abi.encode(msg.sender, zoltar, multiplier, minimumCommitment, lifecycleDelegate, modules.repairAuctionDelegate())')
    setter = member(lifecycle, 'setHealthTarget')
    assert [m['modifierName']['name'] for m in setter['modifiers']] == ['onlyDelegateCall']
    exact(setter, """
        require(targetHealthFactorBps >= SecurityPoolUtils.BPS_DENOMINATOR, 'Health below protocol floor');
        address ownerAddress = _capitalOwner();
        Owner storage owner = owners[ownerAddress].account;
        if (owner.positionId != 0 && targetHealthFactorBps > _target(owner)) {
            require(isPriceValid(), 'Capital price stale');
            SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(owner.positionId);
            require(position.rep >= _requiredRep(position.commitment, targetHealthFactorBps, ICapitalHost(address(this)).securityMultiplierBps()), 'Chosen health target unmet');
        }
        owner.targetHealthFactorBps = targetHealthFactorBps;
        emit HealthTargetSet(ownerAddress, targetHealthFactorBps);
    """)
    exact(member(lifecycle, '_requiredRep'), """
        return requiredRepOf(commitment, ownerConservativePrice(_capitalOwner()), multiplier, health);
    """)
    exact(member(state, '_target'), """
        return owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;
    """)
    exact(member(state, 'ownerConservativePrice'), """
        return owners[owner].fundingPrice.epoch == acceptedPriceEpoch
            ? Math.max(conservativePrice, owners[owner].fundingPrice.floor)
            : conservativePrice;
    """)
    exact(member('SecurityPoolCapitalDelegate', 'onlyDelegateCall'), """
        require(address(this) != implementation, 'Only capital delegatecall'); _;
    """)
    exact(member('DelegateCall', 'invoke'), """
        bool success;
        (success, returnData) = target.delegatecall(callData);
        if (!success) bubbleRevert(returnData);
    """)
    commitment_source = compiled['contracts/statoblast/SecurityPoolCommitmentIndex.sol']['ast']
    required_rep, = [node for node in commitment_source['nodes'] if node.get('name') == 'requiredRepOf']
    exact(required_rep, """
        require(health >= SecurityPoolUtils.BPS_DENOMINATOR && price > 0, 'Invalid health or price');
        uint256 base = Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil);
        base = Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);
        return Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);
    """)
    exact(member(ledger, 'liquidationStarted'), 'return commitmentIndex.liquidationStarted(id);')
    exact(member(ledger, 'liquidationElapsed'), 'return commitmentIndex.liquidationElapsed(id);')
    exact(member(index, 'liquidationStarted'), """
        uint64 observation = _distressObservation(id);
        return observation == 0 ? 0 : uint48(Math.max(_auctionStart(id, observation), distressRestart));
    """)
    exact(member(index, 'liquidationElapsed'), """
        uint64 observation = _distressObservation(id);
        return observation == 0 ? 0 : block.timestamp - _auctionStart(id, observation);
    """)
    def ordered(node, *clauses):
        remaining = fragment(node['body'])
        for clause in clauses:
            _, found, remaining = remaining.partition(clause)
            assert found, (node['name'], clause)

    ordered(member(feed, 'requestSecurityPoolPriceWithOperations'),
        "require(batch.operations[index].gasLimit != 0, 'Operation gas zero');",
        'requiredGas += uint256(batch.operations[index].gasLimit) + REPORT_OPERATION_GAS_OVERHEAD;',
        "require(requiredGas <= batch.gasLimit, 'Operation gas budget insufficient');",
        'stored.gasLimit = batch.gasLimit;',
    )
    ordered(member(feed, 'priceValidityWindowSeconds'),
        'uint256(settlementTime) +',
        '(block.chainid == SEPOLIA_CHAIN_ID ? SEPOLIA_PRICE_VALID_FOR_SECONDS : PRICE_VALID_FOR_SECONDS)',
    )
    ordered(member(feed, '_completeReport'),
        "require(!processingReport, 'Report processing active');",
        "require(candidate.outcome == REPORT_PENDING, 'Report already completed');",
        'bool accepted = bytes(reason).length == 0;',
        'bool canonicalOperations = !accepted && operationBatches[reportId].operations.length != 0 && lastPrice != 0 && _isFreshPriceTimestamp(lastSettlementTimestamp)',
        'keccak256(bytes(UNECONOMIC_REPORT_REASON))',
        'keccak256(bytes(REP_BUDGET_REASON))',
        'keccak256(bytes(OLD_REPORT_REASON))',
        'if ((accepted || canonicalOperations) && block.basefee > candidate.maxSettlementBaseFee)',
        'if (accepted || canonicalOperations) _executeReportOperations(reportId, candidate.sponsor);',
    )
    ordered(member(feed, '_executeReportOperations'),
        'batch.operations.length == 0',
        'gasleft() > uint256(batch.gasLimit) + REPORT_OPERATION_GAS_OVERHEAD',
        'capitalLedger(universeId())',
        'block.timestamp <= batch.deadline && lastPrice >= batch.minimumPrice && lastPrice <= batch.maximumPrice',
        'ownerData.length >= 4 && _isReportOperation(bytes4(ownerData))',
        'abi.encodeCall(IReportOperations.executeReportOperation, (sponsor, ownerData))',
        'gasleft() > operationGas + Math.ceilDiv(operationGas, 63) + REPORT_OPERATION_GAS_OVERHEAD',
        'ledger.call{gas: operation.gasLimit}(data)',
    )
    print('Bound combined entry, delegate target guards, route and both ledger clock readers')


if __name__ == '__main__':
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
