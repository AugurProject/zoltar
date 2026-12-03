"""Bind the call boundaries and checkpoint operands used by RejectedDeposit."""

from contextlib import redirect_stdout
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import re
import sys


def main(root, work, solc):
    spec = spec_from_file_location('deposit_read', root / 'inv64/DepositRead/check_sources.py')
    deposit = module_from_spec(spec)
    spec.loader.exec_module(deposit)
    rescue = deposit.load('rescue_binding', root / 'inv64/CanonicalRescue/bind.py')
    sources, compiled = rescue.compile_sources(solc)
    deposit.check(sources, compiled)
    rescue.inv64.BASELINE = '25f1666dd129c4d7d29853a1f408026d1dbc941a'
    with (work / 'Inv64Source.lean').open('w') as generated, redirect_stdout(generated):
        rescue.inv64.bind(sources, compiled)

    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = {
        node['name']: node for key, entry in compiled.items()
        if key.startswith('contracts/') and '/openOracle/' not in key
        for node in entry['ast']['nodes'] if node['nodeType'] == 'ContractDefinition'
    }

    def normalize(source):
        return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())

    def text(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return normalize(sources[files[file_id]].encode()[start:start + length].decode())

    def member(contract, name):
        node, = [node for node in contracts[contract]['nodes']
                 if node.get('name') == name and 'body' in node]
        return node

    def exact(contract, name, body):
        actual = text(member(contract, name)['body'])
        assert actual == normalize('{ ' + body + ' }'), (contract, name, actual)

    def ordered(contract, name, *clauses):
        remaining = text(member(contract, name)['body'])
        for clause in clauses:
            _, found, remaining = remaining.partition(clause)
            assert found, (contract, name, clause)

    ledger = 'SecurityPoolCapitalLedger'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    for name, count in [('deposit', 1), ('depositAndSetHealthTarget', 2)]:
        parameters = member(ledger, name)['parameters']['parameters']
        assert [p['typeDescriptions']['typeString'] for p in parameters] == ['uint256'] * count
    exact(ledger, '_setHealthTarget', '''
        DelegateCall.invoke(address(lifecycleDelegate), abi.encodeCall(lifecycleDelegate.setHealthTarget, (targetHealthFactorBps)));
    ''')
    exact('DelegateCall', 'invoke', '''
        bool success;
        (success, returnData) = target.delegatecall(callData);
        if (!success) bubbleRevert(returnData);
    ''')
    exact('DelegateCall', 'bubbleRevert', '''
        assembly ('memory-safe') { revert(add(revertData, 0x20), mload(revertData)) }
    ''')
    ordered(lifecycle, 'acceptPrice',
            'uint256 uncertainty = feed.targetPriceErrorForDispute();',
            'acceptedPrice = price;',
            'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty);',
            'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);',
            'priceValidUntil = validUntil;',
            'if (!importing) commitmentIndex.observeHealthy(liquidationPrice);')
    ordered(lifecycle, 'setHealthTarget',
            "require(targetHealthFactorBps >= SecurityPoolUtils.BPS_DENOMINATOR, 'Health below protocol floor');",
            "require(isPriceValid(), 'Capital price stale');",
            'require(position.rep >= _requiredRep(position.commitment, targetHealthFactorBps,',
            'owner.targetHealthFactorBps = targetHealthFactorBps;')
    exact(ledger, 'liquidationStarted', 'return commitmentIndex.liquidationStarted(id);')
    exact(ledger, 'liquidationElapsed', 'return commitmentIndex.liquidationElapsed(id);')
    exact('SecurityPoolCommitmentIndex', '_auctionStart',
          'return uint48(Math.max(observationTimes[observation], auctionStartFloors[id]));')
    exact(ledger, '_checkpointAccounting', '''
        if (importing) return;
        if (checkpointing) return;
        checkpointing = true;
        ICapitalServiceAccounting(services).checkpointCapitalFees(universeId(), uint48(Math.min(effectiveTime(), priceValidUntil)));
        _creditEarnings(feeStreams.checkpoint() + resolutionFeeStreams.checkpoint());
        checkpointing = false;
    ''')
    exact('SecurityPoolServices', '_creditTimedFees', '''
        pendingCapitalCash[address(capital)] += amount;
        capital.creditDeferredTimedFees(amount);
    ''')
    exact(ledger, 'synchronizeDemand', '''
        require(demand <= demandAttoEth, 'Sync cannot add demand');
        demandAttoEth = demand;
    ''')
    ordered('SharedPoolPriceFeed', '_executeReportOperations',
            'gasleft() > uint256(batch.gasLimit) + REPORT_OPERATION_GAS_OVERHEAD',
            'block.timestamp <= batch.deadline && lastPrice >= batch.minimumPrice && lastPrice <= batch.maximumPrice',
            'ownerData.length >= 4 && _isReportOperation(bytes4(ownerData))',
            'gasleft() > operationGas + Math.ceilDiv(operationGas, 63) + REPORT_OPERATION_GAS_OVERHEAD',
            '(success, ) = ledger.call{gas: operation.gasLimit}(data);',
            'emit ReportOperationAttempted(reportId, sponsor, index, success);')
    print('Bound literal deposit guards, cache and clock readers, and sponsored revert boundary')


if __name__ == '__main__':
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3])
