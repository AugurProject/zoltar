"""Bind the focused replay to the pinned Solidity tree and literal catalogue clause."""
from html import unescape
from pathlib import Path
import re
import subprocess
import sys

REVISION = 'a3f6dcef0ea4daebac08482667bd98e81cb7047c'
BASE = '3cb143ecc5d02b4683f8d2639c0fa1993a699673'
CATALOGUE = 'docs/reference/invariants.html'
ZOLTAR = 'solidity/contracts/Zoltar.sol'
CLAUSE = (
    'Funding a reporting-triggered fork with question escrow e>0 and current threshold T '
    'pulls max(0,T−e) from the payer. This top-up issues no separate winning claim. '
    'The triggering question’s post-admission balance is max(e,T)−⌊T/forkBurnDivisor⌋. '
    'Unrelated question balances receive no admission debit.'
)


def clause(source):
    entry = re.search(
        r'<details\b[^>]*\bid="inv-49"[^>]*>(.*?)</details>', source, re.DOTALL
    )
    if entry:
        property_text = re.search(
            r'<div class="invariant-property">(.*?)</div>', entry[1], re.DOTALL
        )
        if property_text:
            return ' '.join(unescape(re.sub(r'</?code>', '', property_text[1])).split())
    raise SystemExit('Missing INV-49 required property')


def main(repo):
    repo = Path(repo)

    def git(*args):
        return subprocess.check_output(['git', *args], cwd=repo, text=True)

    # The parent binder checks working-tree bytes for the transitive import closure.
    # This check establishes that its compiler inputs also belong to this replay's revision.
    if git('diff', '--name-only', BASE, REVISION, '--', 'solidity/contracts/'):
        raise SystemExit(f'Solidity inputs changed between {BASE} and {REVISION}')
    for source in (git('show', f'{REVISION}:{CATALOGUE}'), (repo / CATALOGUE).read_text()):
        if clause(source) != CLAUSE:
            raise SystemExit('INV-49 required property differs from the literal proof target')

    source = git('show', f'{REVISION}:{ZOLTAR}')
    formula = (
        'return theoreticalSupplyAttoRep / forkThresholdDivisor + '
        '(theoreticalSupplyAttoRep % forkThresholdDivisor == 0 ? 0 : 1);'
    )
    threshold = re.search(r'function _forkThresholdAttoRep\([^{}]+\{([^{}]+)\}', source)
    if not threshold or ' '.join(threshold[1].split()) != formula:
        raise SystemExit('Unexpected Zoltar threshold formula')

    print(f'''-- Generated from Zoltar.sol at {REVISION}.
namespace Inv49.FundingHistory

def thresholdAt (supply divisor : Nat) : Nat :=
  supply / divisor + (if supply % divisor = 0 then 0 else 1)

end Inv49.FundingHistory''')
    print(f'Checked literal INV-49 clause and threshold at {REVISION}', file=sys.stderr)


if __name__ == '__main__':
    main(*sys.argv[1:])
