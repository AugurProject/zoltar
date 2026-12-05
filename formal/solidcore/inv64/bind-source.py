"""Check the Solidity boundary of the INV-64 projection and emit its arithmetic."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

BASELINE = 'de4776bf5475d37aee5fe609764b6f04eac959f6'
ROOT = 'solidity/contracts/'
ORACLE = 'contracts/statoblast/openOracle/'
VENDOR = ORACLE + 'openzeppelin/contracts/'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def compile_sources(repo, compiler):
    git = ['git', '-C', str(repo)]
    entries = subprocess.check_output(
        [*git, 'ls-tree', '-rz', BASELINE, '--', ROOT], text=True
    ).split('\0')
    sources = {}
    for entry in filter(None, entries):
        metadata, path = entry.split('\t', 1)
        if not path.endswith('.sol'):
            continue
        _, kind, oid = metadata.split()
        contents = (repo / path).read_bytes()
        header = f'blob {len(contents)}\0'.encode()
        actual = hashlib.sha1(header + contents).hexdigest()
        require(kind == 'blob' and actual == oid, f'Solidity differs from {BASELINE}: {path}')
        key = path.removeprefix('solidity/')
        content = contents.decode().replace('\r\n', '\n')
        if key.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[key] = content
        if key.startswith(VENDOR):
            sources['@openzeppelin/contracts/' + key.removeprefix(VENDOR)] = content

    version = subprocess.check_output([compiler, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, version)
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': value} for key, value in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output(
        [compiler, '--standard-json'], input=json.dumps(request), text=True
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources, output['sources']


def bind(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    roots = {Path(key).stem: entry['ast']['nodes']
             for key, entry in compiled.items()
             if key.startswith('contracts/') and '/openOracle/' not in key}

    def member(file, name, contract=None, kind='FunctionDefinition'):
        nodes = roots[file]
        if contract is not None:
            nodes, = (node['nodes'] for node in nodes
                      if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        node, = (node for node in nodes if node['nodeType'] == kind and node['name'] == name)
        return node

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(sources[files[file_id]].encode()[start:start + length].decode().split())

    def statements(file, name, *expected, free=False, contract=None):
        node = member(file, name, None if free else contract or file)
        actual = [fragment(stmt).removesuffix(';') for stmt in node['body']['statements']]
        require(actual == [item.removesuffix(';') for item in expected],
                f'{file}.{name} has unexpected statements: {actual}')
        return node

    def contains(file, name, *expected, contract=None):
        body = fragment(member(file, name, contract or file)['body'])
        for excerpt in expected:
            _, found, body = body.partition(excerpt)
            require(found, f'{file}.{name} lacks ordered source clause: {excerpt}')

    ledger = 'SecurityPoolCapitalLedger'
    deposit = statements(ledger, 'deposit', '_deposit(amount);')
    combined = statements(ledger, 'depositAndSetHealthTarget', '_deposit(amount);',
                          '_setHealthTarget(targetHealthFactorBps);')
    for entry in (deposit, combined):
        require(entry['visibility'] == 'external'
                and [item['modifierName']['name'] for item in entry['modifiers']] == ['nonReentrant'],
                f"Unexpected entry modifiers: {entry['name']}")
    internal = statements(
        ledger, '_deposit',
        '_requireOpen();',
        'address owner = _capitalOwner();',
        "require(owner != forkAuthority && amount > 0, 'Invalid capital deposit');",
        '_checkpointAccounting();',
        '_settleOwner(owner);',
        'Owner storage account = owners[owner].account;',
        'if (account.positionId == 0) { account.freeAttoRep += amount; totalFreeAttoRep += amount; } else { '
        'SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(account.positionId); '
        '// An owner may rescue its liquidating position in place, as a takeover from another of its '
        '// addresses could. The rescue must hold at the takeover repair price under a fresh price. '
        'if (position.maxHealthyPrice < liquidationPrice) { _requireFresh(); '
        'require(maximumHealthyPriceOf(position.rep + amount, position.commitment, securityMultiplierBps) '
        ">= conservativePrice, 'Deposit must fully rescue the liquidating position'); } "
        '_replace(account.positionId, position.rep + amount, position.commitment); }',
        'repToken().safeTransferFrom(owner, address(this), amount);',
        'emit PrincipalDeposited(owner, amount);',
    )
    for entry in (deposit, combined):
        call = entry['body']['statements'][0]['expression']
        require(call['expression']['referencedDeclaration'] == internal['id'],
                'Entry does not resolve to the checked _deposit')
    statements(ledger, '_requireFresh', "require(isPriceValid(), 'Capital price stale');")
    state = 'SecurityPoolCapitalState'
    statements(state, 'isPriceValid', 'return block.timestamp < priceValidUntil;')
    statements(state, '_capitalOwner',
               'return msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender;')
    statements(ledger, 'executeReportOperation',
               "require(msg.sender == ICapitalLedgerAccounting(securityPool).priceFeed(universeId()), 'Only canonical shared feed');",
               "require(!entered && reportOwner == address(0) && sponsor != address(0), 'Capital operation active');",
               'reportOwner = sponsor;', '(bool success, bytes memory result) = address(this).call(data);',
               'if (!success) DelegateCall.bubbleRevert(result);', 'reportOwner = address(0);')
    statements(
        ledger, '_replace',
        'uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, securityMultiplierBps);',
        'commitmentIndex.replace(id, rep, commitment, maxPrice);',
        'if (commitment == 0 || (isPriceValid() && maxPrice >= liquidationPrice)) commitmentIndex.clearLiquidation(id);',
    )
    pool = 'SecurityPool'
    contains(pool, '_createCapital',
             'capital = deployers.capital.create(capitalImplementation, universeId)',
             'capital.initialize(deployers.commitments.create(address(capital))',
             'capitalLedger[universeId] = capital')
    contains('SecurityPoolModuleDeployers', 'create',
             'implementation.securityPool() == msg.sender',
             'implementation.zoltar().getRepToken(universeId)',
             'SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(universeId, rep))',
             contract='SecurityPoolCapitalLedgerDeployer')
    contains(state, 'repToken', 'SecurityPoolBoundClones.universeBindings()', 'return IERC20(token)')
    contains(state, '_settleOwner', 'Owner storage account = owners[owner].account',
             'uint96 id = account.positionId', 'commitmentIndex.claim(id)',
             'if (commitment == 0) account.positionId = 0')
    feed = 'SharedPoolPriceFeed'
    statements(feed, '_isFreshPriceTimestamp',
               'return priceTimestamp != 0 && priceTimestamp + priceValidityWindowSeconds() > block.timestamp;')
    contains(feed, '_validateSettledReport',
             'priceTimestamp = uint256(finalReportTimestamp) + settlementTime',
             "if (!_isFreshPriceTimestamp(priceTimestamp)) return ('Report stale', 0, 0)",
             'price = Math.mulDiv(amount2, SecurityPoolUtils.PRICE_PRECISION, amount1)')
    contains(feed, '_completeReport', 'lastPrice = candidatePrice',
             'onSharedPriceAccepted(universeId(), candidatePrice, uint48(priceTimestamp + validForSeconds))',
             '_executeReportOperations(reportId, candidate.sponsor)')
    contains(feed, '_isReportOperation', 'selector == SecurityPoolCapitalLedger.deposit.selector',
             'selector == SecurityPoolCapitalLedger.depositAndSetHealthTarget.selector')
    contains(feed, '_executeReportOperations', 'capitalLedger(universeId())',
             'abi.encodeCall(IReportOperations.executeReportOperation, (sponsor, ownerData))',
             '(success, ) = ledger.call')
    contains(pool, 'onSharedPriceAccepted',
             'msg.sender == factory.sharedPriceFeeds(address(this), universeId)',
             'capitalLedger[universeId].acceptPrice(price, validUntil)')
    contains(ledger, 'acceptPrice', 'msg.sender == securityPool',
             'abi.encodeCall(lifecycleDelegate.acceptPrice, (feed, price, validUntil))')
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    contains(lifecycle, 'acceptPrice',
             'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty)',
             'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty)',
             'priceValidUntil = validUntil', 'commitmentIndex.observeHealthy(liquidationPrice)')
    contains(lifecycle, 'takeOver', 'liquidationPrice, conservativePrice, securityMultiplierBps')
    contains(lifecycle, 'setHealthTarget', 'Owner storage owner = owners[ownerAddress].account',
             'owner.targetHealthFactorBps = targetHealthFactorBps')
    contains('SafeERC20Ops', 'safeTransferFrom',
             'abi.encodeCall(IERC20.transferFrom, (sender, receiver, amount))')
    contains('ERC20', 'transferFrom', '_spendAllowance(from, spender, value)',
             '_transfer(from, to, value)')

    index = 'SecurityPoolCommitmentIndex'
    contains(index, 'replace', '_touch(id)', 'Position storage position = positions[id]',
             'Node storage leaf = nodes[position.node]', 'leaf.rep = rep',
             'leaf.commitment = commitment', 'leaf.price = maxHealthyPrice', '_reinsert(position)')
    statements(index, 'requiredRepOf',
               "require(health >= SecurityPoolUtils.BPS_DENOMINATOR && price > 0, 'Invalid health or price');",
               'uint256 base = Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil);',
               'base = Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);',
               'return Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);',
               free=True)
    statements(index, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')
    statements(
        index, '_distressObservation',
        'uint256 cursor = positions[id].node;',
        'Node storage leaf = nodes[cursor];',
        'if (cursor == 0 || leaf.commitment == 0 || leaf.retired || leaf.price >= observedPrice) return 0;',
        'uint64 epoch = uint64(Math.max(healthEpoch(id), positions[id].healthyMutationEpoch));',
        'if (epoch == healthObservationEpoch) return 0;',
        'return epoch + 1;',
    )
    statements(index, 'liquidationStarted', 'uint64 observation = _distressObservation(id);',
               'return observation == 0 ? 0 : uint48(Math.max(_auctionStart(id, observation), distressRestart));')
    statements(index, 'liquidationElapsed', 'uint64 observation = _distressObservation(id);',
               'return observation == 0 ? 0 : block.timestamp - _auctionStart(id, observation);')
    statements(index, 'maximumHealthyPriceOf',
               'if (commitment == 0) return type(uint256).max;',
               'return repBackedAmount(rep, multiplier, commitment);', free=True)
    statements(index, 'repBackedAmount',
               'return Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor);',
               free=True)
    price = 'OraclePriceMath'
    liquidation = member(price, 'liquidationPrice', price)
    conservative = member(price, 'conservativePrice', price)
    require(fragment(liquidation['body']['statements'][-1]) ==
            'return Math.mulDiv(price, OPEN_ORACLE_PERCENTAGE_PRECISION, OPEN_ORACLE_PERCENTAGE_PRECISION + uncertainty)',
            'Unexpected liquidation price formula')
    require(fragment(conservative['body']['statements'][-1]) ==
            'return Math.mulDiv(price, OPEN_ORACLE_PERCENTAGE_PRECISION, OPEN_ORACLE_PERCENTAGE_PRECISION - uncertainty, Math.Rounding.Ceil)',
            'Unexpected conservative price formula')

    def constant(file, name, contract=None):
        value = member(file, name, contract, 'VariableDeclaration')['value']
        require(value['nodeType'] == 'Literal', f'{name} must be a literal')
        literal = value['value'].replace('_', '')
        require(re.fullmatch(r'\d+(e\d+)?', literal), f'Unsupported literal: {literal}')
        mantissa, _, exponent = literal.partition('e')
        return int(mantissa) * 10 ** int(exponent or '0')

    utils = 'SecurityPoolUtils'
    bps = constant(utils, 'BPS_DENOMINATOR', utils)
    precision = constant(utils, 'PRICE_PRECISION', utils)
    oracle_precision = constant('OraclePriceTypes', 'OPEN_ORACLE_PERCENTAGE_PRECISION')
    print(f'''-- Generated by bind-source.py from {BASELINE}.
namespace Inv64
def bps : Nat := {bps}
def precision : Nat := {precision}
def oraclePrecision : Nat := {oracle_precision}
def ceilDiv (n d : Nat) : Nat := (n + d - 1) / d
def liquidation (p u : Nat) : Nat := p * oraclePrecision / (oraclePrecision + u)
def repair (p u : Nat) : Nat := ceilDiv (p * oraclePrecision) (oraclePrecision - u)
def maxHealthy (rep k multiplier : Nat) : Nat :=
  if k = 0 then 2 ^ 256 - 1 else (rep * bps / multiplier) * precision / k
end Inv64''')


if __name__ == '__main__':
    repo, compiler = Path(sys.argv[1]), sys.argv[2]
    bind(*compile_sources(repo, compiler))
