"""Replay the source-bound INV-29 recovery trace and audit its Lean theorems."""
import argparse
from hashlib import sha256
import importlib.util
import os
from pathlib import Path
import re
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OBSERVATION = HERE.parents[1] / 'inv28' / 'ObservationWrites'
CLAIM = (
    'Recovery of a deferred report uses its original settlement time. Running recovery later '
    'cannot buy another validity window. An upstream settlement and a terminal local result '
    'are distinct states. Once terminal, the report cannot run the local batch a second time.'
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def dependencies():
    for line in (HERE / 'inputs.sha256').read_text().splitlines():
        digest, name = line.split()
        require(sha256((ROOT / name).read_bytes()).hexdigest() == digest, f'Baseline drift: {name}')
    document = (ROOT / 'docs/reference/invariants.html').read_text()
    entries = re.findall(r'<details\b[^>]*\bid="inv-29"[^>]*>(.*?)</details>', document, re.S)
    claims = [claim for entry in entries for claim in
              re.findall(r'<div class="invariant-property">(.*?)</div>', entry, re.S)]
    require([' '.join(claim.split()) for claim in claims] == [CLAIM], 'INV-29 catalogue drift')
    spec = importlib.util.spec_from_file_location('observation_writes', OBSERVATION / 'replay.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind(obs, result, sources):
    asts = result['sources']
    contents = {entry['id']: sources[path].encode() for path, entry in asts.items()}

    def syntax(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + length].decode().split())

    def member(path, contract, name, kind='FunctionDefinition'):
        owner = obs.named(asts[path]['ast']['nodes'], contract, 'ContractDefinition')
        return obs.named(owner['nodes'], name, kind)

    def verify(node, fragments, ordered=False):
        remainder = original = syntax(node)
        for fragment in fragments:
            index = remainder.find(fragment)
            require(index >= 0, f'Source binding failed for {node["name"]}: {fragment}')
            remainder = remainder[index + len(fragment):] if ordered else original

    oracle = obs.STATO + 'openOracle/OpenOracle.sol'
    verify(member(oracle, 'OpenOracle', 'report'), [
        'if (params.settlementTimestamp != 0) revert Errors.TimestampsMustBeZero();',
        'reportId = nextReportId++;', 'oracleGame[reportId] = stateHash;',
        'if (_hasFlag(params.flags, FLAG_STORE_ALL)) { storedGame[reportId] = staged;',
    ], ordered=True)
    verify(member(oracle, 'OpenOracle', 'dispute'), [
        'if (preStateHash != oracleGame[reportId]) revert Errors.InvalidStateHash();',
        'if (oracle.settlementTimestamp != 0) revert Errors.AlreadySettled();',
        'oracle.currentAmount1 = newAmount1;', 'oracle.currentAmount2 = newAmount2;',
        'oracle.reportTimestamp = currentTime;', 'oracleGame[reportId] = nextStateHash;',
        'stored.currentAmount1 = newAmount1;', 'stored.currentAmount2 = newAmount2;',
        'stored.reportTimestamp = currentTime;',
    ], ordered=True)
    verify(member(oracle, 'OpenOracle', 'settle'), [
        'preStateHash := keccak256(stagedMem, 0x300)',
        'if (preStateHash != oracleGame[reportId]) revert Errors.InvalidStateHash();',
        'if (settlementTimestamp != 0) revert Errors.AlreadySettled();',
        'bool timeType = _hasFlag(oracle.flags, FLAG_TIME_TYPE);',
        'uint256 currentTime = timeType ? block.timestamp : _getBlockNumber();',
        'uint128 currentAmount1 = oracle.currentAmount1;',
        'uint128 currentAmount2 = oracle.currentAmount2;',
        'address callbackContract = oracle.callbackContract;',
        'if (currentTime < reportTimestamp + settlementTime) revert Errors.SettleTooEarly();',
        'if (reportTimestamp == 0) revert Errors.NoReportYet();',
        'oracle.settlementTimestamp = uint48(currentTime);',
        'oracleGame[reportId] = nextStateHash;',
        'if (_hasFlag(oracle.flags, FLAG_STORE_ALL)) storedGame[reportId] = oracle;',
        'abi.encodeWithSelector( CALLBACK_SELECTOR, reportId, currentAmount1, currentAmount2, currentTime, token1, token2 )',
        '(bool success, ) = callbackContract.call{ gas: callbackGasLimit }(callbackData);',
        'success;',
        'if (gasleft() < callbackGasLimit / 63) {',
        'revert Errors.InvalidGasLimit();',
        'emit ReportSettled(reportId);',
    ], ordered=True)
    settlement = member(oracle, 'OpenOracle', 'settle')
    gas_guard = [node for node in obs.walk(settlement['body'])
                 if node['nodeType'] == 'IfStatement' and
                 syntax(node['condition']) == 'gasleft() < callbackGasLimit / 63']
    require(len(gas_guard) == 1 and
            syntax(gas_guard[0]['trueBody']) == '{ revert Errors.InvalidGasLimit(); }' and
            'falseBody' not in gas_guard[0], 'Post-callback gas rollback changed')
    success_id = obs.named(list(obs.walk(settlement['body'])), 'success', 'VariableDeclaration')['id']
    uses = [node for node in obs.walk(settlement['body']) if node.get('referencedDeclaration') == success_id]
    require(len(uses) == 1 and any(
        node['nodeType'] == 'ExpressionStatement' and node['expression']['id'] == uses[0]['id']
        for node in obs.walk(settlement['body'])), 'Settlement now consumes callback success')
    verify(member(oracle, 'OpenOracle', 'CALLBACK_SELECTOR', 'VariableDeclaration'), [
        'openOracleCallback(uint256,uint256,uint256,uint256,address,address)',
    ])
    verify(member(obs.ESCROW, 'SharedPoolReportEscrow', 'openOracleCallback'), [
        'msg.sender == address(openOracle) && id == reportId',
        'ISharedReportReceiver(feed).settleReport(id, amount1, amount2);',
    ], ordered=True)
    verify(member(obs.ESCROW, 'SharedPoolReportEscrow', 'start'), [
        'msg.sender == feed && reportId == 0', 'reportId = openOracle.report',
    ], ordered=True)

    def feed(name):
        return member(obs.FEED, 'SharedPoolPriceFeed', name)

    verify(feed('_createReportEscrow'), [
        'parameters.settlementTime = settlementTime;', 'parameters.callbackContract = address(escrow);',
        'parameters.flags = OPEN_ORACLE_FLAG_STORE_ALL | OPEN_ORACLE_FLAG_TRACK_DISPUTES | OPEN_ORACLE_FLAG_TIME_TYPE;',
        'id = escrow.start{value: bounty}(parameters);',
    ], ordered=True)
    verify(feed('_requestPrice'), [
        'pendingReportId = reportId;',
        'reports[reportId] = ReportCandidate({escrow: escrow, sponsor: msg.sender, outcome: REPORT_PENDING',
    ], ordered=True)
    verify(feed('requestSecurityPoolPriceWithOperations'), [
        'reportId = _requestPrice(', 'stored = operationBatches[reportId];',
        'stored.operations.push(batch.operations[index]);', '_refundExcessBounty(bountyAttoEth);',
    ], ordered=True)
    for position, flag in enumerate(('TIME_TYPE', 'TRACK_DISPUTES', 'STORE_ALL')):
        oracle_flag = member(oracle, 'OpenOracle', 'FLAG_' + flag, 'VariableDeclaration')
        feed_flag = obs.named(asts[obs.TYPES]['ast']['nodes'], 'OPEN_ORACLE_FLAG_' + flag,
                              'VariableDeclaration')
        require(syntax(oracle_flag['value']) == syntax(feed_flag['value']) == f'1 << {position}',
                f'Oracle flag encoding changed: {flag}')
    verify(feed('_validateSettledReport'), [
        'isPriceReportingOpen(universeId())', 'uint48 finalReportTimestamp',
        'uint24 numReports', '= openOracle.storedGame(reportId);',
        'numReports == type(uint24).max', '!_isProfitableForExposure(amount1, aggregateExposureAttoEth())',
        'amount2 < minimumToken2ReportAttoRep()', 'priceTimestamp = uint256(finalReportTimestamp) + settlementTime;',
        'priceTimestamp < lastSettlementTimestamp', '!_isFreshPriceTimestamp(priceTimestamp)',
        'price = Math.mulDiv(amount2, SecurityPoolUtils.PRICE_PRECISION, amount1);',
        'OraclePriceMath.liquidationPrice(price, targetPriceErrorForDispute) == 0',
    ], ordered=True)
    verify(feed('_isFreshPriceTimestamp'), [
        'return priceTimestamp != 0 && priceTimestamp + priceValidityWindowSeconds() > block.timestamp;',
    ])
    verify(feed('reportAuthorization'), [
        'candidate.outcome == REPORT_ACCEPTED', 'uint48 reportedAt', '.storedGame(reportId);',
        'block.basefee <= candidate.maxSettlementBaseFee',
        '_isFreshPriceTimestamp(uint256(reportedAt) + settlementTime)',
    ], ordered=True)
    verify(feed('_executeReportOperations'), [
        'operationBatches[reportId]', 'if (batch.operations.length == 0) return;',
        'for (uint256 index = 0; index < batch.operations.length; index++)',
        'abi.encodeCall(IReportOperations.executeReportOperation, (sponsor, operation.data))',
    ], ordered=True)
    ledger = 'SecurityPoolCapitalLedger'
    delegate = 'SecurityPoolCapitalLifecycleDelegate'
    # The feed calls the ledger directly; the ledger admits only its pool's canonical feed.
    verify(member(obs.STATO + ledger + '.sol', ledger, 'onlyPriceFeed', 'ModifierDefinition'), [
        "require(msg.sender == ISecurityPool(securityPool()).priceFeed(universeId()), 'Only canonical shared feed');",
    ])
    verify(member(obs.STATO + ledger + '.sol', ledger, 'acceptPrice'), [
        'external onlyPriceFeed', '_checkpointAccounting();',
        'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.acceptPrice, (price, validUntil, epoch, uncertainty))',
    ], ordered=True)
    verify(member(obs.STATO + ledger + '.sol', ledger, 'executeReportOperation'), [
        'external onlyPriceFeed',
    ])
    verify(member(obs.STATO + delegate + '.sol', delegate, 'acceptPrice'), [
        'external onlyDelegateCall', 'priceValidUntil = validUntil;',
    ])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    obs = dependencies()
    require('version 4.36.0,' in obs.run([args.lean, '--version']), 'Expected Lean 4.36.0')
    require(re.search(r'^Version: 0\.8\.39\+', obs.run([args.solc, '--version']), re.M),
            'Expected solc 0.8.39')
    # Resolve relative executable paths before invoking Lean in a temporary directory.
    args.lean = str(Path(args.lean).resolve()) if os.sep in args.lean else args.lean
    result, sources = obs.compile_sources(args.solc, obs.pinned_sources())
    accepted = obs.generate(result, sources)
    bind(obs, result, sources)
    slack = re.search(r'i\.settlementTime \+ \((if i\.chainId = \d+ then \d+ else \d+)\)', accepted)
    require(slack, 'Missing generated validity window')
    modules = {
        'Inv28': OBSERVATION.parent / 'Inv28.lean',
        'Model': OBSERVATION / 'Model.lean',
        'BoundSource': accepted,
        'Proof': OBSERVATION / 'Proof.lean',
        'Inv29': HERE.parent / 'Inv29.lean',
        'RecoverySource': f"""import Proof

namespace Inv29.RecoveryTrace
def sourceSlack (chainId : Nat) : Nat := {slack[1].replace('i.chainId', 'chainId')}

theorem sourceWindow (i : Inv28.ObservationWrites.Input) :
    Inv28.ObservationWrites.window i = i.settlementTime + sourceSlack i.chainId := rfl
end Inv29.RecoveryTrace
""",
        'RecoveryTrace': HERE / 'RecoveryTrace.lean',
    }
    with tempfile.TemporaryDirectory(prefix='inv29-recovery-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for name, source in modules.items():
            content = source.read_text() if isinstance(source, Path) else source
            if name == 'RecoveryTrace':
                theorems = re.findall(r'^theorem (\w+)', content, re.M)
                content += '\n' + '\n'.join(f'#print axioms Inv29.RecoveryTrace.{t}' for t in theorems)
            (work / f'{name}.lean').write_text(content)
            output = obs.run([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                             cwd=work, env=env)
            if name == 'RecoveryTrace':
                audits = re.findall(
                    r"^'Inv29\.RecoveryTrace\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                    output, re.M)
                require(sorted(t for t, _ in audits) == sorted(theorems), 'Missing theorem audit')
                for theorem, axioms in audits:
                    require(set(axioms.split(', ')) - {''} <= {'propext', 'Classical.choice', 'Quot.sound'},
                            f'Unexpected axioms for {theorem}: {axioms}')
                print(output, end='')
    print('PASS: INV-29 catalogue, source binding and recovery trace')


if __name__ == '__main__':
    main()
