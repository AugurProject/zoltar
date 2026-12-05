"""Bind the payer/recipient split from the public entry through the balance store."""
from pathlib import Path
import re
import subprocess
import sys

repo = Path(sys.argv[1])
revision = '4eb5a58f4fc01b77427e8dfacea8edbc3fd38f3c'

def source(file):
    path = 'solidity/contracts/' + file + '.sol'
    data = (repo / path).read_bytes()
    if data != subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=repo):
        raise SystemExit(f'Source differs from {revision}: {path}')
    return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', data.decode(), flags=re.S).split())

def check(contract, member, *clauses):
    body = source('statoblast/' + contract).split(f'function {member}(', 1)[1].split('function ', 1)[0]
    for clause in clauses:
        _, found, body = body.partition(clause)
        if not found:
            raise SystemExit(f'{contract}.{member} missing {clause}')

check('SecurityPool', 'createCompleteSet',
      'services.purchase(msg.sender, universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee);')
check('SecurityPoolServices', 'purchase',
      'Collateral.pull(collateral, trader, address(root.settlement()), cash);',
      'require(recipient != address(0) && recipient != address(this),',
      'pool.createCompleteSet(cash, recipient, minimumShares, fee);')
check('QuestionLedger', 'createCompleteSet', 'completeSetsToMintAttoShares = abi.decode(result, (uint256));',
      'shareToken.mintCompleteSets(universeId, recipient, completeSetsToMintAttoShares);')
check('tokens/ShareToken', 'mintCompleteSets', '_completeSet(_universeId, amountAttoShares);',
      '_mintBatch(_account, _tokenIds, _values);')
check('tokens/ShareToken', '_completeSet', 'i < Constants.NUM_OUTCOMES',
      '_tokenIds[i] = TokenId.getTokenId(_universeId, BinaryOutcomes.BinaryOutcome(i));',
      '_values[i] = amountAttoShares;')
if 'uint256 constant NUM_OUTCOMES = 3;' not in source('Constants'):
    raise SystemExit('Unexpected number of outcomes')
check('tokens/TokenId', 'getTokenId', 'return (uint256(_universeId) << 8) | uint8(_outcome);')
check('tokens/ERC1155', '_mintBatch', 'i < ids.length',
      '_balances[ids[i]][to] = values[i] + _balances[ids[i]][to];',
      '_supplies[ids[i]] = _supplies[ids[i]] + values[i];',
      '_doSafeBatchTransferAcceptanceCheck(msg.sender, address(0), to, ids, values,')
print('Purchase payer, share recipient and three ERC-1155 balance writes verified.')
