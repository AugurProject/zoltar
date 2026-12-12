"""Replay the source binding and Lean refinement without Git or build artifacts."""

import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
SHARE = 'contracts/statoblast/tokens/ShareToken.sol'
COORDINATOR = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_write_operands(ast, content):
    """Check statement operands in compiler traversal order."""
    contract, = [
        node for node in ast['nodes']
        if node['nodeType'] == 'ContractDefinition' and node['name'] == 'ShareToken'
    ]
    functions = {
        node['name']: node['body'] for node in contract['nodes']
        if node['nodeType'] == 'FunctionDefinition' and node.get('body')
    }
    raw = content.encode('utf-8')

    def source(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(raw[start:start + length].decode('utf-8').split())

    def operands(node):
        kind = node['nodeType']
        if kind == 'Block':
            return [item for stmt in node['statements'] for item in operands(stmt)]
        if kind == 'ForStatement':
            return [source(node['initializationExpression']), source(node['condition']),
                    source(node['loopExpression']), *operands(node['body'])]
        if kind == 'IfStatement':
            return [source(node['condition']), *operands(node['trueBody'])]
        if kind in {'VariableDeclarationStatement', 'ExpressionStatement', 'Return', 'Continue'}:
            return [source(node)]
        if kind == 'EmitStatement':
            return []
        raise SystemExit(f'Unexpected recovery AST node: {kind}')

    loop = ['uint8 outcome', 'outcome < Constants.NUM_OUTCOMES', 'outcome++']
    token_id = 'uint256 id = TokenId.getTokenId(sourceUniverse, BinaryOutcomes.BinaryOutcome(outcome))'
    expected = {
        '_spendSecurityPoolRecoveryRights': [
            'SourceAccount storage account = sourceAccounts[id][holder]',
            'uint256 credits = account.recoveryCredits',
            'amount <= credits',
            'account.recoveryCredits = credits - amount',
            'return;',
            'uint256 spent = account.recoverySourceSpent + (amount - credits)',
            'require(spent <= balanceOf(holder, id), insufficientReason)',
            'account.recoveryCredits = 0',
            'account.recoverySourceSpent = spent',
            'account.balanceLocked = true',
        ],
        'transferSecurityPoolRecoveryRights': [
            '_requireSecurityPoolRecoverySource(sourceUniverse)',
            "require(recipient != address(0) && recipient != msg.sender, 'Recovery recipient must be another nonzero account')",
            'bool transferred', *loop,
            'uint256 amount = amountsAttoShares[outcome]', 'amount == 0', 'continue',
            'transferred = true', token_id,
            "_spendSecurityPoolRecoveryRights(id, msg.sender, amount, 'Insufficient recovery rights')",
            'sourceAccounts[id][recipient].recoveryCredits += amount',
            "require(transferred, 'Recovery transfer amount is zero')",
        ],
        'consumeSecurityPoolRecoveryCompleteSets': [
            "require(msg.sender == address(_requireSecurityPoolRecoverySource(sourceUniverse).forkController()), 'Only security pool recovery authority')",
            "require(amountAttoShares != 0, 'Recovery amount is zero')", *loop, token_id,
            "_spendSecurityPoolRecoveryRights(id, holder, amountAttoShares, 'Recovery requires unclaimed complete sets')",
            'cumulativeClaimedAttoShares = recoveredCompleteSetShares[sourceUniverse][holder] + amountAttoShares',
            'recoveredCompleteSetShares[sourceUniverse][holder] = cumulativeClaimedAttoShares',
        ],
    }
    for name, statements in expected.items():
        actual = operands(functions[name])
        require(actual == statements, f'Unexpected recovery operands for {name}: {actual}')


def check_source(solc):
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, 'Expected native solc 0.8.39')

    manifest = (HERE / 'sources.sha256').read_text(encoding='utf-8').splitlines()
    sources = {}
    vendor = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
    for line in manifest:
        digest, path = line.split('  ', 1)
        data = (REPO / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'Pinned source changed: {path}')
        if path.startswith('solidity/'):
            key = path.removeprefix('solidity/')
            content = data.decode('utf-8')
            # The main compiler profile compiles the oracle's exact 0.8.28 pragma as 0.8.39.
            if key.startswith('contracts/statoblast/openOracle/'):
                content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
            sources[key] = {'content': content}
            if key.startswith(vendor):
                sources['@openzeppelin/contracts/' + key.removeprefix(vendor)] = sources[key]

    published = runpy.run_path(str(HERE.parent / 'check.py'))
    published['check_catalogue']()

    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    # An empty base path in an isolated directory keeps unresolved imports from
    # silently reading additional files from the checkout.
    with tempfile.TemporaryDirectory(prefix='inv14-solc-') as scratch:
        output = json.loads(subprocess.check_output(
            [solc, '--standard-json'], input=json.dumps(request), text=True, cwd=scratch,
        ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    require(COORDINATOR in output['sources'], 'Missing compiled coordinator')
    check_write_operands(output['sources'][SHARE]['ast'], sources[SHARE]['content'])


def check_lean(lean):
    env = {k: v for k, v in os.environ.items() if k not in ('LEAN_PATH', 'LEAN_SRC_PATH')}
    version = subprocess.check_output([lean, '--version'], text=True, env=env)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    base = [lean, '-j1', '-DwarningAsError=true']
    with tempfile.TemporaryDirectory(prefix='inv14-rights-') as scratch:
        subprocess.run(
            [*base, f'--root={HERE.parent}', '-o', 'Inv14.olean', str(HERE.parent / 'Inv14.lean')],
            env=env, cwd=scratch, check=True, stdout=subprocess.DEVNULL,
        )
        result = subprocess.run(
            [*base, f'--root={HERE}', str(HERE / 'RightsWrites.lean')],
            env={**env, 'LEAN_PATH': scratch}, cwd=scratch, text=True, stdout=subprocess.PIPE,
        )
    require(result.returncode == 0, result.stdout)
    expected = {
        'key_eq', 'key_packing', 'commit_frame', 'debit_effect', 'consume_refines', 'consumed_at_keys',
        'transfer_refines', 'transfer_all_refines', 'forwarded_at_keys',
    }
    for line in result.stdout.splitlines():
        report = re.fullmatch(
            r"'Inv14\.RightsWrites\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        require(report is not None, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in expected, f'Unexpected Lean entrypoint: {name}')
        require(not axioms or set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                f'Unexpected axioms: {line}')
        expected.remove(name)
    require(not expected, f'Missing Lean audit reports: {sorted(expected)}')
    print(result.stdout, end='')


if __name__ == '__main__':
    check_source(os.environ.get('SOLC_039', 'solc-0.8.39'))
    check_lean(os.environ.get('LEAN', 'lean'))
    print('INV-14 source and committed rights writes replay passed')
