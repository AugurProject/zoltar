"""Bind the INV-19 projection to the current, typed Solidity source."""

import hashlib
import json
import subprocess
import sys
from pathlib import Path

BASELINE = '6b9947bbfea88b1730d7bb82846cbe6b410a1cba'
ORACLE = 'contracts/statoblast/openOracle/'
VENDOR = ORACLE + 'openzeppelin/contracts/'


def run(args, **kwargs):
    return subprocess.check_output(args, timeout=120, **kwargs)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def load_sources(repo):
    entries = run(['git', 'ls-tree', '-r', '-z', BASELINE, '--', 'solidity/contracts'],
                  cwd=repo).decode().split('\0')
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
        if key.startswith(ORACLE):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[key] = content
        if key.startswith(VENDOR):
            sources['@openzeppelin/contracts/' + key.removeprefix(VENDOR)] = content
    require(sources, 'No pinned Solidity sources')
    return sources


def compile_sources(compiler, sources, settings):
    version = run([compiler, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd.' in version, version)
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': value} for key, value in sources.items()},
        'settings': settings,
    }
    output = json.loads(run([compiler, '--standard-json'], input=json.dumps(request), text=True))
    errors = [entry['formattedMessage'] for entry in output.get('errors', [])
              if entry['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output


def unique(items, label):
    values = list(items)
    require(len(values) == 1, f'{label}: expected one AST node, found {len(values)}')
    return values[0]


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


ENGINE = 'SecurityPoolUniformPriceRepairAuction'
ADAPTER = 'SecurityPoolRepairAuction'
FORK = 'SecurityPoolForkCoordinator'

# Ordered source anchors in typed bodies. Whole-source pins also cover guards,
# deployment wiring and unchanged statements between these anchors.
ANCHORS = {
    (ENGINE, 'previewFinalization'): [
        'if (maximumFilledLots == 0) return result;',
        'result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);',
        'if (result.filledLots == 0) return result;',
        'result.raisedAttoEth = result.filledLots * lotAttoEth;',
    ],
    (ENGINE, 'finalize'): [
        'result = previewFinalization(maximumFilledLots, floorAttoRepPerLot);',
        'clearing = result;', 'finalized = true;',
        'if (result.raisedAttoEth == 0) return result;',
        'withdrawnCollateral += result.raisedAttoEth;',
        'Collateral.send(collateralToken, controller, result.raisedAttoEth);',
    ],
    (ENGINE, 'finalizeUnopened'): [
        "require(!initialized() && !finalized, 'Auction cannot be finalized');",
        'finalized = true;', 'emit RepairAuctionFinalized(0, 0, 0, 0);',
    ],
    (ADAPTER, ''): [
        'forkAuthority = authority;', 'shortfallAttoEth = shortfall;',
        'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken);',
    ],
    (ADAPTER, 'open'): [
        'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid);',
        'opened = true;',
    ],
    (ADAPTER, 'finalize'): [
        'finalized = true;',
        'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);',
        'if (result.raisedAttoEth > shortfallAttoEth)',
        'Collateral.send(collateralToken, Constants.BURN_ADDRESS, result.raisedAttoEth - shortfallAttoEth);',
        'result.raisedAttoEth = shortfallAttoEth;',
        'Collateral.send(collateralToken, forkAuthority, result.raisedAttoEth);',
        'else engine.finalizeUnopened();',
    ],
    (FORK, '_createBranchRepairAuctionIfNeeded'): [
        'uint256 settlementShortfallAttoEth = targetCash - branch.parentCash;',
        'settlementShortfallAttoEth >= securityPool.minimumCommitmentAttoEth()',
        '.create(address(this), address(securityPool), child,',
        'branch.repairAuction = repairAuction;',
    ],
    (FORK, '_initializeChildSettlement'): [
        'safeApprove(address(settlement), raisedAttoEth);',
        'settlement.createChildUniverse(branch.parent, child, branch.parentCash, raisedAttoEth,',
    ],
    ('SecurityPoolSettlement', 'createChildUniverse'): [
        'Collateral.pull(collateralToken, msg.sender, address(this), repairAuctionCash);',
        'parentContributionAttoEth + repairAuctionCash',
    ],
    (FORK, 'finalizeBranch'): ['_finalize(child);'],
    (FORK, 'ensureReady'): ['_finalize(child);'],
    (FORK, '_finalize'): [
        'if (branch.ready) return;', '_start(child);',
        'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch);',
        '_initializeChildSettlement(child, branch, raisedAttoEth);',
    ],
    (FORK, '_settleBranchRepairAuction'): [
        'if (address(repairAuction) != address(0))',
        'result = repairAuction.finalize();', 'raisedAttoEth = result.raisedAttoEth;',
    ],
    ('Collateral', 'send'): [
        'if (amount == 0) return;', 'uint256 beforeBalance = token.balanceOf(to);',
        'uint256 beforeSender = token.balanceOf(address(this));',
        'token.safeTransfer(to, amount);',
        'token.balanceOf(to) == beforeBalance + amount && token.balanceOf(address(this)) + amount == beforeSender',
    ],
    ('SafeERC20Ops', 'safeTransfer'): [
        '_callOptionalReturn(token, abi.encodeCall(IERC20.transfer, (receiver, amount)));',
    ],
    ('SafeERC20Ops', '_callOptionalReturn'): [
        'require(address(token).code.length > 0,', 'address(token).call(callData);',
        'require(success,', 'if (returnData.length > 0)', 'require(abi.decode(returnData, (bool)),',
    ],
}


def bind(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    for (contract, name), anchors in ANCHORS.items():
        key = ('contracts/statoblast/' if contract.startswith('SecurityPool')
               else 'contracts/') + contract + '.sol'
        definition = unique((n for n in compiled[key]['ast']['nodes']
                             if n['nodeType'] == 'ContractDefinition' and n['name'] == contract),
                            contract)
        function = unique((n for n in definition['nodes']
                           if n['nodeType'] == 'FunctionDefinition' and n['name'] == name),
                          f'{contract}.{name}')
        body = function['body']
        start, length, file_id = map(int, body['src'].split(':'))
        source = sources[files[file_id]].encode()[start:start + length].decode()
        source = ' '.join(source.split())
        for anchor in anchors:
            offset = source.find(anchor)
            require(offset >= 0, f'{contract}.{name}: missing ordered anchor {anchor}')
            source = source[offset + len(anchor):]
        require(not any(n['nodeType'] == 'UncheckedBlock' for n in walk(body)),
                f'{contract}.{name}: unexpected unchecked arithmetic')


def main():
    repo, compiler = sys.argv[1:]
    sources = load_sources(Path(repo))
    output = compile_sources(compiler, sources, {'outputSelection': {'*': {'': ['ast']}}})
    bind(sources, output['sources'])
    print('''import SolidCore.Solidity.Interpreter

namespace Inv19
open SolidCore.Solidity.Source

def engineGross (filled lot : Word) := (checkedMul true filled lot).toOption

def adapterSplit (gross shortfall : Word) : Option (Word × Word) := do
  if shortfall < gross then
    let surplus ← (checkedSub true gross shortfall).toOption
    return (shortfall, surplus)
  else
    return (gross, 0)

def exactTransfer (beforeSender afterSender beforeRecipient afterRecipient amount : Word) : Prop :=
  if amount = 0 then
    afterSender = beforeSender ∧ afterRecipient = beforeRecipient
  else
    (checkedAdd true beforeRecipient amount).toOption = some afterRecipient ∧
    (checkedAdd true afterSender amount).toOption = some beforeSender

end Inv19''')


if __name__ == '__main__':
    main()
