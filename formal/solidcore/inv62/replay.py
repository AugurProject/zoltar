#!/usr/bin/env python3
"""Regenerate the production AST projection and check the new INV-62 theorems."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
ROOTS = ('CapitalLedger', 'CapitalRepairAuctionDelegate', 'CommitmentIndex', 'RepairAuction')
BASE = 'contracts/statoblast/'
AUDITS = {
    'Inv62Words': {'Inv62.add_checked', 'Inv62.mul_checked', 'Inv62.sub_checked'},
    'Inv62': {'Inv62.claim_preserves_request', 'Inv62.batch_preserves_request',
              'Inv62.nonwinning_claim', 'Inv62.checked_pending_path'},
}
ALLOWED_AXIOMS = {'', 'propext', 'Classical.choice', 'Quot.sound'}


def run(*args, **kwargs):
    return subprocess.check_output(args, **kwargs)


# The branch carries one test-only difference from main: the INV-35 harness wrapper added
# by f8787e6eb6. It is pinned here by content and is outside every compiled closure below.
BRANCH_ONLY = {
    'solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol':
        'ee717e0a1b4214a388f67fba13c3786b45e7213f',
}


def production(compiler):
    # Check the full production source snapshot as interface-typed calls can
    # reach concrete modules outside the compiler roots used for projection.
    drift = run('git', 'diff', '--name-only', BASELINE, '--', 'solidity/contracts', cwd=REPO).decode().split()
    for path in drift:
        if path not in BRANCH_ONLY or run('git', 'hash-object', path, cwd=REPO).decode().strip() != BRANCH_ONLY[path]:
            raise SystemExit('Source drift in audited production contracts: ' + path)
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import main_compiler_sources
    # The main compiler profile compiles OpenOracle and the imported WETH9/Multicall3
    # sources at the main 0.8.39 pragma and aliases the vendored OpenZeppelin files.
    profile = main_compiler_sources(REPO / 'solidity')
    entries = [f'{BASE}SecurityPool{name}.sol' for name in ROOTS]
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': text} for path, text in profile.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(run(compiler, '--standard-json', cwd=REPO / 'solidity',
                            input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    compiled = output['sources']
    closure, pending = set(), list(entries)
    while pending:
        path = pending.pop()
        if path in closure:
            continue
        closure.add(path)
        pending += [node['absolutePath'] for node in compiled[path]['ast']['nodes']
                    if node['nodeType'] == 'ImportDirective']
    sources = {path: compiled[path] for path in closure}
    # The checkpoint adapter is compiled in the normal build with the repository's
    # OpenOracle interface substitution. It is only part of the manual frame audit.
    names = {path for path in closure if not path.startswith('@')} | {f'{BASE}SecurityPool{name}.sol' for name in (
        'Services', 'Settlement', 'SettlementBook', 'SettlementPricing', 'SettlementState',
    )}
    contents = {}
    for path in sorted(names):
        relative = 'solidity/' + path
        contents[path] = (REPO / relative).read_bytes()
        if contents[path] != run('git', 'cat-file', 'blob', f'{BASELINE}:{relative}', cwd=REPO):
            raise SystemExit(f'Source drift from {BASELINE}: {relative}')
    for path in closure:
        if path.startswith('@'):
            contents[path] = profile[path].encode()
        elif path in profile:
            contents[path] = profile[path].encode()
    return sources, contents


class Projection:
    def __init__(self, sources, contents):
        self.sources = sources
        self.contents = {sources[path]['id']: contents[path] for path in sources}
        self.lines = ['import Inv62Words', '', 'namespace Inv62.Source', '']

    def statements(self, contract, function):
        path = f'{BASE}SecurityPool{contract}.sol'
        items = self.sources[path]['ast']['nodes']
        declaration, = (item for item in items if item.get('name') == f'SecurityPool{contract}')
        body, = (item['body'] for item in declaration['nodes']
                 if item['nodeType'] == 'FunctionDefinition' and item['name'] == function)
        return body['statements']

    def check(self, node, expected):
        start, length, file_id = map(int, node['src'].split(':'))
        actual = self.contents[file_id][start:start + length].decode()
        if actual != expected:
            raise SystemExit(f'Unexpected source projection: {actual!r}, expected {expected!r}')

    def read(self, statement, target, rhs):
        expr = statement['expression']
        self.check(expr['leftHandSide'], target)
        self.check(expr['rightHandSide'], rhs)
        if expr['operator'] != '=':
            raise SystemExit(f'Unexpected assignment to {target}')

    def compare(self, name, args, node, bindings):
        """Translate the boolean AST using the corresponding projected field reads."""
        def emit(expression):
            kind = expression['nodeType']
            if kind == 'BinaryOperation':
                operator = {'==': '=', '!=': '≠', '<=': '≤', '&&': '∧', '||': '∨'}[
                    expression['operator']]
                return f"({emit(expression['leftExpression'])} {operator} {emit(expression['rightExpression'])})"
            if kind == 'UnaryOperation' and expression['operator'] == '!':
                return f"¬ {emit(expression['subExpression'])}"
            if kind == 'Literal' and expression['value'] == '0':
                return '0'
            start, length, file_id = map(int, expression['src'].split(':'))
            return bindings[self.contents[file_id][start:start + length].decode()]
        self.lines.append(f'def {name} {args} : Prop := {emit(node)}')

    def word(self, name, node, left, right, operation):
        if node['nodeType'] == 'Assignment':
            if node['operator'] != operation + '=':
                raise SystemExit(f'Unexpected compound assignment for {name}')
            lhs, rhs = node['leftHandSide'], node['rightHandSide']
        else:
            if node['operator'] != operation:
                raise SystemExit(f'Unexpected arithmetic for {name}')
            lhs, rhs = node['leftExpression'], node['rightExpression']
        for operand, expected in ((lhs, left), (rhs, right)):
            self.check(operand, expected)
            if operand['typeDescriptions']['typeString'] != 'uint256':
                raise SystemExit(f'Unexpected arithmetic operand width for {name}')
        op = {'+': 'add', '-': 'sub', '*': 'mul'}[operation]
        self.lines.append(f'def {name} (a b : Nat) : Option Nat := {op} a b')

    def generate(self):
        ledger = self.statements('CapitalLedger', 'claimRepairAuctionBids')
        self.check(ledger[2]['body']['expression'],
                   'positionIds[slot] = _claimRepairAuctionBid(bidIds[slot])')
        takeover = self.statements('CapitalLedger', 'takeOverRepairAuctionBid')
        self.check(takeover[2]['initialValue'], '_claimRepairAuctionBid(bidId)')
        delegate = self.statements('CapitalLedger', '_claimRepairAuctionBid')
        self.check(delegate[0]['expression'],
                   'abi.decode(DelegateCall.invoke(address(repairAuctionDelegate()), abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.claimBid, (bidId))), (uint96))')

        claim = self.statements('CapitalRepairAuctionDelegate', 'claimBid')
        self.check(claim[2]['initialValue'], 'auction.claimBid(bidId)')
        self.check(claim[5]['initialValue'], 'owners[bidder]')
        self.check(claim[6]['initialValue'], 'state.account')
        for index, name, args, bindings in (
            (7, 'alreadyClaimed', '(claimed : Prop)', {'bid.claimed': 'claimed'}),
            (9, 'noFill', '(lots : Nat)', {'bid.filledLots': 'lots'}),
        ):
            self.compare(name, args, claim[index]['condition'], bindings)
        for index in (7, 9):
            self.check(claim[index]['trueBody']['expression'], 'account.positionId')
        self.check(claim[11]['expression'], '_settleOwner(bidder)')
        self.check(claim[20]['initialValue'], 'account.positionId')
        self.word('lotCommitment', claim[18]['initialValue'], 'bid.filledLots',
                  'cohort.commitmentPerLot', '*')
        self.check(claim[18]['declarations'][0]['typeName'], 'uint256')
        move_call = claim[24]['expression']['rightHandSide']
        self.check(move_call, 'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)')
        self.read(claim[26], 'account.positionId', 'id')

        settle = self.statements('CapitalState', '_settleOwner')
        self.check(settle[4]['initialValue'], 'commitmentIndex.claim(id)')
        self.compare('clearSlot', '(k : Nat)', settle[9]['condition'], {'commitment': 'k'})
        self.read(settle[9]['trueBody'], 'account.positionId', '0')
        index_claim = self.statements('CommitmentIndex', 'claim')
        self.compare('liveClaim', '(retired : Prop)', index_claim[6]['condition'],
                     {'leaf.retired': 'retired'})
        self.read(index_claim[6]['trueBody'], 'commitment', 'leaf.commitment')

        move = self.statements('CommitmentIndex', 'moveRepairAuctionShare')
        self.compare('distinctPositions', '(source receiver : Nat)',
                     move[0]['expression']['arguments'][0], {'id': 'source', 'receiverId': 'receiver'})
        self.word('removeCommitment', move[10]['expression'], 'from.commitment', 'commitment', '-')
        self.compare('newPosition', '(id : Nat)', move[12]['condition'], {'receiverId': 'id'})
        split = move[5]['expression']['arguments'][0]
        self.check(split, 'rep != 0 && rep <= from.rep && commitment != 0 && commitment <= from.commitment')
        self.compare('availableCommitment', '(available added : Nat)', split['rightExpression'],
                     {'commitment': 'added', 'from.commitment': 'available'})
        self.compare('nonzeroCommitment', '(added : Nat)', split['leftExpression']['rightExpression'],
                     {'commitment': 'added'})
        self.check(move[12]['trueBody']['expression']['rightHandSide'],
                   '_create(owner, 0, rep, commitment, from.price, 0, 0)')
        receiver = move[12]['falseBody']['statements']
        self.check(receiver[1]['initialValue'], 'positions[receiverId]')
        self.check(receiver[2]['initialValue'], 'nodes[receiver.node]')
        self.compare('liveReceiver', '(retired : Prop) (k : Nat)',
                     receiver[3]['expression']['arguments'][0],
                     {'to.retired': 'retired', 'to.commitment': 'k'})
        self.word('addCommitment', receiver[8]['expression'], 'to.commitment', 'commitment', '+')
        self.compare('queued', '(batch : Nat)', receiver[10]['condition'], {'receiver.batch': 'batch'})
        self.word('addTarget', receiver[10]['trueBody']['expression'],
                  'to.retainedCommitment', 'commitment', '+')
        self.check(receiver[6]['expression'], '_detach(receiver.batch, receiver.node)')
        self.check(receiver[11]['expression'], '_reinsert(receiver)')
        self.check(move[15]['expression'], 'receiverId')

        reinsert = self.statements('CommitmentIndex', '_reinsert')
        self.compare('fulfilled', '(k r : Nat)', reinsert[1]['condition'],
                     {'leaf.commitment': 'k', 'leaf.retainedCommitment': 'r'})
        reset = reinsert[1]['trueBody']['statements']
        self.read(reset[0], 'leaf.retainedCommitment', '0')
        self.read(reset[1], 'position.batch', '0')
        self.check(reinsert[3]['expression']['expression'], '_syncReservation')
        self.check(reinsert[3]['expression']['arguments'][0], 'leaf.positionId')
        amount = reinsert[3]['expression']['arguments'][1]
        self.compare('emptyReservation', '(batch k : Nat)', amount['condition'],
                     {'position.batch': 'batch', 'leaf.commitment': 'k'})
        self.check(amount['trueExpression'], '0')
        self.word('reserveReduction', amount['falseExpression'],
                  'leaf.commitment', 'leaf.retainedCommitment', '-')
        sync = self.statements('CommitmentIndex', '_syncReservation')
        self.compare('sameReservation', '(old amount : Nat)', sync[1]['condition'],
                     {'old': 'old', 'amount': 'amount'})
        self.read(sync[4], 'reservedReduction[id]', 'amount')

        account = self.statements('CommitmentIndex', 'accountOf')
        self.read(account[4], 'account.batch', 'position.batch')
        self.read(account[6], 'account.remainingCommitment', 'leaf.retainedCommitment')
        self.read(account[9]['falseBody']['statements'][1], 'account.commitment', 'leaf.commitment')
        tree = self.statements('CommitmentTree', '_preview')
        self.read(tree[0], 'retired', 'nodes[leafId].retired')
        self.check(account[9]['condition'], 'retired')
        self.check(account[7]['initialValue'], '_preview(position.node)')
        preview = self.statements('CommitmentIndex', 'previewRetirement')
        self.compare('noRequest', '(batch k : Nat)', preview[3]['condition'],
                     {'account.batch': 'batch', 'account.commitment': 'k'})
        self.check(preview[4]['expression']['leftHandSide'], 'result.commitmentReduction')
        self.word('previewReduction', preview[4]['expression']['rightHandSide'],
                  'account.commitment', 'account.remainingCommitment', '-')

        return '\n'.join([*self.lines, '', 'end Inv62.Source', ''])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--toolchain', required=True, type=Path)
    parser.add_argument('--solidcore', required=True, type=Path)
    args = parser.parse_args()
    solc = args.solc.resolve()
    engine = args.solidcore.resolve()
    bin_dir = args.toolchain.resolve() / 'bin'
    lean = bin_dir / 'lean'
    if b'Version: 0.8.39+commit.ce47f2c8.' not in run(solc, '--version'):
        raise SystemExit('Expected solc 0.8.39')
    if b'Lean (version 4.36.0,' not in run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    if run('git', 'rev-parse', 'HEAD', cwd=engine).decode().strip() != 'e35dfa436c3855f16a9ed15d251ec5c640dd4399':
        raise SystemExit('Expected the pinned SolidCore cache')
    env = {**os.environ, 'PATH': str(bin_dir) + os.pathsep + os.environ['PATH']}
    env.pop('LEAN_PATH', None)
    env.pop('LEAN_SRC_PATH', None)
    imports = run(bin_dir / 'lake', 'env', 'printenv', 'LEAN_PATH', cwd=engine, env=env).decode().strip()
    generated = Projection(*production(solc)).generate()
    with TemporaryDirectory(prefix='inv62-') as directory:
        work = Path(directory)
        env['LEAN_PATH'] = os.pathsep.join((directory, imports))
        (work / 'Inv62Source.lean').write_text(generated)
        for module in ('Inv62Words', 'Inv62Source', 'Inv62'):
            file = work / (module + '.lean')
            if module != 'Inv62Source':
                file.write_bytes((HERE / file.name).read_bytes())
            output = run(lean, '-j1', '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', module + '.olean', file.name,
                         cwd=work, env=env, stderr=subprocess.STDOUT).decode()
            print(output, end='')
            if module in AUDITS:
                audits = re.findall(r"^'([^']+)' (?:depends on axioms: \[(.*?)\]|does not depend on any axioms)$",
                                    output, re.MULTILINE)
                if {name for name, _ in audits} != AUDITS[module] or any(
                        set(axioms.split(', ')) - ALLOWED_AXIOMS for _, axioms in audits):
                    raise SystemExit('Missing theorem or unexpected axiom')
    print('INV-62 source correspondence and proof checks passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stdout.decode() if error.stdout else str(error)) from error
