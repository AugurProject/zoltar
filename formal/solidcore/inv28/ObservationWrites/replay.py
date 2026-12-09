"""Bind and replay the INV-28 accepted completion slice."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
STATO = 'solidity/contracts/statoblast/'
FEED = STATO + 'SharedPoolPriceFeed.sol'
TYPES = STATO + 'OraclePriceTypes.sol'
ESCROW = STATO + 'SharedPoolReportEscrow.sol'
CATALOGUE_CLAIM = (
    'Canonical price, accepted epoch, observation timestamp and both funded exposure limits '
    'update together on a strictly newer accepted observation. An equal-time accepted report '
    'may authorize its sponsor’s operations but cannot overwrite that tuple or extend expiry. '
    'With different prices at the same timestamp, the first accepted observation matters.'
)
PROOFS = (
    'equal_time_frame', 'newer_write_trace', 'newer_runs', 'equal_time_runs',
    'recovery_products_fit', 'window_fits', 'newer_other_slots',
    'accepted_correspondence', 'newer_expiry', 'checked_word_values', 'first_price_both_orders',
    'checkpoint_prestate', 'profitable_subtraction',
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(command, **kwargs):
    try:
        return subprocess.check_output(command, text=True, **kwargs)
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stdout or str(error)) from error


def pinned_sources():
    sources = {}
    for entry in (HERE / 'inputs.sha256').read_text().splitlines():
        digest, path = entry.split()
        contents = (ROOT / path).read_bytes()
        require(sha256(contents).hexdigest() == digest, f'Baseline drift: {path}')
        if path.endswith('.sol'):
            sources[path] = contents.decode()
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    entries = re.findall(r'<details\b[^>]*\bid="inv-28"[^>]*>(.*?)</details>', catalogue, re.S)
    claims = [claim for entry in entries for claim in
              re.findall(r'<div class="invariant-property">(.*?)</div>', entry, re.S)]
    require([' '.join(claim.split()) for claim in claims] == [CATALOGUE_CLAIM],
            'INV-28 catalogue property changed')
    return sources


def compile_sources(solc, sources):
    adjusted = dict(sources)
    # The main compiler profile (solidity/ts/compile.ts) compiles the oracle's exact
    # 0.8.28 pragmas as the main 0.8.39 pragma; this rewrite happens in memory.
    for path, text in sources.items():
        if path.startswith(STATO + 'openOracle/') and 'pragma solidity 0.8.28;' in text:
            adjusted[path] = text.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': value} for path, value in adjusted.items()},
        'settings': {
            'remappings': [f'@openzeppelin/={STATO}openOracle/openzeppelin/'],
            'outputSelection': {'*': {'': ['ast']}, FEED: {'SharedPoolPriceFeed': ['storageLayout']}},
        },
    }
    result = json.loads(run([solc, '--standard-json'], input=json.dumps(request), cwd=ROOT))
    errors = [issue['formattedMessage'] for issue in result.get('errors', []) if issue['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(result['sources'].keys() == sources.keys(), 'Unexpected compiler source closure')
    return result, adjusted


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def named(nodes, name, kind):
    matches = [node for node in nodes if node.get('name') == name and node['nodeType'] == kind]
    require(len(matches) == 1, f'Expected one {kind} {name}')
    return matches[0]


def generate(result, sources):
    asts = result['sources']
    contents = {entry['id']: sources[path].encode() for path, entry in asts.items()}

    def syntax(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + length].decode().split())

    def statements(function):
        return list(map(syntax, function['body']['statements']))

    owner = named(asts[FEED]['ast']['nodes'], 'SharedPoolPriceFeed', 'ContractDefinition')
    members = owner['nodes']

    def function(name):
        return named(members, name, 'FunctionDefinition')

    complete = function('_completeReport')
    callback = function('settleReport')
    recovery = function('recoverReport')
    require(statements(callback) == [
        'ReportCandidate memory candidate = reports[reportId]',
        "require(address(candidate.escrow) == msg.sender, 'Wrong report escrow')",
        '_completeReport(reportId, amount1, amount2, candidate)',
    ], 'Callback forwarding changed')
    require(statements(recovery) == [
        'ReportCandidate memory candidate = reports[reportId]',
        "require(address(candidate.escrow) != address(0) && candidate.outcome == REPORT_PENDING, 'No report to recover')",
        '(uint128 amount1, uint128 amount2, , , uint48 settlementTimestamp) = IStoredOpenOracleGame(address(openOracle)).storedGame(reportId)',
        "require(settlementTimestamp != 0, 'Report not settled')",
        "require(_completeReport(reportId, amount1, amount2, candidate), 'Base fee too high')",
        'emit PendingReportRecovered(reportId, settlementTimestamp, pendingReportId, _pendingReportMaxSettlementBaseFee(), lastPrice, lastSettlementTimestamp)',
    ], 'Recovery forwarding changed')
    for route in (callback, recovery):
        require(sum(node.get('referencedDeclaration') == complete['id']
                    for node in walk(route['body'])) == 1, 'Completion target changed')
    escrow = named(asts[ESCROW]['ast']['nodes'], 'SharedPoolReportEscrow', 'ContractDefinition')
    escrow_callback = named(escrow['nodes'], 'openOracleCallback', 'FunctionDefinition')
    require(any(syntax(node) == 'ISharedReportReceiver(feed).settleReport(id, amount1, amount2)'
                for node in walk(escrow_callback['body']) if node['nodeType'] == 'FunctionCall'),
            'Escrow forwarding changed')

    require(statements(complete)[:5] == [
        "require(!processingReport, 'Report processing active')",
        "require(candidate.outcome == REPORT_PENDING, 'Report already completed')",
        '(PriceReportRejectionReason reason, uint256 priceTimestamp, uint256 candidatePrice) = _validateSettledReport(reportId, amount1, amount2)',
        'bool accepted = reason == PriceReportRejectionReason.None',
        'bool canonicalOperations = !accepted && operationBatches[reportId].operations.length != 0 && '
        'lastPrice != 0 && _isFreshPriceTimestamp(lastSettlementTimestamp) && '
        '(reason == PriceReportRejectionReason.Uneconomic || '
        'reason == PriceReportRejectionReason.RepBudgetInsufficient || '
        'reason == PriceReportRejectionReason.NotNewer)',
    ], 'Accepted prefix changed')
    validation = statements(function('_validateSettledReport'))
    require('priceTimestamp = uint256(finalReportTimestamp) + settlementTime' in validation and
            "if (priceTimestamp < lastSettlementTimestamp) return (PriceReportRejectionReason.NotNewer, 0, 0)" in validation,
            'Observation clock binding changed')
    require(statements(function('recoverSettledPendingReport')) == ['recoverReport(pendingReportId)'],
            'Pending recovery wrapper changed')

    branches = [node for node in walk(complete['body']) if node['nodeType'] == 'IfStatement']
    def branch(condition):
        matches = [node for node in branches if syntax(node['condition']) == condition]
        require(len(matches) == 1, f'Expected one branch for {condition}')
        return matches[0]

    defer = branch('(accepted || canonicalOperations) && block.basefee > candidate.maxSettlementBaseFee')
    require(defer.get('falseBody') is None, 'Deferral guard must fall through on eligible fees')
    require(list(map(syntax, defer['trueBody']['statements'])) == [
        'emit PriceReportDeferred(reportId, block.basefee, candidate.maxSettlementBaseFee)',
        'return false',
    ], 'Accepted deferral branch changed')
    accepted = branch('accepted')['trueBody']['statements']
    newer = branch('canonicalUpdated')
    require(syntax(accepted[0]) == 'bool canonicalUpdated = priceTimestamp > lastSettlementTimestamp'
            and accepted[1]['id'] == newer['id'], 'Strict accepted update guard changed')
    require(list(map(syntax, accepted[2:])) == [
        'emit PriceReported(reportId, lastPrice, lastSettlementTimestamp)',
        'emit PriceCandidateAccepted(reportId, candidatePrice, lastPrice, priceTimestamp, canonicalUpdated)',
    ], 'Accepted branch tail changed')
    top = complete['body']['statements']
    require(top[5]['id'] == defer['id'], 'Deferral guard must directly precede the processing lock')
    require(list(map(syntax, top[7:9])) == [
        'reports[reportId].outcome = accepted ? REPORT_ACCEPTED : REPORT_REJECTED',
        'if (reportId == pendingReportId) pendingReportId = 0',
    ], 'Report outcome or pending-ID bookkeeping changed')
    require(syntax(top[6]) == 'processingReport = true' and
            top[9]['id'] == branch('accepted')['id'] and
            top[10]['id'] == branch('accepted || canonicalOperations')['id'] and
            list(map(syntax, top[11:])) == ['processingReport = false', 'return true'],
            'Processing lock no longer encloses checkpoint and dispatch')
    dispatch = branch('accepted || canonicalOperations')['trueBody']
    require(syntax(dispatch).rstrip(';') == '_executeReportOperations(reportId, candidate.sponsor)',
            'Operation dispatch changed')

    assignments = {
        'acceptedExposureLimitAttoEth = (amount1 - minimumReportCollateral()) * OPEN_INTEREST_DIVIDER':
            ('eth', '(i.amount1 - i.minimum) * divider'),
        'acceptedRepExposureLimitAttoRep = amount2 * OPEN_INTEREST_DIVIDER':
            ('rep', 'i.amount2 * divider'),
        'acceptedEpoch++': ('epoch', 's slots.epoch + 1'),
        'lastSettlementTimestamp = priceTimestamp': ('timestamp', 'timestamp'),
        'lastPrice = candidatePrice': ('price', 'price'),
    }
    require(newer['trueBody']['nodeType'] == 'Block' and newer.get('falseBody') is None,
            'Expected a checked newer branch with no equal-time body')
    body = list(map(syntax, newer['trueBody']['statements']))
    require(body[:2] == [
        'uint256 validForSeconds = priceValidityWindowSeconds()',
        "require(priceTimestamp + validForSeconds <= type(uint48).max, 'Price clock overflow')",
    ] and len(body) == 8 and set(body[2:7]) == assignments.keys() and body[-1] ==
        'securityPool().capitalLedger(universeId()).acceptPrice(candidatePrice, uint48(priceTimestamp + validForSeconds), acceptedEpoch, targetPriceErrorForDispute)',
        'Canonical write slice changed')
    # The ledger call reads the epoch after the increment above and passes the feed's
    # immutable dispute uncertainty.
    require(body.index('acceptedEpoch++') < len(body) - 1, 'Ledger call must follow the epoch increment')
    require(named(members, 'targetPriceErrorForDispute', 'VariableDeclaration')['mutability'] == 'immutable',
            'Expected an immutable dispute uncertainty')
    # Both reads of the collateral minimum return the pool's immutable value.
    require(statements(function('minimumReportCollateral')) == ['return securityPool().minimumReportCollateral()'],
            'Collateral minimum source changed')

    layout = result['contracts'][FEED]['SharedPoolPriceFeed']['storageLayout']
    slot_map = {}
    canonical_ids = set()
    for statement, (field, _) in assignments.items():
        name = statement.split()[0].removesuffix('++')
        variable = named(members, name, 'VariableDeclaration')
        canonical_ids.add(variable['id'])
        locations = [entry for entry in layout['storage'] if entry['astId'] == variable['id']]
        require(len(locations) == 1, f'Expected storage location for {name}')
        location = locations[0]
        require(location['offset'] == 0 and location['type'] == 't_uint256' and
                layout['types'][location['type']]['numberOfBytes'] == '32',
                f'Expected full-word location for {name}')
        slot_map[field] = int(location['slot'])
    require(len(set(slot_map.values())) == 5, 'Canonical slots alias')
    mutations = []
    for node in walk(owner):
        target = None
        if node['nodeType'] == 'Assignment':
            target = node['leftHandSide']
        if node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
            target = node['subExpression']
        if target is not None and any(child.get('referencedDeclaration') in canonical_ids
                                      for child in walk(target)):
            mutations.append(node['id'])
    direct_writes = [statement['expression']['id'] for statement in newer['trueBody']['statements'][2:7]]
    require(mutations == direct_writes, 'Unexpected direct write to canonical feed storage')
    require(not any(node['nodeType'] == 'InlineAssembly' or
                    (node['nodeType'] == 'MemberAccess' and node['memberName'] == 'delegatecall')
                    for node in walk(owner)), 'Feed has an indirect storage write path')

    def constant(nodes, name):
        value = named(nodes, name, 'VariableDeclaration')['value']
        require(value['nodeType'] == 'Literal', f'Expected literal constant {name}')
        units = {None: 1, 'minutes': 60, 'hours': 3600}
        return int(value['value']) * units[value.get('subdenomination')]

    types = asts[TYPES]['ast']['nodes']
    special_chain = constant(types, 'SEPOLIA_CHAIN_ID')
    special_slack = constant(types, 'SEPOLIA_PRICE_VALID_FOR_SECONDS')
    default_slack = constant(types, 'PRICE_VALID_FOR_SECONDS')
    divider = constant(members, 'OPEN_INTEREST_DIVIDER')
    require(constant(members, 'REPORT_PENDING') == 0, 'Pending outcome changed')
    require(statements(function('_isProfitableForExposure')) == [
        'return finalAmount1 >= minimumReportCollateral() + Math.ceilDiv(exposure, OPEN_INTEREST_DIVIDER)',
    ], 'Profitability subtraction bound changed')
    require(statements(function('priceValidityWindowSeconds')) == [
        'return uint256(settlementTime) + (block.chainid == SEPOLIA_CHAIN_ID ? SEPOLIA_PRICE_VALID_FOR_SECONDS : PRICE_VALID_FOR_SECONDS)',
    ] and statements(function('priceValidUntil')) == [
        'return lastSettlementTimestamp == 0 ? 0 : lastSettlementTimestamp + priceValidityWindowSeconds()',
    ], 'Expiry source changed')

    events = [f'.write slots.{field} ({value})' for field, value in map(assignments.get, body[2:7])]
    events.append('.checkpoint price (timestamp + window i) (s slots.epoch + 1) i.uncertainty')
    return f'''import Model

namespace Inv28.ObservationWrites

def slots : Slots :=
  ⟨{", ".join(str(slot_map[field]) for field in ('eth', 'rep', 'epoch', 'timestamp', 'price'))}⟩

def divider : Nat := {divider}

def window (i : Input) : Nat :=
  i.settlementTime + (if i.chainId = {special_chain} then {special_slack} else {default_slack})

def newerTrace (s : Storage) (i : Input) (timestamp price : Nat) : List Event :=
  [{", ".join(events)}]

end Inv28.ObservationWrites
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    require('version 4.36.0,' in run([args.lean, '--version']), 'Expected Lean 4.36.0')
    require(re.search(r'^Version: 0\.8\.39\+', run([args.solc, '--version']), re.M),
            'Expected solc 0.8.39')
    source = generate(*compile_sources(args.solc, pinned_sources()))
    with tempfile.TemporaryDirectory(prefix='inv28-observation-writes-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        modules = {
            'Inv28': (HERE.parent / 'Inv28.lean').read_text(),
            'Model': (HERE / 'Model.lean').read_text(),
            'BoundSource': source,
            'Proof': (HERE / 'Proof.lean').read_text(),
        }
        for name, content in modules.items():
            (work / f'{name}.lean').write_text(content)
            output = run([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                         cwd=work, env=env)
            if name == 'Proof':
                audits = re.findall(
                    r"^'Inv28\.ObservationWrites\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                    output, re.M)
                require(sorted(name for name, _ in audits) == sorted(PROOFS), 'Missing theorem audit')
                for theorem, axioms in audits:
                    require(set(axioms.split(', ')) - {''} <=
                            {'propext', 'Classical.choice', 'Quot.sound'},
                            f'Unexpected axioms for {theorem}: {axioms}')
            print(output, end='')
    print('PASS: INV-28 baseline, compiler-bound write trace and Lean proofs')


if __name__ == '__main__':
    main()
