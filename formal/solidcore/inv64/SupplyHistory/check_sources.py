"""Replay the scoped consumer bindings and verify the child REP readers."""

from contextlib import redirect_stdout
import importlib.util
from pathlib import Path
import sys


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_readers(sources, asts):
    path = 'contracts/ERC20.sol'
    erc20 = next(node for node in asts[path]['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition' and node['name'] == 'ERC20')
    child = next(node for node in asts['contracts/ReputationToken.sol']['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition' and node['name'] == 'ReputationToken')
    contracts = {node['id']: node for unit in asts.values() for node in unit['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition'}

    def require(ok, message):
        if not ok:
            raise SystemExit(message)

    for getter, field, expression in (
        ('balanceOf', '_balances', '_balances[account]'),
        ('totalSupply', '_totalSupply', '_totalSupply'),
    ):
        definitions = [(base, node) for base in child['linearizedBaseContracts']
                       for node in contracts[base]['nodes']
                       if node['nodeType'] == 'FunctionDefinition' and node['name'] == getter
                       and node.get('body') is not None]
        require(len(definitions) == 1 and definitions[0][0] == erc20['id'],
                f'Unexpected child dispatch for {getter}')
        method = definitions[0][1]
        statements = method['body']['statements']
        require(len(statements) == 1 and statements[0]['nodeType'] == 'Return'
                and method['stateMutability'] == 'view' and method['visibility'] == 'public'
                and not method['modifiers'], f'Unexpected reader body for {getter}')
        returned = statements[0]['expression']
        start, length, _ = map(int, returned['src'].split(':'))
        require(sources[path].encode()[start:start + length].decode() == expression,
                f'Unexpected returned value for {getter}')
        base = returned['baseExpression'] if getter == 'balanceOf' else returned
        slot = next(node for node in erc20['nodes']
                    if node['nodeType'] == 'VariableDeclaration' and node['name'] == field)
        require(base.get('referencedDeclaration') == slot['id'], f'Unbound storage read for {getter}')


def main(root, work, solc, baseline):
    rescue = load('rescue', root / 'inv64/CanonicalRescue/bind.py')
    sources, asts = rescue.compile_sources(solc)
    rescue.check_dispatch(sources, asts)
    rescue.inv64.BASELINE = rescue.BASELINE
    with (work / 'Inv64Source.lean').open('w') as generated, redirect_stdout(generated):
        rescue.inv64.bind(sources, asts)
    check_readers(sources, asts)

    withdrawal = load('canonical', root / 'inv58/CanonicalWithdrawal/replay.py')
    withdrawal.BASELINE = baseline
    dependency = withdrawal.withdrawal_dependency()
    dependency.check_catalogue()
    dependency.bind_source(*dependency.compile_sources(solc))
    withdrawal.check_installation(dependency)
    withdrawal.check_weth(dependency, solc)
    print('Bound consumer dispatch and inherited child balanceOf/totalSupply readers')


if __name__ == '__main__':
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4])
