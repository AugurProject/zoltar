#!/usr/bin/env python3
"""Check the current Solidity projection, rebuild INV-09, and audit Lean axioms."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
BASE = 'contracts/statoblast/'
CATALOGUE = 'docs/reference/invariants.html'


def run(*args, **kwargs):
    return subprocess.check_output(args, **kwargs)


def pinned(path):
    data = (REPO / path).read_bytes()
    if not PR3.matches(path, run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=REPO), data):
        raise SystemExit(f'Source drift: {path}')
    return data


def physical(name):
    """Map a compiler source name to its file under solidity/ (the main profile's OZ alias)."""
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import OPEN_ORACLE_VENDOR_PREFIX, IMPORT_PREFIX
    return (OPEN_ORACLE_VENDOR_PREFIX + name[len(IMPORT_PREFIX):]
            if name.startswith(IMPORT_PREFIX) else name)


def production(solc):
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import main_compiler_sources
    # The main compiler profile (solidity/ts/compile.ts): OpenOracle's exact 0.8.28 pragma and the
    # imported WETH9/Multicall3 sources compile at 0.8.39; the rewrite keeps byte offsets.
    profile = main_compiler_sources(REPO / 'solidity')
    entries = [f'{BASE}SecurityPool{name}.sol' for name in ('CommitmentIndex', 'CapitalLedger')]
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': text} for path, text in profile.items()},
        'settings': {'outputSelection': {path: {'': ['ast'], '*': ['storageLayout']} for path in entries}
                     | {'*': {'': ['ast']}}},
    }
    output = json.loads(run(solc, '--standard-json', cwd=REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    closure, pending = set(), list(entries)
    while pending:
        name = pending.pop()
        if name in closure:
            continue
        closure.add(name)
        pending += [node['absolutePath'] for node in output['sources'][name]['ast']['nodes']
                    if node['nodeType'] == 'ImportDirective']
    sources = {name: output['sources'][name] for name in closure}
    contents = {entry['id']: pinned('solidity/' + physical(name)) for name, entry in sources.items()}
    pinned('solidity/' + BASE + 'SecurityPoolServices.sol')
    catalogue = pinned(CATALOGUE).decode()
    entry = re.search(r'<details class="invariant-entry" id="inv-09">(.*?)</details>',
                      catalogue, re.S)
    print(re.search(r'<div class="invariant-property">([^<]+)</div>', entry[1])[1])
    print(f'Checked catalogue and {len(contents)} compiler inputs at {BASELINE}')
    return sources, contents, output['contracts']


class Projection:
    def __init__(self, sources, contents, contracts):
        self.sources = sources
        self.contents = contents
        self.contracts = contracts
        self.lines = ['import Word', '', 'namespace Inv09.Source', '']

    def body(self, contract, function):
        name = f'SecurityPool{contract}'
        nodes = self.sources[f'{BASE}{name}.sol']['ast']['nodes']
        declaration, = (node for node in nodes if node.get('name') == name)
        selected, = (node for node in declaration['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == function)
        return selected['body']

    def source(self, node):
        start, length, file_id = map(int, node['src'].split(':'))
        return self.contents[file_id][start:start + length].decode()

    def check(self, node, expected):
        actual = self.source(node)
        if ' '.join(actual.removesuffix(';').split()) != ' '.join(expected.removesuffix(';').split()):
            raise SystemExit(f'Unexpected projection: {actual!r}, expected {expected!r}')

    def word(self, name, expr, left, operator, right):
        self.check(expr, f'{left} {operator} {right}')
        if expr['nodeType'] != 'BinaryOperation' or expr['operator'] != operator:
            raise SystemExit(f'Unexpected operator for {name}')
        for part in ('leftExpression', 'rightExpression'):
            if expr[part]['typeDescriptions']['typeString'] != 'uint256':
                raise SystemExit(f'Unexpected operand width for {name}')
        operation = {'+': 'add', '-': 'sub'}[operator]
        self.lines.append(f'def {name} (a b : Nat) : Option Nat := Word.{operation} a b')

    def guard(self, name, arguments, expr, bindings):
        def lower(node):
            source = self.source(node)
            if source in bindings:
                return bindings[source]
            if node['nodeType'] == 'BinaryOperation':
                operator = {'<': '<', '>': '>', '>=': '≥', '<=': '≤', '&&': '∧'}[node['operator']]
                return f"({lower(node['leftExpression'])} {operator} {lower(node['rightExpression'])})"
            raise SystemExit(f'Unsupported guard expression: {source}')
        self.lines.append(f'def {name} {arguments} : Prop := {lower(expr)}')

    def layout(self):
        name = 'SecurityPoolCommitmentIndex'
        layout = self.contracts[f'{BASE}{name}.sol'][name]['storageLayout']
        mapping, = (field for field in layout['storage'] if field['label'] == 'nodes')
        types = layout['types']
        node = types[types[mapping['type']]['value']]
        members = {member['label']: member for member in node['members']}
        fields = {}
        for label in ('left', 'right', 'commitment', 'price', 'maximumPrice', 'retainedCommitment'):
            member = members[label]
            if member['offset'] != 0 or types[member['type']]['label'] != 'uint256':
                raise SystemExit(f'Unexpected Node field: {member}')
            fields[label] = int(member['slot'])
            self.lines.append(f'def {label}Offset : Nat := {fields[label]}')
        self.lines.append(f"def nodesSlot : Nat := {mapping['slot']}")
        print(f"nodes mapping slot {mapping['slot']}, Node word offsets {fields}")

    def generate(self):
        self.layout()
        refresh = self.body('CommitmentTree', '_refresh')['statements']
        for stmt, alias in zip(refresh[:3], (
            'Node storage node = nodes[nodeId]',
            'Node storage left = nodes[node.left]',
            'Node storage right = nodes[node.right]',
        ), strict=True):
            self.check(stmt, alias)
        retained = refresh[-1]['expression']
        self.check(retained['leftHandSide'], 'node.retainedCommitment')
        if retained['operator'] != '=':
            raise SystemExit('Unexpected retained sum assignment')
        self.word('refreshRetained', retained['rightHandSide'],
                  'left.retainedCommitment', '+', 'right.retainedCommitment')

        self.check(self.body('CommitmentTree', '_eligibleAmount'), '''
            { while (cursor != 0) {
                Node storage node = nodes[cursor];
                if (retained && node.retainedCommitment == 0) return amount;
                if (node.price >= price) return amount + (retained ? node.retainedCommitment : node.commitment);
                if (node.maximumPrice < price) return amount;
                if (nodes[node.right].price < price) cursor = node.right;
                else {
                    amount += retained ? nodes[node.right].retainedCommitment : nodes[node.right].commitment;
                    cursor = node.left;
                }
            } }
        ''')
        self.check(self.body('CommitmentIndex', '_currentRoot'),
                   '{ return currentBatch == 0 ? 0 : roots[currentBatch]; }')
        for query, modes in (('eligibleActiveCommitment', ('false', 'true', 'true')),
                             ('eligibleCommitment', ('false', 'false', 'false'))):
            calls = ' + '.join(f'_eligibleAmount({root}, acceptedPrice, {mode})'
                               for root, mode in zip(('roots[0]', '_currentRoot()', 'roots[nextBatch]'), modes))
            self.check(self.body('CommitmentIndex', query), '{ return ' + calls + '; }')
            a, b, c = (f'query {mode} {root}' for mode, root in zip(modes, ('active', 'current', 'next')))
            self.lines.append(f'def {query} (query : Bool → α → Nat) (active current next : α) : Nat :=\n'
                              f'  {a} + {b} + {c}')

        request = self.body('CommitmentIndex', 'requestRetirement')['statements']
        for stmt, expected in zip(request, (
            '_touch(id);', 'Position storage position = positions[id];',
            'Node storage leaf = nodes[position.node];',
            "require(position.batch == 0 && leaf.commitment != 0, 'Position is not active');",
            "require(remainingCommitment < leaf.commitment, 'Retirement must reduce commitment');",
            "require(remainingCommitment == 0 || (remainingCommitment >= minimumCommitment && leaf.commitment - remainingCommitment >= minimumCommitment), 'Retirement below economic minimum');",
            '_detach(0, position.node);', 'position.batch = nextBatch;', '_assignRetirementOrder(id);',
            'leaf.retainedCommitment = remainingCommitment;', '_insert(nextBatch, position.node);',
            '_syncReservation(id, leaf.commitment - remainingCommitment);',
        ), strict=True):
            self.check(stmt, expected)
        self.guard('requestReduces', '(k r : Nat)', request[4]['expression']['arguments'][0],
                   {'leaf.commitment': 'k', 'remainingCommitment': 'r'})
        self.word('requestReduction', request[-1]['expression']['arguments'][1],
                  'leaf.commitment', '-', 'remainingCommitment')

        preview = self.body('CommitmentIndex', 'previewRetirement')['statements']
        self.check(preview[4], 'result.commitmentReduction = account.commitment - account.remainingCommitment;')
        self.check(preview[6], 'result.healthyCommitment = eligibleCommitment(acceptedPrice);')
        self.check(preview[7], 'result.spareCommitment = result.healthyCommitment > demand ? result.healthyCommitment - demand : 0;')
        self.check(preview[8], 'result.queuedAheadCommitment = _queuedAhead(id);')
        branch = preview[9]
        for status in ('ImportsOpen', 'DemandExceedsHealthy', 'EarlierRequests', 'InsufficientSpare'):
            self.check(branch['trueBody'], f'result.status = RetirementStatus.{status};')
            if status == 'DemandExceedsHealthy':
                self.guard('demandBlocked', '(healthy demand : Nat)', branch['condition'],
                           {'result.healthyCommitment': 'healthy', 'demand': 'demand'})
            if status == 'EarlierRequests':
                self.guard('earlierBlocked', '(spare ahead : Nat)', branch['condition'],
                           {'result.spareCommitment': 'spare', 'result.queuedAheadCommitment': 'ahead'})
            if status == 'InsufficientSpare':
                self.guard('reductionBlocked', '(price accepted net reduction : Nat)', branch['condition'],
                           {'account.maxHealthyPrice': 'price', 'acceptedPrice': 'accepted',
                            'result.spareCommitment - result.queuedAheadCommitment': 'net',
                            'result.commitmentReduction': 'reduction'})
            branch = branch['falseBody']
        self.check(branch, 'result.status = RetirementStatus.Ready;')
        retire = self.body('CommitmentIndex', 'retire')['statements']
        self.check(retire[0], 'RetirementPreview memory preview = previewRetirement(id, acceptedPrice, demand);')
        self.check(retire[4], 'if (preview.status != RetirementStatus.Ready) return result;')
        self.check(retire[-1], '''if (leaf.retainedCommitment == 0) {
            result.rep = leaf.rep;
            // Detached above, so the closed leaf has no ancestors.
            leaf.retired = true;
        } else {
            leaf.commitment = leaf.retainedCommitment;
            _reinsert(position);
            result.boundaryPositionId = id;
        }''')

        account = self.body('CommitmentIndex', 'accountOf')['statements']
        self.check(account[5], 'account.maxHealthyPrice = leaf.price;')
        self.check(account[6], 'account.remainingCommitment = leaf.retainedCommitment;')
        self.check(account[9]['falseBody'], '{ account.rep = leaf.rep; account.commitment = leaf.commitment; }')
        # Locate the detach after the live leaf is bound, then check effect order.
        effects = [self.source(stmt).removesuffix(';') for stmt in retire[-4:-1]]
        if effects != ['_detach(position.batch, position.node)',
                       'result.commitment = preview.commitmentReduction', '_syncReservation(id, 0)']:
            raise SystemExit('Unexpected retirement effects')

        serve = self.body('CapitalLedger', '_serveRetirement')['statements']
        self.check(serve[0], 'if (id == 0 || !isPriceValid()) return;')
        self.check(serve[1], 'SecurityPoolCommitmentIndex.Retirement memory result = '
                   'commitmentIndex.retire(conservativePrice, demandAttoEth, id);')
        self.check(serve[2], 'retirementCashAttoRep += result.rep;')
        self.check(serve[3]['trueBody']['statements'][1], '_replace(id, boundary.rep, boundary.commitment);')
        replace = self.body('CapitalLedger', '_replace')['statements']
        self.check(replace[0], 'uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, securityMultiplierBps());')
        self.check(replace[1], 'commitmentIndex.replace(id, rep, commitment, maxPrice);')

        demand = self.body('CapitalLedger', 'setDemand')['statements'][2]
        self.check(demand['condition'], 'demand > demandAttoEth')
        self.guard('admissionAllowed', '(demand eligible : Nat)',
                   demand['trueBody']['statements'][1]['expression']['arguments'][0],
                   {'demand': 'demand', 'commitmentIndex.eligibleActiveCommitment(conservativePrice)': 'eligible'})
        return '\n'.join([*self.lines, '', 'end Inv09.Source', ''])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--lean', required=True, type=Path)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    if b'Version: 0.8.39+' not in run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    source = Projection(*production(solc)).generate()
    env = os.environ.copy()
    with TemporaryDirectory(prefix='inv09-current-') as build:
        env['LEAN_PATH'] = build
        generated = Path(build) / 'CurrentSource.lean'
        generated.write_text(source)
        for file in ('Word', 'CurrentSource', 'Path', 'Eligibility', 'Cursor', 'Completion', 'Audit'):
            module = generated if file == 'CurrentSource' else HERE / (file + '.lean')
            args = ['-o', str(Path(build) / (file + '.olean'))] if file != 'Audit' else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent), *args, module],
                           env=env, check=True)


if __name__ == '__main__':
    main()
