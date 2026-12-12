"""Bind INV-19 to main's repair auction and replay its Lean proof.

On main the clearing engine and its proceeds split are one clone, `SecurityPoolRepairAuction`.
Its `finalize` computes the gross raise in `_clear`, burns any excess over the shortfall bound
into the clone, and sends the rest to the fork authority. Usage:

    python3 -B check.py SOLC LEAN [--write-pins]
"""

import hashlib
import html
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
sys.path.insert(0, str(FORMAL / 'shared'))
from main_sources import IMPORT_PREFIX, OPEN_ORACLE_VENDOR_PREFIX, main_compiler_sources  # noqa: E402

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
VERSION = '0.8.39+commit.ce47f2c8'
AUCTION = 'contracts/statoblast/SecurityPoolRepairAuction.sol'
ROOTS = (
    AUCTION,
    'contracts/statoblast/SecurityPoolForkCoordinator.sol',
    'contracts/statoblast/SecurityPoolSettlement.sol',
    'contracts/Collateral.sol',
)
CLAIM = (
    'The auction’s gross cash equals filled lots times lot size. Cash delivered to the fork '
    'coordinator equals the lesser of gross cash and the original shortfall. The difference goes '
    'to the burn address. Gross cash, delivered cash and burn must reconcile even with a one-unit '
    'shortfall.'
)
# Ordered statement anchors in typed bodies (whitespace-normalized source text).
ANCHORS = {
    ('SecurityPoolRepairAuction', '_clear'): [
        'if (maximumFilledLots == 0) return result;',
        'result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);',
        'if (result.filledLots == 0) return result;',
        'result.raisedAttoEth = result.filledLots * lotAttoEth;',
    ],
    ('SecurityPoolRepairAuction', 'finalize'): [
        'address authority = forkAuthority();',
        "require(msg.sender == authority, 'Only collateral repair auction fork authority');",
        "require(!finalized && block.timestamp >= deadline, 'Collateral repair auction closing unavailable');",
        'finalized = true;',
        'if (opened) {',
        'result = _clear(eligible ? targetLots : 0, floorAttoRepPerLot);',
        'clearing = result;',
        'uint256 shortfall = shortfallAttoEth();',
        'if (result.raisedAttoEth > shortfall) {',
        'Collateral.send(collateralToken, Constants.BURN_ADDRESS, result.raisedAttoEth - shortfall);',
        'result.raisedAttoEth = shortfall;',
        '}',
        'Collateral.send(collateralToken, authority, result.raisedAttoEth);',
    ],
    ('SecurityPoolRepairAuction', 'shortfallAttoEth'): [
        'return SecurityPoolBoundClones.word(5, BINDING_WORDS);',
    ],
    ('SecurityPoolRepairAuction', 'forkAuthority'): [
        'return SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS);',
    ],
    ('SecurityPoolForkCoordinator', '_settleBranchRepairAuction'): [
        'if (address(repairAuction) != address(0)) {',
        'SecurityPoolRepairAuction.Clearing memory result = repairAuction.finalize();',
        'raisedAttoEth = result.raisedAttoEth;',
    ],
    ('SecurityPoolForkCoordinator', '_initializeChildSettlement'): [
        'securityPool().collateralToken().safeApprove(address(settlement), raisedAttoEth);',
        'settlement.createChildUniverse(branch.parent, child, branch.parentCash, raisedAttoEth,',
    ],
    ('SecurityPoolSettlement', 'createChildUniverse'): [
        'Collateral.pull(collateralToken(), msg.sender, address(this), repairAuctionCash);',
        'ledger.createChildBook(_bookId(sourceUniverseId), parentContributionAttoEth + repairAuctionCash);',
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
        'require(address(token).code.length > 0,', '(bool success, bytes memory returnData) = address(token).call(callData);',
        'require(success,', 'if (returnData.length > 0) {', 'require(abi.decode(returnData, (bool)),',
    ],
}
THEOREMS = {'Inv19Current.proceeds', 'Inv19Current.empty', 'Inv19Current.one_unit',
            'Inv19Current.one_unit_proceeds'}
ALLOWED = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(args, **kwargs):
    return subprocess.check_output(args, timeout=600, **kwargs)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def check_catalogue():
    text = (REPO / 'docs/reference/invariants.html').read_text()
    entries = re.findall(r'<details[^>]*id="inv-19".*?<div class="invariant-property">(.*?)</div>', text, re.S)
    require(len(entries) == 1, 'Expected one INV-19 entry')
    claim = ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entries[0])).split())
    require(claim == CLAIM, f'INV-19 catalogue property changed: {claim}')


def compile_sources(solc, sources):
    require(VERSION in run([solc, '--version'], text=True), f'Expected solc {VERSION}')
    request = {'language': 'Solidity',
               'sources': {key: {'content': value} for key, value in sources.items()},
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    output = json.loads(run([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output['sources']


def closure(compiled):
    seen, pending = set(), list(ROOTS)
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        pending += [n['absolutePath'] for n in compiled[path]['ast']['nodes'] if n['nodeType'] == 'ImportDirective']
    return sorted(seen)


def bind(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = {}
    for key, entry in compiled.items():
        for node in entry['ast']['nodes']:
            if node['nodeType'] == 'ContractDefinition':
                contracts.setdefault(node['name'], []).append(node)
    for (contract, name), anchors in ANCHORS.items():
        owners = contracts.get(contract, [])
        require(len(owners) == 1, f'Expected one contract {contract}')
        functions = [n for n in owners[0]['nodes'] if n['nodeType'] == 'FunctionDefinition' and n['name'] == name]
        require(len(functions) == 1, f'Expected one {contract}.{name}')
        body = functions[0]['body']
        start, length, file_id = map(int, body['src'].split(':'))
        text = sources[files[file_id]].encode()[start:start + length].decode()
        text = ' '.join(re.sub(r'//[^\n]*', '', text).split())
        for anchor in anchors:
            offset = text.find(anchor)
            require(offset >= 0, f'{contract}.{name}: missing ordered anchor {anchor}')
            text = text[offset + len(anchor):]
        require(not any(n['nodeType'] == 'UncheckedBlock' for n in walk(body)),
                f'{contract}.{name}: unexpected unchecked arithmetic')
    auction = contracts['SecurityPoolRepairAuction'][0]
    # Collateral leaves the clone only through finalize's two sends and the bid refunds.
    senders = sorted(n['name'] for n in auction['nodes'] if n['nodeType'] == 'FunctionDefinition'
                     and any(c['nodeType'] == 'FunctionCall' and c['expression'].get('memberName') == 'send'
                             and c['expression'].get('expression', {}).get('name') == 'Collateral'
                             for c in walk(n.get('body'))))
    require(senders == ['finalize', 'refundBid'],
            f'Unexpected collateral senders: {senders}')
    constant = [n for n in contracts['Constants'][0]['nodes'] if n.get('name') == 'BURN_ADDRESS']
    require(len(constant) == 1 and constant[0].get('constant'), 'Expected the BURN_ADDRESS constant')


def physical(path):
    # Aliased OpenZeppelin imports resolve to the vendored files under OpenOracle.
    return OPEN_ORACLE_VENDOR_PREFIX + path.removeprefix(IMPORT_PREFIX) if path.startswith(IMPORT_PREFIX) else path


def pins(paths):
    return {f'solidity/{p}': hashlib.sha256((REPO / 'solidity' / p).read_bytes()).hexdigest()
            for p in sorted({physical(p) for p in paths})}


SOURCE = '''import SolidCore.Solidity.Interpreter

namespace Inv19Current
open SolidCore.Solidity.Source

/-- `_clear`: `result.raisedAttoEth = result.filledLots * lotAttoEth` (checked). -/
def gross (filled lot : Word) := (checkedMul true filled lot).toOption

/-- `finalize`: an excess over the shortfall is burned, the rest is delivered. -/
def split (gross shortfall : Word) : Option (Word × Word) := do
  if shortfall < gross then
    let surplus ← (checkedSub true gross shortfall).toOption
    return (shortfall, surplus)
  else
    return (gross, 0)

/-- `Collateral.send`: a zero amount returns early; otherwise both balance deltas are exact. -/
def exactTransfer (beforeSender afterSender beforeRecipient afterRecipient amount : Word) : Prop :=
  if amount = 0 then
    afterSender = beforeSender ∧ afterRecipient = beforeRecipient
  else
    (checkedAdd true beforeRecipient amount).toOption = some afterRecipient ∧
    (checkedAdd true afterSender amount).toOption = some beforeSender

end Inv19Current
'''


def lean_check(lean):
    require(run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv19-current-') as directory:
        work = Path(directory)
        sc = Path(os.environ.get('SOLIDCORE', '/workspace/.t3/worktrees/solidity-lean/solc-039'))
        lean_path = [str(work), str(sc / '.lake/build/lib/lean'),
                     *map(str, sorted(sc.glob('.lake/packages/*/.lake/build/lib/lean')))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(lean_path))
        env.pop('LEAN_SRC_PATH', None)
        (work / 'Inv19CurrentSource.lean').write_text(SOURCE)
        (work / 'Inv62Words.lean').write_bytes((FORMAL / 'inv62/Inv62Words.lean').read_bytes())
        (work / 'Inv19Current.lean').write_bytes((HERE / 'Inv19Current.lean').read_bytes())
        for module in ('Inv62Words', 'Inv19CurrentSource'):
            run([lean, '-j1', '-DwarningAsError=true', '-o', module + '.olean', module + '.lean'], cwd=work, env=env)
        output = run([lean, '-j1', '-DwarningAsError=true', 'Inv19Current.lean'], cwd=work, env=env, text=True)
    print(output, end='')
    seen = set()
    for line in output.splitlines():
        match = re.fullmatch(r"'([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in THEOREMS and not (axioms and set(axioms.split(', ')) - ALLOWED),
                f'Unexpected axiom report: {line}')
        seen.add(name)
    require(seen == THEOREMS, f'Missing axiom reports: {THEOREMS - seen}')


def main():
    solc, lean = sys.argv[1:3]
    check_catalogue()
    sources = main_compiler_sources(REPO / 'solidity')
    compiled = compile_sources(solc, sources)
    paths = closure(compiled)
    digests = pins(paths)
    if '--write-pins' in sys.argv:
        (HERE / 'sources.sha256').write_text(''.join(f'{d}  {p}\n' for p, d in sorted(digests.items())))
    expected = dict(reversed(line.split('  ', 1)) for line in (HERE / 'sources.sha256').read_text().splitlines())
    require(expected == digests, 'Solidity closure differs from sources.sha256 (main 4e35331bcc)')
    for path in digests:
        blob = run(['git', 'show', f'{BASELINE}:{path}'], cwd=REPO)
        require(blob == (REPO / path).read_bytes(), f'{path} differs from main {BASELINE[:10]}')
    bind(sources, compiled)
    print(f'PASS: INV-19 catalogue and {len(digests)} Solidity sources at {BASELINE[:10]}, proceeds statements bound')
    lean_check(lean)
    print('PASS: INV-19 current proceeds proof')


if __name__ == '__main__':
    main()
