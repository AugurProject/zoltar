"""Rebind active and frozen settlement arithmetic and public quote routing."""
from pathlib import Path
import re
import runpy
import sys

repo = Path(sys.argv[1])
root = Path(__file__).resolve().parents[2]
revision = '4e35331bccf864d51559617cd82986ab517b20bc'
arithmetic = runpy.run_path(str(root / 'inv66/bind-source.py'))['verify']
arithmetic.__globals__['BASELINE'] = revision
arithmetic(repo, sys.argv[2])
quote = runpy.run_path(str(root / 'inv67/PublicQuote/bind-source.py'))['main']
quote.__globals__['BASE'] = revision
quote(repo)
# The arithmetic binder already pinned and compiled this file. Bind the
# ordered positive pooled reservation between the checkpoint and history append.
source = (repo / 'solidity/contracts/statoblast/SecurityPoolSettlementBook.sol').read_text()
body = re.sub(r'//[^\n]*', '', source).split('function _freezeMatured(', 1)[1].split('function ', 1)[0]
body = ' '.join(body.split())
for part in ('_accrueFees(bookId, book, securityPoolTimestamp);',
             'maturities.prefix(book.finalityRoot, securityPoolTimestamp - 1);',
             'units = prefix - book.finalizedUnitsPrefix;', 'book.finalizedUnitsPrefix = prefix;',
             'if (units == 0) return 0;', '_reserveClaim(bookId, book, units, carryDust);',
             'frozenHistory.append(book.frozenRoot, securityPoolTimestamp - 1, frozenBookId)'):
    _, found, body = body.partition(part)
    if not found:
        raise SystemExit(f'Missing cohort reservation operation: {part}')
