"""Typecheck pinned Solidity and replay the INV-20 close-read composition."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BASELINE = 'e5062a58ccb8998d876ea3bea7210f2977846abb'
CLAIM = (
    'Closing eligibility uses the close instant. The native cooldown places a reachable child fork '
    'after that instant. Such a fork cannot cancel an eligible auction if nobody has finalized it '
    'yet. A final-day observation can qualify even if its short ordinary price window has expired '
    'by the time finalization runs.'
)
EXTRA = {
    'factories/SharedPoolPriceFeedFactory': {
        'constructor': [
            'OraclePriceMath.maximumPriorityFee(_targetPriceErrorForDispute, _protocolFee, _feePercentage, _escalationHaltMultiplierBps, _maxSettlementBaseFeeMultiplierBps);',
            'require(_settlementTime > _disputeDelay,', 'require(_multiplier >= 100,',
        ],
    },
    'factories/SecurityPoolFactory': {
        'maximumReportCollateral': [
            '(uint256(type(uint128).max) + 1) * 10_000 - 1', 'maximum /= haltMultiplier;',
            'maximum < type(uint128).max ? maximum : type(uint128).max',
        ],
    },
    'SharedPoolPriceFeed': {
        'constructor': [
            'targetPriceErrorForDispute = config.targetPriceErrorForDispute();',
            'settlementTime = config.settlementTime();', 'disputeDelay = config.disputeDelay();',
            'protocolFee = config.protocolFee();', 'feePercentage = config.feePercentage();',
            'multiplier = config.multiplier();',
            'escalationHaltMultiplierBps = config.escalationHaltMultiplierBps();',
            'maxSettlementBaseFeeMultiplierBps = config.maxSettlementBaseFeeMultiplierBps();',
            'require(priorityFee > 0,', 'require(priorityFee <= OraclePriceMath.maximumPriorityFee(',
        ],
        '_createReportEscrow': [
            'parameters.settlementTime = settlementTime;', 'parameters.disputeDelay = disputeDelay;',
            'parameters.feePercentage = feePercentage;', 'parameters.multiplier = multiplier;',
            'parameters.protocolFee = protocolFee;',
        ],
        'priceValidityWindowSeconds': [
            'uint256(settlementTime) + (block.chainid == SEPOLIA_CHAIN_ID ? SEPOLIA_PRICE_VALID_FOR_SECONDS : PRICE_VALID_FOR_SECONDS)',
        ],
    },
    'openOracle/OpenOracle': {
        'report': ['if (params.settlementTime <= params.disputeDelay)',
                   'if (params.feePercentage + params.protocolFee > 1e7)',
                   'if (params.multiplier < MULTIPLIER_PRECISION)'],
    },
    'SecurityPoolForkCoordinator': {
        '_createBranchRepairAuctionIfNeeded': [
            'uint256 settlementShortfallAttoEth = targetCash - branch.parentCash;',
            'if (fork.units != 0 && settlementShortfallAttoEth >= securityPool.minimumCommitmentAttoEth())',
        ],
        'choose': ['uint256 commitment = position.commitment;', 'branch.chosenCommitment += commitment;',
                   'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);'],
        '_finalize': ['_settleBranchRepairAuction(child, branch);', '.finishForkImport(', 'branch.ready = true;'],
        '_settleBranchRepairAuction': ['repairAuction.finalize();', '.installRepairAuctionCohort('],
        'ensureReady': ['_finalize(child);'],
    },
    'SecurityPool': {
        'constructor': [
            'config.minimumCommitmentAttoEth > 0',
            'require(origin.reportPriorityFeeAttoEthPerGas > 0,',
            'require(origin.reportPriorityFeeAttoEthPerGas <= _factory.maximumReportPriorityFeeAttoEthPerGas(),',
            'require(origin.securityMultiplierBps >= SecurityPoolUtils.MINIMUM_SECURITY_MULTIPLIER_BPS,',
            'require(origin.securityMultiplierBps <= uint256(Constants.MAX_ATTO_REP) * 10_000,',
            'while (b != 0) (a, b) = (b, a % b);',
            'require(origin.securityMultiplierBps / a <= Constants.MAX_ATTO_REP,',
            'origin.minimumReportCollateral > 0 && origin.minimumReportCollateral <= _factory.maximumReportCollateral()',
            'config.minimumCommitmentAttoEth <= 100 * (uint256(type(uint128).max) - origin.minimumReportCollateral)',
        ],
        '_createCapital': ['deployers.capital.create(capitalImplementation, universeId)',
                           'deployers.commitments.create(address(capital))', 'capitalLedger[universeId] = capital;'],
    },
    'SecurityPoolCapitalLedger': {
        'totals': ['(rep, commitment) = commitmentIndex.totals();'],
        'importChoice': ['onlyForkAuthority', 'abi.encodeCall(lifecycleDelegate.importChoice, (owner, position, target))'],
        '_requireOpen': ['require(!importing && zoltar.getForkTime(universeId()) == 0,'],
        'setDemand': ['_requireOpen();', 'demandAttoEth = demand;'],
        'synchronizeDemand': ['require(demand <= demandAttoEth,', 'demandAttoEth = demand;'],
        '_checkpointAccounting': ['if (importing) return;'],
    },
    'SecurityPoolCapitalLifecycleDelegate': {
        'beginForkImport': ['importing = true;', 'commitmentIndex.initCohorts(1, 2);'],
        'importChoice': ['require(importing &&', 'commitmentIndex.importPosition(owner, position.rep, position.commitment,'],
        'finishForkImport': ['commitmentIndex.sealImports();', 'importing = false;', 'demandAttoEth = fundedDemand;'],
        'recordSettlementRepair': ['_requireOpen(host);', 'demandAttoEth = demand;'],
        '_requireOpen': ['require(!importing && host.zoltar().getForkTime(universeId()) == 0,'],
    },
    'SecurityPoolCommitmentIndex': {
        'initCohorts': ['lastPositionId == 0', 'importsOpen = true;'],
        'importPosition': ['require(importsOpen,', 'return _create(owner, batch, rep, commitment,'],
        '_create': ['commitment: commitment,', '_insert(batch, node);'],
        'totals': ['active.commitment + current.commitment + next.commitment'],
        'requiredRepOf': [
            'Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil)',
            'Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil)',
            'Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil)',
        ],
    },
    'SecurityPoolCommitmentTree': {
        '_insert': ['roots[batch] = leafId;', '_attach(batch, parent, cursor, branch);', '_repair(batch, parent);'],
        '_refresh': ['node.commitment = left.commitment + right.commitment;'],
        '_repair': ['_refresh(cursor);', '_balance(cursor);', '_attach(batch, parent, cursor, replacement);'],
        '_rotateLeft': ['_refresh(id);', '_refresh(replacement);'],
        '_rotateRight': ['_refresh(id);', '_refresh(replacement);'],
    },
    'SecurityPoolRepairAuction': {
        'constructor': [
            'inventoryAttoRep = inventory;', 'shortfallAttoEth = shortfall;',
            'uint256 minimumLot = securityPool.minimumCommitmentAttoEth();',
            '(targetLots, lotAttoEth) = _coveringLots(shortfall, Math.max(1, shortfall / minimumLot), minimumLot);',
            'uint256 multiplier = capital.securityMultiplierBps();',
            'repGrid = multiplier / _gcd(multiplier, SecurityPoolUtils.BPS_DENOMINATOR);',
        ],
        '_coveringLots': ['lot = Math.max(minimumLot, Math.ceilDiv(shortfall, requestedLots));',
                          'lots = Math.ceilDiv(shortfall, lot);'],
        '_gcd': ['while (b != 0) (a, b) = (b, a % b);', 'return a;'],
        'open': [
            'require(!opened && block.timestamp < closesAt,',
            'require(closesAt - block.timestamp >= 1 days,',
            'require(zoltar.getForkTime(universeId) == 0,',
            'require(targetLots != 0 && inventoryAttoRep != 0,',
            'require(address(feed) != address(0) && _fundedQuote(feed, block.timestamp, REQUIRE_FRESH_QUOTE),',
            'uint256 price = feed.conservativePrice();', '(uint256 required, uint256 floor) = _lotFloor(price);',
            'while (targetLots > 1 && (floor - required) * 100 >= required)',
            'require(floor <= inventoryAttoRep,',
            'require(_fundedQuote(feed, block.timestamp, REQUIRE_FRESH_QUOTE),',
            'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid);',
            'opened = true;',
        ],
        '_lotFloor': ['requiredRepOf(lotAttoEth, price, securityMultiplierBps, SecurityPoolUtils.BPS_DENOMINATOR)',
                      'Math.ceilDiv(required, repGrid) * repGrid'],
    },
    'OraclePriceMath': {
        'maximumPriorityFee': [
            'require(uncertainty < OPEN_ORACLE_PERCENTAGE_PRECISION,',
            'require(protocolFee + reporterFee < uncertainty,', 'require(haltMultiplierBps > 0,',
            'Math.mulDiv(type(uint128).max, SecurityPoolUtils.BPS_DENOMINATOR, haltMultiplierBps)',
            'Math.min(maximumReport, type(uint128).max) / 2',
            'SecurityPoolUtils.BPS_DENOMINATOR * (uncertainty - protocolFee - reporterFee)',
            'REPORT_SECURITY_MULTIPLIER_BPS * (OPEN_ORACLE_PERCENTAGE_PRECISION + uncertainty)',
            'Math.mulDiv(maximumReport, denominator, numerator) / DISPUTE_GAS_UNITS',
            'require(settlementFeeMultiplierBps >= SecurityPoolUtils.BPS_DENOMINATOR,',
            '(uint256(type(uint96).max) - REQUEST_BOUNTY_OFFSET_ATTO_ETH) / settlementGasUnits(FEED_SETTLEMENT_CALLBACK_GAS)',
            'Math.mulDiv(maximumAllowance + 1, 10_000, settlementFeeMultiplierBps, Math.Rounding.Ceil) - 1',
            'return Math.min(reportMaximum, bountyMaximum);',
        ],
        'conservativePrice': [
            'require(uncertainty < OPEN_ORACLE_PERCENTAGE_PRECISION,',
            'Math.mulDiv(type(uint256).max, OPEN_ORACLE_PERCENTAGE_PRECISION - uncertainty, OPEN_ORACLE_PERCENTAGE_PRECISION)',
            'require(price <= maximumPrice,',
            'Math.mulDiv(price, OPEN_ORACLE_PERCENTAGE_PRECISION, OPEN_ORACLE_PERCENTAGE_PRECISION - uncertainty, Math.Rounding.Ceil)',
        ],
    },
    'OraclePriceTypes': {
        'settlementGasUnits': [
            'Math.ceilDiv((callbackGas + callbackGas / 63 + BASE_SETTLEMENT_GAS_ALLOWANCE) * SETTLEMENT_GAS_BUFFER_BPS, 10_000) + REWARD_COLLECTION_GAS_ALLOWANCE',
        ],
    },
    'SecurityPoolUniformPriceRepairAuction': {
        'startRepairAuction': [
            'lotAttoEth_ > 0 && targetLots_ <= type(uint128).max / lotAttoEth_',
            'inventoryAttoRep_ <= Constants.MAX_ATTO_REP',
            'inventoryAttoRep_ - (inventoryAttoRep_ % repGrid_)',
        ],
        'previewFinalization': ['require(initialized(),', 'require(maximumFilledLots <= targetLots,',
                                'require(floorAttoRepPerLot % repGrid == 0,'],

        'finalize': ['previewFinalization(maximumFilledLots, floorAttoRepPerLot)'],
    },
}
PROOFS = {
    'canonical_step', 'canonical_replay', 'selected_at_close', 'capital_reads', 'eligible_operands',
    'choices_closed', 'capital_after_choices', 'native_after_close', 'quote_after_close',
    'close_operands', 'live_eligibility', 'final_day_eligible', 'example_constructor_bounds', 'example_opening',
    'expired_edge_example',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(args, **kwargs):
    return subprocess.check_output(args, text=True, timeout=120, **kwargs)


def checked_inputs():
    sources = {}
    vendor = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
    for entry in (HERE / 'inputs.sha256').read_text().splitlines():
        digest, path = entry.split()
        contents = (ROOT / path).read_bytes()
        require(hashlib.sha256(contents).hexdigest() == digest, f'{BASELINE} input drift: {path}')
        if not path.endswith('.sol'):
            continue
        key = path.removeprefix('solidity/')
        value = contents.decode().replace('\r\n', '\n')
        if key.startswith('contracts/statoblast/openOracle/'):
            value = value.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[key] = {'content': value}
        if key.startswith(vendor):
            sources['@openzeppelin/contracts/' + key.removeprefix(vendor)] = sources[key]
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    matches = re.findall(r'id="inv-20".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require([' '.join(entry.split()) for entry in matches] == [CLAIM], 'INV-20 catalogue drift')
    return sources


def bind_extra(sources, compiled):
    for module, functions in EXTRA.items():
        owner = Path(module).name
        path = f'contracts/statoblast/{module}.sol'
        nodes = compiled[path]['ast']['nodes']
        members = [member for node in nodes
                   if node.get('name') == owner and node['nodeType'] == 'ContractDefinition'
                   for member in node['nodes']]
        for name, anchors in functions.items():
            function, = (node for node in [*members, *nodes]
                         if node['nodeType'] == 'FunctionDefinition'
                         and (node.get('name') == name or node.get('kind') == name))
            start, length, _ = map(int, function['src'].split(':'))
            source = sources[path]['content'].encode()[start:start + length].decode()
            source = ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', source, flags=re.S).split())
            for anchor in anchors:
                _, found, source = source.partition(anchor)
                require(found, f'Missing typed source anchor {owner}.{name}: {anchor}')


def definitions(sources, published):
    def constant(file, name):
        source = sources[file]['content']
        value, = re.findall(rf'\b{name}\s*=\s*([^;]+);', source)
        parts = value.replace('_', '').split()
        units = {'days': 86400, 'weeks': 604800, 'minutes': 60, 'hours': 3600}
        if len(parts) == 2:
            return int(parts[0]) * units[parts[1]]
        if 'e' in parts[0]:
            base, exponent = map(int, parts[0].split('e'))
            return base * 10 ** exponent
        return int(parts[0])

    core = 'contracts/'
    pool = core + 'statoblast/'
    schedule = core + 'Constants.sol'
    entries = [
        ('choiceTime', schedule, 'FORK_CHOICE_TIME'),
        ('recapTime', schedule, 'FORK_RECAPITALIZATION_TIME'),
        ('response', schedule, 'FORK_RESPONSE_TIME'),
        ('divider', pool + 'SharedPoolPriceFeed.sol', 'OPEN_INTEREST_DIVIDER'),
        ('pricePrecision', pool + 'SecurityPoolUtils.sol', 'PRICE_PRECISION'),
    ]
    inv20 = ['import Lean', 'namespace Inv20', 'def day : Nat := 86400']
    adapter = sources[pool + 'SecurityPoolRepairAuction.sol']['content']
    allow, = re.findall(r'constant ALLOW_EXPIRED_QUOTE = (true|false);', adapter)
    inv20.append(f'def allowExpired : Bool := {allow}')
    fresh, = re.findall(r'constant REQUIRE_FRESH_QUOTE = (true|false);', adapter)
    inv20.extend(f'def {lean} : Nat := {constant(file, sol)}' for lean, file, sol in entries)
    inv20.extend([published['PROJECTION'], 'end Inv20'])
    types = pool + 'OraclePriceTypes.sol'
    extras = [
        ('ordinaryValidity', types, 'PRICE_VALID_FOR_SECONDS'),
        ('sepoliaValidity', types, 'SEPOLIA_PRICE_VALID_FOR_SECONDS'),
        ('uncertaintyScale', types, 'OPEN_ORACLE_PERCENTAGE_PRECISION'),
        ('bps', pool + 'SecurityPoolUtils.sol', 'BPS_DENOMINATOR'),
        ('minimumSecurityMultiplier', pool + 'SecurityPoolUtils.sol', 'MINIMUM_SECURITY_MULTIPLIER_BPS'),
        ('maxRep', schedule, 'MAX_ATTO_REP'),
        ('disputeMultiplierMinimum', pool + 'openOracle/OpenOracle.sol', 'MULTIPLIER_PRECISION'),
        ('reportSecurityMultiplier', pool + 'OraclePriceMath.sol', 'REPORT_SECURITY_MULTIPLIER_BPS'),
        ('disputeGas', pool + 'OraclePriceMath.sol', 'DISPUTE_GAS_UNITS'),
        ('callbackGas', types, 'FEED_SETTLEMENT_CALLBACK_GAS'),
        ('baseSettlementGas', types, 'BASE_SETTLEMENT_GAS_ALLOWANCE'),
        ('settlementGasBuffer', types, 'SETTLEMENT_GAS_BUFFER_BPS'),
        ('rewardCollectionGas', types, 'REWARD_COLLECTION_GAS_ALLOWANCE'),
        ('bountyOffset', types, 'REQUEST_BOUNTY_OFFSET_ATTO_ETH'),
    ]
    return '\n'.join(inv20), f'def requireFresh : Bool := {fresh}\n' + '\n'.join(
        f'def {lean} : Nat := {constant(file, sol)}' for lean, file, sol in extras)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default=os.environ.get('LEAN', 'lean'))
    parser.add_argument('--solc', default=os.environ.get('SOLC_035', 'solc-0.8.35'))
    args = parser.parse_args()
    lean = Path(shutil.which(args.lean) or args.lean).resolve()
    solc = Path(shutil.which(args.solc) or args.solc).resolve()
    require(run([lean, '--version']).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    require('Version: 0.8.35+commit.47b9dedd.' in run([solc, '--version']), 'Expected native solc 0.8.35')
    sources = checked_inputs()
    published = runpy.run_path(str(HERE.parent / 'bind_source.py'))
    request = {'language': 'Solidity', 'sources': sources,
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    result = json.loads(run([solc, '--standard-json'], input=json.dumps(request)))
    errors = [issue['formattedMessage'] for issue in result.get('errors', []) if issue['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    published['bind'](sources, result['sources'])
    bind_extra(sources, result['sources'])
    inv20, extra = definitions(sources, published)
    with tempfile.TemporaryDirectory(prefix='inv20-close-') as tmp:
        work = Path(tmp)
        (work / 'Inv20Source.lean').write_text(inv20)
        (work / 'CloseConstants.lean').write_text(extra)
        shutil.copy(HERE.parent / 'Inv20.lean', work)
        shutil.copy(HERE.parents[1] / 'inv28/Inv28.lean', work)
        env = dict(os.environ, LEAN_PATH=str(work))
        for module in ('Inv20Source', 'CloseConstants', 'Inv20', 'Inv28'):
            run([lean, '-DwarningAsError=true', '-o', f'{module}.olean', f'{module}.lean'], cwd=work, env=env)
        output = subprocess.run([lean, '-DwarningAsError=true', HERE / 'Proof.lean'],
                                cwd=work, env=env, text=True, capture_output=True)
        print(output.stdout, end='')
        require(output.returncode == 0, output.stderr or 'Lean failed')
        found = set()
        for line in output.stdout.splitlines():
            match = re.fullmatch(r"'ClosingRead\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
            require(match is not None, f'Unexpected proof output: {line}')
            name, axioms = match.groups()
            require(name in PROOFS - found, f'Unexpected proof: {name}')
            require(not axioms or set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                    f'Unexpected axioms: {line}')
            found.add(name)
        require(found == PROOFS, f'Missing proofs: {PROOFS - found}')


if __name__ == '__main__':
    main()
