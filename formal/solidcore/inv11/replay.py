"""Bind the INV-11 projection to the catalogue and pinned typed Solidity inputs."""

import argparse
from base64 import b64encode
from hashlib import sha1
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
# The branch carries one test-only difference from main (the INV-35 harness wrapper of f8787e6eb6),
# accepted only at this exact blob; it is outside every compiled clause below.
BRANCH_ONLY = {'solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol':
               'ee717e0a1b4214a388f67fba13c3786b45e7213f'}
CATALOGUE = 'docs/reference/invariants.html'
CLAIM = (
    'At a frozen source with cash C and commitment K>0, '
    'a branch with chosen commitment k receives ⌊C × k / K⌋ '
    'before child funding adjustments. Grouping or reordering owners who make the '
    'same choices cannot change that amount.'
)
PREFIX = 'contracts/statoblast/'
COORD = 'SecurityPoolForkCoordinator'
CAPITAL = 'SecurityPoolCapitalLedger'
LIFECYCLE = 'SecurityPoolCapitalLifecycleDelegate'
INDEX = 'SecurityPoolCommitmentIndex'
SETTLEMENT = 'SecurityPoolSettlement'
BOOK = 'SecurityPoolSettlementBook'
MATH = 'openOracle/openzeppelin/contracts/utils/math/Math'

THEOREMS = {
    'freeze_reads_snapshot', 'refreeze_preserves_snapshot', 'cash_follows_chosen',
    'frozen_source_share', 'gross_floor', 'reordering', 'grouping', 'same_branch_totals',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def bind_claim(html):
    browser = shutil.which(os.environ.get('CHROMIUM', 'chromium'))
    require(browser is not None, 'Expected Chromium for the INV-11 catalogue check')
    # Parse the catalogue in a detached document. Base64 keeps its markup out
    # of the checker page, whose content policy blocks resource loads.
    encoded = b64encode(html.encode('utf-8')).decode('ascii')
    with TemporaryDirectory(prefix='inv11-claim-') as tmp:
        page = Path(tmp) / 'claim.html'
        page.write_text(
            '<!doctype html><meta charset="utf-8">'
            '<meta http-equiv="Content-Security-Policy" '
            'content="default-src \'none\'; script-src \'unsafe-inline\'">'
            '<body><script>'
            f'const bytes = Uint8Array.from(atob("{encoded}"), c => c.charCodeAt(0));'
            f'const expected = {json.dumps(CLAIM)};'
            r"""
            const catalogue = new DOMParser().parseFromString(
                new TextDecoder().decode(bytes), 'text/html');
            const entries = Array.from(catalogue.querySelectorAll('details[id="inv-11"]'))
                .filter(entry => entry instanceof HTMLDetailsElement && !entry.closest('noscript'));
            if (entries.length === 1) {
                const entry = entries[0];
                const properties = Array.from(entry.querySelectorAll('div.invariant-property'))
                    .filter(property => property instanceof HTMLDivElement
                        && property.closest('details') === entry
                        && !property.closest('noscript'));
                if (properties.length === 1) {
                    const property = properties[0];
                    for (const inert of property.querySelectorAll(
                        'script, style, template, noscript, textarea'
                    )) {
                        inert.remove();
                    }
                    if (property.textContent.trim().replace(/\s+/gu, ' ') === expected) {
                        document.body.innerHTML = '<p id="inv11-claim-matched"></p>';
                    }
                }
            }
            </script>
            """,
            encoding='utf-8',
        )
        command = [browser, '--headless', '--disable-gpu', '--dump-dom',
                   f'--user-data-dir={Path(tmp) / "profile"}']
        if os.geteuid() == 0:
            command.append('--no-sandbox')
        result = subprocess.run(
            [*command, page.as_uri()], capture_output=True, text=True, timeout=30, check=False,
        )
        require(result.returncode == 0, f'Chromium catalogue check failed: {result.stderr.strip()}')
    require('<body><p id="inv11-claim-matched"></p>' in result.stdout,
            'Expected the audited INV-11 Required property')


def projection(solc):
    # Give solc only the pinned inputs. Mirror the production compiler's
    # in-memory version adjustment for the vendored oracle.
    listing = subprocess.check_output(
        ['git', 'ls-tree', '-r', '-z', BASELINE, '--', 'solidity/contracts'], cwd=REPO,
    ).decode()
    inputs = {}
    for entry in filter(None, listing.split('\0')):
        metadata, relative = entry.split('\t', 1)
        if not relative.endswith('.sol'):
            continue
        _, kind, oid = metadata.split()
        data = (REPO / relative).read_bytes()
        header = f'blob {len(data)}\0'.encode()
        actual = sha1(header + data).hexdigest()
        require(kind == 'blob' and (actual == oid or BRANCH_ONLY.get(relative) == actual),
                f'Compiler input drift: {relative}')
        path = relative.removeprefix('solidity/')
        # The main compiler profile (solidity/ts/compile.ts) compiles these at the main 0.8.39 pragma.
        if path.startswith(f'{PREFIX}openOracle/'):
            data = data.replace(b'pragma solidity 0.8.28;', b'pragma solidity 0.8.39;')
        if path in (f'{PREFIX}WETH9.sol', f'{PREFIX}Multicall3.sol'):
            data = data.replace(b'pragma solidity 0.8.35;', b'pragma solidity 0.8.39;', 1)
        inputs[path] = data
    require(inputs, 'No pinned Solidity inputs')
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': data.decode()} for path, data in inputs.items()},
        'settings': {
            'remappings': [f'@openzeppelin/contracts/={PREFIX}openOracle/openzeppelin/contracts/'],
            'outputSelection': {'*': {'': ['ast']}},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], cwd=REPO, input=json.dumps(request).encode(),
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    sources = output['sources']
    contents = {entry['id']: inputs[path] for path, entry in sources.items()}

    def fragment(node):
        start, size, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + size].decode().split())

    def member(contract, name, arity):
        top = sources[f'{PREFIX}{contract}.sol']['ast']['nodes']
        declaration, = (node for node in top if node.get('name') == contract.rsplit('/', 1)[-1])
        function, = (node for node in declaration['nodes'] if node.get('name') == name
                     and len(node['parameters']['parameters']) == arity)
        return function

    def check(contract, name, arity, *clauses):
        body = fragment(member(contract, name, arity)['body'])
        for clause in clauses:
            _, found, body = body.partition(clause)
            require(found, f'{contract}.{name} missing ordered source clause: {clause}')

    check(COORD, '_freeze', 1, 'if (fork.frozen) return;', '(fork.backing, fork.commitment) = capital.freeze();',
          '(fork.cash, fork.units) = securityPool().settlement().sealUniverse(universeId,', 'fork.frozen = true;')
    check(CAPITAL, 'freeze', 0, "require(!frozen, 'Capital already frozen');", '_checkpointAccounting();',
          '(backingAttoRep, commitmentAttoEth) = commitmentIndex.totals();', 'frozen = true;')
    check(INDEX, 'totals', 0, 'nodes[roots[0]]', 'nodes[_currentRoot()]', 'nodes[roots[nextBatch]]',
          'active.commitment + current.commitment + next.commitment')
    check(SETTLEMENT, 'sealUniverse', 2, 'ledger.sealForFork(bookId, timestamp);',
          'cashAttoEth = _collectFees(universeId, bookId).demandAttoEth;',
          'universes[universeId].availableForkCashAttoEth = cashAttoEth;')
    check(BOOK, 'sealForFork', 2, '_freezeMatured(bookId, book, securityPoolTimestamp, false);',
          'book.isSealed = true;')
    check(SETTLEMENT, '_collectFees', 2, 'snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp',
          'ledger.totals(bookId)', 'ledger.collectFees(bookId, feesAttoEth);')
    check(BOOK, 'totals', 1, 'return ( book.cashAttoEth,')
    check(BOOK, 'collectFees', 2, 'book.feeCashAttoEth -= cashAttoEth;')
    check(COORD, '_finalize', 1, '_start(child);',
          'uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch);',
          '_initializeChildSettlement(child, branch, raisedAttoEth);')
    check(BOOK, 'createChildBook', 2, 'child.cashAttoEth = fundedCashAttoEth;')
    check(CAPITAL, 'exportChoice', 1, 'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.exportChoice, (owner))')
    check(LIFECYCLE, 'exportChoice', 1, 'require(frozen && !owners[owner].exported,',
          '_settleOwner(owner);', 'uint96 id = account.positionId;', 'commitmentIndex.accountOf(id)',
          'commitment: position.commitment', 'owners[owner].exported = true;')
    check(INDEX, 'accountOf', 1, 'if (retired)', 'else { account.rep = leaf.rep;',
          'account.commitment = leaf.commitment;')
    check(COORD, 'choose', 2, '_freeze(source);', 'block.timestamp < _choiceDeadline(source)',
          '!choices[source][msg.sender].recorded', 'uint248 child = _prepare(source, outcome);',
          'parentCapital.exportChoice(msg.sender);', 'uint256 commitment = position.commitment;',
          'branch.chosenCommitment += commitment;', 'require(fork.commitment != 0,',
          'branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);',
          'fork.assignedCash += branch.parentCash - previousCash;',
          'choices[source][msg.sender] = Choice(outcome, true);',
          'securityPool().capitalLedger(child).importChoice(msg.sender, position, target);')
    check(COORD, '_prepare', 2, 'child = zoltar().getChildUniverseId(parent, outcome);',
          'if (branch.prepared) return child;')
    check(COORD, '_initializeChildSettlement', 3,
          'settlement.createChildUniverse(branch.parent, child, branch.parentCash, raisedAttoEth,')
    check(SETTLEMENT, 'createChildUniverse', 7,
          'available - parentContributionAttoEth',
          'parentContributionAttoEth + repairAuctionCash')
    check(MATH, 'mulDiv', 3, 'return low / denominator;', 'if (denominator <= high)',
          'remainder := mulmod(x, y, denominator)', 'result = low * inverse;')

    # These are the natural-number interpretations of the audited source expressions.
    return """namespace Inv11
def sourceCommitment (active current next : Nat) : Nat := active + current + next
def addCommitment (prior exported : Nat) : Nat := prior + exported
def grossCash (cash chosen commitment : Nat) : Nat := cash * chosen / commitment
end Inv11
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.39')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    require('Version: 0.8.39+commit.ce47f2c8.' in subprocess.check_output([solc, '--version'], text=True),
            'Expected native solc 0.8.39')
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')
    bind_claim((REPO / CATALOGUE).read_text(encoding='utf-8'))
    with TemporaryDirectory(prefix='inv11-', dir='/tmp') as tmp:
        work = Path(tmp)
        (work / 'Inv11Source.lean').write_text(projection(solc), encoding='utf-8')
        shutil.copyfile(HERE / 'Inv11.lean', work / 'Inv11.lean')
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        command = [lean, '-DwarningAsError=true']
        subprocess.run([*command, '-o', 'Inv11Source.olean', 'Inv11Source.lean'], cwd=work, env=env, check=True)
        proof = subprocess.run([*command, 'Inv11.lean'], cwd=work, env=env, text=True, stdout=subprocess.PIPE)
        print(proof.stdout, end='')
        require(proof.returncode == 0, 'INV-11 Lean check failed')

    pending = set(THEOREMS)
    for line in proof.stdout.splitlines():
        match = re.fullmatch(r"'Inv11\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= {
            'propext',
        }), f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')
    print('INV-11 source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
