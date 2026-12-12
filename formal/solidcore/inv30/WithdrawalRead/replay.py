"""Replay the source-bound INV-30 withdrawal valuation slice."""
import argparse
from hashlib import sha256
import importlib.util
import json
import os
from pathlib import Path
import re
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OBSERVATION = HERE.parent.parent / 'inv28' / 'ObservationWrites'
STATO = 'solidity/contracts/statoblast/'
LEDGER = 'SecurityPoolCapitalLedger'
DELEGATE = 'SecurityPoolCapitalLifecycleDelegate'
STATE = 'SecurityPoolCapitalState'
CLAIM = (
    'A secondary accepted growth proof can constrain the sponsoring owner’s withdrawals '
    'during that accepted epoch. The owner’s minimum price reflects the higher applicable '
    'price. A later accepted epoch invalidates the earlier overlay.'
)
THEOREMS = {
    'withdrawal_reads_growth_slot', 'equal_time_batch_then_withdrawal',
    'newer_checkpoint_then_withdrawal',
}


def observation_replay():
    spec = importlib.util.spec_from_file_location('observation_writes', OBSERVATION / 'replay.py')
    module = importlib.util.module_from_spec(spec)
    exec(compile(Path(spec.origin).read_bytes(), spec.origin, 'exec'), module.__dict__)
    return module


def compile_ledger(upstream, solc, sources):
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': value} for path, value in sources.items()},
        'settings': {
            'remappings': [f'@openzeppelin/={STATO}openOracle/openzeppelin/'],
            'outputSelection': {
                '*': {'': ['ast']},
                **{f'{STATO}{name}.sol': {name: ['storageLayout']} for name in (LEDGER, DELEGATE)},
            },
        },
    }
    result = json.loads(upstream.run([solc, '--standard-json'], input=json.dumps(request), cwd=ROOT))
    errors = [issue['formattedMessage'] for issue in result.get('errors', []) if issue['severity'] == 'error']
    upstream.require(not errors, '\n'.join(errors))
    return result


def bind_ledger(upstream, result, sources):
    require, named, walk = upstream.require, upstream.named, upstream.walk
    asts = result['sources']
    contents = {entry['id']: sources[path].encode() for path, entry in asts.items()}

    def syntax(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + length].decode().split())

    def unit(name):
        return asts[f'{STATO}{name}.sol']['ast']['nodes']

    def contract(name, file=None):
        return named(unit(file or name), name, 'ContractDefinition')

    state = contract(STATE)
    owners = named(state['nodes'], 'owners', 'VariableDeclaration')
    epoch = named(state['nodes'], 'acceptedPriceEpoch', 'VariableDeclaration')
    canonical = named(state['nodes'], 'conservativePrice', 'VariableDeclaration')
    funding = named(state['nodes'], 'FundingPrice', 'StructDefinition')

    def fn(name, member):
        return named(contract(name)['nodes'], member, 'FunctionDefinition')

    def contains(function, *parts, refs=()):
        body = function['body']
        code = syntax(body)
        for part in parts:
            require(part in code, f'Missing {function["name"]} source edge: {part}')
        for declaration in refs:
            require(any(node.get('referencedDeclaration') == declaration['id'] for node in walk(body)),
                    f'Missing {function["name"]} declaration edge: {declaration["name"]}')

    capital_owner = fn(STATE, '_capitalOwner')
    valuation = fn(STATE, 'ownerConservativePrice')
    require(capital_owner['body']['statements'][0]['nodeType'] == 'Return', 'Owner resolver changed')
    contains(capital_owner, 'msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender',
             refs=(named(state['nodes'], 'reportOwner', 'VariableDeclaration'),))
    contains(valuation, 'owners[owner].fundingPrice.epoch == acceptedPriceEpoch ? '
             'Math.max(conservativePrice, owners[owner].fundingPrice.floor) : conservativePrice',
             refs=(owners, epoch, canonical))
    contains(fn(LEDGER, 'setCommitmentWithReport'), '_setCommitment(commitment, reportId, USE_FUNDED_REPORT)')
    authorize = fn(DELEGATE, 'authorize')
    withdraw = fn(DELEGATE, 'withdrawPrincipal')
    accept = fn(DELEGATE, 'acceptPrice')
    for function in (authorize, withdraw, accept):
        require([node['modifierName']['name'] for node in function['modifiers']] == ['onlyDelegateCall'],
                f'Expected protected delegate entry {function["name"]}')
    contains(fn(LEDGER, '_setCommitment'), 'if (commitment >= position.commitment)',
             'DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.authorize, '
             '(commitment, reportId, useReport, position.rep, position.commitment)))', refs=(authorize,))
    contains(authorize, 'if (useReport)', 'feed.reportAuthorization(reportId, '
             'Math.max(demandAttoEth, totalCommitment - oldCommitment + commitment))',
             'require(epoch == acceptedPriceEpoch',
             'owners[_capitalOwner()].fundingPrice = '
             'FundingPrice(Math.max(ownerConservativePrice(_capitalOwner()), reportPrice), epoch)',
             refs=(owners, epoch, funding, capital_owner, valuation))
    contains(fn(LEDGER, 'withdrawPrincipal'), '_checkpointAccounting()',
             '_serveRetirement(owners[_capitalOwner()].account.positionId)',
             'DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.withdrawPrincipal, '
             '(amount, recipient)))', refs=(withdraw, owners, capital_owner))
    required = fn(DELEGATE, '_requiredRep')
    contains(withdraw, '_settleOwner(_capitalOwner())', 'Owner storage owner = owners[_capitalOwner()].account',
             'uint256 free = Math.min(amount, owner.freeAttoRep)',
             'uint256 pledged = amount - free', 'if (pledged != 0)',
             'position = commitmentIndex.accountOf(owner.positionId)',
             'pledged <= position.rep && position.rep - pledged >= _requiredRep(position.commitment, _target(owner), multiplier)',
             refs=(owners, capital_owner, required, fn(STATE, '_target')))
    required_of = named(unit('SecurityPoolCommitmentIndex'), 'requiredRepOf', 'FunctionDefinition')
    contains(required, 'requiredRepOf(commitment, ownerConservativePrice(_capitalOwner()), multiplier, health)',
             refs=(required_of, valuation, capital_owner))
    contains(required_of, 'Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil)',
             'Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil)',
             'Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil)')
    utils = contract('SecurityPoolUtils')['nodes']
    for name, value in [('PRICE_PRECISION', '1e18'), ('BPS_DENOMINATOR', '10_000')]:
        require(syntax(named(utils, name, 'VariableDeclaration')['value']) == value, f'Changed {name}')

    contains(fn('DelegateCall', 'invoke'), 'target.delegatecall(callData)', 'if (!success) bubbleRevert(returnData)')
    contains(fn(LEDGER, 'executeReportOperation'), '_isReportOperation(bytes4(data))',
             'reportOwner = sponsor', 'address(this).call(data)', 'if (!success) DelegateCall.bubbleRevert(result)',
             'reportOwner = address(0)')
    dispatch = fn('SharedPoolPriceFeed', '_executeReportOperations')
    contains(fn('SharedPoolPriceFeed', '_completeReport'),
             'reports[reportId].outcome = accepted ? REPORT_ACCEPTED : REPORT_REJECTED',
             'if (accepted || canonicalOperations) _executeReportOperations(reportId, candidate.sponsor)',
             refs=(dispatch,))
    contains(dispatch, 'operationBatches[reportId]', 'operation = batch.operations[index]',
             'capitalLedger(universeId())', 'abi.encodeCall(IReportOperations.executeReportOperation, (sponsor, operation.data))',
             'ledger.call{gas: operation.gasLimit}(data)')
    # The ledger, not the feed, admits only its listed report operations.
    contains(fn(LEDGER, '_isReportOperation'), 'selector == this.setCommitmentWithReport.selector',
             'selector == this.withdrawPrincipal.selector')
    modifier = named(contract(LEDGER)['nodes'], 'onlyPriceFeed', 'ModifierDefinition')
    require("require(msg.sender == ISecurityPool(securityPool()).priceFeed(universeId()), 'Only canonical shared feed')"
            in syntax(modifier['body']), 'Ledger feed authentication changed')
    for name in ('executeReportOperation', 'acceptPrice'):
        require([node['modifierName']['name'] for node in fn(LEDGER, name)['modifiers']] == ['onlyPriceFeed'],
                f'Expected the canonical-feed guard on {name}')
    contains(fn('SharedPoolPriceFeed', 'reportAuthorization'),
             'candidate = reports[reportId]', 'candidate.outcome == REPORT_ACCEPTED',
             'storedGame(reportId)', 'return (conservativeReportPrice, acceptedEpoch)')
    accepted = named(contract('SharedPoolPriceFeed')['nodes'], 'REPORT_ACCEPTED', 'VariableDeclaration')
    require(syntax(accepted['value']) == '1', 'Changed accepted report outcome')
    contains(fn('SecurityPool', 'priceFeed'), 'factory.sharedPriceFeeds(address(this), universeId)')
    # The feed's newer accepted branch calls the ledger directly with the incremented epoch
    # and its immutable uncertainty.
    contains(fn('SharedPoolPriceFeed', '_completeReport'), 'acceptedEpoch++',
             'securityPool().capitalLedger(universeId()).acceptPrice(candidatePrice, '
             'uint48(priceTimestamp + validForSeconds), acceptedEpoch, targetPriceErrorForDispute)',
             refs=(fn(LEDGER, 'acceptPrice'),))
    contains(fn(LEDGER, 'acceptPrice'), '_checkpointAccounting()',
             'DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.acceptPrice, '
             '(price, validUntil, epoch, uncertainty)))', refs=(accept,))
    contains(accept, 'acceptedPriceEpoch = epoch',
             'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty)', refs=(epoch, canonical))

    def layout(name):
        data = result['contracts'][f'{STATO}{name}.sol'][name]['storageLayout']
        types = data['types']
        by_id = {entry['astId']: entry for entry in data['storage']}

        def word(field):
            require(field['offset'] == 0 and field['type'] == 't_uint256', 'Expected a full word')
            return int(field['slot'])

        mapping = by_id[owners['id']]
        mapping_type = types[mapping['type']]
        require(mapping['offset'] == 0 and mapping_type['encoding'] == 'mapping' and
                mapping_type['key'] == 't_address', 'Expected address-keyed owner mapping')
        owner_fields = types[mapping_type['value']]['members']
        price = next(field for field in owner_fields if field['label'] == 'fundingPrice')
        require(price['offset'] == 0, 'Expected aligned funding price')
        fields = {field['label']: field for field in types[price['type']]['members']}
        require({field['astId'] for field in fields.values()} ==
                {field['id'] for field in funding['members']}, 'Wrong funding struct')
        root = int(mapping['slot'])
        offset = int(price['slot'])
        return root, offset + word(fields['floor']), offset + word(fields['epoch']), word(by_id[epoch['id']]), word(by_id[canonical['id']])

    positions = layout(LEDGER)
    require(positions == layout(DELEGATE), 'Ledger and delegate price layouts disagree')
    return 'namespace LedgerLayout\n' + ''.join(
        f'def {name} : Nat := {value}\n' for name, value in zip(
            ('ownersRoot', 'floorOffset', 'epochOffset', 'acceptedEpoch', 'canonicalPrice'), positions
        )
    ) + 'end LedgerLayout\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    args.solc = str(Path(args.solc).resolve()) if '/' in args.solc else args.solc
    args.lean = str(Path(args.lean).resolve()) if '/' in args.lean else args.lean
    sources = {}
    for entry in (HERE / 'inputs.sha256').read_text().splitlines():
        digest, path = entry.split()
        contents = (ROOT / path).read_bytes()
        if sha256(contents).hexdigest() != digest:
            raise SystemExit(f'Baseline drift: {path}')
        if path.endswith('.sol'):
            sources[path] = contents.decode()
    upstream = observation_replay()
    require, run = upstream.require, upstream.run
    require('version 4.36.0,' in run([args.lean, '--version']), 'Expected Lean 4.36.0')
    require(re.search(r'^Version: 0\.8\.39\+', run([args.solc, '--version']), re.M), 'Expected solc 0.8.39')
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    claims = re.findall(r'<details\b[^>]*\bid="inv-30"[^>]*>(.*?)</details>', catalogue, re.S)
    require(len(claims) == 1, 'Expected one INV-30 catalogue entry')
    properties = re.findall(r'<div class="invariant-property">(.*?)</div>', claims[0], re.S)
    require([' '.join(prop.split()) for prop in properties] == [CLAIM], 'INV-30 catalogue property changed')

    observation_source = upstream.generate(*upstream.compile_sources(args.solc, upstream.pinned_sources()))
    # The main compiler profile compiles the oracle's exact 0.8.28 pragma as 0.8.39.
    for path in sources:
        if path.startswith(STATO + 'openOracle/'):
            sources[path] = sources[path].replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
    result = compile_ledger(upstream, args.solc, sources)
    require(result['sources'].keys() == sources.keys(), 'Unexpected compiler source closure')
    layout_source = bind_ledger(upstream, result, sources)
    modules = {
        'Inv28': (OBSERVATION.parent / 'Inv28.lean').read_text(),
        'Model': (OBSERVATION / 'Model.lean').read_text(),
        'BoundSource': observation_source,
        'Proof': (OBSERVATION / 'Proof.lean').read_text(),
        'Inv30': (HERE.parent / 'Inv30.lean').read_text(),
        'LedgerLayout': layout_source,
        'WithdrawalRead': (HERE / 'WithdrawalRead.lean').read_text(),
    }
    with tempfile.TemporaryDirectory(prefix='inv30-withdrawal-read-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for name, content in modules.items():
            (work / f'{name}.lean').write_text(content)
            output = run([args.lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                         cwd=work, env=env)
        audits = re.findall(
            r"^'Inv30\.WithdrawalRead\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
            output, re.M)
        require(len(audits) == len(THEOREMS) and {name for name, _ in audits} == THEOREMS,
                'Missing or duplicate withdrawal theorem audit')
        for theorem, axioms in audits:
            require(set(axioms.split(', ')) - {''} <= {'propext', 'Quot.sound'},
                    f'Unexpected axioms for {theorem}: {axioms}')
        print(output, end='')
    print('PASS: INV-30 canonical withdrawal read linkage')


if __name__ == '__main__':
    main()
